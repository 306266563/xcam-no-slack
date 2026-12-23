#!/bin/sh
#  xaga-real.sh —— 用脱敏真机整包夹具回归 xaga 的只读验收点
#
#  为什么有这个门：
#    真机验收一次要 30 秒到一分多钟一条，且依赖设备在线、已 root。
#    把当时真实的 stdout、getprop、dumpsys 固化成 fixture 后，以下回归在主机
#    几秒内能拦住：Camera2 诊断多/少/变字、包版本读取被 getprop 快照干扰、
#    dumpsys 不可读时静默成功、去重误删微距或超广角、角色映射漂移。
#
#  金样是历史真机输出，不是由当前源码反向生成的。来源与脱敏说明：
#    test/fixtures/device/xaga-real/SOURCE.txt
#
#  用法：
#    sh test/xaga-real.sh
#    XAGA_BENCH_ROUNDS=1 sh test/xaga-real.sh     # 主机微基准只跑一轮
#
#  范围：只在主机模拟环境运行；不接触真机、不安装模块、不改系统。

SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
FX="$SRC/test/fixtures/device/xaga-real"
SIM="$SRC/tools/sim-device.sh"
PASS=0; FAIL=0; WARN=0
ok()   { PASS=$((PASS+1)); printf '  \033[32m[ok]\033[0m   %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  \033[31m[FAIL]\033[0m %s\n' "$1"; }
warn() { WARN=$((WARN+1)); printf '  \033[33m[warn]\033[0m %s\n' "$1"; }

if [ ! -f "$FX/dumpsys.txt" ] || [ ! -f "$SIM" ]; then
	printf '\n  缺少 xaga-real 夹具或 tools/sim-device.sh，本门应已在 checkPaths 被拦住\n\n'
	exit 1
fi

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT INT TERM

size_of() { wc -c < "$1" | tr -d ' '; }
lines_of() { awk 'END { printf "%d", NR }' "$1"; }
show_diff() {
	diff -u "$1" "$2" 2>/dev/null | sed -n '1,14p' | sed 's/^/         /'
}

printf '\n== xaga-real：脱敏真机夹具回归 ==\n'

# ---- ① 夹具完整性：防止文本模式换行、手工改金样、忘了更新 SOURCE ----------
if command -v sha256sum >/dev/null 2>&1; then
	_manifest="$T/fixtures.sha256"
	cat > "$_manifest" <<'FIXTURE_SHA'
413bff37761fc8094104221cf7f324cc9545a9986ad5f148bc5af93d5cd70b59  desc
8cb883650d3665ecc6fb7f812f805eaee95b3da2799ac7b01bc9545a392a4b04  dumpsys.txt
caf7256fc508ab0b880266736668bede068a569bc0f0a230b7331ca705e2d109  getprop.txt
2805e610cf92e9d23b0d2d76b35b3c74032bc7369cf014e60ef5bf053e6375cf  dumpsys-package-camera.txt
052661429bd42db38389c5d617e71e50e3382373dff2aa17717160f988c91089  expected-cams-v187.txt
f75f2b683c65f8127a10fa8b3437f3b9691373b5c2112ffb20e4ecfa26a89ed5  expected-cams-v188.txt
42725631065859e34586f1585bedf1449e66d0b8fe2e12f8ebe6c04a3bb0fdba  expected-nightkeys-v187.txt
42725631065859e34586f1585bedf1449e66d0b8fe2e12f8ebe6c04a3bb0fdba  expected-nightkeys-v188.txt
0cbd1886c80d38ea3bd112edec5a05fda55cd2ca6099c70c5445fb38c321cc54  expected-roles.txt
FIXTURE_SHA
	_good=0; _total=0; _badnames=""
	while read -r _want _name; do
		[ -n "$_name" ] || continue
		_total=$((_total + 1))
		if [ ! -f "$FX/$_name" ]; then
			_badnames="$_badnames $_name(缺失)"
			continue
		fi
		_got="$(sha256sum "$FX/$_name" | awk '{ print $1 }' | tr '[:upper:]' '[:lower:]')"
		if [ "$_got" = "$_want" ]; then
			_good=$((_good + 1))
		else
			_badnames="$_badnames $_name"
		fi
	done < "$_manifest"
	if [ "$_good" -eq "$_total" ]; then
		ok "夹具 $_good/$_total 个文件 SHA-256 一致（金样未被换行/手工改动）"
	else
		bad "夹具哈希不一致（$_good/$_total）：$_badnames"
	fi
