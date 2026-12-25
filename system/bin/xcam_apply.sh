#!/system/bin/sh
# 相机不摆烂 - 应用/回滚引擎。被 service.sh（开机自动）与 xcamctl（手动）共用，依赖 xcam_common.sh 已 source。
# 所有 source 本文件的调用点都必须写带引号的路径，否则模块目录含空格会直接启动失败。

XC_MODSTATE="${MODDIR:-.}/run/state"
XC_CR="$(printf '\r')"
XC_TAB="$(printf '\t')"

# profile 行格式（| 分隔，每行一条）：
#   prop|KEY|VALUE             注入属性（resetprop 改内存，可热撤销）
#   prop-set|KEY|VALUE         不存在也写，用于相机 HAL 自读的键（它们本来不在系统属性里，
#                              prop-if-exists 会永远不写）。仍只改内存，重启即消失
#   prop-if-exists|KEY|VALUE   本机已有该属性才写，用于键名无公开清单的场景（典型 MTK），不编造键名
#   file|DIR|GLOB|KEY|VALUE    就地改厂商配置（改前备份，可精确还原）；RISK_LEVEL=safe 时整条跳过
#   add|目标目录|文件名         安装 local/ 下的同名文件，需 ENABLE_LIB=true 且 RISK_LEVEL≠safe
#   copy|源|目标               直接复制文件（高风险），同样受门控
#   raw|命令                   逃生舱，默认忽略
# 行首缩进、行尾 \r、冒号后空格都会归一化。

xc_local_dir() { printf '%s' "${MODDIR:-.}/local"; }

# 选档优先级：device-<代号> → soc-<世代> → platform-<平台> → safe-defaults。
# 放在公共库而不是 xcamctl，因为 xcam-overlay 也需要它。
# 安装时自动生成的 device-* 是空模板（带 XCAM_EMPTY_TEMPLATE 标记），不能因为它存在就顶掉已验证的 soc-*/platform-*。
xc_best_profile() {
	_dev="$(xc_device_code)"
	_soc="$(xc_soc_series)"
	_plat="$(xc_platform)"
	for _cand in "device-$_dev" "soc-$_soc" "platform-$_plat" "safe-defaults"; do
		[ -n "$_cand" ] || continue
		_f="${MODDIR:-.}/profiles/$_cand/overrides.list"
		[ -f "$_f" ] || continue
		grep -q 'XCAM_EMPTY_TEMPLATE' "$_f" 2>/dev/null && continue
		printf '%s' "$_cand"
		return 0
	done
	printf 'safe-defaults'
}

# 增强档的唯一清单：应用循环与 xcamctl status 共用，避免一边加了开关另一边不知道。
xc_enhancement_pairs() {
	for _ep_pair in \
		"ENABLE_PERF_THREAD:perf-thread" \
		"ENABLE_PERF_THERMAL:perf-thermal" \
		"ENABLE_VIDEO_STABLE:video-stable" \
		"ENABLE_MTK_LIVEVIEW:mtk-liveview" \
		"ENABLE_NIGHT_MULTIFRAME:night-multiframe" \
		"ENABLE_FAST_CAMERA:fast-camera" \
		"ENABLE_PERF_CAMERA:perf-camera" \
		"ENABLE_LEICA_THEME:leica-theme" \
		"ENABLE_LEICA_M9:leica-m9" \
		"ENABLE_LEICA_M3:leica-m3"
	do
		printf '%s\n' "$_ep_pair"
	done
}

# 最近一轮完整 apply 的机器可读事实（不进安装包、不参与回滚）。
# run|<时间>|<阶段>
# result|<scope:primary|enhance>|<档位>|<触发键或->|改值|同值|拦截|缺项|失败|待合并
# 计数由写入函数返回的真实结果累加；状态页和诊断包都读这份事实，不从日志猜。
xc_apply_report_path() { printf '%s' "${MODDIR:-.}/run/last_apply.tsv"; }

xc_apply_report_begin() {
	_xc_rb_f="$(xc_apply_report_path)"
	mkdir -p "$(dirname "$_xc_rb_f")" 2>/dev/null
	printf 'run|%s|%s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "${XC_STAGE:-runtime}" > "$_xc_rb_f"
	command -v xc_detail_begin >/dev/null 2>&1 && xc_detail_begin
}

xc_apply_report_write() {
	_xc_rw_f="$(xc_apply_report_path)"
	printf 'result|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
		"$1" "$2" "$3" "${4:-0}" "${5:-0}" "${6:-0}" "${7:-0}" "${8:-0}" "${9:-0}" >> "$_xc_rw_f"
}

# 当前 xc_apply_profile 调用的六类结果。函数没有局部变量：递归前的父计数由
# 调用返回时立刻并入 _inh_*，随后把 _m_* 清零供父档自己使用；子档已经把自己
# 的继承量并入返回值，逐层相加得到整条继承链。
xc_apply_record() {
	case "$1" in
		changed) _m_changed=$((_m_changed + 1)) ;;
		same)    _m_same=$((_m_same + 1)) ;;
		blocked) _m_blocked=$((_m_blocked + 1)) ;;
		missing) _m_missing=$((_m_missing + 1)) ;;
		failed)  _m_failed=$((_m_failed + 1)) ;;
		pending) _m_pending=$((_m_pending + 1)) ;;
	esac
}

xc_apply_record_patch() {
	case "${XC_PATCH_RESULT:-failed}" in
		changed|same|missing) xc_apply_record "$XC_PATCH_RESULT" ;;
		*) xc_apply_record failed ;;
	esac
}

