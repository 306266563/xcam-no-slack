#!/usr/bin/env bash
# ============================================================================
# 属性期望状态：单项关闭撤销、推荐绑定、回滚后不复活
# 在临时模块副本里用假 resetprop/getprop；不碰真机属性和正式 run。
# ============================================================================
set -u
_dir="$(cd "$(dirname "$0")/.." && pwd)"
_tmp="$(mktemp -d "${TMPDIR:-/tmp}/xcam-persist.XXXXXX")" || exit 1
[ "${XCAM_TEST_KEEP:-0}" = "1" ] || trap 'rm -rf "$_tmp"' EXIT HUP INT TERM
_mod="$_tmp/mod"
mkdir -p "$_mod/run" "$_tmp/fakebin" "$_tmp/props"
cp "$_dir/module.prop" "$_dir/post-fs-data.sh" "$_mod/" || exit 1
cp -R "$_dir/config" "$_dir/system" "$_dir/profiles" "$_mod/" || exit 1

_write_profile() {
	mkdir -p "$_mod/profiles/$1" || exit 1
	printf '%s\n' "$2" > "$_mod/profiles/$1/overrides.list" || exit 1
}
_write_profile main 'prop-set|ro.xcam.test.main|main'
_write_profile fast-camera 'prop-set|persist.vendor.camera.enableFPSLog|TRUE'
_write_profile perf-thread 'prop-set|persist.vendor.camera.hal.thread.priority|1'
_write_profile leica-theme 'prop-set|ro.leica.camera|true'
_write_profile safe-defaults 'prop-set|ro.xcam.test.safe|yes'
: > "$_mod/run/applied.conf"

printf 'orig-main' > "$_tmp/props/ro.xcam.test.main"
printf 'orig-fast' > "$_tmp/props/persist.vendor.camera.enableFPSLog"
printf 'orig-priority' > "$_tmp/props/persist.vendor.camera.hal.thread.priority"
printf 'orig-leica' > "$_tmp/props/ro.leica.camera"

cat > "$_tmp/fakebin/getprop" <<'SH'
#!/bin/sh
case "${1:-}" in
	init.svc.*) printf 'running'; exit 0 ;;
esac
if [ -f "$FC_STATE/${1:-}" ]; then cat "$FC_STATE/${1:-}"; fi
exit 0
SH
cat > "$_tmp/fakebin/resetprop" <<'SH'
#!/bin/sh
if [ "${1:-}" = "--delete" ]; then
	rm -f "$FC_STATE/${2:-}"
	printf 'DELETE=%s\n' "${2:-}" >> "$FC_LOG"
	exit 0
fi
[ "${1:-}" = "-n" ] && shift
[ "$#" -ge 2 ] || exit 1
printf '%s' "$2" > "$FC_STATE/$1" || exit 1
printf '%s=%s\n' "$1" "$2" >> "$FC_LOG"
exit 0
SH
chmod +x "$_tmp/fakebin/getprop" "$_tmp/fakebin/resetprop"

