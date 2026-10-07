#!/bin/sh
# 决定性本地测试：造一个假的 morpho 配置文件，看 xcam-night 第 3 节能否读到。
# 关键：把测试副本里 xc_morpho_find 的搜索路径改成本地目录。
# 用法: sh faketest.sh <模块根目录> <仓库根目录>

MOD="$1"
REPO="$2"
[ -n "$MOD" ] && [ -n "$REPO" ] || { echo "需要两个参数"; exit 1; }
cd "$MOD" || exit 1

# 造假的 vendor 目录 + 最小可用的 morpho XML（含 polaris 段）
mkdir -p fakevendor
cat > fakevendor/morpho_lowlight4.0.xml <<'XML'
<?xml version="1.0"?>
<lib_lowlight>
  <device name="polaris">
    <camera id="0">
      <iso value="300">
        <mergenumber>1</mergenumber>
        <y_nr_level>1</y_nr_level>
      </iso>
      <iso value="1200">
        <mergenumber>1</mergenumber>
        <y_nr_level>1</y_nr_level>
      </iso>
    </camera>
  </device>
</lib_lowlight>
XML

# 测试副本：把搜索路径换成 fakevendor（只改测试副本，不动仓库）
sed 's#/vendor/lib/camera/components/etc#__FAKE__#g' system/bin/xcam_common.sh > /tmp/xc_common_test.sh
# 用绝对路径替换 __FAKE__
sed -i "s#__FAKE__#$MOD/fakevendor#g" /tmp/xc_common_test.sh 2>/dev/null || \
  sed "s#__FAKE__#$MOD/fakevendor#g" system/bin/xcam_common.sh > /tmp/xc_common_test.sh

# 让 xcam-night 用这份改过的公共库
sed "s#system/bin/xcam_common.sh#/tmp/xc_common_test.sh#" system/bin/xcam-night > /tmp/night_test.sh

echo "=== 假文件内容确认 ==="
head -4 fakevendor/morpho_lowlight4.0.xml | sed 's/^/    /'
echo ""
echo "=== 改过的搜索路径 ==="
grep -n 'fakevendor' /tmp/xc_common_test.sh | head -3 | sed 's/^/    /'
echo ""
echo "=== 直接测 xc_morpho_find ==="
MODDIR="$MOD" sh -c '. /tmp/xc_common_test.sh >/dev/null 2>&1; printf "    结果: [%s]\n" "$(xc_morpho_find 2>&1)"'
echo ""
echo "=== 测 xcam-night 第 3 节 ==="
MODDIR="$MOD" sh /tmp/night_test.sh 2>&1 | sed -n '/--- 3\./,/--- 4\./p' | sed 's/^/    /'
