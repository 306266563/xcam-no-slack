# ---------------------------------------------------------------------------
# 0. 处理改名前的旧模块
#
# 背景：本模块原先 id 是 xcam_isp_enhancer，现改为 xcam_no_slack。
# 管理器的模块是按 id 建目录的，**id 一变就是另一个模块**，旧的不会被覆盖。
# 两份同时启用会重复注入同一批属性、重复改同一批配置文件，结果不可预期。
#
# ⚠ 这里**刻意不删除任何目录**。原因（真实踩过的坑）：
#   早先的版本会 rm -rf /data/adb/modules_update/<旧id>。但这行代码运行在
#   **安装过程中** —— 此时管理器可能正在使用 modules_update/ 完成本次安装，
#   去动那个目录会破坏安装流程，导致刷写失败（报 Failed to install module script）。
#
#   正确做法是**只放一个 disable 标记**：
#     · 管理器看到 disable 就不会加载该模块 → 立即失效，不冲突
#     · 不碰任何目录结构 → 不影响本次安装
#     · 真正的删除交给用户（或本模块的 uninstall.sh），那时不在安装流程里
#
#   停用旧模块后，它做的改动也随之失效（属性不再注入、叠加层不再挂载）。
#   唯一的遗留是旧模块目录本身还占一点空间，用户可自行删除。
# ---------------------------------------------------------------------------
_oldid="xcam_isp_enhancer"
_oldmain="/data/adb/modules/$_oldid"

if [ -d "$_oldmain" ]; then
	ui_print "- 检测到改名前的旧模块（$_oldid）"

	# 放停用标记：管理器下次开机不会加载它，冲突立即消除
	if [ ! -f "$_oldmain/disable" ]; then
		: > "$_oldmain/disable" 2>/dev/null
		if [ -f "$_oldmain/disable" ]; then
			ui_print "  已停用旧模块（下次开机不再加载）"
		else
			ui_print "  ! 无法停用旧模块，请手动在管理器里删除它"
		fi
	else
		ui_print "  旧模块已是停用状态"
	fi

	# 尝试回滚它做过的改动（还原文件与属性），失败也不影响安装
	if [ -f "$_oldmain/system/bin/xcam_apply.sh" ]; then
		ui_print "  正在还原旧模块做过的改动..."
		(
			MODDIR="$_oldmain"
			XC_LOG="/data/local/tmp/xcam-old-rollback.log"
			. "$_oldmain/system/bin/xcam_common.sh" 2>/dev/null
			. "$_oldmain/system/bin/xcam_apply.sh" 2>/dev/null
			if command -v xc_rollback >/dev/null 2>&1; then
				xc_rollback
			fi
		) >/dev/null 2>&1
		ui_print "  已尝试还原（无论成功与否都继续）"
	fi
fi

# 旧模块留下的命令软链（本模块稍后会重建自己的）
for _t in xcamctl xcam-iso xcamweb xcam-scan xcam-overlay xcam-sources xcam-night xcam-libs xcam-fw; do
	[ -L "/data/adb/xcam/bin/$_t" ] && rm -f "/data/adb/xcam/bin/$_t" 2>/dev/null
done

# 旧模块留下的临时文件（只在 /data/local/tmp，与安装流程无关）
rm -f /data/local/tmp/xcam-old-rollback.log 2>/dev/null
rm -f /data/local/tmp/xcam-uninstall.log 2>/dev/null
