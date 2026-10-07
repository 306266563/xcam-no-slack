#!/system/bin/sh
# ============================================================================
#  统一验证包 —— 一次性检查所有新功能（全程只读，不修改任何东西）
#
#  为什么要单独做一个：模块这一轮加了 4 个新东西，逐条手敲容易漏。
#  本包把所有检查跑一遍，并把结果同时打印到屏幕和保存到文件，
#  方便你把文件发回来定位问题。
#
#  ⚠ 本脚本**不写任何系统路径**，只读 + 生成一份报告到内部存储。
# ============================================================================

if ! command -v ui_print >/dev/null 2>&1; then
	ui_print() { printf '%s\n' "$1"; }
fi

MODDIR=""
for _c in "$MODPATH" "$MODDIR" "${0%/*}" "$PWD" \
          /data/adb/modules_update/xcam_verify /data/adb/modules/xcam_verify \
          /data/adb/modules/xcam_no_slack ; do
	[ -n "$_c" ] || continue
	[ -f "$_c/module.prop" ] || continue
	case "$_c" in *xcam_verify*) MODDIR="$_c"; break ;; esac
done
[ -n "$MODDIR" ] || {
	for _c in /data/adb/modules_update/xcam_verify /data/adb/modules/xcam_verify ; do
		[ -f "$_c/module.prop" ] && { MODDIR="$_c"; break; }
	done
}

ui_print "================================================"
ui_print "  统一验证包  (全程只读)"
ui_print "  模块目录: ${MODDIR:-定位失败}"
ui_print "================================================"
ui_print " "

[ -n "$MODDIR" ] || { ui_print "❌ 定位不到模块目录，无法继续"; exit 0; }

REPORT="/sdcard/xcam-verify-$(date '+%Y%m%d-%H%M%S' 2>/dev/null).txt"
: > "$REPORT" 2>/dev/null
_say() { ui_print "$1"; printf '%s\n' "$1" >> "$REPORT" 2>/dev/null; }

_say "模块目录: $MODDIR"
_say "机型: $(getprop ro.product.brand 2>/dev/null) $(getprop ro.product.model 2>/dev/null)"
_say "代号: $(getprop ro.product.device 2>/dev/null)"
_say "平台: $(getprop ro.board.platform 2>/dev/null)"
_say ""

# ---------------------------------------------------------------------------
_say "########## 1. 语法检查（sh -n，权威）##########"
_bad=0; _total=0
for _f in customize.sh service.sh uninstall.sh action.sh diagnose.sh \
          system/bin/xcam_common.sh system/bin/xcam_apply.sh \
          system/bin/xcamctl system/bin/xcam-iso system/bin/xcam-night \
          system/bin/xcam-libs system/bin/xcam-fw system/bin/xcamweb \
          system/bin/xcam-scan system/bin/xcam-overlay \
          system/etc/profile.d/xcam.sh ; do
	_p="$MODDIR/$_f"
	[ -f "$_p" ] || { _say "  [跳过] $_f"; continue; }
	_total=$((_total + 1))
	_err="$(sh -n "$_p" 2>&1)"
	if [ -z "$_err" ]; then
		_say "  [OK]   $_f"
	else
		_say "  [语法错误] $_f"
		printf '%s\n' "$_err" | while IFS= read -r _l; do _say "         $_l"; done
		_bad=$((_bad + 1))
	fi
done
if [ "$_bad" = "0" ]; then
	_say "  → 全部 $_total 个脚本语法正确"
else
	_say "  → ❌ $_bad / $_total 个脚本有语法错误"
fi
_say ""

# ---------------------------------------------------------------------------
_say "########## 2. 配置文件完整性 ##########"
for _f in config/xcam.conf config/apk-keys.list ; do
	if [ -f "$MODDIR/$_f" ]; then
		_n="$(grep -cE '^[a-zA-Z]' "$MODDIR/$_f" 2>/dev/null)"
		case "$_n" in ''|*[!0-9]*) _n=0 ;; esac
		_say "  [OK] $_f（生效行 $_n 条）"
	else
		_say "  [缺失] $_f"
	fi
done
_say ""

