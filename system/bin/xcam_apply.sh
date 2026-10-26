#!/system/bin/sh
# ============================================================================
#  相机不摆烂 - 应用/回滚引擎
#  被 service.sh（开机自动）与 xcamctl（手动）共用。
#  依赖 xcam_common.sh 已 source。
#
#  注意：所有 source 本文件的调用点都必须写带引号的路径，
#        否则模块目录含空格时会直接启动失败。
# ============================================================================

XC_MODSTATE="${MODDIR:-.}/run/state"

# ---------------------------------------------------------------------------
# profile 行格式（| 分隔，每行一条）
#
#   prop|KEY|VALUE             注入属性（resetprop，改内存，可热撤销）
#   prop-set|KEY|VALUE         属性不存在也写。用于相机 HAL 自读的键：
#                              它们本来不在系统属性里，用 prop-if-exists
#                              会永远不写。仍只改内存，重启即消失
#   prop-if-exists|KEY|VALUE   只在本机已有该属性时写。用于键名无公开清单
#                              的场景（典型是 MTK）—— 不编造键名
#   file|DIR|GLOB|KEY|VALUE    就地改厂商配置（改前备份，可精确还原）；
#                              RISK_LEVEL=safe 时整条跳过
#   add|目标目录|文件名         安装 local/ 下的同名文件；
#                              需 ENABLE_LIB=true 且 RISK_LEVEL≠safe
#   copy|源|目标               直接复制文件（高风险），受上述同样门控
#   raw|命令                   逃生舱，默认忽略（安全策略）
#
# 行首缩进、行尾 \r、冒号后空格都会归一化，手写档位不易出错。
# ---------------------------------------------------------------------------

xc_local_dir() { printf '%s' "${MODDIR:-.}/local"; }

