#!/system/bin/env bash
# ============================================================================
#  成片 LUT 后处理：命令入口 / WebUI 协议 / 最新照片挑选
# ============================================================================
#  用假 xcam-lut 记录 xcamctl 实际转发的参数，检查：
#    - 不带/带 latest 都只看相机目录，不扫整个存储
#    - 扩展名大小写混合也认，派生图（_m9/_m3 及大小写变体）永远不参与挑最新
#    - 显式文件/目录输入真的带 --in 交给 native，参数不被 shell 吞掉
#    - 退出码/最后一行错误原样经 CLI 和 WebUI @XOK/@XERR 回传
#    - 单张成功才登记；现代 scan_file / 旧广播回退 / 规范化查询三态均如实回传
#    - 页面有按钮、独占进度胶囊、结果路径与三态反馈
#  只用临时目录，不碰真实 /sdcard，不改模块配置。
# ============================================================================

set -u

_dir="$(cd "$(dirname "$0")/.." && pwd)"
_tmp="$(mktemp -d "${TMPDIR:-/tmp}/xcam-lut-gate.XXXXXX")" || { echo "无法创建临时目录"; exit 1; }
cleanup() { [ -n "${_tmp:-}" ] && [ -d "$_tmp" ] && rm -rf "$_tmp"; }
trap cleanup EXIT HUP INT TERM

MODDIR="$_dir"
export MODDIR
export XCAM_LUT_CAMERA_DIR="$_tmp/camera album"
export XCAM_FAKE_ARGS="$_tmp/args.log"
export FAKE_FAIL=0
export XCAM_LUT_BIN=""
export XCAM_LUT_SCAN_POLLS=3
export XCAM_LUT_SCAN_DELAY=0
_pass=0
_fail=0
ok()  { _pass=$((_pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { _fail=$((_fail + 1)); printf '  FAIL %s\n' "$1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }
has() { grep -q -- "$1" "$2" 2>/dev/null; }
arg_is() { [ "$(sed -n "$1p" "$XCAM_FAKE_ARGS" 2>/dev/null)" = "$2" ]; }
arg_count() { [ "$(grep -c '' "$XCAM_FAKE_ARGS" 2>/dev/null)" = "$1" ]; }
run_ctl() {
	: > "$XCAM_FAKE_ARGS"
	: > "$XCAM_SCAN_LOG"
	: > "$XCAM_SCAN_COUNTER"
	sh "$_dir/system/bin/xcamctl" "$@" >"$_tmp/stdout" 2>"$_tmp/stderr" </dev/null
	_rc=$?
	_out="$(cat "$_tmp/stdout" 2>/dev/null)"
	_err="$(cat "$_tmp/stderr" 2>/dev/null)"
}

mkdir -p "$XCAM_LUT_CAMERA_DIR" "$_tmp/empty" "$_tmp/derived_only" "$_tmp/相册 album" "$_tmp/fakebin"
_cam="$XCAM_LUT_CAMERA_DIR"

# 假 content/am 放在 PATH 最前；xcamctl 只把系统目录追加在后面，所以主机测试不会碰真设备。
# 每条调用一行、参数用 TAB 分隔，完整记录实际 URI / 请求方法 / 路径 / SQL where。
export XCAM_SCAN_LOG="$_tmp/media-scan.log"
export XCAM_SCAN_COUNTER="$_tmp/media-query.counter"
: > "$XCAM_SCAN_LOG"
: > "$XCAM_SCAN_COUNTER"
export XCAM_FAKE_CONTENT_CALL_RC=0
export XCAM_FAKE_AM_RC=0
export XCAM_FAKE_QUERY_MODE=id
export XCAM_FAKE_QUERY_AFTER=2
cat > "$_tmp/fakebin/content" <<'EOF'
#!/bin/sh
{
	printf 'content'
	for a in "$@"; do printf '\t%s' "$a"; done
	printf '\n'
} >> "$XCAM_SCAN_LOG" 2>/dev/null || exit 90
case "${1:-}" in
	call)
		printf 'Result: Bundle[{fake-scan=accepted}]\n'
		exit "${XCAM_FAKE_CONTENT_CALL_RC:-0}"
		;;
	query)
		case "${XCAM_FAKE_QUERY_MODE:-id}" in
			id) printf 'Row: 0 _id=42\n'; exit 0 ;;
			fail) printf 'Error while accessing provider: permission denied\n' >&2; exit 2 ;;
			late)
				n=0
				[ -s "$XCAM_SCAN_COUNTER" ] && n="$(cat "$XCAM_SCAN_COUNTER")"
				case "$n" in ''|*[!0-9]*) n=0 ;; esac
				n=$((n + 1))
				printf '%s\n' "$n" > "$XCAM_SCAN_COUNTER"
				if [ "$n" -ge "${XCAM_FAKE_QUERY_AFTER:-2}" ]; then printf 'Row: 0 _id=99\n'; fi
				exit 0
				;;
			*) exit 0 ;;
		esac
		;;
