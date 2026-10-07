# ---------------------------------------------------------------------------
# 定位模块目录
#
# ⚠ 为什么不能只用 ${0%/*}：
#   本脚本可能被管理器以 `sh service.sh` 或管道方式执行，
#   此时 $0 不是脚本的完整路径，${0%/*} 会得到错误的目录。
#   三家管理器（Magisk / KernelSU / APatch）的模块目录也可能落在不同位置，
#   所以逐个候选试，**用 module.prop 是否存在来判定**。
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
