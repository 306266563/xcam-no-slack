#!/usr/bin/env bash
# prop-invariants.sh —— xcam-camera shell 核心层的「隐式不变量」探针
#
# 用法：bash test/invariants/prop-invariants.sh | tee project-docs/invariant-audit-evidence.txt
#
# 输出三类行：
#   INV-HOLDS <ID> :: <陈述> [cases=N]     在探针覆盖的输入域内成立（穷举/随机/定向）
#   INV-COUNTEREXAMPLE <ID> :: <陈述> :: <反例>   找到反例（就是 bug 或边界）
#   INV-NOTE <ID> :: ...                    不计入结论的观察
# 结尾打印 SUMMARY。本脚本只读产品代码，所有写操作都落在临时 MODDIR 里。
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="${TMPDIR:-/tmp}/xcam-inv-$$"
rm -rf "$WORK"; mkdir -p "$WORK/mod/run" "$WORK/mod/config" "$WORK/mod/profiles" "$WORK/t"
export MODDIR="$WORK/mod"
T_BP=""; T_HW=""; T_SM=""; T_SN=""; T_BRAND=""; T_MANU=""; T_DEV=""
getprop() {
	case "$1" in
		ro.board.platform) printf '%s' "$T_BP" ;;
		ro.hardware) printf '%s' "$T_HW" ;;
		ro.soc.manufacturer) printf '%s' "$T_SM" ;;
		ro.soc.model) printf '%s' "$T_SN" ;;
		ro.product.brand) printf '%s' "$T_BRAND" ;;
		ro.product.manufacturer) printf '%s' "$T_MANU" ;;
		ro.product.device) printf '%s' "$T_DEV" ;;
		ro.product.marketname) printf '%s' "${T_MKT:-}" ;;
		*) printf '' ;;
	esac
}
. "$ROOT/system/bin/xcam_common.sh"
xc_conf_init
RANDOM=20261227
okc=0; badc=0
hold() { okc=$((okc + 1)); printf 'INV-HOLDS %s :: %s\n' "$1" "$2"; }
cex()  { badc=$((badc + 1)); printf 'INV-COUNTEREXAMPLE %s :: %s\n' "$1" "$2"; }
note() { printf 'INV-NOTE %s :: %s\n' "$1" "$2"; }
hr() { printf -- '-- %s\n' "$1"; }

# ---------------------------------------------------------------------------
hr "A. xc_cam_tuple_parse"
# INV-P01: 接受 => 两字段非空 / 不等 / VER!=未知 / 字符白名单严格
ALPH=(a b c 0 1 . _ - '|' ' ' X '?' '/' $'\t' '未' '知')
p01_bad=0; p01_acc=0; p01_n=0
for i in $(seq 1 600); do
	len=$((RANDOM % 16)); s=""
	for ((j = 0; j < len; j++)); do s+="${ALPH[$((RANDOM % ${#ALPH[@]}))]}"; done
	xc_cam_tuple_parse "$s" >"$WORK/t/o" 2>/dev/null; rc=$?
	p01_n=$((p01_n + 1))
	if [ "$rc" -eq 0 ]; then
		p01_acc=$((p01_acc + 1))
		_p="$XC_CAM_PKG"; _v="$XC_CAM_VER"
		if [ -z "$_p" ] || [ -z "$_v" ] || [ "$_p" = "$_v" ] || [ "$_v" = "未知" ]; then p01_bad=$((p01_bad + 1)); note P01 "空/相等/未知 accepted: [$s]"; fi
		case "$_p" in *[!0-9A-Za-z._]*) p01_bad=$((p01_bad + 1)); note P01 "pkg dirty [$s] -> [$_p]";; esac
		case "$_v" in *[!0-9A-Za-z._-]*) p01_bad=$((p01_bad + 1)); note P01 "ver dirty [$s] -> [$_v]";; esac
	fi
	[ -s "$WORK/t/o" ] && { p01_bad=$((p01_bad + 1)); note P01 "stdout nonempty [$s]"; }
done
# structured valid-ish tuples
PKC=(a b c 0 1 . _); VEC=(a b c 0 1 . _ -)
for i in $(seq 1 300); do
	pl=$((RANDOM % 8 + 1)); vl=$((RANDOM % 6 + 1)); p=""; v=""
	for ((j = 0; j < pl; j++)); do p+="${PKC[$((RANDOM % ${#PKC[@]}))]}"; done
	for ((j = 0; j < vl; j++)); do v+="${VEC[$((RANDOM % ${#VEC[@]}))]}"; done
	s="$p|$v|$((RANDOM % 9000))"
	xc_cam_tuple_parse "$s" >"$WORK/t/o" 2>/dev/null; rc=$?
	p01_n=$((p01_n + 1))
	if [ "$rc" -eq 0 ]; then p01_acc=$((p01_acc + 1)); [ "$XC_CAM_PKG" = "$p" ] && [ "$XC_CAM_VER" = "$v" ] || { p01_bad=$((p01_bad + 1)); note P01 "roundtrip mismatch [$s] -> [$XC_CAM_PKG|$XC_CAM_VER]"; }; fi
