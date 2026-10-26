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
# 机型走 xc_model_display，不要在这里拼 brand + model：
# 真机上 model 是 22041216C 这种内部编号，marketname 才是 Redmi Note 11T Pro。
# 品牌前缀由 xc_model_display 内部判断，外面再拼一次会出现 Xiaomi Xiaomi MIX 2S。
_md="$(xc_model_display 2>/dev/null)"
[ -n "$_md" ] || _md="$(getprop ro.product.model 2>/dev/null)"
echo "${_md:-未知机型}（${_code:-未知}）"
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

# 平台能力说明：联发科闭源，能做的只有降开销；高通有文本调参机制，能做的更多。
# 上一轮改排版时误删了这段，真机反馈"没显示联发科因为闭源仅降低HAL开销啥的了"。
_plat="$(xc_platform 2>/dev/null)"
case "$_plat" in
	mtk)
		echo "      联发科 tuning 参数表闭源，改不了噪点、影调与色彩。"
		echo "      本模块在这台机器上只做两件事：降低 HAL 日志与转储开销、诊断留证。"
		;;
	qcom)
		echo "      高通 CamX 有文本调参机制，可改的项更多。"
		echo "      详见 config/xcam.conf 里的增强档开关。"
		;;
esac

# 打开的增强档（只列名字，代价说明在 xcam.conf 里）
_on=""
# ---- 可选增强档：一行一项 ----------------------------------------------------
#
# 排版为什么改成"状态在最左"：
#   原先想做成"左边名称、右边状态"的两列对齐，靠补空格实现。
#   但模块管理器用的是比例字体（截图里 fast-camera 各字母宽窄不一），
#   比例字体下一个空格、一个汉字、一个字母的宽度比例都不同 ——
#   补空格的对齐在真机上必然歪，我这边按等宽算得再准也没用。
#   所以改成不依赖字体的排法：状态固定在行首，名称与说明顺序跟在后面。
#   这样无论字体怎么变，状态都在同一列。

echo "可选增强档"
for _pair in \
	"ENABLE_FAST_CAMERA:fast-camera（快速启动 / 降开销）" \
	"ENABLE_PERF_THREAD:perf-thread（HAL 线程优先级）" \
	"ENABLE_PERF_THERMAL:perf-thermal（抬高降频阈值）" \
	"ENABLE_VIDEO_STABLE:video-stable（录像：更平缓的降频点）" \
	"ENABLE_MTK_LIVEVIEW:mtk-liveview（取景叠加参数）" \
	"ENABLE_NIGHT_MULTIFRAME:night-multiframe（多帧 / 降噪 / 锐化）" \
	"ENABLE_PERF_CAMERA:perf-camera（抬高 HAL 性能档，耗电发热上升）"
do
	_k="${_pair%%:*}"
	_d="${_pair#*:}"
	if [ "$(xc_conf "$_k" false)" = "true" ]; then
		printf '  〔开〕 %s\n' "$_d"
	else
		printf '  〔关〕 %s\n' "$_d"
	fi
done
echo "  详细说明与代价见 config/xcam.conf"

# 本机建议开哪几档：与安装引导同一份判断（xc_recommend_profiles）。
# 为什么放在这里：上面那六个是「有哪几个开关」，这里回答「你这台机器该开哪个」。
# 前者是清单，后者是结论 —— 缺了结论，用户还是得逐个试。
if command -v xc_recommend_profiles >/dev/null 2>&1; then
	echo ""
	echo "本机建议"
	xc_recommend_profiles "$_plat" 2>/dev/null | while IFS='|' read -r _pn _pdesc; do
		[ -n "$_pn" ] || continue
		if [ "$(xc_conf "ENABLE_$(printf '%s' "$_pn" | tr 'a-z-' 'A-Z_')" false)" = "true" ]; then
			printf '  〔已开〕 %s —— %s\n' "$_pn" "$_pdesc"
		else
			printf '  〔建议〕 %s —— %s\n' "$_pn" "$_pdesc"
		fi
	done
fi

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
# 这里有三条命令 + 一个配置文件。原先混在一列里，用户分不清哪个是命令、
# 哪个是文件，真机反馈过。改成按"命令 / 文件"分组，各自标注清楚。
echo "常用操作"
echo ""
echo "命令："
echo "  xcamctl check        查看详细状态"
echo "  xcamctl cams         查看每颗摄像头"
echo "  xcamctl rollback     撤销全部改动"
echo ""
echo "配置文件："
echo "  config/xcam.conf     增强档开关与说明"
echo ""
