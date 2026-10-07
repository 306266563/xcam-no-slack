#!/bin/sh
# 最终定位：night_morpho_find 包装函数 vs 直接调 xc_morpho_find
MOD="$1"
[ -n "$MOD" ] || exit 1
cd "$MOD" || exit 1

# 用改过路径的公共库
sed "s#/vendor/lib/camera/components/etc#$MOD/fakevendor#g" system/bin/xcam_common.sh > /tmp/xc_c.sh

echo "=== 1) 直接调 xc_morpho_find ==="
MODDIR="$MOD" sh -c '. /tmp/xc_c.sh >/dev/null 2>&1; printf "    [%s]\n" "$(xc_morpho_find)"'

echo "=== 2) 经 night_morpho_find 包装（与 xcam-night 里写法一致）==="
MODDIR="$MOD" sh -c '
	. /tmp/xc_c.sh >/dev/null 2>&1
	night_morpho_find() {
		xc_morpho_find
	}
	printf "    无重定向:   [%s]\n" "$(night_morpho_find)"
	printf "	带2>/dev/null: [%s]\n" "$(night_morpho_find 2>/dev/null)"
'

echo "=== 3) 看 xcam-night 里 night_morpho_find 附近有没有别的定义 ==="
grep -n 'night_morpho_find\|^xc_night\|^_morpho' system/bin/xcam-night | head -10 | sed 's/^/    /'

echo "=== 4) xcam-night 里被定义的同名/相近函数 ==="
grep -n '^[a-z_]*morpho[a-z_]*()' system/bin/xcam-night | sed 's/^/    /'

echo "=== 5) 关键：xcam-night 里 source 公共库那几行的实际内容 ==="
sed -n '40,60p' system/bin/xcam-night | sed 's/^/    /'
