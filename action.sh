#!/system/bin/sh
# ============================================================================
# 相机不摆烂 - 管理器操作按钮入口
#
# 功能：显示模块状态摘要。输出直接显示在管理器界面中。
# ============================================================================

MODDIR="${0%/*}"
export MODDIR
XC_STAGE="runtime"
export XC_STAGE
XC_LOG="$MODDIR/run/xcam.log"
export XC_LOG

. "$MODDIR/system/bin/xcam_common.sh" 2>/dev/null
. "$MODDIR/system/bin/xcam_apply.sh" 2>/dev/null
xc_conf_init 2>/dev/null

if ! command -v xc_conf >/dev/null 2>&1; then
	echo "相机不摆烂"
	echo ""
	echo "错误：库加载失败"
	if [ -f "$MODDIR/system/bin/xcam_common.sh" ]; then
		echo "执行 sh $MODDIR/system/bin/xcam_common.sh 查看报错"
	else
		echo "文件缺失，建议重刷"
	fi
	echo "诊断：sh $MODDIR/diagnose.sh"
	exit 1
fi

echo "相机不摆烂 $(grep -E '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2-)"
echo ""

# 设备信息
echo "设备信息"
echo "  机型：$(getprop ro.product.brand 2>/dev/null) $(getprop ro.product.model 2>/dev/null)"
echo "  代号：$(xc_device_code 2>/dev/null)"
_plat="$(getprop ro.board.platform 2>/dev/null)"
_soc="$(xc_soc_series 2>/dev/null)"
echo "  平台：${_plat} / ${_soc:-未识别}"
_name="$(xc_dev_lookup "$(xc_device_code)" 2 2>/dev/null)"
if [ -n "$_name" ]; then
	echo "  识别：${_name}"
else
	echo "  识别：未收录（按 ${_soc} 世代档运行）"
fi
_camv="$(xc_cam_pkg_version 2>/dev/null)"
if [ -n "$_camv" ]; then
	_cr="${_camv#*|}"
	echo "  相机：${_camv%%|*} ${_cr%%|*}"
else
	echo "  相机：未检测到"
fi
echo ""

# 生效状态
echo "运行状态"
_rl="$(xc_conf RISK_LEVEL safe)"
case "$_rl" in
	safe) echo "  风险等级：safe（仅属性注入）" ;;
	file) echo "  风险等级：file（允许改配置）" ;;
	lib)  echo "  风险等级：lib（替换 HAL 库）" ;;
	*)    echo "  风险等级：$_rl" ;;
esac

if [ "$(xc_conf ENABLE true)" = "true" ]; then
	echo "  总开关：启用"
else
	echo "  总开关：停用"
fi

_sel="$(cat "$MODDIR/run/state" 2>/dev/null)"
echo "  当前档位：${_sel:-未记录}"
echo ""

# 实际改动
echo "应用情况"
_np=0
[ -f "$MODDIR/run/applied_props.txt" ] && _np=$(grep -c '[^[:space:]]' "$MODDIR/run/applied_props.txt" 2>/dev/null)
echo "  已注入属性：${_np:-0} 条"
if [ -d "$MODDIR/system/vendor" ]; then
	_nf=$(find "$MODDIR/system/vendor" -type f 2>/dev/null | wc -l | tr -d ' ')
	echo "  叠加层文件：${_nf:-0} 个"
else
	echo "  叠加层文件：无"
fi
_fc=0
[ -f "$MODDIR/run/fuse.count" ] && _fc=$(cat "$MODDIR/run/fuse.count" 2>/dev/null)
echo "  熔断计数：${_fc:-0}"
echo ""

# 异常检查
echo "检查"
_ok=1
if [ "$(xc_conf ENABLE true)" != "true" ]; then
	echo "  · 模块已停用"
	_ok=0
fi
case "${_fc:-0}" in ''|*[!0-9]*) _fc=0 ;; esac
if [ "$_fc" -gt 0 ]; then
	echo "  · 警告：熔断计数 ${_fc}，已自动回滚"
	_ok=0
fi
if command -v xc_camera_health >/dev/null 2>&1 && ! xc_camera_health 2>/dev/null; then
	echo "  · 警告：相机 HAL 健康检查未通过"
	_ok=0
fi
_cf="$(xc_detect_conflicts 2>/dev/null | grep -c '^module|' 2>/dev/null)"
case "$_cf" in ''|*[!0-9]*) _cf=0 ;; esac
if [ "${_cf:-0}" -gt 0 ]; then
	echo "  · 警告：${_cf} 个冲突模块"
	_ok=0
fi
if [ "$_ok" = "1" ]; then
	echo "  · 正常"
fi
echo ""

case "$(xc_iq_capability "$(xc_platform 2>/dev/null)" 2>/dev/null)" in
	1) echo "注：MTK 平台画质参数闭源，仅提供诊断" ;;
	2) echo "注：平台未识别，仅应用通用项" ;;
esac

echo "命令：xcamctl check / xcamctl rollback"