_pass=0
_fail=0
ok()  { _pass=$((_pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { _fail=$((_fail + 1)); printf '  FAIL %s\n' "$1"; }
eq() {
	if [ "$2" = "$3" ]; then ok "$1"; else bad "$1（期望 [$2]，实际 [$3]）"; fi
}
run_xc() {
	if [ "${XCAM_TEST_TRACE:-0}" = "1" ]; then
		MODDIR="$_mod" FC_STATE="$_tmp/props" FC_LOG="$_tmp/props.log" XCAM_WEBUI_APPLY_BIN=/nonexistent \
			XC_LOG="$_mod/run/xcam.log" PATH="$_tmp/fakebin:$PATH" \
			sh -x "$_mod/system/bin/xcamctl" "$@" </dev/null
	else
		MODDIR="$_mod" FC_STATE="$_tmp/props" FC_LOG="$_tmp/props.log" XCAM_WEBUI_APPLY_BIN=/nonexistent \
			XC_LOG="$_mod/run/xcam.log" PATH="$_tmp/fakebin:$PATH" \
			sh "$_mod/system/bin/xcamctl" "$@" </dev/null >/dev/null 2>&1
	fi
}
run_early() {
	MODDIR="$_mod" FC_STATE="$_tmp/props" FC_LOG="$_tmp/props.log" \
		PATH="$_tmp/fakebin:$PATH" sh "$_mod/post-fs-data.sh" </dev/null >/dev/null 2>&1
}
prop() { cat "$_tmp/props/$1" 2>/dev/null; }
conf() { grep "^$1=" "$_mod/run/applied.conf" | tail -n 1 | cut -d= -f2-; }
ledger_has() { grep -Fxq "$1" "$_mod/run/applied_props.txt" 2>/dev/null; }
reboot_props() {
	printf 'orig-main' > "$_tmp/props/ro.xcam.test.main"
	printf 'orig-fast' > "$_tmp/props/persist.vendor.camera.enableFPSLog"
	printf 'orig-priority' > "$_tmp/props/persist.vendor.camera.hal.thread.priority"
	printf 'orig-leica' > "$_tmp/props/ro.leica.camera"
	rm -f "$_tmp/props/ro.xcam.test.safe"
}

echo '== 一、主档与增强档写入，并记下各自原值 =='
printf 'ENABLE_FAST_CAMERA=true\nENABLE_PERF_THREAD=true\nENABLE_LEICA_THEME=true\n' >> "$_mod/run/applied.conf"
run_xc apply main
eq '主档已写入' 'main' "$(prop ro.xcam.test.main)"
eq '增强档 fast 已写入' 'TRUE' "$(prop persist.vendor.camera.enableFPSLog)"
eq '增强档 priority 已写入' '1' "$(prop persist.vendor.camera.hal.thread.priority)"
eq '增强档 leica 已写入' 'true' "$(prop ro.leica.camera)"
ledger_has 'persist.vendor.camera.enableFPSLog=orig-fast' && ok 'fast 原值入账' || bad 'fast 原值未入账'

echo '== 二、只关 fast 和 leica：只撤销这两项，主档和仍开的增强档保留 =='
printf 'ENABLE_FAST_CAMERA=false\nENABLE_LEICA_THEME=false\n' >> "$_mod/run/applied.conf"
run_xc apply
eq 'fast 恢复原值' 'orig-fast' "$(prop persist.vendor.camera.enableFPSLog)"
eq 'leica 恢复原值' 'orig-leica' "$(prop ro.leica.camera)"
eq '未关闭的 priority 仍生效' '1' "$(prop persist.vendor.camera.hal.thread.priority)"
eq '主档仍生效' 'main' "$(prop ro.xcam.test.main)"
if ledger_has 'persist.vendor.camera.enableFPSLog=orig-fast'; then bad 'fast 撤销后仍留账本'; else ok 'fast 已从账本划掉'; fi
ledger_has 'persist.vendor.camera.hal.thread.priority=orig-priority' && ok '仍开的 priority 留在账本' || bad '未关闭项被误划账'

echo '== 三、再次打开 fast：重新登记原值，不把上次临时目标当原值 =='
printf 'ENABLE_FAST_CAMERA=true\n' >> "$_mod/run/applied.conf"
run_xc apply
eq 'fast 重新生效' 'TRUE' "$(prop persist.vendor.camera.enableFPSLog)"
ledger_has 'persist.vendor.camera.enableFPSLog=orig-fast' && ok '重新登记的是原值' || bad '重新登记的原值不对'

echo '== 四、自动推荐写入显式标记，重启早期阶段仍按推荐档与已选开关应用 =='
run_xc auto
eq 'auto 标记 RECOMMEND_ON=true' 'true' "$(conf RECOMMEND_ON)"
eq 'auto 选的推荐档写入' 'yes' "$(prop ro.xcam.test.safe)"
reboot_props
run_early
eq '重启后推荐档生效' 'yes' "$(prop ro.xcam.test.safe)"
eq '重启后仍开的 fast 生效' 'TRUE' "$(prop persist.vendor.camera.enableFPSLog)"
eq '重启后已关的 leica 没有复活' 'orig-leica' "$(prop ro.leica.camera)"

echo '== 四b、手动选档不写 RECOMMEND_ON=false；推荐仍开时重启按推荐档生效 =='
run_xc auto
eq '前置：推荐已开' 'true' "$(conf RECOMMEND_ON)"
run_xc webui profile main
eq '手动选档后 RECOMMEND_ON 仍为 true' 'true' "$(conf RECOMMEND_ON)"
run_xc webui recommend off
eq '关闭推荐后 RECOMMEND_ON 写 false' 'false' "$(conf RECOMMEND_ON)"
run_xc auto
eq '重开推荐后 RECOMMEND_ON 回 true' 'true' "$(conf RECOMMEND_ON)"
reboot_props
run_early
eq '重启后推荐档仍生效' 'yes' "$(prop ro.xcam.test.safe)"

echo '== 五、回滚还原全部属性、清除选择并写停用标记；重启不复活 =='
run_xc rollback
eq '主档原值还原' 'orig-main' "$(prop ro.xcam.test.main)"
eq 'fast 原值还原' 'orig-fast' "$(prop persist.vendor.camera.enableFPSLog)"
eq '推荐标记已关' 'false' "$(conf RECOMMEND_ON)"
eq '总开关已关' 'false' "$(conf ENABLE)"
eq 'fast 开关已关' 'false' "$(conf ENABLE_FAST_CAMERA)"
eq 'leica 开关已关' 'false' "$(conf ENABLE_LEICA_THEME)"
eq '期望档位清为安全档' 'safe-defaults' "$(conf ACTIVE_PROFILE)"
[ -f "$_mod/disable" ] && ok '已写 Magisk disable 标记' || bad '缺少 disable 标记'
[ ! -s "$_mod/run/applied_props.txt" ] && ok '属性账本已清空' || bad '属性账本未清空'
reboot_props
run_early
eq '回滚后重启主档不复活' 'orig-main' "$(prop ro.xcam.test.main)"
eq '回滚后重启 fast 不复活' 'orig-fast' "$(prop persist.vendor.camera.enableFPSLog)"
[ ! -f "$_tmp/props/ro.xcam.test.safe" ] && ok '回滚后重启没有任何档位重新注入' || bad '回滚后仍注入 safe 档'

echo '== 六、之后手动 enable：保留清空后的选择，只从安全档起步 =='
run_xc enable
reboot_props
run_early
eq '手动 enable 后安全档可再次应用' 'yes' "$(prop ro.xcam.test.safe)"
eq '旧 fast 选择没有随 enable 复活' 'orig-fast' "$(prop persist.vendor.camera.enableFPSLog)"
eq '旧主档没有复活' 'orig-main' "$(prop ro.xcam.test.main)"

echo '== 七、关闭推荐只收回推荐自己启用的项，不动用户自选的徕卡增强 =='
printf 'ENABLE_PERF_THREAD=true\nENABLE_LEICA_THEME=true\n' >> "$_mod/run/applied.conf"
printf 'ENABLE_PERF_THREAD' > "$_mod/run/recommend.key"
eq '准备：用户自选徕卡已开' 'true' "$(conf ENABLE_LEICA_THEME)"
run_xc webui recommend off
eq '推荐标记已关（关闭推荐即写 false）' 'false' "$(conf RECOMMEND_ON)"
eq '推荐管理的 perf-thread 已关' 'false' "$(conf ENABLE_PERF_THREAD)"
eq '用户自选的徕卡保持开' 'true' "$(conf ENABLE_LEICA_THEME)"
[ ! -f "$_mod/run/recommend.key" ] && ok '推荐管理键记录已删' || bad '推荐管理键记录残留'
eq '档位回到安全档' 'safe-defaults' "$(conf ACTIVE_PROFILE)"

echo
printf '通过 %d，失败 %d\n' "$_pass" "$_fail"
[ "$_fail" -eq 0 ]