# ---------------------------------------------------------------------------
_say "########## 3. LOFIC 能力探测 ##########"
if [ -f "$MODDIR/system/bin/xcam_common.sh" ]; then
	MODDIR="$MODDIR"
	. "$MODDIR/system/bin/xcam_common.sh" 2>/dev/null
	if command -v xc_lofic_probe >/dev/null 2>&1; then
		_lofic="$(xc_lofic_probe 2>/dev/null)"
		_say "  探测结果: ${_lofic:-（空）}"
		_say "  说明: $(xc_lofic_describe "$_lofic" 2>/dev/null)"
	else
		_say "  ❌ 函数 xc_lofic_probe 未定义（xcam_common.sh 可能有问题）"
	fi
	if command -v xc_morpho_find >/dev/null 2>&1; then
		_mf="$(xc_morpho_find 2>/dev/null)"
		_say "  Morpho 配置: ${_mf:-（本机没有）}"
		if [ -n "$_mf" ]; then
			_mt="$(xc_morpho_tags "$_mf" 2>/dev/null)"
			if [ -n "$_mt" ]; then
				_say "  发现的标签（最小=最大=次数）:"
				printf '%s\n' "$_mt" | while IFS= read -r _r; do _say "      $_r"; done
			else
				_say "  ⚠ 有文件但没发现本机型段/可识别标签"
			fi
		fi
	else
		_say "  ❌ 函数 xc_morpho_find 未定义"
	fi
else
	_say "  ❌ 找不到 xcam_common.sh"
fi
_say ""

# ---------------------------------------------------------------------------
_say "########## 4. apk-keys 命令（只读检查）##########"
if [ -x "$MODDIR/system/bin/xcamctl" ] || [ -f "$MODDIR/system/bin/xcamctl" ]; then
	MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" apk-keys 2>&1 | while IFS= read -r _l; do
		_say "  $_l"
	done
else
	_say "  ❌ 找不到 system/bin/xcamctl"
fi
_say ""

# ---------------------------------------------------------------------------
_say "########## 5. night-tune 自动发现（probe，不改任何东西）##########"
MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" night-tune probe 2>&1 | while IFS= read -r _l; do
	_say "  $_l"
done
_say ""

# ---------------------------------------------------------------------------
# ⚠ 这里刻意输出 xcam-night 的**完整**输出，不做 sed 截取。
#   上一版只截取了"--- 3. ---"到"--- 4. ---"之间，结果把头部（机型/平台/
#   相机版本）全滤掉了 —— 而那正是判断 "xcam-night 有没有成功 source 公共库"
#   的关键证据。截取等于自己把线索藏起来。
_say "########## 6. xcam-night 完整输出（不做截取）##########"
MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" night 2>&1 | while IFS= read -r _l; do
	_say "  $_l"
done
_say ""

# ---------------------------------------------------------------------------
# 6b. 直接探针：在**子进程**里检查关键函数是否可见。
#     xcam-night 是 xcamctl 拉起的子进程，如果它在子进程里 source 公共库失败，
#     那么所有 xc_* 函数都不存在 —— 表现为"找不到 morpho 配置"这类假故障。
#     这一步就是为了把"文件真的不存在"和"函数根本没定义"区分开。
_say "########## 6b. 子进程函数可见性探针（区分真缺失 vs 假故障）##########"
_probe="$(MODDIR="$MODDIR" sh -c '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	n=0
	for f in xc_morpho_find xc_morpho_tags xc_device_code xc_soc_series xc_patch_xml_floor xc_lofic_probe ; do
		if command -v "$f" >/dev/null 2>&1; then
			printf "  [有] %s\n" "$f"
		else
			printf "  [缺] %s   ← 公共库没 source 成功\n" "$f"
			n=$((n+1))
		fi
	done
	printf "  缺失 %s 个\n" "$n"
	printf "  MODDIR=%s\n" "$MODDIR"
	[ -f "$MODDIR/module.prop" ] && printf "  module.prop: 存在\n" || printf "  module.prop: 不存在\n"
	printf "  morpho 搜索结果: [%s]\n" "$(xc_morpho_find 2>&1)"
