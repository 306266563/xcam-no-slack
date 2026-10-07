# ---------------------------------------------------------------------------
echo "--- 3. 主摄低光到底合成几帧？（直接读厂商配置，不用拍片对比）---"
echo ""
_morpho="$(night_morpho_find 2>/dev/null)"
if [ -z "$_morpho" ]; then
	echo "   ⚠ 没有找到 morpho_lowlight4*.xml"
	echo "     这个文件在部分机型/固件上不存在（通常是高通以外，或厂商未用 Morpho 方案）。"
	echo "     找不到时请用下面第 4 节的手工对比法判断。"
	echo ""
else
	echo "  配置文件: $_morpho"
	echo "  本机机型段: $(xc_device_code 2>/dev/null || printf '?')"
	echo ""
	echo "  这是厂商的 Morpho 低光算法配置，按 摄像头 × ISO 分档。"
	echo "  <mergenumber> 就是**多帧合成的帧数**："
	echo "     1 = 单帧硬扛（噪点多，因为只拍一张）"
	echo "    >1 = 有多帧合成（帧数越多，随机噪声平均得越彻底）"
	echo ""
	_rows="$(night_morpho_rows "$_morpho")"
	if [ -z "$_rows" ]; then
		echo "   ⚠ 文件存在，但里面**没有本机型**的配置段。"
		echo "     （厂商有时只给部分机型写配置，其它机型走默认路径）"
		echo ""
	else
		_cams="$(printf '%s\n' "$_rows" | cut -f1 | sort -u)"
		for _c in $_cams; do
			case "$_c" in
				0) _label="摄像头 0（主摄 / 后摄）" ;;
				1) _label="摄像头 1（前摄 或 副摄）" ;;
				*) _label="摄像头 $_c" ;;
			esac
			echo "  ▶ $_label"
			printf '     %-10s %-12s %s\n' "ISO" "合成帧数" "亮度降噪"
			printf '%s\n' "$_rows" | while IFS='	' read -r _cc _ii _mm _yy; do
				[ "$_cc" = "$_c" ] || continue
				printf '     %-10s %-12s %s\n' "$_ii" "$_mm" "${_yy:-?}"
			done
			_v="$(night_morpho_verdict "$_rows" "$_c")"
			case "$_v" in
				single)
					echo "     → 全部档位都是 1 帧：**单帧硬扛**"
					;;
				multi:*)
					_lo="${_v#multi:}"; _lo="${_lo%%:*}"
					_hi="${_v##*:}"
					echo "     → 有 ${_lo}~${_hi} 帧合成：**多帧在跑**"
					;;
				*)
					echo "     → 无法判定"
					;;
			esac
			echo ""
		done

		_v0="$(night_morpho_verdict "$_rows" 0)"
		echo "  ┌─ 结论 ─────────────────────────────────────────────"
		case "$_v0" in
			single)
				echo "  │ 主摄在低光下**只合成 1 帧**（单帧硬扛）。"
				echo "  │ 这意味着噪点只能靠单帧降噪压，暗部细节也拿不回来。"
				echo "  │"
				echo "  │ 这是属性层碰不到的 —— 帧数写在上面那个 XML 里。"
				echo "  │ 理论上的改法是把 <mergenumber> 改大（1 → 2~4），"
				echo "  │ 但那属于**改厂商成像策略**："
				echo "  │   · 拍摄时间会变长（多帧需要更久的连拍）"
				echo "  │   · 手抖/被拍物移动时反而更容易糊"
				echo "  │   · 必须实拍对比验证，不能只看参数"
				echo "  │ 模块默认不做这个改动，只把事实告诉你。"
				;;
			multi:*)
				_hi="${_v0##*:}"
				echo "  │ 主摄已经有**多帧合成**（最多 ${_hi} 帧）。"
				echo "  │ 说明厂商没在这一点上省电，多帧这块的改善空间有限。"
				echo "  │"
				echo "  │ 与其动帧数，不如先看第 5 节的使用方式建议 ——"
				echo "  │ 对已经开了多帧的机器，用法的收益通常大于改参数。"
				;;
			*)
				echo "  │ 本机型没有独立配置段，走的是厂商默认路径，无法直读。"
				;;
		esac
		echo "  └────────────────────────────────────────────────────"
		echo ""
	fi
fi

