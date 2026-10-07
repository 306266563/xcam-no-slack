# ---------------------------------------------------------------------------
echo "--- 1. 硬件规格（逐颗摄像头）---"
echo ""
echo "  底大小与单像素面积决定**进光量上限**，光圈决定**单位时间进光量**。"
echo "  三项都是硬件固定的，软件改不了。列出来是为了让你知道哪颗在暗光下值得用。"
echo ""

_cams="$(xc_camera_list 2>/dev/null)"

# 取第 N 个后摄 / 前置的光圈
_cap() {
	printf '%s\n' "$_cams" | awk -F'|' -v want="$1" '
		{ f = tolower($2)
		  if (f == "back")  { n++; if (n == want && want != "front") { print $3; exit } }
		  if (f == "front" && want == "front") { print $3; exit }
		}'
}

# sensor 型号 -> 规格说明
xc_sensor_desc() {
	case "$1" in
		IMX363|imx363) printf '1/2.55 英寸 · 1200 万 · 单像素约 1.4µm' ;;
		IMX362|imx362) printf '1/2.55 英寸 · 1200 万 · 单像素约 1.4µm' ;;
		IMX586|imx586) printf '1/2.0 英寸 · 4800 万（四合一 1200 万）· 0.8µm／等效 1.6µm' ;;
		IMX582|imx582) printf '1/2.0 英寸 · 4800 万（四合一 1200 万）· 0.8µm／等效 1.6µm' ;;
		IMX686|imx686) printf '1/1.7 英寸 · 6400 万（四合一 1600 万）· 0.8µm' ;;
		IMX890|imx890) printf '1/1.56 英寸 · 5000 万（四合一 1250 万）· 1.0µm／等效 2.0µm' ;;
		IMX989|imx989) printf '1.0 英寸 · 5000 万 · 单像素 1.6µm —— 手机里的大底' ;;
		S5K3M3|s5k3m3) printf '1/3.4 英寸 · 1200 万 · 单像素约 1.0µm（长焦，底小所以靠光学变焦取胜）' ;;
		S5KHM2|s5khm2) printf '1/1.52 英寸 · 1.08 亿（九合一 1200 万）· 0.7µm／等效 2.1µm' ;;
		S5KHM6|s5khm6) printf '1/1.67 英寸 · 1.08 亿（九合一 1200 万）· 0.64µm／等效 1.92µm' ;;
		S5KGW1|s5kgw1) printf '1/1.72 英寸 · 6400 万（四合一 1600 万）· 0.8µm' ;;
		S5K4H7|s5k4h7) printf '1/4 英寸 · 800 万 · 单像素约 1.12µm（超广角）' ;;
		S5K5E9|s5k5e9) printf '1/5 英寸 · 500 万' ;;
		OV5675|ov5675) printf '1/5 英寸 · 500 万 · 单像素约 1.12µm（前置，底小、暗光最弱）' ;;
		OV16A1|ov16a1) printf '1/3.06 英寸 · 1600 万 · 单像素 1.0µm（前置）' ;;
		OV02B10|ov02b10) printf '1/5 英寸 · 200 万（景深辅助）' ;;
		OV50H|ov50h) printf '1/1.3 英寸 · 5000 万（四合一 1250 万）· 1.2µm／等效 2.4µm' ;;
		OV50X|ov50x) printf '1/0.98 英寸 · 5000 万 · 新一代大底' ;;
		GC02M1|gc02m1) printf '1/5 英寸 · 200 万（微距）' ;;
		"") printf '' ;;
		*)  printf '（该型号规格未收录，欢迎反馈补充）' ;;
	esac
}

# 厂商 tuning 表 -> sensor 型号列表（每颗 sensor 一个表，这是最可靠的型号来源）
_sens=""
for _s in $(xc_tuning_sensors 2>/dev/null) ; do
	case "$_s" in
		com.qti.tuned.*) _s="${_s#com.qti.tuned.}" ;;
		semco_*|primax_*|sunny_*|ofilm_*|qtech_*|liteon_*) _s="${_s#*_}" ;;
	esac
	_sens="$_sens $_s"