else
	warn "本机没有 sha256sum，跳过夹具哈希校验（内容断言仍会跑）"
fi

# ---- ② v1.8.8 cams：完整 stdout 与真机金样逐字节一致 -----------------------
sh "$SIM" xaga-real 'xcamctl cams' > "$T/cams.actual" 2>&1
_rc=$?
if [ "$_rc" -eq 0 ] && cmp -s "$T/cams.actual" "$FX/expected-cams-v188.txt"; then
	ok "xcamctl cams v1.8.8：rc=0，$(lines_of "$T/cams.actual") 行 / $(size_of "$T/cams.actual") B，与真机金样逐字节一致"
else
	bad "xcamctl cams v1.8.8 与金样不一致：rc=$_rc，实际 $(lines_of "$T/cams.actual") 行 / $(size_of "$T/cams.actual") B，期望 $(lines_of "$FX/expected-cams-v188.txt") 行 / $(size_of "$FX/expected-cams-v188.txt") B"
	show_diff "$FX/expected-cams-v188.txt" "$T/cams.actual"
fi

# ---- ③ Camera2 诊断只增不改：去掉 5 行新增内容后必须回到 v1.8.7 -----------
_diag_pat='^       └ Camera2:'
_ndiag="$(grep -c "$_diag_pat" "$T/cams.actual" 2>/dev/null)"
_ndiag="${_ndiag:-0}"
grep -v "$_diag_pat" "$T/cams.actual" > "$T/cams.without-camera2.txt" 2>/dev/null
if [ "$_ndiag" -eq 5 ] && cmp -s "$T/cams.without-camera2.txt" "$FX/expected-cams-v187.txt"; then
	ok "Camera2 诊断恰好新增 $_ndiag 行；其余 37 行与 v1.8.7 真机输出逐字节一致"
else
	bad "Camera2 诊断增量不符合预期：诊断行=$_ndiag（期望 5），去掉后 $(lines_of "$T/cams.without-camera2.txt") 行，v187 金样 $(lines_of "$FX/expected-cams-v187.txt") 行"
	show_diff "$FX/expected-cams-v187.txt" "$T/cams.without-camera2.txt"
fi

# ---- ④ v1.8.8 夜景：getprop 整包快照下 keys 仍与真机金样一致 ---------------
sh "$SIM" xaga-real 'xcam-night keys' > "$T/night.actual" 2>&1
_rc=$?
if [ "$_rc" -eq 0 ] && cmp -s "$T/night.actual" "$FX/expected-nightkeys-v188.txt"; then
	ok "xcam-night keys：rc=0，$(lines_of "$T/night.actual") 行 / $(size_of "$T/night.actual") B，与两版相同的真机金样逐字节一致"
else
	bad "xcam-night keys 与金样不一致：rc=$_rc，实际 $(lines_of "$T/night.actual") 行 / $(size_of "$T/night.actual") B，期望 $(lines_of "$FX/expected-nightkeys-v188.txt") 行"
	show_diff "$FX/expected-nightkeys-v188.txt" "$T/night.actual"
fi

# ---- ⑤ Camera2 权限分支：dumpsys 非零退出 / 返回空都应明确报错，不许假成功 -
mkdir -p "$T/failbin-exit1" "$T/failbin-empty"
printf '#!/bin/sh\nexit 1\n' > "$T/failbin-exit1/dumpsys"
printf '#!/bin/sh\nexit 0\n' > "$T/failbin-empty/dumpsys"
chmod +x "$T/failbin-exit1/dumpsys" "$T/failbin-empty/dumpsys"

# 这段是 xcamctl 的既定诊断契约，不是设备输出；单独存为期望文本。
cat > "$T/denied.expected" <<'DENIED'

全摄像头参数
  来源: dumpsys media.camera（Camera2 标准接口，本机实际参数）

拿不到 Camera2 参数（dumpsys 不可用或被限制）
DENIED

