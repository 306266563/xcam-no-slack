#!/bin/sh
# test/test-apply-truth.sh —— 应用结果说真话 + 诊断冲突详情的离线回归
#
# 为什么要有这道门：
#   旧引擎把「调用过 xc_setprop / 扫过文件」都算生效，同值重写、门控跳过、
#   缺键缺项全被糊成一个虚高的数字；status 也只给冲突总数，用户无法定位。
#   本门只用临时模块副本、假 resetprop/getprop 和沙箱文件验证六类结果、
#   继承聚合、增强档落盘、status/diag 读取真实报告；不碰真机、不改正式 config/run。
#   diag 的 /sdcard 输出路径在测试副本中重定向到临时文件，其余命令体保持原样。
#   退出码 0 = 全过。

set -u
TR_ROOT="$(cd "$(dirname "$0")/.." && pwd)" || exit 1
TR_TMP="$(mktemp -d "${TMPDIR:-/tmp}/xcam-truth.XXXXXX")" || exit 1
trap 'rm -rf "$TR_TMP"' EXIT HUP INT TERM
TR_MOD="$TR_TMP/mod"
TR_PASS=0
TR_FAIL=0

tr_ok() { TR_PASS=$((TR_PASS + 1)); printf '  ok   %s\n' "$1"; }
tr_bad() { TR_FAIL=$((TR_FAIL + 1)); printf '  FAIL %s\n' "$1"; }
tr_eq() {
	if [ "$2" = "$3" ]; then tr_ok "$1"; else tr_bad "$1（期望 [$2]，实际 [$3]）"; fi
}
tr_has() {
	case "$2" in *"$1"*) tr_ok "$3" ;; *) tr_bad "$3（缺少 [$1]；实际: $2）" ;; esac
}
tr_report_row() {
	awk -F'|' -v scope="$1" -v name="$2" -v via="$3" '
		$1=="result" && $2==scope && $3==name && $4==via {
			printf "%s|%s|%s|%s|%s|%s", $5,$6,$7,$8,$9,$10
		}' "$TR_MOD/run/last_apply.tsv" 2>/dev/null | tail -n 1
}

echo '== 一、准备临时模块与假系统 ='
mkdir -p "$TR_MOD/run" "$TR_MOD/system/bin" "$TR_TMP/fakebin" "$TR_TMP/props" \
	"$TR_TMP/camera" "$TR_TMP/thermal" "$TR_TMP/xml" "$TR_TMP/enh" || exit 1
cp "$TR_ROOT/module.prop" "$TR_MOD/" || exit 1
cp "$TR_ROOT/system/bin/xcam_common.sh" "$TR_ROOT/system/bin/xcam_apply.sh" \
	"$TR_ROOT/system/bin/xcamctl" "$TR_MOD/system/bin/" || exit 1
cp -R "$TR_ROOT/config" "$TR_MOD/" || exit 1
: > "$TR_MOD/run/applied.conf"

cat > "$TR_TMP/fakebin/getprop" <<'SH'
#!/bin/sh
case "${1:-}" in
	ro.product.brand) printf 'Xiaomi\n' ;;
	ro.product.device|ro.product.vendor.device) printf 'truthdev\n' ;;
	ro.board.platform) printf 'sm8550\n' ;;
	init.svc.*) printf 'running\n' ;;
esac
if [ -f "$FC_STATE/${1:-}" ]; then cat "$FC_STATE/${1:-}"; fi
exit 0
SH
cat > "$TR_TMP/fakebin/resetprop" <<'SH'
#!/bin/sh
[ "${1:-}" = "-n" ] && shift
[ "$#" -ge 2 ] || exit 1
# 写命令假报成功但值没变，用来验证 apply 只认写后核对，不认退出码。
[ "$1" = "ro.xcam.verifyfail" ] && exit 0
printf '%s' "$2" > "$FC_STATE/$1" || exit 1
printf '%s=%s\n' "$1" "$2" >> "$FC_LOG"
exit 0
SH
cat > "$TR_TMP/fakebin/dumpsys" <<'SH'
#!/bin/sh
exit 0
SH
cat > "$TR_TMP/fakebin/pm" <<'SH'
#!/bin/sh
exit 1
SH
chmod +x "$TR_TMP/fakebin/getprop" "$TR_TMP/fakebin/resetprop" \
	"$TR_TMP/fakebin/dumpsys" "$TR_TMP/fakebin/pm"

