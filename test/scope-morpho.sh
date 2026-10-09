#!/bin/sh
# ============================================================================
#  test/scope-morpho.sh —— 逐摄像头定向修改（night-tune scope 链路）功能验证
#
#  为什么需要这个测试
#
#  `xcamctl night-tune apply <帧数> <降噪> <范围>` 是用户最关心的功能之一
#  （"我只想调主摄，不想动其他"）。但它从来没有端到端验证过：
#    · PROJECT-STATE 附二明确写着"函数级已验证，链路未过"
#    · 附三又指出 camera id 校验当时"没加上"
#  这一整套用的是真实设备上的文件，本地不测就只能靠刷机 —— 而本项目
#  已经多次出现"语法合法 + 不报错 + 结果全空"的静默失效（光圈那次）。
#
#  测什么
#    ① `xc_camera_list` 解析 dumpsys -> `xc_cam_role_map` 定角色
#       -> `xc_cam_id_of_role` 角色转 id      ← 这一条链能不能走通
#    ② `xc_morpho_cam_ids` 能不能读出 morpho 里真实存在的 id
#    ③ `xc_patch_xml_floor` 第 5 参（camera id）只改指定的那一颗
#    ④ 负向：id 不存在时拒绝，而不是静默打到一个不存在的段上
#
#  怎么做到不刷机
#    把 MODDIR 指向一个临时目录，造出：
#      · 假的 dumpsys media.camera 输出（样本取自 project-docs/PROJECT-STATE.md 附三
#        记录的真实结构：字段名 `android.lens...` + 值在下一行）
#      · 假的 morpho_lowlight4.0.xml（<device name="polaris"> + camera 0/1）
#      · 假的 getprop（返回 ro.product.device=polaris）
#    然后直接 source xcam_common.sh 调函数。
#
#  用法: sh test/scope-morpho.sh [仓库根目录]
#  退出码: 0 = 通过, 1 = 失败
# ============================================================================

SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
TMP="${TMPDIR:-/tmp}/xcam-scope-$$"
PASS=0; FAIL=0

ok()  { PASS=$((PASS+1)); printf '  \033[32m[ok]\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31m[FAIL]\033[0m %s\n' "$1"; }

cleanup() { rm -rf "$TMP" 2>/dev/null; }
trap cleanup EXIT INT TERM

# ---- 0. 前置 ---------------------------------------------------------------
for need in system/bin/xcam_common.sh config/sensors.list config/night-floors.list; do
	if [ ! -f "$SRC/$need" ]; then
		printf '  [跳过] 缺少 %s\n' "$need"
		printf '\n  通过: 0   失败: 0   警告: 1\n'
		exit 0
	fi
done

mkdir -p "$TMP/mod/system/bin" "$TMP/mod/config" "$TMP/mod/run" \
         "$TMP/mod/profiles" "$TMP/fakeobj" "$TMP/vendor/etc" 2>/dev/null
[ -d "$TMP/mod" ] || { printf '  [跳过] 无法建立临时目录\n'; exit 0; }

cp "$SRC/system/bin/xcam_common.sh" "$TMP/mod/system/bin/" 2>/dev/null
cp "$SRC/config/sensors.list"       "$TMP/mod/config/"     2>/dev/null
cp "$SRC/config/night-floors.list"  "$TMP/mod/config/"     2>/dev/null

cat > "$TMP/mod/module.prop" <<'EOF'
id=xcam_no_slack
name=相机不摆烂
version=v1.0.1.1
EOF

