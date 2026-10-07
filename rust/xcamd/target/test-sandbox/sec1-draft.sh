# ---------------------------------------------------------------------------
echo "--- 1. 硬件规格（逐颗摄像头）---"
echo ""
echo "  说明：传感器尺寸（底）与单像素面积决定**进光量上限**，"
echo "        光圈决定**单位时间进光量**。三项都是硬件固定的，软件改不了。"
echo "        列出来是为了让你知道哪颗在暗光下值得用。"
echo ""

# 摄像头清单（Camera2，含光圈）
_cams="$(xc_camera_list 2>/dev/null)"

# 已识别的 sensor 型号（从 tuning 表反推 + 注册表兜底）
_ts="$(xc_tuning_sensors 2>/dev/null)"

# ---------------------------------------------------------------------------
# 逐颗介绍。顺序：主摄 → 副摄(长焦) → 超广角 → 前置
# 每颗都按同一个格式说清：sensor 型号 / 底大小 / 像素 / 单像素 / 光圈
# ---------------------------------------------------------------------------

# 取第 N 个后摄的光圈（按 dumpsys 里的顺序）
_cam_ap() {
	_idx="$1"
	printf '%s\n' "$_cams" | awk -F'|' -v want="$_idx" '
		{
			f = tolower($2)
			if (f == "back") { n++; if (n == want) { print $3; exit } }
		}'
}

# 取前置光圈
_front_ap() {
	printf '%s\n' "$_cams" | awk -F'|' 'tolower($2) == "front" { print $3; exit }'
}

# 描述一颗 sensor（型号 -> 底/像素/单像素）
xc_sensor_desc() {
	case "$1" in
		IMX363|imx363) printf '1/2.55 英寸，1200 万像素，单像素约 1.4µm' ;;
		IMX362|imx362) printf '1/2.55 英寸，1200 万像素，单像素约 1.4µm' ;;
		IMX586|imx586) printf '1/2.0 英寸，4800 万（四合一输出 1200 万），单像素约 0.8µm／等效 1.6µm' ;;
		IMX582|imx582) printf '1/2.0 英寸，4800 万（四合一输出 1200 万），单像素约 0.8µm／等效 1.6µm' ;;
		IMX686|imx686) printf '1/1.7 英寸，6400 万（四合一输出 1600 万），单像素约 0.8µm' ;;
		IMX890|imx890) printf '1/1.56 英寸，5000 万（四合一输出 1250 万），单像素 1.0µm／等效 2.0µm' ;;
		IMX989|imx989) printf '1.0 英寸，5000 万，单像素 1.6µm —— 手机里的大底' ;;
		S5K3M3|s5k3m3) printf '1/3.4 英寸，1200 万像素，单像素约 1.0µm（长焦）' ;;
		S5K5E9|s5k5e9) printf '1/5 英寸，500 万像素' ;;
		S5KHM2|s5khm2) printf '1/1.52 英寸，1.08 亿（九合一输出 1200 万），单像素 0.7µm／等效 2.1µm' ;;
		S5KHM6|s5khm6) printf '1/1.67 英寸，1.08 亿（九合一输出 1200 万），单像素 0.64µm／等效 1.92µm' ;;
		S5KGW1|s5kgw1) printf '1/1.72 英寸，6400 万（四合一输出 1600 万），单像素 0.8µm' ;;
		S5K4H7|s5k4h7) printf '1/4 英寸，800 万像素，单像素约 1.12µm（超广角）' ;;
		OV5675|ov5675) printf '1/5 英寸，500 万像素，单像素约 1.12µm（前置）' ;;
		OV16A1|ov16a1) printf '1/3.06 英寸，1600 万像素，单像素 1.0µm（前置）' ;;
		OV02B10|ov02b10) printf '1/5 英寸，200 万像素（景深）' ;;
		OV50H|ov50h) printf '1/1.3 英寸，5000 万（四合一输出 1250 万），单像素 1.2µm／等效 2.4µm' ;;
		OV50X|ov50x) printf '1/0.98 英寸，5000 万，新一代大底' ;;
		GC02M1|gc02m1) printf '1/5 英寸，200 万像素（微距）' ;;
		"") printf '' ;;
		*)  printf '（该型号的规格未收录，可反馈补充）' ;;
	esac
}

# 从 tuning 表里挑出第 N 个（顺序不保证与 dumpsys 一致，所以只作为参考列出）
_sensor_list=""
for _s in $_ts ; do
	case "$_s" in
		com.qti.tuned.*) _s="${_s#com.qti.tuned.}" ;;
	esac
	_sensor_list="$_sensor_list $_s"
done

_rpt=0
# ---- 主摄 ----
echo "  ▶ 主摄"
echo "      传感器: $(_first_sensor "$_ts" 2>/dev/null || printf '未探测到')"
echo "      规格  : $(xc_sensor_desc "$(_first_sensor "$_ts" 2>/dev/null)")"
echo "      光圈  : $(_cam_ap 1)"
echo ""

# 用最简单可靠的方式取第一颗 sensor（避免依赖复杂函数）