MODDIR="$TR_MOD"; export MODDIR
XC_LOG="$TR_TMP/test.log"; export XC_LOG
XC_STAGE="test"; export XC_STAGE
FC_STATE="$TR_TMP/props"; export FC_STATE
FC_LOG="$TR_TMP/props.log"; export FC_LOG
PATH="$TR_TMP/fakebin:$PATH"; export PATH

. "$TR_MOD/system/bin/xcam_common.sh" || exit 1
. "$TR_MOD/system/bin/xcam_apply.sh" || exit 1
xc_conf_init
# 引擎末尾会探 HAL 并操作熔断计数；本门只验证应用计数，不让沙箱无相机被记成故障。
xc_camera_health() { return 0; }
xc_fuse_reset() { return 0; }

TR_CAMDIR="$TR_TMP/camera"
printf 'sameKey=sameVal\n' > "$TR_CAMDIR/camxoverridesettings.txt"
printf '[CPU]\nset_point 50000 51000\n' > "$TR_TMP/thermal/thermal-test.conf"
printf 'keep' > "$TR_TMP/props/ro.xcam.same"

xc_conf_set RISK_LEVEL file >/dev/null 2>&1
xc_conf_set ENABLE_PROPS true >/dev/null 2>&1
xc_conf_set ENABLE_XML true >/dev/null 2>&1
xc_conf_set ENABLE_LIB false >/dev/null 2>&1

# base：每条真实路径各两条，外加 add 开关拦截、raw 安全拦截、未知指令失败、thermal 待合并。
mkdir -p "$TR_MOD/profiles/base"
{
	printf '%s\n' 'prop-set|ro.xcam.changed|new'
	printf '%s\n' 'prop|ro.xcam.same|keep'
	printf '%s\n' 'prop-if-exists|ro.xcam.absent|1'
	printf '%s\n' 'prop-set|ro.xcam.verifyfail|1'
	printf 'file|%s|camxoverridesettings.txt|sameKey|sameVal\n' "$TR_CAMDIR"
	printf 'file|%s|camxoverridesettings.txt|newKey|newVal\n' "$TR_CAMDIR"
	printf 'file|%s|no-such-*.xml|newKey|newVal\n' "$TR_CAMDIR"
	printf 'add|%s|dummy.bin\n' "$TR_TMP/enh"
	printf '%s\n' 'raw|echo should-not-run'
	printf '%s\n' 'bogus|whatever'
	printf 'thermal-raise|%s|thermal*.conf|3000|55000\n' "$TR_TMP/thermal"
} > "$TR_MOD/profiles/base/overrides.list"

echo '== 二、首轮 apply：改值/同值/拦截/缺项/失败/待合并各算各的 =='
TR_OUT="$(xc_thermal_reset; xc_apply_profile base 2>&1)"
tr_eq 'base 首轮六类摘要' '2|2|2|2|2|1' "$(tr_report_row primary base -)"
tr_has '本次结果（含继承）：改值 2 · 同值 2 · 拦截 2 · 缺项 2 · 失败 2 · 待合并 1' "$TR_OUT" 'stdout 与报告使用同一口径'
tr_eq '文件只追加真正缺的新键，同值键不重写' '1' "$(grep -c '^newKey=newVal$' "$TR_CAMDIR/camxoverridesettings.txt")"
tr_eq '文件里旧值保持原样' 'sameKey=sameVal' "$(grep '^sameKey=' "$TR_CAMDIR/camxoverridesettings.txt")"
if [ -f "$TR_MOD/local/dummy.bin" ]; then tr_bad 'ENABLE_LIB=false 仍安装了 add 文件'; else tr_ok 'ENABLE_LIB=false 拦截 add，不落文件'; fi

echo '== 三、thermal 待合并最终落盘，报告仍不把 pending 冒充 changed =='
xc_thermal_commit >/dev/null 2>&1
tr_eq 'thermal 按合并器真正抬高两个阈值' 'set_point 53000 54000' "$(grep '^set_point ' "$TR_TMP/thermal/thermal-test.conf")"
tr_eq 'thermal 落盘后报告仍保留待合并 1' '2|2|2|2|2|1' "$(tr_report_row primary base -)"

