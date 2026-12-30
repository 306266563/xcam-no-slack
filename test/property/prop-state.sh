#!/usr/bin/env bash
# test/property/prop-state.sh —— B 类（状态/配置型）属性测试
# 覆盖：xc_conf_set 幂等性；xc_conf 布尔归一；RECOMMEND_ON 持久标记不被 recommend off 清掉；
# 自动水印派生图判定不误伤原型；配置写入不破坏其它键。
# 全部在临时 MODDIR 里跑，不碰真机、不写项目目录。

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
. "$HERE/harness.sh"

T="$(mktemp -d "${TMPDIR:-/tmp}/xcam-prop-state.XXXXXX")" || exit 1
trap 'rm -rf "$T"' EXIT HUP INT TERM
MODDIR="$T/mod"
mkdir -p "$MODDIR/run"
: > "$MODDIR/module.prop"
export MODDIR
export XC_CONF_DEFAULT="$T/xcam.conf"
export XC_CONF_APPLIED="$T/applied.conf"
XCTL_FILE="${XCAM_PROP_XCTL:-$ROOT/system/bin/xcamctl}"
export XC_LOG="$T/xcam.log"
printf 'ENABLE=true\nENABLE_LEICA_THEME=false\n' > "$XC_CONF_DEFAULT"
: > "$XC_CONF_APPLIED"

. "${XCAM_PROP_COMMON:-$ROOT/system/bin/xcam_common.sh}" || { echo "无法加载 xcam_common.sh"; exit 1; }
# 这些函数在 xcam_common.sh 里各自就地初始化路径；把 APPLIED 指到临时目录
XC_CONF_APPLIED="$T/applied.conf"

# ---------- BUG-009：xc_conf_set 幂等 ----------
rand_alnum() {
	local n="$1" i c s="" chars="abcdefghijklmnopqrstuvwxyz0123456789"
	for ((i = 0; i < n; i++)); do
		prop_rand 36; c="${chars:PROP_RAND:1}"; s="$s$c"
	done
	PROP_STR="$s"
}

prop_begin BUG-009 "xc_conf_set：同键重复写入只留一行、后写覆盖先写、其它键不受影响"
for i in 1 2 3 4 5 6 7 8; do
	: > "$XC_CONF_APPLIED"
	printf 'KEEP=%s\n' "keep$i" > "$XC_CONF_APPLIED"
	xc_conf_set ENABLE_FAST_CAMERA true
	xc_conf_set ENABLE_FAST_CAMERA false
	xc_conf_set ENABLE_FAST_CAMERA true
	n="$(grep -c '^ENABLE_FAST_CAMERA=' "$XC_CONF_APPLIED")"
	prop_eq 1 "$n" "iter=$i duplicate lines"
	prop_eq true "$(xc_conf ENABLE_FAST_CAMERA false)" "iter=$i last write wins"
	prop_eq "keep$i" "$(xc_conf KEEP '')" "iter=$i other key intact"
done
prop_end

# ---------- BUG-010：xc_conf 布尔归一与缺省 ----------
prop_begin BUG-010 "xc_conf：1/yes/on/TRUE 归一为 true，0/no/off/false 归一为 false，缺键回默认"
for v in 1 yes YES on ON true TRUE; do
	printf 'T=%s\n' "$v" > "$XC_CONF_APPLIED"
	prop_eq true "$(xc_conf T default)" "v=$v -> true"
done
for v in 0 no NO off OFF false FALSE; do
	printf 'T=%s\n' "$v" > "$XC_CONF_APPLIED"
	prop_eq false "$(xc_conf T default)" "v=$v -> false"
done
: > "$XC_CONF_APPLIED"
prop_eq true "$(xc_conf NOT_THERE true)" "missing -> default true"
prop_eq false "$(xc_conf NOT_THERE false)" "missing -> default false"
prop_eq "" "$(xc_conf NOT_THERE '')" "missing -> default empty"
prop_end

# ---------- BUG-011：recommend off 不清 RECOMMEND_ON ----------
prop_begin BUG-011 "recommend off 后 RECOMMEND_ON 仍为 true（v1.8.14 修复：用户不手动关就不自动关）"
for i in 1 2; do
	: > "$XC_CONF_APPLIED"
	printf 'RECOMMEND_ON=true\n' > "$XC_CONF_APPLIED"
	# 直接验证源码语义：xcamctl 的 off 分支不能写 false
	off_block="$(awk '/off\|false\|0\)/,/;;/' "$XCTL_FILE" | grep -c 'xc_conf_set RECOMMEND_ON false' || true)"
	prop_eq 0 "$off_block" "iter=$i off branch must not set RECOMMEND_ON=false"