for _case in exit1 empty; do
	case "$_case" in
		exit1) _desc='dumpsys 退出 1（无权限/不可用）' ;;
		empty) _desc='dumpsys 退出 0 但输出为空（被限制/无 Camera2 数据）' ;;
	esac
	sh "$SIM" xaga-real "PATH=\"$T/failbin-$_case:\$PATH\" sh \"\$MODDIR/system/bin/xcamctl\" cams" > "$T/denied-$_case.actual" 2>&1
	_rc=$?
	if [ "$_rc" -eq 1 ] && cmp -s "$T/denied-$_case.actual" "$T/denied.expected"; then
		ok "Camera2 诊断（$_desc）：rc=1，输出为表头 + 明确的「拿不到 Camera2 参数」提示，无半截参数"
	else
		bad "Camera2 诊断（$_desc）不符合契约：rc=$_rc（期望 1），实际 $(lines_of "$T/denied-$_case.actual") 行 / $(size_of "$T/denied-$_case.actual") B，期望 $(lines_of "$T/denied.expected") 行"
		show_diff "$T/denied.expected" "$T/denied-$_case.actual"
	fi
done

# ---- ⑥ 去重与角色：5 个逻辑 ID → 5 颗物理摄像头 → 5 个已确认角色 -----------
cat > "$T/core.cmd" <<'CORE_CMD'
printf 'RAW_BEGIN\n'; xc_camera_list; printf 'RAW_END\n'
printf 'PHYS_BEGIN\n'; xc_camera_list_physical; printf 'PHYS_END\n'
printf 'ROLE_BEGIN\n'; xc_cam_role_map; printf 'ROLE_END\n'
printf 'COUNTS=%s|%s\n' "$(xc_camera_count)" "$(xc_camera_count_logical)"
CORE_CMD
sh "$SIM" xaga-real "$(cat "$T/core.cmd")" > "$T/core.actual" 2>&1
_rc=$?
extract_block() {  # $1=begin 标记（END 自动为标记前缀换成 END）
	awk -v b="$1" -v e="${1%_BEGIN}_END" '$0==b{on=1;next} $0==e{on=0} on' "$T/core.actual"
}
extract_block RAW_BEGIN > "$T/raw.txt"
extract_block PHYS_BEGIN > "$T/phys.txt"
extract_block ROLE_BEGIN > "$T/role.actual.txt"

_raw_n="$(lines_of "$T/raw.txt")"
_phys_n="$(lines_of "$T/phys.txt")"
_uniq_raw="$(awk -F'|' '{ k=tolower($2)"|"$3"|"$4"|"$5"|"$6; if (!seen[k]++) n++ } END { print n+0 }' "$T/raw.txt")"
_uniq_phys="$(awk -F'|' '{ k=tolower($2)"|"$3"|"$4"|"$5"|"$6; if (!seen[k]++) n++ } END { print n+0 }' "$T/phys.txt")"
if [ "$_rc" -eq 0 ] && [ "$_raw_n" -eq 5 ] && [ "$_phys_n" -eq 5 ] && [ "$_uniq_raw" -eq 5 ] && [ "$_uniq_phys" -eq 5 ]; then
	ok "物理去重：逻辑 $_raw_n 行（$_uniq_raw 个不同指纹）→ 物理 $_phys_n 行（$_uniq_phys 个不同指纹），没有误并微距/超广角"
else
	bad "物理去重数量不对：rc=$_rc 逻辑 $_raw_n 行/唯一 $_uniq_raw，物理 $_phys_n 行/唯一 $_uniq_phys（期望均 5）"
fi
if cmp -s "$T/raw.txt" "$T/phys.txt"; then
	ok "xaga 这 5 颗规格本就互不相同，去重后逐行原样保留（不重排、不改字段）"
else
	bad "去重改动了本应全部保留的 5 行物理列表"
	show_diff "$T/raw.txt" "$T/phys.txt"
fi
if [ "$_rc" -eq 0 ] && cmp -s "$T/role.actual.txt" "$FX/expected-roles.txt"; then
	ok "角色映射：$(lines_of "$T/role.actual.txt") 颗角色与真机参数确认的映射逐字节一致（主摄/前置/微距辅助/超广角/同焦段副摄）"