echo '== 四、第二轮 apply：已有值只计同值，不再虚报改值 =='
TR_OUT="$(xc_thermal_reset; xc_apply_profile base 2>&1)"
tr_eq 'base 第二轮六类摘要' '0|4|2|2|2|1' "$(tr_report_row primary base -)"
tr_has '本次结果（含继承）：改值 0 · 同值 4 · 拦截 2 · 缺项 2 · 失败 2 · 待合并 1' "$TR_OUT" '第二轮摘要不报改值'
tr_has '这个档位本轮没有改出任何新值' "$TR_OUT" '改值为零时解释原因'

echo '== 五、RISK_LEVEL=safe：文件/复制/raw 全部记拦截且不写文件 =='
mkdir -p "$TR_MOD/profiles/riskcase"
printf 'copy-source\n' > "$TR_TMP/enh/copy-source.bin"
{
	printf 'file|%s|camxoverridesettings.txt|blockedKey|1\n' "$TR_CAMDIR"
	printf 'copy|%s|%s\n' "$TR_TMP/enh/copy-source.bin" "$TR_TMP/enh/copy-dest.bin"
	printf '%s\n' 'raw|echo should-not-run'
} > "$TR_MOD/profiles/riskcase/overrides.list"
xc_conf_set RISK_LEVEL safe >/dev/null 2>&1
xc_conf_set ENABLE_LIB true >/dev/null 2>&1
TR_OUT="$(xc_apply_profile riskcase 2>&1)"
tr_eq 'safe 下三条均被门控拦截' '0|0|3|0|0|0' "$(tr_report_row primary riskcase -)"
tr_eq 'safe 下没有追加 blockedKey' '0' "$(grep -c '^blockedKey=' "$TR_CAMDIR/camxoverridesettings.txt")"
if [ -f "$TR_TMP/enh/copy-dest.bin" ]; then tr_bad 'safe 下 copy 仍写出目标文件'; else tr_ok 'safe 下 copy 未执行'; fi
xc_conf_set RISK_LEVEL file >/dev/null 2>&1
xc_conf_set ENABLE_LIB false >/dev/null 2>&1

echo '== 六、继承汇总到最外层；缺父档、换档后不串旧父名 =='
mkdir -p "$TR_MOD/profiles/inh-parent" "$TR_MOD/profiles/inh-child" \
	"$TR_MOD/profiles/single" "$TR_MOD/profiles/orphan"
printf '%s\n' 'inh-parent' > "$TR_MOD/profiles/inh-child/base"
printf '%s\n' 'ghost-base' > "$TR_MOD/profiles/orphan/base"
{
	printf '%s\n' 'prop-set|ro.xcam.parentchanged|p'
	printf '%s\n' 'prop-if-exists|ro.xcam.absent|1'
} > "$TR_MOD/profiles/inh-parent/overrides.list"
{
	printf '%s\n' 'prop-set|ro.xcam.same|keep'
	printf '%s\n' 'bogus-child|whatever'
	printf 'file|%s|no-such-child-*.xml|x|1\n' "$TR_CAMDIR"
} > "$TR_MOD/profiles/inh-child/overrides.list"
printf '%s\n' 'prop-set|ro.xcam.single|s' > "$TR_MOD/profiles/single/overrides.list"
printf '%s\n' 'prop-set|ro.xcam.same|keep' > "$TR_MOD/profiles/orphan/overrides.list"

TR_OUT="$(xc_apply_profile inh-child 2>&1)"
tr_eq '子档摘要包含父档改值/缺项与子档自己的结果' '1|1|0|2|1|0' "$(tr_report_row primary inh-child -)"
tr_has '本次结果（含继承）：改值 1 · 同值 1 · 拦截 0 · 缺项 2 · 失败 1 · 待合并 0' "$TR_OUT" '继承六类汇总正确'
tr_has '另含继承：inh-parent' "$TR_OUT" '继承摘要点明父档名'
TR_OUT="$(xc_apply_profile single 2>&1)"
case "$TR_OUT" in
	*'另含继承'*) tr_bad '换档后摘要仍带上一轮的父档名' ;;
	*) tr_ok '换档后摘要不串上一轮父档名' ;;
esac
TR_OUT="$(xc_apply_profile orphan 2>&1)"
tr_eq '父档不存在计入继承链缺项，子档本身仍应用' '0|1|0|1|0|0' "$(tr_report_row primary orphan -)"
tr_has 'profile 不存在: ghost-base' "$TR_OUT" '缺父档有明确报错'

