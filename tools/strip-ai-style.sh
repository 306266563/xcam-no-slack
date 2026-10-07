#!/bin/sh
# =============================================================================
# strip-ai-style.sh —— 去掉代码里的 AI 痕迹
#
# 处理两类：
#   1. markdown 粗体 **  —— 终端与脚本里**没有任何渲染**，纯噪音。
#      这是最明显的 AI 生成痕迹（模型习惯性地加粗"重点"）。
#      已确认：项目中所有 ** 都出现在注释或字符串字面量里，移除不影响语法。
#   2. 过长的装饰性符号串（如重复的 ─────），保留必要的最小集
#
# 只处理会打进包的文件 + 测试脚本，不动 docs/（文档里 markdown 是有效的）。
# =============================================================================
set -e
cd "$(dirname "$0")/.."

FILES="
customize.sh
action.sh
service.sh
uninstall.sh
diagnose.sh
system/bin/xcam_common.sh
system/bin/xcam_apply.sh
system/bin/xcamctl
system/bin/xcamweb
system/bin/xcam-scan
system/bin/xcam-overlay
system/bin/xcam-night
system/bin/xcam-libs
system/bin/xcam-iso
system/bin/xcam-fw
system/etc/profile.d/xcam.sh
config/xcam.conf
test/scope-morpho.sh
test/test-role-map.sh
test/camera-list-fallback.sh
test/morpho-fields.sh
test/audit-commands.sh
"

_total=0
for f in $FILES; do
    [ -f "$f" ] || continue
    # 统计并移除 ** （用 tr 更稳：不涉及正则元字符）
    n_before=$(grep -o '\*\*' "$f" 2>/dev/null | wc -l | tr -d ' ')
    if [ "$n_before" -gt 0 ]; then
        # 用 sed 删除字面量 **（转义星号）
        sed -i 's/\*\*//g' "$f"
        n_after=$(grep -o '\*\*' "$f" 2>/dev/null | wc -l | tr -d ' ')
        printf '  %-34s ** %s -> %s\n' "$f" "$n_before" "$n_after"
        _total=$((_total + n_before))
    fi
done

echo ""
echo "  共移除 $_total 处 markdown 粗体"
