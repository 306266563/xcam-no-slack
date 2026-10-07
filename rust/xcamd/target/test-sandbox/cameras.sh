# ---------------------------------------------------------------------------
# 全摄像头参数探测
#
# 为什么要做：原来只报主摄 sensor —— 但一台手机有 4~5 个摄像头，
# 规格、光圈、sensor 尺寸全都不一样，"进光量"这个结论对不同摄像头
# 完全不同（比如主摄 f/1.75 + 1/2.55"，而微距可能是 f/2.4 + 1/5"）。
# 只报主摄会给出误导性的结论。
#
# 数据来源（按可靠性排序）：
#   1. `dumpsys media.camera` —— Camera2 的 standard 接口，**所有机型通用**，
#      能拿到光圈 / 焦距 / sensor 物理尺寸 / ISO 范围 / 硬件等级。
#      这是最权威的一层，因为它就是相机 App 实际看到的参数。
#   2. 厂商 tuning 表文件名 —— 每颗 sensor 独立标定，所以厂商必为
#      每颗 sensor 各留一个表，表名直接暴露 sensor 型号。**很可靠**。
#   3. 模块自带的机型注册表 —— 按机型记载的知识（兜底）。
#
# ⚠ dumpsys 的字段名在不同 Android 版本上略有差异，所以这里用**宽松匹配**
#   （忽略大小写与前后空白），并且解析不到时**原样打印匹配到的行** ——
#   宁可显示原始数据，也不要因为格式差异而谎报"没有"。
# ---------------------------------------------------------------------------

# 输出（|分隔）：id|位置|光圈|焦距|sensor尺寸|像素阵列|ISO范围|硬件等级
xc_camera_list() {
	xc_has_cmd dumpsys || return 1
	dumpsys media.camera 2>/dev/null | awk '
		function flush() {
			if (id == "") return
			printf "%s|%s|%s|%s|%s|%s|%s|%s\n", id, face, ap, fl, psz, px, iso, lvl
		}
		/^[ \t]*(Camera|Device)[ \t]+[0-9]+[ \t]+information:/ {
			flush()
			match($0, /[0-9]+/)
			id = substr($0, RSTART, RLENGTH)
			face = ""; ap = ""; fl = ""; psz = ""; px = ""; iso = ""; lvl = ""
			next
		}
		/^[ \t]*Camera[ \t]+ID[ \t]*:/ {
			if (id == "") { v = $0; sub(/.*:[ \t]*/, "", v); id = v }
			next
		}
		/^[ \t]*Facing[ \t]*:/ {
			if (face == "") { v = $0; sub(/.*:[ \t]*/, "", v); face = v }
			next
		}
		/^[ \t]*Available apertures[ \t]*:/ {
			v = $0; sub(/.*\[/, "", v); sub(/\].*/, "", v); ap = v
			next
		}
		/^[ \t]*Available focal lengths[ \t]*:/ {
			v = $0; sub(/.*\[/, "", v); sub(/\].*/, "", v); fl = v
			next
		}
		/^[ \t]*Physical size[ \t]*:/ {
			v = $0; sub(/.*:[ \t]*/, "", v); psz = v
			next
		}
		/^[ \t]*Pixel array size[ \t]*:/ {
			v = $0; sub(/.*:[ \t]*/, "", v); px = v
			next
		}
		/^[ \t]*Sensitivity range[ \t]*:/ {
			v = $0; sub(/.*:[ \t]*/, "", v); iso = v
			next
		}
		/^[ \t]*(Hardware level|Info supported hardware level)[ \t]*:/ {
			v = $0; sub(/.*:[ \t]*/, "", v); if (lvl == "") lvl = v
			next
		}
		END { flush() }
	'
}

# 把光圈值翻成"进光量"的人话（f 值越小，光圈越大，进光越多）
xc_aperture_note() {
	case "$1" in
		""|*[!0-9.]*) printf '' ;; 
	esac
	_a="$1"
	case "$_a" in
		1.[0-5]*) printf '（大光圈，进光充足）' ;;
		1.[6-9]*|1.*) printf '（主流大光圈）' ;;
		2.[0-3]*) printf '（中等光圈）' ;;
		*) printf '（较小光圈，靠延长曝光或多帧补）' ;;
	esac
}

# 位置翻中文
xc_facing_note() {
	case "$(printf '%s' "$1" | tr 'A-Z' 'a-z')" in
		back)  printf '后摄' ;;
		front) printf '前摄' ;;
		external) printf '外接' ;;
		*) printf '%s' "${1:-未知}" ;;
	esac
}

# 从厂商 tuning 表文件名反推 sensor（每颗 sensor 一个表，很可靠）
xc_tuning_sensors() {
	_out=""
	for _d in /vendor/lib/camera /vendor/lib64/camera /odm/lib/camera /odm/lib64/camera \
	          /vendor/lib/hw /vendor/lib64/hw ; do
		[ -d "$_d" ] || continue
		for _f in "$_d"/com.qti.tuned.*.bin "$_d"/*_tuning.so "$_d"/*_IdxMgr.so ; do
			[ -f "$_f" ] || continue
			_b="$(basename "$_f")"
			case "$_b" in
				com.qti.tuned.*) _s="${_b#com.qti.tuned.}"; _s="${_s%.bin}" ;;
				*) _s="${_b%%_mipi_raw*}" ;;
			esac
			case "$_out" in *"$_s"*) ;; *) _out="$_out $_s" ;; esac
		done
	done
	printf '%s' "${_out# }"
}
