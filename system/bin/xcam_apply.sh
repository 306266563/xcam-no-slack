#!/system/bin/sh
# 相机不摆烂 - 应用/回滚引擎。被 service.sh（开机自动）与 xcamctl（手动）共用，依赖 xcam_common.sh 已 source。
# 所有 source 本文件的调用点都必须写带引号的路径，否则模块目录含空格会直接启动失败。

XC_MODSTATE="${MODDIR:-.}/run/state"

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
	_xc_requested_profile="$1"
	[ -n "$_XC_APPLIED_LAYERS" ] || _XC_APPLIED_LAYERS="|"
	case "$_XC_APPLIED_LAYERS" in *"|$_xc_requested_profile|"*) return 0 ;; esac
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
		_line="$(printf '%s' "$_line" | tr -d '\r\n')"
		# 去掉尾随空白（含全角空格），避免手写档位时多敲一个空格就失效
		while :; do
			case "$_line" in
				*' '|*'	') _line="${_line%?}" ;;
				*) break ;;
			esac
		done
		case "$_line" in ''|'#'*) continue ;; esac
		_kind="${_line%%|*}"
		_rest="${_line#*|}"
		# kind 再做一次归一，防御"竖线前后多了空格"这类手滑
		_kind="$(printf '%s' "$_kind" | tr -d '[:space:]')"
		case "$_kind" in
			prop)
				_key="${_rest%%|*}"; _val="${_rest#*|}"
				[ "$(xc_conf ENABLE_PROPS true)" = "true" ] || continue
				xc_setprop "$_key" "$_val" && _n=$((_n + 1))
				;;
			prop-if-exists)
				# 只在本机已有该属性时写，专为 MTK 设计（没有公开键名清单，避免编造）。
				# 返回 2=跳过（不算失败）1=写入失败。
				_key="${_rest%%|*}"; _val="${_rest#*|}"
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
				_key="${_rest%%|*}"; _val="${_rest#*|}"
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
				_dir="${_rest%%|*}"; _rest="${_rest#*|}"
				_glob="${_rest%%|*}"; _rest="${_rest#*|}"
				_key="${_rest%%|*}"; _val="${_rest#*|}"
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
				_tdir="${_rest%%|*}"; _rest="${_rest#*|}"
				_tglob="${_rest%%|*}"; _rest="${_rest#*|}"
				_tdelta="${_rest%%|*}"; _tcap="${_rest#*|}"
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
				_xtag="${_rest%%|*}"; _rest2="${_rest#*|}"
				_xmin="${_rest2%%|*}"
				# 第 4 参不存在时 ${_rest2#*|} 会等于原串，据此判断
				if [ "$_rest2" = "${_rest2#*|}" ]; then
					_xscope=""
				else
					_xscope="${_rest2#*|}"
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
				_tdir="${_rest%%|*}"; _fname="${_rest#*|}"
				[ "$(xc_conf ENABLE_LIB false)" = "true" ] || {
					xc_debug "ENABLE_LIB=false，跳过 add $_fname"
					continue
				}
				_src="$(xc_local_dir)/$_fname"
				if [ -f "$_src" ] && [ -d "$_tdir" ]; then
					xc_write_atomic "$_src" "$_tdir/$_fname" && { xc_info "install $_fname -> $_tdir"; _n=$((_n + 1)); }
				else
					xc_warn "add 跳过（缺文件或目录）: $_src -> $_tdir"
				fi
				;;
			copy)
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 copy: $_line"
					continue
				fi
				_src="$(xc_local_dir)/${_rest%%|*}"
				_dst="${_rest#*|}"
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
				xc_warn "未知指令: $_kind"
				;;
		esac
	done < "$_pfile"

	# 摘要只由最外层调用打印；继承链每层各打一遍会重复。
	if [ "$_XC_DEPTH" = "1" ]; then
		if [ "$XC_APPLY_NO_STATE" != "1" ]; then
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
		if command -v xc_camera_health >/dev/null 2>&1 && ! xc_camera_health 2>/dev/null; then
			command -v xc_fuse_trip >/dev/null 2>&1 && xc_fuse_trip
		else
			# HAL 正常：清零计数，避免偶发失败攒成误熔断。
			command -v xc_fuse_reset >/dev/null 2>&1 && xc_fuse_reset
		fi
	fi
	_XC_APPLIED_LAYERS="$_XC_APPLIED_LAYERS$_xc_requested_profile|"
	_XC_DEPTH=$((_XC_DEPTH - 1))
	return 0
}


xc_profile_file() {
	_xc_pf_name="$1"
	case "$_xc_pf_name" in ''|*/*|*..*|*[!A-Za-z0-9._-]*) return 1 ;; esac
	for _xc_pf_candidate in "$MODDIR/profiles/$_xc_pf_name/overrides.list" "$MODDIR/config/profiles/$_xc_pf_name/overrides.list"; do
		if [ -f "$_xc_pf_candidate" ]; then printf '%s' "$_xc_pf_candidate"; return 0; fi
	done
	return 1
}

xc_profile_chain() {
	_xc_chain_current="$1"
	_xc_chain_tmp="$MODDIR/run/.profile-chain.$$"
	_xc_chain_seen=":"
	: > "$_xc_chain_tmp" || return 1
	while [ -n "$_xc_chain_current" ]; do
		case "$_xc_chain_current" in ''|*/*|*..*|*[!A-Za-z0-9._-]*)
			xc_err "非法 profile 名: $_xc_chain_current"
			rm -f "$_xc_chain_tmp"
			return 1 ;;
		esac
		case "$_xc_chain_seen" in *":$_xc_chain_current:"*)
			xc_err "profile 继承循环: $_xc_chain_current"
			rm -f "$_xc_chain_tmp"
			return 1 ;;
		esac
		_xc_chain_path="$(xc_profile_file "$_xc_chain_current")" || {
			xc_err "profile 不存在: $_xc_chain_current"
			rm -f "$_xc_chain_tmp"
			return 1
		}
		printf '%s\n' "$_xc_chain_current" >> "$_xc_chain_tmp"
		_xc_chain_seen="$_xc_chain_seen$_xc_chain_current:"
		_xc_chain_base="$(dirname "$_xc_chain_path")/base"
		_xc_chain_current=""
		if [ -f "$_xc_chain_base" ]; then
			_xc_chain_current="$(awk 'NF && $1 !~ /^#/ {gsub(/\r/, ""); print $1; exit}' "$_xc_chain_base")"
		fi
	done
	awk '{ line[NR]=$0 } END { for (i=NR; i>0; i--) print line[i] }' "$_xc_chain_tmp"
	rm -f "$_xc_chain_tmp"
}


