#!/usr/bin/env bash
# test/property/run-property.sh —— 属性测试门总入口
# 依次跑 test/property/prop-*.sh；任一失败即非零退出。
# 换种子复跑：XCAM_PROP_SEED=12345 bash test/property/run-property.sh
HERE="$(cd "$(dirname "$0")" && pwd)"
BASH_BIN="${BASH:-bash}"
fail=0
files=0
for f in "$HERE"/prop-*.sh; do
	[ -f "$f" ] || continue
	files=$((files + 1))
	printf -- '---- %s ----\n' "$(basename "$f")"
	"$BASH_BIN" "$f" || fail=1
done
if [ "$files" -eq 0 ]; then
	printf '属性测试门: 没有任何 prop-*.sh\n'
	exit 1
fi
if [ "$fail" -ne 0 ]; then
	printf '属性测试门: FAIL（%s 个文件）\n' "$files"
	exit 1
fi
printf '属性测试门: PASS（%s 个文件）\n' "$files"
exit 0
