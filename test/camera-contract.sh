#!/bin/sh
#  test/camera-contract.sh —— Camera2 字段契约回归
#
#  为什么需要：
#    xc_camera_list 的 | 行是 parser、去重、角色、展示、诊断共用的协议。
#    以前每加一列都要按位置改多个消费者，漏一处只会静默错位。
#    这里锁住：字段清单只有一处；按名字读能处理空列和旧 8 列；
#    真实 parser 输出的列数、顺序与消费者读数一致。
#
#  用法: sh test/camera-contract.sh [仓库根目录]

SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  [ok]   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  [FAIL] %s\n' "$1"; }

for need in "$SRC/system/bin/xcam_common.sh" "$SRC/system/bin/xcamctl" "$SRC/system/bin/xcam-night" \
	"$SRC/test/fixtures/dumpsys-polaris-camera2.txt" \
	"$SRC/test/fixtures/dumpsys-polaris-camera2.expected"; do
	[ -f "$need" ] || { printf '  [跳过] 缺少 %s\n\n  通过: 0   失败: 0   警告: 1\n' "$need"; exit 0; }
done

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT INT TERM
mkdir -p "$T/fb" "$T/mod/run" "$T/mod/config" "$T/mod/system/bin"
cp "$SRC/config/"*.list "$T/mod/config/" 2>/dev/null
cp "$SRC/config/xcam.conf" "$T/mod/config/" 2>/dev/null
cp "$SRC/profiles" -r "$T/mod/" 2>/dev/null
cp "$SRC/system/bin/"* "$T/mod/system/bin/" 2>/dev/null
printf 'id=xcam_no_slack\nname=相机不摆烂\nversion=v1.8.7\n' > "$T/mod/module.prop"

cat > "$T/fb/getprop" <<'EOF'
#!/bin/sh
case "$1" in
  ro.product.device) printf 'polaris\n' ;;
  ro.board.platform) printf 'sdm845\n' ;;
  *) printf '\n' ;;
esac
EOF
chmod +x "$T/fb/getprop"
cat > "$T/fb/dumpsys" <<EOF
#!/bin/sh
case "\$1" in
  media.camera) cat "$SRC/test/fixtures/dumpsys-polaris-camera2.txt" ;;
  *) exit 0 ;;
esac
EOF
chmod +x "$T/fb/dumpsys"
printf '#!/bin/sh\nexit 0\n' > "$T/fb/cmd"; chmod +x "$T/fb/cmd"
printf '#!/bin/sh\nexit 0\n' > "$T/fb/service"; chmod +x "$T/fb/service"
printf '#!/bin/sh\nexit 0\n' > "$T/fb/sleep"; chmod +x "$T/fb/sleep"

PATH="$T/fb:$PATH"; export PATH
MODDIR="$T/mod"
XC_CONF_DEFAULT="$SRC/config/xcam.conf"
XC_CONF_APPLIED="$T/mod/run/applied.conf"
XC_LOG="$T/mod/run/a.log"
export MODDIR XC_CONF_DEFAULT XC_CONF_APPLIED XC_LOG

# 真实公共库，假系统命令；后面的 xc_camera_field 调用不经过桩函数。
. "$SRC/system/bin/xcam_common.sh" >/dev/null 2>&1

printf '\n== Camera2 字段契约 ==\n'

# ---- ① 字段表：唯一来源、精确顺序、无重名 --------------------------------
_want_fields='id facing aperture focal physical pixel iso level rolling ae hyper'
_got_fields="${XC_CAMERA_FIELDS-}"
if [ "$_got_fields" = "$_want_fields" ]; then
	ok "XC_CAMERA_FIELDS 含 11 个字段且顺序正确"
else
	bad "XC_CAMERA_FIELDS 不符合契约：[$_got_fields]"