# ---------------------------------------------------------------------------
# 选档：按优先级挑最合适的档位
#   device-<代号>（本机专属）→ soc-<世代> → platform-<平台> → safe-defaults
#
# 放在公共库而不是 xcamctl 里，是因为 xcam-overlay / xcamweb 也需要它。
# 注意：安装时自动生成的 device-* 是空模板（带 XCAM_EMPTY_TEMPLATE 标记），
#       不能因为它存在就把已经验证过的 soc-*/platform-* 档顶掉。
# ---------------------------------------------------------------------------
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
					# shell 函数没有局部作用域：上面这次递归把 _prof / _pfile 改成了
					# 父档位的值，直接往下用就会把父档位名当成用户选中的档位。
					# 实测症状：apply device-xaga 之后 run/state 里写的是 safe-defaults。
					# 位置参数是每次调用各自独立的，从 $1 重新取最可靠。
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
		# --- 行规范化 ---------------------------------------------------
		# 必须做这一步，否则一处 CRLF 就会让整份档位静默失效：
		#   带 \r 的行会被读成 "file\r"，匹配不上下面任何分支 →
		#   既报"未知指令"，又因为 kind 匹配不上而全部跳过 → 生效条目 0。
		# 这个组合症状在设备上极难定位，所以在这里一次性挡掉。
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
				# 只在"本机已有该属性"时写入。专为 MTK 设计：
				# MTK 侧没有公开的键名清单，靠这个避免编造键名。
				# 返回 2 = 跳过（不算失败），1 = 写入失败。
				_key="${_rest%%|*}"; _val="${_rest#*|}"
				[ "$(xc_conf ENABLE_PROPS true)" = "true" ] || continue
				xc_setprop_if_exists "$_key" "$_val"
				case "$?" in
					0) _n=$((_n + 1)) ;;
					2) _skipped=$((_skipped + 1)) ;;
				esac
				;;
			prop-set)
				# 属性不存在也写入 —— 但只写内存（resetprop），断电即消失。
				#
				# 与 prop-if-exists 的区别（这个区别很关键）：
				#   prop-if-exists : 本机已存在该属性才写。
				#                    适合"确认存在才动"的保守场景（如 MTK，
				#                    键名无公开清单，不编造）。
				#   prop-set       : 不存在也写。
				#                    适合 persist.vendor.camera.* 这类
				#                    相机 HAL 自己读取的键 —— 它们本来就不
				#                    在系统属性里，等 HAL 读才有值。用 if-exists
				#                    会导致"永远不写、档位形同虚设"。
				#
				# 风险仍然为零：resetprop 只改内存，不碰磁盘属性区。
				_key="${_rest%%|*}"; _val="${_rest#*|}"
				[ "$(xc_conf ENABLE_PROPS true)" = "true" ] || continue
				xc_setprop_soft "$_key" "$_val" && _n=$((_n + 1))
				;;
			file)
				# ⚠ 风险门控：RISK_LEVEL=safe 时完全跳过所有文件改动。
				# 这不是提示而是硬约束 —— 用户选"只要稳"时，模块就必须
				# 一个字节都不写进 /vendor。属性层不受影响（不碰磁盘）。
				if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
					xc_debug "RISK_LEVEL=safe，跳过 file| 改动: $_line"
					continue
				fi
				# DIR|GLOB|KEY|VALUE
				#
				# 先数字段：少写一个竖线会让四个参数整体错位，
				# 结果是往错位的目录/键上写，且不报错。
				# 自定义档位是手写的，所以这里必须挡住 ——
				# 不能只靠 lint，lint 只在打包时跑，用户改完档位直接生效。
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
				# thermal-raise|DIR|GLOB|抬高量|上限
				#
				# 抬高 thermal 配置里的 CPU 降频阈值，让相机处理时不被过早砍频。
				# thermal 配置是 INI 风格（[节名] + "键 值"），不是 key=value，
				# 所以单独一种指令，不走 file|。
				#
				# 安全约束：只改 set_point（CPU 降频触发点），不碰 thresholds
				# （电池/LCD/热插拔等系统保护）；只抬高不降低；不超过上限。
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
					# 不立刻改，先记账。同一文件一轮里可能被多个档位盯上
					# （perf-thermal 抬 4 度、video-stable 抬 6 度），
					# 真正落盘留给 xc_thermal_commit，按最大的那个量改一次。
					# 为什么不能边收边改：set_point 52000 遇上 +4000 会因超上限
					# 跳过，遇上 +6000 也跳过，但分成 4000+2000 两步就会改成 54000 ——
					# 同一条步进规则分两次走结果不同，所以只能一次性按最大值改。
					if command -v xc_thermal_plan >/dev/null 2>&1; then
						xc_thermal_plan "$_tf" "$_tdelta" "$_tcap"
						xc_info "thermal 待抬高 ${_tdelta}（上限 ${_tcap}）: $_tf"
						_n=$((_n + 1))
					else
						xc_patch_thermal "$_tf" "$_tdelta" "$_tcap"
						case "$?" in
							0) xc_info "thermal 阈值抬高 ${_tdelta}（上限 ${_tcap}）: $_tf"; _n=$((_n + 1)) ;;
							3) xc_debug "thermal 阈值已达标，未改: $_tf" ;;
							*) xc_warn "thermal 修改失败: $_tf" ;;
						esac
					fi
				done
				[ "$_hit" = "1" ] || { xc_debug "没有匹配的 thermal 配置"; _skipped=$((_skipped + 1)); }
				;;
			xml-floor-auto)
				# xml-floor-auto|标签|最小值[|范围]
				#
				# 与 xml-floor 的区别：不写文件路径。
				# 运行时用 xc_morpho_find_all 发现本机全部同族 morpho 配置文件，
				# 逐个应用下限。所以它对任何机型都成立 —— 不管文件叫
				# morpho_lowlight4.0.xml 还是 5.0、也不管有几份。
				#
				# 这是"借鉴一台机器、推广到所有机器"的正确做法：
				#   MIX 2S 上实测到的是 4.0 + adrc_high 两份，
				#   但发现逻辑不该依赖这个结论 —— 该发现就发现。
				#
				# ---- 第 4 个参数：范围（可选）--------------------------------
				#   省略 / all / 全部  = 全部摄像头（原行为）
				#   主摄 / wide / 长焦 / 前置 … = 只改该角色的摄像头
				#   0 / 1 / 2 …        = 直接按 morpho 里的 camera id
				#
				# 这就是把 `xcamctl night-tune apply <帧数> <降噪> <范围>` 那套
				# 按摄像头定向修改搬进档位文件 —— 好处是：
				#   · 可以写进 profile，跟着档位一起应用/回滚（无需记命令）
				#   · 可以一次针对多颗摄像头写不同值（命令一次只能一个范围）
				#   · 进 git / 进包，可复查、可 diff
				#
				# ⚠ 角色名需要先能算出 camera id（依赖 dumpsys 焦距信息）。
				#   算不出来就明确报错跳过，不猜、也不静默当"全部"处理 ——
				#   静默按全部处理会把用户只想改一颗的意图扩大到所有摄像头。
				#
				# 同样受 RISK_LEVEL=safe 硬拦截。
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

				# min 写 auto = 按本机机型/世代查 config/night-floors.list。
				# 这是"每台机器用自己的值"的落点：MIX 2S 用实测值，
				# 别的机型落到各自世代或全局的保守值。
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
				# 指定了范围就校验目标 camera id 真的存在于 morpho 里。
				# 为什么：morpho 的 id 与 dumpsys 的 id 可能不是同一套编号
				# （实测 MIX 2S：morpho 只有 0/1，dumpsys 报 4 后摄 + 1 前摄）。
				# 不校验就会打到一个不存在的段上 —— 静默无效。
				# fail-open：读不到 id 列表时放行（不用检查把功能弄坏）。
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

	# 只有最外层调用才写状态、才打摘要。
	# 以前只有写状态做了这层判断，摘要没做 —— 于是继承链有几层就打几遍，
	# 实测 xaga 上同一段摘要刷了三次。
	if [ "$_XC_DEPTH" = "1" ]; then
		printf '%s' "$_prof" > "$XC_MODSTATE"
		xc_conf_set ACTIVE_PROFILE "$_prof"
		xc_info "profile $_prof 应用完成，生效条目 $_n，跳过 $_skipped 条（本机无此键/文件/字段有误，详见上面各条警告）"
		# 摘要打到 stdout —— 原先只进日志文件，用户在终端里
		# 敲完 xcamctl apply 看到的是一片空白，不知道生没生效。
		# 生效 0 条时必须说清原因，否则用户会以为模块坏了。
		# 带继承的档位要说明白：数字是本档自己改了几条，父档位另算。
		# 否则 perf-camera 这种「自己有 4 条、其余靠继承」的档位，
		# 在本机没那几个键时会显示「已生效 0 条」，看着像整个档位都没用。
		printf '\n'
		printf '  已生效：%s 条（本档位自己的条目）\n' "$_n"
		if [ "$_skipped" -gt 0 ]; then
			printf '  已跳过：%s 条（本机没有对应的键/文件，属正常）\n' "$_skipped"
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

		# 熔断接线：应用完一轮之后看相机 HAL 还活着没有。
		# 为什么放在这里：以前 xc_fuse_trip() 从头到尾没被调用过 ——
		# xcamctl status 会显示「熔断计数 0/3」，xcamctl fuse reset 也能清，
		# 但计数永远不会涨，等于给用户一个假的自我保护承诺。
		# 只在最外层查：继承链有五六层，每层都探一次既慢又会把计数重复累加。
		if command -v xc_camera_health >/dev/null 2>&1 && ! xc_camera_health 2>/dev/null; then
			command -v xc_fuse_trip >/dev/null 2>&1 && xc_fuse_trip
		else
			# HAL 正常：把计数清零，避免偶发失败攒着变成误熔断。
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

# ---------------------------------------------------------------------------
# 应用"可选增强档"里被打开的项
#
# 这些开关在 config/xcam.conf（以及运行时的 run/applied.conf）里，默认全关。
# 在基础档之后叠加应用 —— 顺序有意义：增强档可能覆盖基础档的值。
#
# 为什么做成开关而不是让用户记档位名：
#   用户不该为了开一个功能去记 perf-thermal 这种内部档位名，
#   也不该在一堆说明里找哪个档位干什么。开关 + 配置文件里的说明更直接。
#
# 每个档位用 prop-if-exists / 目录探测方式写，本机没有对应键/文件时
# 自动跳过并计入跳过数，不会假成功。
# ---------------------------------------------------------------------------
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
		xc_apply_profile "$_prof"
		_any=1
	done
	# thermal 记账落盘。放在这里而不是每个档位内部：同一文件可能被
	# perf-thermal（4 度）和 video-stable（6 度）同时盯上，必须等全部
	# 档位都记完账，才知道该按哪个量改。
	command -v xc_thermal_commit >/dev/null 2>&1 && xc_thermal_commit
	[ "$_any" = "1" ] || xc_debug "没有打开的可选增强档"
	return 0
}