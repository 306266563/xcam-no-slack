#!/system/bin/sh
# ============================================================================
# 相机不摆烂 - 管理器操作按钮入口
#
# 点管理器里的「操作」按钮就会执行本脚本，输出直接显示在管理器界面。
# 设计目标：一屏之内看清四件事 —— 本机是什么、模块在做什么、
#           实际改了多少、有没有异常。命令都带说明，不指望用户记得住。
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
	echo "==================================="
	echo " 相机不摆烂"
	echo "==================================="
	echo ""
	echo "!! 模块库加载失败，读不到状态"
	echo ""
	if [ -f "$MODDIR/system/bin/xcam_common.sh" ]; then
		echo " 库文件在，但加载报错。执行这条看具体错误："
		echo "   sh $MODDIR/system/bin/xcam_common.sh"
	else
		echo " 缺文件 $MODDIR/system/bin/xcam_common.sh"
		echo " 模块安装不完整，建议重刷。"
	fi
	echo ""
	echo " 完整诊断：sh $MODDIR/diagnose.sh"
	exit 1
fi

_version="$(grep -E '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2-)"
_plat="$(getprop ro.board.platform 2>/dev/null)"
_chip="$(xc_chip_name "$_plat" 2>/dev/null)"
_soc="$(xc_soc_series 2>/dev/null)"
_code="$(xc_device_code 2>/dev/null)"
_brand="$(getprop ro.product.brand 2>/dev/null)"
_model="$(getprop ro.product.model 2>/dev/null)"

echo "==================================="
echo " 相机不摆烂  ${_version}"
echo "==================================="
echo ""

# ---------------------------------------------------------------------------
# 一、本机是什么
# ---------------------------------------------------------------------------
echo "--- 本机 ---"
echo "  机型：${_brand} ${_model}（${_code:-未知代号}）"
if [ -n "$_chip" ]; then
	echo "  芯片：${_chip}   平台串 ${_plat}"
else
	echo "  芯片：未识别   平台串 ${_plat:-空}"
fi
_name="$(xc_dev_lookup "$_code" 2 2>/dev/null)"
if [ -n "$_name" ]; then
	echo "  收录：${_name}"
	echo "  档位：按机型专属档运行"
else
	echo "  收录：未收录，按 ${_soc} 世代档运行（功能不受影响）"
fi
_camv="$(xc_cam_pkg_version 2>/dev/null)"
if [ -n "$_camv" ]; then
	_cr="${_camv#*|}"
	echo "  相机：${_camv%%|*} ${_cr%%|*}"
else
	echo "  相机：未检测到系统相机"
fi
echo ""

# ---------------------------------------------------------------------------
# 二、这台机器能做什么（最重要的一节 —— 用户最想知道这个）
# ---------------------------------------------------------------------------
echo "--- 能力 ---"
case "$(xc_iq_capability "$(xc_platform 2>/dev/null)" 2>/dev/null)" in
	0)
		echo "  平台：高通 CamX，有文本调参机制"
		echo ""
		echo "  能做的："
		echo "    · 降低相机 HAL 日志与调试转储开销（省 CPU/IO）"
		echo "    · 改相机配置里的多帧合成 / 降噪 / 锐化（需放开文件门控）"
		echo "    · 监控相机版本变化，固件更新后能看出差异"
		echo "    · 诊断留证"
		echo ""
		echo "  不能做的："
		echo "    · 替换 ISP 算法本身（编译进库，厂商不公开格式）"
		echo "    · 提升进光量（光圈与传感器是硬件固定的）"
		;;
	1)
		echo "  平台：联发科（mtkcam / Imagiq），tuning 参数表 dwp 闭源"
		echo ""
		echo "  能做的："
		echo "    · 降低相机 HAL 日志与调试转储开销（省 CPU/IO，"
		echo "      连拍与夜景多帧时更不容易掉帧）"
		echo "    · 监控相机版本变化，固件更新后能看出差异"
		echo "    · 诊断留证：出问题时能拿到可分析的现场数据"
		echo ""
		echo "  不能做的（换任何模块都做不到）："
		echo "    · 改噪点强度、影调映射、色彩 —— 这些在闭源的 dwp 表里"
		echo "    · 提升进光量 —— 光圈与传感器是硬件固定的"
		echo ""
		echo "  想要夜景更好，实际有效的是：开厂商夜景模式、专业模式压 ISO"
		echo "  延长快门、别开高像素模式、擦干净镜头。详见：xcamctl night"
		;;
	*)
		echo "  平台未识别，只应用通用安全项（属性注入）。"
		echo "  跑 xcamctl cams 与 xcamctl check 可以看清本机实际能力。"
		;;
