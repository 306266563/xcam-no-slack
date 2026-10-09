#!/system/bin/sh
# ============================================================================
# 相机不摆烂 - 管理器操作按钮入口
#
# 点管理器里的「操作」按钮执行本脚本，输出直接显示在管理器界面。
#
# 设计原则：这里只报「现在什么状态」，不写说明书。
#   开档位、看每项的代价与原理，都在 config/xcam.conf 里（有完整注释），
#   或者用 xcamctl 命令。把说明塞在这里的后果是：一打开满屏文字，
#   真正要看的状态反而找不到。
# ============================================================================

MODDIR="${0%/*}"
export MODDIR
XC_STAGE="runtime"
export XC_STAGE
XC_LOG="$MODDIR/run/xcam.log"
export XC_LOG

. "$MODDIR/system/bin/xcam_common.sh" 2>/dev/null
. "$MODDIR/system/bin/xcam_apply.sh" 2>/dev/null
xc_conf_init 2>/dev/null

if ! command -v xc_conf >/dev/null 2>&1; then
	echo "相机不摆烂"
	echo ""
	echo "模块库加载失败，状态读不出来。"
	if [ -f "$MODDIR/system/bin/xcam_common.sh" ]; then
		echo "查错：sh $MODDIR/system/bin/xcam_common.sh"
	else
		echo "缺文件 xcam_common.sh，安装不完整，建议重刷。"
	fi
	exit 1
fi

_version="$(grep -E '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2-)"
_code="$(xc_device_code 2>/dev/null)"
_plat="$(getprop ro.board.platform 2>/dev/null)"

echo "相机不摆烂 ${_version}"
echo ""

# --- 本机 -------------------------------------------------------------------
echo "$(getprop ro.product.brand 2>/dev/null) $(getprop ro.product.model 2>/dev/null)（${_code:-未知}）"
_chip="$(xc_chip_name "$_plat" 2>/dev/null)"
[ -n "$_chip" ] && echo "芯片  ${_chip}"
_osv="$(xc_os_version 2>/dev/null)"
[ -n "$_osv" ] && echo "系统  ${_osv}"
_andv="$(xc_android_version 2>/dev/null)"
[ -n "$_andv" ] && echo "安卓  ${_andv}"
_camv="$(xc_cam_pkg_version 2>/dev/null)"
if [ -n "$_camv" ]; then
	_cr="${_camv#*|}"
	echo "相机  ${_camv%%|*} ${_cr%%|*}"
fi
echo ""

# --- 状态 -------------------------------------------------------------------
if [ "$(xc_conf ENABLE true)" != "true" ]; then
	echo "状态  已停用（xcamctl enable 开启）"
else
	case "$(xc_conf RISK_LEVEL safe)" in
		safe) echo "状态  运行中 · 只注入内存属性" ;;
		file) echo "状态  运行中 · 允许改配置（改前自动备份）" ;;
		lib)  echo "状态  运行中 · 允许换 HAL 库（变砖级）" ;;
		*)    echo "状态  运行中" ;;
	esac
fi

# 打开的增强档（只列名字，代价说明在 xcam.conf 里）
_on=""
# ---- 可选增强档：一行一项，左侧名称（说明），右侧状态 ----------------------
#
# 对齐要自己算：中文是双宽字符，printf 的 %-Ns 按字节补空格，混排会错位。
# 这里用 od 逐字节判断：ASCII 算 1 列，多字节字符的首字节算 2 列、续字节跳过。
#
# 列宽必须先量再加。写死一个数会踩坑 —— 左侧任何一行比它宽，那行就
# 一个空格都补不上，几行状态位参差不齐（实测踩到过）。
xc_dispw() {
	printf '%s' "$1" | od -An -tu1 2>/dev/null | tr -s ' \t\n' '\n' | awk '
		$1 == "" { next }
		$1 < 128 { w += 1; next }
		$1 < 192 { next }
		$1 >= 192 { w += 2 }
		END { print w + 0 }'
}

_rows=""
_wmax=0
_nmax=0
for _pair in \
	"ENABLE_FAST_CAMERA:fast-camera（快速启动 / 降开销）" \
	"ENABLE_PERF_THREAD:perf-thread（HAL 线程优先级）" \
	"ENABLE_PERF_THERMAL:perf-thermal（抬高降频阈值）" \
	"ENABLE_MTK_LIVEVIEW:mtk-liveview（取景叠加参数）" \
	"ENABLE_NIGHT_MULTIFRAME:night-multiframe（多帧 / 降噪 / 锐化）" \
	"ENABLE_PERF_CAMERA:perf-camera（管线性能档）"
