#!/bin/sh
# ============================================================================
#  test/test-role-map.sh —— 角色判定（xc_cam_role_map）的通用性测试
#
#  为什么要单独一个测试
#  角色判定（主摄/超广角/长焦/前置 -> camera id）是整个"按摄像头定向修改"
#  的地基。它不能针对某一台机型写死 —— MIX 2S 只是测试机，不代表所有机型。
#
#  本测试用多个不同形态的合成样本 + 一份真机样本，验证判据是通用的：
#    ① 单摄机型
#    ② 双摄（主摄+超广角，无长焦）
#    ③ 三摄齐全（超广角+主摄+长焦）
#    ④ 四摄（含微距/景深这类同焦段副摄）
#    ⑤ 前置单摄
#    ⑥ 逻辑 ID 比物理摄像头多（真机 MIX 2S 的形状）
#    ⑦ 缺数据（无光圈 / 无焦距）时必须说"未知"，不许猜
#
#  ⚠ 真机样本放在 test/fixtures/ 里，测试逻辑本身保持通用。
#     往通用代码或通用测试里写死某台机型的数值，是本项目明确要避免的做法。
#
#  用法: sh test/test-role-map.sh [仓库根目录]
# ============================================================================

SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32m[ok]\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31m[FAIL]\033[0m %s\n' "$1"; }

[ -f "$SRC/system/bin/xcam_common.sh" ] || {
	printf '  [跳过] 找不到 xcam_common.sh\n\n  通过: 0   失败: 0   警告: 1\n'; exit 0; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT INT TERM
mkdir -p "$T/mod/run" "$T/mod/config"
cp "$SRC/config/sensors.list" "$T/mod/config/" 2>/dev/null
MODDIR="$T/mod"; XC_CONF_DEFAULT="$SRC/config/xcam.conf"
export MODDIR XC_CONF_DEFAULT
. "$SRC/system/bin/xcam_common.sh" 2>/dev/null

if ! command -v xc_cam_role_map >/dev/null 2>&1; then
	printf '  [FAIL] xc_cam_role_map 未定义\n\n  通过: 0   失败: 1\n'; exit 1
fi

# 用给定数据跑一遍角色映射，输出 id|角色 列表
roles_of() {
	_data="$1"
	MODDIR="$MODDIR" sh -c '
		. "'"$SRC"'/system/bin/xcam_common.sh" >/dev/null 2>&1
		xc_camera_list() { printf "%s\n" "'"$_data"'"; }
		xc_cam_role_map 2>/dev/null
	' | awk -F'|' '{ printf "%s=%s ", $1, $2 }'
}
role_id() {  # $1=数据 $2=角色名
	MODDIR="$MODDIR" sh -c '
		. "'"$SRC"'/system/bin/xcam_common.sh" >/dev/null 2>&1
		xc_camera_list() { printf "%s\n" "'"$1"'"; }
		xc_cam_id_of_role "'"$2"'" 2>/dev/null
	'
}

printf '\n== 角色判定：多机型形态通用性 ==\n'

# ---- ① 单摄机型（只有主摄）-----------------------------------------------
_d1='0|Back|1.8|4.5|5.6 4.2|4032 3024|100 3200|'
_g="$(role_id "$_d1" 主摄)"
_w="$(role_id "$_d1" 超广角)"
if [ "$_g" = "0" ] && [ -z "$_w" ]; then
	ok "单摄机型：主摄=0，无超广角（没凭空造出角色）"
else
	bad "单摄机型判定错：主摄='$_g' 超广角='$_w'"
fi

# ---- ② 双摄：主摄 + 超广角（超广角焦距更短、底更小）-------------------------
# 底大小必须写实：超广角的 sensor 一定小于主摄。
# 早期这里给超广角配了更大的底（6.0×4.5 vs 5.6×4.2），现实不存在这种组合。
_d2='0|Back|1.8|4.7|5.6 4.2|4032 3024|100 3200|
1|Back|2.2|1.6|3.0 2.2|3264 2448|100 3200|'
_g="$(role_id "$_d2" 主摄)"; _w="$(role_id "$_d2" 超广角)"
if [ "$_g" = "0" ] && [ "$_w" = "1" ]; then
	ok "双摄（主摄+超广角）：主摄=0 超广角=1"
else
	bad "双摄判定错：主摄='$_g' 超广角='$_w'（期望 0 / 1）"
fi

# ---- ②b 面积与光圈冲突时以面积为准（真机依据）------------------------------
# xaga / Note 11T Pro（MTK）真机数据：
#   id 0  f/1.89  5.43mm  7.40×5.60mm   ← 面积 41.4，就是 108MP 主摄
#   id 4  f/1.79  4.71mm  6.40×4.80mm   ← 面积 30.7，光圈反而更快
# 只看光圈会选 id 4，把真正的主摄判成副摄。
# 厂商一定把最大的底放在主摄（产品定义），副摄也可能给大光圈 → 面积更可靠。
_d2b='0|Back|1.89|5.43|7.4 5.6|4640 3472|100 6400|
4|Back|1.79|4.71|6.4 4.8|4640 3472|100 16000|'
_g="$(role_id "$_d2b" 主摄)"
if [ "$_g" = "0" ]; then
	ok "面积与光圈冲突时按面积定主摄（副摄光圈更快也不误判）"
else
	bad "面积优先规则失效：主摄解析成 '$_g'（期望 0）"
fi

# ---- ②c 面积读不到时退回光圈 ----------------------------------------------
_d2c='0|Back|1.8|4.7||4032 3024|100 3200|
1|Back|2.2|1.6||3264 2448|100 3200|'
_g="$(role_id "$_d2c" 主摄)"
if [ "$_g" = "0" ]; then
	ok "sensor 尺寸缺失时退回按光圈定主摄"
else
	bad "无尺寸时退回规则失效：主摄解析成 '$_g'（期望 0）"
fi

# ---- ③ 三摄齐全 ----------------------------------------------------------
_d3='0|Back|2.2|1.6|6.0 4.5|4032 3024|100 3200|
1|Back|1.7|5.4|7.6 5.7|4032 3024|100 6400|
2|Back|2.8|12.0|4.0 3.0|3264 2448|100 3200|'
_g="$(role_id "$_d3" 主摄)"; _w="$(role_id "$_d3" 超广角)"; _t="$(role_id "$_d3" 长焦)"
if [ "$_g" = "1" ] && [ "$_w" = "0" ] && [ "$_t" = "2" ]; then
	ok "三摄齐全：主摄=1 超广角=0 长焦=2（主摄不在中间也判对）"
else
	bad "三摄判定错：主摄='$_g' 超广角='$_w' 长焦='$_t'（期望 1/0/2）"
fi

# ---- ④ 四摄：含"与主摄同焦段"的副摄（微距/景深）-------------------------
_d4='0|Back|1.7|5.4|7.6 5.7|4032 3024|100 6400|
1|Back|2.4|1.6|6.0 4.5|4032 3024|100 3200|
2|Back|2.8|12.0|4.0 3.0|3264 2448|100 3200|
3|Back|2.4|5.2|2.8 2.1|1600 1200|100 3200|'
_t="$(role_id "$_d4" 长焦)"
_r4="$(roles_of "$_d4")"
case "$_r4" in
	*"3=副摄（与主摄同焦段）"*)
		ok "四摄：同焦段副摄被标成「副摄（与主摄同焦段）」，没冒充长焦" ;;
	*)
		bad "四摄：同焦段副摄没被单独标注 —— 结果=$_r4" ;;
