#!/usr/bin/env bash
# test/property/prop-parsing.sh —— A 类（解析型）属性测试
#
# 覆盖「修过的解析 bug」：每条性质由 BUG ID 标识，账本见 project-docs/BUG-PROPERTY-LEDGER.md。
# 每个 prop 用固定种子的 LCG 生成大量脏输入（随机空白/分隔符/大小写/长度/占位值），
# 对真实产品函数（xcam_common.sh）断言不变式；失败时打印 PROP-FAIL <BUG-ID> seed=<n> input=<反例>。
# 复跑换种子：XCAM_PROP_SEED=12345 bash test/property/prop-parsing.sh
#
# 零新依赖：只用 bash 内置 + Git Bash 自带核心工具（grep/sed/tr/stat/touch）。
# 不碰真机、不写项目目录（临时目录由 mktemp -d 创建，退出时清理）。

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
. "$HERE/harness.sh"

T="$(mktemp -d "${TMPDIR:-/tmp}/xcam-prop.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT HUP INT TERM
PROP_PROPS="$T/props"
PROP_MOD="$T/mod"
PROP_DUMP="$T/dumpsys.txt"
PROP_PM="$T/pm.txt"
mkdir -p "$PROP_PROPS" "$PROP_MOD/run"
: > "$PROP_DUMP"; : > "$PROP_PM"
export XCAM_FAKE_PROPS="$PROP_PROPS"
export XCAM_FAKE_DUMPSYS="$PROP_DUMP"
export XCAM_FAKE_PM="$PROP_PM"
MODDIR="$PROP_MOD"; export MODDIR
XC_LOG="$T/xcam.log"; export XC_LOG

# ---- 假系统工具：bash 函数桩，免去每次 fork 外部 sh（Git Bash 上 fork 很贵）----
_xcam_stub_getprop() {
	local k="${1:-}"
	local f="$XCAM_FAKE_PROPS/$k"
	local v=""
	[ -f "$f" ] || return 0
	v="$(<"$f")"
	printf '%s' "$v"
}
_xcam_stub_file() {
	local f="$1"
	local v=""
	[ -f "$f" ] || return 0
	v="$(<"$f")"
	printf '%s' "$v"
}
getprop() { _xcam_stub_getprop "$@"; }
dumpsys() { _xcam_stub_file "$XCAM_FAKE_DUMPSYS"; }
cmd() { printf ''; }
pm() { _xcam_stub_file "$XCAM_FAKE_PM"; }

# 默认加载产品源码；红-绿验证（test/property/red-check.py）可用 XCAM_PROP_COMMON 指向变异副本。
# shellcheck source=/dev/null
. "${XCAM_PROP_COMMON:-$ROOT/system/bin/xcam_common.sh}" || { echo "无法加载 xcam_common.sh"; exit 1; }