do
	_k="${_pair%%:*}"
	_d="${_pair#*:}"
	_v="$(xc_conf "$_k" false)"
	_rows="$_rows$_k|$_d|$_v
"
	_w="$(xc_dispw "$_d")"
	[ "$_w" -gt "$_wmax" ] && _wmax="$_w"
	_nm0="${_d%%（*}"
	_nw0="$(xc_dispw "$_nm0")"
	[ "$_nw0" -gt "$_nmax" ] && _nmax="$_nw0"
done

echo "可选增强档"
echo "状态："
printf '%s' "$_rows" | while IFS='|' read -r _k _d _v; do
	[ -n "$_d" ] || continue
	# 右侧状态要对齐，左侧的"（说明）"起点也要对齐 ——
	# 档位名长短不一（fast-camera 11 列、night-multiframe 16 列），
	# 只按整行补空格的话，括号起点会参差不齐（真机截图反馈过）。
	# 所以拆成两段补：先把档位名补到等宽，再整行补到等宽。
	_nm="${_d%%（*}"
	_ds="${_d#*（}"
	[ "$_ds" = "$_d" ] && _ds=""
	_nw="$(xc_dispw "$_nm")"
	_npad=$((_nmax - _nw + 1))
	_nsp=""
	_i=0
	while [ "$_i" -lt "$_npad" ]; do _nsp="$_nsp "; _i=$((_i + 1)); done
	_left="$_nm$_nsp"
	[ -n "$_ds" ] && _left="$_left（$_ds"
	_w="$(xc_dispw "$_left")"
	_pad=$((_wmax - _w + 2))
	[ "$_pad" -lt 1 ] && _pad=1
	_sp=""
	_i=0
	while [ "$_i" -lt "$_pad" ]; do _sp="$_sp "; _i=$((_i + 1)); done
	if [ "$_v" = "true" ]; then _st="〔开〕"; else _st="〔关〕"; fi
	printf '  %s%s%s\n' "$_left" "$_sp" "$_st"
done
echo "  详细说明与代价见 config/xcam.conf"

# 改动量
_np=0
[ -f "$MODDIR/run/applied_props.txt" ] && _np=$(grep -c '[^[:space:]]' "$MODDIR/run/applied_props.txt" 2>/dev/null)
case "$_np" in ''|*[!0-9]*) _np=0 ;; esac
_nf=0
[ -d "$MODDIR/system/vendor" ] && _nf=$(find "$MODDIR/system/vendor" -type f 2>/dev/null | wc -l | tr -d ' ')
case "$_nf" in ''|*[!0-9]*) _nf=0 ;; esac
echo "改动  属性 ${_np} 条 · 配置文件 ${_nf} 个"
echo ""

# --- 异常（只在有问题时出现）------------------------------------------------
_issue=0
_fc=0
[ -f "$MODDIR/run/fuse.count" ] && _fc=$(cat "$MODDIR/run/fuse.count" 2>/dev/null)
case "${_fc:-0}" in ''|*[!0-9]*) _fc=0 ;; esac
if [ "$_fc" -gt 0 ]; then
	echo "⚠ 相机曾连续启动失败 ${_fc} 次，模块已自动回滚"
	echo "  建议：xcamctl rollback 后重刷"
	_issue=1
fi
if command -v xc_camera_health >/dev/null 2>&1 && ! xc_camera_health 2>/dev/null; then
	echo "⚠ 相机 HAL 健康检查未通过"
	_issue=1
fi
_cf="$(xc_detect_conflicts 2>/dev/null | grep -c '^module|' 2>/dev/null)"
case "$_cf" in ''|*[!0-9]*) _cf=0 ;; esac
if [ "${_cf:-0}" -gt 0 ]; then
	echo "⚠ 检测到 ${_cf} 个其它相机模块，可能冲突"
	_issue=1
fi
[ "$_issue" = "1" ] && echo ""

# --- 下一步 -----------------------------------------------------------------
# 这几项混了命令与文件，原先排成两列会换行（真机截图里 config/xcam.conf
# 和 xcamctl rollback 都被折到下一行）。改单列，每条写清是什么、做什么。
echo "常用操作"
echo "  xcamctl check        查看详细状态"
echo "  xcamctl cams         查看每颗摄像头"
echo "  xcamctl rollback     撤销全部改动"
echo "  config/xcam.conf     增强档开关与说明"
echo ""
