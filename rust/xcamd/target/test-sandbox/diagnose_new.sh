#!/system/bin/sh
# ============================================================================
#  diagnose.sh —— XCam 一键诊断（独立运行，不依赖模块内部文件）
#
#  模块出问题时可能的原因有五六种：
#    · 模块没装上 / 装到别的 id 下
#    · 文件在但**没有执行权限**（最常见）
#    · 脚本能跑但输出是空的（函数加载失败、被信号杀掉）
#    · 命令没生效（属性没注入、配置没匹配上）
#    · SELinux 上下文不对
#  逐个试太慢。这个脚本一次性把全部事实摊开，输出可以直接贴出来。
#
#  用法（在 root 终端执行）：
#    sh /data/adb/modules/xcam_isp_enhancer/diagnose.sh
#
#  它只读不写，不改任何系统内容。
# ============================================================================

MODDIR="${XCAM_MODDIR:-/data/adb/modules/xcam_isp_enhancer}"

echo "=============================================="
echo " XCam 诊断报告"
echo "=============================================="
echo "时间    : $(date 2>/dev/null)"
echo "脚本    : $0"
echo "目标目录: $MODDIR"
echo ""

echo "--- 1. 运行环境 ---"
echo "当前用户: $(id 2>/dev/null)"
echo "当前上下文: $(id -Z 2>/dev/null || echo '(读不到)')"
echo "SHELL   : ${SHELL:-/system/bin/sh}"
echo "sh 路径 : $(command -v sh 2>/dev/null || echo '(无)')"
for k in ro.product.brand ro.product.model ro.product.device ro.board.platform \
         ro.hardware ro.product.cpu.abi ro.build.version.release \
         ro.build.version.sdk ro.miui.ui.version.name; do
	printf '%-30s = %s\n' "$k" "$(getprop "$k" 2>/dev/null)"
done
echo "基础命令:"
for c in getprop resetprop dumpsys sha256sum find awk sed tr cmp logcat; do
	if command -v "$c" >/dev/null 2>&1; then
		printf '  %-12s 有\n' "$c"
	else
		printf '  %-12s 缺失\n' "$c"
	fi
done
echo ""

echo "--- 2. 模块安装情况 ---"
if [ -d "$MODDIR" ]; then
	echo "模块目录存在"
else
	echo "模块目录不存在: $MODDIR"
	echo "  检查是否装到了别的 id 下："
	ls -la /data/adb/modules/ 2>/dev/null | sed 's/^/      /'