# ---- 假的 dumpsys media.camera ---------------------------------------------
# 结构与 project-docs/PROJECT-STATE.md 附三记录的真实结构一致：
#   字段名是 android.lens.info.availableApertures / availableFocalLengths
#   值在字段名的下一行，写成 [1.8]
# 焦距刻意造成 1.85(超广角) / 4.216(主摄) / 7.0(长焦)
# ⚠ 长焦必须明显长于主摄：角色判定用比例阈值（>1.15 倍才算长焦）。
#   第一版写 5.0（只有 4.216 的 1.19 倍）勉强过线，改成 7.0 更贴近真实长焦
#   （真机 s5k3m3 相对主摄约 1.23 倍，台式长焦通常 1.5 倍以上）。
# 光圈也要有区分度：主摄必须是最快的（f 最小），否则判定不出主摄。
#   id0 f/2.4（超广角一般光圈较小）/ id1 f/1.8（主摄）/ id2 f/2.4（长焦）
cat > "$TMP/mod/run/fake-dumpsys.txt" <<'EOF'
    Camera ID: 0
    Facing: Back
    android.lens.info.availableApertures (90000): float[1]
      [2.4]
    android.lens.info.availableFocalLengths (90002): float[1]
      [1.85]
    android.sensor.info.sensitivityRange (90015): int[2]
      [100 3200]
    Hardware level: LIMITED
    Camera ID: 1
    Facing: Back
    android.lens.info.availableApertures (90000): float[1]
      [1.8]
    android.lens.info.availableFocalLengths (90002): float[1]
      [4.216]
    android.sensor.info.sensitivityRange (90015): int[2]
      [100 12800]
    Hardware level: LIMITED
    Camera ID: 2
    Facing: Back
    android.lens.info.availableApertures (90000): float[1]
      [2.4]
    android.lens.info.availableFocalLengths (90002): float[1]
      [7.0]
    android.sensor.info.sensitivityRange (90015): int[2]
      [100 3200]
    Hardware level: LIMITED
    Camera ID: 3
    Facing: Front
    android.lens.info.availableApertures (90000): float[1]
      [2.0]
    android.lens.info.availableFocalLengths (90002): float[1]
      [3.52]
    android.sensor.info.sensitivityRange (90015): int[2]
      [100 1600]
    Hardware level: LEGACY
EOF

# ---- 假的 getprop ----------------------------------------------------------
cat > "$TMP/fakebin-getprop" <<'EOF'
#!/bin/sh
case "$1" in
	ro.product.device)                          printf 'polaris\n' ;;
	ro.board.platform)                          printf 'sdm845\n' ;;
	ro.product.model)                           printf 'M1803D5XE\n' ;;
	ro.product.brand)                           printf 'Xiaomi\n' ;;
	ro.product.cpu.abi)                         printf 'arm64-v8a\n' ;;
	ro.build.version.sdk)                       printf '29\n' ;;
	persist.vendor.camera.logVerboseMask)       printf '0x0\n' ;;
	*)                                          printf '\n' ;;
esac
EOF
mkdir -p "$TMP/fakebin" 2>/dev/null
mv "$TMP/fakebin-getprop" "$TMP/fakebin/getprop" 2>/dev/null
chmod +x "$TMP/fakebin/getprop" 2>/dev/null
PATH="$TMP/fakebin:$PATH"; export PATH

# ---- 假的 dumpsys（只回应 media.camera）------------------------------------
cat > "$TMP/fakebin/dumpsys" <<EOF
#!/bin/sh
case "\$1" in
	media.camera) cat "$TMP/mod/run/fake-dumpsys.txt" ;;
	*) exit 0 ;;
esac
EOF
chmod +x "$TMP/fakebin/dumpsys" 2>/dev/null

# ---- 假的 morpho 配置（camera id 只有 0 和 1）------------------------------
# 刻意只有 0 和 1 —— 复现实测 MIX 2S 的情形：
#   morpho 里只有 0/1，而 dumpsys 报 4 颗后摄 + 1 颗前摄。
#   这正是"按角色解析出的 id 可能不在 morpho 里"的风险来源。
MORPHO="$TMP/vendor/etc/morpho_lowlight4.0.xml"
cat > "$MORPHO" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<MorphoLowLight>
  <device name="polaris">
    <camera id="0">
      <iso value="300">
        <mergenumber>1</mergenumber>
        <y_nr_level>1</y_nr_level>
      </iso>
      <iso value="3200">
        <mergenumber>1</mergenumber>
        <y_nr_level>1</y_nr_level>
      </iso>
    </camera>
    <camera id="1">
      <iso value="300">
        <mergenumber>1</mergenumber>
        <y_nr_level>1</y_nr_level>
      </iso>
    </camera>
    <!-- cam2 = 长焦。必须存在，否则"只改长焦"的档位测试会打空 -->
    <camera id="2">
      <iso value="300">
        <mergenumber>1</mergenumber>
        <y_nr_level>1</y_nr_level>
      </iso>
    </camera>
  </device>
  <device name="otherdevice">
    <camera id="0">
      <iso value="300">
        <mergenumber>1</mergenumber>
        <y_nr_level>1</y_nr_level>
      </iso>
    </camera>
  </device>
