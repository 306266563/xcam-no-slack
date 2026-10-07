#!/system/bin/sh
MODDIR="
C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-isp\rust\xcamd\target\test-sandbox\cleanup-test
/modules_update/xcam_no_slack"
_oldid="xcam_isp_enhancer"
_oldmain="C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-isp\rust\xcamd\target\test-sandbox\cleanup-test/modules/$_oldid"
_oldstaged="C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-isp\rust\xcamd\target\test-sandbox\cleanup-test/modules_update/$_oldid"

if [ -d "$_oldmain" ] || [ -d "$_oldstaged" ]; then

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

	# 先删掉"待更新/待删除"标记 —— 留着会让管理器以为还有活要干
	rm -f "$_oldmain/update" "$_oldmain/remove" "$_oldmain/disable" 2>/dev/null
	rm -rf "$_oldmain" 2>/dev/null
	rm -rf "$_oldstaged" 2>/dev/null

	if [ -d "$_oldmain" ] || [ -d "$_oldstaged" ]; then
	else
		# 记录一笔：本次安装覆盖了旧版，稍后由服务脚本确认清理结果
		mkdir -p "$MODDIR/run" 2>/dev/null
		printf '%s' "$(date 2>/dev/null)" > "$MODDIR/run/replaced_old_module" 2>/dev/null
	fi
fi

# 旧模块留下的命令软链（本模块稍后会重建自己的）
for _t in xcamctl xcam-iso xcamweb xcam-scan xcam-overlay xcam-sources xcam-night xcam-libs xcam-fw; do
	[ -L "C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-isp\rust\xcamd\target\test-sandbox\cleanup-test/xcam/bin/$_t" ] && rm -f "C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-isp\rust\xcamd\target\test-sandbox\cleanup-test/xcam/bin/$_t" 2>/dev/null
done

# 旧模块留下的临时文件
rm -f /data/local/tmp/xcam-old-rollback.log /data/local/tmp/xcam-uninstall.log 2>/dev/null
rm -f /data/local/tmp/.xcam-vk.* /data/local/tmp/.xcam-toolfail.* 2>/dev/null

echo done