esac
exit 1
EOF
cat > "$_tmp/fakebin/am" <<'EOF'
#!/bin/sh
{
	printf 'am'
	for a in "$@"; do printf '\t%s' "$a"; done
	printf '\n'
} >> "$XCAM_SCAN_LOG" 2>/dev/null || exit 90
printf 'Broadcasting: Intent { act=android.intent.action.MEDIA_SCANNER_SCAN_FILE (has data) }\n'
exit "${XCAM_FAKE_AM_RC:-0}"
EOF
chmod +x "$_tmp/fakebin/content" "$_tmp/fakebin/am"
export PATH="$_tmp/fakebin:$PATH"
set_scan() { export XCAM_FAKE_QUERY_MODE="$1" XCAM_FAKE_CONTENT_CALL_RC="$2" XCAM_FAKE_AM_RC="$3"; }
scan_has() { grep -Fxq -- "$1" "$XCAM_SCAN_LOG" 2>/dev/null; }
scan_count() { awk -F '	' -v a="$1" -v b="${2:-}" '$1 == a && (b == "" || $2 == b) { n++ } END { print n + 0 }' "$XCAM_SCAN_LOG"; }
call_line() { printf 'content\tcall\t--uri\tcontent://media\t--method\tscan_file\t--arg\t%s' "$1"; }
query_line() { printf 'content\tquery\t--uri\tcontent://media/external/images/media\t--projection\t_id\t--where\t_data=\x27%s\x27' "$1"; }
am_line() { printf 'am\tbroadcast\t-a\tandroid.intent.action.MEDIA_SCANNER_SCAN_FILE\t-d\tfile://%s' "$1"; }

echo '== 一、面板入口与静态约束 =='
_html="$_dir/webroot/index.html"
check 'WebUI 有 M9 按钮' "has 'id=\"lut-m9\"' '$_html'"
check 'WebUI 有 M3 按钮' "has 'id=\"lut-m3\"' '$_html'"
check 'WebUI 按钮调用 runLut' "has 'runLut(' '$_html'"
check 'WebUI 结果区存在' "has 'id=\"lutnote\"' '$_html'"
check 'WebUI 成片另存结果提示' "has '成片已另存' '$_html'"
check 'WebUI 对 lut 使用 300 秒超时' "has 'callWithTimeout(\"lut \" + style' '$_html' && has '300000' '$_html'"
check 'WebUI 两按钮有互斥门闩并在回调恢复' "has 'var lutBusy = false' '$_html' && has 'lutBusy = true' '$_html' && has 'm9btn.disabled = true; m3btn.disabled = true' '$_html' && has 'm9btn.disabled = false; m3btn.disabled = false' '$_html'"
check 'WebUI 仍使用本机执行桥而非外部请求' "has 'runLut' '$_html' && ! has 'fetch(\"http' '$_html'"
check 'xcamctl 帮助已登记 lut 命令' "has 'xcamctl lut m9|m3' '$_dir/system/bin/xcamctl'"
check '随包 Android 二进制存在且是 AArch64 PIE ELF' "[ -s '$_dir/system/bin/xcam-lut' ] && [ \"\$(od -An -tx1 -N20 '$_dir/system/bin/xcam-lut' | tr -d ' \\n')\" = '7f454c460201010000000000000000000300b700' ]"

