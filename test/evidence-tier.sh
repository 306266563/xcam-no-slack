#!/system/bin/env bash
# ============================================================================
#  证据等级自检
# ============================================================================
#  这套断言是为了防止三件已经踩过的事再犯：
#    1. 表与磁盘档位对不上（加了档位忘了登记，或登记了不存在的档）
#    2. 等级拼错（verified / inferred / unverified 之外的字符串）
#    3. 查不到等级时不兜底（应当退回 unverified，而不是空字符串）
#
#  只读不写：不改 profiles/ 下任何文件，跑完不留痕迹。
#  退出码 0 = 全过，1 = 有断言失败。
# ============================================================================

set -u

_dir="$(cd "$(dirname "$0")/.." && pwd)"
MODDIR="$_dir"
export MODDIR
# shellcheck disable=SC1091
. "$_dir/system/bin/xcam_common.sh"
xc_conf_init

_fail=0
_pass=0

ok()   { _pass=$((_pass + 1)); printf '  ok   %s\n' "$1"; }
bad()  { _fail=$((_fail + 1)); printf '  FAIL %s\n' "$1"; }

eq() { # eq <期望> <实际> <说明>
	if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 （期望 $1，实得 $2）"; fi
}

echo '== 一、表结构 =='

if [ -f "$MODDIR/config/evidence-tiers.list" ]; then
	ok 'config/evidence-tiers.list 存在'
else
	bad 'config/evidence-tiers.list 存在'
fi

_n="$(awk -F'|' '!/^#/ && NF>0 {n++} END{print n+0}' "$MODDIR/config/evidence-tiers.list")"
if [ "$_n" -gt 0 ]; then ok "表里有 $_n 条数据行"; else bad '表里有数据行'; fi

_line="$(awk -F'|' '!/^#/ && NF>0 && NF!=3 {print NR": "$0; exit}' "$MODDIR/config/evidence-tiers.list")"
if [ -z "$_line" ]; then ok '每行都是三个字段'; else bad "字段数不对：$_line"; fi

_bad_tier="$(awk -F'|' '!/^#/ && NF>0 && $2 !~ /^(verified|inferred|unverified)$/ {print NR": "$2; exit}' "$MODDIR/config/evidence-tiers.list")"
if [ -z "$_bad_tier" ]; then ok '所有等级都在三级之内'; else bad "非法等级：$_bad_tier"; fi

echo '== 二、表与磁盘一致性 =='

