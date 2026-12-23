#!/usr/bin/env bash
# ============================================================================
#  可选增强档作用与主档位状态隔离
# ============================================================================
#  为什么单独测：增强档是叠在主档位上的，不是用户选中的档位。它们原先也会走
#  xc_apply_profile 的 depth=1 汇总路径，把 run/state 和 ACTIVE_PROFILE 改成
#  fast-camera 等内部名。关掉开关后下一轮无参 apply 仍会把最后一个增强档当主档
#  应用。这里在临时模块副本里用假 resetprop/getprop 验证：条目真的写入，而
#  主档位始终保留；关闭开关后条目不再写入。
#  不修改正式 config/run，也不需要真机或 root。退出码 0 = 全过。
# ============================================================================

set -u
_dir="$(cd "$(dirname "$0")/.." && pwd)"
_tmp="$(mktemp -d "${TMPDIR:-/tmp}/xcam-enh.XXXXXX")" || exit 1
trap 'rm -rf "$_tmp"' EXIT HUP INT TERM
_mod="$_tmp/mod"
mkdir -p "$_mod/run" "$_tmp/fakebin" "$_tmp/props"
cp "$_dir/module.prop" "$_mod/" || exit 1
cp -R "$_dir/config" "$_dir/system" "$_mod/" || exit 1
mkdir -p "$_mod/profiles/main" "$_mod/profiles/fast-camera" \
	"$_mod/profiles/perf-thread" "$_mod/profiles/leica-theme" || exit 1
# 用各一条 prop-set 的最小档位，避免 Windows/MSYS 上完整档位几十次子进程拖慢单测；
# 验证的是引擎接线与状态隔离，完整档位/真机效果仍由真机验证。
printf '%s\n' 'prop-set|ro.xcam.test.main|main' > "$_mod/profiles/main/overrides.list"
printf '%s\n' 'prop-set|persist.vendor.camera.enableFPSLog|FALSE' > "$_mod/profiles/fast-camera/overrides.list"
printf '%s\n' 'prop-set|persist.vendor.camera.hal.thread.priority|1' > "$_mod/profiles/perf-thread/overrides.list"
printf '%s\n' 'prop-set|ro.leica.camera|true' > "$_mod/profiles/leica-theme/overrides.list"
: > "$_mod/run/applied.conf"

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
expect_eq() {
	if [ "$2" = "$3" ]; then ok "$1"; else bad "$1（期望 [$2]，实际 [$3]）"; fi
}

run_xc() {
	if [ "${XCAM_TEST_TRACE:-0}" = "1" ]; then
		MODDIR="$_mod" FC_STATE="$_tmp/props" FC_LOG="$_tmp/props.log" \
			XC_LOG="$_mod/run/xcam.log" PATH="$_tmp/fakebin:$PATH" \
			sh -x "$_mod/system/bin/xcamctl" "$@" </dev/null
	else
		MODDIR="$_mod" FC_STATE="$_tmp/props" FC_LOG="$_tmp/props.log" \
			XC_LOG="$_mod/run/xcam.log" PATH="$_tmp/fakebin:$PATH" \
			sh "$_mod/system/bin/xcamctl" "$@" </dev/null >/dev/null 2>&1
	fi
}
active_profile() {
	grep '^ACTIVE_PROFILE=' "$_mod/run/applied.conf" 2>/dev/null | tail -n 1 | cut -d= -f2-
}
logged() {
	grep -Fxq "$1" "$_tmp/props.log" 2>/dev/null
}

echo '== 一、同时开启三个 prop 增强档：条目生效，主档保持不变 =='
printf 'ENABLE_FAST_CAMERA=true\nENABLE_PERF_THREAD=true\nENABLE_LEICA_THEME=true\n' >> "$_mod/run/applied.conf"
: > "$_tmp/props.log"
run_xc apply main
expect_eq 'run/state 仍为用户选中的 main' 'main' "$(cat "$_mod/run/state" 2>/dev/null)"
expect_eq 'applied.conf 的 ACTIVE_PROFILE 未被增强档覆盖' 'main' "$(active_profile)"
logged 'ro.xcam.test.main=main' && ok '主档自身的属性实际写入' || bad '主档属性没有写入'
logged 'persist.vendor.camera.enableFPSLog=FALSE' && ok 'fast-camera 增强档的属性实际写入' || bad 'fast-camera 没有写入属性'
logged 'persist.vendor.camera.hal.thread.priority=1' && ok 'perf-thread 增强档的属性实际写入' || bad 'perf-thread 没有写入属性'
logged 'ro.leica.camera=true' && ok 'leica-theme 增强档的属性实际写入' || bad 'leica-theme 没有写入属性'

echo '== 二、关闭增强档后无参 apply：不会把内部档名当主档继续应用 =='
printf 'ENABLE_FAST_CAMERA=false\nENABLE_PERF_THREAD=false\nENABLE_LEICA_THEME=false\n' >> "$_mod/run/applied.conf"
: > "$_tmp/props.log"
run_xc apply
expect_eq '无参 apply 后主档仍为 main' 'main' "$(cat "$_mod/run/state" 2>/dev/null)"
expect_eq '无参 apply 后 ACTIVE_PROFILE 仍是 main' 'main' "$(active_profile)"
if logged 'persist.vendor.camera.enableFPSLog=FALSE' || logged 'persist.vendor.camera.hal.thread.priority=1' || logged 'ro.leica.camera=true'; then
	bad '开关全关后仍写入了增强档条目（内部档名污染了主档）'
else
	ok '开关全关后不再写入增强档条目'
fi

echo
printf '通过 %d，失败 %d\n' "$_pass" "$_fail"
[ "$_fail" -eq 0 ]