fi
_nf="$(printf '%s\n' "$_got_fields" | awk '{print NF}')"
_dups="$(printf '%s\n' "$_got_fields" | awk '{
	for (i = 1; i <= NF; i++) { if (seen[$i]++) d = d " " $i }
	print d
}')"
if [ "$_nf" = "11" ] && [ -z "$_dups" ]; then
	ok "字段表数量为 11 且无重复"
else
	bad "字段表数量=$_nf，重复字段=[$_dups]"
fi

if command -v xc_camera_field >/dev/null 2>&1; then
	ok "命名读取函数 xc_camera_field 已定义"
else
	bad "缺少 xc_camera_field，消费者只能继续按位置取列"
fi

field_is() {
	_label="$1"; _row="$2"; _name="$3"; _want="$4"
	_got="$(xc_camera_field "$_row" "$_name" 2>/dev/null)"
	_rc=$?
	if [ "$_rc" -eq 0 ] && [ "$_got" = "$_want" ]; then
		ok "$_label：$_name=[$_want]"
	else
		bad "$_label：$_name 期望 [$_want]，实际 [$_got]（rc=$_rc）"
	fi
}

fields_are() {
	_label="$1"; _row="$2"; _want="$3"
	shift 3
	_got="$(xc_camera_fields "$_row" "$@" 2>/dev/null)"
	_rc=$?
	if [ "$_rc" -eq 0 ] && [ "$_got" = "$_want" ]; then
		ok "$_label"
	else
		bad "$_label：期望 rc=0 且输出 [$_want]，实际 rc=$_rc，输出 [$_got]"
	fi
}

# ---- ② 命名读取：11 个字段全非空，含内部空格 --------------------------------
_full='7|Front|1.80|4.22|5.64 4.23|4032 3024|100 3200|FULL|12.5 ms|0 1 2 3 4|0.28354979'
field_is "标准行" "$_full" id '7'
field_is "标准行" "$_full" facing 'Front'
field_is "标准行" "$_full" aperture '1.80'
field_is "标准行" "$_full" focal '4.22'
field_is "标准行" "$_full" physical '5.64 4.23'
field_is "标准行" "$_full" pixel '4032 3024'
field_is "标准行" "$_full" iso '100 3200'
field_is "标准行" "$_full" level 'FULL'
field_is "标准行" "$_full" rolling '12.5 ms'
field_is "标准行" "$_full" ae '0 1 2 3 4'
field_is "标准行" "$_full" hyper '0.28354979'

# ---- ③ 边界：首列空、中间空、末尾连续空、可选全空 --------------------------
_edge='|Front||2.50||1024 768|||||'
_n="$(printf '%s\n' "$_edge" | awk -F'|' '{print NF}')"
[ "$_n" = "11" ] || bad "测试行 _edge 应为 11 列，实际 $_n"
field_is "首列空" "$_edge" id ''
field_is "首列空" "$_edge" facing 'Front'
field_is "中间空" "$_edge" aperture ''
field_is "中间空" "$_edge" focal '2.50'
field_is "中间空" "$_edge" physical ''
field_is "空后取值" "$_edge" pixel '1024 768'
field_is "末尾连续空" "$_edge" iso ''
field_is "末尾连续空" "$_edge" level ''
field_is "末尾连续空" "$_edge" rolling ''
field_is "末尾连续空" "$_edge" ae ''
field_is "末尾连续空" "$_edge" hyper ''

_sparse='3|Back|||||||||'
_n="$(printf '%s\n' "$_sparse" | awk -F'|' '{print NF}')"
[ "$_n" = "11" ] || bad "测试行 _sparse 应为 11 列，实际 $_n"
field_is "全空可选字段" "$_sparse" id '3'
field_is "全空可选字段" "$_sparse" facing 'Back'
field_is "全空可选字段" "$_sparse" aperture ''
field_is "全空可选字段" "$_sparse" hyper ''

