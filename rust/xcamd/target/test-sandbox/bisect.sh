#!/bin/sh
# 在第 293 行前插入探针，看那一刻函数到底在不在
MOD="$1"
[ -n "$MOD" ] || exit 1
cd "$MOD" || exit 1

sed "s#/vendor/lib/camera/components/etc#$MOD/fakevendor#g" system/bin/xcam_common.sh > /tmp/xc_c.sh
sed "s#system/bin/xcam_common.sh#/tmp/xc_c.sh#" system/bin/xcam-night > /tmp/n.sh

# 在第 293 行（_morpho=...）之前插入探针
awk '
	/^_morpho="\$\(night_morpho_find/ {
		print "echo \"    [探针] night_morpho_find: $(command -v night_morpho_find || echo 缺)\""
		print "echo \"    [探针] xc_morpho_find:    $(command -v xc_morpho_find || echo 缺)\""
		print "echo \"    [探针] 直接调 xc_morpho_find: [$(xc_morpho_find 2>&1)]\""
		print "echo \"    [探针] 经包装:            [$(night_morpho_find 2>&1)]\""
	}
	{ print }
' /tmp/n.sh > /tmp/n2.sh

MODDIR="$MOD" sh /tmp/n2.sh 2>&1 | sed -n '/--- 3\./,/--- 4\./p' | sed 's/^/    /'