done
if [ "$p01_bad" -eq 0 ]; then hold P01 "tuple_parse 接受 => 两字段非空/互异/VER≠未知/字符在白名单，stdout 恒空（cases=$p01_n accepted=$p01_acc）"; else cex P01 "tuple_parse 输出不变量被破坏（$p01_bad 处）"; fi

# INV-P02: 只认前两段，第三段及 \r 不影响结果
p02_bad=0; p02_n=0
for i in $(seq 1 200); do
	pl=$((RANDOM % 6 + 1)); vl=$((RANDOM % 5 + 2)); p=""; v=""
	for ((j = 0; j < pl; j++)); do p+="${PKC[$((RANDOM % ${#PKC[@]}))]}"; done
	for ((j = 0; j < vl; j++)); do v+="${VEC[$((RANDOM % ${#VEC[@]}))]}"; done
	xc_cam_tuple_parse "$p|$v|" >/dev/null; ra=$?; pa="$XC_CAM_PKG"; va="$XC_CAM_VER"
	tail3=""; tl=$((RANDOM % 5)); for ((j = 0; j < tl; j++)); do tail3+="${ALPH[$((RANDOM % ${#ALPH[@]}))]}"; done
	xc_cam_tuple_parse "$p|$v|$tail3"$'\r' >/dev/null; rb=$?
	p02_n=$((p02_n + 1))
	[ "$ra" = "$rb" ] && [ "$pa" = "$XC_CAM_PKG" ] && [ "$va" = "$XC_CAM_VER" ] || p02_bad=$((p02_bad + 1))
done
[ "$p02_bad" -eq 0 ] && hold P02 "tuple_parse 结果只依赖前两段（第三字段任意 + CR 不影响；cases=$p02_n）" || cex P02 "第三段/CR 改变了解析结果（$p02_bad/$p02_n）"

# INV-P03: 被接受的「包名」应是良构 Android 包名（点分段、段非空）
p03=""
for s in "...|1|1" "..|1|1" ".|1|1" ".a|1|1" "a.|1|1" "a..b|1|1" "..a|1|1" "com.miui.camera|1|1"; do
	xc_cam_tuple_parse "$s" >/dev/null 2>&1 && { case "$s" in "com.miui.camera|1|1") : ;; *) p03="$p03 [$s->pkg=$XC_CAM_PKG]";; esac; }
done
[ -n "$p03" ] && cex P03 "tuple_parse 接受非良构包名（点号段可空 / 以点开头结尾）:$p03" || hold P03 "被接受的 pkg 是良构包名"

# ---------------------------------------------------------------------------
hr "B. xc_cam_field_value"
# INV-P04: 输出不含 POSIX 空白
FALPH=(a 1 . _ - = : ' ' $'\t' X 'v' 'e' 'r' 's' 'i' 'o' 'n' 'N' 'a' 'm' 'e')
p04_bad=0; p04_n=0
for i in $(seq 1 400); do
	len=$((RANDOM % 24)); s=""
	for ((j = 0; j < len; j++)); do s+="${FALPH[$((RANDOM % ${#FALPH[@]}))]}"; done
	out="$(xc_cam_field_value "$s" versionName)"
	p04_n=$((p04_n + 1))
	case "$out" in *[[:space:]]*) p04_bad=$((p04_bad + 1)); note P04 "whitespace in output for [$s] -> [$out]";; esac
done
[ "$p04_bad" -eq 0 ] && hold P04 "xc_cam_field_value 输出永不含空白（cases=$p04_n）" || cex P04 "输出含空白（$p04_bad）"

# INV-P05: 行内没有 key 时输出空
p05=""
for s in 'package:com.miui.camera versionName=1.0' 'versionCode=5' 'package:com.miui.camera' '  foo : bar baz'; do :; done
for pair in 'package:com.miui.camera versionName=1.0|versionCode' 'versionCode=5|versionName' 'package:com.miui.camera|versionName' 'foo : bar baz|versionName'; do
	line="${pair%%|*}"; key="${pair#*|}"
	out="$(xc_cam_field_value "$line" "$key")"
	[ -n "$out" ] && p05="$p05 [key=$key missing in [$line] -> [$out]]"
done
[ -n "$p05" ] && cex P05 "缺 key 时返回值非空:$p05" || hold P05 "xc_cam_field_value 缺 key => 输出空"

# INV-P06: 幂等 f(f(x))=f(x)
a="$(xc_cam_field_value 'versionName=versionName=1' versionName)"; b="$(xc_cam_field_value "$a" versionName)"
[ "$a" = "$b" ] && hold P06 "xc_cam_field_value 幂等" || cex P06 "xc_cam_field_value 不幂等: f(x)=[$a] f(f(x))=[$b]  (x='versionName=versionName=1')"

