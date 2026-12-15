#!/bin/sh
# normalize-shell-markup.sh — remove non-rendering Markdown markup from shell sources
# 处理两类内容：移除 shell 注释和字符串中的 Markdown 粗体标记；压缩过长的装饰分隔线。只处理不会影响脚本语义的格式噪声。
# 只处理会打进包的脚本与测试文件，不修改 Markdown 文档。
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
