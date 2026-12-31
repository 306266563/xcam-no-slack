#!/bin/sh
# test/test-autowm.sh —— v1.8.14 自动水印（徕卡主题联动）
# 主机沙箱：假目录 + 假 xcam-lut，覆盖 once 幂等、旧照跳过、派生图跳过、
# 开关 on/off、service.sh 开机拉起与停用不拉起。

_dir="$(cd "$(dirname "$0")/.." && pwd)"
_pass=0; _fail=0
check() {
	if eval "$2"; then _pass=$((_pass + 1)); printf '  ok   %s\n' "$1"
	else _fail=$((_fail + 1)); printf '  FAIL %s\n' "$1"; fi
}

_tmp="$(mktemp -d)" || exit 1
trap 'rm -rf "$_tmp"' EXIT
mkdir -p "$_tmp/cam" "$_tmp/system/bin" "$_tmp/run" "$_tmp/config"
printf 'id=xcam_test\n' > "$_tmp/module.prop"
cp "$_dir/system/bin/xcam_common.sh" "$_dir/system/bin/xcam_apply.sh" "$_tmp/system/bin/"

cat > "$_tmp/system/bin/xcam-lut" <<'EOF'
#!/bin/sh
echo "$@" >> "$FAKE_LOG"
_out=""; _prev=""
for _a in "$@"; do
	[ "$_prev" = "--out" ] && _out="$_a"
	_prev="$_a"
done
[ -n "$_out" ] && printf 'WM' > "$_out"
exit 0
EOF
chmod +x "$_tmp/system/bin/xcam-lut"

cat > "$_tmp/config/xcam.conf" <<'EOF'
ENABLE=true
ENABLE_LEICA_THEME=true
EOF
printf 'ENABLE_AUTO_WATERMARK=true\n' > "$_tmp/run/applied.conf"


export MODDIR="$_tmp"
export XCAM_LUT_BIN="$_tmp/system/bin/xcam-lut"
export XCAM_LUT_CAMERA_DIR="$_tmp/cam"
export XCAM_WATERMARK_CONF="$_tmp/watermark.conf"
export XCAM_AUTOWM_STATE_FILE="$_tmp/run/autowm.state"
export XCAM_AUTOWM_PID_FILE="$_tmp/run/autowm.pid"
export FAKE_LOG="$_tmp/fake.log"

run_ctl() {
	: > "$FAKE_LOG"
	sh "$_dir/system/bin/xcamctl" "$@" >"$_tmp/stdout" 2>"$_tmp/stderr" </dev/null
	_rc=$?
	_out="$(cat "$_tmp/stdout" 2>/dev/null)"
	_err="$(cat "$_tmp/stderr" 2>/dev/null)"
}

echo '== 一、配置与命令登记 =='
check 'config 默认开启 ENABLE_AUTO_WATERMARK=true' "grep -qx 'ENABLE_AUTO_WATERMARK=true' '$_dir/config/xcam.conf'"
check 'service.sh 引用自动水印开关' "grep -q 'ENABLE_AUTO_WATERMARK' '$_dir/service.sh'"
check 'xcamctl 注册 autowm 命令并出现在帮助里' "grep -q 'autowm)' '$_dir/system/bin/xcamctl' && grep -q 'xcamctl autowm' '$_dir/system/bin/xcamctl'"

echo '== 二、once：新照叠水印、旧照跳过、幂等、派生图不触发 =='
printf 'A' > "$_tmp/cam/old.jpg"
printf 'B' > "$_tmp/cam/new.jpg"
printf 'W' > "$_tmp/cam/zzz_wm.jpg"
touch -t 202601010000 "$_tmp/cam/old.jpg"
touch -t 202612292200 "$_tmp/cam/new.jpg" "$_tmp/cam/zzz_wm.jpg"
date -d '2026-12-29 21:00:00' +%s > "$_tmp/run/autowm.state"

run_ctl autowm once
check 'once 返回 0 且只处理一张新照' "[ $_rc -eq 0 ] && [ \"\$_out\" = '1' ]"
check '新照生成 _wm.jpg 并带齐水印参数' "[ -f '$_tmp/cam/new_wm.jpg' ] && grep -q -- '--in .*new.jpg --out .*new_wm.jpg --watermark --wm-preset classic --wm-pos br --wm-scale 60 --wm-margin 20 --wm-fields model,params,date,gps' '$_tmp/fake.log'"
check '旧照不生成水印' "[ ! -e '$_tmp/cam/old_wm.jpg' ]"
check '原图字节不变' "[ \"\$(cat '$_tmp/cam/new.jpg')\" = 'B' ]"

run_ctl autowm once
check '二次运行不重复生成（幂等）' "[ $_rc -eq 0 ] && [ \"\$_out\" = '0' ] && [ ! -s '$_tmp/fake.log' ]"

