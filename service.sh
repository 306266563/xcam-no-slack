#!/system/bin/sh
# ============================================================================
#  相机不摆烂 —— 开机自动应用
#  Magisk 会在 late_start service 阶段以 root 执行本脚本。
#  设计原则：只做幂等、可回滚的操作；任何异常都不影响开机。
# ============================================================================

# ---------------------------------------------------------------------------
# 定位模块目录
#
# ⚠ 为什么不能只用 ${0%/*}：
#   本脚本可能被管理器以 `sh service.sh` 或管道方式执行，
#   此时 $0 不是脚本的完整路径，${0%/*} 会得到错误的目录。
#   三家管理器（Magisk / KernelSU / APatch）的模块目录也可能落在不同位置，
#   所以逐个候选试，用 module.prop 是否存在来判定。
# ---------------------------------------------------------------------------
_xc_find_moddir() {
	for _c in "${0%/*}" "$MODDIR" "$MODPATH" "$PWD" \
	          /data/adb/modules/xcam_no_slack \
	          /data/adb/modules_update/xcam_no_slack; do
		[ -n "$_c" ] || continue
		[ -f "$_c/module.prop" ] || continue
		printf '%s' "$_c"
		return 0
	done
	return 1
}
MODDIR="$(_xc_find_moddir)"
# 找不到就安静退出：开机脚本绝不能因为自己找不到路径而影响开机
[ -n "$MODDIR" ] || exit 0
export MODDIR
XC_STAGE="boot"
export XC_STAGE
XC_LOG="$MODDIR/run/xcam.log"
export XC_LOG

# Magisk 停用标记 / 手动停用
# 注意 `|| true`：若 Magisk 以 set -e 方式执行本脚本，
# 一个"条件不成立"的复合命令（返回非 0）会让整个开机脚本提前中止。
if [ -f "$MODDIR/disable" ]; then exit 0; fi

. "$MODDIR/system/bin/xcam_common.sh" 2>/dev/null || exit 0
. "$MODDIR/system/bin/xcam_apply.sh" 2>/dev/null || exit 0
xc_conf_init

xc_info "==== service.sh 启动 (${0}) ===="

if [ "$(xc_conf ENABLE true)" != "true" ]; then
	xc_info "模块已停用（ENABLE=false），退出"
	exit 0
fi

# ---------------------------------------------------------------------------
# 等系统起来：相机 HAL 依赖 vintf / vendor 分区挂载完成
# ---------------------------------------------------------------------------
_wait=0
while [ "$_wait" -lt 60 ]; do
	_boot="$(getprop sys.boot_completed 2>/dev/null)"
	if [ "$_boot" = "1" ]; then break; fi
	sleep 2
	_wait=$((_wait + 1))
done
xc_debug "boot_completed=${_boot:-?} 等待 ${_wait} 次"

# ---------------------------------------------------------------------------
# 健康检查 + 熔断：如果上一次改动把相机搞挂了，这次开机先回滚再说
# ---------------------------------------------------------------------------
if [ -f "$MODDIR/run/pending_check" ]; then
	rm -f "$MODDIR/run/pending_check" 2>/dev/null
	if xc_camera_health; then
		xc_info "上次改动后相机 HAL 正常"
		xc_fuse_reset
	else
		xc_warn "上次改动后相机 HAL 异常"
		xc_fuse_trip
		# 熔断未触发时也回滚这一次，避免相机持续不可用
		[ -f "$MODDIR/disable" ] || xc_rollback
	fi
fi

# ---------------------------------------------------------------------------
# 设备/相机版本指纹检查
#
# 为什么放在开机做：系统更新、相机 App 更新、或者刷了新 vendor 之后，
# 相机 App 版本、相机 HAL 库、厂商配置都会变，你之前验证过的调参结论就作废了。
# 这里不自动改任何东西（改了反而危险），只负责留下痕迹并告警。
#
# 受 ENABLE_VERSION_WATCH 控制（config/xcam.conf 里的"相机版本监控"开关）。
# 关掉后连指纹都不读，几乎零开销。
# ---------------------------------------------------------------------------
if [ "$(xc_conf ENABLE_VERSION_WATCH true)" = "true" ]; then
	xc_sig_check
	case "$?" in
		0) xc_debug "设备签名无变化" ;;
		1) xc_info "已记录设备签名（首次）" ;;
		2) xc_warn "设备签名已变化 —— 请重新验证参数，执行: xcamctl sig" ;;
	esac
else
	xc_debug "相机版本监控已关闭（ENABLE_VERSION_WATCH=false），跳过指纹检查"
fi

# ---------------------------------------------------------------------------
# 应用配置
# ---------------------------------------------------------------------------
_prof="$(cat "$MODDIR/run/state" 2>/dev/null)"
if [ -z "$_prof" ]; then
	_prof="$(xc_conf ACTIVE_PROFILE '')"
fi
if [ -z "$_prof" ]; then
	# 从未应用过：保守起见只应用安全 profile，等用户显式 xcamctl auto
	_prof="safe-defaults"
	xc_info "未找到已应用的 profile，回退到 $_prof"
fi

xc_apply_profile "$_prof"
	# 基础档之后叠加用户打开的可选增强档（默认全关，见 config/xcam.conf）
	command -v xc_apply_enhancements >/dev/null 2>&1 && xc_apply_enhancements

# ---------------------------------------------------------------------------
# 只读分区：用 magic mount 叠加层改配置文件
#
# 背景：现代 Android（含 HyperOS）的 /vendor 常是 EROFS 只读，直接覆盖
# 原文件会失败。正确做法是把改好的文件放进模块的 system/vendor/ 下，
# 由 Magisk 开机时叠加挂载 —— HAL 读到改后的内容，底下原分区一字未动。
#
# 这里检测：分区只读、档位含 file| 条目、且叠加层尚未为该档位生成过，
# 才生成一次（生成后需重启生效）。避免每次开机都重复写文件。
# ---------------------------------------------------------------------------
if [ "$(xc_conf ENABLE_XML true)" = "true" ]; then
	_needs_overlay=0
	for _d in /vendor/etc/camera /odm/etc/camera; do
		[ -d "$_d" ] || continue
		if ! xc_can_write "$_d"; then
			if grep -q '^file|' "$MODDIR/profiles/$_prof/overrides.list" 2>/dev/null; then
				_needs_overlay=1
			fi
		fi
		break
	done

	if [ "$_needs_overlay" = "1" ]; then
		_ovl_stamp="$MODDIR/run/overlay.stamp"
		_old="$(cat "$_ovl_stamp" 2>/dev/null)"
		if [ "$_prof" != "$_old" ]; then
			xc_info "分区只读，生成配置叠加层（档位: $_prof）"
			if MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcam-overlay" build >>"$XC_LOG" 2>&1; then
				printf '%s' "$_prof" > "$_ovl_stamp" 2>/dev/null
				xc_info "叠加层已生成 —— 需重启一次才生效（xcamctl overlay list 查看）"
			else
				xc_warn "叠加层生成失败，详见日志"
			fi
		else
			xc_debug "叠加层已是最新（档位 $_prof）"
		fi
	fi
fi

# 留个标记，下次开机检查这次改动是否把相机弄坏
: > "$MODDIR/run/pending_check"

xc_info "==== service.sh 结束 ===="
exit 0