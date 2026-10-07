# ---------------------------------------------------------------------------
echo "--- 1. 硬件层面的进光量（这部分改不了，但有参考价值）---"
echo ""

# 全摄像头逐个报告 —— 不只主摄。
#
# 为什么必须逐颗报：主摄可能是 f/1.75 + 1/2.55"，而微距是 f/2.4 + 1/5"，
# 两者"进光量"差好几倍。只报主摄会给出误导性结论。
_cams="$(xc_camera_list 2>/dev/null)"
if [ -n "$_cams" ]; then
	echo "  ▶ 摄像头清单（来自 Camera2，本机实际参数）"
	printf '     %-4s %-6s %-10s %-10s %-12s %-11s %s\n' \
	       "ID" "位置" "光圈" "焦距" "sensor尺寸" "像素阵列" "硬件等级"
	printf '%s\n' "$_cams" | while IFS='|' read -r _id _face _ap _fl _psz _px _iso _lvl; do
		[ -n "$_id" ] || continue
		printf '     %-4s %-6s %-10s %-10s %-12s %-11s %s\n' \
		       "$_id" "$(xc_facing_note "$_face")" \
		       "${_ap:+f/$_ap}" "${_fl:+${_fl}mm}" \
		       "${_psz:-?}" "${_px:-?}" "${_lvl:-?}"
		# 光圈单独给一句人话
		if [ -n "$_ap" ]; then
			_a1="${_ap%%,*}"
			echo "          └ 光圈 f/$_a1 $(xc_aperture_note "$_a1")"
		fi
	done
	echo ""
	echo "     说明：**f 值越小 = 光圈越大 = 进光越多**。"
	echo "     光圈是镜头的物理结构，软件改不了 —— 这里列出来是为了让你"
	echo "     知道哪颗摄像头在暗光下值得用（通常主摄光圈最大）。"
	echo ""
else
	echo "  ⚠ 拿不到 Camera2 参数（dumpsys 不可用或被限制）"
	echo ""
fi

# 从厂商 tuning 表反推 sensor（每颗 sensor 一个表，最可靠）
_ts="$(xc_tuning_sensors 2>/dev/null)"
if [ -n "$_ts" ]; then
	echo "  ▶ 厂商 tuning 表（每颗 sensor 独立标定，表名即 sensor 型号）"
	for _s in $_ts; do
		echo "     $_s"
	done
	echo ""
fi

_sensor="$(xc_sensor_guess 2>/dev/null)"
echo "  主摄 sensor（探测结果）: ${_sensor:-unknown}"
case "$_sensor" in
	IMX363) echo "   1/2.55\" 1200万，2018年主流底。单像素约 1.4µm。" ;;
	IMX582) echo "   1/2\" 4800万，四合一输出 1200万，单像素等效约 1.6µm。" ;;
	IMX586) echo "   1/2\" 4800万，四合一输出 1200万。" ;;
	S5KHM2) echo "   1/1.52\" 1.08亿，九合一输出 1200万。**开全像素会让单像素进光量骤降**。" ;;
	S5KHM6) echo "   1/1.67\" 1.08亿，九合一输出 1200万。**开全像素会让单像素进光量骤降**。" ;;
	OV50H)  echo "   1/1.3\" 5000万，大底，进光量充足。" ;;
	OV50X)  echo "   新一代大底，进光量充足。" ;;
	unknown) echo "   （识别不到——硬件探测与注册表都没命中）" ;;
esac
echo ""
echo "  ⚠ 传感器尺寸/光圈/单像素面积都是**硬件固定**的。任何声称能"
echo "    \"提升进光量\"的模块，实际做的都只可能是下面第 3 节的事。"
echo ""