done

# 依次取出第 N 个 sensor 型号
_nth_sensor() {
	_i=0
	for _s in $_sens ; do
		_i=$((_i + 1))
		[ "$_i" = "$1" ] && { printf '%s' "$_s"; return 0; }
	done
	printf ''
}

_s1="$(_nth_sensor 1)"
_s2="$(_nth_sensor 2)"
_s3="$(_nth_sensor 3)"
_s4="$(_nth_sensor 4)"

# ---- 逐颗介绍（顺序：主摄 → 副摄 → 超广角 → 前置）----
echo "  ▶ 主摄"
if [ -n "$_s1" ]; then
	echo "      传感器: $_s1"
	echo "      规格  : $(xc_sensor_desc "$_s1")"
else
	echo "      传感器: 未探测到"
	echo "      规格  : 未探测到（厂商 tuning 表不在常见路径，或本机型未使用高通方案）"
fi
echo "      光圈  : $(_cap 1)"
echo ""

echo "  ▶ 副摄（长焦）"
if [ -n "$_s2" ]; then
	echo "      传感器: $_s2"
	echo "      规格  : $(xc_sensor_desc "$_s2")"
else
	echo "      传感器: 未探测到"
	echo "      规格  : 未探测到"
fi
echo "      光圈  : $(_cap 2)"
echo ""

echo "  ▶ 超广角"
if [ -n "$_s3" ]; then
	echo "      传感器: $_s3"
	echo "      规格  : $(xc_sensor_desc "$_s3")"
else
	echo "      传感器: 未探测到"
	echo "      规格  : 未探测到（MIX 2S 这类早期机型没有超广角，属正常）"
fi
echo "      光圈  : $(_cap 3)"
echo ""

echo "  ▶ 前置"
if [ -n "$_s4" ]; then
	echo "      传感器: $_s4"
	echo "      规格  : $(xc_sensor_desc "$_s4")"
else
	echo "      传感器: 未探测到"
	echo "      规格  : 未探测到"
fi
echo "      光圈  : $(_cap front)"
echo ""

# 如果 tuning 表给出了更多 sensor，一并列出（不硬塞进上面四类）
_s5="$(_nth_sensor 5)"
if [ -n "$_s5" ]; then
	echo "  ▶ 其它（第 5 颗及以后）"
	_n=5
	while : ; do
		_sn="$(_nth_sensor "$_n")"
		[ -n "$_sn" ] || break
		echo "      $_sn : $(xc_sensor_desc "$_sn")"
		_n=$((_n + 1))
	done
	echo ""
fi

echo "  ⚠ 以上 sensor 型号来自**厂商 tuning 表文件名**（每颗 sensor 一个标定表，"
echo "    所以表名就是型号）。四类的归属是按厂商命名顺序推断的，"
echo "    如果与你机型的实际配置不符，以实际为准。"
echo ""
echo "  ⚠ 底大小 / 单像素面积 / 光圈都是**硬件固定**的。任何声称能"
echo "    \"提升进光量\"的模块，实际做的都只可能是下面第 3 节的事。"
echo ""

# LOFIC：新 sensor 的高动态范围硬件技术，必须单独说清楚
_lofic="$(xc_lofic_probe 2>/dev/null)"
echo "  高动态范围硬件（LOFIC）: $(xc_lofic_describe "$_lofic")"
case "$_lofic" in
	yes)
		echo "   → LOFIC 靠像素内电容存溢出电荷，高光不容易过曝。"
		echo "     **这是硬件能力，模块改不了也无需改** —— 相机 App 已经会用它。"
		;;
	maybe)
		echo "   → sensor 型号在已知 LOFIC 系列里，但厂商配置里没找到明确开关。"
		;;
	*)
		echo "   → 这台机器的高光保护靠**多帧/HDR 合成**（不是 LOFIC）。"
		echo "     所以下面第 3 节的合成帧数对你就更重要。"
		;;
esac
echo ""
