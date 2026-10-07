# ---------------------------------------------------------------------------
# 定位模块目录
#
# ⚠ 卸载阶段的特殊性：管理器**可能已经把模块目录删掉或正在删**，
#   所以这里不能强求 module.prop 一定存在 —— 那样会导致整段清理被跳过，
#   反而把"模块目录外的东西"留在设备上（这正是用户反馈过的清理不干净）。
#
#   判定顺序：
#     1. 有 module.prop 的候选（最可靠）
#     2. 当前脚本所在目录（哪怕目录已空，路径本身仍是对的）
#   都拿不到才退出。
# ---------------------------------------------------------------------------
_xc_find_moddir() {
	for _c in "$MODDIR" "$MODPATH" "${0%/*}" "$PWD" \
	          /data/adb/modules/xcam_no_slack \
	          /data/adb/modules_update/xcam_no_slack; do
		[ -n "$_c" ] || continue
		[ -f "$_c/module.prop" ] || continue
		printf '%s' "$_c"
		return 0
	done
	# 退一步：不要求 module.prop，只要目录里还有我们的痕迹
	for _c in "$MODDIR" "$MODPATH" "${0%/*}" \
	          /data/adb/modules/xcam_no_slack; do
		[ -n "$_c" ] || continue
		[ -d "$_c" ] || continue
		printf '%s' "$_c"
		return 0
	done
	return 1
}
MODDIR="$(_xc_find_moddir)"
[ -n "$MODDIR" ] || MODDIR="/data/adb/modules/xcam_no_slack"
export MODDIR
