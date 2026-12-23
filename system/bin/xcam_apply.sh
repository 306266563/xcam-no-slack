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

xc_apply_profile() {
	# 确保 applied.conf 顶部始终有那段"档位怎么选"的说明。
	# 幂等：已存在说明就不重复写。这样用户换档位后打开文件仍能看到指引。
	command -v xc_conf_doc >/dev/null 2>&1 && XC_CONF_APPLIED="${XC_CONF_APPLIED:-${MODDIR:-.}/run/applied.conf}" xc_conf_doc
	_prof="$1"
	_pfile=""
	for _c in "${MODDIR:-.}/profiles/$_prof/overrides.list" \
	          "${MODDIR:-.}/config/profiles/$_prof/overrides.list"
	do
		[ -f "$_c" ] && { _pfile="$_c"; break; }
	done
	if [ -z "$_pfile" ]; then
		xc_err "profile 不存在: $_prof"
		return 1
	fi
	xc_info "应用 profile: $_prof ($_pfile)"

	# 继承：profiles/<name>/base 里可以写父 profile 名，先应用父、再应用本档覆盖。
	# 用 _XC_APPLY_STACK 防止 A->B->A 这种环。
	_basef="$(dirname "$_pfile")/base"
	_XC_DEPTH=$(( ${_XC_DEPTH:-0} + 1 ))
	if [ -f "$_basef" ]; then
		_base="$(grep -vE '^[[:space:]]*(#|$)' "$_basef" 2>/dev/null | head -n 1 | tr -d ' \r')"
		case ":${_XC_APPLY_STACK:-}:" in
			*":$_base:"*) xc_warn "profile 继承出现环，忽略 base=$_base" ;;
			*)
				if [ -n "$_base" ]; then
					xc_info "  继承 base: $_base"
					_XC_APPLY_STACK="${_XC_APPLY_STACK:-}${_XC_APPLY_STACK:+:}$_prof"
					xc_apply_profile "$_base"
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

	_n=0
	_skipped=0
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
		case "$_kind" in
			prop)
				_key="${_rest%%\|*}"; _val="${_rest#*\|}"
				[ "$(xc_conf ENABLE_PROPS true)" = "true" ] || continue
				xc_setprop "$_key" "$_val" && _n=$((_n + 1))
				;;
			prop-if-exists)
				# 只在本机已有该属性时写，专为 MTK 设计（没有公开键名清单，避免编造）。
				# 返回 2=跳过（不算失败）1=写入失败。
				_key="${_rest%%\|*}"; _val="${_rest#*\|}"
				[ "$(xc_conf ENABLE_PROPS true)" = "true" ] || continue
				xc_setprop_if_exists "$_key" "$_val"
				case "$?" in
					0) _n=$((_n + 1)) ;;
					2) _skipped=$((_skipped + 1)) ;;
				esac
				;;
			prop-set)
				# 不存在也写，但只写内存（resetprop），断电即消失。
				# 与 prop-if-exists 的区别：后者适合"确认存在才动"的保守场景（MTK 无公开键名清单）；
				# 本指令适合 persist.vendor.camera.* 这类 HAL 自己读的键 —— 它们本来不在系统属性里，
				# 等 HAL 读才有值，用 if-exists 会让档位形同虚设。风险仍为零：resetprop 不碰磁盘属性区。
				_key="${_rest%%\|*}"; _val="${_rest#*\|}"
				[ "$(xc_conf ENABLE_PROPS true)" = "true" ] || continue
				xc_setprop_soft "$_key" "$_val" && _n=$((_n + 1))
				;;
			file)
				# 风险门控：RISK_LEVEL=safe 时完全跳过所有文件改动，一个字节都不写进 /vendor。
				# 属性层不受影响（不碰磁盘）。
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 file| 改动: $_line"
					continue
				fi
				# DIR|GLOB|KEY|VALUE —— 先数字段。少写一个竖线会让四个参数整体错位，
				# 落到错的目录/键上且不报错。自定义档位是手写的，lint 只在打包时跑，所以这里必须挡住。
				_nf="$(printf '%s' "$_rest" | awk -F'|' '{print NF}')"
				if [ "$_nf" != "4" ]; then
					xc_warn "file| 字段数不对（需要 4 段 DIR|GLOB|KEY|VALUE，实际 $_nf 段），跳过: $_line"
					_skipped=$((_skipped + 1))
					continue
				fi
				_dir="${_rest%%\|*}"; _rest="${_rest#*\|}"
				_glob="${_rest%%\|*}"; _rest="${_rest#*\|}"
				_key="${_rest%%\|*}"; _val="${_rest#*\|}"
				[ "$(xc_conf ENABLE_XML true)" = "true" ] || { _skipped=$((_skipped + 1)); continue; }
				[ -d "$_dir" ] || { xc_debug "目录不存在，跳过: $_dir"; _skipped=$((_skipped + 1)); continue; }
				xc_patch_override "$_dir" "$_glob" "$_key" "$_val" && _n=$((_n + 1))
				;;
			thermal-raise)
				# thermal-raise|DIR|GLOB|抬高量|上限 —— 抬高 thermal 里的 CPU 降频阈值，
				# 让相机处理时不被过早砍频。thermal 是 INI 风格（[节] + "键 值"）不是 key=value，
				# 所以单独一种指令。安全约束：只改 set_point 不碰 thresholds（电池/LCD/热插拔等系统保护）、
				# 只抬不降、不超上限。
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 thermal-raise: $_line"
					continue
				fi
				_nf="$(printf '%s' "$_rest" | awk -F'|' '{print NF}')"
				if [ "$_nf" != "4" ]; then
					xc_warn "thermal-raise 字段数不对（需要 4 段 DIR|GLOB|抬高量|上限，实际 $_nf 段），跳过"
					_skipped=$((_skipped + 1))
					continue
				fi
				_tdir="${_rest%%\|*}"; _rest="${_rest#*\|}"
				_tglob="${_rest%%\|*}"; _rest="${_rest#*\|}"
				_tdelta="${_rest%%\|*}"; _tcap="${_rest#*\|}"
				case "$_tdelta$_tcap" in
					*[!0-9]*|'')
						xc_warn "thermal-raise 的抬高量/上限必须是数字，跳过"
						_skipped=$((_skipped + 1))
						continue
						;;
				esac
				[ "$(xc_conf ENABLE_XML true)" = "true" ] || { _skipped=$((_skipped + 1)); continue; }
				[ -d "$_tdir" ] || { xc_debug "目录不存在，跳过: $_tdir"; _skipped=$((_skipped + 1)); continue; }
				_hit=0
				for _tf in "$_tdir"/$_tglob ; do
					[ -f "$_tf" ] || continue
					_hit=1
					# 先记账不立刻改：同一文件一轮可能被多个档位盯上（perf-thermal 4 度、video-stable 6 度），
					# 落盘交给 xc_thermal_commit 按最大值改一次。不能边收边改：52000 遇上 +4000 会因超上限
					# 跳过，拆成 +4000 再 +2000 却会改成 54000 —— 同一条步进规则分两次走结果不同。
					if command -v xc_thermal_plan >/dev/null 2>&1; then
						xc_thermal_plan "$_tf" "$_tdelta" "$_tcap"
						xc_info "thermal 待抬高 ${_tdelta}（上限 ${_tcap}）: $_tf"
						_n=$((_n + 1))
					else
						xc_patch_thermal "$_tf" "$_tdelta" "$_tcap"
						case "$?" in
							0) xc_info "thermal 阈值抬高 ${_tdelta}（上限 ${_tcap}）: $_tf"; _n=$((_n + 1)) ;;
							3) xc_debug "thermal 阈值已达标，未改: $_tf" ;;
							# 二进制配置（thermal-engine-sdm845-camera.conf 这类）无法按行改写，
							# 必须如实说"本档对它无效"，不能让它混进"已达标"里假装成功。
							4) xc_warn "thermal 配置是二进制（非文本），本档对它无效: $_tf" ;;
							*) xc_warn "thermal 修改失败: $_tf" ;;
						esac
					fi
				done
				[ "$_hit" = "1" ] || { xc_debug "没有匹配的 thermal 配置"; _skipped=$((_skipped + 1)); }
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

				# min 写 auto = 按本机机型/世代查 config/night-floors.list，每台机器用自己的值。
				if [ "$_xmin" = "auto" ]; then
					_xmin="$(xc_night_floor "$_xtag" 2>/dev/null)"
					if [ -z "$_xmin" ]; then
						xc_debug "xml-floor-auto: 本机 $_xtag 在表里标记为不动，跳过"
						_skipped=$((_skipped + 1))
						continue
					fi
				fi
				# 数值校验：写错值必须报错，不能带着垃圾去改文件
				case "$_xmin" in
					''|*[!0-9]*)
						xc_warn "xml-floor-auto: 最小值必须是数字或 auto（收到 '$_xmin'），跳过: $_line"
						_skipped=$((_skipped + 1))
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
					_skipped=$((_skipped + 1))
					continue
				fi
				if [ -n "$_xscope" ] && [ "$_xscope" != "all" ] && [ "$_xscope" != "全部" ] && [ -z "$_xcam" ]; then
					xc_warn "xml-floor-auto: 范围 '$_xscope' 解析不出 camera id（焦距信息不可读时如此），跳过: $_line"
					xc_warn "  可先跑 xcamctl cams 看各摄像头角色，或直接写 ID（如 |0）"
					_skipped=$((_skipped + 1))
					continue
				fi

				_xdev="$(xc_device_code 2>/dev/null)"
				if [ -z "$_xdev" ]; then
					xc_warn "xml-floor-auto: 拿不到机型代号，跳过"
					continue
				fi
				_files="$(xc_morpho_find_all 2>/dev/null)"
				if [ -z "$_files" ]; then
					xc_debug "xml-floor-auto: 本机没有 morpho 低光配置，跳过"
					_skipped=$((_skipped + 1))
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
							_skipped=$((_skipped + 1))
							continue
						fi
					fi
				fi
				for _xf in $_files ; do
					xc_patch_xml_floor "$_xf" "$_xdev" "$_xtag" "$_xmin" "$_xcam" && _n=$((_n + 1))
				done
				;;
			add)
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 add: $_line"
					continue
				fi
				_tdir="${_rest%%\|*}"; _fname="${_rest#*\|}"
				[ "$(xc_conf ENABLE_LIB false)" = "true" ] || {
					xc_debug "ENABLE_LIB=false，跳过 add $_fname"
					continue
				}
				_src="$(xc_local_dir)/$_fname"
				# 源先找 local/，再回退随包资源 assets/leica/（local/ 不进包）
				[ -f "$_src" ] || _src="${MODDIR:-.}/assets/leica/$_fname"
				if [ -f "$_src" ] && [ -d "$_tdir" ]; then
					if xc_can_write "$_tdir" 2>/dev/null; then
						xc_write_atomic "$_src" "$_tdir/$_fname" && { xc_info "install $_fname -> $_tdir"; _n=$((_n + 1)); }
					else
						# 只读分区（/vendor 多为 EROFS）不硬写，改写进模块叠加层，magic mount 开机盖上。
						_ov="${MODDIR:-.}/system${_tdir}/$_fname"
						mkdir -p "$(dirname "$_ov")" 2>/dev/null
						xc_write_atomic "$_src" "$_ov" && { xc_info "install (叠加层，重启生效) $_fname -> $_tdir"; _n=$((_n + 1)); }
					fi
				else
					xc_warn "add 跳过（缺文件或目录）: $_src -> $_tdir"
				fi
				;;
			copy)
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 copy: $_line"
					continue
				fi
				_src="$(xc_local_dir)/${_rest%%\|*}"
				_dst="${_rest#*\|}"
				[ "$(xc_conf ENABLE_LIB false)" = "true" ] || { xc_debug "ENABLE_LIB=false，跳过 copy"; continue; }
				if [ -f "$_src" ] && [ -d "$(dirname "$_dst")" ]; then
					xc_write_atomic "$_src" "$_dst" && { xc_info "copy $_src -> $_dst"; _n=$((_n + 1)); }
				else
					xc_warn "copy 跳过（缺文件或目录）: $_src -> $_dst"
				fi
				;;
			raw)
				xc_warn "raw 指令已忽略（安全策略）。如需执行请直接编辑 profile 并自行确认：$_rest"
				;;
			*)
				xc_warn "未知指令: $_kind（原文: $_line）"
				;;
		esac
	done < "$_pfile"

	# 摘要只由最外层调用打印；继承链每层各打一遍会重复。
	if [ "$_XC_DEPTH" = "1" ]; then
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
		xc_info "profile $_prof 应用完成，生效条目 $_n，跳过 $_skipped 条（本机无此键/文件/字段有误，详见上面各条警告）"
		# 计数只算本档，不包含继承条目，所以在带继承的档位上要说明。
		printf '\n'
		printf '  已生效：%s 条（本档位自己的条目）\n' "$_n"
		if [ "$_skipped" -gt 0 ]; then
			printf '  已跳过：%s 条（本机没有对应的键/文件，属正常）\n' "$_skipped"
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
			printf '  另含继承：%s（它的条目单独计入，见上方日志）\n' "$_XC_BASE_OF"
		fi
		if [ "$_n" -eq 0 ]; then
			printf '\n'
			printf '  这个档位在本机没有可改的东西。常见原因：\n'
			printf '    · 键/文件不存在（换机型的档位用在本机上了）\n'
			printf '    · 风险等级为 safe（改配置需要 xcamctl risk file）\n'
			printf '    · 分区只读（需要 xcamctl overlay build 后重启）\n'
			printf '  用 xcamctl scan keys 可以看本机真实有哪些键。\n'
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
	for _pair in \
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
		_key="${_pair%%:*}"
		_prof="${_pair#*:}"
		[ "$(xc_conf "$_key" false)" = "true" ] || continue
		[ -f "${MODDIR:-.}/profiles/$_prof/overrides.list" ] || {
			xc_warn "增强档 $(_key) 已开，但找不到档位文件 $(_prof)"
			continue
		}
		xc_info "应用增强档（来自 $_key）: $_prof"
		# 临时导出给整条继承链（如 leica-m9 -> leica-theme），只禁止写主档位，不改变应用内容。
		XC_APPLY_ENHANCEMENT=1 xc_apply_profile "$_prof"
		_any=1
	done
	# thermal 记账落盘。等全部档位记完账才知道该按哪个量改（同一文件可能被 4 度和 6 度同时盯上）。
	command -v xc_thermal_commit >/dev/null 2>&1 && xc_thermal_commit
	[ "$_any" = "1" ] || xc_debug "没有打开的可选增强档"
	return 0
}