# ---------------------------------------------------------------------------
hr "C. xc_cam_pkg_fields / xc_cam_pkg_version（stub dumpsys/cmd/pm）"
F_VN=""; F_VC=""
dumpsys() { printf 'Packages:\n    versionName=%s\n    versionCode=%s\n' "$F_VN" "$F_VC"; }
cmd() { return 1; }
pm() { return 1; }
# INV-P07: vn 白名单 + <=64；vc 纯数字 <=64
p07_bad=0; p07_n=0
CALPH=(a Z 0 9 . _ - '!' ' ' '/' '#' '&' '中' $'\t' '=' ':')
for i in $(seq 1 150); do
	l1=$((RANDOM % 120)); s=""
	for ((j = 0; j < l1; j++)); do s+="${CALPH[$((RANDOM % ${#CALPH[@]}))]}"; done
	F_VN="$s"; F_VC="${s//[^0-9]/}"
	xc_cam_pkg_fields com.miui.camera >/dev/null 2>&1
	p07_n=$((p07_n + 1))
	case "$_xcpf_vn" in *[!0-9A-Za-z._-]*) p07_bad=$((p07_bad + 1)); note P07 "vn dirty";; esac
	[ "${#_xcpf_vn}" -le 64 ] || p07_bad=$((p07_bad + 1))
	case "$_xcpf_vc" in *[!0-9]*) p07_bad=$((p07_bad + 1));; esac
	[ "${#_xcpf_vc}" -le 64 ] || p07_bad=$((p07_bad + 1))
done
F_VN="1.0.7.0"; F_VC="10700"; xc_cam_pkg_fields com.miui.camera >/dev/null 2>&1
[ "$_xcpf_vn" = "1.0.7.0" ] && [ "$_xcpf_vc" = "10700" ] || { p07_bad=$((p07_bad + 1)); note P07 "normal case broken vn=$_xcpf_vn vc=$_xcpf_vc"; }
[ "$p07_bad" -eq 0 ] && hold P07 "cam_pkg_fields: vn⊆[0-9A-Za-z._-]{0,64}、vc⊆[0-9]{0,64}、正常值原样保留（cases=$p07_n+1）" || cex P07 "cam_pkg_fields 白名单/截断被破坏（$p07_bad）"

# INV-P08: 占位值过滤（N/A, None...）
p08=""
for v in "N/A" "n/a" "null" "NULL" "unknown" "UNKNOWN" "未知" "None" "none"; do
	F_VN="$v"; F_VC="100"; xc_cam_pkg_fields com.miui.camera >/dev/null 2>&1
	[ -n "$_xcpf_vn" ] && p08="$p08 [$v->$_xcpf_vn]"
done
[ -n "$p08" ] && cex P08 "cam_pkg_fields 占位值未被滤掉:$p08" || hold P08 "占位值全部滤掉"

# INV-P09: xc_cam_pkg_version 的输出总在 xc_cam_tuple_parse 的接受语言里
xc_cam_pkg_fields() { _xcpf_vn=""; _xcpf_vc=""; }
xc_pkg_exists() { [ "$1" = "com.miui.camera" ]; }
p09_out="$(xc_cam_pkg_version)"
xc_cam_tuple_parse "$p09_out" >/dev/null 2>&1; p09_rc=$?
[ "$p09_rc" -eq 0 ] && hold P09 "xc_cam_pkg_version 输出必被 tuple_parse 接受" || cex P09 "仅确认安装的包: xc_cam_pkg_version 输出 [$p09_out] 但 tuple_parse rc=$p09_rc（缓存写入分支因此永不命中）"

# ---------------------------------------------------------------------------
hr "D. xc_platform / xc_soc_series / xc_device_tier / xc_oem"
# INV-C01/C02/C03: 值域
p=0; n=0; dnot=0
PLALPH=(a s m q c o n k x y u e t d i 0 1 5 -)
for i in $(seq 1 300); do
	len=$((RANDOM % 10)); s=""; for ((j = 0; j < len; j++)); do s+="${PLALPH[$((RANDOM % ${#PLALPH[@]}))]}"; done
	T_BP="$s"; T_HW=""; T_SM=""; T_SN=""
	r1="$(xc_platform)"; r2="$(xc_device_tier)"; r3="$(xc_oem)"; n=$((n + 1))
	case "$r1" in qcom|mtk|exynos|unknown) ;; *) p=$((p + 1));; esac
	case "$r2" in flagship|midrange|unknown) ;; *) dnot=$((dnot + 1));; esac
	case "$r3" in xiaomi|other) ;; *) p=$((p + 1));; esac
done
[ "$p" -eq 0 ] && hold C01 "xc_platform ∈ {qcom,mtk,exynos,unknown}；xc_oem ∈ {xiaomi,other}（random cases=$n）" || cex C01 "值域越界（$p）"
[ "$dnot" -eq 0 ] && hold C03 "xc_device_tier ∈ {flagship,midrange,unknown}（random cases=$n）" || cex C03 "tier 越界（$dnot）"

