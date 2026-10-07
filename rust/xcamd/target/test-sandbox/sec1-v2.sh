# ---------------------------------------------------------------------------
echo "--- 1. 硬件规格（逐颗摄像头）---"
echo ""
echo "  底大小与单像素面积决定**进光量上限**，光圈决定**单位时间进光量**。"
echo "  三项都是硬件固定的，软件改不了。"
echo ""

# ⚠ 这里曾经犯过一个方法论错误，记录在此以免重犯：
#   原先把厂商 tuning 表的**文件名顺序**当成了**摄像头位置顺序** ——
#   于是 MIX 2S 上出现「主摄=default、超广角=IMX363、前置=S5K3M3」这种荒谬结果。
#   实际顺序是字典型（default < primax_ov5675 < semco_imx363 < semco_s5k3m3），
#   与摄像头位置毫无关系，而且 `default` 是高通 tuning 的**兜底项**，不是传感器。
#
#   厂商 tuning 表只标 sensor，**不标位置**。所以：
#     · 主摄用 xc_sensor_guess（它走 sysfs / dumpsys / **机型注册表**，有依据）
#     · 其余 sensor 只列型号与**典型用途**，不声称它在哪个位置
#   宁可说"位置未知"，也不要编一个。

_sensor="$(xc_sensor_guess 2>/dev/null)"

echo "  ▶ 主摄"
if [ -n "$_sensor" ] && [ "$_sensor" != "unknown" ]; then
	echo "      传感器: $_sensor"
	echo "      规格  : $(xc_sensor_desc "$_sensor")"
	echo "      依据  : 硬件探测 + 机型注册表"
else
	echo "      传感器: 未探测到"
	echo "      这台机器的 sensor 型号既没从硬件探测到，注册表里也没有记录。"
fi
echo ""

# 光圈（来自 Camera2，按摄像头 ID 顺序，这个是可靠的）
_cams="$(xc_camera_list 2>/dev/null)"
if [ -n "$_cams" ]; then
	_nback=0; _nfront=0
	_apback=""; _apfront=""
	while IFS='|' read -r _id _face _ap _fl _psz _px _iso _lvl; do
		case "$(printf '%s' "$_face" | tr 'A-Z' 'a-z')" in
			back)  _nback=$((_nback + 1));  _apback="$_apback ${_ap:-?}" ;;
			front) _nfront=$((_nfront + 1)); _apfront="$_apfront ${_ap:-?}" ;;
		esac
	done <<XCEOF
$_cams
XCEOF
	echo "  摄像头数量（来自 Camera2，可靠）: 后摄 $_nback 颗，前摄 $_nfront 颗"
	[ -n "$_apback" ]  && echo "    后摄光圈（按摄像头 ID 顺序）: f/$_apback"
	[ -n "$_apfront" ] && echo "    前摄光圈: f/$_apfront"
	echo "    ⚠ **f 值越小 = 光圈越大 = 进光越多**。"
	echo ""
fi

# 其余 sensor：只列型号与典型用途，不声称位置
_ts="$(xc_tuning_sensors 2>/dev/null)"
if [ -n "$_ts" ]; then
	echo "  ▶ 厂商检测到的其它传感器"
	echo "      （来自厂商 tuning 表；**表只标 sensor、不标位置**，"
	echo "        所以下面不写它在哪个位置 —— 位置请以你机型的官方规格为准）"
	echo ""
	_seen=""
	for _s in $_ts ; do
		# 过滤掉高通 tuning 的兜底项，它不是传感器
		case "$_s" in
			default|Default|DEFAULT) continue ;;
		esac
		# 去掉模组厂前缀（semco_ / primax_ / sunny_ ...），只留 sensor 型号
		case "$_s" in
			semco_*|primax_*|sunny_*|ofilm_*|qtech_*|liteon_*|sunny*|*_*) _s="${_s#*_}" ;;
		esac
		case "$_seen" in *"|$_s|"*) continue ;; esac
		_seen="$_seen|$_s|"
		_d="$(xc_sensor_desc "$_s")"
		[ -n "$_d" ] || _d="（规格未收录）"
		printf '      %-12s %s\n' "$_s" "$_d"
	done
	echo ""
fi

echo "  ⚠ 底大小 / 单像素面积 / 光圈都是**硬件固定**的。任何声称能"
echo "    \"提升进光量\"的模块，实际做的都只可能是下面第 3 节的事。"
echo ""

# LOFIC：新 sensor 的高动态范围硬件技术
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