esac
echo ""

# ---------------------------------------------------------------------------
# 三、模块现在在做什么
# ---------------------------------------------------------------------------
echo "--- 运行状态 ---"
_rl="$(xc_conf RISK_LEVEL safe)"
case "$_rl" in
	safe) echo "  风险等级：safe   只注入内存属性，一个字节都不写进分区" ;;
	file) echo "  风险等级：file   允许改相机配置文件（改前自动备份）" ;;
	lib)  echo "  风险等级：lib    允许替换 HAL 库，变砖级，慎用" ;;
	*)    echo "  风险等级：$_rl" ;;
esac

if [ "$(xc_conf ENABLE true)" = "true" ]; then
	echo "  总开关  ：启用"
else
	echo "  总开关  ：停用（跑 xcamctl enable 开启）"
fi

_sel="$(cat "$MODDIR/run/state" 2>/dev/null)"
echo "  当前档位：${_sel:-未记录}"
echo ""

# ---------------------------------------------------------------------------
# 四、实际改了多少
# ---------------------------------------------------------------------------
echo "--- 实际改动 ---"
_np=0
[ -f "$MODDIR/run/applied_props.txt" ] && _np=$(grep -c '[^[:space:]]' "$MODDIR/run/applied_props.txt" 2>/dev/null)
case "$_np" in ''|*[!0-9]*) _np=0 ;; esac
echo "  注入属性  ：${_np} 条"
if [ -d "$MODDIR/system/vendor" ]; then
	_nf=$(find "$MODDIR/system/vendor" -type f 2>/dev/null | wc -l | tr -d ' ')
	echo "  配置叠加层：${_nf:-0} 个文件（改过的厂商配置，可精确还原）"
else
	echo "  配置叠加层：无（没改任何厂商文件）"
fi
_fc=0
[ -f "$MODDIR/run/fuse.count" ] && _fc=$(cat "$MODDIR/run/fuse.count" 2>/dev/null)
case "${_fc:-0}" in ''|*[!0-9]*) _fc=0 ;; esac
if [ "$_fc" -gt 0 ]; then
	echo "  熔断计数  ：${_fc}  <-- 相机 HAL 曾连续启动失败，模块已自动回滚"
else
	echo "  熔断计数  ：0（正常）"
fi
echo ""

# ---------------------------------------------------------------------------
# 五、异常检查
# ---------------------------------------------------------------------------
echo "--- 检查 ---"
_ok=1
if [ "$(xc_conf ENABLE true)" != "true" ]; then
	echo "  · 模块处于停用状态"
	_ok=0
fi
if [ "$_fc" -gt 0 ]; then
	echo "  · 提示：熔断计数非零，建议 xcamctl rollback 后重刷"
	_ok=0
fi
if command -v xc_camera_health >/dev/null 2>&1 && ! xc_camera_health 2>/dev/null; then
	echo "  · 相机 HAL 健康检查未通过"
	_ok=0
fi
_cf="$(xc_detect_conflicts 2>/dev/null | grep -c '^module|' 2>/dev/null)"
case "$_cf" in ''|*[!0-9]*) _cf=0 ;; esac
if [ "${_cf:-0}" -gt 0 ]; then
	echo "  · 检测到 ${_cf} 个其它相机相关模块，可能互相冲突"
	_ok=0
fi
if [ "$_ok" = "1" ]; then
	echo "  · 未发现异常"
fi
echo ""

# ---------------------------------------------------------------------------
# 六、可选增强档 —— 默认全关，以及每一项为什么默认关
#
# 设计原则（一句话）：凡是有代价的、或取值含义不确定的，默认关。
#   模块默认状态必须是"什么都不改" —— 用户没主动选择之前，
#   不应该有任何行为改变，更不应该有画质或稳定性代价。
#   所以这里不是保守，是"默认值不该替用户做决定"。
# ---------------------------------------------------------------------------
echo "--- 可选增强档（默认全关）---"
echo ""
echo "  为什么默认关：模块默认状态应当什么都不改。下面每一项都有"
echo "  代价，或取值含义不确定，得你自己权衡后再开。"
echo ""