xc_apply_profile() {
	# 确保 applied.conf 顶部始终有那段"档位怎么选"的说明。
	# 幂等：已存在说明就不重复写。这样用户换档位后打开文件仍能看到指引。
	command -v xc_conf_doc >/dev/null 2>&1 && XC_CONF_APPLIED="${XC_CONF_APPLIED:-${MODDIR:-.}/run/applied.conf}" xc_conf_doc
	_prof="$1"
	_XC_DEPTH=$(( ${_XC_DEPTH:-0} + 1 ))
	# 继承提示串属于当前这一棵继承树；每轮顶层调用重新收集，不能把上一轮的父档名带进摘要。
	[ "$_XC_DEPTH" = "1" ] && _XC_BASE_OF=""
	_m_changed=0; _m_same=0; _m_blocked=0; _m_missing=0; _m_failed=0; _m_pending=0
	_inh_changed=0; _inh_same=0; _inh_blocked=0; _inh_missing=0; _inh_failed=0; _inh_pending=0
	# 主档每次非早期阶段调用开一份新报告；增强档在 main 之后追加。XC_PROP_ONLY
	# 只写属性且故意不落主档位 state，不能拿半轮结果覆盖完整报告。
	if [ "$_XC_DEPTH" = "1" ] && [ "${XC_PROP_ONLY:-0}" != "1" ]; then
		if [ "${XC_APPLY_ENHANCEMENT:-0}" = "1" ]; then
			[ -f "$(xc_apply_report_path)" ] || xc_apply_report_begin
		else
			xc_apply_report_begin
		fi
	fi
	_pfile=""
	for _c in "${MODDIR:-.}/profiles/$_prof/overrides.list" \
	          "${MODDIR:-.}/config/profiles/$_prof/overrides.list"
	do
		[ -f "$_c" ] && { _pfile="$_c"; break; }
	done
	if [ -z "$_pfile" ]; then
		xc_err "profile 不存在: $_prof"
		if [ "$_XC_DEPTH" = "1" ] && [ "${XC_PROP_ONLY:-0}" != "1" ]; then
			if [ "${XC_APPLY_ENHANCEMENT:-0}" = "1" ]; then
				xc_apply_report_write enhance "$_prof" "${XC_APPLY_ENHANCEMENT_KEY:--}" 0 0 0 1 0 0
			else
				xc_apply_report_write primary "$_prof" - 0 0 0 1 0 0
			fi
			if [ "${XC_DETAIL_ACTIVE:-0}" = "1" ]; then
				XC_DETAIL_PROFILE="$_prof"; XC_DETAIL_KIND="profile"; XC_DETAIL_ENTRY=$((XC_DETAIL_ENTRY + 1))
				XC_DETAIL_TARGET="$_prof"; XC_DETAIL_SUBKEY="-"; XC_DETAIL_WANT="-"
				xc_detail_emit missing missing_profile unknown unknown
			fi
		fi
		_XC_DEPTH=$((_XC_DEPTH - 1))
		return 1
	fi
	xc_info "应用 profile: $_prof ($_pfile)"

	# 继承：profiles/<name>/base 里可以写父 profile 名，先应用父、再应用本档覆盖。
	# 用 _XC_APPLY_STACK 防止 A->B->A 这种环。
	_basef="$(dirname "$_pfile")/base"
	if [ -f "$_basef" ]; then
		_base="$(grep -vE '^[[:space:]]*(#|$)' "$_basef" 2>/dev/null | head -n 1 | tr -d ' \r')"
		case ":${_XC_APPLY_STACK:-}:" in
			*":$_base:"*) xc_warn "profile 继承出现环，忽略 base=$_base" ;;
			*)
				if [ -n "$_base" ]; then
					xc_info "  继承 base: $_base"
					_XC_APPLY_STACK="${_XC_APPLY_STACK:-}${_XC_APPLY_STACK:+:}$_prof"
					xc_apply_profile "$_base"
					_base_rc=$?
					_inh_changed=$((_m_changed + _inh_changed))
					_inh_same=$((_m_same + _inh_same))
					_inh_blocked=$((_m_blocked + _inh_blocked))
					_inh_missing=$((_m_missing + _inh_missing))
					_inh_failed=$((_m_failed + _inh_failed))
					_inh_pending=$((_m_pending + _inh_pending))
					_m_changed=0; _m_same=0; _m_blocked=0; _m_missing=0; _m_failed=0; _m_pending=0
					# 父档本身不存在也是继承链缺项，不能静默当作 0 条；它的错误已由递归层报出。
					[ "$_base_rc" = "0" ] || _inh_missing=$((_inh_missing + 1))
					_XC_APPLY_STACK="${_XC_APPLY_STACK%:*}"
					# 记下父档位名，供最外层摘要提示"本档还包含继承来的条目"。
					# 递归会把变量改脏，所以这里用累积串而不是单个变量。
					_XC_BASE_OF="${_XC_BASE_OF:-}${_XC_BASE_OF:+, }$_base"
					# shell 函数没有局部作用域：上面这次递归把 _prof/_pfile 改成了父档位的值，
					# 直接往下用会把父档位名当用户选中的档位（实测症状：apply device-xaga 后 state
					# 写的是 safe-defaults）。位置参数每次调用各自独立，从 $1 重新取最可靠。
					_prof="$1"
					_pfile=""
					for _c in "${MODDIR:-.}/profiles/$_prof/overrides.list" \
					          "${MODDIR:-.}/config/profiles/$_prof/overrides.list"
					do
						[ -f "$_c" ] && { _pfile="$_c"; break; }
					done
				fi
				;;
		esac
	fi

	while IFS= read -r _line; do
		# 行规范化必须做：一处 CRLF 会让整份档位静默失效 —— 带 \r 的行读成 "file\r"，
		# 匹配不上任何分支，既报"未知指令"又全跳过，生效条目 0。这个组合症状在设备上极难定位。
		# 只用参数展开，不调 tr：WebUI root-exec 环境的 tr 可能不认 [:space:] 字符类，
		# 那样会把 kind 抹空，整份档位全变「未知指令」，生效 0 条。
		# 去掉尾随 CR、空格、Tab，避免手写档位时多敲一个空格就失效
		while :; do
			case "$_line" in
				*"$XC_CR"|*' '|*"$XC_TAB") _line="${_line%?}" ;;
				*) break ;;
			esac
		done
		case "$_line" in ''|'#'*) continue ;; esac
		_kind="${_line%%\|*}"
		_rest="${_line#*\|}"
		# kind 再做一次归一，防御"竖线前后多了空格"这类手滑
		while :; do
			case "$_kind" in
				"$XC_CR"*|' '*|"$XC_TAB"*) _kind="${_kind#?}" ;;
				*) break ;;
			esac
		done
		while :; do
			case "$_kind" in
				*"$XC_CR"|*' '|*"$XC_TAB") _kind="${_kind%?}" ;;
				*) break ;;
			esac
		done
		# 早期阶段只跑属性类。XC_PROP_ONLY=1 由 post-fs-data.sh 设置：
		# 那时 /vendor /odm 的叠加挂载还没完成、thermal 服务没起、dumpsys 也没有，
		# 改文件与抬阈值只会落空甚至写坏；属性三条是纯内存 resetprop，
		# 而且正是唯一必须在相机 HAL 读属性之前完成的动作。
		if [ "${XC_PROP_ONLY:-0}" = "1" ]; then
			case "$_kind" in
				prop|prop-set|prop-if-exists) : ;;
				*) continue ;;
			esac
		fi
		if [ "${XC_DETAIL_ACTIVE:-0}" = "1" ]; then
			XC_DETAIL_ENTRY=$((XC_DETAIL_ENTRY + 1))
			XC_DETAIL_PROFILE="$_prof"; XC_DETAIL_KIND="$_kind"
			XC_DETAIL_TARGET="$_rest"; XC_DETAIL_SUBKEY="-"; XC_DETAIL_WANT="-"
		fi
		case "$_kind" in
			prop)
				_key="${_rest%%\|*}"; _val="${_rest#*\|}"
				XC_DETAIL_TARGET="$_key"; XC_DETAIL_WANT="$(xc_detail_encode "$_val")"
				[ "$(xc_conf ENABLE_PROPS true)" = "true" ] || { xc_apply_record blocked; xc_detail_emit blocked switch_disabled unknown unknown; continue; }
				XC_PROP_RESULT=failed
				xc_setprop "$_key" "$_val"
				case "$XC_PROP_RESULT" in
					changed|same|missing) xc_apply_record "$XC_PROP_RESULT" ;;
					*) xc_apply_record failed ;;
				esac
				;;
			prop-if-exists)
				# 只在本机已有该属性时写，专为 MTK 设计（没有公开键名清单，避免编造）。
				# 返回 2=跳过（不算失败）1=写入失败。
				_key="${_rest%%\|*}"; _val="${_rest#*\|}"
				XC_DETAIL_TARGET="$_key"; XC_DETAIL_WANT="$(xc_detail_encode "$_val")"
				[ "$(xc_conf ENABLE_PROPS true)" = "true" ] || { xc_apply_record blocked; xc_detail_emit blocked switch_disabled unknown unknown; continue; }
				XC_PROP_RESULT=failed
				xc_setprop_if_exists "$_key" "$_val"
				case "$?" in
					0) case "$XC_PROP_RESULT" in changed|same) xc_apply_record "$XC_PROP_RESULT" ;; *) xc_apply_record failed ;; esac ;;
					2) xc_apply_record missing ;;
					*) xc_apply_record failed ;;
				esac
				;;
			prop-set)
				# 不存在也写，但只写内存（resetprop），断电即消失。
				# 与 prop-if-exists 的区别：后者适合"确认存在才动"的保守场景（MTK 无公开键名清单）；
				# 本指令适合 persist.vendor.camera.* 这类 HAL 自己读的键 —— 它们本来不在系统属性里，
				# 等 HAL 读才有值，用 if-exists 会让档位形同虚设。风险仍为零：resetprop 不碰磁盘属性区。
				_key="${_rest%%\|*}"; _val="${_rest#*\|}"
				XC_DETAIL_TARGET="$_key"; XC_DETAIL_WANT="$(xc_detail_encode "$_val")"
				[ "$(xc_conf ENABLE_PROPS true)" = "true" ] || { xc_apply_record blocked; xc_detail_emit blocked switch_disabled unknown unknown; continue; }
				XC_PROP_RESULT=failed
				xc_setprop_soft "$_key" "$_val"
				case "$XC_PROP_RESULT" in
					changed|same) xc_apply_record "$XC_PROP_RESULT" ;;
					*) xc_apply_record failed ;;
				esac
				;;
			file)
				# 风险门控：RISK_LEVEL=safe 时完全跳过所有文件改动，一个字节都不写进 /vendor。
				# 属性层不受影响（不碰磁盘）。
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 file| 改动: $_line"
					xc_apply_record blocked
					xc_detail_emit blocked risk_safe unknown unknown
					continue
				fi
				# DIR|GLOB|KEY|VALUE —— 先数字段。少写一个竖线会让四个参数整体错位，
				# 落到错的目录/键上且不报错。自定义档位是手写的，lint 只在打包时跑，所以这里必须挡住。
				_nf="$(printf '%s' "$_rest" | awk -F'|' '{print NF}')"
				if [ "$_nf" != "4" ]; then
					xc_warn "file| 字段数不对（需要 4 段 DIR|GLOB|KEY|VALUE，实际 $_nf 段），跳过: $_line"
					xc_apply_record failed
					xc_detail_emit failed invalid_fields unknown unknown
					continue
				fi
				_dir="${_rest%%\|*}"; _rest="${_rest#*\|}"
				_glob="${_rest%%\|*}"; _rest="${_rest#*\|}"
				_key="${_rest%%\|*}"; _val="${_rest#*\|}"
				XC_DETAIL_TARGET="$_dir/$_glob"; XC_DETAIL_SUBKEY="$_key"; XC_DETAIL_WANT="$(xc_detail_encode "$_val")"
				[ "$(xc_conf ENABLE_XML true)" = "true" ] || { xc_apply_record blocked; xc_detail_emit blocked switch_disabled unknown unknown; continue; }
				[ -d "$_dir" ] || { xc_debug "目录不存在，跳过: $_dir"; xc_apply_record missing; xc_detail_emit missing missing_dir unknown unknown; continue; }
				xc_patch_override "$_dir" "$_glob" "$_key" "$_val"
				xc_apply_record_patch
				;;
			thermal-raise)
				# thermal-raise|DIR|GLOB|抬高量|上限 —— 抬高 thermal 里的 CPU 降频阈值，
				# 让相机处理时不被过早砍频。thermal 是 INI 风格（[节] + "键 值"）不是 key=value，
				# 所以单独一种指令。安全约束：只改 set_point 不碰 thresholds（电池/LCD/热插拔等系统保护）、
				# 只抬不降、不超上限。
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 thermal-raise: $_line"
					xc_apply_record blocked
					xc_detail_emit blocked risk_safe unknown unknown
					continue
				fi
				_nf="$(printf '%s' "$_rest" | awk -F'|' '{print NF}')"
				if [ "$_nf" != "4" ]; then
					xc_warn "thermal-raise 字段数不对（需要 4 段 DIR|GLOB|抬高量|上限，实际 $_nf 段），跳过"
					xc_apply_record failed
					xc_detail_emit failed invalid_fields unknown unknown
					continue
				fi
				_tdir="${_rest%%\|*}"; _rest="${_rest#*\|}"
				_tglob="${_rest%%\|*}"; _rest="${_rest#*\|}"
				_tdelta="${_rest%%\|*}"; _tcap="${_rest#*\|}"
				XC_DETAIL_TARGET="$_tdir/$_tglob"; XC_DETAIL_SUBKEY="-"; XC_DETAIL_WANT="$(xc_detail_encode "+$_tdelta<=$_tcap")"
				case "$_tdelta$_tcap" in
					*[!0-9]*|'')
						xc_warn "thermal-raise 的抬高量/上限必须是数字，跳过"
						xc_apply_record failed
						xc_detail_emit failed invalid_number unknown unknown
						continue
						;;
				esac
				[ "$(xc_conf ENABLE_XML true)" = "true" ] || { xc_apply_record blocked; xc_detail_emit blocked switch_disabled unknown unknown; continue; }
				[ -d "$_tdir" ] || { xc_debug "目录不存在，跳过: $_tdir"; xc_apply_record missing; xc_detail_emit missing missing_dir unknown unknown; continue; }
				_hit=0
				for _tf in "$_tdir"/$_tglob ; do
					[ -f "$_tf" ] || continue
					_hit=1
					# 先记账不立刻改：同一文件一轮可能被多个档位盯上（perf-thermal 4 度、video-stable 6 度），
					# 落盘交给 xc_thermal_commit 按最大值改一次。不能边收边改：52000 遇上 +4000 会因超上限
					# 跳过，拆成 +4000 再 +2000 却会改成 54000 —— 同一条步进规则分两次走结果不同。
					if command -v xc_thermal_plan >/dev/null 2>&1; then
						if xc_thermal_plan "$_tf" "$_tdelta" "$_tcap"; then
							xc_info "thermal 待抬高 ${_tdelta}（上限 ${_tcap}）: $_tf"
							xc_apply_record pending
							XC_DETAIL_TARGET="$_tf"
							xc_detail_emit pending thermal_pending unknown unknown
						else
							xc_warn "thermal 待抬高登记失败: $_tf"
							xc_apply_record failed
							XC_DETAIL_TARGET="$_tf"
							xc_detail_emit failed plan_record_failed unknown unknown
						fi
					else
						xc_patch_thermal "$_tf" "$_tdelta" "$_tcap"
						case "$?" in
							0) xc_info "thermal 阈值抬高 ${_tdelta}（上限 ${_tcap}）: $_tf"; xc_apply_record changed; XC_DETAIL_TARGET="$_tf"; xc_detail_emit changed thermal_changed unknown unknown ;;
							3) xc_debug "thermal 阈值已达标，未改: $_tf"; xc_apply_record same; XC_DETAIL_TARGET="$_tf"; xc_detail_emit same thermal_same unknown unknown ;;
							# 二进制配置（thermal-engine-sdm845-camera.conf 这类）无法按行改写，
							# 必须如实说"本档对它无效"，不能让它混进"已达标"里假装成功。
							4) xc_warn "thermal 配置是二进制（非文本），本档对它无效: $_tf"; xc_apply_record failed; XC_DETAIL_TARGET="$_tf"; xc_detail_emit failed thermal_binary unknown unknown ;;
							*) xc_warn "thermal 修改失败: $_tf"; xc_apply_record failed; XC_DETAIL_TARGET="$_tf"; xc_detail_emit failed thermal_write_failed unknown unknown ;;
						esac
					fi
				done
				[ "$_hit" = "1" ] || { xc_debug "没有匹配的 thermal 配置"; xc_apply_record missing; xc_detail_emit missing no_match unknown unknown; }
				;;
			xml-floor-auto)
				# xml-floor-auto|标签|最小值[|范围] —— 不写文件路径，运行时用 xc_morpho_find_all
				# 发现本机全部同族配置再逐个应用下限，所以对任何机型都成立（不管文件叫 4.0 还是 5.0、有几份）。
				#
				# 第 4 参数（范围，可选）：省略/all=全部摄像头；主摄/wide/长焦/前置…=只改该角色；
				# 0/1/2…=按 morpho 里的 camera id。写进档位的好处是可以跟着档位一起应用/回滚、
				# 一次给多颗摄像头写不同值、进 git 可复查。
				# 角色名需要先算出 camera id（依赖 dumpsys 焦距），算不出就明确报错跳过 ——
				# 静默按"全部"处理会把用户只想改一颗的意图扩大到所有摄像头。同样受 RISK_LEVEL=safe 拦截。
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 xml-floor-auto: $_line"
					xc_apply_record blocked
					xc_detail_emit blocked risk_safe unknown unknown
					continue
				fi
				_xtag="${_rest%%\|*}"; _rest2="${_rest#*\|}"
				_xmin="${_rest2%%\|*}"
				# 第 4 参不存在时 ${_rest2#*\|} 会等于原串，据此判断
				if [ "$_rest2" = "${_rest2#*\|}" ]; then
					_xscope=""
				else
					_xscope="${_rest2#*\|}"
				fi
				XC_DETAIL_SUBKEY="$_xtag"; XC_DETAIL_WANT="$(xc_detail_encode ">= $_xmin")"

				# min 写 auto = 按本机机型/世代查 config/night-floors.list，每台机器用自己的值。
				if [ "$_xmin" = "auto" ]; then
					_xmin="$(xc_night_floor "$_xtag" 2>/dev/null)"
					if [ -z "$_xmin" ]; then
						xc_debug "xml-floor-auto: 本机 $_xtag 在表里标记为不动，跳过"
						xc_apply_record same
						xc_detail_emit same floor_not_required unknown unknown
						continue
					fi
				fi
				# 数值校验：写错值必须报错，不能带着垃圾去改文件
				case "$_xmin" in
					''|*[!0-9]*)
						xc_warn "xml-floor-auto: 最小值必须是数字或 auto（收到 '$_xmin'），跳过: $_line"
						xc_apply_record failed
						xc_detail_emit failed invalid_number unknown unknown
						continue
						;;
				esac

				# 范围 -> camera id（与 xcamctl night-tune 用同一套角色解析）
				_xcam=""
				case "$_xscope" in
					""|all|全部) _xcam="" ;;
					main|主摄)   _xcam="$(xc_cam_id_of_role 主摄 2>/dev/null)" ;;
					wide|超广角) _xcam="$(xc_cam_id_of_role 超广角 2>/dev/null)" ;;
					tele|长焦)   _xcam="$(xc_cam_id_of_role 长焦 2>/dev/null)" ;;
					front|前置)  _xcam="$(xc_cam_id_of_role 前置 2>/dev/null)" ;;
					*[!0-9]*)    _xcam="__bad__" ;;
					*)           _xcam="$_xscope" ;;
				esac
				if [ "$_xcam" = "__bad__" ]; then
					xc_warn "xml-floor-auto: 无法识别的范围 '$_xscope'（可用 主摄/超广角/长焦/前置/具体ID/all），跳过: $_line"
					xc_apply_record failed
					xc_detail_emit failed invalid_scope unknown unknown
					continue
				fi
				if [ -n "$_xscope" ] && [ "$_xscope" != "all" ] && [ "$_xscope" != "全部" ] && [ -z "$_xcam" ]; then
					xc_warn "xml-floor-auto: 范围 '$_xscope' 解析不出 camera id（焦距信息不可读时如此），跳过: $_line"
					xc_warn "  可先跑 xcamctl cams 看各摄像头角色，或直接写 ID（如 |0）"
					xc_apply_record missing
					xc_detail_emit missing camera_role_unresolved unknown unknown
					continue
				fi

				_xdev="$(xc_device_code 2>/dev/null)"
				if [ -z "$_xdev" ]; then
					xc_warn "xml-floor-auto: 拿不到机型代号，跳过"
					xc_apply_record missing
					xc_detail_emit missing device_unknown unknown unknown
					continue
				fi
				_files="$(xc_morpho_find_all 2>/dev/null)"
				if [ -z "$_files" ]; then
					xc_debug "xml-floor-auto: 本机没有 morpho 低光配置，跳过"
					xc_apply_record missing
					xc_detail_emit missing no_morpho unknown unknown
					continue
				fi
				# 指定了范围就校验 camera id 真在 morpho 里（morpho 与 dumpsys 的编号可能不是同一套，
				# 实测 MIX 2S：morpho 只有 0/1，dumpsys 报 4 后摄 + 1 前摄）。不校验会打到不存在的段上，
				# 静默无效。fail-open：读不到 id 列表就放行。
				if [ -n "$_xcam" ]; then
					_ids="$(xc_morpho_cam_ids 2>/dev/null)"
					if [ -n "$_ids" ]; then
						_ok=0
						for _i in $_ids ; do
							[ "$_i" = "$_xcam" ] && { _ok=1; break; }
						done
						if [ "$_ok" != "1" ]; then
							xc_warn "xml-floor-auto: camera id $_xcam 不在本机 morpho 配置里，跳过（改了也不会生效）"
							xc_warn "  本机 morpho 实际有的 id: $(printf '%s' "$_ids" | tr '\n' ' ')"
							xc_apply_record missing
							xc_detail_emit missing camera_id_absent unknown unknown
							continue
						fi
					fi
				fi
				for _xf in $_files ; do
					xc_patch_xml_floor "$_xf" "$_xdev" "$_xtag" "$_xmin" "$_xcam"
					xc_apply_record_patch
				done
				;;
			add)
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 add: $_line"
					xc_apply_record blocked
					xc_detail_emit blocked risk_safe unknown unknown
					continue
				fi
				_tdir="${_rest%%\|*}"; _fname="${_rest#*\|}"
				XC_DETAIL_TARGET="$_tdir/$_fname"
				[ "$(xc_conf ENABLE_LIB false)" = "true" ] || {
					xc_debug "ENABLE_LIB=false，跳过 add $_fname"
					xc_apply_record blocked
					xc_detail_emit blocked switch_disabled unknown unknown
					continue
				}
				_src="$(xc_local_dir)/$_fname"
				# 源先找 local/，再回退随包资源 assets/leica/（local/ 不进包）
				[ -f "$_src" ] || _src="${MODDIR:-.}/assets/leica/$_fname"
				if [ -f "$_src" ] && [ -d "$_tdir" ]; then
					if xc_can_write "$_tdir" 2>/dev/null; then
						_dest="$_tdir/$_fname"
						if [ -f "$_dest" ] && cmp -s "$_src" "$_dest"; then
							xc_info "add 已是目标内容，无需重写: $_fname -> $_tdir"
							xc_apply_record same
							XC_DETAIL_TARGET="$_dest"; xc_detail_emit same content_same unknown unknown
						elif xc_write_atomic "$_src" "$_dest"; then
							xc_info "install $_fname -> $_tdir"
							xc_apply_record changed
							XC_DETAIL_TARGET="$_dest"; xc_detail_emit changed content_written unknown unknown
						else
							xc_apply_record failed
							XC_DETAIL_TARGET="$_dest"; xc_detail_emit failed write_failed unknown unknown
						fi
					else
						# 只读分区（/vendor 多为 EROFS）不硬写，改写进模块叠加层，magic mount 开机盖上。
						_ov="${MODDIR:-.}/system${_tdir}/$_fname"
						mkdir -p "$(dirname "$_ov")" 2>/dev/null
						if [ -f "$_ov" ] && cmp -s "$_src" "$_ov"; then
							xc_info "add 叠加层已是目标内容，无需重写: $_fname -> $_tdir"
							xc_apply_record same
							XC_DETAIL_TARGET="$_ov"; xc_detail_emit same content_same unknown unknown
						elif xc_write_atomic "$_src" "$_ov"; then
							xc_info "install (叠加层，重启生效) $_fname -> $_tdir"
							xc_apply_record changed
							XC_DETAIL_TARGET="$_ov"; xc_detail_emit changed content_written unknown unknown
						else
							xc_apply_record failed
							XC_DETAIL_TARGET="$_ov"; xc_detail_emit failed write_failed unknown unknown
						fi
					fi
				else
					xc_warn "add 跳过（缺文件或目录）: $_src -> $_tdir"
					xc_apply_record missing
					xc_detail_emit missing missing_source_or_dir unknown unknown
				fi
				;;
			copy)
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 copy: $_line"
					xc_apply_record blocked
					xc_detail_emit blocked risk_safe unknown unknown
					continue
				fi
				_src="$(xc_local_dir)/${_rest%%\|*}"
				_dst="${_rest#*\|}"
				XC_DETAIL_TARGET="$_dst"
				[ "$(xc_conf ENABLE_LIB false)" = "true" ] || { xc_debug "ENABLE_LIB=false，跳过 copy"; xc_apply_record blocked; xc_detail_emit blocked switch_disabled unknown unknown; continue; }
				if [ -f "$_src" ] && [ -d "$(dirname "$_dst")" ]; then
					if [ -f "$_dst" ] && cmp -s "$_src" "$_dst"; then
						xc_info "copy 已是目标内容，无需重写: $_src -> $_dst"
						xc_apply_record same
						xc_detail_emit same content_same unknown unknown
					elif xc_write_atomic "$_src" "$_dst"; then
						xc_info "copy $_src -> $_dst"
						xc_apply_record changed
						xc_detail_emit changed content_written unknown unknown
					else
						xc_apply_record failed
						xc_detail_emit failed write_failed unknown unknown
					fi
				else
					xc_warn "copy 跳过（缺文件或目录）: $_src -> $_dst"
					xc_apply_record missing
					xc_detail_emit missing missing_source_or_dir unknown unknown
				fi
				;;
			raw)
				xc_warn "raw 指令已忽略（安全策略）。如需执行请直接编辑 profile 并自行确认：$_rest"
				xc_apply_record blocked
				xc_detail_emit blocked raw_disabled unknown unknown
				;;
			*)
				xc_warn "未知指令: $_kind（原文: $_line）"
				xc_apply_record failed
				xc_detail_emit failed unknown_kind unknown unknown
				;;
		esac
	done < "$_pfile"

	# 摘要只由最外层调用打印；继承链每层各打一遍会重复。
	_tot_changed=$((_m_changed + _inh_changed))
	_tot_same=$((_m_same + _inh_same))
	_tot_blocked=$((_m_blocked + _inh_blocked))
	_tot_missing=$((_m_missing + _inh_missing))
	_tot_failed=$((_m_failed + _inh_failed))
	_tot_pending=$((_m_pending + _inh_pending))
	if [ "$_XC_DEPTH" = "1" ]; then
		# 报告只由完整 apply 的最外层写：继承链的结果已并入本档；增强档由 main 追加。
		if [ "${XC_PROP_ONLY:-0}" != "1" ]; then
			if [ "${XC_APPLY_ENHANCEMENT:-0}" = "1" ]; then
				xc_apply_report_write enhance "$_prof" "${XC_APPLY_ENHANCEMENT_KEY:--}" \
					"$_tot_changed" "$_tot_same" "$_tot_blocked" "$_tot_missing" "$_tot_failed" "$_tot_pending"
			else
				xc_apply_report_write primary "$_prof" - \
					"$_tot_changed" "$_tot_same" "$_tot_blocked" "$_tot_missing" "$_tot_failed" "$_tot_pending"
			fi
		fi
		# 早期阶段（XC_PROP_ONLY=1）不落档位：那时只注了属性，文件/thermal/叠加层一条都没做，
		# 这时候写 state 等于提前宣布「档位已应用」。未选过档位的机器会被写成 safe-defaults，
		# 之后 WebUI 就再也分不清「用户真的选过」和「开机兜底过」了。留给 service.sh 写。
		# 可选增强档是叠加层，不是用户选中的主档位：它们也会走到 depth=1，
		# 但绝不能把 run/state 与 applied.conf 的 ACTIVE_PROFILE 改成 fast-camera 等内部名。
		# 否则后台 apply 下一轮会把最后一个增强档误当主档重新应用，原选择丢失。
		if [ "${XC_PROP_ONLY:-0}" != "1" ] && [ "${XC_APPLY_ENHANCEMENT:-0}" != "1" ]; then
			printf '%s' "$_prof" > "$XC_MODSTATE"
			xc_conf_set ACTIVE_PROFILE "$_prof"
		fi
		xc_info "profile $_prof 应用完成：改值 $_tot_changed，同值 $_tot_same，拦截 $_tot_blocked，缺项 $_tot_missing，失败 $_tot_failed，待合并 $_tot_pending（含继承）"
		printf '\n'
		printf '  本次结果（含继承）：改值 %s · 同值 %s · 拦截 %s · 缺项 %s · 失败 %s · 待合并 %s\n' \
			"$_tot_changed" "$_tot_same" "$_tot_blocked" "$_tot_missing" "$_tot_failed" "$_tot_pending"
		printf '  改值=写入并核对成功；同值=原本已是目标；拦截=风险等级或功能开关；缺项=本机没有该键/文件；失败=格式或写入自检\n'
		if [ "$_tot_pending" -gt 0 ]; then
			printf '  待合并的 thermal 条目由合并器按文件取最大抬高量落盘，最终是否改变以日志为准，不计入改值。\n'
		fi
		# 徕卡档的生效边界：HAL 无 legend LUT 通道或文件层被门控跳过时，摘要里写明只做到哪一层。
		command -v xc_leica_effect_notes >/dev/null 2>&1 && xc_leica_effect_notes "  "
		# 证据等级：仅在本档低于 EVIDENCE_MIN_SHOWN 时提示，达标档不输出。
		if command -v _xc_evidence_below_min >/dev/null 2>&1; then
			if _xc_evidence_below_min "$_prof"; then
				printf '  证据等级：%s\n' "$(xc_evidence_line "$_prof")"
				printf '            结论照常生效，但别当成已证实的画质提升；\n'
				printf '            自己做完前后对比后：xcamctl evidence %s verified "对比结论"\n' "$_prof"
			fi
		fi
		if [ -n "${_XC_BASE_OF:-}" ]; then
			printf '  另含继承：%s（其结果已汇总到上方，不再另报一个虚高的「本档生效数」）\n' "$_XC_BASE_OF"
		fi
		if [ "$_tot_changed" -eq 0 ]; then
			printf '\n'
			printf '  这个档位本轮没有改出任何新值。常见原因：\n'
			printf '    · 已经是目标值（看「同值」数量，原本就达标不是写入成功）\n'
			printf '    · 键/文件不存在（换机型的档位用在本机上了）\n'
			printf '    · 风险等级为 safe（改配置需要 xcamctl risk file）\n'
			printf '    · 分区只读（需要 xcamctl overlay build 后重启）\n'
			printf '  用 xcamctl status 看各类数量，xcamctl scan keys 看本机真实有哪些键。\n'
		fi
		printf '  详细过程：xcamctl log\n'

		# 熔断接线：应用完一轮后检查相机 HAL 状态。只在最外层查，继承链每层都探既慢又重复累加。
		# 早期阶段（XC_PROP_ONLY=1）不查：那时相机服务还没起，xc_camera_health 只会得到
		# "Number of camera devices: 0"，白等一轮 dumpsys 还会误记一次失败。
		if [ "${XC_PROP_ONLY:-0}" = "1" ]; then
			:
		elif command -v xc_camera_health >/dev/null 2>&1 && ! xc_camera_health 2>/dev/null; then
			command -v xc_fuse_trip >/dev/null 2>&1 && xc_fuse_trip
		else
			# HAL 正常：清零计数，避免偶发失败攒成误熔断。
			command -v xc_fuse_reset >/dev/null 2>&1 && xc_fuse_reset
		fi
	fi
	_XC_DEPTH=$((_XC_DEPTH - 1))
	return 0
}