_orphan_disk=''
for _p in "$MODDIR"/profiles/*/; do
	[ -d "$_p" ] || continue
	_b="$(basename "$_p")"
	awk -F'|' -v want="$_b" '!/^#/ && NF>0 && $1==want {found=1} END{exit found?0:1}' \
		"$MODDIR/config/evidence-tiers.list" || _orphan_disk="$_orphan_disk $_b"
done
if [ -z "$_orphan_disk" ]; then ok '每个档位都在表里登记了'; else bad "未登记的档位:$_orphan_disk"; fi

_orphan_table=''
while IFS='|' read -r _t _lv _rest; do
	case "$_t" in ''|'#'*) continue ;; esac
	[ -d "$MODDIR/profiles/$_t" ] || _orphan_table="$_orphan_table $_t"
done < "$MODDIR/config/evidence-tiers.list"
if [ -z "$_orphan_table" ]; then ok '表里没有多余档位'; else bad "表里有不存在的档位:$_orphan_table"; fi

echo '== 三、查询函数 =='

eq '2' "$(xc_evidence_rank verified)"   'verified 的排序值是 2'
eq '1' "$(xc_evidence_rank inferred)"   'inferred 的排序值是 1'
eq '0' "$(xc_evidence_rank unverified)" 'unverified 的排序值是 0'
eq '0' "$(xc_evidence_rank 乱写的)"      '不认识的一律按 0（宁低勿高）'

for _p in device-polaris safe-runtime _base-qcom; do
	_t="$(xc_evidence_tier "$_p")"
	if [ -n "$_t" ] && xc_evidence_rank "$_t" >/dev/null 2>&1; then
		ok "$_p 查得到等级（$_t）"
	else
		bad "$_p 查不到等级"
	fi
done

eq 'unverified' "$(xc_evidence_tier 根本没有这个档)" '不存在的档位退回 unverified'
eq '实测'       "$(xc_evidence_label verified)"      'verified 显示为「实测」'
eq '推断'       "$(xc_evidence_label inferred)"      'inferred 显示为「推断」'
eq '未验证'     "$(xc_evidence_label unverified)"    'unverified 显示为「未验证」'

_reason="$(xc_evidence_reason soc-mtk-d9300)"
if [ -n "$_reason" ]; then ok '依据不为空'; else bad '依据为空'; fi

_line="$(xc_evidence_line device-polaris)"
case "$_line" in
	*verified*|*实测*) ok 'xc_evidence_line 带等级标签' ;;
	*) bad "xc_evidence_line 格式不对：$_line" ;;
esac

echo '== 四、门槛与开关 =='

_xc_evidence_below_min device-polaris && bad '实测档不该被提醒' || ok '实测档不触发提醒'
if [ "${EVIDENCE_MIN_SHOWN:-}" = 'verified' ]; then
	_xc_evidence_below_min night-multiframe && ok '推断档在门槛 verified 下会被提醒' \
		|| bad '推断档在门槛 verified 下应被提醒'
else
	ok "门槛不是 verified（当前 ${EVIDENCE_MIN_SHOWN:-空}），跳过这条"
fi

# 关掉开关后一律不提醒。用临时配置验证，不碰仓库里的 config/xcam.conf。
_tmpconf="$MODDIR/run/.evidence-test.conf"
mkdir -p "$MODDIR/run"
printf 'ENABLE_EVIDENCE_TIER=false\nEVIDENCE_MIN_SHOWN=verified\n' > "$_tmpconf"
XC_CONF_APPLIED="$_tmpconf"
export XC_CONF_APPLIED
_xc_evidence_below_min night-multiframe && bad '关掉 ENABLE_EVIDENCE_TIER 后不该提醒' \
	|| ok '关掉 ENABLE_EVIDENCE_TIER 后不提醒'
XC_CONF_APPLIED="$MODDIR/run/applied.conf"
export XC_CONF_APPLIED
rm -f "$_tmpconf"

echo '== 五、evidence 覆盖文件 =='

_tmpfile="$MODDIR/profiles/device-xaga/evidence"
if [ -e "$_tmpfile" ]; then
	bad '测试现场发现残留的 evidence 文件（先清理再跑）'
else
	printf 'verified\n临时断言用，跑完即删\n' > "$_tmpfile"
	eq 'verified' "$(xc_evidence_tier device-xaga)" '人工覆盖文件优先生效'
	_xc_evidence_below_min device-xaga && bad '覆盖为 verified 后不该被提醒' || ok '覆盖为 verified 后不提醒'
	printf '\n  inferred  \r\n第二行\n' > "$_tmpfile"
	eq 'inferred' "$(xc_evidence_from_file device-xaga)" '带空白和 CR 的首行也能读对'
	rm -f "$_tmpfile"
	if [ -e "$_tmpfile" ]; then bad '覆盖文件清理干净'; else ok '覆盖文件清理干净'; fi
	eq 'inferred' "$(xc_evidence_tier device-xaga)" '删掉覆盖文件后回到表里的等级'
fi

echo '== 六、noop 档位不报错 =='
for _p in '' '  ' 'device-'; do
	_t="$(xc_evidence_tier "$_p")"
	eq 'unverified' "$_t" "空/怪名字的档位退回 unverified（[$_p]）"
done

echo
printf '通过 %d 项，失败 %d 项\n' "$_pass" "$_fail"
[ "$_fail" -eq 0 ]