# INV-C04: 有限字面表的每个 exact 映射
SER="sdm845=qcom-845 sdm845p=qcom-845 sda845=qcom-845 msm8998=qcom-835 msm8998p=qcom-835 msm8996=qcom-820 msm8996pro=qcom-820 sm8950=qcom-8elite-gen6 glyph=qcom-8elite-gen6 sm8850=qcom-8elite-gen5 sm8850p=qcom-8elite-gen5 sm8850_ac=qcom-8elite-gen5 canoe=qcom-8elite-gen5 kaanapali=qcom-8elite-gen5 sm8750=qcom-8elite sm8750p=qcom-8elite sun=qcom-8elite sm8650=qcom-8gen3 sm8650p=qcom-8gen3 pineapple=qcom-8gen3 sm8550=qcom-8gen2 sm8550p=qcom-8gen2 kalama=qcom-8gen2 sm8475=qcom-8gen1 cape=qcom-8gen1 sm8450=qcom-8gen1 taro=qcom-8gen1 waipio=qcom-8gen1 sm8350=qcom-888 sm8350p=qcom-888 lahaina=qcom-888 sm8250=qcom-870 sm8250_ac=qcom-870 sm8250ab=qcom-870 kona=qcom-870 sm8150=qcom-855 sm8150p=qcom-855 sm7325=qcom-7series sm7350=qcom-7series mt6989=mtk-d9300 mt6985=mtk-d9200 mt6983=mtk-d9000 mt6895=mtk-d8xxx mt6893=mtk-d8xxx mt6877=mtk-d8xxx mt6789=mtk-d6xxx mt6833=mtk-d6xxx"
c04bad=0; c04n=0
for kv in $SER; do
	k="${kv%%=*}"; e="${kv#*=}"; T_BP="$k"; T_HW=""; T_SM=""; T_SN=""
	g="$(xc_soc_series)"; c04n=$((c04n + 1)); [ "$g" = "$e" ] || { c04bad=$((c04bad + 1)); printf '   hash mismatch %s -> got [%s] want [%s]\n' "$k" "$g" "$e"; }
done
for kv in sdm999=qcom-legacy msm123=qcom-legacy sm9999=qcom-unknown mt9999=mtk-unknown; do
	k="${kv%%=*}"; e="${kv#*=}"; T_BP="$k"; g="$(xc_soc_series)"; c04n=$((c04n + 1)); [ "$g" = "$e" ] || { c04bad=$((c04bad + 1)); printf '   prefix mismatch %s -> got [%s] want [%s]\n' "$k" "$g" "$e"; }
done
[ "$c04bad" -eq 0 ] && hold C04 "xc_soc_series: 46 个字面值 + 4 个前缀兜底逐个命中（cases=$c04n）" || cex C04 "soc_series 字面表有 $c04bad 处不符"

# INV-C05: soc_series 永不为空
T_BP=""; T_HW=""; T_SM=""; T_SN=""
g="$(xc_soc_series)"; [ -n "$g" ] && hold C05 "xc_soc_series 输出非空" || cex C05 "全部底层属性为空时 xc_soc_series 输出空串（调用方拿到空世代标签）"

# INV-C06: 平台前缀一致（qcom=>qcom-*, mtk=>mtk-*）
c06=""
for spec in "|qcom" "mediatek|" "|mediatek" "|kona" "|mt6989" "sm8550|" "mt6989|" "mt6877|" "|qcom, kona"; do
	T_BP="${spec%%|*}"; T_HW="${spec#*|}"; T_SM=""; T_SN=""
	pl="$(xc_platform)"; se="$(xc_soc_series)"
	case "$pl" in
		qcom) case "$se" in qcom-*) : ;; *) c06="$c06 [bp=$T_BP hw=$T_HW platform=$pl soc_series=$se]";; esac ;;
		mtk) case "$se" in mtk-*) : ;; *) c06="$c06 [bp=$T_BP hw=$T_HW platform=$pl soc_series=$se]";; esac ;;
	esac
done
[ -n "$c06" ] && cex C06 "platform 与 soc_series 不一致（platform 认出平台但系列不是同名带后缀的档）:$c06" || hold C06 "platform -> soc_series 前缀一致（9 组）"

# INV-C07: 大小写无关
c07=""
T_BP="SM8550"; T_HW=""; T_SM=""; T_SN=""; r="$(xc_platform)|$(xc_soc_series)|$(xc_device_tier)"
[ "$r" = "qcom|qcom-8gen2|flagship" ] || c07="$c07 [SM8550 -> $r (lowercase 期望 qcom|qcom-8gen2|flagship)]"
T_BP="MT6989"; T_HW=""; r="$(xc_platform)|$(xc_soc_series)|$(xc_device_tier)"
[ "$r" = "mtk|mtk-d9300|flagship" ] || c07="$c07 [MT6989 -> $r]"
T_BP="Exynos9820"; r="$(xc_platform)"
[ "$r" = "exynos" ] || c07="$c07 [Exynos9820 -> $r]"
T_BP=""; T_SM="MediaTek"; T_SN=""; T_HW="sm8550"; r="$(xc_platform)"
[ "$r" = "mtk" ] || c07="$c07 [ro.soc.manufacturer=MediaTek -> $r]"
T_SM=""; T_BP=""; T_HW=""; T_BRAND="XIAOMI"; T_MANU=""; r="$(xc_oem)"; [ "$r" = "xiaomi" ] || c07="$c07 [brand=XIAOMI -> $r]"
T_BRAND="POCO"; T_MANU=""; r="$(xc_oem)"; [ "$r" = "xiaomi" ] || c07="$c07 [brand=POCO -> $r]"
[ -n "$c07" ] && cex C07 "大写/混合大小写的平台/品牌串掉进兜底（大小写敏感）:$c07" || hold C07 "平台/品牌判定大小写无关"