set_prop() { printf '%s' "$2" > "$PROP_PROPS/$1"; }
clear_props() { rm -f "$PROP_PROPS"/* 2>/dev/null; }

# 随机字母数字（结果放 PROP_STR）
PL_ALNUM=(0 1 2 3 4 5 6 7 8 9 A B C D E F G H J K L M N P Q R S T U V W X Y Z)
PL_ALPHA=(A B C D E F G H J K L M N P Q R S T U V W X Y Z)
rand_digits() {
	local n="$1" s="" i
	for ((i = 0; i < n; i++)); do prop_rand 10; s="$s$PROP_RAND"; done
	PROP_STR="$s"
}
rand_alnum() {
	local n="$1" s="" i
	for ((i = 0; i < n; i++)); do prop_rand 34; s="$s${PL_ALNUM[$PROP_RAND]}"; done
	PROP_STR="$s"
}
rand_alpha() {
	local n="$1" s="" i
	for ((i = 0; i < n; i++)); do prop_rand 26; s="$s${PL_ALPHA[$PROP_RAND]}"; done
	PROP_STR="$s"
}

# ===========================================================================
# BUG-001  xc_platform：只写 *sm* 漏掉全部 sdm*（sdm845 被判 unknown）
#   性质：已知 qcom/mtk/exynos 平台串（含 sdm*）必须判对，永不落 unknown。
# ===========================================================================
prop_begin BUG-001 "xc_platform：已知/随机 sdm·sm·msm·mt·exynos 平台串判对，不落 unknown"
plat_case() { # $1 platform $2 hardware $3 expected
	clear_props
	[ -n "$1" ] && set_prop ro.board.platform "$1"
	[ -n "$2" ] && set_prop ro.hardware "$2"
	prop_eq "$3" "$(xc_platform)" "platform=[$1] hardware=[$2]"
}
for soc in sdm845 sdm710 sdm660 sdm636 sm8550 sm8250 sm8150 msm8998 msm8996 kona sun; do
	plat_case "$soc" "" qcom
done
for soc in mt6989 mt6893 mt6789; do plat_case "$soc" "" mtk; done
plat_case exynos2200 "" exynos
plat_case "" sdm845 qcom          # ro.board.platform 空，ro.hardware 兜底也得认 sdm
clear_props; set_prop ro.soc.model "Dimensity 8300"; prop_eq mtk "$(xc_platform)" "soc.model=Dimensity 8300"
# 小写 mediatek 是小写匹配的已修范围（必须过）；驼峰 "MediaTek" 是现实取值，见 KNOWN-GAP NEW-001
clear_props; set_prop ro.soc.manufacturer "mediatek"; prop_eq mtk "$(xc_platform)" "soc.manufacturer=mediatek"
clear_props; set_prop ro.soc.manufacturer "MediaTek"
[ "$(xc_platform)" = mtk ] || prop_known_gap NEW-001 "soc.manufacturer=MediaTek => $(xc_platform) (want mtk)"
# 随机 sdm/sm/msm/mt 平台串
for i in $(seq 1 6); do
	prop_rand 9000; n=$((1000 + PROP_RAND))
	prop_pick "sdm" "sm" "msm" "mt"; p="$PROP_PICK$n"
	case "$p" in mt*) exp=mtk ;; *) exp=qcom ;; esac
	plat_case "$p" "" "$exp"
done
prop_end

# ===========================================================================
# BUG-002  xc_soc_series：顺序敏感的世代映射（sdm845 曾被 *sm* 吃成 8gen1）
#   性质：已知平台串映射到固定标签；未知 sdm*/sm*/mt* 永不返回空。
# ===========================================================================
prop_begin BUG-002 "xc_soc_series：已知平台映射正确、未知同类前缀返回非空兜底"
clear_props
soc_case() { # $1 platform $2 expected
	set_prop ro.board.platform "$1"
	prop_eq "$2" "$(xc_soc_series)" "soc=$1"
}
for pair in \
	sdm845=qcom-845 sdm845p=qcom-845 sda845=qcom-845 msm8998=qcom-835 msm8996=qcom-820 \
	sm8950=qcom-8elite-gen6 sm8850=qcom-8elite-gen5 canoe=qcom-8elite-gen5 kaanapali=qcom-8elite-gen5 \
	sm8750=qcom-8elite sun=qcom-8elite sm8650=qcom-8gen3 pineapple=qcom-8gen3 \
	sm8550=qcom-8gen2 kalama=qcom-8gen2 sm8475=qcom-8gen1 cape=qcom-8gen1 sm8450=qcom-8gen1 taro=qcom-8gen1 waipio=qcom-8gen1 \
	sm8350=qcom-888 lahaina=qcom-888 sm8250=qcom-870 kona=qcom-870 sm8150=qcom-855 \
	sm7325=qcom-7series sm7350=qcom-7series \
	mt6989=mtk-d9300 mt6985=mtk-d9200 mt6983=mtk-d9000 mt6895=mtk-d8xxx mt6877=mtk-d8xxx mt6789=mtk-d6xxx mt6833=mtk-d6xxx
do
	soc_case "${pair%%=*}" "${pair#*=}"
done
for i in $(seq 1 6); do
	prop_rand 9000; n=$((1000 + PROP_RAND))
	soc_case "sdm$n" "qcom-legacy"
	soc_case "sm${n}zz" "qcom-unknown"
	soc_case "mt${n}zz" "mtk-unknown"
done
prop_end

# ===========================================================================
# BUG-003  xc_sensor_pattern：只认纯数字后缀漏掉 S5KHM2 / OV50H / S5K3M3 混合型号
#   性质：任意合法格式的型号串被且只被完整抽出；无关串零命中。
# ===========================================================================
prop_begin BUG-003 "xc_sensor_pattern：S5K/IMX/OV/GC/SC/HI 混合后缀型号整串命中，无关串不命中"
gen_sensor_model() { # 结果放 PROP_MODEL
	local fam n k d
	prop_pick s5k imx ov gc sc hi; fam="$PROP_PICK"
	case "$fam" in
		s5k) prop_rand 3; n=$((3 + PROP_RAND)); rand_alnum "$n"; PROP_MODEL="S5K$PROP_STR" ;;
		imx) prop_rand 2; n=$((3 + PROP_RAND)); rand_digits "$n"; PROP_MODEL="IMX$PROP_STR" ;;
		ov) prop_rand 3; n=$((2 + PROP_RAND)); rand_digits "$n"; d="$PROP_STR"; prop_rand 4; k=$PROP_RAND
			if [ "$k" -gt 0 ]; then rand_alnum "$k"; PROP_MODEL="OV${d}${PROP_STR}"; else PROP_MODEL="OV$d"; fi ;;
		gc) prop_rand 3; n=$((2 + PROP_RAND)); rand_digits "$n"; d="$PROP_STR"; prop_rand 3; k=$PROP_RAND
			if [ "$k" -gt 0 ]; then rand_alnum "$k"; PROP_MODEL="GC${d}${PROP_STR}"; else PROP_MODEL="GC$d"; fi ;;
		sc) prop_rand 3; n=$((2 + PROP_RAND)); rand_digits "$n"; d="$PROP_STR"; prop_rand 4; k=$PROP_RAND
			if [ "$k" -gt 0 ]; then rand_alnum "$k"; PROP_MODEL="SC${d}${PROP_STR}"; else PROP_MODEL="SC$d"; fi ;;
		hi) prop_rand 2; n=$((3 + PROP_RAND)); rand_digits "$n"; PROP_MODEL="HI$PROP_STR" ;;
	esac
}
PL_SPAT="$(xc_sensor_pattern)"
for i in $(seq 1 36); do
	gen_sensor_model
	m="$PROP_MODEL"
	out="$(printf 'xx%sy' "$m" | grep -oE "$PL_SPAT" | head -n 1)"
	prop_eq "$m" "$out" "model=$m"