fi
echo ""
echo "已安装的模块（/data/adb/modules/）:"
for d in /data/adb/modules/*/; do
	[ -d "$d" ] || continue
	printf '  %-34s' "$(basename "$d")"
	if [ -f "$d/disable" ]; then printf ' [已停用]'; fi
	if [ -f "$d/module.prop" ]; then
		printf ' %s' "$(grep -E '^version=' "$d/module.prop" 2>/dev/null | cut -d= -f2)"
	fi
	printf '\n'
done
echo ""

echo "--- 3. 关键文件是否齐全 ---"
for f in module.prop customize.sh service.sh uninstall.sh action.sh \
         diagnose.sh system/bin/xcamctl system/bin/xcam-iso system/bin/xcam-night \
         system/bin/xcam-libs system/bin/xcam-fw system/bin/xcam-scan \
         system/bin/xcam-overlay system/bin/xcam_common.sh system/bin/xcam_apply.sh \
         system/etc/profile.d/xcam.sh config/xcam.conf; do
	if [ -f "$MODDIR/$f" ]; then
		printf '  OK   %-40s %8s B\n' "$f" "$(wc -c < "$MODDIR/$f" 2>/dev/null | tr -d ' ')"
	else
		printf '  缺失 %-40s\n' "$f"
	fi
done
echo ""

echo "--- 4. 执行权限（装了但没反应时最常见的原因）---"
for f in customize.sh service.sh uninstall.sh action.sh diagnose.sh \
         system/bin/xcamctl system/bin/xcam-iso system/bin/xcam-night \
         system/bin/xcam-libs system/bin/xcam-fw system/bin/xcam-scan \
         system/bin/xcam-overlay system/bin/xcamd; do
	p="$MODDIR/$f"
	[ -e "$p" ] || continue
	if [ -x "$p" ]; then
		printf '  OK   %-40s 可执行\n' "$f"
	else
		printf '  不可执行 %-34s  <- chmod 0755 可修\n' "$f"
	fi
done
echo ""
echo "system/bin 目录权限: $(ls -ld "$MODDIR/system/bin" 2>/dev/null)"
echo "SELinux 上下文:"
ls -Zd "$MODDIR" "$MODDIR/system/bin" "$MODDIR/system/bin/xcamctl" 2>/dev/null | sed 's/^/  /'
echo ""

echo "--- 5. 库能否加载 / 关键函数是否定义 ---"
if [ -f "$MODDIR/system/bin/xcam_common.sh" ]; then
	if ( . "$MODDIR/system/bin/xcam_common.sh" ) 2>/tmp/xcam-diag-err.$$; then
		echo "xcam_common.sh 加载成功"
		miss=""
		for fn in xc_conf xc_device_code xc_platform xc_soc_series xc_cam_pkg_version \
		          xc_dev_lookup xc_can_write xc_patch_override xc_best_profile; do
			command -v "$fn" >/dev/null 2>&1 || miss="$miss $fn"
		done
		if [ -n "$miss" ]; then
			echo "缺少函数:$miss"
		else
			echo "关键函数齐全"
		fi
		echo "  实测: 代号=$(xc_device_code 2>/dev/null) 平台=$(xc_platform 2>/dev/null) 世代=$(xc_soc_series 2>/dev/null)"
	else
		echo "xcam_common.sh 加载失败:"
		sed 's/^/      /' /tmp/xcam-diag-err.$$ 2>/dev/null | head -n 10
	fi
else
	echo "找不到 xcam_common.sh，跳过"
fi
rm -f /tmp/xcam-diag-err.$$ 2>/dev/null
echo ""

echo "--- 6. 命令是否真的可用 ---"
echo "PATH 中是否含命令目录: $(printf '%s' "$PATH" | grep -c '/data/adb/xcam/bin')"
if [ -x "$MODDIR/system/bin/xcamctl" ]; then
	echo "xcamctl status 输出（前 30 行）："
	echo "----------------------------------------------"
	MODDIR="$MODDIR" "$MODDIR/system/bin/xcamctl" status 2>&1 | head -n 30 | sed 's/^/  /'
	echo "----------------------------------------------"
else
	echo "xcamctl 不可执行，跳过"
fi
echo ""

echo "--- 7. 生效状态 ---"
echo "run/state      : $(cat "$MODDIR/run/state" 2>/dev/null || echo '(无)')"
echo "run/applied.conf:"
if [ -f "$MODDIR/run/applied.conf" ]; then
	sed 's/^/    /' "$MODDIR/run/applied.conf"
else
	echo "    (无)"
fi
echo ""
echo "已注入属性记账（前 20 行）:"
if [ -s "$MODDIR/run/applied_props.txt" ]; then
	head -n 20 "$MODDIR/run/applied_props.txt" | sed 's/^/    /'
else
	echo "    (空 —— 没有注入过任何属性)"
fi
echo ""
echo "熔断计数: $(cat "$MODDIR/run/fuse.count" 2>/dev/null || echo 0)"
printf '配置叠加层: '
if [ -d "$MODDIR/system/vendor" ]; then
	find "$MODDIR/system/vendor" -type f 2>/dev/null | wc -l
else
	echo 0
fi
echo ""

echo "--- 8. 日志尾部 ---"
if [ -f "$MODDIR/run/xcam.log" ]; then
	tail -n 25 "$MODDIR/run/xcam.log" 2>/dev/null | sed 's/^/  /'
else
	echo "  (无日志文件)"
fi
echo ""

echo "--- 9. 结论与建议 ---"
echo "自查要点："
echo "  1) 第 3 节若有'缺失' -> 模块安装不完整，建议重刷"
echo "  2) 第 4 节若有'不可执行' -> 执行: chmod -R 0755 $MODDIR/system/bin"
echo "  3) 第 5 节若加载失败 -> 把该节报错内容发出来"
echo "  4) 第 6 节若 xcamctl 正常 -> 命令可用，PATH 问题就用全路径"
echo "  5) 第 7 节 applied_props 为空 -> 模块还没应用过，检查总开关是否启用"
echo ""
echo "=============================================="
echo " 报告结束"
echo "=============================================="