# INV-C08: soc_series 认出世代 => tier 不是 unknown
c08=""
for k in kalama pineapple sun taro waipio lahaina kona canoe glyph sm8850 sm8650 mt6895 sdm845; do
	T_BP="$k"; T_HW=""; T_SM=""; T_SN=""
	se="$(xc_soc_series)"; tr="$(xc_device_tier)"
	if [ "$tr" = "unknown" ]; then c08="$c08 [$k series=$se tier=unknown]"; fi
done
[ -n "$c08" ] && cex C08 "xc_soc_series 已识别的平台，xc_device_tier 仍是 unknown（两套判定表不同步）:$c08" || hold C08 "soc_series 与 device_tier 同步"

# ---------------------------------------------------------------------------
hr "E. thermal（xc_patch_thermal / xc_thermal_plan）"
TT="$WORK/t/th"; mkdir -p "$TT"
mk_thermal() { printf '[SS]\nset_point 52000 54000 56000\nset_point_clr 50000\n' > "$1"; }
mk_thermal "$TT/a.conf"; cp "$TT/a.conf" "$TT/a.orig"
xc_patch_thermal "$TT/a.conf" 2000 55000 >/dev/null; r1=$?
cp "$TT/a.conf" "$TT/a.after1"
xc_patch_thermal "$TT/a.conf" 2000 55000 >/dev/null; r2=$?
cp "$TT/a.conf" "$TT/a.after2"
# W01 幂等
if cmp -s "$TT/a.after1" "$TT/a.after2"; then hold W01 "xc_patch_thermal 同参重复调用不再改（幂等）"; else
	c1="$(sed -n '3p' "$TT/a.after1")"; c2="$(sed -n '3p' "$TT/a.after2")"
	cex W01 "xc_patch_thermal 不幂等：同档 (+2000,cap=55000) 连调两次 rc=$r1/$r2，set_point_clr [$c1] -> [$c2]"
fi
# W02 往返
mk_thermal "$TT/b.conf"; xc_patch_thermal "$TT/b.conf" 2000 55000 >/dev/null
cp "$TT/b.conf" "$TT/b.orig"
xc_patch_thermal "$TT/b.conf" -2000 55000 >/dev/null
if cmp -s "$TT/b.conf" "$TT/b.orig"; then hold W02 "xc_patch_thermal 正负增量互逆"; else cex W02 "xc_patch_thermal 声称严格逆运算被破坏：+2000 后再 -2000，文件变成 [$(tr '\n' ';' < "$TT/b.conf")]（+2000 之后是 [$(tr '\n' ';' < "$TT/b.orig")]）"; fi
# W04 返回码 + 清理
w04=""
for spec in "abc|55000" "2000|abc" "-|55000" "0|55000" "2000|0"; do
	d="${spec%%|*}"; c="${spec#*|}"; mk_thermal "$TT/c.conf"
	xc_patch_thermal "$TT/c.conf" "$d" "$c" >/dev/null; rc=$?
	case "$spec" in "2000|0") [ "$rc" -eq 3 ] || w04="$w04 [d=$d cap=$c rc=$rc want 3]";; *) [ "$rc" -eq 3 ] || [ "$rc" -eq 1 ] || w04="$w04 [d=$d cap=$c rc=$rc]"; [ "$rc" -eq 1 ] || w04="$w04 [d=$d cap=$c rc=$rc want 1]";; esac
	[ -e "$TT/c.conf.xcamtmp" ] && w04="$w04 [tmp left after rc=$rc]"