echo '== 七、底层写入函数的细分结果（同值不重写、缺项不记失败） =='
cat > "$TR_TMP/xml/camera_config.xml" <<'XML'
<Settings>
    <Setting name="sameXml" value="already"/>
    <Setting name="changeXml" value="old"/>
</Settings>
XML
xc_patch_override "$TR_TMP/xml" camera_config.xml sameXml already >/dev/null 2>&1
tr_eq 'name/value XML 已是目标值应报 same' 'same' "${XC_PATCH_RESULT:-}"
xc_patch_override "$TR_TMP/xml" camera_config.xml changeXml new >/dev/null 2>&1
tr_eq 'name/value XML 旧值不同应报 changed' 'changed' "${XC_PATCH_RESULT:-}"
tr_has '<Setting name="changeXml" value="new"/>' "$(cat "$TR_TMP/xml/camera_config.xml")" 'XML 只改值且结构保留'
tr_has '<Setting name="sameXml" value="already"/>' "$(cat "$TR_TMP/xml/camera_config.xml")" 'XML 同值节点未动'
xc_patch_override "$TR_TMP/xml" camera_config.xml absentXml new >/dev/null 2>&1
tr_eq 'XML 节点不存在不能追加，应报 missing' 'missing' "${XC_PATCH_RESULT:-}"

# 一份 glob 命中两份文件、其中一份写失败：整条必须落 failed，不能被另一份 changed 掩盖。
mkdir -p "$TR_TMP/mixed"
printf 'k=old\n' > "$TR_TMP/mixed/a.conf"
printf 'k=old\n' > "$TR_TMP/mixed/b.conf"
xc_write_atomic() {
	case "$2" in
		*b.conf) return 1 ;;
		*) cp -f "$1" "$2" ;;
	esac
}
xc_patch_override "$TR_TMP/mixed" '*.conf' k new >/dev/null 2>&1
tr_eq '多文件部分写失败聚合为 failed' 'failed' "${XC_PATCH_RESULT:-}"
tr_eq '部分成功文件确实已改值' 'k=new' "$(cat "$TR_TMP/mixed/a.conf")"
tr_eq '失败文件保持旧值' 'k=old' "$(cat "$TR_TMP/mixed/b.conf")"
. "$TR_MOD/system/bin/xcam_common.sh" || exit 1

cat > "$TR_TMP/xml/morpho.xml" <<'XML'
<device name="truthdev">
 <camera id="0">
  <mergenumber>1</mergenumber>
  <y_nr_level>4</y_nr_level>
 </camera>
 <camera id="1">
  <mergenumber>2</mergenumber>
 </camera>
</device>
XML
xc_patch_xml_floor "$TR_TMP/xml/morpho.xml" truthdev mergenumber 3 >/dev/null 2>&1
tr_eq 'xml-floor 此次真的抬高应报 changed' 'changed' "${XC_PATCH_RESULT:-}"
tr_eq '两个摄像头的 mergenumber 都抬到 3' '2' "$(grep -c '<mergenumber>3</mergenumber>' "$TR_TMP/xml/morpho.xml")"
xc_patch_xml_floor "$TR_TMP/xml/morpho.xml" truthdev mergenumber 3 >/dev/null 2>&1
tr_eq 'xml-floor 已达标应报 same' 'same' "${XC_PATCH_RESULT:-}"
xc_patch_xml_floor "$TR_TMP/xml/no-such-file.xml" truthdev mergenumber 3 >/dev/null 2>&1
tr_eq 'xml-floor 文件不存在应报 missing' 'missing' "${XC_PATCH_RESULT:-}"
xc_patch_xml_floor "$TR_TMP/xml/morpho.xml" truthdev mergenumber abc >/dev/null 2>&1
tr_eq 'xml-floor 最小值畸形应报 failed' 'failed' "${XC_PATCH_RESULT:-}"

