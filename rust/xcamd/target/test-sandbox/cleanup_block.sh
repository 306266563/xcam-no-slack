# ---------------------------------------------------------------------------
# 0. 清理旧版模块
#
# 背景：本模块原先 id 是 xcam_isp_enhancer，v1.1.0 起改为 xcam_no_slack。
# 管理器的模块是按 id 建目录的，id 一变就是**另一个模块**，
# 旧的不会被自动覆盖 —— 两份同时启用会重复注入同一批属性、重复改同一批
# 配置文件，结果不可预期。所以这里主动处理。
#
# 为什么彻底删掉旧目录而不是只建 disable 文件：
#   · 只 disable 的话，管理器的模块列表里仍会显示一个已停用的旧模块
#   · 用户下次清理时容易误删到正在用的新模块
# 删除前会先尝试回滚旧模块做过的改动，避免留下"改了但没人管"的状态。
# ---------------------------------------------------------------------------
_old="/data/adb/modules/xcam_isp_enhancer"
_oldu="/data/adb/modules_update/xcam_isp_enhancer"
if [ -d "$_old" ] || [ -d "$_oldu" ]; then
	ui_print "- 检测到旧版模块（原 id: xcam_isp_enhancer）"

	# 先回滚旧模块的改动：还原改过的文件与注入的属性。
	# 用它自己的引擎与记账文件，这样才还原得准。
	if [ -f "$_old/system/bin/xcam_apply.sh" ]; then
		ui_print "  正在还原旧版做过的改动..."
		(
			MODDIR="$_old"
			XC_LOG="/data/local/tmp/xcam-old-rollback.log"
			. "$_old/system/bin/xcam_common.sh" 2>/dev/null
			. "$_old/system/bin/xcam_apply.sh" 2>/dev/null
			if command -v xc_rollback >/dev/null 2>&1; then
				xc_rollback
			fi
		) >/dev/null 2>&1
		ui_print "  已尝试还原（无论成功与否都会继续安装）"
	fi

	# 删除旧模块目录（含待安装暂存副本）
	if [ -d "$_old" ]; then
		rm -rf "$_old" 2>/dev/null
		if [ -d "$_old" ]; then
			ui_print "  ! 旧模块目录删除失败: $_old"
			ui_print "    请重启后在管理器里手动删除它，否则两份会并存"
		else
			ui_print "  已删除旧模块目录"
		fi
	fi
	if [ -d "$_oldu" ]; then
		rm -rf "$_oldu" 2>/dev/null
		ui_print "  已删除旧模块的暂存副本"
	fi

	# 顺手清掉旧模块留下的命令软链（新模块会重建）
	for _t in xcamctl xcam-iso xcamweb xcam-scan xcam-overlay xcam-sources xcam-night xcam-libs xcam-fw; do
		[ -L "/data/adb/xcam/bin/$_t" ] && rm -f "/data/adb/xcam/bin/$_t" 2>/dev/null
	done
	ui_print " "
fi