echo '== 二、参数错误与不可用提示 =='
XCAM_LUT_BIN="$_tmp/does-not-exist"
run_ctl lut
check 'lut 无样式返回非零并给用法' "[ $_rc -ne 0 ] && printf '%s' \"\$_out\" | grep -q '用法: xcamctl lut'"
run_ctl lut m6
check '非法样式在启动二进前拦下' "[ $_rc -ne 0 ] && printf '%s' \"\$_out\" | grep -q '只能是 m9 或 m3' && ! grep -q . \"\$XCAM_FAKE_ARGS\""
run_ctl lut --help
check 'lut --help 不要求二进制并返回 0' "[ $_rc -eq 0 ] && printf '%s' \"\$_out\" | grep -q '用法: xcamctl lut'"
XCAM_LUT_BIN="$_tmp/does-not-exist"
run_ctl lut m9
check '缺少二进制返回失败和 arm64 说明' "[ $_rc -ne 0 ] && printf '%s' \"\$_out\" | grep -q '未找到可执行的 xcam-lut'"

echo '== 三、最新可处理照片挑选 =='
printf 'old' > "$_cam/old.JPG"
printf 'mixed' > "$_cam/IMG newest mixed.JpEg"
printf 'derived-m9' > "$_cam/IMG newest mixed_m9.JPG"
printf 'derived-M3' > "$_cam/other_M3.JPeG"
printf 'derived-mixed' > "$_cam/last_m9.Jpg"
printf 'her' > "$_cam/old_m3.JPEG"
printf 'text' > "$_cam/notes.txt"
mkdir -p "$_cam/folder.jpg"
touch -t 202601010101 "$_cam/old.JPG"
touch -t 202601010102 "$_cam/old_m3.JPEG"
touch -t 202601010800 "$_cam/IMG newest mixed.JpEg"
touch -t 202601010900 "$_cam/IMG newest mixed_m9.JPG"
touch -t 202601010901 "$_cam/other_M3.JPeG"
touch -t 202601010902 "$_cam/last_m9.Jpg"
touch -t 202601010959 "$_cam/notes.txt" "$_cam/folder.jpg"
_photo="$_cam/IMG newest mixed.JpEg"
_want_m9="$_cam/IMG newest mixed_m9.jpg"
_want_m3="$_cam/IMG newest mixed_m3.jpg"

printf '#!/bin/sh\n' > "$_tmp/fake-lut"
cat >> "$_tmp/fake-lut" <<'EOF'
for a in "$@"; do printf '%s\n' "$a" >> "$XCAM_FAKE_ARGS"; done
inp=""; outp=""
while [ "$#" -gt 0 ]; do
	case "$1" in
		--in) shift; inp="${1:-}" ;;
		--out) shift; outp="${1:-}" ;;
	esac
	shift 2>/dev/null || break
done
if [ "$FAKE_FAIL" = "1" ]; then
	printf '第一行日志\n假失败详情\n' >&2
	exit 3
fi
if [ -n "$outp" ] && [ ! -d "$outp" ]; then printf 'fake-jpeg-output' > "$outp" || exit 4; fi
exit 0
EOF
chmod +x "$_tmp/fake-lut"
XCAM_LUT_BIN="$_tmp/fake-lut"
export XCAM_LUT_BIN

# 用真实可执行文件路径验证“仅由 xcamctl 找到二进制”，不替换成 shell 函数。
run_ctl lut m9
check '无参数默认 M9 且找到混合大小写的最新原图' "[ $_rc -eq 0 ] && arg_is 1 '--style' && arg_is 2 'm9' && arg_is 3 '--in' && arg_is 4 '$_photo' && arg_is 5 '--out' && arg_is 6 '$_want_m9' && arg_count 6"
check 'M9 成片实际写入默认派生名' "[ -s '$_want_m9' ]"
run_ctl lut m3 latest --quality 65
check '显式 latest 选 M3，保留 --quality 转发' "[ $_rc -eq 0 ] && arg_is 2 'm3' && arg_is 4 '$_photo' && arg_is 6 '$_want_m3' && arg_is 7 '--quality' && arg_is 8 '65' && arg_count 8"
rm -f "$_want_m3"
run_ctl lut m3 latest --quality 65
check 'M3 成片实际写入默认派生名' "[ -s '$_want_m3' ]"