echo '== 八、增强档落盘：主档保留，缺失档位单列缺项 =='
mkdir -p "$TR_MOD/profiles/enh-main" "$TR_MOD/profiles/fast-camera"
printf '%s\n' 'prop-set|ro.xcam.enhmain|m' > "$TR_MOD/profiles/enh-main/overrides.list"
{
	printf '%s\n' 'prop-set|ro.xcam.fast|f'
	printf '%s\n' 'prop-if-exists|ro.xcam.absent|1'
} > "$TR_MOD/profiles/fast-camera/overrides.list"
for TR_KEY in ENABLE_PERF_THREAD ENABLE_PERF_THERMAL ENABLE_VIDEO_STABLE ENABLE_MTK_LIVEVIEW \
	ENABLE_NIGHT_MULTIFRAME ENABLE_FAST_CAMERA ENABLE_PERF_CAMERA ENABLE_LEICA_THEME \
	ENABLE_LEICA_M9 ENABLE_LEICA_M3; do
	xc_conf_set "$TR_KEY" false >/dev/null 2>&1
done
xc_conf_set ENABLE_FAST_CAMERA true >/dev/null 2>&1
xc_conf_set ENABLE_VIDEO_STABLE true >/dev/null 2>&1
TR_OUT="$(xc_thermal_reset; xc_apply_profile enh-main 2>&1)"
TR_OUT_ENH="$(xc_apply_enhancements 2>&1)"
tr_eq '主档结果一行' '1|0|0|0|0|0' "$(tr_report_row primary enh-main -)"
tr_eq 'fast-camera 增强档真实写值并记缺键' '1|0|0|1|0|0' "$(tr_report_row enhance fast-camera ENABLE_FAST_CAMERA)"
tr_eq '开了开关但缺档位仍落一条缺项记录' '0|0|0|1|0|0' "$(tr_report_row enhance video-stable ENABLE_VIDEO_STABLE)"
tr_eq '增强档不改写主档位 state' 'enh-main' "$(cat "$TR_MOD/run/state" 2>/dev/null)"
tr_eq 'ACTIVE_PROFILE 仍是用户主档' 'enh-main' "$(grep '^ACTIVE_PROFILE=' "$TR_MOD/run/applied.conf" | tail -n 1 | cut -d= -f2-)"

echo '== 九、status / diag：读同一份事实，展示候选对象、原因与强弱 =='
# 载入真实 xcamctl 函数体：只去掉末尾 main 调用，并把 diag 的 /sdcard 输出重定向到临时文件。
awk '
	/_out="\/sdcard\/xcam-diag-/ { print "_out=\"$XCAM_TEST_DIAG_OUT\""; next }
	/^main "\$@"$/ { next }
	{ print }
' "$TR_MOD/system/bin/xcamctl" > "$TR_TMP/xcamctl-functions.sh" || exit 1
. "$TR_TMP/xcamctl-functions.sh" || exit 1
xc_camera_health() { return 0; }
xc_detect_conflicts() {
	printf '%s\n' 'module|other-camera-mod|modifies camera files'
	printf '%s\n' 'module|prop-mod|sets camera properties'
	printf '%s\n' 'module|text-mod|describes itself as camera-related'
	printf '%s\n' 'prop|persist.vendor.camera.test|当前值 third 既非原值(orig)也非本模块所写(mine)，可能有其他模块在改'
	printf '%s\n' 'pkg|com.android.camera|系统相机（正常）'
}

# 报告里没有 leica-theme 的记录，但开关已开：不能默认为成功或悄悄不显示。
xc_conf_set ENABLE_LEICA_THEME true >/dev/null 2>&1
TR_STATUS="$(xc_cmd_status 2>&1)"
tr_has '最近应用   : ' "$TR_STATUS" 'status 读取最近一轮运行信息'
tr_has '（阶段 test）' "$TR_STATUS" 'status 展示真实阶段'
tr_has '当前profile: enh-main' "$TR_STATUS" 'status 展示主档仍为 enh-main'
tr_has '主档结果   : enh-main · 改值 1 · 同值 0 · 拦截 0 · 缺项 0 · 失败 0 · 待合并 0' "$TR_STATUS" 'status 主档六类与报告一致'
printf '%s\n' "$TR_STATUS" | grep -Eq 'fast-camera +改值 1 · 同值 0 · 拦截 0 · 缺项 1 · 失败 0 · 待合并 0' \
	&& tr_ok 'status 展示 fast-camera 的改值与缺项' || tr_bad "status 没有 fast-camera 的六类行: $TR_STATUS"