</MorphoLowLight>
EOF

# ---- 载入模块公共库 --------------------------------------------------------
MODDIR="$TMP/mod"
XC_CONF_DEFAULT="$TMP/mod/config/xcam.conf"
XC_CONF_APPLIED="$TMP/mod/run/applied.conf"
XC_LOG="$TMP/mod/run/xcam.log"
. "$SRC/system/bin/xcam_common.sh" 2>/dev/null

# 覆盖"发现 morpho 文件"的逻辑：本测试只有造出来的那一个文件
xc_morpho_find_all() { printf '%s\n' "$MORPHO"; }
xc_morpho_find()     { printf '%s\n' "$MORPHO"; }
# 只读分区判断：临时目录永远可写
xc_can_write() { return 0; }
# 静音日志
xc_debug() { :; }
xc_info()  { :; }
xc_warn()  { :; }
xc_err()   { printf '%s\n' "$*" >&2; }

printf '\n== 逐摄像头定向修改（scope 链路）==\n'

# ---- ① dumpsys -> 角色 ------------------------------------------------------
_cams="$(xc_camera_list 2>/dev/null)"
if [ -z "$_cams" ]; then
	bad "xc_camera_list 返回空（解析器没工作）"
else
	ok "xc_camera_list 解析出 $(printf '%s\n' "$_cams" | grep -c .) 颗摄像头"
	# 关键：光圈/焦距必须有值（这正是"光圈显示为空"那个 bug 的判据）
	_first="$(printf '%s\n' "$_cams" | head -n1)"
	_f2="$(printf '%s' "$_first" | cut -d'|' -f3)"
	_f4="$(printf '%s' "$_first" | cut -d'|' -f4)"
	if [ -n "$_f2" ] && [ -n "$_f4" ]; then
		ok "光圈/焦距解析出值（光圈=$_f2 焦距=$_f4）"
	else
		bad "光圈或焦距为空（光圈='$_f2' 焦距='$_f4'）—— 解析器回归了"
	fi
fi

# 角色映射：主摄取 sensor 面积最大那颗，其余按焦距与主摄比较定角色
# ⚠ 这是模块的实际规则（xc_cam_role_map 按焦距排序），不是"主摄=id0"：
#   焦距最短 = 超广角，中间 = 主摄，最长 = 长焦。
#   所以 dumpsys 里必须让主摄的焦距比长焦短，否则角色会反过来。
#       id0 焦距 1.85  -> 超广角
#       id1 焦距 4.216 -> 主摄    （主摄一般 4~5mm 等效最常用）
#       id2 焦距 5.0   -> 长焦
_roles="$(xc_cam_role_map 2>/dev/null)"
if [ -n "$_roles" ]; then
	ok "xc_cam_role_map 产出 $(printf '%s\n' "$_roles" | grep -c .) 条角色"
else
	bad "xc_cam_role_map 返回空"
fi

for _pair in "主摄:1" "超广角:0" "长焦:2" "前置:3"; do
	_role="${_pair%%:*}"; _exp="${_pair##*:}"
	_got="$(xc_cam_id_of_role "$_role" 2>/dev/null)"
	if [ "$_got" = "$_exp" ]; then
		ok "角色 $_role -> camera id $_got"
	else
		bad "角色 $_role 期望 id $_exp，实际 '${_got:-<空>}'"
	fi
done