done
[ -z "$w04" ] && hold W04 "xc_patch_thermal 参数非法 rc=1 / 无需改动 rc=3 / 每次调用后无 .xcamtmp 残留" || cex W04 "xc_patch_thermal 返回码/清理不符:$w04"
# W03 单调与上限（手工边界用例）
mk_thermal "$TT/d.conf"; cp "$TT/d.conf" "$TT/d.before"
xc_patch_thermal "$TT/d.conf" 3000 55000 >/dev/null; w03=""
awk 'NR==FNR{a[FNR]=$0; next} { b[FNR]=$0 } END { for (i in a) if (a[i]!=b[i]) print i": "a[i]" -> "b[i] }' "$TT/d.before" "$TT/d.conf" > "$TT/d.diff"
cat "$TT/d.diff" | while IFS= read -r ln; do printf '   thermal change: %s\n' "$ln"; done
# 期望：52000->55000? 不: +3000<=55000 -> 55000; 54000+3000=57000>55000 不变; 56000 不变; 50000->53000
exp="$(printf '[SS]\nset_point 55000 54000 56000\nset_point_clr 53000')"
[ "$(cat "$TT/d.conf")" = "$exp" ] && hold W03 "xc_patch_thermal 正增量：只改 v+d<=cap 的格子且结果<=cap，其余行逐字不变（边界 fixture）" || cex W03 "xc_patch_thermal 结果不符预期边界: $(tr '\n' ';' < "$TT/d.conf")"
# W05 plan 交换律
LED="$MODDIR/run/thermal.applied"
rm -f "$LED"; xc_thermal_plan /x/f 4000 55000; xc_thermal_plan /x/f 4000 60000; A="$(cat "$LED" 2>/dev/null)"
rm -f "$LED"; xc_thermal_plan /x/f 4000 60000; xc_thermal_plan /x/f 4000 55000; B="$(cat "$LED" 2>/dev/null)"
[ "$A" = "$B" ] && hold W05 "xc_thermal_plan 交换律" || cex W05 "xc_thermal_plan 不满足交换律（同量不同上限时顺序敏感）: 先55000后60000 => [$A] ; 反序 => [$B]"
# W06 idempotent + max
rm -f "$LED"; xc_thermal_plan /x/f 4000 55000; xc_thermal_plan /x/f 4000 55000; C="$(cat "$LED")"; [ "$C" = "/x/f|4000|55000" ] && hold W06 "xc_thermal_plan 幂等且同文件取最大" || cex W06 "plan 幂等/取最大失败: [$C]"
rm -f "$LED"; xc_thermal_plan /x/f 2000 55000; xc_thermal_plan /x/f 4000 60000; D="$(cat "$LED")"
rm -f "$LED"; xc_thermal_plan /x/f 4000 60000; xc_thermal_plan /x/f 2000 55000; E="$(cat "$LED")"
[ "$D" = "$E" ] && [ "$D" = "/x/f|4000|60000" ] && hold W06b "xc_thermal_plan 不同量时取大（与顺序无关）" || cex W06b "plan 取大失效: [$D] vs [$E]"
# W07 invalid
rm -f "$LED"; xc_thermal_plan /x/f abc 55000 >/dev/null 2>&1; rc=$?; [ "$rc" -ne 0 ] && [ ! -e "$LED" ] && hold W07 "xc_thermal_plan 拒非数字且不建账本" || cex W07 "plan 非法输入处理不符 rc=$rc ledger=$(ls "$LED" 2>/dev/null)"

# ---------------------------------------------------------------------------
hr "F. xc_patch_override / xc_verify_patch / xc_conf_set"
OV="$WORK/t/ov"; mkdir -p "$OV/o1" "$OV/o2" "$OV/o3" "$OV/o4"
printf 'vendorXcamera.log=1\nother=2\n' > "$OV/o1/camxoverridesettings.txt"
xc_patch_override "$OV/o1" "*.txt" "vendor.camera.log" "3" >/dev/null 2>&1; rc=$?
if grep -q '^vendorXcamera.log=1$' "$OV/o1/camxoverridesettings.txt"; then hold W08 "xc_patch_override 键名按字面匹配，不误伤其它键"; else cex W08 "xc_patch_override 把键名当 ERE：key=vendor.camera.log 改写了 vendorXcamera.log => $(tr '\n' ';' < "$OV/o1/camxoverridesettings.txt")"; fi
printf 'overrideLogLevels=1\n' > "$OV/o2/camxoverridesettings.txt"
xc_patch_override "$OV/o2" "*.txt" "overrideLogLevels" "a&b" >/dev/null 2>&1
got="$(cat "$OV/o2/camxoverridesettings.txt")"; [ "$got" = "overrideLogLevels=a&b" ] && hold W09a "override key=value 分支 value 原样写入" || cex W09 "override 的 value 含 & 被 sed 展开：want [overrideLogLevels=a&b] got [$got]"
printf '<settings>\n<Setting name="someKey" value="1"/>\n</settings>\n' > "$OV/o3/some.xml"
xc_patch_override "$OV/o3" "*.xml" "someKey" "a&b" >/dev/null 2>&1
got="$(sed -n '2p' "$OV/o3/some.xml")"; [ "$got" = '<Setting name="someKey" value="a&b"/>' ] && hold W09b "override XML 分支 value 原样写入" || cex W09b "override XML 分支 value 含 & 被 sed 展开: [$got]"
printf 'overrideLogLevels=1\n' > "$OV/o4/camxoverridesettings.txt"
xc_patch_override "$OV/o4" "*.txt" "overrideLogLevels" "7" >/dev/null 2>&1; cp "$OV/o4/camxoverridesettings.txt" "$OV/o4/snap"
xc_patch_override "$OV/o4" "*.txt" "overrideLogLevels" "7" >/dev/null 2>&1; r2=$?
if cmp -s "$OV/o4/camxoverridesettings.txt" "$OV/o4/snap" && [ "$r2" -ne 0 ]; then hold W10 "xc_patch_override 同值重复调用不改文件（第二次 rc=$r2 XC_PATCH_RESULT=$XC_PATCH_RESULT）"; else cex W10 "override 不幂等 rc=$r2"; fi
ls "$OV/o4" | grep -q '\.tmp' && cex W10b "override 残留 tmp 文件"