printf '%s\n' "$TR_STATUS" | grep -Eq 'video-stable +改值 0 · 同值 0 · 拦截 0 · 缺项 1 · 失败 0 · 待合并 0' \
	&& tr_ok 'status 展示 video-stable 的缺项记录' || tr_bad "status 没有 video-stable 的六类行: $TR_STATUS"
tr_has '尚无记录（ENABLE_LEICA_THEME=true，但最近一次完整应用没有它；重新应用后再看）' "$TR_STATUS" '已启用但上轮没跑的增强档显示尚无记录'
tr_has '发现 4 处需注意' "$TR_STATUS" 'status 冲突计数不含正常 pkg 信息'
tr_has '· 模块 other-camera-mod：模块文件树含 camera/libcamx 等相机相关路径（仅路径关联，未比对具体键）' "$TR_STATUS" 'status 展示模块路径候选与信号强弱'
tr_has '· 模块 prop-mod：脚本或 .prop 文本含相机属性名（仅文本命中，未核对是否实际设置）' "$TR_STATUS" 'status 展示属性文本候选与信号强弱'
tr_has '· 模块 text-mod：仅 module.prop 的自我介绍提到相机（最弱信号，可能误报）' "$TR_STATUS" 'status 展示自我介绍候选与误报提示'
tr_has '· 属性 persist.vendor.camera.test：当前值 third 既非原值(orig)也非本模块所写(mine)' "$TR_STATUS" 'status 展示占用属性的当前/原值/写入值证据'
tr_has '（以上是启发式候选，不等于已证实争抢；同一键才叫确认冲突）' "$TR_STATUS" 'status 明确启发式候选不是确认冲突'

TR_DIAG="$TR_TMP/diag.txt"
export XCAM_TEST_DIAG_OUT="$TR_DIAG"
xc_cmd_dump() { printf 'TR_DUMP_MARKER\n'; }
xc_camera_dirs() { printf '%s\n' "$TR_CAMDIR"; }
xc_stock_camera_pkgs() { :; }
xc_devsig() { printf 'sig=test;'; }
TR_DIAG_STDOUT="$(xc_cmd_diag 2>&1)"
if [ -s "$TR_DIAG" ]; then tr_ok 'diag 写出诊断文件'; else tr_bad "diag 未写出文件: $TR_DIAG_STDOUT"; fi
TR_DIAG_TEXT="$(cat "$TR_DIAG" 2>/dev/null)"
tr_has '===== 冲突检测详情（全部候选，供人工核对）=====' "$TR_DIAG_TEXT" 'diag 包含独立冲突详情段'
tr_has '[需注意/模块候选] other-camera-mod' "$TR_DIAG_TEXT" 'diag 列出模块候选对象名'
tr_has '信号：模块文件树含 camera/libcamx 等相机相关路径（仅路径关联，未比对具体键）' "$TR_DIAG_TEXT" 'diag 翻译并保留路径信号强弱'
tr_has '[需注意/属性当前值异常] persist.vendor.camera.test' "$TR_DIAG_TEXT" 'diag 单列属性异常与证据'
tr_has '[信息/已装相机应用] com.android.camera' "$TR_DIAG_TEXT" 'diag 把已装相机应用标为信息而非告警'
tr_has '判读：module 是启发式候选（路径/文本/描述关联），不等于已证实争抢' "$TR_DIAG_TEXT" 'diag 解释判读边界'
tr_has 'TR_DUMP_MARKER' "$TR_DIAG_TEXT" 'diag 原有 dump 段仍执行'

echo '== 十、旧版没有报告：明确说尚无记录，不猜数字 =='
rm -f "$TR_MOD/run/last_apply.tsv"
TR_OLD="$(xc_cmd_status 2>&1)"
tr_has '最近应用   : 尚无结构化结果（旧版记录或还没完整应用过）' "$TR_OLD" '缺报告时 status 明示没有结构化结果'
tr_has '尚无记录（ENABLE_FAST_CAMERA=true，但最近一次完整应用没有它；重新应用后再看）' "$TR_OLD" '缺报告时已启用增强档不假装成功'
case "$TR_OLD" in
	*'主档结果'*) tr_bad '无报告仍打印主档结果' ;;
	*) tr_ok '无报告不打印主档数字' ;;
esac

echo
printf '通过 %d，失败 %d\n' "$TR_PASS" "$TR_FAIL"
[ "$TR_FAIL" -eq 0 ]