' 2>&1)"
printf '%s\n' "$_probe" | while IFS= read -r _l; do
	_say "$_l"
done
_say ""

# ---------------------------------------------------------------------------
_say "########## 7. 版本与状态 ##########"
_say "  $(grep -E '^version=' "$MODDIR/module.prop" 2>/dev/null)"
MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" version 2>&1 | while IFS= read -r _l; do
	_say "  xcamd: $_l"
done

# ---------------------------------------------------------------------------
# 6c. 把**已安装文件**里的 night_morpho_find 抽出来看，并单独调用它。
#     6 与 6b 的矛盾（同一个函数，一个失败一个成功）说明问题可能出在
#     "装上去的文件"与"仓库里的文件"不一致，或该函数在 xcam-night 的
#     运行环境里被别的东西影响。这一步把两种情况分开。
_say "########## 6c. night_morpho_find 实际内容与单独调用 ##########"
_say "--- 已安装 xcam-night 里的函数体 ---"
sed -n '/^night_morpho_find()/,/^}/p' "$MODDIR/system/bin/xcam-night" 2>/dev/null | while IFS= read -r _l; do
	_say "  $_l"
done
_say "--- 该文件里所有含 morpho 的函数定义 ---"
grep -n '^[a-z_]*morpho[a-z_]*()' "$MODDIR/system/bin/xcam-night" 2>/dev/null | while IFS= read -r _l; do
	_say "  $_l"
done
_say "--- 单独抽取该函数并调用 ---"
_say "$(MODDIR="$MODDIR" sh -c '
	eval "$(sed -n "/^night_morpho_find()/,/^}/p" "$MODDIR/system/bin/xcam-night" 2>/dev/null)"
	printf "  直接调 night_morpho_find: [%s]\n" "$(night_morpho_find 2>&1)"
	printf "  该函数退出码: %s\n" "$?"
	# 再测一遍"变量污染"假设：xcam-night 里循环变量是 _d/_f
	_d="/vendor/lib/camera/components/etc"
	printf "  _d 目录存在: "
	[ -d "$_d" ] && printf "是\n" || printf "否\n"
	printf "  glob 展开: [%s]\n" "$_d"/morpho_lowlight*.xml
' 2>&1)"
_say ""

# ---------------------------------------------------------------------------
# 6d. 多摄像头信息（用户指出：不该只看主摄）
_say "########## 6d. 全摄像头参数（不只主摄）##########"
# ⚠ 这一节**不做过滤** —— 之前用 grep 只挑关键行，把分节标题滤掉了，
#   导致解析失败时看不出原因（该看到的结构没看到）。
#   教训：诊断输出不要截取，尤其是失败原因还不明确的时候。
_say "--- 【A】dumpsys 原始结构（完全未过滤，前 50 行）---"
dumpsys media.camera 2>/dev/null | head -50 | while IFS= read -r _l; do
	_say "  $_l"
done
_say ""
_say "--- 【B】摄像头相关字段（带行号，便于对照）---"
dumpsys media.camera 2>/dev/null | grep -n -iE 'camera [0-9]+ information|Camera ID|Facing|aperture|focal|Physical size|Pixel array|Sensitivity' 2>/dev/null | head -40 | while IFS= read -r _l; do
	_say "  $_l"
done
_say ""
_say "--- 用探测函数解析后的结果 ---"
MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" cams 2>&1 | while IFS= read -r _l; do
	_say "  $_l"
done
_say "--- 厂商 tuning 表（每颗 sensor 一个，表名即型号）---"
for _d in /vendor/lib/camera /vendor/lib64/camera /odm/lib/camera /vendor/lib/hw /vendor/lib64/hw ; do
	[ -d "$_d" ] || continue
	ls -1 "$_d" 2>/dev/null | grep -iE 'tuned|sensormodule|tuning|IdxMgr' | while IFS= read -r _l; do
		_say "  $_l"
	done
done
_say ""_say ""

ui_print "================================================"
ui_print "  验证结束"
ui_print "  报告已保存到: $REPORT"
ui_print "  请把这个文件发回来"
ui_print "================================================"
ui_print " "
exit 0