echo "  perf-thread        抬高相机 HAL 线程优先级         [默认关]"
echo "      好处：减少多帧合成被后台任务抢占导致的掉帧。"
echo "            注意是更稳，不是更快，也不提升画质。"
echo "      为什么默认关：键名在各厂商/各代 HAL 上不一致，而且"
echo "            priority=1 到底代表更高还是更低，取决于厂商实现 ——"
echo "            我们无法确认取值语义。含义不确定的开关不替用户开。"
echo "      建议：先用 xcamctl scan keys 看本机有没有这类键。"
echo "            确认后再开，并自己对比连拍是否变顺。"
echo ""

echo "  perf-thermal       抬高相机场景的 CPU 降频阈值     [默认关]"
echo "      好处：厂商在相机时较早降频（实测 49 度就砍到 1.25GHz），"
echo "            多帧合成因此变慢、可能掉帧。抬高阈值能改善。"
echo "      为什么默认关：有明确的画质代价 ——"
echo "            · 机身更热"
echo "            · 传感器温度升高会增加暗电流噪声，可能处理更快了"
echo "              但照片更噪。厂商较早降频，一部分原因正是保护画质。"
echo "      安全性：只改 CPU 降频点（set_point），"
echo "            不碰电池/LCD/热插拔等系统保护阈值。"
echo "            抬高量固定 +4 度、上限 55 度，不可调更大。"
echo "      建议：开了要做 A/B，看暗部噪点有没有变多。变多就撤销。"
echo ""

echo "  oplus-3a-log       OPPO/Realme/OnePlus 3A 日志     [默认关]"
echo "      好处：把 3A 日志拆开单独开，排查对焦/测光不用全开日志。"
echo "            默认只开最轻的场景日志；对焦/测光/白平衡手工开："
echo "              setprop persist.sys.log.af 1   对焦"
echo "              setprop persist.sys.log.ae 1   测光"
echo "              setprop persist.sys.log.awb 1  白平衡"
echo "      为什么默认关：日志本身有开销，正是 fast-camera 档要压的东西。"
echo "      适用范围：键来自 OPPO 官方 sepolicy，只对 OPPO 系生效，"
echo "            其它机型全部跳过（正常，不是故障）。"
echo ""

echo "  mtk-liveview       取景叠加实时参数（诊断）        [默认关]"
echo "      好处：把实时 ISO/曝光/增益/场景直接叠在取景画面上，"
echo "            一边取景一边看，比翻日志直观。"
echo "      为什么默认关：这是诊断档 —— 画面会多出文字叠层，"
echo "            而且调试通道有额外开销，取景可能变卡。"
echo "      适用范围：联发科。高通暂无对应机制（调研中）。"
echo ""

echo "  night-multiframe   多帧帧数 / 降噪 / 锐化（实验档）[默认关]"
echo "      改厂商低光配置里的数值。效果不保证，需自己 A/B 对比。"
echo "      为什么默认关：属实验性质，不同机型效果差异大。"
echo ""

echo "  perf-camera        相机管线性能档                 [默认关]"
echo "      让多帧合成有足够算力跑完。代价：功耗与发热增加。"
echo ""

echo "  不需要开关、随时可用的只读命令："
echo "      xcamctl check          详细诊断（不改任何东西）"
echo "      xcamctl cams           看每颗摄像头规格与 sensor 型号"
echo "      xcamctl scan sysfs     探测相机 sysfs / V4L2 节点"
echo "      xcamctl scan keys      看本机真实存在的相机配置键"
echo ""

echo "  启用：xcamctl apply <档位名>      撤销：xcamctl rollback"
echo "  启用前建议先测基线：xcamctl boot 3"
echo ""

echo "==================================="
echo " 常用命令（在终端里执行）"
echo "==================================="
echo ""
echo "  xcamctl check"
echo "      详细诊断当前状态（只读，不改任何东西）"
echo ""
echo "  xcamctl cams"
echo "      看本机每颗摄像头的规格与 sensor 型号"
echo ""
echo "  xcamctl rollback"
echo "      完全回滚，把所有改动还原成出厂状态"
echo ""
echo "  xcamctl night"
echo "      夜景能力检查与操作指引"
echo ""
echo " 全部命令：xcamctl help"
echo ""
