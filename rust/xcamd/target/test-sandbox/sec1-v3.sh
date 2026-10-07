# ---------------------------------------------------------------------------
# sensor 型号 -> 典型角色
#
# ⚠ 这是**查出来的知识**，不是探测结果：传感器的规格（底大小、像素、
#   单像素面积）决定了厂商通常把它用在哪。表里没有的一律返回"未知"，
#   **不猜** —— 猜错比说不知道更糟（上一版就因为按文件名顺序猜位置出过错）。
xc_sensor_role() {
	case "$1" in
		# 大底 / 高像素主摄级
		IMX363|imx363|IMX362|imx362|IMX586|imx586|IMX582|imx582|IMX686|imx686| \
		IMX890|imx890|IMX989|imx989|S5KHM2|s5khm2|S5KHM6|s5khm6|S5KGW1|s5kgw1| \
		OV50H|ov50h|OV50X|ov50x|IMX707|imx707|IMX766|imx766)
			printf '主摄' ;;
		# 超广角常用：800 万级、1.12µm 左右
		S5K4H7|s5k4h7|IMX355|imx355|IMX350|imx350|OV8856|ov8856|HI846|hi846)
			printf '超广角' ;;
		# 长焦常用：1200 万级、1.0µm 左右
		S5K3M3|s5k3m3|S5K3M5|s5k3m5|OV08A10|ov08a10|IMX351|imx351)
			printf '长焦' ;;
		# 前置常用：小底、高像素或 500 万级
		OV5675|ov5675|OV16A1|ov16a1|S5K5E9|s5k5e9|IMX471|imx471|OV32B|ov32b| \
		S5KGD1|s5kgd1|IMX616|imx616)
			printf '前置' ;;
		# 辅助（景深 / 微距）
		OV02B10|ov02b10|GC02M1|gc02m1|OV02A1|ov02a1|GC02M2|gc02m2|SC201|sc201)
			printf '辅助' ;;
		*)
			printf '未知' ;;
	esac
}

# ---------------------------------------------------------------------------
echo "--- 1. 硬件规格（逐颗摄像头）---"
echo ""
echo "  底大小与单像素面积决定**进光量上限**，光圈决定**单位时间进光量**。"
echo "  三项都是硬件固定的，软件改不了。"
echo ""

# 主摄：用 xc_sensor_guess（走 sysfs / dumpsys / **机型注册表**，有依据）
_main="$(xc_sensor_guess 2>/dev/null)"
[ "$_main" = "unknown" ] && _main=""

# 厂商 tuning 表里的 sensor 型号列表（滤掉 default 兜底项、去掉模组厂前缀）
_sens_list=""
for _s in $(xc_tuning_sensors 2>/dev/null) ; do
	case "$_s" in default|Default|DEFAULT) continue ;; esac
	case "$_s" in
		semco_*|primax_*|sunny_*|ofilm_*|qtech_*|liteon_*) _s="${_s#*_}" ;;
	esac
	[ -n "$_s" ] || continue
	case "$_sens_list" in *" $_s "*) continue ;; esac
	_sens_list="$_sens_list $_s "
done

# 各位置的光圈（来自 Camera2；按摄像头 ID 顺序，这个是可靠的）
_cams="$(xc_camera_list 2>/dev/null)"
_cap_of() {
	# $1 = 后摄第几颗（从 1 起）或 front
	printf '%s\n' "$_cams" | awk -F'|' -v want="$1" '
		{ f = tolower($2)
		  if (want == "front") { if (f == "front") { print $3; exit } }
		  else if (f == "back") { n++; if (n == want) { print $3; exit } } }'
}
_nback=0; _nfront=0
if [ -n "$_cams" ]; then
	_nback=$(printf '%s\n' "$_cams" | awk -F'|' 'tolower($2)=="back"{n++} END{print n+0}')
	_nfront=$(printf '%s\n' "$_cams" | awk -F'|' 'tolower($2)=="front"{n++} END{print n+0}')
fi

# 逐位置输出：有就详细介绍，没有就写"无"
#
# 位置顺序：主摄 → 超广角 → 长焦 → 前置
# 匹配方式：主摄用注册表；其余按 sensor 的**典型角色**匹配（有依据，不是猜）
_used=" $_main "
_bidx=0
for _role in 主摄 超广角 长焦 前置 ; do
	_found=""
	if [ "$_role" = "主摄" ]; then
		_found="$_main"
	fi
	if [ -z "$_found" ]; then
		for _s in $_sens_list ; do
			case "$_used" in *" $_s "*) continue ;; esac
			if [ "$(xc_sensor_role "$_s")" = "$_role" ]; then
				_found="$_s"
				break
			fi
		done
	fi

	if [ -z "$_found" ]; then
		echo "  ▶ $_role: 无"
		echo ""
		continue
	fi

	_used="$_used $_found "
	echo "  ▶ $_role"
	echo "      传感器: $_found"
	echo "      规格  : $(xc_sensor_desc "$_found")"
	# 光圈：后摄按出现顺序取，前摄取 front
	if [ "$_role" = "前置" ]; then
		_a="$(_cap_of front)"
	else
		_bidx=$((_bidx + 1))
		_a="$(_cap_of "$_bidx")"
	fi
	[ -n "$_a" ] && echo "      光圈  : f/$_a（f 值越小进光越多）"
	echo ""
done

# 未能归类的 sensor 单独列出（不硬塞进上面四个位置）
_extra=""
for _s in $_sens_list ; do
	case "$_used" in *" $_s "*) continue ;; esac
	_extra="$_extra $_s"
done
if [ -n "$_extra" ]; then
	echo "  ▶ 其它（未能判定位置，仅列型号）"
	for _s in $_extra ; do
		printf '      %-10s %s\n' "$_s" "$(xc_sensor_desc "$_s")"
	done
	echo ""
fi

if [ -n "$_cams" ]; then
	echo "  摄像头数量（来自 Camera2）: 后摄 $_nback 颗，前摄 $_nfront 颗"
	echo "    厂商 tuning 表只标 sensor、**不标位置**，所以上面非主摄的位置归属"
	echo "    是按**传感器的典型角色**推的（大底=主摄、小底高像素=前置…），"
	echo "    与你机型实际配置不符时以官方规格为准。"
	echo ""
fi

echo "  ⚠ 底大小 / 单像素面积 / 光圈都是**硬件固定**的。任何声称能"
echo "    \"提升进光量\"的模块，实际做的都只可能是下面第 3 节的事。"
echo ""

# LOFIC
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
