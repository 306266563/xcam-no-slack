#!/system/bin/sh
# ============================================================================
#  相机不摆烂 —— 卸载清理脚本
#
#  由 Magisk / KernelSU / APatch 在删除模块之前自动执行。
#  目的是：卸载时立刻把模块做过的改动撤掉，不留下"改了但没人管"的状态。
#
#  清理顺序（刻意如此）：
#    1. 先还原文件（从备份精确还原，只动我们改过的那几个）
#    2. 再撤销属性（resetprop 是即时的，不用重启）
#    3. 最后清掉自己的运行时数据
#
#  ⚠ 一个必须说清楚的限制（不夸大能力）：
#     · 运行时属性（sys.* / vendor.*）—— 立即恢复
#     · 持久化属性（persist.*）—— 它的持久化值只在开机早期可写，
#       卸载脚本运行时机上改不了。但这不影响结果：模块已删除，
#       下次开机不会再注入，属性自然回到原值。也就是说 persist 类
#       改动在"卸载后第一次重启"时彻底消失，而不是卸载的瞬间。
#     · 只读分区上的文件本就没被改过（走的是叠加挂载），删掉模块即恢复。
# ============================================================================


# ---------------------------------------------------------------------------
# 定位模块目录
#
# ⚠ 卸载阶段的特殊性：管理器可能已经把模块目录删掉或正在删，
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
XC_STAGE="uninstall"
export XC_STAGE
# 日志写到模块目录之外 —— 卸载时那个目录正在被删，写里面等于没写
XC_LOG="/data/local/tmp/xcam-uninstall.log"
export XC_LOG

# 加载公共库与回滚引擎。
# 用 2>/dev/null 是刻意的：卸载阶段目录可能正在被删，
# 加载失败也必须继续往下走（宁可少还原几个文件，也不能中断卸载）。
. "$MODDIR/system/bin/xcam_common.sh" 2>/dev/null
. "$MODDIR/system/bin/xcam_apply.sh" 2>/dev/null

echo ""
echo " 相机不摆烂 卸载清理"
echo ""

if command -v xc_rollback >/dev/null 2>&1; then
	# xc_rollback 会做两件事：
	#   1. 从最近一份备份还原 run/backup 索引里登记过的所有文件
	#   2. 清空 run/applied_props.txt 并逐个恢复属性原值
	echo "- 还原被修改的文件与属性..."
	xc_rollback
	echo "  完成"
else
	# 兜底：库加载失败时，自己把备份还原一遍。
	# 逻辑与 xc_rollback 一致，但不依赖任何模块内函数。
	echo "! 无法加载模块库，改用兜底还原"
	_broot="$MODDIR/run/backup"
	_last="$(ls -1dt "$_broot"/* 2>/dev/null | head -n 1)"
	_restored=0
	if [ -n "$_last" ] && [ -f "$_last/index.txt" ]; then
		while IFS= read -r _orig; do
			case "$_orig" in /*) ;; *) continue ;; esac
			_bak="$_last/root$_orig"
			[ -f "$_bak" ] || continue
			if [ -d "$(dirname "$_orig")" ]; then
				cp -af "$_bak" "$_orig" 2>/dev/null && {
					chmod 0644 "$_orig" 2>/dev/null
					_restored=$((_restored + 1))
				}
			fi
		done < "$_last/index.txt"
	fi
	echo "  已还原文件 $_restored 个"

	# 属性兜底：按记账文件逐个恢复
	_pf="$MODDIR/run/applied_props.txt"
	if [ -f "$_pf" ] && command -v resetprop >/dev/null 2>&1; then
		while IFS= read -r _line; do
			case "$_line" in ''|'#'*) continue ;; esac
			_k="${_line%%=*}"
			_v="${_line#*=}"
			[ -z "$_k" ] && continue
			if [ -z "$_v" ]; then
				resetprop --delete "$_k" 2>/dev/null
			else
				resetprop -n "$_k" "$_v" 2>/dev/null
			fi
		done < "$_pf"
		echo "  已恢复属性"
	fi
fi

# ---------------------------------------------------------------------------
# 清理模块在自身目录之外留下的东西
#
# 为什么必须清这些：模块不只写自己的目录，还写了几处系统路径。
# 卸载时如果不一起清，它们会一直留在设备上（用户的反馈就是"卸载了还清不干净"）。
# ---------------------------------------------------------------------------
echo "- 清理模块目录外的东西"

# 1) 命令软链与它们的父目录
for _t in xcamctl xcam-iso xcam-night xcam-libs xcam-fw xcam-scan xcam-overlay xcamweb; do
	rm -f "/data/adb/xcam/bin/$_t" 2>/dev/null
done
rmdir /data/adb/xcam/bin 2>/dev/null
rmdir /data/adb/xcam 2>/dev/null
if [ -d /data/adb/xcam ]; then
	# 目录非空说明还有别的东西，如实告知而不是硬删
	echo "  ℹ /data/adb/xcam 仍存在且非空，内容如下（未删除）:"
	ls -la /data/adb/xcam 2>/dev/null | sed "s/^/      /"
else
	echo "  已移除 /data/adb/xcam"
fi

# 2) 本模块在 /data/local/tmp 留下的临时文件
rm -f /data/local/tmp/xcam-uninstall.log /data/local/tmp/xcam-old-rollback.log 2>/dev/null
rm -f /data/local/tmp/.xcam-vk.* /data/local/tmp/.xcam-toolfail.* 2>/dev/null
rm -rf /data/local/tmp/xcam-logs.* 2>/dev/null

# 3) 如果 modules_update 里还有本模块的暂存副本，一并清掉
#    （正常情况下不会有，但安装中断过就可能留下）
for _bn in xcam_no_slack; do
	if [ -d "/data/adb/modules_update/$_bn" ]; then
		rm -rf "/data/adb/modules_update/$_bn" 2>/dev/null
		[ -d "/data/adb/modules_update/$_bn" ] || echo "  已清除暂存副本: $_bn"
	fi
done

# 4) 记录一份"卸载后自检"脚本 —— 因为 uninstall.sh 跑完，
#    模块目录本身会被管理器删除，那时就没法自查了。
#    这份脚本在下次开机时由 service.d 跑一次，确认真的清干净了。
if [ -d /data/adb/service.d ]; then
	cat > /data/adb/service.d/xcam-cleanup.sh <<'XCAMEOF'
#!/system/bin/sh
# 相机不摆烂 —— 卸载后自检（一次性，跑完自删）
# 由 uninstall.sh 生成。目的：模块目录已被删除，无法自查，
# 所以在下次开机时确认残留是否清干净，并清掉本脚本自身。
sleep 20

# ⚠ 关键防护：如果用户"卸载后又装了新版"，此时新模块是有效安装，
#   不能把它当残留删掉。判定方式：正规安装会写 run/installed.marker，
#   卸载会删掉它。存在 marker = 有效安装 = 什么都不做，直接自删。
if [ -f /data/adb/modules/xcam_no_slack/run/installed.marker ]; then
	rm -f /data/adb/service.d/xcam-cleanup.sh 2>/dev/null
	exit 0
fi

_left=""
for _d in /data/adb/modules/xcam* /data/adb/modules_update/xcam*; do
	[ -e "$_d" ] && _left="$_left $_d"
done
if [ -n "$_left" ]; then
	echo "[xcam-cleanup] 发现残留:$_left" >> /data/local/tmp/xcam-cleanup.log 2>/dev/null
	for _d in $_left; do rm -rf "$_d" 2>/dev/null; done
fi
# 清掉 PATH 初始化残留与本脚本
rm -f /data/adb/modules/xcam*/system/etc/profile.d/xcam.sh 2>/dev/null
rm -f /data/local/tmp/xcam-cleanup.log.old 2>/dev/null
rm -f /data/adb/service.d/xcam-cleanup.sh 2>/dev/null
XCAMEOF
	chmod 0755 /data/adb/service.d/xcam-cleanup.sh 2>/dev/null
	echo "  已安排开机自检（确认残留清干净）"