else
	bad "角色映射与 expected-roles.txt 不一致：rc=$_rc，实际 $(lines_of "$T/role.actual.txt") 行 / $(size_of "$T/role.actual.txt") B，期望 $(lines_of "$FX/expected-roles.txt") 行"
	show_diff "$FX/expected-roles.txt" "$T/role.actual.txt"
fi
if grep -qx 'COUNTS=5|5' "$T/core.actual"; then
	ok "xc_camera_count=5（去重后物理数），xc_camera_count_logical=5（Camera2 逻辑报数）"
else
		bad "物理/逻辑计数不符合预期：$(grep '^COUNTS=' "$T/core.actual" 2>/dev/null | head -n 1)"
fi

# ---- ⑦ 主机批量读微基准：同一份真机行，逐字段 vs 单次批量 ----------------
#  真机绝对耗时见 DEVICE-xaga-20261224.md；这里只做主机同环境相对对照。
#  两个实现都读同一份 rows；旧实现每颗每字段起一个 awk，新实现每颗只起一次。
_rounds="${XAGA_BENCH_ROUNDS:-3}"
case "$_rounds" in ''|*[!0-9]*|0) _rounds=3 ;; esac
[ "$_rounds" -le 10 ] 2>/dev/null || _rounds=10
XAGA_BENCH_ROUNDS="$_rounds"; export XAGA_BENCH_ROUNDS

cat > "$T/bench-inner.sh" <<'BENCH_INNER'
rows="$(xc_camera_list_physical)" || { echo 'BENCH_ROWS_FAILED'; exit 2; }
[ -n "$rows" ] || { echo 'BENCH_ROWS_EMPTY'; exit 2; }

now_ms() {
	_ns="$(date +%s%N 2>/dev/null)" || return 1
	case "$_ns" in ''|*[!0-9]*) return 1 ;; esac
	[ "${#_ns}" -ge 16 ] || return 1
	printf '%s' "${_ns%??????}"
}
if ! now_ms >/dev/null 2>&1; then
	echo 'BENCH_UNSUPPORTED'
	exit 0
fi

old_read() {
	printf '%s\n' "$rows" | while IFS= read -r r; do
		for f in "$@"; do
			x="$(xc_camera_field "$r" "$f")" || exit 1
			printf '%s\n' "$x"
		done
	done
}

new_read() {
	_kind="$1"; shift
	printf '%s\n' "$rows" | while IFS= read -r r; do
		b="$(xc_camera_fields "$r" "$@")" || exit 1
		if [ "$_kind" = cams ]; then
			IFS="$XC_CAMERA_US" read -r _d _fc _ap _fl _ps _px _iso _lv _rs _ae _hf <<EOF
$b
EOF
			[ $? -eq 0 ] || exit 1
			printf '%s\n' "$_d" "$_fc" "$_ap" "$_fl" "$_ps" "$_px" "$_iso" "$_lv" "$_rs" "$_ae" "$_hf"
		else
			IFS="$XC_CAMERA_US" read -r _d _fc _ap _fl _ps _px _iso <<EOF
$b
EOF
			[ $? -eq 0 ] || exit 1
			printf '%s\n' "$_d" "$_fc" "$_ap" "$_fl" "$_ps" "$_px" "$_iso"
		fi
	done
}

_night_names='id facing aperture focal physical pixel iso'
# 参考值来自旧实现；之后每一轮都要求新旧输出逐字符一致，避免只比 rc。
ref_cams="$(old_read $XC_CAMERA_FIELDS)" || { echo 'BENCH_REF_CAMS_FAILED'; exit 3; }
ref_night="$(old_read $_night_names)" || { echo 'BENCH_REF_NIGHT_FAILED'; exit 3; }
new_read cams $XC_CAMERA_FIELDS >/dev/null || { echo 'BENCH_WARMUP_CAMS_FAILED'; exit 3; }
new_read night $_night_names >/dev/null || { echo 'BENCH_WARMUP_NIGHT_FAILED'; exit 3; }