xc_rollback() {
	_broot="${MODDIR:-.}/run/backup"
	_restored=0
	# 取最近一份备份。目录结构为 <stamp>/root/<原始绝对路径>
	_last="$(ls -1dt "$_broot"/* 2>/dev/null | head -n 1)"
	if [ -n "$_last" ] && [ -d "$_last/root" ]; then
		# 用 index.txt 精确还原（避免触碰未备份过的文件）
		if [ -f "$_last/index.txt" ]; then
			while IFS= read -r _orig; do
				case "$_orig" in
					/*) ;;
					*) continue ;;
				esac
				_bak="$_last/root$_orig"
				[ -f "$_bak" ] || { xc_warn "备份缺失，跳过: $_orig"; continue; }
				if [ -d "$(dirname "$_orig")" ]; then
					cp -af "$_bak" "$_orig" 2>/dev/null && {
						chmod 0644 "$_orig" 2>/dev/null
						xc_info "还原 $_orig"
						_restored=$((_restored + 1))
					}
				else
					xc_warn "目标目录不存在，跳过: $_orig"
				fi
			done < "$_last/index.txt"
		else
			xc_warn "备份缺少 index.txt，无法安全还原: $_last"
		fi
	fi
	xc_restore_props
	xc_info "回滚完成，还原文件 $_restored 个"
	return 0
}

# 应用"可选增强档"里被打开的项。开关在 config/xcam.conf / run/applied.conf 里，默认全关，
# 在基础档之后叠加 —— 顺序有意义，增强档可能覆盖基础档的值。
# 做成开关而不是让用户记档位名：没人该为了开一个功能去记 perf-thermal 这种内部名字。
# 每个档位按 prop-if-exists / 目录探测方式写，本机没对应键或文件时自动跳过并计入跳过数，不假成功。
# 徕卡 LUT 叠加层与开关同步：该装的由 add 指令装，不该留的在这里删。
# 判定与 add 一致：开关开 && RISK_LEVEL≠safe && ENABLE_LIB=true。不删的话，
# 关掉开关重启后 magic mount 仍会盖上 /vendor。
xc_leica_overlay_sync() {
	for _slot in m9 m3; do
		_key="ENABLE_LEICA_$(printf '%s' "$_slot" | tr 'a-z' 'A-Z')"
		_keep=0
		if [ "$(xc_conf "$_key" false)" = "true" ] \
			&& [ "$(xc_conf RISK_LEVEL safe)" != "safe" ] \
			&& [ "$(xc_conf ENABLE_LIB false)" = "true" ]; then
			_keep=1
		fi
		[ "$_keep" = "1" ] && continue
		_ovf="${MODDIR:-.}/system/vendor/etc/camera/leica_${_slot}_64.bin"
		if [ -f "$_ovf" ]; then
			rm -f "$_ovf" 2>/dev/null && xc_info "移除徕卡叠加层: leica_${_slot}_64.bin（开关已关或未到 lib 等级）"
		fi
	done
	return 0
}

xc_apply_enhancements() {
	_any=0
	xc_leica_overlay_sync
	# 清空本轮 thermal 记账。紧接着的几个档位里 perf-thermal 和 video-stable
	# 都抬同一个 set_point，靠这份账保证"只按最大的那档生效"，不叠加。
	command -v xc_thermal_reset >/dev/null 2>&1 && xc_thermal_reset
	for _pair in $(xc_enhancement_pairs); do
		_key="${_pair%%:*}"
		_prof="${_pair#*:}"
		[ "$(xc_conf "$_key" false)" = "true" ] || continue
		[ -f "${MODDIR:-.}/profiles/$_prof/overrides.list" ] || {
			xc_warn "增强档 ${_key} 已开，但找不到档位文件 ${_prof}"
			xc_apply_report_write enhance "$_prof" "$_key" 0 0 0 1 0 0
			if [ "${XC_DETAIL_ACTIVE:-0}" = "1" ]; then
				_xe_on="${XC_APPLY_ENHANCEMENT:-0}"; _xe_key="${XC_APPLY_ENHANCEMENT_KEY:-}"
				XC_APPLY_ENHANCEMENT=1; XC_APPLY_ENHANCEMENT_KEY="$_key"
				XC_DETAIL_ENTRY=$((XC_DETAIL_ENTRY + 1)); XC_DETAIL_PROFILE="$_prof"; XC_DETAIL_KIND="enhance"
				XC_DETAIL_TARGET="$_prof"; XC_DETAIL_SUBKEY="-"; XC_DETAIL_WANT="-"
				xc_detail_emit missing missing_profile unknown unknown
				XC_APPLY_ENHANCEMENT="$_xe_on"; XC_APPLY_ENHANCEMENT_KEY="$_xe_key"
			fi
			continue
		}
		xc_info "应用增强档（来自 $_key）: $_prof"
		# 标记只给当前增强档及其继承链（如 leica-m9 -> leica-theme）：不写主档位 state，
		# 并把触发键带进报告。显式保存/恢复，避免调用后的 _key/_prof 被解析循环覆盖。
		_enh_saved="${XC_APPLY_ENHANCEMENT:-0}"
		_enh_saved_key="${XC_APPLY_ENHANCEMENT_KEY:-}"
		_enh_prof="$_prof"
		XC_APPLY_ENHANCEMENT=1
		XC_APPLY_ENHANCEMENT_KEY="$_key"
		xc_apply_profile "$_enh_prof"
		XC_APPLY_ENHANCEMENT="$_enh_saved"
		XC_APPLY_ENHANCEMENT_KEY="$_enh_saved_key"
		_any=1
	done
	# thermal 记账落盘。等全部档位记完账才知道该按哪个量改（同一文件可能被 4 度和 6 度同时盯上）。
	command -v xc_thermal_commit >/dev/null 2>&1 && xc_thermal_commit
	[ "$_any" = "1" ] || xc_debug "没有打开的可选增强档"
	return 0
}

# ============================================================================
# 真话二期：逐条应用明细（旁路账本）
# ----------------------------------------------------------------------------
# 文件 run/last_apply_detail.tsv，UTF-8、TAB 分隔。第一行固定版本头，随后：
#   run<TAB><轮id><TAB><时间><TAB><阶段>
#   entry<TAB><轮id><TAB><时间><TAB><序号><TAB>scope<TAB>profile<TAB>trigger
#         <TAB>kind<TAB>target<TAB>subkey<TAB>want<TAB>before<TAB>after
#         <TAB>result<TAB>reason
#   truncated<TAB>2000<TAB><省略数>           （只在实际超限时出现）
#   done<TAB><已写行数><TAB><省略数>          （完整 apply 收尾后才出现）
# 值编码：v:<文本>=真实读到/期望的字符串；empty=读到了空串；unset=属性/键/文件
# 不存在；unknown=该阶段无法取证。这样空串、未设置、未知不会混成一个空栏。
# 文本内 TAB/CR/LF/控制字符替换成空格，单栏上限 480 字节，截断加 ...；行结构不坏。
# entry 是逻辑指令序号，多文件同序号；六类计数只认 last_apply.tsv，绝不由行数倒推。
# 旁路账本任何写入失败都不改变 apply 行为、计数或退出码。
# ============================================================================
xc_detail_path() { printf '%s' "${MODDIR:-.}/run/last_apply_detail.tsv"; }

xc_detail_begin() {
	XC_DETAIL_COUNT=0
	XC_DETAIL_OMITTED=0
	XC_DETAIL_ENTRY=0
	XC_DETAIL_ACTIVE=0
	XC_DETAIL_ROUND="$(date '+%Y%m%d%H%M%S' 2>/dev/null).$$"
	XC_DETAIL_TIME="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
	_xd_f="$(xc_detail_path)"
	mkdir -p "$(dirname "$_xd_f")" 2>/dev/null
	{
		printf '#xcam-detail-v1\n'
		printf 'run\t%s\t%s\t%s\n' "$XC_DETAIL_ROUND" "$XC_DETAIL_TIME" "${XC_STAGE:-runtime}"
	} > "$_xd_f" 2>/dev/null || { XC_DETAIL_ACTIVE=0; return 0; }
	XC_DETAIL_ACTIVE=1
	return 0
}

xc_detail_clean() {
	# stdin -> stdout：控制字符/制表/换行替换成空格；只做字节截断，避免非 UTF-8 片段坏界面。
	_xd_clean="$(printf '%s' "$1" | tr '\000-\037\177' ' ')"
	_xd_len="$(printf '%s' "$_xd_clean" | LC_ALL=C wc -c | tr -d ' ')"
	if [ "${_xd_len:-0}" -gt 480 ]; then
		_xd_clean="$(printf '%s' "$_xd_clean" | LC_ALL=C cut -c1-477)..."
	fi
	printf '%s' "$_xd_clean"
}

xc_detail_encode() {
	# 期望值/真实值编码；只有调用方明确说 unknown 或 unset 才用裸标记。
	case "${1:-}" in
		__unknown__) printf 'unknown' ;;
		__unset__) printf 'unset' ;;
		'') printf 'empty' ;;
		*) printf 'v:%s' "$(xc_detail_clean "$1")" ;;
	esac
}

xc_detail_ctx() {
	# xc_detail_ctx <kind> <target> <subkey> <want>
	[ "${XC_DETAIL_ACTIVE:-0}" = "1" ] || return 0
	XC_DETAIL_ENTRY=$(( ${XC_DETAIL_ENTRY:-0} + 1 ))
	XC_DETAIL_KIND="$1"; XC_DETAIL_TARGET="$2"; XC_DETAIL_SUBKEY="$3"; XC_DETAIL_WANT="$4"
}

xc_detail_emit() {
	# xc_detail_emit <result> <reason> <before-encoded> <after-encoded>
	[ "${XC_DETAIL_ACTIVE:-0}" = "1" ] || return 0
	if [ "${XC_DETAIL_COUNT:-0}" -ge 2000 ]; then
		XC_DETAIL_OMITTED=$(( ${XC_DETAIL_OMITTED:-0} + 1 ))
		return 0
	fi
	_xd_f="$(xc_detail_path)"
	_xd_scope="primary"; [ "${XC_APPLY_ENHANCEMENT:-0}" = "1" ] && _xd_scope="enhance"
	_xd_tr="${XC_APPLY_ENHANCEMENT_KEY:--}"; [ "$_xd_scope" = "enhance" ] || _xd_tr="-"
	printf 'entry\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
		"$XC_DETAIL_ROUND" "$XC_DETAIL_TIME" "$XC_DETAIL_ENTRY" "$_xd_scope" \
		"${XC_DETAIL_PROFILE:--}" "$_xd_tr" "${XC_DETAIL_KIND:--}" \
		"$(xc_detail_clean "${XC_DETAIL_TARGET:--}")" \
		"$(xc_detail_clean "${XC_DETAIL_SUBKEY:--}")" \
		"$(xc_detail_clean "${XC_DETAIL_WANT:--}")" \
		"$(xc_detail_clean "${3:-unknown}")" "$(xc_detail_clean "${4:-unknown}")" \
		"$1" "${2:-unknown}" >> "$_xd_f" 2>/dev/null || { XC_DETAIL_ACTIVE=0; return 0; }
	XC_DETAIL_COUNT=$((XC_DETAIL_COUNT + 1))
	return 0
}

xc_detail_finish() {
	# 只有整轮 apply 真正走完才调用；早期阶段/中途异常不会留下 done。
	[ "${XC_DETAIL_ACTIVE:-0}" = "1" ] || return 0
	_xd_f="$(xc_detail_path)"
	[ "${XC_DETAIL_OMITTED:-0}" -gt 0 ] && printf 'truncated\t2000\t%s\n' "$XC_DETAIL_OMITTED" >> "$_xd_f" 2>/dev/null
	printf 'done\t%s\t%s\n' "${XC_DETAIL_COUNT:-0}" "${XC_DETAIL_OMITTED:-0}" >> "$_xd_f" 2>/dev/null
	XC_DETAIL_ACTIVE=0
	return 0
}

# ============================================================================
# 真话二期：xcamctl plan —— 纯只读预检
# 不调用任何写入函数；只读 getprop/cat/grep/awk/cmp/xc_can_write。输出协议：
#   @XKV  plrow  result kind scope profile trigger target subkey want before after reason
#   @XKV  pl_sum  scope  changed same blocked missing failed pending
#   @XKV  pl_total changed same blocked missing failed pending rows more
#   @XERR <原因>（非法档位/缺档位，命令非零退出）
# 预计 changed 只表示“只读检查需要写且未发现确定性阻碍”，不保证写成功。
# ============================================================================
XP_R=0; XP_MORE=0; XP_ENTRY=0; XP_ROWS=0
XP_PC=0; XP_PS=0; XP_PB=0; XP_PM=0; XP_PF=0; XP_PP=0
XP_EC=0; XP_ES=0; XP_EB=0; XP_EM=0; XP_EF=0; XP_EP=0

xp_scope() { if [ "${XC_APPLY_ENHANCEMENT:-0}" = "1" ]; then printf enhance; else printf primary; fi; }
xp_count() {
	if [ "$(xp_scope)" = "enhance" ]; then
		case "$1" in changed) XP_EC=$((XP_EC+1));; same) XP_ES=$((XP_ES+1));; blocked) XP_EB=$((XP_EB+1));; missing) XP_EM=$((XP_EM+1));; failed) XP_EF=$((XP_EF+1));; pending) XP_EP=$((XP_EP+1));; esac
	else
		case "$1" in changed) XP_PC=$((XP_PC+1));; same) XP_PS=$((XP_PS+1));; blocked) XP_PB=$((XP_PB+1));; missing) XP_PM=$((XP_PM+1));; failed) XP_PF=$((XP_PF+1));; pending) XP_PP=$((XP_PP+1));; esac
	fi
}
xp_emit() {
	# xp_emit <result> <reason> <before> <after>  （kind/target/subkey/want 取当前上下文）
	if [ "$XP_ROWS" -ge 2000 ]; then XP_MORE=$((XP_MORE+1)); return 0; fi
	XP_ROWS=$((XP_ROWS+1))
	_xp_tr="-"; [ "$(xp_scope)" = "enhance" ] && _xp_tr="${XC_APPLY_ENHANCEMENT_KEY:--}"
	printf '@XKV\tplrow\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
		"$1" "$(xc_detail_clean "$XP_KIND")" "$(xp_scope)" "$(xc_detail_clean "$XP_PROFILE")" "$(xc_detail_clean "$_xp_tr")" \
		"$(xc_detail_clean "$XP_TARGET")" "$(xc_detail_clean "$XP_SUBKEY")" "$(xc_detail_clean "$XP_WANT")" \
		"$(xc_detail_clean "$3")" "$(xc_detail_clean "$4")" "$2"
}
xp_add() { xp_count "$1"; xp_emit "$1" "$2" "$3" "$4"; }
xp_begin_entry() {
	XP_ENTRY=$((XP_ENTRY+1)); XP_KIND="$1"; XP_TARGET="$2"; XP_SUBKEY="-"; XP_WANT="-"
}
xp_pfile() {
	for _xp_c in "${MODDIR:-.}/profiles/$1/overrides.list" "${MODDIR:-.}/config/profiles/$1/overrides.list"; do
		[ -f "$_xp_c" ] && { printf '%s' "$_xp_c"; return 0; }
	done
	return 1
}

xp_profile() {
	_xp_prof="$1"; _xp_file="$(xp_pfile "$_xp_prof")" || _xp_file=""
	if [ -z "$_xp_file" ]; then
		XP_PROFILE="$_xp_prof"; XP_KIND=profile; XP_TARGET="$_xp_prof"; XP_SUBKEY="-"; XP_WANT="-"
		xp_add missing missing_profile unknown unknown
		return 0
	fi
	XP_PROFILE="$_xp_prof"
	_xp_basef="$(dirname "$_xp_file")/base"
	if [ -f "$_xp_basef" ]; then
		_xp_base="$(grep -vE '^[[:space:]]*(#|$)' "$_xp_basef" 2>/dev/null | head -n 1 | tr -d '\r ')"
		case "$_xp_base" in
			""|"$_xp_prof"|*/*|*..*) [ "$_xp_base" = "$_xp_prof" ] || { XP_PROFILE="$_xp_prof"; XP_KIND=profile; XP_TARGET="$_xp_base"; XP_SUBKEY="-"; XP_WANT="-"; xp_add missing invalid_parent unknown unknown; } ;;
			*)
				_xp_seen="${_XP_STACK:-}"; case "|$_xp_seen|" in *"|$_xp_base|"*) XP_PROFILE="$_xp_prof"; XP_KIND=profile; XP_TARGET="$_xp_base"; XP_SUBKEY="-"; XP_WANT="-"; xp_add failed inheritance_cycle unknown unknown ;; *) if [ -n "$_XP_STACK" ]; then _XP_STACK="$_XP_STACK,$_xp_base"; else _XP_STACK="$_xp_base"; fi; xp_profile "$_xp_base"; _XP_STACK="${_XP_STACK%,*}";; esac
				;;
		esac
	fi
	XP_PROFILE="$_xp_prof"
	while IFS= read -r _xp_line; do
		while :; do case "$_xp_line" in *"$XC_CR"|*' '|*"$XC_TAB") _xp_line="${_xp_line%?}";; *) break;; esac; done
		case "$_xp_line" in ''|'#'*) continue;; esac
		_xp_kind="${_xp_line%%\|*}"; _xp_rest="${_xp_line#*\|}"
		while :; do case "$_xp_kind" in "$XC_CR"*|' '*|"$XC_TAB"*) _xp_kind="${_xp_kind#?}";; *) break;; esac; done
		while :; do case "$_xp_kind" in *"$XC_CR"|*' '|*"$XC_TAB") _xp_kind="${_xp_kind%?}";; *) break;; esac; done
		xp_begin_entry "$_xp_kind" "$_xp_rest"
		case "$_xp_kind" in
			prop|prop-set|prop-if-exists)
				_xp_key="${_xp_rest%%\|*}"; _xp_val="${_xp_rest#*\|}"; XP_TARGET="$_xp_key"; XP_WANT="$(xc_detail_encode "$_xp_val")"
				if [ "$(xc_conf ENABLE_PROPS true)" != "true" ]; then xp_add blocked switch_disabled unknown unknown; continue; fi
				_xp_cur="$(xc_gp "$_xp_key" 2>/dev/null)"
				if [ "$_xp_kind" = "prop-if-exists" ] && [ -z "$_xp_cur" ]; then xp_add missing prop_absent unset unset
				elif [ "$_xp_cur" = "$_xp_val" ]; then _xp_e="$(xc_detail_encode "$_xp_cur")"; xp_add same same "$_xp_e" "$_xp_e"
				else xp_add changed needs_write "$(xc_detail_encode "$_xp_cur")" "$(xc_detail_encode "$_xp_val")"; fi
				;;
			file)
				_xp_n="$(printf '%s' "$_xp_rest" | awk -F'|' '{print NF}')"
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then xp_add blocked risk_safe unknown unknown; continue; fi
				if [ "$_xp_n" != "4" ]; then xp_add failed invalid_fields unknown unknown; continue; fi
				_xp_dir="${_xp_rest%%\|*}"; _xp_rest="${_xp_rest#*\|}"; _xp_glob="${_xp_rest%%\|*}"; _xp_rest="${_xp_rest#*\|}"; _xp_key="${_xp_rest%%\|*}"; _xp_val="${_xp_rest#*\|}"
				XP_TARGET="$_xp_dir/$_xp_glob"; XP_SUBKEY="$_xp_key"; XP_WANT="$(xc_detail_encode "$_xp_val")"
				if [ "$(xc_conf ENABLE_XML true)" != "true" ]; then xp_add blocked switch_disabled unknown unknown; continue; fi
				if [ ! -d "$_xp_dir" ]; then xp_add missing missing_dir unknown unknown; continue; fi
				_xp_nc=0; _xp_ns=0; _xp_nm=0; _xp_any=0
				for _xp_f in "$_xp_dir"/$_xp_glob; do
					[ -f "$_xp_f" ] || continue; _xp_any=1; XP_TARGET="$_xp_f"
					_xp_old="$(xc_patch_probe_encoded "$_xp_f" "$_xp_key")"
					if [ "$_xp_old" = "unset" ]; then _xp_nm=$((_xp_nm+1)); xp_emit missing key_absent "$_xp_old" "$_xp_old"
					elif [ "$_xp_old" = "$(xc_detail_encode "$_xp_val")" ]; then _xp_ns=$((_xp_ns+1)); xp_emit same same "$_xp_old" "$_xp_old"
					else _xp_nc=$((_xp_nc+1)); xp_emit changed needs_write "$_xp_old" "$(xc_detail_encode "$_xp_val")"; fi
				done
				if [ "$_xp_any" = "0" ]; then xp_add missing glob_no_match unknown unknown
				elif [ "$_xp_nc" -gt 0 ]; then xp_count changed
				elif [ "$_xp_ns" -gt 0 ]; then xp_count same
				else xp_count missing; fi
				;;
			thermal-raise)
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then xp_add blocked risk_safe unknown unknown; continue; fi
				_xp_n="$(printf '%s' "$_xp_rest" | awk -F'|' '{print NF}')"
				if [ "$_xp_n" != "4" ]; then xp_add failed invalid_fields unknown unknown; continue; fi
				_xp_dir="${_xp_rest%%\|*}"; _xp_rest="${_xp_rest#*\|}"; _xp_glob="${_xp_rest%%\|*}"; _xp_rest="${_xp_rest#*\|}"; _xp_d="${_xp_rest%%\|*}"; _xp_cap="${_xp_rest#*\|}"
				XP_TARGET="$_xp_dir/$_xp_glob"; XP_WANT="$(xc_detail_encode "+$_xp_d<=$_xp_cap")"
				case "$_xp_d$_xp_cap" in *[!0-9]*|'') xp_add failed invalid_number unknown unknown; continue;; esac
				if [ "$(xc_conf ENABLE_XML true)" != "true" ]; then xp_add blocked switch_disabled unknown unknown; continue; fi
				if [ ! -d "$_xp_dir" ]; then xp_add missing missing_dir unknown unknown; continue; fi
				_xp_need=0; _xp_same=0; _xp_fail=0; _xp_any=0
				for _xp_f in "$_xp_dir"/$_xp_glob; do
					[ -f "$_xp_f" ] || continue; _xp_any=1; XP_TARGET="$_xp_f"
					if [ "$(LC_ALL=C tr -d '\000' < "$_xp_f" 2>/dev/null | wc -c | tr -d ' ')" != "$(wc -c < "$_xp_f" 2>/dev/null | tr -d ' ')" ]; then _xp_fail=$((_xp_fail+1)); xp_emit failed thermal_binary unknown unknown; continue; fi
					if awk -v d="$_xp_d" -v cap="$_xp_cap" '/^[ \t]*(set_point|set_point_clr)[ \t]+[0-9]+/ { if ($2+0 < cap+0 && d+0 > 0) need=1 } END { exit (need ? 0 : 3) }' "$_xp_f" 2>/dev/null; then _xp_need=$((_xp_need+1)); xp_emit pending thermal_pending unknown unknown
					else _xp_same=$((_xp_same+1)); xp_emit same thermal_same unknown unknown; fi
				done
				if [ "$_xp_any" = "0" ]; then xp_add missing no_match unknown unknown
				elif [ "$_xp_fail" -gt 0 ]; then xp_count failed
				elif [ "$_xp_need" -gt 0 ]; then xp_count pending
				else xp_count same; fi
				;;
			xml-floor-auto)
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then xp_add blocked risk_safe unknown unknown; continue; fi
				_xp_tag="${_xp_rest%%\|*}"; _xp_r2="${_xp_rest#*\|}"; _xp_min="${_xp_r2%%\|*}"; _xp_scope=""; [ "$_xp_r2" = "${_xp_r2#*\|}" ] || _xp_scope="${_xp_r2#*\|}"
				XP_SUBKEY="$_xp_tag"; XP_WANT="$(xc_detail_encode ">= $_xp_min")"
				if [ "$_xp_min" = "auto" ]; then _xp_min="$(xc_night_floor "$_xp_tag" 2>/dev/null)"; if [ -z "$_xp_min" ]; then xp_add same floor_not_required unknown unknown; continue; fi; fi
				case "$_xp_min" in ''|*[!0-9]*) xp_add failed invalid_number unknown unknown; continue;; esac
				_xp_cam=""
				case "$_xp_scope" in ""|all|全部) ;; main|主摄) _xp_cam="$(xc_cam_id_of_role 主摄 2>/dev/null)";; wide|超广角) _xp_cam="$(xc_cam_id_of_role 超广角 2>/dev/null)";; tele|长焦) _xp_cam="$(xc_cam_id_of_role 长焦 2>/dev/null)";; front|前置) _xp_cam="$(xc_cam_id_of_role 前置 2>/dev/null)";; *[!0-9]*) xp_add failed invalid_scope unknown unknown; continue;; *) _xp_cam="$_xp_scope";; esac
				if [ -n "$_xp_scope" ] && [ "$_xp_scope" != all ] && [ "$_xp_scope" != 全部 ] && [ -z "$_xp_cam" ]; then xp_add missing camera_role_unresolved unknown unknown; continue; fi
				_xp_dev="$(xc_device_code 2>/dev/null)"; if [ -z "$_xp_dev" ]; then xp_add missing device_unknown unknown unknown; continue; fi
				_xp_files="$(xc_morpho_find_all 2>/dev/null)"; if [ -z "$_xp_files" ]; then xp_add missing no_morpho unknown unknown; continue; fi
				_xp_need=0; _xp_same=0; _xp_any=0
				# 用换行遍历文件列表（路径无空格是 morpho 约定；仍保留 IFS 原值）
				_oldifs="$IFS"; IFS='