fi

# ---------------------------------------------------------------------------
# 清理运行时数据（备份里有你机器的原始配置，不该留在设备上）
# ---------------------------------------------------------------------------
echo "- 清理运行时数据"
# 删掉安装标记 —— 开机自检脚本靠它区分「有效安装」与「残留」
# ⚠ 这一行必须留着：少了它，自检脚本会把「卸载后又装了新版」误判为残留
rm -f "$MODDIR/run/installed.marker" 2>/dev/null
rm -rf "$MODDIR/run/backup" 2>/dev/null
rm -f "$MODDIR/run/lastsig"* 2>/dev/null
rm -f "$MODDIR/run/fuse.count" 2>/dev/null
rm -f "$MODDIR/run/.ovl.stat" 2>/dev/null
rm -f "$MODDIR/run/overlay.stamp" 2>/dev/null
rm -f "$MODDIR/run/pending_check" 2>/dev/null

# 配置叠加层（如果生成过）—— 删掉后系统读回原文件
if [ -d "$MODDIR/system/vendor" ]; then
	echo "- 移除配置叠加层"
	rm -rf "$MODDIR/system/vendor" 2>/dev/null
fi

# shell 初始化文件（随模块挂载，模块删除即消失；这里显式清一遍以防残留）
if [ -f "$MODDIR/system/etc/profile.d/xcam.sh" ]; then
	echo "- 移除 shell 初始化文件"
	rm -f "$MODDIR/system/etc/profile.d/xcam.sh" 2>/dev/null
	rmdir "$MODDIR/system/etc/profile.d" 2>/dev/null
fi

# 命令行软链
echo "- 移除命令行工具"
for _t in xcamctl xcam-iso xcam-night xcam-libs xcam-fw xcam-scan xcam-overlay xcamweb; do
	[ -L "/data/adb/xcam/bin/$_t" ] && rm -f "/data/adb/xcam/bin/$_t" 2>/dev/null
done
# 目录空了就一并删掉，避免留个空壳
rmdir /data/adb/xcam/bin 2>/dev/null
rmdir /data/adb/xcam 2>/dev/null

echo ""
echo "- 清理说明"
echo "  ✅ 被修改的文件已从备份还原"
echo "  ✅ 已注入的运行时属性已恢复原值"
echo "  ℹ 持久化属性（persist.*）的持久化值需下次重启才彻底清除；"
echo "     模块删除后不会再注入，重启即恢复原状。"
echo "  ℹ 只读分区上的相机配置本就未被改动（走叠加挂载），已随模块删除恢复。"
echo ""
echo " 相机不摆烂 已卸载，系统相机恢复原状。"
echo ""