XCAM_LUT_CAMERA_DIR="$_tmp/empty"
run_ctl lut m9
check '空目录没有照片时明确报错且不调二进' "[ $_rc -ne 0 ] && printf '%s' \"\$_out\" | grep -q '没有可处理的 JPEG' && ! grep -q . \"\$XCAM_FAKE_ARGS\""
XCAM_LUT_CAMERA_DIR="$_tmp/derived_only"
for _dn in only_m9.jpg ONLY_M3.JPEG weird_m9.Jpg x_M9.jPeG; do printf 'x' > "$XCAM_LUT_CAMERA_DIR/$_dn"; done
run_ctl lut m9
check '目录里只有派生图不会反复套娃调色' "[ $_rc -ne 0 ] && printf '%s' \"\$_out\" | grep -q '没有可处理的 JPEG' && ! grep -q . \"\$XCAM_FAKE_ARGS\""
XCAM_LUT_CAMERA_DIR="$_cam"

echo '== 四、显式文件/目录参数原样交给 native =='
_src="$_tmp/source one.jpg"
_dst="$_tmp/out one.jpg"
run_ctl lut m9 "$_src" --quality 82 --out "$_dst"
check '显式文件注入 --in 并保留质量与输出参数' "[ $_rc -eq 0 ] && arg_is 1 '--style' && arg_is 2 'm9' && arg_is 3 '--in' && arg_is 4 '$_src' && arg_is 5 '--quality' && arg_is 6 '82' && arg_is 7 '--out' && arg_is 8 '$_dst' && arg_count 8 && [ -s '$_dst' ]"
run_ctl lut m3 "$_tmp/相册 album"
check '显式目录注入 --in，不吞含空格中文路径' "[ $_rc -eq 0 ] && arg_is 1 '--style' && arg_is 2 'm3' && arg_is 3 '--in' && arg_is 4 '$_tmp/相册 album' && arg_count 4"
run_ctl lut m9 --in "$_src" --out "$_tmp/advanced.jpg"
check '已经写 --in 的高级调用不重复注入' "[ $_rc -eq 0 ] && arg_is 1 '--style' && arg_is 2 'm9' && arg_is 3 '--in' && arg_is 4 '$_src' && arg_is 5 '--out' && arg_is 6 '$_tmp/advanced.jpg' && arg_count 6"

echo '== 五、失败回传与 WebUI @XOK/@XERR =='
FAKE_FAIL=1
run_ctl lut m9
check 'CLI 不吞 native 非零退出码和最后一行错误' "[ $_rc -eq 3 ] && printf '%s' \"\$_err\" | grep -q '假失败详情'"
run_ctl webui lut m3
check 'WebUI 失败回传 @XERR + native 最后一行' "[ $_rc -ne 0 ] && [ \"\$_out\" = '@XERR	假失败详情' ]"
FAKE_FAIL=0
run_ctl webui lut m3
check 'WebUI 成功回传 @XOK lut + 成片完整路径 + 入库状态' "[ $_rc -eq 0 ] && [ \"\$_out\" = '@XOK	lut	$_want_m3	indexed' ] && [ -s '$_want_m3' ]"
check 'WebUI 只调用一次 native，参数与 CLI 一致' "arg_is 1 '--style' && arg_is 2 'm3' && arg_is 3 '--in' && arg_is 4 '$_photo' && arg_is 5 '--out' && arg_is 6 '$_want_m3' && arg_count 6"
run_ctl webui lut m6
check 'WebUI 拒绝非法样式且不启动二进' "[ $_rc -ne 0 ] && [ \"\$_out\" = '@XERR	LUT 样式只能是 m9 或 m3' ] && ! grep -q . \"\$XCAM_FAKE_ARGS\""
XCAM_LUT_CAMERA_DIR="$_tmp/empty"
run_ctl webui lut m9
check 'WebUI 没照片时回传可读错误且不启动二进' "[ $_rc -ne 0 ] && printf '%s' \"\$_out\" | grep -q '@XERR	没有可处理的 JPEG' && ! grep -q . \"\$XCAM_FAKE_ARGS\""
XCAM_LUT_CAMERA_DIR="$_cam"
XCAM_LUT_BIN="$_tmp/missing-bin"
run_ctl webui lut m9
check 'WebUI 缺 arm64 二进制时回传明确不可用' "[ $_rc -ne 0 ] && printf '%s' \"\$_out\" | grep -q '@XERR	xcam-lut 不可用' && ! grep -q . \"\$XCAM_FAKE_ARGS\""