xc_rollback() {
	_broot="$MODDIR/run/backup"
	_seen="$MODDIR/run/.rollback-seen.$$"
	_restored=0
	_removed=0
	_failed=0
	: > "$_seen" || return 1
	if [ -d "$_broot" ]; then
		for _dir in "$_broot"/*; do
			[ -d "$_dir" ] || continue
			if [ -f "$_dir/index.txt" ]; then
				while IFS= read -r _orig; do
					case "$_orig" in /*) ;; *) _failed=$((_failed + 1)); continue ;; esac
					grep -Fxq "$_orig" "$_seen" 2>/dev/null && continue
					printf '%s\n' "$_orig" >> "$_seen"
					_bak="$_dir/root$_orig"
					if [ ! -f "$_bak" ]; then
						xc_warn "备份缺失，保留回滚记录: $_orig"
						_failed=$((_failed + 1))
						continue
					fi
					if [ -d "$(dirname "$_orig")" ] && cp -af "$_bak" "$_orig" 2>/dev/null; then
						_restored=$((_restored + 1))
						xc_info "还原 $_orig"
					else
						xc_warn "还原失败，保留备份: $_orig"
						_failed=$((_failed + 1))
					fi
				done < "$_dir/index.txt"
			fi
			if [ -f "$_dir/missing.txt" ]; then
				while IFS= read -r _orig; do
					case "$_orig" in /*) ;; *) _failed=$((_failed + 1)); continue ;; esac
					grep -Fxq "$_orig" "$_seen" 2>/dev/null && continue
					printf '%s\n' "$_orig" >> "$_seen"
					if [ -e "$_orig" ]; then
						if rm -f "$_orig" 2>/dev/null; then
							_removed=$((_removed + 1))
						else
							xc_warn "新建文件删除失败: $_orig"
							_failed=$((_failed + 1))
						fi
					fi
				done < "$_dir/missing.txt"
			fi
		done
	fi
	rm -f "$_seen"
	xc_restore_props || _failed=$((_failed + 1))
	rm -rf "$MODDIR/system/vendor" "$MODDIR/system/odm" "$MODDIR/system/system" 2>/dev/null
	rm -f "$MODDIR/run/overlay.stamp" "$MODDIR/run/pending_check" 2>/dev/null
	: > "$MODDIR/run/thermal.applied" 2>/dev/null
	if [ "$XC_ROLLBACK_KEEP_ENABLED" != "1" ]; then
		xc_conf_set ENABLE false
		: > "$MODDIR/disable"
	fi
	rm -f "$XC_MODSTATE" 2>/dev/null
	if [ -f "$MODDIR/run/applied.conf" ]; then
		awk '!/^ACTIVE_PROFILE=/' "$MODDIR/run/applied.conf" > "$MODDIR/run/applied.conf.tmp" &&
			mv -f "$MODDIR/run/applied.conf.tmp" "$MODDIR/run/applied.conf"
	fi
	if [ "$_failed" -eq 0 ]; then
		rm -rf "$_broot" 2>/dev/null
		xc_info "回滚完成：还原文件 $_restored 个，移除新建文件 $_removed 个"
		return 0
	fi
	xc_err "回滚未完全成功（$_failed 项失败）；模块已停用，备份保留在 $_broot"
	return 1
}

# 应用"可选增强档"里被打开的项。开关在 config/xcam.conf / run/applied.conf 里，默认全关，
# 在基础档之后叠加 —— 顺序有意义，增强档可能覆盖基础档的值。
# 做成开关而不是让用户记档位名：没人该为了开一个功能去记 perf-thermal 这种内部名字。
# 每个档位按 prop-if-exists / 目录探测方式写，本机没对应键或文件时自动跳过并计入跳过数，不假成功。
xc_apply_enhancements() {
	_any=0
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
		"ENABLE_PERF_CAMERA:perf-camera"
	do
		_key="${_pair%%:*}"
		_prof="${_pair#*:}"
		[ "$(xc_conf "$_key" false)" = "true" ] || continue
		[ -f "${MODDIR:-.}/profiles/$_prof/overrides.list" ] || {
			xc_warn "增强档 $(_key) 已开，但找不到档位文件 $(_prof)"
			continue
		}
		xc_info "应用增强档（来自 $_key）: $_prof"
		XC_APPLY_NO_STATE=1
		if ! xc_apply_profile "$_prof"; then
			unset XC_APPLY_NO_STATE
			return 1
		fi
		unset XC_APPLY_NO_STATE
		_any=1
	done
	# thermal 记账落盘。等全部档位记完账才知道该按哪个量改（同一文件可能被 4 度和 6 度同时盯上）。
	command -v xc_thermal_commit >/dev/null 2>&1 && xc_thermal_commit
	[ "$_any" = "1" ] || xc_debug "没有打开的可选增强档"
	return 0
}