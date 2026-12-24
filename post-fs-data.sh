#!/system/bin/sh
# 相机不摆烂 —— 开机早期阶段的属性注入。
#
# 为什么要有这个脚本
#   service.sh 要等到 sys.boot_completed=1 才动手，而相机 HAL 是在那之前就把
#   persist.vendor.camera.* / vendor.camera.* 这些属性读进内存并初始化的。
#   等 boot_completed 再 resetprop，HAL 早就拿着旧值跑起来了，只有少数
#   「每次拍摄现读」的键能沾上光 —— 这就是「开机后手动 apply 有效、重启又没了」的成因。
#
#   post-fs-data 是模块能拿到的最早时机（/data 已挂载、Zygote 与 HAL 都还没起），
#   在这里注属性，HAL 起来读到的就是模块的值。
#
# 这个阶段只做一件事：属性。不做文件、不改 thermal、不查健康、不生成叠加层 ——
# 那些依赖服务起来之后的系统状态，这里做只会落空。它们仍然留在 service.sh。
#
# 阻塞式阶段：任何 sleep 都在拖慢开机。本脚本零等待、零全盘扫描。
# 任何异常都必须安静退出：开机脚本不能因为自己出问题而影响开机。

# ---- 定位模块目录 ----
# 与 service.sh 同一套候选：$0 不一定是完整路径（可能被 sh/post-fs-data 管道调用）。
_xc_find_moddir() {
	for _c in "${0%/*}" "$MODDIR" "$MODPATH" "$PWD" \
	          /data/adb/modules/xcam_no_slack \
	          /data/adb/modules_update/xcam_no_slack; do
		[ -n "$_c" ] || continue
		[ -f "$_c/module.prop" ] || continue
		printf '%s' "$_c"
		return 0
	done
	return 1
}
MODDIR="$(_xc_find_moddir)"
[ -n "$MODDIR" ] || exit 0
export MODDIR
XC_STAGE="early"
export XC_STAGE
XC_LOG="$MODDIR/run/xcam.log"
export XC_LOG

# 停用标记：管理器里停用过就直接退出，一个属性都不写。
[ -f "$MODDIR/disable" ] && exit 0

# 库加载失败也要退出 0：宁可没有属性，也不能让开机卡在这里。
. "$MODDIR/system/bin/xcam_common.sh" 2>/dev/null || exit 0
. "$MODDIR/system/bin/xcam_apply.sh" 2>/dev/null || exit 0
xc_conf_init 2>/dev/null || exit 0

# 审计门会检查这个函数是否被真的调用过；命令不存在说明库没加载全，直接退。
command -v xc_conf >/dev/null 2>&1 || exit 0

# ---- 三道闸 ----
# 1) 总开关：ENABLE=false 表示用户停用模块
# 2) 属性层开关：ENABLE_PROPS=false 表示连内存属性都不要
# 3) 属性只写内存，不受 RISK_LEVEL 限制（那一级管的是文件与库）
[ "$(xc_conf ENABLE true)" = "true" ] || exit 0
[ "$(xc_conf ENABLE_PROPS true)" = "true" ] || exit 0

# resetprop 三家管理器都提供，但真没有的时候没必要继续 —— 后面每条都会失败并刷日志。
if ! command -v resetprop >/dev/null 2>&1; then
	xc_debug "post-fs-data: 没有 resetprop，跳过属性注入（service.sh 会再试一次）"
	exit 0
fi

# ---- 选档位 ----
# 与 service.sh 同一套优先级：run/state 是上次 apply 写下的实际档位，
# 读不到再回落到 applied.conf 的 ACTIVE_PROFILE。
_prof="$(cat "$MODDIR/run/state" 2>/dev/null)"
[ -n "$_prof" ] || _prof="$(xc_conf ACTIVE_PROFILE '')"
# 持久推荐跟随本机重新计算的 best，而不是记住上一次的档位名。
if [ "$(xc_conf RECOMMEND_ON false)" = "true" ]; then
	_prof="$(xc_best_profile)"
fi
# 从未应用过就只上安全档：早期阶段更不该自作主张挑激进档位。
[ -n "$_prof" ] || _prof="safe-defaults"

xc_info "==== post-fs-data 属性注入（档位 $_prof） ===="

# ---- 只跑属性类条目 ----
# XC_PROP_ONLY=1 让 xcam_apply.sh 把 file / thermal-raise / xml-floor-auto /
# add / copy / raw 全部跳过，也跳过熔断健康检查（那时相机服务还没起）。
XC_PROP_ONLY=1
export XC_PROP_ONLY

# ---- 早期阶段禁止 persist.* 落盘 ----
# xc_setprop 里 resetprop -n 失败时会退回不带 -n 的写法，那条路走 __system_property_set，
# 而 property_service 对 persist.* 会异步写 /data/property/persistent_properties ——
# 那是真落盘：重启不清，卸载也不还原（uninstall.sh 只能清它自己记过账的值）。
# 早期阶段 HAL 只需要内存里那份值，宁可不生效也不能在用户磁盘上留东西。
XC_PROP_NO_FALLBACK=1
export XC_PROP_NO_FALLBACK

# 静默模式：这个阶段没有终端可看，stdout 的输出没人收，全部走日志文件。
xc_desired_props_begin >/dev/null 2>&1
xc_apply_profile "$_prof" >/dev/null 2>&1

# ---- 增强档里开着的属性项也要跟上 ----
# 增强档同样只有属性部分能在此时生效，其余交给 service.sh。
# 函数内部已经按 ENABLE_<名字> 逐个判断，没开的不动。
command -v xc_apply_enhancements >/dev/null 2>&1 && xc_apply_enhancements >/dev/null 2>&1
xc_desired_props_reconcile >/dev/null 2>&1

unset XC_PROP_ONLY XC_PROP_NO_FALLBACK

# ---- 留痕 ----
# 诊断时最想知道的是「属性到底有没有在 HAL 之前写进去」，
# 所以把条数与档位记下来，xcamctl status / diag 能读到。
_n=0
[ -f "$MODDIR/run/applied_props.txt" ] && _n="$(grep -c '[^[:space:]]' "$MODDIR/run/applied_props.txt" 2>/dev/null)"
case "$_n" in ''|*[!0-9]*) _n=0 ;; esac
printf 'stage=early\nprofile=%s\nprops=%s\ntime=%s\n' \
	"$_prof" "$_n" "$(date +%s 2>/dev/null)" > "$MODDIR/run/early-props.stamp" 2>/dev/null

xc_info "==== post-fs-data 结束（属性记账 $_n 条） ===="
exit 0
