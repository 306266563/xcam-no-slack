#!/bin/sh
# ============================================================================
#  test/test-sensor-manual.sh —— 手工指定 sensor 型号的端到端检查
#
#  这道门存在的理由：这个功能是给"平台不暴露型号"的机型补数据的，
#  写错一行就等于给用户报错的硬件信息 —— 比不显示更糟。
#  而它的入口有三条（配置文件 / xcamctl sensor / 硬件规格显示），
#  靠手测必然漏掉其中一条。
#
#  在模拟设备里跑（不需要手机）：sh test/test-sensor-manual.sh
# ============================================================================
set -u
cd "$(dirname "$0")/.." || exit 1

PN=0; FN=0
oci() { PN=$((PN + 1)); printf '  [ok] %s\n' "$1"; }
bad() { FN=$((FN + 1)); printf '  [!!] %s\n' "$1"; }
ck()  { if [ "$2" = "$3" ]; then oci "$1"; else bad "$1（期望「$3」实际「$2」）"; fi; }
ckin(){ case "$2" in *"$3"*) oci "$1" ;; *) bad "$1（输出里没有「$3」）" ;; esac; }

# 所有检查都在模拟设备里跑，最后把结果带回来
run_sim() {
	sh tools/sim-device.sh xaga "$1" 2>&1
}

echo "手工 sensor 型号"

# ① 空表时必须老实说没有条目，不能输出空标题让人以为坏了
_o="$(run_sim 'sh "$MODDIR/system/bin/xcamctl" sensor list')"
ckin "空表提示" "$_o" "当前没有手工条目"

# ② 写入后文件里要有这一行，且格式是 id|型号
_o="$(run_sim 'sh "$MODDIR/system/bin/xcamctl" sensor set 0 S5KGW1 >/dev/null 2>&1
	grep "^0|" "$MODDIR/config/sensor-manual.list"')"
ck "写文件格式" "$_o" "0|S5KGW1"

# ③ list 要列得出来
_o="$(run_sim 'sh "$MODDIR/system/bin/xcamctl" sensor set 0 S5KGW1 >/dev/null 2>&1
	sh "$MODDIR/system/bin/xcamctl" sensor list')"
ckin "list 列出条目" "$_o" "S5KGW1"

# ④ 硬件规格与 cams 都要标出"手工指定"，否则用户不知道这值哪来的
_o="$(run_sim 'sh "$MODDIR/system/bin/xcamctl" sensor set 0 S5KGW1 >/dev/null 2>&1
	sh "$MODDIR/system/bin/xcamctl" cams 2>/dev/null')"
ckin "cams 标注来源" "$_o" "（手工指定）"

# ⑤ 重复写同一 id 只能留一条（不能越改越多）
_o="$(run_sim 'X="$MODDIR/system/bin/xcamctl"
	sh "$X" sensor set 0 S5KGW1 >/dev/null 2>&1
	sh "$X" sensor set 0 S5KHM2 >/dev/null 2>&1
	grep -c "^0|" "$MODDIR/config/sensor-manual.list"
	grep "^0|" "$MODDIR/config/sensor-manual.list"')"
ck "重复写入不叠加" "$_o" "1
0|S5KHM2"

# ⑥ 清单条：清掉 2 之后 0 还要在
_o="$(run_sim 'X="$MODDIR/system/bin/xcamctl"
	sh "$X" sensor set 0 S5KGW1 >/dev/null 2>&1
	sh "$X" sensor set 2 GC02M1 >/dev/null 2>&1
	sh "$X" sensor clear 2 >/dev/null 2>&1
	grep -c "^[0-9]" "$MODDIR/config/sensor-manual.list"
	grep "^0|" "$MODDIR/config/sensor-manual.list"')"
ck "清单条只删那一条" "$_o" "1
0|S5KGW1"

# ⑦ 全清
_o="$(run_sim 'X="$MODDIR/system/bin/xcamctl"
	sh "$X" sensor set 0 S5KGW1 >/dev/null 2>&1
	sh "$X" sensor clear all >/dev/null 2>&1
	grep -c "^[0-9]" "$MODDIR/config/sensor-manual.list" || true')"
ck "全清后无数据行" "$_o" "0"

# ⑧ 型号写中文要被拒 —— 写进去就是假数据
_o="$(run_sim 'sh "$MODDIR/system/bin/xcamctl" sensor set 2 超广角 >/dev/null 2>&1; echo "rc=$?"')"
ck "拒非法型号" "$_o" "rc=1"

# ⑨ 缺参数要被拒
_o="$(run_sim 'sh "$MODDIR/system/bin/xcamctl" sensor set >/dev/null 2>&1; echo "rc=$?"')"
ck "拒缺参数" "$_o" "rc=1"

