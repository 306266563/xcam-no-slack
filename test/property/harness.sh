#!/usr/bin/env bash
# test/property/harness.sh —— 属性测试最小骨架（纯 bash + 核心工具，零新依赖）
#
# 用法（由各 prop-*.sh source）:
#   . "$(dirname "$0")/harness.sh"
#   prop_begin BUG-001 "一句话性质"
#   ... 生成大量输入 ...
#   prop_eq "$expected" "$actual" "input=$x"     # 断言相等
#   prop_true "$ok" "input=$x"                    # 断言 $ok == 0
#   prop_end
#   ...
#   prop_summary        # 打印汇总并以 0/1 退出
#
# 约定:
#   - 每个 prop 的 RNG 由 "seed:BUG-ID" 决定，固定 seed 可复现；
#   - 失败输出 `PROP-FAIL <BUG-ID> seed=<n> input=<最小反例>`；
#   - 用 XCAM_PROP_SEED 环境变量可换种子复跑；
#   - 某个 prop 失败后仍跑完其余 prop，最后统一非零退出（一次看到全部红）。

PROP_TOTAL_PASS=0
PROP_TOTAL_FAIL=0
PROP_TOTAL_CASES=0
PROP_COUNT=0
PROP_OK_COUNT=0
PROP_SEED="${XCAM_PROP_SEED:-20261227}"
PROP_CUR=""
PROP_CUR_DESC=""
PROP_CUR_CASES=0
PROP_CUR_FAILS=0
PROP_CUR_FIRST=""
PROP_RNG_STATE=1
PROP_NEXT=0
PROP_RAND=0
PROP_PICK=""
PROP_T0=0
PROP_GAPS=""

# 32-bit FNV-1a：把 "seed:BUG-ID" 散成 RNG 初值
prop_hash() {
	local s="$1" h=2166136261 c i
	for ((i = 0; i < ${#s}; i++)); do
		printf -v c '%d' "'${s:i:1}"
		h=$(( ((h ^ c) * 16777619) & 0x7fffffff ))
	done
	printf '%s' "$h"
}

prop_begin() {
	PROP_CUR="$1"
	PROP_CUR_DESC="${2:-}"
	PROP_CUR_CASES=0
	PROP_CUR_FAILS=0
	PROP_CUR_FIRST=""
	PROP_RNG_STATE="$(prop_hash "${PROP_SEED}:$1")"
	[ "$PROP_RNG_STATE" -ne 0 ] 2>/dev/null || PROP_RNG_STATE=1
	PROP_T0=$SECONDS
}

# 已知缺口：属性测试挖出的、尚未修的新 bug。只记录一次、不计失败（门禁仍要看它，账本单列）。
prop_known_gap() { # $1 缺口 ID, $2 反例描述
	case " ${PROP_GAPS:-} " in *" $1 "*) return 0 ;; esac
	PROP_GAPS="${PROP_GAPS:-} $1"
	printf 'PROP-KNOWN-GAP %s seed=%s input=%s\n' "$1" "$PROP_SEED" "$2"
}

prop_rng_next() { # 把下一个伪随机数写进 PROP_NEXT（0..2147483646）
	PROP_RNG_STATE=$(( (PROP_RNG_STATE * 1103515245 + 12345) & 0x7fffffff ))
	PROP_NEXT=$PROP_RNG_STATE
}

prop_rand() { # prop_rand N -> 结果写进 PROP_RAND（0..N-1）。必须在当前 shell 直接调用，别包进 $( )
	if [ "${1:-0}" -gt 0 ] 2>/dev/null; then
		prop_rng_next
		PROP_RAND=$(( PROP_NEXT % $1 ))
	else
		PROP_RAND=0
	fi
}

prop_pick() { # prop_pick a b c -> 结果写进 PROP_PICK。同样别包进 $( )
	prop_rand "$#"
	shift "$PROP_RAND"
	PROP_PICK="$1"
}

prop_case() {
	PROP_CUR_CASES=$((PROP_CUR_CASES + 1))
	PROP_TOTAL_CASES=$((PROP_TOTAL_CASES + 1))
}

prop_fail() { # $1 = 反例描述
	PROP_CUR_FAILS=$((PROP_CUR_FAILS + 1))
	if [ -z "$PROP_CUR_FIRST" ]; then PROP_CUR_FIRST="$1"; fi
}

prop_eq() { # $1 expected, $2 actual, $3 input
	prop_case
	[ "$1" = "$2" ] || prop_fail "$3 (expected=[$1] actual=[$2])"
}

prop_ne() { # $1 不应等于的值, $2 actual, $3 input
	prop_case
	[ "$1" != "$2" ] || prop_fail "$3 (should differ from [$1])"
}

prop_true() { # $1 = 0 表示真, $2 input
	prop_case
	[ "$1" = "0" ] || prop_fail "$2"
}

prop_end() {
	PROP_COUNT=$((PROP_COUNT + 1))
	if [ "$PROP_CUR_FAILS" -eq 0 ] && [ "$PROP_CUR_CASES" -gt 0 ]; then
		PROP_OK_COUNT=$((PROP_OK_COUNT + 1))
		PROP_TOTAL_PASS=$((PROP_TOTAL_PASS + PROP_CUR_CASES))
		printf 'PROP-OK   %s cases=%s t=%ss  %s\n' "$PROP_CUR" "$PROP_CUR_CASES" "$((SECONDS - PROP_T0))" "$PROP_CUR_DESC"
	else
		if [ "$PROP_CUR_CASES" -le 0 ]; then prop_fail "没有任何用例执行"; fi
		PROP_TOTAL_FAIL=$((PROP_TOTAL_FAIL + PROP_CUR_FAILS))
		PROP_TOTAL_PASS=$((PROP_TOTAL_PASS + PROP_CUR_CASES - PROP_CUR_FAILS))
		printf 'PROP-FAIL %s seed=%s t=%ss input=%s\n' "$PROP_CUR" "$PROP_SEED" "$((SECONDS - PROP_T0))" "$PROP_CUR_FIRST"
	fi
	PROP_CUR=""
}

prop_summary() {
	printf '== 属性测试汇总: prop=%s ok=%s cases=%s pass=%s fail=%s seed=%s ==\n' \
		"$PROP_COUNT" "$PROP_OK_COUNT" "$PROP_TOTAL_CASES" "$PROP_TOTAL_PASS" "$PROP_TOTAL_FAIL" "$PROP_SEED"
	[ "$PROP_COUNT" -gt 0 ] && [ "$PROP_TOTAL_FAIL" -eq 0 ]
}