# ===========================================================================
#  ⚠ 真机数据回归不在本文件里。
#
#  角色判定是真机实测暴露过 bug 的地方（同一颗主摄被暴露成多个逻辑 ID、
#  "最长焦距=主摄"假设不成立）。但真机样本不能硬编码进通用测试 ——
#  MIX 2S 只是测试机，不代表所有机型。所以：
#
#     · 通用逻辑的多机型验证 -> test/test-role-map.sh（单/双/三/四摄都测）
#     · 真机样本数据         -> test/fixtures/camera-list-mix2s.txt
#
#  本文件只负责"scope 链路"（档位文件 -> 范围 -> 只改指定摄像头），
#  用的是下面这套通用夹具，不含任何机型特有数值。
# ===========================================================================

# ---- ② morpho 里真实存在的 id ----------------------------------------------
# 夹具里 morpho 有 cam0/cam1/cam2（cam3 是前置，不在 morpho 里）
_ids="$(xc_morpho_cam_ids 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')"
if [ "$_ids" = "0 1 2" ]; then
	ok "xc_morpho_cam_ids 读出 morpho 里的 id: $_ids"
else
	bad "xc_morpho_cam_ids 期望 '0 1 2'，实际 '$_ids'"
fi

# ---- ③ 只改指定的那一颗 ----------------------------------------------------
# ⚠ 这两个辅助函数必须跟随 <device name="..."> 边界。
#   第一版漏了这一步，结果数到了另一个机型的段里（本文件里就有
#   otherdevice 段），把正确的结果误报成错误 —— 测试自身的 bug。
#   模块真正用的 xc_patch_xml_floor 是带 device 过滤的（awk 里 inDev），
#   所以这里必须跟它一致，否则测的不是同一个东西。
_DEV="polaris"
_vals_cam() {  # 打印 <device name=$_DEV> 下某 camera 某 tag 的全部值
	awk -v cam="$1" -v tag="$2" -v dev="$_DEV" '
		/<device[ \t]+name="/ {
			if (match($0, /name="[^"]*"/))
				inDev = (substr($0, RSTART + 6, RLENGTH - 7) == dev)
			next
		}
		/<camera[ \t]+id="[0-9]+"/ {
			if (inDev && match($0, /id="[0-9]+"/))
				cur = substr($0, RSTART + 4, RLENGTH - 5)
			next
		}
		inDev && cur == cam {
			if (match($0, "<" tag ">[0-9]+</" tag ">")) {
				v = substr($0, RSTART, RLENGTH); gsub(/[^0-9]/, "", v)
				printf "%s ", v
			}
		}
		END { printf "\n" }' "$MORPHO"
}

# 基线
_b0="$(cat "$MORPHO")"

# (a) 只改 camera 0
xc_patch_xml_floor "$MORPHO" polaris mergenumber 3 0 >/dev/null 2>&1
_c0="$(_vals_cam 0 mergenumber | tr -d ' ')"
_c1="$(_vals_cam 1 mergenumber | tr -d ' ')"
if [ "$_c0" = "33" ] && [ "$_c1" = "1" ]; then
	ok "scope=0 只改 cam0（cam0=33 cam1=1）"
else
	bad "scope=0 结果错误：cam0='$_c0' cam1='$_c1'（期望 33 / 1）"
fi

# (b) 只改 camera 1（从基线重来）
printf '%s\n' "$_b0" > "$MORPHO"
xc_patch_xml_floor "$MORPHO" polaris mergenumber 3 1 >/dev/null 2>&1
_c0="$(_vals_cam 0 mergenumber | tr -d ' ')"
_c1="$(_vals_cam 1 mergenumber | tr -d ' ')"
# cam0 有 2 个 ISO 档（都是 1）-> 未被改动时是 "11"；cam1 只有 1 个 -> "3"
if [ "$_c0" = "11" ] && [ "$_c1" = "3" ]; then
	ok "scope=1 只改 cam1（cam0=11 未动 cam1=3）"
else
	bad "scope=1 结果错误：cam0='$_c0' cam1='$_c1'（期望 11 / 3）"
fi

# (c) 全部（省略第 5 参）
printf '%s\n' "$_b0" > "$MORPHO"
xc_patch_xml_floor "$MORPHO" polaris mergenumber 2 >/dev/null 2>&1
_c0="$(_vals_cam 0 mergenumber | tr -d ' ')"
_c1="$(_vals_cam 1 mergenumber | tr -d ' ')"
if [ "$_c0" = "22" ] && [ "$_c1" = "2" ]; then
	ok "scope 省略 = 全部（cam0=22 cam1=2）"
