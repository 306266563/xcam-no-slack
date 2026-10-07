# ---------------------------------------------------------------------------
# night-tune —— 通用的多帧/降噪调整（自动发现，不写死任何东西）
#
# 与 profiles/night-multiframe 的区别：
#   那个档位把 路径 / 标签 / 数值 三件事写死了 —— 只能用于实测过的机器。
#   这个命令在**运行时**自己找文件、自己认标签、自己报当前值，
#   所以它对任何带 Morpho 配置的机型都成立。
#
# 三个动作：
#   probe  只报告（默认）—— 会改什么、当前值多少。不改任何东西。
#   apply  实际抬高（需 RISK_LEVEL=file，只抬高不降低）
#   revert 从备份还原
# ---------------------------------------------------------------------------
xc_cmd_night_tune() {
	_act="${1:-probe}"
	printf '\n【多帧 / 降噪调整（自动发现）】\n'
	_f="$(xc_morpho_find 2>/dev/null)"
	if [ -z "$_f" ]; then
		printf '  本机没有 Morpho 低光配置（morpho_lowlight*.xml）。\n'
		printf '  这通常意味着：\n'
		printf '    · 联发科机型（走 mtkcam / Imagiq，不用 Morpho）\n'
		printf '    · 或厂商用了别的低光方案\n'
		printf '  → 本命令对本机无适用对象，不需要也不应该做任何改动。\n\n'
		return 0
	fi
	_dev="$(xc_device_code 2>/dev/null)"
	printf '  配置文件  : %s\n' "$_f"
	printf '  本机机型段: %s\n' "${_dev:-未知}"
	printf '  平台      : %s\n\n' "$(xc_soc_series 2>/dev/null)"

	_tags="$(xc_morpho_tags "$_f" 2>/dev/null)"
	if [ -z "$_tags" ]; then
		printf '  ⚠ 文件存在，但里面没有本机型的配置段，或没有可识别标签。\n'
		printf '     （厂商有时只给部分机型写配置，其它机型走默认路径）\n\n'
		return 0
	fi

	printf '  发现的可调标签（当前值域）：\n'
	printf '    %-14s %-7s %-7s %s\n' "标签" "最小" "最大" "动作"
	printf '%s\n' "$_tags" | while IFS='=' read -r _t _mn _mx _dummy; do
		[ -n "$_t" ] || continue
		case "$_t" in
			mergenumber) _sug=2 ;;
			y_nr_level)  _sug=3 ;;
			*)           _sug="" ;;
		esac
		if [ -n "$_sug" ]; then
			if [ "$_mx" -lt "$_sug" ] 2>/dev/null; then
				printf '    %-14s %-7s %-7s → 抬到 %s\n' "$_t" "$_mn" "$_mx" "$_sug"
			else
				printf '    %-14s %-7s %-7s → 不动（已 >= %s）\n' "$_t" "$_mn" "$_mx" "$_sug"
			fi
		else
			printf '    %-14s %-7s %-7s → 只报告\n' "$_t" "$_mn" "$_mx"
		fi
	done
	printf '\n'

	case "$_act" in
		probe)
			printf '  以上只是**探测结果**，没有改动任何东西。\n'
			printf '  要实际应用：\n'
			printf '      xcamctl set RISK_LEVEL file\n'
			printf '      xcamctl night-tune apply\n'
			printf '\n  只抬高不降低：当前值已经不低于目标的标签不会被改动。\n'
			printf '  不满意随时撤：xcamctl rollback\n\n'
			;;
		apply)
			if [ "$(xc_conf RISK_LEVEL safe)" = "safe" ]; then
				xc_err "当前 RISK_LEVEL=safe，改文件被硬拦截。"
				printf '  先执行: xcamctl set RISK_LEVEL file\n\n'
				return 1
			fi
			printf '  开始应用（只抬高不降低）...\n'
			_n=0
			for _pair in mergenumber:2 y_nr_level:3 ; do
				_t="${_pair%%:*}"; _v="${_pair##*:}"
				case "$_tags" in
					"$_t"=*)
						xc_patch_xml_floor "$_f" "$_dev" "$_t" "$_v" && _n=$((_n + 1))
						;;
					*) xc_debug "本机配置里没有 $_t，跳过" ;;
				esac
			done
			printf '  完成，生效 %s 项。\n' "$_n"
			printf '  只读分区需要叠加层：xcamctl overlay build（然后重启）\n\n'
			;;
		revert)
			xc_cmd_rollback
			;;
		*)
			xc_err "用法: xcamctl night-tune [probe|apply|revert]"
			;;
	esac
}