measure() {
	_kind="$1"; _style="$2"; _round="$3"
	if [ "$_kind" = cams ]; then _names="$XC_CAMERA_FIELDS"; else _names="$_night_names"; fi
	_s="$(now_ms)" || exit 2
	if [ "$_style" = old ]; then
		out="$(old_read $_names)"; rc=$?
	else
		out="$(new_read "$_kind" $_names)"; rc=$?
	fi
	_e="$(now_ms)" || exit 2
	ms=$((_e - _s))
	eq=0
	if [ "$_kind" = cams ]; then
		[ "$rc" -eq 0 ] && [ "$out" = "$ref_cams" ] && eq=1
	else
		[ "$rc" -eq 0 ] && [ "$out" = "$ref_night" ] && eq=1
	fi
	printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$_kind" "$_style" "$_round" "$ms" "$rc" "$eq"
}

_i=1
while [ "$_i" -le "$XAGA_BENCH_ROUNDS" ]; do
	for _kind in cams night; do
		if [ $((_i % 2)) -eq 1 ]; then
			measure "$_kind" old "$_i"
			measure "$_kind" new "$_i"
		else
			measure "$_kind" new "$_i"
			measure "$_kind" old "$_i"
		fi
	done
	_i=$((_i + 1))
done
BENCH_INNER

sh "$SIM" xaga-real ". '$T/bench-inner.sh'" > "$T/bench.actual" 2>&1
_brc=$?
if grep -qx 'BENCH_UNSUPPORTED' "$T/bench.actual"; then
	warn "本机 date 不支持纳秒，跳过主机微基准（功能断言不受影响）"
elif [ "$_brc" -ne 0 ]; then
	bad "主机微基准运行失败 rc=$_brc：$(sed -n '1,6p' "$T/bench.actual" | tr '\n' ' ')"
else
	_brows="$(awk -F'\t' 'NF==6 { n++ } END { print n+0 }' "$T/bench.actual")"
	_badrows="$(awk -F'\t' 'NF==6 && ($5!=0 || $6!=1) { n++ } END { print n+0 }' "$T/bench.actual")"
	_expect_rows=$((_rounds * 4))
	if [ "$_brows" -eq "$_expect_rows" ] && [ "$_badrows" -eq 0 ]; then
		ok "主机微基准：$_rounds 轮 × 2 种读法 × 2 种负载，共 $_brows 次读取全部 rc=0 且新旧输出逐字符一致"
	else
		bad "主机微基准数据不完整：有效行 $_brows（期望 $_expect_rows），失败或值不一致 $_badrows 次"
		sed -n '1,12p' "$T/bench.actual" | sed 's/^/         /'
	fi

	_summary="$(awk -F'\t' '
		$1=="cams" && $2=="old"  { co+=$4; cn++ }
		$1=="cams" && $2=="new"  { ca+=$4; an++ }
		$1=="night" && $2=="old" { no+=$4; nn++ }
		$1=="night" && $2=="new" { na+=$4; bn++ }
		END {
			if (cn==0 || an==0 || nn==0 || bn==0) exit 4
			printf "%.1f %.1f %.1f %.1f", co/cn, ca/an, no/nn, na/bn
		}' "$T/bench.actual")"
	if [ "$?" -ne 0 ] || [ -z "$_summary" ]; then
		bad "主机微基准没有可汇总的样本"
	else
		set -- $_summary
		_co="$1"; _ca="$2"; _no="$3"; _na="$4"
		_cspeed="$(awk -v o="$_co" -v n="$_ca" 'BEGIN { if (n>0) printf "%.2f", o/n; else print "NA" }')"
		_nspeed="$(awk -v o="$_no" -v n="$_na" 'BEGIN { if (n>0) printf "%.2f", o/n; else print "NA" }')"
		ok "主机微基准 cams（11 字段 × 5 行）：逐字段 ${_co} ms，批量 ${_ca} ms（${_cspeed}×）"
		ok "主机微基准 night（7 字段 × 5 行）：逐字段 ${_no} ms，批量 ${_na} ms（${_nspeed}×）"
		if awk -v co="$_co" -v ca="$_ca" -v no="$_no" -v na="$_na" 'BEGIN { exit !(ca>0 && na>0 && ca<co && na<no) }'; then
			ok "批量读取在本机两种负载下都快于逐字段读取（仅相对对照，不冒充 Android 真机或整条命令耗时）"
		else
			bad "批量读取未快于逐字段：cams ${_co}→${_ca} ms，night ${_no}→${_na} ms"
		fi
	fi
fi

printf '\n  通过: %s   失败: %s   警告: %s\n' "$PASS" "$FAIL" "$WARN"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