else
	bad "scope 省略结果错误：cam0='$_c0' cam1='$_c1'（期望 22 / 2）"
fi

# (d) 只抬高不降低
# ⚠ 基线必须在抬高之后重新取 —— 第一版拿的是 _b0（原始 1），
#   而抬高后现值是 3，用旧基线比较必然不相等，把正确行为误报成 bug。
printf '%s\n' "$_b0" > "$MORPHO"
xc_patch_xml_floor "$MORPHO" polaris mergenumber 3 0 >/dev/null 2>&1
_raised="$(cat "$MORPHO")"
# 现在试着把它降低到 1：应当完全不改
xc_patch_xml_floor "$MORPHO" polaris mergenumber 1 0 >/dev/null 2>&1
_after="$(cat "$MORPHO")"
if [ "$_raised" = "$_after" ]; then
	ok "只抬高不降低：目标 1 < 现值 3 时不做改动"
else
	bad "「只抬高不降低」失效 —— 现值被改小了"
fi

# (d2) 幂等：已经等于目标值时再打一次，文件不该变
xc_patch_xml_floor "$MORPHO" polaris mergenumber 3 0 >/dev/null 2>&1
if [ "$_raised" = "$(cat "$MORPHO")" ]; then
	ok "幂等：现值已 >= 目标时重复执行无改动"
else
	bad "非幂等：重复执行同一补丁却改动了文件"
fi

# (e) 不碰其它机型的段
if grep -A3 'name="otherdevice"' "$MORPHO" | grep -q '<mergenumber>1</mergenumber>'; then
	ok "其它机型的 morpho 段未被改动"
else
	bad "其它机型的 morpho 段被误改"
fi

# ---- ④ 负向：id 不存在时必须拒绝 -------------------------------------------
# 复现实测风险：morpho 只有 0/1，而角色可能解析出 2 或 3。
# 若不校验，补丁会打到一个不存在的段上 —— 静默无效。
#
# 这里直接验证 xcamctl 里那段校验的判据（id 是否在 xc_morpho_cam_ids 里）
_check_id() {
	_want="$1"
	_ids="$(xc_morpho_cam_ids 2>/dev/null)"
	[ -n "$_ids" ] || return 2          # fail-open：读不到就不拦
	for _i in $_ids; do
		[ "$_i" = "$_want" ] && return 0
	done
	return 1
}
if _check_id 0; then ok "id=0 通过校验（存在）"; else bad "id=0 应通过校验却被拒"; fi
if _check_id 1; then ok "id=1 通过校验（存在）"; else bad "id=1 应通过校验却被拒"; fi
if _check_id 2; then ok "id=2 通过校验（存在）"; else bad "id=2 应通过校验却被拒"; fi
# ⚠ 负向要用真正不存在的 id。加了 cam2 之后，"2 不存在"这条前提就没了 ——
#   第一版没跟着改，于是它开始误报（又一次"测试自身过期"）。
if _check_id 9; then
	bad "id=9 不存在于 morpho，却通过了校验（会静默无效）"
else
	ok "id=9 不存在于 morpho -> 被校验拦住（不会静默无效）"
fi
if _check_id 3; then
	bad "id=3（前置，不在 morpho 里）却通过了校验"
else
	ok "id=3 前置不在 morpho 里 -> 被拦住"
fi

# (f) 打到不存在的 id 上，文件不应该有任何变化
printf '%s\n' "$_b0" > "$MORPHO"
xc_patch_xml_floor "$MORPHO" polaris mergenumber 3 9 >/dev/null 2>&1
if [ "$(cat "$MORPHO")" = "$_b0" ]; then
	ok "对不存在的 camera id 打补丁：文件无变化（无副作用）"
else
	bad "对不存在的 camera id 打补丁却改动了文件"
fi