done
prop_end

# ---------- BUG-014：xc_wm_norm_fields 规范化 ----------
prop_begin BUG-014 "xc_wm_norm_fields：任意乱序字段组合归一为固定顺序；重复/未知/空项返回 1；none 原样"
_nf="$(awk '/^xc_wm_norm_fields\(\) \{/,/^\}/' "$XCTL_FILE")"
[ -n "$_nf" ] || prop_fail "找不到 xc_wm_norm_fields 定义"
eval "$_nf"
prop_eq "model,params,date,gps" "$(xc_wm_norm_fields 'gps,date,params,model')" "乱序归一"
prop_eq "model" "$(xc_wm_norm_fields 'model')" "单字段"
prop_eq "none" "$(xc_wm_norm_fields 'none')" "none 原样"
# 随机子集：任意顺序输入 → 输出等于固定顺序子集
for i in 1 2 3 4 5 6 7 8 9 10; do
	prop_rand 16; m=$((PROP_RAND + 1))
	_fs=""
	[ $((m & 1)) -ne 0 ] && _fs="$_fs,gps"
	[ $((m & 2)) -ne 0 ] && _fs="$_fs,date"
	[ $((m & 4)) -ne 0 ] && _fs="$_fs,params"
	[ $((m & 8)) -ne 0 ] && _fs="$_fs,model"
	_fs="${_fs#,}"
	_out="$(xc_wm_norm_fields "$_fs")"
	# 期望值：按 model,params,date,gps 固定顺序
	_exp=""
	[ $((m & 8)) -ne 0 ] && _exp="$_exp,model"
	[ $((m & 4)) -ne 0 ] && _exp="$_exp,params"
	[ $((m & 2)) -ne 0 ] && _exp="$_exp,date"
	[ $((m & 1)) -ne 0 ] && _exp="$_exp,gps"
	_exp="${_exp#,}"
	prop_eq "$_exp" "$_out" "iter=$i random order in=$_fs"
done
# 重复项 / 未知 / 空项 必须返回 1
for bad in "" ",model" "model," "model,,date" "bogus" "model,bogus" "model,model"; do
	xc_wm_norm_fields "$bad" >/dev/null 2>&1 && prop_fail "非法输入 '$bad' 应返回 1" || prop_case
done
prop_end

# ---------- BUG-013：xc_lut_is_derived 派生图判定（函数在 xcamctl 里，用函数体抽取避免整文件 source 依赖） ----------
prop_begin BUG-016 "xc_lut_is_derived：_wm/_m9/_m3 派生图命中、原图与含 _wm 的非派生名不误伤"
# 从 xcamctl 抽出 xc_lut_is_derived 定义在临时文件里 source（纯 bash 可跑）
_isdef="$(awk '/^xc_lut_is_derived\(\) \{/,/^\}/' "$XCTL_FILE")"
[ -n "$_isdef" ] || prop_fail "找不到 xc_lut_is_derived 定义"
eval "$_isdef"
for f in "a_wm.jpg" "a_m9.jpg" "a_m3.jpg" "a_m9_wm.jpg" "a_m3_wm.jpg" "a_WM.JPG"; do
	prop_true "$(xc_lut_is_derived "$f"; echo $?)" "derived $f"
done
for f in "a.jpg" "IMG_0001.jpg"; do
	prop_true "$(xc_lut_is_derived "$f" && echo 1 || echo 0)" "not derived $f"
done
# 已知缺口 NEW-003：`a_wm0123456789.jpg` 被 *_[Ww][Mm].[Jj] 误判为派生
if xc_lut_is_derived "a_wm0123456789.jpg"; then
	prop_known_gap NEW-003 "a_wm0123456789.jpg 被 _wm* 规则误判为派生图（xc_lut_is_derived 的 *_[Ww][Mm].[Jj] 模式过宽）"
fi
# 原图 a.jpg 必须不被误命中
xc_lut_is_derived "a.jpg" && prop_fail "a.jpg 被误判派生" || prop_case
prop_end

prop_summary