esac
if [ "$_t" = "2" ]; then
	ok "四摄：长焦=2（同焦段副摄没被误判成长焦）"
else
	bad "四摄长焦判定错：'$_t'（期望 2）"
fi

# ---- ⑤ 前置 --------------------------------------------------------------
_d5='0|Back|1.8|4.5|5.6 4.2|4032 3024|100 3200|
1|Front|2.0|3.9|2.9 2.2|2592 1944|100 1550|'
_f="$(role_id "$_d5" 前置)"
if [ "$_f" = "1" ]; then
	ok "前置=1（按 facing 判，不看焦距）"
else
	bad "前置判定错：'$_f'（期望 1）"
fi

# ---- ⑥ 真机样本：逻辑 ID 比物理摄像头多 ----------------------------------
# ⚠ 数据来自 test/fixtures/role/camera-list-mix2s.txt，不在本脚本里写死。
_real="$SRC/test/fixtures/role/camera-list-mix2s.txt"
if [ -f "$_real" ]; then
	_rdata="$(grep -v '^#' "$_real" | grep -v '^[[:space:]]*$')"
	_nlines="$(printf '%s\n' "$_rdata" | grep -c .)"
	_all="$(roles_of "$_rdata")"
	_nroles="$(printf '%s' "$_all" | tr ' ' '\n' | grep -c '=')"
	# 逻辑 ID 5 个 -> 去重后角色数必须更少（证明去重生效）
	if [ "$_nlines" -ge 5 ] 2>/dev/null && [ "$_nroles" -lt "$_nlines" ] 2>/dev/null; then
		ok "真机样本：$_nlines 个逻辑 ID 去重成 $_nroles 个角色（去重生效）"
	else
		bad "真机样本：去重没生效（$_nlines 个 ID -> $_nroles 个角色）"
	fi
	# 该样本没有超广角 —— 不许凭焦距排序凭空造一个
	_w="$(role_id "$_rdata" 超广角)"
	if [ -z "$_w" ]; then
		ok "真机样本：没有超广角（旧实现会凭空报出一个）"
	else
		bad "真机样本：不该有超广角，却解析出 id '$_w'"
	fi
	# 主摄必须是光圈最快那颗，不是焦距最长那颗
	_g="$(role_id "$_rdata" 主摄)"
	_gap="$(printf '%s\n' "$_rdata" | awk -F'|' -v id="$_g" '$1==id{print $3}')"
	_fastest="$(printf '%s\n' "$_rdata" | awk -F'|' '$2=="Back" && $3!="" { if (m=="" || $3+0<m+0) { m=$3+0; i=$1 } } END { print i }')"
	if [ -n "$_g" ] && [ "$_g" = "$_fastest" ]; then
		ok "真机样本：主摄=id $_g，正是光圈最快那颗（f/$_gap）"
	else
		bad "真机样本：主摄应取光圈最快那颗(id '$_fastest')，实际 '$_g'"
	fi
	# 长焦必须是焦距明显更长的那颗
	_t="$(role_id "$_rdata" 长焦)"
	if [ -n "$_t" ] && [ "$_t" != "$_g" ]; then
		ok "真机样本：长焦=id $_t（与主摄区分开了）"
	else
		bad "真机样本：长焦判定错：'$_t'"
	fi
else
	bad "缺少真机样本 test/fixtures/role/camera-list-mix2s.txt"
fi

# ---- ⑦ 缺数据时必须说"未知"，不许猜 --------------------------------------
_d7='0|Back|||5.6 4.2|4032 3024|100 3200|'
_all="$(roles_of "$_d7")"
case "$_all" in
	*"未知"*) ok "光圈与焦距都读不到 -> 角色标「未知」，不猜（$_all）" ;;
	*)        bad "缺数据时应标「未知」，实际：$_all" ;;
esac

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