# ===========================================================================
#  ⑤ 档位文件里的范围参数（xml-floor-auto|标签|值|范围）
#
#  这是把 `xcamctl night-tune apply <值> <值> <范围>` 搬进 profile 的入口。
#  用户需求原话："可以调所有摄像头参数的那个命令可以改成脚本参数吗"。
#  必须端到端验证：档位文件 -> 解析 -> 只改指定摄像头。
# ===========================================================================

# RISK_LEVEL 必须不是 safe，否则 file 类指令会被整段跳过
mkdir -p "$TMP/mod/run" 2>/dev/null
cat > "$TMP/mod/config/xcam.conf" <<'EOF'
RISK_LEVEL=file
ENABLE_PROPS=true
ENABLE_XML=true
ENABLE_LIB=false
EOF
# ⚠ 必须把 XC_CONF_DEFAULT 指到刚写的这份 —— xc_conf 读的是这个变量。
#   第一版漏了这一步，于是 xc_conf 拿到默认值 safe，
#   xml 指令被门控正确拦住，却被我误判成"功能没生效"。
#   （教训：测试失败先怀疑测试，别急着怀疑被测代码）
XC_CONF_DEFAULT="$TMP/mod/config/xcam.conf"
: > "$TMP/mod/run/applied.conf"
XC_CONF_APPLIED="$TMP/mod/run/applied.conf"
XC_MODSTATE="$TMP/mod/run/state"

# 载入应用引擎（只定义函数；它开头只设一个变量，没有副作用）
. "$SRC/system/bin/xcam_apply.sh" 2>/dev/null
if ! command -v xc_apply_profile >/dev/null 2>&1; then
	bad "无法载入 xcam_apply.sh 的 xc_apply_profile（测试无法进行）"
else
	# 写一个测试档位：三条指令，分别针对主摄 / 长焦 / 全部
	_pt="$TMP/prof"; mkdir -p "$_pt/profiles/scope-test" 2>/dev/null
	cat > "$_pt/profiles/scope-test/overrides.list" <<'EOF'
xml-floor-auto|mergenumber|3|主摄
xml-floor-auto|y_nr_level|4|长焦
EOF
	# 直接调 xc_apply_profile 需要 profiles 在 MODDIR 下
	mkdir -p "$TMP/mod/profiles/scope-test" 2>/dev/null
	cp "$_pt/profiles/scope-test/overrides.list" "$TMP/mod/profiles/scope-test/overrides.list"

	_apply() { xc_apply_profile scope-test >/dev/null 2>&1; }

	# ⚠ 本测试的 morpho 夹具结构（期望值必须按它来，否则会像第一版那样误判）：
	#     cam0: 两个 ISO 档 -> 某标签被改后拼接成 "33"（两处都改）
	#     cam1: 一个 ISO 档    -> "3"
	#     cam2: 一个 ISO 档    -> "3"
	#     cam3: 前置，在 morpho 里不存在（用于负向测试）
	#   角色：cam0 超广角(1.85) / cam1 主摄(4.216) / cam2 长焦(5.0)

	# (a) 主摄 -> id1、长焦 -> id2
	printf '%s\n' "$_b0" > "$MORPHO"
	_apply
	_m1="$(_vals_cam 1 mergenumber | tr -d ' ')"
	_m0="$(_vals_cam 0 mergenumber | tr -d ' ')"
	_y2="$(_vals_cam 2 y_nr_level | tr -d ' ')"
	if [ "$_m1" = "3" ] && [ "$_m0" = "11" ]; then
		ok "档位范围=主摄：只改 cam1（cam1=3，cam0=11 未动）"
	else
		bad "档位范围=主摄 结果错误：cam1='$_m1' cam0='$_m0'（期望 3 / 11）"
	fi
	if [ "$_y2" = "4" ]; then
		ok "档位范围=长焦：只改 cam2 的 y_nr_level（cam2=4）"
	else
		bad "档位范围=长焦 结果错误：cam2='$_y2'（期望 4）"
	fi

	# (b) 省略范围 = 全部摄像头（cam0 两处都改 -> 22）
	printf '%s\n' "$_b0" > "$MORPHO"
	cat > "$TMP/mod/profiles/scope-test/overrides.list" <<'EOF'
