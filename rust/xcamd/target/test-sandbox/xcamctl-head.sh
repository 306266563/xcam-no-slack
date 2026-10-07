#!/system/bin/sh
# ============================================================================
#  xcamctl —— 相机不摆烂 控制台
#  用法见 `xcamctl help`
# ============================================================================

# ---------------------------------------------------------------------------
# 定位模块目录
#
# ⚠ 这里曾经写死成：
#       if [ -f "${0%/*}/xcam_common.sh" ]; then
#           MODDIR="$(cd "${0%/*}/.." && pwd)"
#       fi
#   有两个错：
#     1. **少了一级**：${0%/*} 是 <模块>/system/bin，再 /.. 只到 <模块>/system，
#        而模块根还要再上一级。结果 MODDIR 指向 <模块>/system，
#        于是 `. "$MODDIR/system/bin/xcam_common.sh"` 变成
#        `<模块>/system/system/bin/...` —— 不存在，**整个命令所有函数都未定义**。
#     2. **把自己的模块 ID 写死**成 xcam_no_slack。模块被改名、或装到
#        诊断包 ID（xcam_verify）下时，子进程会拿到错误的默认值。
#
#   现在的做法：**验证 module.prop 是否存在**，从脚本所在目录逐级向上找。
#   这样不管模块叫什么、装在哪一级，都能定位到真正的模块根。
# ---------------------------------------------------------------------------
if [ -z "$MODDIR" ] || [ ! -f "$MODDIR/module.prop" ]; then
	_d="$(cd "${0%/*}" 2>/dev/null && pwd)"
	[ -n "$_d" ] || _d="$PWD"
	_n=0
	while [ -n "$_d" ] && [ "$_d" != "/" ] && [ "$_n" -lt 8 ]; do
		if [ -f "$_d/module.prop" ]; then
			MODDIR="$_d"
			break
		fi
		_d="${_d%/*}"
		_n=$((_n + 1))
	done
	unset _d _n
fi
[ -f "$MODDIR/module.prop" ] || MODDIR="/data/adb/modules/xcam_no_slack"
export MODDIR

XC_STAGE="runtime"
export XC_STAGE
# 路径必须加引号：模块目录若含空格（有些 ROM 的路径会），裸写会直接启动失败
. "$MODDIR/system/bin/xcam_common.sh"
. "$MODDIR/system/bin/xcam_apply.sh"
xc_conf_init

XC_LOCAL="$(xc_local_dir)"
