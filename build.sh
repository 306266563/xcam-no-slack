#!/bin/sh
#  build.sh —— Linux / macOS 下打包（功能与 build.ps1 对齐）
set -e

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

VERSION="$(sed -n 's/^version=//p' module.prop | head -n1)"
MODID="$(sed -n 's/^id=//p' module.prop | head -n1)"
[ -n "$VERSION" ] || { echo "module.prop 缺少 version"; exit 1; }
[ -n "$MODID" ] || { echo "module.prop 缺少 id"; exit 1; }

STAGE="$ROOT/.stage"
DIST="$ROOT/dist"
ZIP="$DIST/$MODID-$VERSION.zip"

echo "== 相机不摆烂 打包 =="
echo "  版本: $VERSION"
echo "  输出: $ZIP"

sh "$ROOT/build-webui.sh"

rm -rf "$STAGE"
mkdir -p "$STAGE" "$DIST"

for item in module.prop customize.sh action.sh uninstall.sh service.sh diagnose.sh config profiles system webroot; do
	[ -e "$item" ] || { echo "  跳过（不存在）: $item"; continue; }
	mkdir -p "$STAGE/$(dirname "$item")"
	cp -a "$item" "$STAGE/$item"
	echo "  + $item"
done

# 剔除冗余
find "$STAGE" \( -name '.git' -o -name '.DS_Store' -o -name '__pycache__' \) -exec rm -rf {} + 2>/dev/null || true

# 统一换行符为 LF（Android 的 sh 不接受 CRLF）
find "$STAGE" -type f -exec sh -c '
	for f do
		if grep -qU "$(printf "\r")" "$f" 2>/dev/null; then
			tr -d "\r" < "$f" > "$f.tmp" && mv "$f.tmp" "$f"
			echo "    CRLF->LF: ${f#'"$STAGE"'/}"
		fi
	done
' sh {} +

# 语法检查
fail=0
for f in customize.sh action.sh uninstall.sh service.sh diagnose.sh system/bin/xcam_common.sh system/bin/xcam_apply.sh system/bin/xcamctl system/bin/xcam-iso system/bin/xcamweb system/bin/xcam-overlay; do
	[ -f "$STAGE/$f" ] || continue
	if sh -n "$STAGE/$f" 2>/dev/null; then
		echo "    ok  $f"
	else
		echo "    [语法错误] $f"
		sh -n "$STAGE/$f" || true
		fail=$((fail + 1))
	fi
done
[ "$fail" -eq 0 ] || { echo "有 $fail 个脚本语法未通过，中止"; exit 1; }

# chmod，便于在设备上直接跑
chmod 0755 "$STAGE/customize.sh" "$STAGE/action.sh" "$STAGE/uninstall.sh" "$STAGE/service.sh" "$STAGE/diagnose.sh" "$STAGE/system/bin/xcamctl" "$STAGE/system/bin/xcam-iso" "$STAGE/system/bin/xcamweb" "$STAGE/system/bin/xcam-overlay" 2>/dev/null || true

rm -f "$ZIP"
if command -v zip >/dev/null 2>&1; then
	( cd "$STAGE" && zip -qr9 "$ZIP" . )
else
	echo "!! 未找到 zip 命令，尝试用 python 打包"
	python3 - "$STAGE" "$ZIP" <<'PY'
import os, sys, zipfile
stage, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for root, dirs, files in os.walk(stage):
        for f in files:
            p = os.path.join(root, f)
            z.write(p, os.path.relpath(p, stage).replace(os.sep, '/'))
PY
fi

echo ""
echo "打包完成: $ZIP ($(du -h "$ZIP" | cut -f1))"
echo ""
echo "包内文件："
unzip -l "$ZIP" 2>/dev/null || python3 -c "import zipfile,sys;[print('  %8d  %s'%(i.file_size,i.filename)) for i in zipfile.ZipFile(sys.argv[1]).infolist()]" "$ZIP"

rm -rf "$STAGE"
