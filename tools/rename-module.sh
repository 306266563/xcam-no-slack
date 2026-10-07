#!/bin/sh
# =============================================================================
# rename-module.sh —— 改模块名（显示名 + 可选 ID）
#
# 用法:
#   tools/rename-module.sh "新显示名"                 只改显示名（推荐）
#   tools/rename-module.sh "新显示名" "新模块id"       连 ID 一起改
#
# 只改显示名时模块 ID 不变 —— 新包可直接覆盖安装，不必先卸载旧版。
# 改 ID 时安装路径会变，必须先在管理器里卸载旧版，否则两份共存。
#
# 同步更新：module.prop、所有脚本、配置、文档、测试、验证包描述。
# 当前名从 module.prop 读，不写死。
# =============================================================================
set -e
cd "$(dirname "$0")/.."

NEW_NAME="$1"
NEW_ID="$2"

if [ -z "$NEW_NAME" ]; then
    echo "用法: tools/rename-module.sh <新显示名> [新模块id]"
    exit 1
fi

OLD_NAME="$(grep '^name=' module.prop | cut -d= -f2-)"
OLD_ID="$(grep '^id=' module.prop | cut -d= -f2-)"

echo "显示名: $OLD_NAME -> $NEW_NAME"
[ -n "$NEW_ID" ] && echo "模块 ID: $OLD_ID -> $NEW_ID"
echo ""

# 要处理的文件：自动扫描，不写死清单。
# 写死清单漏过 9 个文件（rust 源码、webui、docs），所以改成扫描所有
# 可能含名字的文本文件，排除构建产物与工具自身。
SELF="$(basename "$0")"
_find_files() {
    find . -type f \
        \( -name '*.sh' -o -name '*.ps1' -o -name '*.md' -o -name '*.list' \
           -o -name '*.conf' -o -name '*.txt' -o -name '*.prop' -o -name '*.html' \
           -o -name '*.rs' -o -name '*.py' -o -name '*.json' -o -name 'xcamctl' \
           -o -name 'xcamweb' -o -name 'xcam-*' -o -name 'README' \) \
        -not -path './target/*' -not -path './rust/*/target/*' \
        -not -path './dist/*' -not -name "$SELF" -not -name 'rename-module.sh' \
        2>/dev/null
}

_n=0
for f in $(_find_files); do
    # 只改真的含旧名的文件
    grep -q "$OLD_NAME" "$f" 2>/dev/null || { [ -n "$NEW_ID" ] && grep -q "$OLD_ID" "$f" 2>/dev/null || continue; }
    sed -i "s|$OLD_NAME|$NEW_NAME|g" "$f"
    if [ -n "$NEW_ID" ]; then
        sed -i "s|$OLD_ID|$NEW_ID|g" "$f"
    fi
    _n=$((_n + 1))
done
echo "已处理 $_n 个文件"

# module.prop 的两个字段单独写，避免同名字符串被误替换
sed -i "s|^name=.*|name=$NEW_NAME|" module.prop
[ -n "$NEW_ID" ] && sed -i "s|^id=.*|id=$NEW_ID|" module.prop

echo "完成。"
echo ""
echo "=== module.prop ==="
cat module.prop
echo ""
echo "=== 残留检查 ==="
_left="$(grep -rl "$OLD_NAME" --include='*.sh' --include='*.ps1' --include='*.md' --include='*.list' --include='*.conf' --include='*.txt' --include='*.prop' . 2>/dev/null | grep -v '/target/' | grep -v '/dist/' | grep -v 'rename-module' || true)"
if [ -n "$_left" ]; then
    echo "还有残留:"
    printf '%s\n' "$_left"
else
    echo "无残留"
fi