echo '== 二·续、自动水印沿用 watermark.conf 样式（v1.8.19）=='
# 预设只剩 classic（v1.8.15 砍掉其余预设），这里改 pos/scale/margin/fields 验证 conf 真的被读到。
printf 'WM_PRESET=classic\nWM_POS=tl\nWM_SCALE=40\nWM_MARGIN=10\nWM_FIELDS=model,date\n' > "$XCAM_WATERMARK_CONF"
printf 'C' > "$_tmp/cam/new2.jpg"
touch -t 202612292300 "$_tmp/cam/new2.jpg"
run_ctl autowm once
check 'watermark.conf 的样式被自动水印使用' "[ $_rc -eq 0 ] && [ \"\$_out\" = '1' ] && grep -q -- '--in .*new2.jpg --out .*new2_wm.jpg --watermark --wm-preset classic --wm-pos tl --wm-scale 40 --wm-margin 10 --wm-fields model,date' '$_tmp/fake.log'"
rm -f "$XCAM_WATERMARK_CONF"
printf 'D' > "$_tmp/cam/new3.jpg"
touch -t 202612292330 "$_tmp/cam/new3.jpg"
run_ctl autowm once
check '没有 watermark.conf 时回默认 classic' "[ $_rc -eq 0 ] && [ \"\$_out\" = '1' ] && grep -q -- '--in .*new3.jpg --out .*new3_wm.jpg --watermark --wm-preset classic --wm-pos br --wm-scale 60 --wm-margin 20 --wm-fields model,params,date,gps' '$_tmp/fake.log'"


echo '== 二·续二、停摆空窗在恢复时被复位到 catchup 窗口（v1.8.20）=='
# 模拟停摆：基准停在 40 分钟前，此时落盘一张 10 分钟前的照片；恢复后应补上它、且不碰更早的旧照。
_now=$(date +%s); echo $((_now - 2400)) > "$_tmp/run/autowm.state"
printf 'E' > "$_tmp/cam/stale1.jpg"
touch -d "@$((_now - 600))" "$_tmp/cam/stale1.jpg"
printf 'F' > "$_tmp/cam/too_old.jpg"
touch -d "@$((_now - 7200))" "$_tmp/cam/too_old.jpg"
XCAM_AUTOWM_CATCHUP=900 sh "$_dir/system/bin/xcamctl" autowm watch >/dev/null 2>&1 &
_wpid=$!
# 并发跑时机器慢，轮询首轮可能晚于 3s；多等一轮，最多 15s，看到结果就停
_i=0; while [ $_i -lt 15 ] && [ ! -f "$_tmp/cam/stale1_wm.jpg" ]; do sleep 1; _i=$((_i + 1)); done
kill "$_wpid" 2>/dev/null || true
check '停摆空窗内的照片在恢复后被补上' "[ -f '$_tmp/cam/stale1_wm.jpg' ]"
check '停摆前的旧照仍不会被补' "[ ! -e '$_tmp/cam/too_old_wm.jpg' ]"
echo '== 三、开关 off/on =='
run_ctl autowm off
check 'off 写 applied.conf 为 false 且返回 0' "[ $_rc -eq 0 ] && grep -qx 'ENABLE_AUTO_WATERMARK=false' '$_tmp/run/applied.conf'"
run_ctl autowm on
check 'on 写 applied.conf 为 true' "[ $_rc -eq 0 ] && grep -qx 'ENABLE_AUTO_WATERMARK=true' '$_tmp/run/applied.conf'"

run_ctl autowm status
check 'status 如实报告两个开关' "printf '%s' \"\$_out\" | grep -q '徕卡主题: true' && printf '%s' \"\$_out\" | grep -q '自动水印: true'"

echo '== 四、watch 门控：开关关闭立即退出 =='
# watch 跑起来会常驻轮询：先显式关掉自动水印，再用 timeout 15 跑；若 15 秒没退则算失败（rc=124）
run_ctl autowm off >/dev/null 2>&1
: > "$FAKE_LOG"
timeout 15 sh "$_dir/system/bin/xcamctl" autowm watch >"$_tmp/stdout" 2>"$_tmp/stderr" </dev/null
_rc=$?
check 'ENABLE_LEICA_THEME=true 自动水印=false 时 watch 立即退出（不退则 timeout 124）' "[ $_rc -eq 0 ]"
run_ctl autowm off >/dev/null 2>&1

echo '== 五、service.sh 判据 =='
check 'service.sh 在读 ENABLE_LEICA_THEME 与 ENABLE_AUTO_WATERMARK 后才拉起/停止' "grep -q 'ENABLE_LEICA_THEME false' '$_dir/service.sh' && grep -q 'nohup xcamctl autowm watch' '$_dir/service.sh'"

echo
printf '通过: %s 失败: %s\n' "$_pass" "$_fail"
[ "$_fail" -eq 0 ]