_blank='||||||||||'
_n="$(printf '%s\n' "$_blank" | awk -F'|' '{print NF}')"
[ "$_n" = "11" ] || bad "测试行 _blank 应为 11 列，实际 $_n"
field_is "全空行" "$_blank" id ''
field_is "全空行" "$_blank" facing ''
field_is "全空行" "$_blank" rolling ''
field_is "全空行" "$_blank" hyper ''

# ---- ④ 旧 8 列输入：前 8 列照读，新 3 列视为空 ------------------------------
_legacy='9|Back|1.80|4.50|5.60 4.20|4032 3024|100 3200|FULL'
field_is "旧8列兼容" "$_legacy" id '9'
field_is "旧8列兼容" "$_legacy" aperture '1.80'
field_is "旧8列兼容" "$_legacy" level 'FULL'
field_is "旧8列兼容" "$_legacy" rolling ''
field_is "旧8列兼容" "$_legacy" ae ''
field_is "旧8列兼容" "$_legacy" hyper ''

_got="$(xc_camera_field "$_full" not_a_field 2>/dev/null)"
_rc=$?
if [ "$_rc" -eq 2 ] && [ -z "$_got" ]; then
	ok "未知字段被拒绝（rc=2，不输出任何列）"
else
	bad "未知字段应返回 2 且不输出，实际 rc=$_rc，输出=[$_got]"
fi

# ---- ④b 批量读取：一次调用保留空列、值内空格和请求顺序 ---------------------
if command -v xc_camera_fields >/dev/null 2>&1; then
	ok "批量读取函数 xc_camera_fields 已定义"
else
	bad "缺少 xc_camera_fields，同一行仍会按字段重复启动 awk"
fi
_us="$(printf '\037')"
_want_full="7${_us}Front${_us}1.80${_us}4.22${_us}5.64 4.23${_us}4032 3024${_us}100 3200${_us}FULL${_us}12.5 ms${_us}0 1 2 3 4${_us}0.28354979"
fields_are "批量标准行：11 个字段一次读出，内部空格不拆列" "$_full" "$_want_full" \
	id facing aperture focal physical pixel iso level rolling ae hyper
fields_are "批量按请求顺序返回：hyper id iso" "$_full" "0.28354979${_us}7${_us}100 3200" \
	hyper id iso
_want_edge="${_us}Front${_us}${_us}2.50${_us}${_us}1024 768${_us}${_us}${_us}${_us}${_us}"
fields_are "批量边界行：首列空、中间空、末尾五个空列均保留" "$_edge" "$_want_edge" \
	id facing aperture focal physical pixel iso level rolling ae hyper
fields_are "批量全空行：三个空字段仍是两个分隔符" "$_blank" "${_us}${_us}" id iso hyper
fields_are "批量旧8列：新增三列批量读回为空" "$_legacy" "${_us}${_us}" rolling ae hyper
_got="$(xc_camera_fields "$_full" id not_a_field 2>/dev/null)"
_rc=$?
if [ "$_rc" -eq 2 ] && [ -z "$_got" ]; then
	ok "批量未知字段被拒绝（rc=2，不输出半行）"
else
	bad "批量未知字段应返回 2 且不输出，实际 rc=$_rc，输出=[$_got]"
fi
_got="$(xc_camera_fields "$_full" 2>/dev/null)"
_rc=$?
if [ "$_rc" -eq 2 ] && [ -z "$_got" ]; then
	ok "批量缺少字段名被拒绝（rc=2，不输出空行）"
else
	bad "批量缺少字段名应返回 2 且不输出，实际 rc=$_rc，输出=[$_got]"
fi