# ⑩ 注释行不能被当成数据（表里默认就全是注释）
_o="$(run_sim 'awk "/^[[:space:]]*#/{next} /^[[:space:]]*$/{next}" "$MODDIR/config/sensor-manual.list" | grep -c . || true')"
ck "注释不算数据" "$_o" "0"

# ⑪ 厂商模块清单属性：格式解析要对
#    这两条属性（persist.vendor.camera.mi.module.info / infoext）是小米自家
#    写的"角色=型号;"表。实测联发科机型上 dumpsys 与 logcat 全文零型号命中，
#    而这两条属性一次给全四颗 —— 是目前 MTK 上唯一稳定的型号来源。
#    格式解析错一位就会报出错的型号，比不显示更糟，所以逐字段验。
_o="$(sh tools/sim-device.sh corot 'getprop persist.vendor.camera.mi.module.info')"
ck "清单属性可读" "$_o" "back_main=imx800;back_ultra=imx355;"

_o="$(sh tools/sim-device.sh corot '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_mi_sensor_map 2>/dev/null | grep -c .')"
ck "解析出四条" "$_o" "4"

_o="$(sh tools/sim-device.sh corot '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_mi_sensor_map 2>/dev/null | awk -F"\t" "\$2==\"back_main\"{print \$1}"')"
ck "主摄型号" "$_o" "imx800"

_o="$(sh tools/sim-device.sh corot '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_mi_sensor_of_role 超广角 back 2>/dev/null')"
ck "按角色取超广角" "$_o" "imx355"

_o="$(sh tools/sim-device.sh corot '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_mi_sensor_of_role 前置 front 2>/dev/null')"
ck "按角色取前置" "$_o" "imx596"

# 没有长焦的机型，问长焦必须返回空 —— 不能拿别的凑
_o="$(sh tools/sim-device.sh corot '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_mi_sensor_of_role 长焦 back 2>/dev/null')"
ck "无长焦时返回空" "$_o" ""

# 非小米机型没有这两条属性，不能报假型号
_o="$(sh tools/sim-device.sh polaris '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_mi_sensor_map 2>/dev/null | grep -c . || true')"
ck "非小米机型不报假" "$_o" "0"

# ---------------------------------------------------------------------------
# 外接 USB 摄像头不能算成前置
#
# 实测 REDMI K100 Pro Max：Camera2 报 9 个设备，其中 id 7/8 的 Facing 写的是
# Front，只有 android.lens.facing 才是 EXTERNAL。不排掉就会多报两颗前置，
# 摄像头数量直接错。真机上已经踩过一次。
# ---------------------------------------------------------------------------
# 写法说明：sim-device.sh 的第二个参数里要再引一次 $MODDIR，
# 用单引号包外层会被内层的单引号提前截断（踩过三次），这里统一用
# 双引号外层 + \" 转义内层。
_o="$(sh tools/sim-device.sh songyuan "
	. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
	xc_camera_list 2>/dev/null | grep -c external")"
ck "外接设备标成 external" "$_o" "2"

_o="$(sh tools/sim-device.sh songyuan "
	. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
	xc_camera_list 2>/dev/null | grep -ci front")"
ck "外接不算前置" "$_o" "1"

_o="$(sh tools/sim-device.sh songyuan "
	. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
	xc_camera_count 2>/dev/null")"
ck "摄像头数量不含外接" "$_o" "4"

# 外接不能参与角色判定：角色表里不该出现「外接」
_o="$(sh tools/sim-device.sh songyuan "
	. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
	xc_cam_role_map 2>/dev/null | grep -c 外接")"
ck "外接不参与角色判定" "$_o" "0"

# ---------------------------------------------------------------------------
# 型号识别完整性判据
#
# 旧判据拿"型号清单长度"比摄像头数，MIX 2S 上只认出 1 颗（vendor 目录里就 1 颗），
# 另外两颗靠底尺寸反推得出，却被报成"有 2 颗未能识别"。
# 现在必须逐颗判定：有清单型号或能反推出候选，都算识别到了。
# ---------------------------------------------------------------------------
_o="$(sh tools/sim-device.sh polaris '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	if xc_sensor_coverage 2>/dev/null; then echo complete; else echo incomplete; fi')"
ck "全靠反推也算识别完整" "$_o" "complete"

_o="$(sh tools/sim-device.sh songyuan '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	if xc_sensor_coverage 2>/dev/null; then echo complete; else echo incomplete; fi')"
ck "厂商清单齐全算完整" "$_o" "complete"

_o="$(sh tools/sim-device.sh xaga '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	if xc_sensor_coverage 2>/dev/null; then echo complete; else echo incomplete; fi')"
ck "五颗都能反推算完整" "$_o" "complete"

echo ""
echo "  通过: $PN   失败: $FN"
[ "$FN" -eq 0 ] || exit 1
exit 0
