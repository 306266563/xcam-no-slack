# ---------------------------------------------------------------------------
# 0. 清理改名前的旧模块
#
# 背景：本模块原先 id 是 xcam_isp_enhancer，现改为 xcam_no_slack。
# 管理器的模块是按 id 建目录的，**id 一变就是另一个模块**，旧的不会被覆盖。
#
# 为什么两个目录都要清：
#   KernelSU 的 modules_update/ 是"待安装暂存区"，**里面的东西下次开机必修**。
#   所以只要暂存区里躺着旧版文件夹，它每次开机都会"复活"—— 这就是用户反馈的
#   "删掉了还会恢复"。
#
# ⚠ 这里只清**精确的旧 id 路径**，绝不扫描通配符：
#   上一版用 `for _d in /data/adb/modules/xcam*` 扫通配符，并用
#   `$_d = $MODPATH` 排除"本次安装的自己"。但 MODPATH 在部分管理器/版本里
#   **根本不存在**，判断恒不成立，于是**把本次安装正在解压的目录删掉了**，
#   直接导致刷入失败。这个坑很隐蔽，所以改成精确路径 + 不做任何通配。
# ---------------------------------------------------------------------------
_oldid="xcam_isp_enhancer"
_oldmain="/data/adb/modules/$_oldid"
_oldstaged="/data/adb/modules_update/$_oldid"

if [ -d "$_oldmain" ] || [ -d "$_oldstaged" ]; then
	ui_print "- 发现改名前的旧模块（$_oldid）"

	# 先回滚旧模块做过的改动，避免留下"改了但没人管"的状态
	if [ -f "$_oldmain/system/bin/xcam_apply.sh" ]; then
		(
			MODDIR="$_oldmain"
			XC_LOG="/data/local/tmp/xcam-old-rollback.log"
			. "$_oldmain/system/bin/xcam_common.sh" 2>/dev/null
			. "$_oldmain/system/bin/xcam_apply.sh" 2>/dev/null
			if command -v xc_rollback >/dev/null 2>&1; then
				xc_rollback
			fi
		) >/dev/null 2>&1
	fi

	rm -rf "$_oldmain" 2>/dev/null
	rm -rf "$_oldstaged" 2>/dev/null
	rm -f "$_oldmain/update" "$_oldmain/remove" "$_oldmain/disable" 2>/dev/null

	if [ -d "$_oldmain" ] || [ -d "$_oldstaged" ]; then
		ui_print "  ! 旧模块未能完全删除"
		ui_print "    请重启后在管理器里手动删除它，否则两份会并存"
	else
		# 记录一笔：本次安装覆盖了旧版，稍后由服务脚本确认清理结果
		mkdir -p "$MODDIR/run" 2>/dev/null
		printf '%s' "$(date 2>/dev/null)" > "$MODDIR/run/replaced_old_module" 2>/dev/null
	fi
fi

# 旧模块留下的命令软链（本模块稍后会重建自己的）
for _t in xcamctl xcam-iso xcamweb xcam-scan xcam-overlay xcam-sources xcam-night xcam-libs xcam-fw; do
	[ -L "/data/adb/xcam/bin/$_t" ] && rm -f "/data/adb/xcam/bin/$_t" 2>/dev/null
done

# 旧模块留下的临时文件
rm -f /data/local/tmp/xcam-old-rollback.log /data/local/tmp/xcam-uninstall.log 2>/dev/null
rm -f /data/local/tmp/.xcam-vk.* /data/local/tmp/.xcam-toolfail.* 2>/dev/null
