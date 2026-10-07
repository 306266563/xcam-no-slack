#!/bin/sh
# 本地诊断：为什么 xcam-night 里 xc_morpho_find 不可用
# 用法: sh probe.sh <模块根目录>

MODDIR="$1"
[ -n "$MODDIR" ] || { echo "需要模块根目录参数"; exit 1; }
cd "$MODDIR" || exit 1

echo "=== A) 裸 source（第 6b 节的做法）==="
sh -c '
	. system/bin/xcam_common.sh >/dev/null 2>&1
	for f in xc_soc_series xc_device_code xc_morpho_find xc_morpho_tags xc_patch_xml_floor; do
		if command -v "$f" >/dev/null 2>&1; then echo "  有 $f"; else echo "  缺 $f"; fi
	done
'

echo ""
echo "=== B) 设 XC_STAGE=runtime 后 source（xcam-night 的做法）==="
XC_STAGE=runtime
export XC_STAGE
XC_LOG="$MODDIR/run/xcam.log"
export XC_LOG
sh -c '
	XC_STAGE=runtime
	export XC_STAGE
	. system/bin/xcam_common.sh >/dev/null 2>&1
	for f in xc_soc_series xc_device_code xc_morpho_find xc_morpho_tags xc_patch_xml_floor; do
		if command -v "$f" >/dev/null 2>&1; then echo "  有 $f"; else echo "  缺 $f"; fi
	done
'

echo ""
echo "=== C) source 时的实际报错（不屏蔽 stderr）==="
sh -c '
	XC_STAGE=runtime
	export XC_STAGE
	. system/bin/xcam_common.sh
	echo "  --- source 结束，退出码 $? ---"
' 2>&1 | tail -20

echo ""
echo "=== D) 直接跑 xcam-night，找第 3 节 ==="
MODDIR="$MODDIR" sh system/bin/xcam-night 2>&1 | sed -n '/--- 3\./,$p' | head -12