done
# 真实机型样本（历史 bug 报告里出现过的混合后缀型号）
for m in S5KHM2 S5K3M3 OV50H OV08D10 GC02M1 SC201 HI846 IMX766; do
	out="$(printf 'tuned.%s.bin' "$m" | grep -oE "$PL_SPAT" | head -n 1)"
	prop_eq "$m" "$out" "model=$m in tuned filename"
done
# 无关串：不得命中（生成 QQ+数字+W，不含任何传感器前缀）
for i in $(seq 1 6); do
	prop_rand 90000; n=$((100000 + PROP_RAND))
	neg="QQ${n}W"
	out="$(printf '%s' "$neg" | grep -oE "$PL_SPAT" | head -n 1)"
	prop_eq "" "$out" "neg=$neg"
done
prop_end

# ===========================================================================
# BUG-004  xc_cam_field_value：真机 dumpsys 的 `=`/`:`/分隔符后空白解析
#   性质：任意空白/分隔符组合 + 前导干扰字段下，取到的值恰为第一 token 的值。
# ===========================================================================
prop_begin BUG-004 "xc_cam_field_value：= / : / 带空白分隔、前导空白、干扰字段下取值恒等于首 token"
PL_SEPS=("=" ":" "= " ": " " =" " :" "=  " ":  " "	=	" " =	" "=	 ")
PL_LEADS=("" "    " "	" " 	" " MIN_SDK=29 " "   versionName=999 prior " " versionCode=1 ")
for i in $(seq 1 56); do
	prop_pick versionName versionCode; key="$PROP_PICK"
	prop_rand ${#PL_SEPS[@]}; sep="${PL_SEPS[$PROP_RAND]}"
	prop_rand ${#PL_LEADS[@]}; lead="${PL_LEADS[$PROP_RAND]}"
	# 注意 lead " versionCode=1 " 会把第一次出现的 key 抢走——那是干扰项，所以这两个 lead 只配不冲突的 key
	case "$lead" in *"$key"*) lead="   "; ;; esac
	prop_rand 3; n=$((1 + PROP_RAND))
	rand_alpha 1; v="$PROP_STR"
	for ((j = 0; j < n; j++)); do prop_rand 3; v="$v.$((PROP_RAND + 1))"; done
	line="${lead}${key}${sep}${v}"
	got="$(xc_cam_field_value "$line" "$key")"
	prop_eq "$v" "$got" "line=[$line] key=$key"
	# 带尾部其他字段（minSdk=29）也只取第一 token
	got2="$(xc_cam_field_value "${line} minSdk=29 targetSdk=33" "$key")"
	prop_eq "$v" "$got2" "line=[${line} minSdk=29] key=$key"
done
prop_end

# ===========================================================================
# BUG-005  xc_cam_tuple_parse：缓存三元组校验（占位版本 / 包名冒充版本 / 缺字段）
#   性质：合法三元组返回 0 并回填寄存器；任何畸形输入返回非 0 且 XC_CAM_VER 为空。
# ===========================================================================
prop_begin BUG-005 "xc_cam_tuple_parse：合法三元组通过，畸形/占位/包名冒充版本一律拒绝"
for i in $(seq 1 20); do
	prop_pick com.android.camera com.miui.camera com.xiaomi.camera com.android.camera2; pkg="$PROP_PICK"
	prop_rand 9; n=$((1 + PROP_RAND)); rand_digits "$n"; v="$PROP_STR"
	prop_rand 2; if [ "$PROP_RAND" -eq 0 ]; then prop_rand 9; m1=$((PROP_RAND + 1)); prop_rand 99; v="$v.$m1.$PROP_RAND"; fi
	prop_rand 2; vc="未知"; [ "$PROP_RAND" -eq 1 ] && vc="290000"
	line="$pkg|$v|$vc"
	xc_cam_tuple_parse "$line"; rc=$?
	prop_eq 0 "$rc" "line=[$line] should parse"
	prop_eq "$pkg" "$XC_CAM_PKG" "line=[$line] pkg"
	prop_eq "$v" "$XC_CAM_VER" "line=[$line] ver"
done
# 坏输入
for line in "" "com.miui.camera" "com.miui.camera|1.0" "com.miui.camera||290000" \
	"com.miui.camera|未知|290000" "com.miui.camera|com.miui.camera|290000" \
	"com.miui.camera|1.0 beta|290000" "com.miui.camera|1.0/2|290000" "com.miui.camera|1.0+2|290000" \
	"com miui camera|1.0|290000" "|1.0|290000"
do
	xc_cam_tuple_parse "$line"; rc=$?
	prop_ne 0 "$rc" "line=[$line] should reject"
	prop_eq "" "$XC_CAM_VER" "line=[$line] XC_CAM_VER must stay empty"
done
# 「n/a」含非法字符被白名单拒绝；「n.a」只由字符集约束，实现约定里不算占位（已知行为，不作断言）
xc_cam_tuple_parse "com.miui.camera|n/a|1"; rc=$?
prop_ne 0 "$rc" "line=[n/a] should reject"
prop_end

# ===========================================================================
# BUG-006  xc_cam_pkg_fields：版本名/版本号只应是白名单短串；占位值与包名冒充要丢
#   性质：_xcpf_vn 字符集 ⊆ [0-9A-Za-z._-]、长度 ≤64；占位值（null/Unknown/N/A/未知/包名）→ 空。
# ===========================================================================
prop_begin BUG-006 "xc_cam_pkg_fields：版本名白名单/≤64 截断，占位值与包名冒充版本被丢弃"
dumpsys_case() { # $1 = dumpsys 文本（单行即可）
	printf '%s\n' "$1" > "$XCAM_FAKE_DUMPSYS"
	xc_cam_pkg_fields "com.miui.camera"
}
for i in $(seq 1 10); do
	prop_rand 3; n=$((4 + PROP_RAND)); rand_alnum "$n"; v="$PROP_STR"
	prop_rand 6; case "$PROP_RAND" in
		0) v="${v}+build1" ;;
		1) v="${v} beta" ;;
		2) v="${v}/x" ;;
		3) v="${v}中" ;;
		4) v="$v$v$v$v$v$v" ;;
		5) : ;;
	esac
	dumpsys_case "    versionName=$v minSdk=29"
	got="$_xcpf_vn"
	prop_true "$([ -n "$got" ]; echo $?)" "vn from [$v] must be non-empty"
	case "$got" in *[!0-9A-Za-z._-]*) prop_fail "dirty char in _xcpf_vn=[$got] from [$v]";; *) prop_case;; esac
	prop_true "$([ "${#got}" -le 64 ]; echo $?)" "len(_xcpf_vn)=${#got} > 64 from [$v]"
done
# 占位值
for v in null NULL Null unknown Unknown UNKNOWN 未知 com.miui.camera; do
	dumpsys_case "    versionName=$v"
	prop_eq "" "$_xcpf_vn" "placeholder versionName=$v"
done
# 现实里 dumpsys 也会写 N/A：白名单先删掉 "/" 变成 "NA"，占位判断就失效了 → KNOWN-GAP NEW-002
dumpsys_case "    versionName=N/A"
[ -z "$_xcpf_vn" ] || prop_known_gap NEW-002 "versionName=N/A => _xcpf_vn=[$_xcpf_vn] (want empty)"
dumpsys_case "    versionName=n/a"
[ -z "$_xcpf_vn" ] || prop_known_gap NEW-002 "versionName=n/a => _xcpf_vn=[$_xcpf_vn] (want empty)"
# 70 位合法字符截到 64
s70="$(printf '1%.0s' $(seq 1 70))"
dumpsys_case "versionName: $s70"
prop_eq 64 "${#_xcpf_vn}" "long versionName should be cut to 64"
# versionCode 只留数字
dumpsys_case "versionCode=290000 minSdk=29"
prop_eq "290000" "$_xcpf_vc" "versionCode=290000"
prop_end

# ===========================================================================
# BUG-007  xc_cam_pkg_cached：过期缓存 + 实时探测失败时必须继续回退旧值
#   性质：探测失败 ⇒ 返回旧三元组（rc=0）；探测成功 ⇒ 返回新三元组并写回缓存。
# ===========================================================================
prop_begin BUG-007 "xc_cam_pkg_cached：探测失败回退旧缓存（不把可用版本变未知），成功才写回"
CACHE="$PROP_MOD/run/.camcache"
for i in $(seq 1 3); do
	prop_pick com.xiaomi.camera com.miui.camera com.android.camera; pkg="$PROP_PICK"
	prop_rand 9; n=$((1 + PROP_RAND)); rand_digits "$n"; v="$PROP_STR"
	prop_rand 2; [ "$PROP_RAND" -eq 0 ] && v="$v.$((PROP_RAND + 1))"
	old="$pkg|$v|290000"
	printf '%s' "$old" > "$CACHE"
	touch -d '2 hours ago' "$CACHE" 2>/dev/null || touch -t 200001010000 "$CACHE"
	: > "$XCAM_FAKE_DUMPSYS"; : > "$XCAM_FAKE_PM"
	got="$(xc_cam_pkg_cached)"; rc=$?
	prop_eq 0 "$rc" "old=[$old] probe-fail should rc=0"
	prop_eq "$old" "$got" "old=[$old] probe-fail must return old"
done
# 探测成功 → 写回
printf '%s\n' "    versionName=14.0.9.1" > "$XCAM_FAKE_DUMPSYS"
printf '%s\n' "package:com.android.camera" > "$XCAM_FAKE_PM"
printf '%s' "com.android.camera|1.0|1" > "$CACHE"
touch -d '2 hours ago' "$CACHE" 2>/dev/null || touch -t 200001010000 "$CACHE"
got="$(xc_cam_pkg_cached)"
prop_eq "com.android.camera|14.0.9.1|未知" "$got" "probe-success should return new tuple"
prop_eq "$got" "$(cat "$CACHE")" "probe-success should write cache back"
: > "$XCAM_FAKE_DUMPSYS"; : > "$XCAM_FAKE_PM"
prop_end

# ===========================================================================
# BUG-008  xc_stock_camera_pkgs：兜底正则把 xiaomi 拼成 xioami，漏掉 com.xiaomi.camera
#   性质：pm 列出的 com.xiaomi.camera* 变体必须被兜底收进候选；非小米相机包不得混入。
# ===========================================================================
prop_begin BUG-008 "xc_stock_camera_pkgs：pm 里 com.xiaomi.camera* 的任意合法后缀都收进候选"
for sfx in "" ".cn" ".global" ".pad" ".camera" ".cn.rc"; do
	printf 'package:com.xiaomi.camera%s\n' "$sfx" > "$XCAM_FAKE_PM"
	out="$(xc_stock_camera_pkgs)"
	case "$out" in *"com.xiaomi.camera$sfx"*) prop_case ;; *) prop_fail "pm had com.xiaomi.camera$sfx, candidates miss it";; esac
done
printf 'package:com.miui.camera.gp\npackage:com.android.camera\n' > "$XCAM_FAKE_PM"
out="$(xc_stock_camera_pkgs)"
case "$out" in *"com.miui.camera.gp"*) prop_case ;; *) prop_fail "com.miui.camera.gp missing";; esac
printf 'package:com.google.android.GoogleCamera\npackage:com.tencent.camera\n' > "$XCAM_FAKE_PM"
out="$(xc_stock_camera_pkgs)"
case "$out" in *"GoogleCamera"*) prop_fail "third-party GoogleCamera leaked into candidates";; *) prop_case;; esac
case "$out" in *"com.xiaomi.camera"*) prop_case ;; *) prop_fail "fixed list should always include com.xiaomi.camera";; esac
: > "$XCAM_FAKE_PM"
prop_end

prop_summary