xml-floor-auto|mergenumber|2
EOF
	_apply
	_a0="$(_vals_cam 0 mergenumber | tr -d ' ')"
	_a1="$(_vals_cam 1 mergenumber | tr -d ' ')"
	if [ "$_a0" = "22" ] && [ "$_a1" = "2" ]; then
		ok "档位省略范围：全部摄像头都抬高（cam0=22 cam1=2）"
	else
		bad "档位省略范围结果错误：cam0='$_a0' cam1='$_a1'（期望 22 / 2）"
	fi

	# (c) 数值范围 = 直接按 id
	printf '%s\n' "$_b0" > "$MORPHO"
	cat > "$TMP/mod/profiles/scope-test/overrides.list" <<'EOF'
xml-floor-auto|mergenumber|3|0
EOF
	_apply
	_c0n="$(_vals_cam 0 mergenumber | tr -d ' ')"
	_c1n="$(_vals_cam 1 mergenumber | tr -d ' ')"
	if [ "$_c0n" = "33" ] && [ "$_c1n" = "1" ]; then
		ok "档位范围=数字 id：只改 cam0（cam0=33 cam1=1）"
	else
		bad "档位范围=数字 id 结果错误：cam0='$_c0n' cam1='$_c1n'（期望 33 / 1）"
	fi

	# (d) 负向：不存在的 id 必须被拦住，文件不动
	printf '%s\n' "$_b0" > "$MORPHO"
	cat > "$TMP/mod/profiles/scope-test/overrides.list" <<'EOF'
xml-floor-auto|mergenumber|3|9
EOF
	_apply
	if [ "$(cat "$MORPHO")" = "$_b0" ]; then
		ok "档位范围=不存在的 id(9)：文件无变化（被校验拦住）"
	else
		bad "档位范围=不存在的 id(9) 却改动了文件"
	fi

	# (e) 负向：非法范围必须报错跳过，文件不动（不能静默当"全部"）
	printf '%s\n' "$_b0" > "$MORPHO"
	cat > "$TMP/mod/profiles/scope-test/overrides.list" <<'EOF'
xml-floor-auto|mergenumber|3|不存在的角色
EOF
	_apply
	if [ "$(cat "$MORPHO")" = "$_b0" ]; then
		ok "档位范围=非法角色：文件无变化（报错跳过，未扩大成全部）"
	else
		bad "档位范围=非法角色却改动了文件（可能被静默当成'全部'）"
	fi

	# (f) 负向：非法数值必须报错跳过，不能带着垃圾改文件
	printf '%s\n' "$_b0" > "$MORPHO"
	cat > "$TMP/mod/profiles/scope-test/overrides.list" <<'EOF'
xml-floor-auto|mergenumber|abc|主摄
EOF
	_apply
	if [ "$(cat "$MORPHO")" = "$_b0" ]; then
		ok "档位数值非法(abc)：文件无变化（报错跳过）"
	else
		bad "档位数值非法(abc) 却改动了文件"
	fi

	# (g) 负向：RISK_LEVEL=safe 时必须整段跳过（安全门控）
	printf '%s\n' "$_b0" > "$MORPHO"
	cat > "$TMP/mod/config/xcam.conf" <<'EOF'
RISK_LEVEL=safe
ENABLE_PROPS=true
ENABLE_XML=true
ENABLE_LIB=false
EOF
	: > "$TMP/mod/run/applied.conf"
	cat > "$TMP/mod/profiles/scope-test/overrides.list" <<'EOF'
xml-floor-auto|mergenumber|3
EOF
	_apply
	if [ "$(cat "$MORPHO")" = "$_b0" ]; then
		ok "RISK_LEVEL=safe：档位里的 xml 指令被硬拦截（文件无变化）"
	else
		bad "RISK_LEVEL=safe 却改了文件 —— 安全门控失效！"
	fi
	# 恢复成 file，避免影响后续
	cat > "$TMP/mod/config/xcam.conf" <<'EOF'
RISK_LEVEL=file
ENABLE_PROPS=true
ENABLE_XML=true
ENABLE_LIB=false
EOF
fi

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