'; for _xp_f in $_xp_files; do IFS="$_oldifs"
					[ -f "$_xp_f" ] || continue; _xp_any=1; XP_TARGET="$_xp_f"
					if awk -v dev="$_xp_dev" -v tag="$_xp_tag" -v mn="$_xp_min" -v cam="$_xp_cam" '
						BEGIN{inDev=0;ch=0;curCam=""}
						/<device[ \t]+name="/{if(match($0,/name="[^"]*"/)) inDev=(substr($0,RSTART+6,RLENGTH-7)==dev); print; next}
						/<camera[ \t]+id="[0-9]+"/{if(inDev&&match($0,/id="[0-9]+"/)) curCam=substr($0,RSTART+4,RLENGTH-5); print; next}
						{if(inDev&&(cam==""||cam=="all"||curCam==cam)){pat="^[ \t]*<"tag">[0-9]+</"tag">[ \t\r]*$"; if($0~pat){cur=$0;gsub(/[^0-9]/,"",cur);if(cur+0<mn+0)ch++}} print}
						END{exit(ch>0?0:3)}' "$_xp_f" 2>/dev/null; then _xp_need=$((_xp_need+1)); xp_emit changed needs_write unknown unknown
					else _xp_same=$((_xp_same+1)); xp_emit same floor_satisfied unknown unknown; fi
				done; IFS="$_oldifs"
				if [ "$_xp_any" = "0" ]; then xp_add missing no_morpho unknown unknown
				elif [ "$_xp_need" -gt 0 ]; then xp_count changed
				else xp_count same; fi
				;;
			add)
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then xp_add blocked risk_safe unknown unknown; continue; fi
				_xp_tdir="${_xp_rest%%\|*}"; _xp_fname="${_xp_rest#*\|}"; XP_TARGET="$_xp_tdir/$_xp_fname"
				if [ "$(xc_conf ENABLE_LIB false)" != "true" ]; then xp_add blocked switch_disabled unknown unknown; continue; fi
				_xp_src="$(xc_local_dir)/$_xp_fname"; [ -f "$_xp_src" ] || _xp_src="${MODDIR:-.}/assets/leica/$_xp_fname"
				if [ ! -f "$_xp_src" ] || [ ! -d "$_xp_tdir" ]; then xp_add missing missing_source_or_dir unknown unknown; continue; fi
				_xp_dst="$_xp_tdir/$_xp_fname"; xc_can_write "$_xp_tdir" 2>/dev/null || _xp_dst="${MODDIR:-.}/system${_xp_tdir}/$_xp_fname"
				XP_TARGET="$_xp_dst"
				if [ -f "$_xp_dst" ] && cmp -s "$_xp_src" "$_xp_dst"; then xp_add same content_same unknown unknown; else xp_add changed needs_write unknown unknown; fi
				;;
			copy)
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then xp_add blocked risk_safe unknown unknown; continue; fi
				_xp_src="$(xc_local_dir)/${_xp_rest%%\|*}"; _xp_dst="${_xp_rest#*\|}"; XP_TARGET="$_xp_dst"
				if [ "$(xc_conf ENABLE_LIB false)" != "true" ]; then xp_add blocked switch_disabled unknown unknown; continue; fi
				if [ ! -f "$_xp_src" ] || [ ! -d "$(dirname "$_xp_dst")" ]; then xp_add missing missing_source_or_dir unknown unknown; continue; fi
				if [ -f "$_xp_dst" ] && cmp -s "$_xp_src" "$_xp_dst"; then xp_add same content_same unknown unknown; else xp_add changed needs_write unknown unknown; fi
				;;
			raw) xp_add blocked raw_disabled unknown unknown ;;
			*) xp_add failed unknown_kind unknown unknown ;;
		esac
	done < "$_xp_file"
}

