# ---------------------------------------------------------------------------
# Morpho 低光算法配置的位置
#
# 实测（小米 MIX 2S / polaris 的 OS4.0.0.31 固件）：
#   /vendor/lib/camera/components/etc/morpho_lowlight4.0.xml            14,680 字节
#   /vendor/lib/camera/components/etc/morpho_lowlight4.0_adrc_high.xml  17,084 字节
# 注意在 lib/ 下（不是 lib64/），且路径很深。
# ---------------------------------------------------------------------------
night_morpho_find() {
	for _d in /vendor/lib/camera/components/etc \
	          /vendor/lib64/camera/components/etc \
	          /odm/lib/camera/components/etc \
	          /odm/lib64/camera/components/etc ; do
		[ -d "$_d" ] || continue
		for _f in "$_d"/morpho_lowlight4*.xml ; do
			[ -f "$_f" ] && { printf '%s\n' "$_f"; return 0; }
		done
	done
	return 1
}

# ---------------------------------------------------------------------------
# 从 morpho XML 里抽出「本机型 × 摄像头 × ISO → 合成帧数 / 降噪档位」
#
# 输出（TAB 分隔）：camera_id  iso  mergenumber  y_nr_level
#
# 为什么要专门解析这个文件：这是**厂商真正控制夜景噪点的地方**。
#   <mergenumber>  多帧合成帧数：1 = 单帧硬扛（噪点多），>1 = 有多帧
#   <y_nr_level>   亮度降噪强度档位
# 而 camxoverridesettings.txt 里根本没有这两个键 —— 模块早期只能靠"拍片子对比"
# 去猜用户是单帧还是多帧，现在可以直接读出来。
# ---------------------------------------------------------------------------
night_morpho_rows() {
	_f="$1"
	_dev="$(xc_device_code 2>/dev/null)"
	[ -n "$_dev" ] || _dev="__none__"
	awk -v dev="$_dev" '
		/<device[ \t]+name="/ {
			if (match($0, /name="[^"]*"/))
				inDev = (substr($0, RSTART + 6, RLENGTH - 7) == dev)
			next
		}
		/<camera[ \t]+id="/ {
			if (inDev && match($0, /id="[0-9]+"/))
				cam = substr($0, RSTART + 4, RLENGTH - 5)
			next
		}
		/<iso[ \t]+value="/ {
			if (inDev && match($0, /value="[0-9]+"/)) {
				iso = substr($0, RSTART + 7, RLENGTH - 8)
				mn = ""; yn = ""
			}
			next
		}
		/<mergenumber>/ {
			if (inDev) { s = $0; gsub(/<[^>]*>/, "", s); gsub(/[ \t\r]/, "", s); mn = s }
			next
		}
		/<y_nr_level>/ {
			if (inDev) { s = $0; gsub(/<[^>]*>/, "", s); gsub(/[ \t\r]/, "", s); yn = s }
			next
		}
		/<\/iso>/ {
			if (inDev && mn != "") printf "%s\t%s\t%s\t%s\n", cam, iso, mn, yn
			next
		}
	' "$_f" 2>/dev/null
}

# 取某摄像头在某 ISO 档的合成帧数（用于结论判定）
night_morpho_verdict() {
	_rows="$1"
	_cam="$2"
	_max=0
	_min=99
	_n=0
	printf '%s\n' "$_rows" | while IFS='	' read -r _c _i _m _y; do
		[ "$_c" = "$_cam" ] || continue
		printf '%s %s\n' "$_i" "$_m"
	done > /data/local/tmp/.xcam-night-rows.$$ 2>/dev/null
	if [ -f "/data/local/tmp/.xcam-night-rows.$$" ]; then
		while read -r _i _m; do
			[ -n "$_m" ] || continue
			_n=$((_n + 1))
			[ "$_m" -gt "$_max" ] 2>/dev/null && _max="$_m"
			[ "$_m" -lt "$_min" ] 2>/dev/null && _min="$_m"
		done < "/data/local/tmp/.xcam-night-rows.$$"
		rm -f "/data/local/tmp/.xcam-night-rows.$$" 2>/dev/null
	fi
	[ "$_n" = "0" ] && { printf 'none'; return 0; }
	if [ "$_max" -le 1 ]; then
		printf 'single'
	else
		printf 'multi:%s:%s' "$_min" "$_max"
	fi
}
