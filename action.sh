#!/system/bin/sh
# 相机不摆烂 - 管理器操作按钮入口。
#
# 只报状态：运行状态、档位、相机版本、改动量、已开启开关摘要、增强档明细、本机建议。
# 说明文字在 config/xcam.conf，动手改在 WebUI / xcamctl。这里不重复实现 status 的逻辑。

MODDIR="${0%/*}"
case "$MODDIR" in
	*/*) : ;;
	*) MODDIR="$PWD" ;;
esac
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
_plat="$(xc_platform 2>/dev/null)"
_prof="$(cat "$MODDIR/run/state" 2>/dev/null)"
[ -n "$_prof" ] || _prof="未应用"
_chip="$(xc_chip_name "$(xc_gp ro.board.platform 2>/dev/null)" 2>/dev/null)"

# 运行状态
_enabled=0
case "$(xc_conf ENABLE true)" in true|TRUE|1|yes|on) _enabled=1 ;; esac
if [ "$_enabled" = "1" ]; then
	case "$(xc_conf RISK_LEVEL safe)" in
		safe) _run="运行中 · 只注入内存属性" ;;
		file) _run="运行中 · 允许改配置（改前自动备份）" ;;
		lib)  _run="运行中 · 允许换 HAL 库（变砖级）" ;;
		*)    _run="运行中" ;;
	esac
else
	_run="已停用"
fi
echo "相机不摆烂 ${_version:-未知版本} · ${_run}"
_mod="$(xc_model_display 2>/dev/null)"
[ -n "$_mod" ] && echo "机型 ${_mod}"
echo "档位 ${_prof}"

# 相机版本（与 WebUI 同一份缓存）
_camv="$(head -n 1 "$MODDIR/run/.camcache" 2>/dev/null | tr -d '\r')"
_cver=""
if xc_cam_tuple_parse "$_camv"; then
	_cver="$XC_CAM_VER"
fi
if [ -z "$_cver" ] && command -v xc_cam_pkg_version >/dev/null 2>&1; then
	_fresh="$(xc_cam_pkg_version 2>/dev/null | head -n 1 | tr -d '\r')"
	if xc_cam_tuple_parse "$_fresh"; then
		_cver="$XC_CAM_VER"
	fi
fi
[ -n "$_cver" ] || _cver="未知"

# 改动量
_np=0
[ -f "$MODDIR/run/applied_props.txt" ] && _np=$(grep -c '[^[:space:]]' "$MODDIR/run/applied_props.txt" 2>/dev/null)
case "$_np" in ''|*[!0-9]*) _np=0 ;; esac
_nf=0
[ -d "$MODDIR/system/vendor" ] && _nf=$(find "$MODDIR/system/vendor" -type f 2>/dev/null | wc -l | tr -d ' ')
case "$_nf" in ''|*[!0-9]*) _nf=0 ;; esac
_chips=""
[ -n "$_chip" ] && _chips=" · ${_chip}"
echo "相机 ${_cver} · 改动：属性 ${_np} 条 · 配置 ${_nf} 个${_chips}"

# 已开启配置摘要：普通功能开关与增强档一起列出，明细仍在下面。
# 这里只报配置值；总开关停用时注明尚未生效，不把配置开启说成已在运行。
_on_list=""
_on_n=0
for _pair in \
	"ENABLE_PROPS:属性注入" \
	"ENABLE_XML:改相机配置" \
	"ENABLE_LIB:换 HAL 库" \
	"ENABLE_AUTO_CHECK:开机自动应用" \
	"ENABLE_VERSION_WATCH:版本指纹监控" \
	"ENABLE_FUSE:自动熔断" \
	"ENABLE_EVIDENCE_TIER:证据等级标注" \
	"DEBUG:详细日志" \
	"ENABLE_FAST_CAMERA:快速启动" \
	"ENABLE_PERF_THREAD:HAL 线程优先级" \
	"ENABLE_PERF_THERMAL:抬高降频阈值" \
	"ENABLE_VIDEO_STABLE:录像稳定" \
	"ENABLE_MTK_LIVEVIEW:取景叠加参数" \
	"ENABLE_NIGHT_MULTIFRAME:夜景多帧" \
	"ENABLE_PERF_CAMERA:HAL 性能档" \
	"ENABLE_LEICA_THEME:徕卡主题" \
	"ENABLE_LEICA_M9:徕卡 M9" \
	"ENABLE_LEICA_M3:徕卡 M3"
do
	_k="${_pair%%:*}"; _d="${_pair#*:}"
	case "$(xc_conf "$_k" false)" in
		true|TRUE|1|yes|on)
			_on_n=$((_on_n + 1))
			[ -n "$_on_list" ] && _on_list="${_on_list}、"
			_on_list="${_on_list}${_d}"
			;;
	esac
done
if [ "$_enabled" = "1" ]; then
	if [ "$_on_n" -gt 0 ]; then
		echo "已开启配置 ${_on_n} 项：${_on_list}"
	else
		echo "已开启配置 0 项"
	fi
else
	if [ "$_on_n" -gt 0 ]; then
		echo "已开启配置 ${_on_n} 项（总开关已停用，当前不生效）：${_on_list}"
	else
		echo "已开启配置 0 项（总开关已停用）"
	fi
fi

# 增强档：状态放行首固定一列，名称跟在后面
echo "增强档"
for _pair in \
	"ENABLE_FAST_CAMERA:fast-camera（快速启动 / 降开销）" \
	"ENABLE_PERF_THREAD:perf-thread（HAL 线程优先级）" \
	"ENABLE_PERF_THERMAL:perf-thermal（抬高降频阈值）" \
	"ENABLE_VIDEO_STABLE:video-stable（录像：更平缓的降频点）" \
	"ENABLE_MTK_LIVEVIEW:mtk-liveview（取景叠加参数）" \
	"ENABLE_NIGHT_MULTIFRAME:night-multiframe（多帧 / 降噪 / 锐化）" \
	"ENABLE_PERF_CAMERA:perf-camera（抬高 HAL 性能档，耗电发热上升）" \
	"ENABLE_LEICA_THEME:leica-theme（徕卡主题：水印 + 专属入口，需重开相机）" \
	"ENABLE_LEICA_M9:leica-m9（传奇一瞬 M9，需 file/lib 等级 + 重启）" \
	"ENABLE_LEICA_M3:leica-m3（传奇一瞬 M3，需 file/lib 等级 + 重启）"
do
	_k="${_pair%%:*}"; _d="${_pair#*:}"
	case "$(xc_conf "$_k" false)" in
		true|TRUE|1|yes|on) printf '〔开〕 %s\n' "$_d" ;;
		*) printf '〔关〕 %s\n' "$_d" ;;
	esac
done
echo "  说明与代价见 config/xcam.conf"

# 本机建议（与安装引导同一份判断）
if command -v xc_best_profile >/dev/null 2>&1; then
	_best="$(xc_best_profile 2>/dev/null)"
	[ -n "$_best" ] && echo "本机推荐 ${_best}（WebUI 配置页「本机推荐」开关可直接套用）"
fi

# 异常：只在真有问题时出现
_fc=0
[ -f "$MODDIR/run/fuse.count" ] && _fc=$(cat "$MODDIR/run/fuse.count" 2>/dev/null)
case "$_fc" in ''|*[!0-9]*) _fc=0 ;; esac
[ "$_fc" -gt 0 ] && echo "⚠ 相机曾连续启动失败 ${_fc} 次，已自动回滚（xcamctl rollback 后重刷）"
if command -v xc_camera_health >/dev/null 2>&1 && ! xc_camera_health 2>/dev/null; then
	echo "⚠ 相机 HAL 健康检查未通过"
fi
_cf="$(xc_detect_conflicts 2>/dev/null | grep -c '^module|' 2>/dev/null)"
case "$_cf" in ''|*[!0-9]*) _cf=0 ;; esac
[ "$_cf" -gt 0 ] && echo "⚠ 检测到 ${_cf} 个其它相机模块，可能冲突"

echo ""
echo "改档位 / 开关：模块卡片的 WebUI 入口"
echo "详细状态：xcamctl status    每颗摄像头：xcamctl cams"
echo "回滚全部改动：xcamctl rollback"
case "$_plat" in
	mtk) echo "联发科：参数表可读不可写，能做的只有降开销" ;;
esac