xc_plan_run() {
	_xp_name="$1"
	XP_R=0; XP_MORE=0; XP_ENTRY=0; XP_ROWS=0
	XP_PC=0; XP_PS=0; XP_PB=0; XP_PM=0; XP_PF=0; XP_PP=0; XP_EC=0; XP_ES=0; XP_EB=0; XP_EM=0; XP_EF=0; XP_EP=0
	XP_STACK=""
	case "$_xp_name" in ''|*/*|*..*|*' '*) printf '@XERR\t非法档位名: %s\n' "$(xc_detail_clean "$_xp_name")"; return 1;; esac
	if [ -z "$(xp_pfile "$_xp_name")" ]; then printf '@XERR\t档位不存在: %s\n' "$(xc_detail_clean "$_xp_name")"; return 1; fi
	XC_APPLY_ENHANCEMENT=0; XC_APPLY_ENHANCEMENT_KEY=""
	xp_profile "$_xp_name"
	while IFS=: read -r _xp_ek _xp_ep; do
		[ -n "$_xp_ek" ] || continue
		[ "$(xc_conf "$_xp_ek" false)" = "true" ] || continue
		if [ ! -f "${MODDIR:-.}/profiles/$_xp_ep/overrides.list" ]; then
			XC_APPLY_ENHANCEMENT=1; XC_APPLY_ENHANCEMENT_KEY="$_xp_ek"; XP_PROFILE="$_xp_ep"; XP_KIND=enhance; XP_TARGET="$_xp_ep"; XP_SUBKEY="-"; XP_WANT="-"
			xp_add missing missing_profile unknown unknown; continue
		fi
		XC_APPLY_ENHANCEMENT=1; XC_APPLY_ENHANCEMENT_KEY="$_xp_ek"; xp_profile "$_xp_ep"
	done <<EOF
$(xc_enhancement_pairs)
EOF
	XC_APPLY_ENHANCEMENT=0; XC_APPLY_ENHANCEMENT_KEY=""
	printf '@XKV\tpl_sum\tprimary\t%s\t%s\t%s\t%s\t%s\t%s\n' "$XP_PC" "$XP_PS" "$XP_PB" "$XP_PM" "$XP_PF" "$XP_PP"
	printf '@XKV\tpl_sum\tenhance\t%s\t%s\t%s\t%s\t%s\t%s\n' "$XP_EC" "$XP_ES" "$XP_EB" "$XP_EM" "$XP_EF" "$XP_EP"
	printf '@XKV\tpl_total\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$((XP_PC+XP_EC))" "$((XP_PS+XP_ES))" "$((XP_PB+XP_EB))" "$((XP_PM+XP_EM))" "$((XP_PF+XP_EF))" "$((XP_PP+XP_EP))" "$XP_ROWS" "$XP_MORE"
	return 0
}

# 应用报告渲染：只读 last_apply.tsv / last_apply_detail.tsv，固定字段白名单。
# 不读取日志、属性 dump、设备指纹、配置正文；未知行一律丢弃，不原样透传。
xc_apply_report_render() {
	printf '相机不摆烂 · 应用报告（固定白名单）\n'
	printf '生成时间：%s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
	printf '说明：本报告只含最近一轮应用摘要和逐条结果，不含原始日志、属性转储、设备标识或配置正文；它不是整机诊断包。\n\n'
	_xr_rep="$(xc_apply_report_path)"
	if [ -f "$_xr_rep" ]; then
		printf '[最近一轮摘要]\n'
		while IFS='|' read -r _xr_t _xr_a _xr_b _xr_c _xr_d _xr_e _xr_f _xr_g _xr_h _xr_i _xr_j; do
			case "$_xr_t" in
				run) printf '时间：%s  阶段：%s\n' "$(xc_detail_clean "$_xr_a")" "$(xc_detail_clean "$_xr_b")" ;;
				result)
					case "$_xr_a" in primary|enhance) ;; *) continue;; esac
					for _xr_n in "$_xr_d" "$_xr_e" "$_xr_f" "$_xr_g" "$_xr_h" "$_xr_i"; do case "$_xr_n" in ''|*[!0-9]*) _xr_n=0;; esac; done
					printf '%s  档位=%s  触发=%s  改值=%s 同值=%s 拦截=%s 缺项=%s 失败=%s 待合并=%s\n' "$_xr_a" "$(xc_detail_clean "$_xr_b")" "$(xc_detail_clean "$_xr_c")" "$_xr_d" "$_xr_e" "$_xr_f" "$_xr_g" "$_xr_h" "$_xr_i"
					;;
			esac
		done < "$_xr_rep"
	else
		printf '[最近一轮摘要]\n尚无应用摘要。\n'
	fi
	_xr_det="$(xc_detail_path)"
	printf '\n[逐条明细]\n'
	if [ ! -f "$_xr_det" ]; then
		printf '尚无逐条明细（可能是旧版本留下的摘要，或本轮尚未结束）。\n'
		return 0
	fi
	_xr_first="$(head -n 1 "$_xr_det" 2>/dev/null | tr -d '\r')"
	if [ "$_xr_first" != "#xcam-detail-v1" ]; then
		printf '明细账格式不识别或已损坏：不展示、不猜测。\n'; return 0
	fi
	_xr_bad="$(awk -F'\t' '
		NR==1{next}
		$1=="run"||$1=="truncated"||$1=="done"{next}
		$1=="entry" && NF==15 && ($5=="primary"||$5=="enhance") && $14 ~ /^(changed|same|blocked|missing|failed|pending)$/ {next}
		{bad++}
		END{print bad+0}' "$_xr_det" 2>/dev/null)"
	if [ "${_xr_bad:-0}" != "0" ]; then
		printf '明细账含坏行（%s 行），整份明细降级为不可用，避免误导。\n' "$_xr_bad"
		return 0
	fi
	_xr_done="$(awk -F'\t' '$1=="done" && NF==3 {d=$0} END{print d}' "$_xr_det" 2>/dev/null)"
	[ -n "$_xr_done" ] || printf '注意：本轮未正常收尾（没有 done 尾标），以下只是已落下的部分，可能不完整。\n'
	awk -F'\t' '
		$1=="truncated"{printf "注意：明细超过 2000 行上限，另有 %s 行未记录。\n",$3}
		$1=="entry"{printf "[%s] %s/%s%s  目标=%s  键=%s  期望=%s  旧=%s  新=%s  结果=%s  原因=%s\n",$4,$5,$6,($7!="-"?("/"+$7):""),$9,$10,$11,$12,$13,$14,$15}
	' "$_xr_det" 2>/dev/null
	return 0
}

xc_apply_report_export() {
	_xe_dir="${XCAM_SDCARD:-/sdcard}"
	[ -d "$_xe_dir" ] || { xc_err "导出目录不存在: $_xe_dir"; return 1; }
	_xe_out="$_xe_dir/xcam-apply-report-$(date '+%Y%m%d-%H%M%S' 2>/dev/null).txt"
	if xc_apply_report_render > "$_xe_out" 2>/dev/null; then
		printf '%s\n' "$_xe_out"
		return 0
	fi
	rm -f "$_xe_out" 2>/dev/null
	xc_err "应用报告写入失败: $_xe_out"
	return 1
}
