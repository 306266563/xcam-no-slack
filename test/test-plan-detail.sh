#!/bin/sh
# 真话二期离线回归：只读预检、差分一致、逐条明细、脱敏导出。仅操作临时 MODDIR/假属性。
set -u
T_ROOT="$(cd "$(dirname "$0")/.." && pwd)" || exit 1
T_TMP="$(mktemp -d "${TMPDIR:-/tmp}/xcam-plan.XXXXXX")" || exit 1
trap 'rm -rf "$T_TMP"' EXIT HUP INT TERM
T_MOD="$T_TMP/mod"; T_PASS=0; T_FAIL=0
ok(){ T_PASS=$((T_PASS+1)); printf '  ok   %s\n' "$1"; }
bad(){ T_FAIL=$((T_FAIL+1)); printf '  FAIL %s\n' "$1"; }
eq(){ [ "$2" = "$3" ] && ok "$1" || bad "$1（期望 [$2]，实际 [$3]）"; }
has(){ case "$2" in *"$1"*) ok "$3";; *) bad "$3（缺 [$1]）";; esac; }
mkdir -p "$T_MOD/run" "$T_MOD/system/bin" "$T_TMP/bin" "$T_TMP/props" "$T_TMP/cam" "$T_TMP/therm" "$T_TMP/out" || exit 1
cp "$T_ROOT/module.prop" "$T_MOD/" && cp "$T_ROOT/system/bin/xcam_common.sh" "$T_ROOT/system/bin/xcam_apply.sh" "$T_ROOT/system/bin/xcamctl" "$T_MOD/system/bin/" && cp -R "$T_ROOT/config" "$T_MOD/" || exit 1
: > "$T_MOD/run/applied.conf"
cat > "$T_TMP/bin/getprop" <<'SH'
#!/bin/sh
case "${1:-}" in ro.product.brand) echo Xiaomi;; ro.product.device|ro.product.vendor.device) echo plandev;; ro.board.platform) echo sm8550;; init.svc.*) echo running;; esac
[ -f "$FC_STATE/${1:-}" ] && cat "$FC_STATE/${1:-}"; exit 0
SH
cat > "$T_TMP/bin/resetprop" <<'SH'
#!/bin/sh
[ "$1" = -n ] && shift
printf '%s' "$2" > "$FC_STATE/$1"; printf '%s=%s\n' "$1" "$2" >> "$FC_LOG"; exit 0
SH
printf '#!/bin/sh\nexit 0\n' > "$T_TMP/bin/dumpsys"; printf '#!/bin/sh\nexit 1\n' > "$T_TMP/bin/pm"
chmod +x "$T_TMP/bin/"*
MODDIR="$T_MOD"; XC_LOG="$T_TMP/log"; XC_STAGE=test; FC_STATE="$T_TMP/props"; FC_LOG="$T_TMP/props.log"; XCAM_SDCARD="$T_TMP/out"; export MODDIR XC_LOG XC_STAGE FC_STATE FC_LOG XCAM_SDCARD
PATH="$T_TMP/bin:$PATH"; export PATH
. "$T_MOD/system/bin/xcam_common.sh" || exit 1
. "$T_MOD/system/bin/xcam_apply.sh" || exit 1
xc_conf_init; xc_camera_health(){ return 0; }; xc_fuse_reset(){ return 0; }
xc_conf_set RISK_LEVEL file >/dev/null; xc_conf_set ENABLE_PROPS true >/dev/null; xc_conf_set ENABLE_XML true >/dev/null; xc_conf_set ENABLE_LIB false >/dev/null
for k in ENABLE_PERF_THREAD ENABLE_PERF_THERMAL ENABLE_VIDEO_STABLE ENABLE_MTK_LIVEVIEW ENABLE_NIGHT_MULTIFRAME ENABLE_FAST_CAMERA ENABLE_PERF_CAMERA ENABLE_LEICA_THEME ENABLE_LEICA_M9 ENABLE_LEICA_M3; do xc_conf_set "$k" false >/dev/null; done
mkdir -p "$T_MOD/profiles/pv" "$T_MOD/profiles/fast-camera"
printf 'prop|ro.xcam.need|new\nprop|ro.xcam.same|old\nprop-if-exists|ro.xcam.absent|x\nfile|%s|cam.txt|old|new\nfile|%s|same.txt|eq|1\nfile|%s|miss.xml|NoSuch|1\nthermal-raise|%s|th.conf|4000|90000\nraw|touch %s/SHOULD_NOT_EXIST\nbogus|x\n' "$T_TMP/cam" "$T_TMP/cam" "$T_TMP/cam" "$T_TMP/therm" "$T_TMP" > "$T_MOD/profiles/pv/overrides.list"
printf 'prop|ro.xcam.enh|on\n' > "$T_MOD/profiles/fast-camera/overrides.list"
xc_conf_set ENABLE_FAST_CAMERA true >/dev/null
printf 'old=before\n' > "$T_TMP/cam/cam.txt"; printf 'eq=1\n' > "$T_TMP/cam/same.txt"; printf '<Setting name="Other" value="x"/>\n' > "$T_TMP/cam/miss.xml"
printf '[CPU]\nset_point 50000 51000\n' > "$T_TMP/therm/th.conf"; printf old > "$T_TMP/props/ro.xcam.same"
snap(){ (find "$T_MOD" "$T_TMP/props" "$T_TMP/cam" "$T_TMP/therm" -type f -exec sha256sum {} + 2>/dev/null; find "$T_MOD/run" "$T_TMP/cam" "$T_TMP/therm" -mindepth 1 -printf '%p\t%y\t%s\n' 2>/dev/null) | LC_ALL=C sort; }
echo '== 一、只读预检：六类、继承/增强、零写入 =='
B="$(snap)"; xc_plan_run pv > "$T_TMP/plan.out"; eq 'plan 成功' 0 $?; A="$(snap)"; eq 'plan 前后快照逐字节一致' "$B" "$A"
has $'@XKV\tpl_total\t3\t2\t1\t2\t1\t1\t' "$(cat "$T_TMP/plan.out")" '六类预计覆盖 改值3/同值2/拦截1/缺项2/失败1/待合并1'
has 'ro.xcam.enh' "$(cat "$T_TMP/plan.out")" '预检包含当前已启用的增强档'
has 'thermal_pending' "$(cat "$T_TMP/plan.out")" 'thermal 只预计待合并'
[ ! -e "$T_TMP/SHOULD_NOT_EXIST" ] && ok 'raw 未执行' || bad 'raw 被预检执行'
echo '== 二、apply 差分与逐条明细 =='
xc_apply_profile pv >/dev/null 2>&1; xc_apply_enhancements >/dev/null 2>&1; xc_detail_finish; D="$T_MOD/run/last_apply_detail.tsv"
eq '明细头' '#xcam-detail-v1' "$(head -n1 "$D" | tr -d '\r')"
has 'done' "$(tail -n1 "$D")" '完整轮有 done 尾标'
has $'v:before\tv:new\tchanged' "$(cat "$D")" '文件明细记录真实旧值、新值、结果'
has $'v:old\tv:old\tsame' "$(cat "$D")" '属性同值记录真实旧值'
has 'prop_absent' "$(cat "$D")" '缺属性有机器原因'
has $'enhance\tfast-camera\tENABLE_FAST_CAMERA' "$(cat "$D")" '增强归属触发键'
eq '主档预演六类与实际 apply 摘要一致' '2 2 1 2 1 1' "$(tr '\t' ' ' < "$T_TMP/plan.out" | awk '$1=="@XKV"&&$2=="pl_sum"&&$3=="primary"{print $4,$5,$6,$7,$8,$9}')"
eq '增强预演六类与实际 apply 摘要一致' '1 0 0 0 0 0' "$(tr '\t' ' ' < "$T_TMP/plan.out" | awk '$1=="@XKV"&&$2=="pl_sum"&&$3=="enhance"{print $4,$5,$6,$7,$8,$9}')"
xc_plan_run pv > "$T_TMP/plan2.out"; has $'@XKV\tpl_total\t0\t5\t1\t2\t1\t1\t' "$(cat "$T_TMP/plan2.out")" '应用后再预演：改值清零，同值数上升'
echo '== 三、报告导出白名单 =='
OUT="$(xc_apply_report_export)" || OUT=''; [ -f "$OUT" ] && ok '导出文件存在' || bad '导出文件不存在'
has '应用报告' "$(cat "$OUT" 2>/dev/null)" '报告有固定标题'; has '逐条明细' "$(cat "$OUT" 2>/dev/null)" '报告含逐条明细'
case "$(cat "$OUT" 2>/dev/null)" in *'raw_disabled'*) ok '仅保留白名单原因码';; *) bad '报告未含 raw 拦截事实';; esac
echo '== 四、WebUI 最近应用协议与明细列对齐 =='
W="$(sh "$T_MOD/system/bin/xcamctl" webui apply-report 2>/dev/null)"
has $'@XKV\tar_state\tok' "$W" 'WebUI 最近应用报告状态 ok'
has $'@XKV\tar_row\t' "$W" 'WebUI 返回逐条应用明细'
eq 'WebUI ar_row 每行固定 16 列（两列前缀 + 12 列展示字段）' '16' "$(printf '%s\n' "$W" | awk -F '\t' '$1=="@XKV"&&$2=="ar_row"{print NF}' | sort -u)"
eq 'WebUI ar_row 第 5 列是逻辑条目序号' '1' "$(printf '%s\n' "$W" | awk -F '\t' '$1=="@XKV"&&$2=="ar_row"{print $5; exit}')"
eq 'WebUI ar_row 第 7 列是档位名' 'pv' "$(printf '%s\n' "$W" | awk -F '\t' '$1=="@XKV"&&$2=="ar_row"{print $7; exit}')"
printf '\n通过 %s，失败 %s\n' "$T_PASS" "$T_FAIL"; [ "$T_FAIL" = 0 ]