vv="$WORK/t/v.txt"; printf 'a\n' > "$vv"; bf="$(xc_stat_sig "$vv")"; printf 'a\nb\nc\nd\n' > "$vv"
xc_verify_patch "$vv" "$bf" >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && hold W11 "xc_verify_patch: 行数增长会失败" || cex W11 "xc_verify_patch 对行数由 1 涨到 4 只 warn 仍返回 rc=0（before=$bf after=$(xc_stat_sig "$vv")），调用方因此认为补丁自检通过"
: > "$vv"; xc_verify_patch "$vv" "$bf" >/dev/null 2>&1; [ $? -ne 0 ] && hold W11b "xc_verify_patch: 文件被写空 => 非0" || cex W11b "verify_patch 空文件未检出"

XC_CONF_APPLIED="$WORK/t/applied.conf"; XC_CONF_DEFAULT="$WORK/t/xcam.conf"; : > "$XC_CONF_DEFAULT"
printf 'ENABLE=true\nENABLE=false\n' > "$XC_CONF_APPLIED"
xc_conf_set ENABLE true; nl_=$(grep -c '^ENABLE=' "$XC_CONF_APPLIED")
[ "$nl_" -eq 1 ] && hold W12 "xc_conf_set 每键单行" || cex W12 "xc_conf_set 不去重：applied.conf 预存两行 ENABLE 时写后仍 $nl_ 行（值=$(xc_conf ENABLE)）"
w13=""
for t in 1 yes YES on ON true TRUE 0 no NO off OFF false FALSE; do
	: > "$XC_CONF_APPLIED"; printf 'T=%s\n' "$t" >> "$XC_CONF_APPLIED"; v="$(xc_conf T x)"
	case "$t" in 1|yes|YES|on|ON|true|TRUE) [ "$v" = true ] || w13="$w13 [$t->$v]";; *) [ "$v" = false ] || w13="$w13 [$t->$v]";; esac
done
[ -z "$w13" ] && hold W13 "xc_conf 布尔归一：14 个真/假字面量全部映射到 true/false（穷举）" || cex W13 "xc_conf 布尔归一漏:$w13"

# ---------------------------------------------------------------------------
hr "G. xc_patch_xml_floor"
X="$WORK/t/x"; mkdir -p "$X/x1" "$X/x2"
cat > "$X/x1/m.xml" <<'XML'
<settings>
<device name="devA">
<camera id="0">
<mergenumber>1</mergenumber>
<y_nr_level>2</y_nr_level>
</camera>
<camera id="1">
<mergenumber>2</mergenumber>
<y_nr_level>5</y_nr_level>
</camera>
</device>
<device name="devB">
<camera id="1">
<mergenumber>1</mergenumber>
</camera>
</device>
</settings>
XML
cp "$X/x1/m.xml" "$X/x1/orig"
xc_patch_xml_floor "$X/x1/m.xml" devA mergenumber 4 1 >/dev/null 2>&1; r1=$?
a1="$(sed -n '8p' "$X/x1/m.xml")"; a0="$(sed -n '4p' "$X/x1/m.xml")"; b1="$(sed -n '14p' "$X/x1/m.xml")"
if [ "$a1" = '<mergenumber>4</mergenumber>' ] && [ "$a0" = '<mergenumber>1</mergenumber>' ] && [ "$b1" = '<mergenumber>1</mergenumber>' ]; then hold W14 "xml_floor(devA,mergenumber,min=4,cam=1): 目标抬高/同机其它 cam 不动/其它 device 不动"; else cex W14 "xml_floor scope 不符: cam1=[$a1] cam0=[$a0] devB=[$b1]"; fi
cp "$X/x1/m.xml" "$X/x1/after1"; xc_patch_xml_floor "$X/x1/m.xml" devA mergenumber 4 1 >/dev/null 2>&1; r2=$?
if cmp -s "$X/x1/m.xml" "$X/x1/after1" && [ "$XC_PATCH_RESULT" = same ]; then hold W14b "xml_floor 幂等：第二次 XC_PATCH_RESULT=same、文件不动"; else cex W14b "xml_floor 第二次 结果=$XC_PATCH_RESULT rc=$r2"; fi
[ "$(wc -l < "$X/x1/m.xml")" = "$(wc -l < "$X/x1/orig")" ] && hold W14c "xml_floor 行数守恒" || cex W14c "xml_floor 行数变了"
# 非目标 device 逐行不变 & 目标文件中不相关行不变
awk 'NR==FNR{o[FNR]=$0;next}{ if(o[FNR]!=$0) print FNR}' "$X/x1/orig" "$X/x1/m.xml" | tr '\n' ' ' | sed 's/^/   changed lines: /'; echo
# all cameras
cp "$X/x1/orig" "$X/x2/m.xml"; xc_patch_xml_floor "$X/x2/m.xml" devA mergenumber 4 >/dev/null 2>&1
if [ "$(sed -n '4p' "$X/x2/m.xml")" = '<mergenumber>4</mergenumber>' ] && [ "$(sed -n '8p' "$X/x2/m.xml")" = '<mergenumber>4</mergenumber>' ] && [ "$(sed -n '14p' "$X/x2/m.xml")" = '<mergenumber>1</mergenumber>' ]; then hold W14d "xml_floor(cam 省略=全部): devA 两颗都抬、devB 不动"; else cex W14d "xml_floor all-cam 不符: $(tr '\n' ';' < "$X/x2/m.xml")"; fi