# ---- ④c 位置读取禁令：自测旧坏例，再扫描生产脚本 ---------------------------
_pos_re='IFS=[^[:space:]]*\|[^[:space:]]*[[:space:]]+read[[:space:]]+-r[[:space:]]+_id[[:space:]]+_face([[:space:]]|$)|tolower[[:space:]]*\([[:space:]]*[$]2[[:space:]]*\)[[:space:]]*==[[:space:]]*[^[:alnum:]_[:space:]](back|front)[^[:alnum:]_[:space:]]|(^|[[:space:]])(_id|_face|_ap|_fl|_psz|_px|_iso|_lvl|_rs|_ae|_hf)=.*cut[[:space:]]+-d[^[:space:]]*\|[^[:space:]]*[[:space:]]+-f[[:space:]]*[0-9]|(^|[[:space:]])(_id|_face|_ap|_fl|_psz|_px|_iso|_lvl|_rs|_ae|_hf)=.*awk[[:space:]]+-F[^[:space:]]*\|[^[:space:]]*.*[$][0-9]'
pos_text_hits() {
	printf '%s\n' "$1" | grep -Eq "$_pos_re"
}
pos_file_hits() {
	grep -nE "$_pos_re" "$@"
}
_old_read="		IFS='|' read -r _id _face _ap _fl _ps _px _iso _lvl <<EOF"
if pos_text_hits "$_old_read"; then
	ok "静态禁令自测：识别旧的多变量 IFS 位置读取"
else
	bad "静态禁令漏掉旧的多变量 IFS 位置读取"
fi
_old_count='	tolower($2) == "back" { n++ }'
if pos_text_hits "$_old_count"; then
	ok "静态禁令自测：识别旧的分摄数位置比较"
else
	bad "静态禁令漏掉旧的分摄数位置比较"
fi
_old_cut='	_id="$(printf '\''%s'\'' "$_row" | cut -d'\''|'\'' -f1)"'
if pos_text_hits "$_old_cut"; then
	ok "静态禁令自测：识别 cut 取列后赋给摄像头字段"
else
	bad "静态禁令漏掉 cut 位置取值"
fi
_old_awk='	_face=$(printf "%s" "$_row" | awk -F"|" '\''{print $2}'\'')'
if pos_text_hits "$_old_awk"; then
	ok "静态禁令自测：识别 awk 数字列赋给摄像头字段"
else
	bad "静态禁令漏掉 awk 数字列取值"
fi
_pos_hits="$(pos_file_hits "$SRC/system/bin/xcam_common.sh" "$SRC/system/bin/xcamctl" "$SRC/system/bin/xcam-night")"
if [ -z "$_pos_hits" ]; then
	ok "生产脚本未发现已知的 Camera2 位置读取写法"
else
	bad "生产脚本仍有 Camera2 位置读取："
	printf '%s\n' "$_pos_hits" | while IFS= read -r _l; do printf '         %s\n' "$_l"; done
fi

# ---- ⑤ 真实 parser：列数与 schema 一致，真实值按名取对 ----------------------
rm -f "$T/mod/run/camlist.cache" "$T/mod/run/camlist.pid" "$T/mod/run/lastcams"
MODDIR="$MODDIR" sh -c '
	. "$1/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_camera_list
' sh "$SRC" > "$T/list.txt" 2> "$T/list.err"
_rc=$?
if [ "$_rc" -eq 0 ] && cmp -s "$T/list.txt" "$SRC/test/fixtures/dumpsys-polaris-camera2.expected"; then
	ok "真实 xc_camera_list 输出与 polaris 11 列预期逐字一致"
else
	bad "真实 xc_camera_list 输出偏离 polaris 预期（rc=$_rc）"
	sed -n '1,3p' "$T/list.err" | while IFS= read -r _l; do printf '         %s\n' "$_l"; done
fi

_badcols=0
_rows=0
while IFS= read -r _row; do
	[ -n "$_row" ] || continue
	_rows=$((_rows + 1))
	_n="$(printf '%s\n' "$_row" | awk -F'|' '{print NF}')"
	if [ "$_n" = "$_nf" ]; then
		ok "解析行 $_rows 的列数=$_n，与字段表一致"
	else
		bad "解析行 $_rows 有 $_n 列，字段表有 $_nf 个"
	fi
