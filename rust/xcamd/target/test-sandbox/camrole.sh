# ---------------------------------------------------------------------------
# 摄像头 ID -> 角色 映射
#
# 为什么要它：morpho 配置按 <camera id="N"> 分档，但 N 只是个数字 ——
# 用户想"只调主摄"时，得知道 N=0 是主摄还是超广角。
#
# 依据：**dumpsys 里的焦距**。这是有依据的推断，不是猜：
#   后摄按焦距升序 -> 最短的是超广角，中间是主摄，最长的是长焦
#   （超广角焦距通常 1~2mm，主摄 4~6mm，长焦 7mm+）
#   前摄按 facing 判。
#
# 输出（|分隔）：camera_id|角色|焦距|光圈
# ⚠ 焦距拿不到时角色标为"未知"，**不猜**。
xc_cam_role_map() {
	_cams="$(xc_camera_list 2>/dev/null)"
	[ -n "$_cams" ] || return 1
	# 先算后摄的焦距排序，用于判定 超广角/主摄/长焦
	printf '%s\n' "$_cams" | awk -F'|' '
		function num(x) { return x + 0 }
		{
			f = tolower($2)
			fl = num($4)
			if (f == "back" && fl > 0) {
				nb++
				bid[nb] = $1; bfl[nb] = fl; bap[nb] = $3
			} else if (f == "back") {
				nn++
				nid[nn] = $1; nfl[nn] = 0; nap[nn] = $3
			} else if (f == "front") {
				printf "%s|前置|%s|%s\n", $1, $4, $3
			}
		}
		END {
			# 按焦距升序排（简单选择排序，数量很小）
			for (i = 1; i <= nb; i++)
				for (j = i + 1; j <= nb; j++)
					if (bfl[j] < bfl[i]) {
						t = bfl[i]; bfl[i] = bfl[j]; bfl[j] = t
						t = bid[i]; bid[i] = bid[j]; bid[j] = t
						t = bap[i]; bap[i] = bap[j]; bap[j] = t
					}
			if (nb == 1) {
				printf "%s|主摄|%s|%s\n", bid[1], bfl[1], bap[1]
			} else if (nb == 2) {
				printf "%s|超广角|%s|%s\n", bid[1], bfl[1], bap[1]
				printf "%s|主摄|%s|%s\n",   bid[2], bfl[2], bap[2]
			} else if (nb >= 3) {
				printf "%s|超广角|%s|%s\n", bid[1], bfl[1], bap[1]
				printf "%s|主摄|%s|%s\n",   bid[2], bfl[2], bap[2]
				for (i = 3; i <= nb; i++)
					printf "%s|长焦%s|%s|%s\n", bid[i], (i > 3 ? i - 2 : ""), bfl[i], bap[i]
			}
			# 焦距拿不到的后摄：如实标未知，不猜位置
			for (i = 1; i <= nn; i++)
				printf "%s|未知（焦距不可读）|?|%s\n", nid[i], nap[i]
		}'
}

# 角色名 -> camera id（取第一个匹配）
xc_cam_id_of_role() {
	_want="$1"
	xc_cam_role_map 2>/dev/null | awk -F'|' -v w="$_want" '
		{ r = $2
		  if (r == w) { print $1; exit }
		  # 支持"长焦"匹配"长焦1"/"长焦2"
		  if (w == "长焦" && r ~ /^长焦/) { print $1; exit } }'
}

# 列出 morpho 配置里**实际存在**的 camera id（用于校验目标是否有效）
xc_morpho_cam_ids() {
	_dev="$(xc_device_code 2>/dev/null)"
	[ -n "$_dev" ] || return 1
	for _f in $(xc_morpho_find_all 2>/dev/null) ; do
		awk -v dev="$_dev" '
			/<device[ \t]+name="/ {
				if (match($0, /name="[^"]*"/))
					inDev = (substr($0, RSTART + 6, RLENGTH - 7) == dev)
				next
			}
			inDev {
				if (match($0, /<camera[ \t]+id="[0-9]+"/))
					print substr($0, RSTART + 12, RLENGTH - 13)
			}' "$_f" 2>/dev/null
	done | sort -u
}