# ---------------------------------------------------------------------------
hr "H. evidence / data"
w=""
for t in verified inferred unverified garbage ""; do
	r="$(xc_evidence_rank "$t")"; case "$t:$r" in verified:2|inferred:1|unverified:0|garbage:0|:0) ;; *) w="$w rank[$t->$r]";; esac
done
[ -z "$w" ] && hold E01 "xc_evidence_rank: verified=2>inferred=1>unverified=0，未知输入落 0" || cex E01 "evidence rank:$w"
MODDIR="$ROOT"  # 切回真仓库读数据
w=""
for n in zzz-nonexistent "" "$(printf 'x%.0s' {1..40})"; do
	t="$(xc_evidence_tier "$n")"; case "$t" in verified|inferred|unverified) ;; *) w="$w tier[$n->$t]";; esac
done
[ -z "$w" ] && hold E02 "xc_evidence_tier 输出恒 ∈ {verified,inferred,unverified}（默认 unverified）" || cex E02 "tier 越界:$w"
awk -F'|' '
	/^[ \t]*#/ || NF==0 { next }
	NF==5 && ($1=="code" || $1=="soc") {
		n5++
		for(i=3;i<=4;i++){ v=$i; if(v=="-") continue; if(v !~ /^[0-9]+$/ || v+0>9){ print "bad["$0"] col"i"="v; bad=1 } }
		next
	}
	NF==4 && $1=="self" {
		n4++; v=$3
		if(v !~ /^[0-9]+$/ || v+0>9){ print "bad["$0"] col3="v; bad=1 }
		next
	}
	{ print "unknown shape ["$0"]"; bad=1 }
	END{ exit bad?1:0 }
' "$ROOT/config/night-floors.list" > "$WORK/t/nf.out" 2>/dev/null
rc=$?
n5=$(awk -F'|' '!/^[ \t]*#/ && NF==5' "$ROOT/config/night-floors.list" | wc -l | tr -d ' ')
n4=$(awk -F'|' '!/^[ \t]*#/ && NF==4 && $1=="self"' "$ROOT/config/night-floors.list" | wc -l | tr -d ' ')
if [ "$rc" -eq 0 ] && [ ! -s "$WORK/t/nf.out" ]; then hold D01 "night-floors.list 数据：$n5 行五段式(code/soc, 第3-4列下限) + $n4 行 self 式(第3列阈值) 全部 ∈ {-} ∪ 0..9，无其它行型"; else cex D01 "night-floors 数据越界/行型未知: $(cat "$WORK/t/nf.out" | head -3)"; fi
# profiles: base 引用存在 + 无环
badbase=0; cycles=0; np=0
for d in "$ROOT"/profiles/*/; do
	np=$((np + 1)); cur="$(basename "$d")"; seen=" "; hops=0
	while [ -n "$cur" ] && [ -d "$ROOT/profiles/$cur" ]; do
		case "$seen" in *" $cur "*) cycles=$((cycles + 1)); break;; esac
		seen="$seen$cur "; b="$(cat "$ROOT/profiles/$cur/base" 2>/dev/null | tr -d '\r\n')"
		[ -z "$b" ] && break
		[ -d "$ROOT/profiles/$b" ] || { badbase=$((badbase + 1)); printf '   missing base: %s -> %s\n' "$cur" "$b"; break; }
		cur="$b"; hops=$((hops + 1)); [ "$hops" -gt 50 ] && { cycles=$((cycles + 1)); break; }
	done
done
[ "$badbase" -eq 0 ] && [ "$cycles" -eq 0 ] && hold D02 "profiles 继承图：$np 个目录的 base 引用全部存在且无环" || cex D02 "profiles 继承图有问题: missing=$badbase cycles=$cycles"

# ---------------------------------------------------------------------------
printf '\nSUMMARY: holds=%d counterexamples=%d\n' "$okc" "$badc"
rm -rf "$WORK"