done < "$T/list.txt"
[ "$_rows" -gt 0 ] || bad "真实 parser 没有任何输出，契约测试没有测到解析器"

_real="$(sed -n '1p' "$T/list.txt")"
field_is "真实 polaris 第1行" "$_real" id '0'
field_is "真实 polaris 第1行" "$_real" iso '100 3200'
field_is "真实 polaris 第1行" "$_real" level 'FULL'
field_is "真实 polaris 第1行" "$_real" rolling ''
field_is "真实 polaris 第1行" "$_real" hyper '0.28354979'

# ---- ⑥ 消费者：physical / role / cams / night 读的是同一组命名列 --------------
_phys="$(xc_camera_list_physical 2>/dev/null)"
if [ "$_phys" = "$_real" ]; then
	ok "去重展示原样保留同一行（ID/ISO/level 不漂移）"
else
	bad "xc_camera_list_physical 输出与解析行不一致：[$_phys]"
fi
_pid="$(xc_camera_field "$_phys" id 2>/dev/null)"
_piso="$(xc_camera_field "$_phys" iso 2>/dev/null)"
_plvl="$(xc_camera_field "$_phys" level 2>/dev/null)"
if [ "$_pid|$_piso|$_plvl" = "0|100 3200|FULL" ]; then
	ok "physical 可命名读回相同 ID/ISO/level"
else
	bad "physical 命名读取不一致：[$_pid|$_piso|$_plvl]"
fi

_role="$(xc_cam_role_map 2>/dev/null | sed -n '1p')"
_rid="${_role%%|*}"
_rname="$(printf '%s\n' "$_role" | cut -d'|' -f2)"
if [ "$_rid" = "$_pid" ] && [ "$_rname" = "主摄" ]; then
	ok "角色映射读同一 ID 并判为主摄（$_role）"
else
	bad "角色映射不一致：role=[$_role]，physical id=[$_pid]"
fi

_camsout="$(sh "$MODDIR/system/bin/xcamctl" cams 2>&1)"
if printf '%s\n' "$_camsout" | grep -Fq 'ISO 100–3200'; then
	ok "xcamctl cams 的 Camera2 ISO 行仍为 100–3200"
else
	bad "xcamctl cams 未显示正确 ISO 区间"
fi
if printf '%s\n' "$_camsout" | grep -Fq 'AE 模式 OFF, ON, ON_AUTO_FLASH, ON_ALWAYS_FLASH, ON_AUTO_FLASH_REDEYE'; then
	ok "xcamctl cams 的 AE 模式列未错位"
else
	bad "xcamctl cams 的 AE 模式列缺失或错位"
fi
if printf '%s\n' "$_camsout" | grep -Eq '^[[:space:]]+0[[:space:]].*FULL'; then
	ok "xcamctl cams 的硬件等级 FULL 落在 ID 0 行"
else
	bad "xcamctl cams 的硬件等级缺失或落错行"
fi

_nightout="$(sh "$MODDIR/system/bin/xcam-night" keys 2>&1)"
_nrc=$?
if [ "$_nrc" -eq 0 ] && printf '%s\n' "$_nightout" | grep -Fq 'id=0  [主摄]'; then
	ok "xcam-night 读回同一 ID 与角色"
else
	bad "xcam-night 的 ID/角色偏离（rc=$_nrc）"
fi
if printf '%s\n' "$_nightout" | grep -Fq 'ISO   : 100 3200'; then
	ok "xcam-night 的 ISO 取自同一 fixture"
else
	bad "xcam-night 未显示正确 ISO 区间"
fi
if printf '%s\n' "$_nightout" | grep -Fq '合计: 后摄 1 颗、前摄 0 颗'; then
	ok "xcam-night 按命名 facing 计数"
else
	bad "xcam-night 的后摄/前摄计数偏离 fixture"
fi

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
