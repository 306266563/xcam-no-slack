#!/system/bin/env bash
# WebUI 性能路径回归：整页快照的命中/失效/防腐、硬件缓存自愈、后台 apply 单 worker 合并。
# 全程只操作 mktemp 隔离副本，不启动真实应用；故意不设硬性秒表阈值，避免慢主机误报。
set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_tmp="$(mktemp -d)"
trap 'rm -rf "$_tmp"' EXIT HUP INT TERM
_mod="$_tmp/mod"
mkdir -p "$_mod/system/bin" "$_mod/config" "$_mod/run"
cp "$_root/system/bin/xcamctl" "$_root/system/bin/xcam_common.sh" "$_root/system/bin/xcam_apply.sh" "$_mod/system/bin/" || exit 1
cp "$_root/module.prop" "$_mod/" || exit 1
cp "$_root/config/xcam.conf" "$_mod/config/" || exit 1
cp -R "$_root/profiles" "$_mod/" || exit 1
_pass=0 _fail=0
ok() { _pass=$((_pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { _fail=$((_fail + 1)); printf '  FAIL %s\n' "$1"; }
expect_eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1（期望 [$2]，实际 [$3]）"; fi; }
field() { printf '%s\n' "$1" | awk -F '\t' -v k="$2" '$1=="@XKV" && $2==k { print $3; exit }'; }
switch_val() { printf '%s\n' "$1" | awk -F '\t' -v k="$2" '$1=="@XKV" && $2=="switch" && $3==k { print $4; exit }'; }
run_state() { MODDIR="$_mod" XCAM_HAL_PREFIX="$_tmp/no-hal" XCAM_TEST_DUMPSYS_DIR="$_tmp/no-dump" sh "$_mod/system/bin/xcamctl" webui state </dev/null 2>/dev/null; }
now_ms() { date +%s%3N; }
_cam="$_mod/run/.camcache" _hal="$_mod/run/.halcache" _body="$_mod/run/.webuistate" _key="$_mod/run/.webuistate.key" _hw="$_mod/run/.webuihw"
printf '%s' 'com.android.camera|5.1.001360.0|510013600' > "$_cam"
printf '%s' 'held.so:abcdef012345' > "$_hal"

echo '== 一、硬件缓存与整页快照 =='
_t0="$(now_ms)"; _base="$(run_state)"; _t1="$(now_ms)"; _cold=$((_t1 - _t0))
[ -s "$_hw" ] && ok '硬件事实写入 .webuihw' || bad '硬件事实写入 .webuihw'
[ -s "$_body" ] && [ -s "$_key" ] && ok '整页快照及指纹写入' || bad '整页快照及指纹写入'
expect_eq '首次读取 camera 缓存真值' '5.1.001360.0' "$(field "$_base" camver)"
expect_eq '首次读取 HAL 缓存真值' 'held.so:abcdef012345' "$(field "$_base" hal)"
expect_eq '硬件缓存九个键加结束标记' '10' "$(wc -l < "$_hw" | tr -d ' ')"
_mt1="$(stat -c %y "$_body" 2>/dev/null)"
sleep 1
_t0="$(now_ms)"; _warm="$(run_state)"; _t1="$(now_ms)"; _hot=$((_t1 - _t0))
expect_eq '快照命中输出与冷读逐字节一致' "$_base" "$_warm"
expect_eq '命中时不重新渲染写快照' "$_mt1" "$(stat -c %y "$_body" 2>/dev/null)"
printf '  info 隔离主机冷读 %s ms，快照热读 %s ms（仅供趋势，不作机器无关阈值）\n' "$_cold" "$_hot"
printf '%s' 'com.other.camera|9.9.9|123' > "$_cam"
expect_eq '相机缓存内容变化立即使整页失效' '9.9.9' "$(field "$(run_state)" camver)"
printf '%s' 'com.android.camera|5.1.001360.0|510013600' > "$_cam"
_base="$(run_state)"
_wantdbg=true
[ "$(switch_val "$_base" DEBUG)" = "true" ] && _wantdbg=false
printf 'DEBUG=%s\n' "$_wantdbg" > "$_mod/run/applied.conf"
expect_eq 'applied.conf 改写使旧快照失效并显示新开关值' "$_wantdbg" "$(switch_val "$(run_state)" DEBUG)"
rm -f "$_mod/run/applied.conf"
_base="$(run_state)"

echo '== 二、脏缓存、超时与自愈 =='
printf '\nGARBAGE' >> "$_body"
expect_eq '被篡改的整页快照不采用，重算输出正确' "$_base" "$(run_state)"
printf 'bad-key' > "$_key"
expect_eq '指纹文件损坏触发重算' "$_base" "$(run_state)"
touch -d '2 minutes ago' "$_body"
_oldmt="$(stat -c %Y "$_body")"
expect_eq '超时快照仍先返回可验证的重算结果' "$_base" "$(run_state)"
[ "$(stat -c %Y "$_body")" -gt "$_oldmt" ] && ok '超时后写回新快照' || bad '超时后写回新快照'
rm -f "$_body" "$_key"
printf 'version\tBAD\nversion\tBAD\n#end\n' > "$_hw"
expect_eq '重复/缺键硬件缓存被拒绝并现场重探' "$_base" "$(run_state)"
expect_eq '损坏的硬件缓存已被完整修复' '10' "$(wc -l < "$_hw" | tr -d ' ')"
expect_eq '修复后的硬件缓存只有一个结束标记' '1' "$(grep -c '^#end$' "$_hw")"
rm -f "$_body" "$_key"
touch -d '2 hours ago' "$_hw"
_oldhw="$(stat -c %Y "$_hw")"
expect_eq '超时硬件缓存重探输出一致' "$_base" "$(run_state)"
[ "$(stat -c %Y "$_hw")" -gt "$_oldhw" ] && ok '超时硬件缓存已刷新' || bad '超时硬件缓存已刷新'

echo '== 三、后台 apply 单 worker 合并 =='
_lock="$_mod/run/.webui-apply.lock" _log="$_tmp/apply.log" _mark="$_tmp/worker-active"
_fake="$_tmp/fake-apply.sh"
cat > "$_fake" <<'EOF'
#!/system/bin/env sh
printf 'START %s %s %s\n' "$$" "${1:-}" "${2:-}" >> "$FAKE_LOG"
mkdir "$FAKE_MARK" 2>/dev/null || printf 'OVERLAP\n' >> "$FAKE_LOG"
sleep 0.35
printf 'END %s %s\n' "$$" "${2:-}" >> "$FAKE_LOG"
rmdir "$FAKE_MARK" 2>/dev/null
EOF
chmod +x "$_fake"
export FAKE_LOG="$_log" FAKE_MARK="$_mark"
sed '$d' "$_mod/system/bin/xcamctl" > "$_tmp/lib.sh"
MODDIR="$_mod"; XC_MODSTATE="$_mod/run/state"; XCAM_WEBUI_APPLY_BIN="$_fake"
# shellcheck disable=SC1090
. "$_mod/system/bin/xcam_common.sh"; . "$_mod/system/bin/xcam_apply.sh"; . "$_tmp/lib.sh"
printf '%s' profile-a > "$XC_MODSTATE"
printf dummy > "$_body"
printf dummy > "$_key"
xc_webui_bg_apply ""
[ ! -e "$_body" ] && [ ! -e "$_key" ] && ok '入队即失效旧页面快照' || bad '入队即失效旧页面快照'
sleep 0.05; printf '%s' profile-b > "$XC_MODSTATE"
xc_webui_bg_apply ""
sleep 0.05; printf '%s' profile-c > "$XC_MODSTATE"
xc_webui_bg_apply ""
_i=0
while [ "$_i" -lt 80 ]; do
	[ -s "$_log" ] && [ ! -d "$_lock" ] && grep -q '^END' "$_log" && break
	sleep 0.1; _i=$((_i + 1))
done
_starts="$(grep -c '^START' "$_log" 2>/dev/null || true)"
_ends="$(grep -c '^END' "$_log" 2>/dev/null || true)"
# 三次入队最多对应三轮；前一轮若在下次入队前已结束（并发门禁忙时更常见），
# 实际会跑三轮，这仍是单 worker 串行。只断言不超三次、全部配对收尾。
if [ "$_starts" -ge 1 ] && [ "$_starts" -le 3 ] && [ "$_starts" = "$_ends" ]; then ok "三次入队最多跑 ${_starts} 轮且全部收尾"; else bad "worker 轮次异常 starts=$_starts ends=$_ends"; fi
if grep -q '^OVERLAP' "$_log" 2>/dev/null; then bad 'detected 并行 apply'; else ok '全程没有并行 worker'; fi
expect_eq '最后执行的是最新档位 profile-c' 'profile-c' "$(awk '/^START/{p=$4} END{print p}' "$_log")"
[ ! -d "$_lock" ] && ok '完成后锁已释放' || bad '完成后锁已释放'

rm -f "$_log"; mkdir -p "$_lock"; printf '999999' > "$_lock/pid"; printf '%s' profile-d > "$XC_MODSTATE"
xc_webui_bg_apply ""
_i=0; while [ "$_i" -lt 60 ]; do [ -s "$_log" ] && [ ! -d "$_lock" ] && grep -q '^END' "$_log" && break; sleep 0.1; _i=$((_i + 1)); done
if grep -q '^START.*profile-d' "$_log" 2>/dev/null && [ ! -d "$_lock" ]; then ok '已死 worker 的遗留锁可回收'; else bad '已死 worker 的遗留锁可回收'; fi

echo ''
printf '通过 %s 项，失败 %s 项\n' "$_pass" "$_fail"
[ "$_fail" = "0" ] || exit 1
exit 0