echo '== 六、媒体库登记三态（假 content/am，覆盖 xcamctl 后端）=='
XCAM_LUT_BIN="$_tmp/fake-lut"
set_scan id 0 0
run_ctl webui lut m3
_c_line="$(call_line "$_want_m3")"
_q_line="$(query_line "$_want_m3")"
check '现代 scan_file 秒查到 _id：indexed，只查询一次且不走旧广播' "[ $_rc -eq 0 ] && [ \"\$_out\" = '@XOK	lut	$_want_m3	indexed' ] && scan_has \"\$_c_line\" && scan_has \"\$_q_line\" && [ \"\$(scan_count content call)\" = 1 ] && [ \"\$(scan_count content query)\" = 1 ] && [ \"\$(scan_count am)\" = 0 ]"

set_scan none 1 0
run_ctl webui lut m3
_c_line="$(call_line "$_want_m3")"
_a_line="$(am_line "$_want_m3")"
_q_line="$(query_line "$_want_m3")"
check '现代接口失败时回退旧广播成功、查询无结果：如实回传 submitted，不冒称 indexed' "[ $_rc -eq 0 ] && [ \"\$_out\" = '@XOK	lut	$_want_m3	submitted' ] && scan_has \"\$_c_line\" && scan_has \"\$_a_line\" && scan_has \"\$_q_line\" && [ \"\$(scan_count content call)\" = 1 ] && [ \"\$(scan_count am)\" = 1 ] && [ \"\$(scan_count content query)\" = 3 ]"

set_scan fail 1 1
run_ctl webui lut m3
_c_line="$(call_line "$_want_m3")"
_a_line="$(am_line "$_want_m3")"
_q_line="$(query_line "$_want_m3")"
check '现代接口与旧广播都失败、查询也失败：仍返回成片但登记状态为 failed' "[ $_rc -eq 0 ] && [ \"\$_out\" = '@XOK	lut	$_want_m3	failed' ] && scan_has \"\$_c_line\" && scan_has \"\$_a_line\" && scan_has \"\$_q_line\" && [ \"\$(scan_count content call)\" = 1 ] && [ \"\$(scan_count am)\" = 1 ] && [ \"\$(scan_count content query)\" = 3 ]"

set_scan id 0 0
_norm_fn="$(sed -n '/^xc_lut_media_normalize_path()/,/^}/p' "$_dir/system/bin/xcamctl")"
eval "$_norm_fn"
check '媒体库查询路径把 /sdcard 别名规范到 /storage/emulated/0' "[ \"\$(xc_lut_media_normalize_path /sdcard/DCIM/a.jpg)\" = '/storage/emulated/0/DCIM/a.jpg' ] && [ \"\$(xc_lut_media_normalize_path /storage/emulated/0/DCIM/a.jpg)\" = '/storage/emulated/0/DCIM/a.jpg' ] && [ \"\$(xc_lut_media_normalize_path /sdcard2/a.jpg)\" = '/sdcard2/a.jpg' ]"

echo
printf '通过: %s 失败: %s\n' "$_pass" "$_fail"
[ "$_fail" -eq 0 ]
