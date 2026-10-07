# ---------------------------------------------------------------------------
# 0. 清理残留模块（两个目录全扫，不遗漏）
#
# 为什么需要这么彻底：
#   1. 本模块改过 id（原 xcam_isp_enhancer → 现 xcam_no_slack），
#      而管理器的模块是按 id 建目录的，**id 一变就是另一个模块**，旧的不会被覆盖。
#   2. KernelSU 的 modules_update/ 是"待安装暂存区"，
#      **里面的东西会在下次开机时被正式安装**。
#      所以只要暂存区里躺着旧版的文件夹，它每次开机都会"复活" ——
#      这就是用户反馈的"删掉了还会恢复"。
#   3. 原来的清理只处理了 xcam_isp_enhancer 且以「目录存在」为前提，
#      条件不成立就整段跳过，于是 xcam_no_slack 自己的残留和孤儿 PATCH 目录
#      都清不掉。
#
# 所以这里改成：**两个目录里所有 xcam 开头的东西全扫一遍**，
# 与"谁存在"无关，一次清干净。删除前先尝试回滚旧模块做过的改动。
# ---------------------------------------------------------------------------
_xcam_dirs=""
for _base in /data/adb/modules /data/adb/modules_update; do
	[ -d "$_base" ] || continue
	for _d in "$_base"/*; do
		[ -d "$_d" ] || continue
		case "$(basename "$_d")" in
			xcam*) _xcam_dirs="$_xcam_dirs $_d" ;;
		esac
	done
done

if [ -n "$_xcam_dirs" ]; then
	ui_print "- 清理模块残留"

	for _d in $_xcam_dirs; do
		_bn="$(basename "$_d")"
		_pk="$(dirname "$_d")"

		# 正在安装的这个（本模块自己的暂存副本）不动 —— 管理器稍后要用
		# 注：MODPATH 指向本次解压出来的目录；它通常就在 modules_update 下
		if [ -n "$MODPATH" ] && [ "$_d" = "$MODPATH" ]; then
			ui_print "  保留本次安装: $_bn"
			continue
		fi

		# 旧模块（改名前的 id）先回滚它做过的改动，再删
		if [ "$_bn" = "xcam_isp_enhancer" ] && [ -f "$_d/system/bin/xcam_apply.sh" ]; then
			ui_print "  检测到改名前的旧模块: $_bn"
			ui_print "    正在还原旧版做过的改动..."
			(
				MODDIR="$_d"
				XC_LOG="/data/local/tmp/xcam-old-rollback.log"
				. "$_d/system/bin/xcam_common.sh" 2>/dev/null
				. "$_d/system/bin/xcam_apply.sh" 2>/dev/null
				if command -v xc_rollback >/dev/null 2>&1; then
					xc_rollback
				fi
			) >/dev/null 2>&1
			ui_print "    已尝试还原（无论成功与否都继续）"
		fi

		rm -rf "$_d" 2>/dev/null
		if [ -d "$_d" ]; then
			ui_print "  ! 删除失败: $_d"
			ui_print "    请重启后在管理器里手动删除，否则两份会并存"
		else
			ui_print "  已删除: $_pk/$_bn"
		fi
	done
	ui_print " "
fi

# 旧的命令软链（本模块稍后会重建自己的）
for _t in xcamctl xcam-iso xcamweb xcam-scan xcam-overlay xcam-sources xcam-night xcam-libs xcam-fw; do
	[ -L "/data/adb/xcam/bin/$_t" ] && rm -f "/data/adb/xcam/bin/$_t" 2>/dev/null
done

# 旧模块留下的临时文件（避免越积越多）
rm -f /data/local/tmp/xcam-old-rollback.log /data/local/tmp/xcam-uninstall.log \
      /data/local/tmp/.xcam-vk.* 2>/dev/null
