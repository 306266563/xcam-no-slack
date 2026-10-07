#!/bin/sh
# ============================================================================
#  test/camera-list-fallback.sh —— xc_camera_list 的 provider 未运行回退
#
#  为什么需要（真机实测，2026-10-03，MIX 2S）
#  用户两次刷包自检，xc_camera_list 两次都返回空。原因不是解析器错，
#  而是相机 provider 惰性启动 —— 开机后没开过相机时：
#      Number of camera devices: 0
#  于是解析结果为空，而且不报错（dumpsys 的其它段落照样有内容）。
#
#  更关键的推论：KernelSU 每次装模块都会重启，模块自检是开机后立刻跑的，
#  那一刻相机 App 从没被打开过 —— 所以"刷机后自检"这条路必然拿不到。
#
#  本测试锁住的行为
#    ① 有摄像头 -> 正常解析 + 写入缓存
#    ② 没摄像头但有缓存 -> 回退缓存 + stderr 明确说"这是缓存值"
#    ③ 没摄像头且无缓存 -> 返回非零 + stderr 说明原因与解决办法
#  这三条都是"静默失效 vs 说清楚"的分界，必须锁住。
#
#  用法: sh test/camera-list-fallback.sh [仓库根目录]
# ============================================================================

SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32m[ok]\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31m[FAIL]\033[0m %s\n' "$1"; }

for need in "$SRC/system/bin/xcam_common.sh" "$SRC/test/fixtures/dumpsys-android10.txt"; do
	[ -f "$need" ] || { printf '  [跳过] 缺少 %s\n\n  通过: 0   失败: 0   警告: 1\n' "$need"; exit 0; }
done

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT INT TERM
mkdir -p "$T/fb" "$T/mod/run" "$T/mod/config"
cp "$SRC/config/sensors.list" "$T/mod/config/" 2>/dev/null

# 真机那份"0 颗"的 dumpsys 最小复现（关键：这段没有 Facing/aperture）
cat > "$T/zero.txt" <<'EOF'

== Service global info: ==

Number of camera devices: 0
Number of normal camera devices: 0
Active Camera Clients:
[]
  10-03 18:15:59 : REMOVE device 0, reason: (Device status changed from 1 to 0)

== Vendor tags: ==
  Dumping configured vendor tag descriptors: 304 entries
EOF

# 假 getprop
printf '#!/bin/sh\ncase "$1" in\n  ro.product.device) printf "polaris\\n" ;;\n  ro.board.platform) printf "sdm845\\n" ;;\n  *) printf "\\n" ;;\nesac\n' > "$T/fb/getprop"
chmod +x "$T/fb/getprop"

# 假 dumpsys：由 $T/mode 决定返回哪份
cat > "$T/fb/dumpsys" <<EOF
#!/bin/sh
case "\$1" in
	media.camera)
		if [ -f "$T/mode" ] && [ "\$(cat "$T/mode")" = "zero" ]; then
			cat "$T/zero.txt"
		else
			cat "$SRC/test/fixtures/dumpsys-android10.txt"
		fi
		;;
	*) exit 0 ;;
esac
EOF
chmod +x "$T/fb/dumpsys"

# 假 cmd / service：唤醒尝试（应当被无害调用）
printf '#!/bin/sh\nexit 0\n' > "$T/fb/cmd";   chmod +x "$T/fb/cmd"
printf '#!/bin/sh\nexit 0\n' > "$T/fb/service"; chmod +x "$T/fb/service"
# 假 sleep：避免测试真的等 1 秒
printf '#!/bin/sh\nexit 0\n' > "$T/fb/sleep"; chmod +x "$T/fb/sleep"

PATH="$T/fb:$PATH"; export PATH
MODDIR="$T/mod"
XC_CONF_DEFAULT="$SRC/config/xcam.conf"
XC_CONF_APPLIED="$T/mod/run/applied.conf"
export MODDIR XC_CONF_DEFAULT XC_CONF_APPLIED

# 在子 shell 里跑，避免函数定义互相污染
run_case() {
	# $1 = mode(file|zero)  -> stdout 进 $2, stderr 进 $3
	printf '%s' "$1" > "$T/mode"
	MODDIR="$MODDIR" sh -c '
		. "'"$SRC"'/system/bin/xcam_common.sh" >/dev/null 2>&1
		xc_camera_list
	' > "$2" 2> "$3"
	printf '%s' "$?" > "$T/rc"
}

printf '\n== xc_camera_list：provider 未运行时的回退 ==\n'

CACHE="$T/mod/run/lastcams"

# ---- ① 有摄像头：正常解析 + 写缓存 ----------------------------------------
rm -f "$CACHE"
run_case file "$T/o1" "$T/e1"
_n="$(grep -c . "$T/o1" 2>/dev/null)"
if [ "$_n" -ge 4 ] 2>/dev/null; then
	ok "有摄像头时解析出 $_n 行"
else
	bad "有摄像头时应解析出多行，实际 $_n 行"
fi
# 光圈/焦距必须有值（这条同时守住"光圈解析"那个老 bug）
_ap="$(awk -F'|' '$3 != "" {n++} END {print n+0}' "$T/o1" 2>/dev/null)"
_fl="$(awk -F'|' '$4 != "" {n++} END {print n+0}' "$T/o1" 2>/dev/null)"
if [ "$_ap" -gt 0 ] 2>/dev/null && [ "$_fl" -gt 0 ] 2>/dev/null; then
	ok "光圈与焦距都解析出值（光圈 $_ap 行 / 焦距 $_fl 行）"
else
	bad "光圈或焦距为空（光圈 $_ap / 焦距 $_fl）"
fi
if [ -s "$CACHE" ]; then
	ok "成功读取后写入了缓存 run/lastcams"
else
	bad "成功读取后没有写缓存 —— 回退机制会失效"
fi

# ---- ② 没摄像头但有缓存：回退 + 明确说明 -------------------------------
run_case zero "$T/o2" "$T/e2"
if [ "$(cat "$T/o2")" = "$(cat "$T/o1")" ]; then
	ok "provider 未运行时回退到缓存值（与上次成功结果一致）"
else
	bad "回退结果与缓存不一致"
fi
if grep -q '缓存' "$T/e2" 2>/dev/null; then
	ok "stderr 明确说明这是缓存值（不伪装成实时值）"
else
	bad "回退到缓存时没有在 stderr 说明 —— 会让人以为是实时值"
fi

# ---- ③ 没摄像头且无缓存：非零 + 说明原因与办法 -------------------------
rm -f "$CACHE"
run_case zero "$T/o3" "$T/e3"
if [ "$(cat "$T/rc")" != "0" ]; then
	ok "无缓存时返回非零（调用方能感知失败）"
else
	bad "无缓存时仍返回 0 —— 会静默当成'没有摄像头'"
fi
if [ -z "$(cat "$T/o3")" ]; then
	ok "无缓存时 stdout 为空（不编造数据）"
else
	bad "无缓存时 stdout 却有内容 —— 可能在编造数据"
fi
if grep -q '相机' "$T/e3" 2>/dev/null && grep -q '原因' "$T/e3" 2>/dev/null; then
	ok "stderr 给出原因与解决办法（先开一次相机）"
else
	bad "stderr 说明不完整"
fi

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
