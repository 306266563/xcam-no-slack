#!/system/bin/sh
# 相机不摆烂 - 公共函数库
# 被 customize.sh / service.sh / xcamctl 三处 source。
# 约定：所有函数名以 xc_ 前缀，避免污染调用方命名空间。

XC_TAG="XCam"

# ---------------------------------------------------------------------------
# 日志
# ---------------------------------------------------------------------------
xc_logfile() {
	[ -n "$XC_LOG" ] && { printf '%s\n' "$XC_LOG"; return 0; }
	if [ -n "$MODDIR" ] && [ -d "$MODDIR" ]; then
		printf '%s\n' "$MODDIR/run/xcam.log"
	else
		printf '%s\n' "/data/local/tmp/xcam.log"
	fi
}

xc_log() {
	_level="$1"; shift
	_msg="$*"
	_lf="$(xc_logfile)"
	[ -d "$(dirname "$_lf")" ] || mkdir -p "$(dirname "$_lf")" 2>/dev/null
	# 日志轮转：手机上没有 logrotate，不自己截就会一直长
	# （刷机 + 调试一天能写出几 MB，全在 /data 上，用户不会想起来删）。
	# 超过 256 KB 就只留最近 200 行 —— 有用的永远是刚发生的那段现场，
	# 远古记录只会让 grep 变慢。备份那边已有「保留 N 份」的策略，日志这里补齐。
	if [ -s "$_lf" ]; then
		_sz="$(wc -c < "$_lf" 2>/dev/null | tr -d ' ')"
		case "$_sz" in
			''|*[!0-9]*) ;;
			*)
				if [ "$_sz" -gt 262144 ]; then
					tail -n 200 "$_lf" > "$_lf.tmp" 2>/dev/null &&
						mv -f "$_lf.tmp" "$_lf" 2>/dev/null
				fi
				;;
		esac
		unset _sz
	fi
	# logcat 里带标签，方便 adb logcat -s XCam 实时看
	case "$_level" in
		E) log -t "$XC_TAG" -p e "$_msg" 2>/dev/null ;;
		W) log -t "$XC_TAG" -p w "$_msg" 2>/dev/null ;;
		*) log -t "$XC_TAG" -p i "$_msg" 2>/dev/null ;;
	esac
	printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$_level" "$_msg" >> "$_lf" 2>/dev/null
	# 回显规则：install 阶段全回显；错误与警告一律回显；
	# 其余只在交互终端里回显，避免被脚本调用时刷屏。
	# 以前只判断 [ -t 1 ]，E/W 也一起被吞，用户只看得到退出码。
	case "$_level" in
		E|W) printf '%s\n' "$_msg" ;;
		*) [ -t 1 ] || [ "$XC_STAGE" = "install" ] && printf '%s\n' "$_msg" ;;
	esac
}

xc_info()  { xc_log I "$@"; }
xc_warn()  { xc_log W "$@"; }
xc_err()   { xc_log E "$@"; }
xc_debug() {
	[ "$(xc_conf DEBUG false)" = "true" ] || return 0
	xc_log D "$@"
}

# ---------------------------------------------------------------------------
# 配置读取：先读默认 conf，再读运行时 applied.conf 覆盖
# ---------------------------------------------------------------------------
XC_CONF_DEFAULT=""
XC_CONF_APPLIED=""

xc_conf_init() {
	XC_CONF_DEFAULT="${MODDIR:-.}/config/xcam.conf"
	XC_CONF_APPLIED="${MODDIR:-.}/run/applied.conf"
}

xc_conf() {
	# xc_conf KEY [DEFAULT]
	_key="$1"; _def="$2"
	_val=""
	if [ -f "$XC_CONF_APPLIED" ]; then
		_val="$(grep -E "^${_key}=" "$XC_CONF_APPLIED" 2>/dev/null | tail -n 1 | cut -d= -f2-)"
	fi
	if [ -z "$_val" ] && [ -f "$XC_CONF_DEFAULT" ]; then
		_val="$(grep -E "^${_key}=" "$XC_CONF_DEFAULT" 2>/dev/null | tail -n 1 | cut -d= -f2-)"
	fi
	[ -z "$_val" ] && _val="$_def"
	# 归一化布尔
	case "$_val" in
		1|yes|YES|on|ON|true|TRUE) _val="true" ;;
		0|no|NO|off|OFF|false|FALSE) _val="false" ;;
	esac
	printf '%s' "$_val"
}

xc_conf_set() {
	# xc_conf_set KEY VALUE —— 写入 applied.conf（运行时覆盖）
	#
	# 就地初始化路径，不调用外部初始化函数：早期版本调用过一个已被删除的
	# 函数，返回 127 在 set -e 下会中断整个安装脚本，且无任何提示。
	[ -n "$XC_CONF_APPLIED" ] || XC_CONF_APPLIED="${MODDIR:-.}/run/applied.conf"
	[ -d "$(dirname "$XC_CONF_APPLIED")" ] || mkdir -p "$(dirname "$XC_CONF_APPLIED")" 2>/dev/null

	_key="$1"; _val="$2"
	if grep -qE "^${_key}=" "$XC_CONF_APPLIED" 2>/dev/null; then
		# 用临时文件重写：sed -i 在部分 toybox 上不可用
		awk -v k="$_key" -v v="$_val" '
			$0 ~ "^"k"=" { print k"="v; next } { print }
		' "$XC_CONF_APPLIED" > "$XC_CONF_APPLIED.tmp" && mv "$XC_CONF_APPLIED.tmp" "$XC_CONF_APPLIED"
	else
		printf '%s=%s\n' "$_key" "$_val" >> "$XC_CONF_APPLIED"
	fi
}

# ---------------------------------------------------------------------------
# xc_conf_doc —— 往 applied.conf 顶部写一段"这个文件是什么 + 怎么调档位"的说明
#
# 把档位清单与用法写进 applied.conf，用户打开文件就能看到该填什么。
# install / apply / xcamctl set 都会调用，配置被重建时说明不会丢。
# ---------------------------------------------------------------------------
# 去掉 applied.conf 里重复的说明块，只留第一块。
# 幂等判断曾经写错导致说明被反复追加（真机堆过三段），修判断只能防新增，
# 已经堆过的机器要靠这个自愈。
# 判定：连续以 # 开头、且含「# 相机不摆烂 —— 运行时配置」标记的一段算说明块。
# 用户自己加的注释不含这个标记，不受影响。
xc_conf_doc_dedup() {
	_dd="$1"
	[ -f "$_dd" ] || return 0
	awk '
		function flush_block() {
			# 只有「以分隔线开头 + 块内含标记」才算说明块。
			# 这样用户自己加的普通注释不会被误判、不会被删。
			if (blk_is_sep && blk_has_mark) {
				seen++
				if (seen == 1) printf "%s", blk   # 只留第一块
			} else {
				printf "%s", blk
			}
			blk = ""; blk_n = 0; blk_is_sep = 0; blk_has_mark = 0
		}
		/^#/ {
			# 分隔线是块边界 —— 上一版没做这个，
			# 三份紧挨着的说明被当成一个块，等于没去重。
			if ($0 ~ /^# =+$/ && blk_n > 0) flush_block()
			if (blk_n == 0 && $0 ~ /^# =+$/) blk_is_sep = 1
			blk = blk $0 "\n"
			if ($0 ~ /^# 相机不摆烂 —— 运行时配置/) blk_has_mark = 1
			blk_n++
			next
		}
		{ flush_block(); print }
		END { flush_block() }
	' "$_dd" > "$_dd.dedup" 2>/dev/null || { rm -f "$_dd.dedup"; return 0; }
	if [ -s "$_dd.dedup" ]; then
		mv "$_dd.dedup" "$_dd" 2>/dev/null || rm -f "$_dd.dedup"
	else
		rm -f "$_dd.dedup"
	fi
	return 0
}

xc_conf_doc() {
	_f="${XC_CONF_APPLIED:-${MODDIR:-.}/run/applied.conf}"
	[ -d "$(dirname "$_f")" ] || mkdir -p "$(dirname "$_f")" 2>/dev/null
	[ -f "$_f" ] || : > "$_f" 2>/dev/null

	# 已经有说明就跳过，避免重复堆叠。
	# 注意匹配的是真实存在的那一行：写入时「# ====」分隔线与
	# 「# 相机不摆烂 —— 运行时配置」是相邻两行，不在一行上。
	# 原先写成 "^# ==== 相机不摆烂"，永远匹配不上 ——
	# 于是每次 apply 都追加一份，真机上堆了三段。
	if grep -q "^# 相机不摆烂 —— 运行时配置" "$_f" 2>/dev/null; then
		# 顺手去掉历史遗留的重复块（已装过的机器自愈）
		xc_conf_doc_dedup "$_f"
		return 0
	fi
	# 写入前也先清一遍，保证永远只有一份
	xc_conf_doc_dedup "$_f"

	_tmp="$_f.docnew"
	{
		printf "%s\n" "# ============================================================================"
		printf "%s\n" "# 相机不摆烂 —— 运行时配置（本文件由模块生成，优先级高于 config/xcam.conf）"
		printf "%s\n" "#"
		printf "%s\n" "# 怎么改推荐用命令，不要手改这个文件："
		printf "%s\n" "#     xcamctl set <键名> <值>       例：xcamctl set DEBUG true"
		printf "%s\n" "#   命令方式会自动记账，方便精确回滚。"
		printf "%s\n" "#   生效：属性类立即生效；档位类需要 xcamctl apply 或重启。"
		printf "%s\n" "#"
		printf "%s\n" "# 本文件里真正生效的键就是下面这几行（# 开头的是说明，不是配置）"
		printf "%s\n" "#   ACTIVE_PROFILE   该填什么：填 profiles/ 下的档位名（由 xcamctl apply 自动写入）"
		printf "%s\n" "#   其余 xcamctl set 过的键也会追加在下面"
		printf "%s\n" "#   没写在这里的键 = 用 config/xcam.conf 里的默认值"
		printf "%s\n" "#"
		printf "%s\n" "# ============================================================================"
		printf "%s\n" "#  档位怎么选—— 先按这张表定位，再看下面的细节"
		printf "%s\n" "# ============================================================================"
		printf "%s\n" "#                                                                              "
		printf "%s\n" "#   风险从低到高（★ = 装机默认）：                                              "
		printf "%s\n" "#                                                                              "
		printf "%s\n" "#   ┌────────────────────────┬──────┬────────────────────────────────────────┐ "
		printf "%s\n" "#   │ 档位                   │ 风险 │ 说明                                   │ "
		printf "%s\n" "#   ├────────────────────────┼──────┼────────────────────────────────────────┤ "
		printf "%s\n" "#   │ safe-runtime ★         │ 零   │ 只写内存属性，重启即消失               │ "
		printf "%s\n" "#   │ perf-camera            │ 零   │ 抬高 HAL 性能档；功耗/发热上升        │ "
		printf "%s\n" "#   │ safe-defaults          │ 零   │ 兜底档：只写本机已存在的键         │ "
		printf "%s\n" "#   │ soc-<世代>             │ 低   │ 会改厂商配置文件，可能改差             │ "
		printf "%s\n" "#   │ device-<代号>          │ 低   │ 同上，机型专属                         │ "
		printf "%s\n" "#   │ night-multiframe       │ 中   │ 实验档：改多帧/降噪，效果不保证        │ "
		printf "%s\n" "#   │ video-stable           │ 中   │ 录像档：抬降频点 + 关帧率日志          │ "
		printf "%s\n" "#   └────────────────────────┴──────┴────────────────────────────────────────┘ "
		printf "%s\n" "#                                                                              "
		printf "%s\n" "#   ⚠ 兜底档是 safe-defaults —— 认不出机型时用，只写本机已存在的属性键，   "
		printf "%s\n" "#     一个键都不编造。它不是「更强的档位」，而是最保守的一层。                  "
		printf "%s\n" "#     任何时候想回到绝对安全： xcamctl set RISK_LEVEL safe                     "
		printf "%s\n" "#                              xcamctl apply safe-runtime                     "
		printf "%s\n" "# ============================================================================"
		printf "%s\n" "#"
		printf "%s\n" "# ---- 第 1 档  safe-runtime  零风险 · 装机默认 · 推荐------------------"
		printf "%s\n" "#   改什么：只注入内存属性（resetprop），一个字节都不写系统分区。"
		printf "%s\n" "#   风险  ：零。断电/重启即消失，物理上不可能变砖。"
		printf "%s\n" "#   收益  ：中低。关掉相机 HAL 日志开销、打开多帧降噪(MFNR)、固定对焦链。"
		printf "%s\n" "#   适合  ：所有人。"
		printf "%s\n" "#   切换  ：xcamctl apply safe-runtime"
		printf "%s\n" "#"
		printf "%s\n" "# ---- 第 2 档  perf-camera  进取 · 抬高相机 HAL 性能档-----------------"
		printf "%s\n" "#   改什么：把相机 HAL 的性能档位调高，让多帧合成有算力跑完。"
		printf "%s\n" "#   风险  ：零（仍然只写内存），但功耗与发热上升。"
		printf "%s\n" "#   收益  ：夜景与暗部细节相对明显。"
		printf "%s\n" "#   适合  ：性能有余量的机型（骁龙 870 / 8 系）。"
		printf "%s\n" "#   ⚠ 发热大的机型（如骁龙 888）慎用：过热会让处理管线降频，反而更差。"
		printf "%s\n" "#   切换  ：xcamctl apply perf-camera"
		printf "%s\n" "#"
		printf "%s\n" "# ---- 录像档  video-stable  长视频 · 更平缓的降频点 ------------------"
		printf "%s\n" "#   改什么：把相机场景的 CPU 降频点抬到 +6 度，并关掉录像期间的帧率日志。"
		printf "%s\n" "#   为什么单独一档：拍照是几秒内拉满 CPU，温度是脉冲；录像持续几分钟，"
		printf "%s\n" "#             温度是一条上爬的曲线，用拍照那套 +4 度录到三五分钟还会撞上去。"
		printf "%s\n" "#   风险  ：中 —— 会改厂商 thermal 配置文件（需 RISK_LEVEL=file）。"
		printf "%s\n" "#   ⚠ 代价：机身更热且热得更久；传感器温度升高会增加暗电流噪声，"
		printf "%s\n" "#           夏天户外录长视频会更早发噪；不降频 = 更耗电。"
		printf "%s\n" "#   适合  ：需要连续录五分钟以上。随手拍十几秒的短片没必要开。"
		printf "%s\n" "#   切换  ：xcamctl apply video-stable"
		printf "%s\n" "#"
		printf "%s\n" "# ---- 第 3 档  soc-<世代> / device-<代号>  最强 · 会改配置文件----------"
		printf "%s\n" "#   改什么：在属性之外，修改厂商相机配置文件（camxoverridesettings 等）。"
		printf "%s\n" "#   风险  ：低但不再是零 —— 会改变厂商的成像策略，可能改差。"
		printf "%s\n" "#   收益  ：最大。这是唯一能碰「成像策略」的一层。"
		printf "%s\n" "#   适合  ：愿意逐条验证、能接受反复试的人。"
		printf "%s\n" "#"
		printf "%s\n" "#   ⚠ 前提：RISK_LEVEL 不能是 safe（safe 会把这些条目整段跳过）"
		printf "%s\n" "#        xcamctl set RISK_LEVEL file"
		printf "%s\n" "#        xcamctl apply soc-qcom-845      （换成你的世代）"
		printf "%s\n" "#        只读分区还需：xcamctl overlay build   然后重启一次"
		printf "%s\n" "#        出问题：xcamctl rollback"
		printf "%s\n" "#"
		printf "%s\n" "#   可填的世代档（对照你的芯片）："
		printf "%s\n" "#     soc-qcom-845          骁龙 845        soc-qcom-855          骁龙 855"
		printf "%s\n" "#     soc-qcom-870          骁龙 865 / 870  soc-qcom-888          骁龙 888"
		printf "%s\n" "#     soc-qcom-8gen1        骁龙 8 Gen 1    soc-qcom-8gen2        骁龙 8 Gen 2"
		printf "%s\n" "#     soc-qcom-8gen3        骁龙 8 Gen 3    soc-qcom-8elite       骁龙 8 至尊版"
		printf "%s\n" "#     soc-qcom-8elite-gen5  至尊版 Gen 5    soc-qcom-8elite-gen6  至尊版 Gen 6"
		printf "%s\n" "#     soc-mtk-d9300 / d9200 / d9000 / d8xxx / d6xxx          联发科"
		printf "%s\n" "#   可填的机型档（只对对应机型生效）："
		printf "%s\n" "#     device-polaris  MIX 2S        device-alioth  K40 / POCO F3"
		printf "%s\n" "#     device-dada     小米 15       device-xaga    Note 11T Pro / K50i"
		printf "%s\n" "#"
		printf "%s\n" "# ---- 第 4 档  night-multiframe  实验 · 效果不保证 · 默认关-------------"
		printf "%s\n" "#   改什么：厂商低光算法配置里的多帧合成帧数与降噪档位："
		printf "%s\n" "#             /vendor/lib/camera/components/etc/morpho_lowlight*.xml"
		printf "%s\n" "#   为什么要它（实测）：MIX 2S 主摄与前摄在全部 ISO 档都是 1 帧，"
		printf "%s\n" "#             也就是单帧硬扛 —— 这就是夜景噪点多的直接原因。"
		printf "%s\n" "#             合成 N 帧后随机噪声约降为 1/√N（2 帧≈0.71，4 帧≈0.5）。"
		printf "%s\n" "#   风险  ：中。改的是成像策略，不是运行条件："
		printf "%s\n" "#             · 拍摄变慢，拍会动的东西更容易糊"
		printf "%s\n" "#             · 发热上升，过热会让管线降频"
		printf "%s\n" "#             · 效果不保证，必须以实拍 A/B 对比为准"
		printf "%s\n" "#   ⚠ 降噪(y_nr_level)是最容易改坏的一项：调高会涂抹细节，"
		printf "%s\n" "#     且它是 sensor 特性，不要跨摄像头抄。"
		printf "%s\n" "#"
		printf "%s\n" "#   默认模式 = 四颗摄像头（主摄/超广角/长焦/前置）一起增强，"
		printf "%s\n" "#   语义是「只抬高不降低」，本来就是 2 帧的不会被改差。"
		printf "%s\n" "#   只想增强某一颗：编辑 profiles/night-multiframe/overrides.list，"
		printf "%s\n" "#   把不想动的摄像头那几行前面加 # 注释掉。"
		printf "%s\n" "#   取值来源：config/night-floors.list（auto），也可直接写数字。"
		printf "%s\n" "#"
		printf "%s\n" "#   怎么开："
		printf "%s\n" "#        xcamctl set RISK_LEVEL file"
		printf "%s\n" "#        xcamctl apply night-multiframe"
		printf "%s\n" "#        xcamctl overlay build     然后重启一次"
		printf "%s\n" "#   先看现状（不改任何东西）：xcamctl night   /   xcamctl cams"
		printf "%s\n" "#"
		printf "%s\n" "#   查看全部可选项及每个档位的详细说明：xcamctl profiles"
		printf "%s\n" "#"
		printf "%s\n" "# 怎么知道自己现在在第几档"
		printf "%s\n" "#    看下面的 ACTIVE_PROFILE，或执行 xcamctl status"
		printf "%s\n" "#    管理器里点模块的「操作」按钮也能看到"
		printf "%s\n" "#"
		printf "%s\n" "# ============================================================================"
		printf "%s\n" "#  所有可配置键—— 带默认值"
		printf "%s\n" "# ============================================================================"
		printf "%s\n" "#  总开关与风险"
		printf "%s\n" "#    ENABLE               true    总开关；false = 模块停用，不注入任何东西"
		printf "%s\n" "#    RISK_LEVEL           safe    safe/file/lib —— 硬约束，决定能不能改文件"
		printf "%s\n" "#                                   safe 只写内存；file 才允许改厂商配置"
		printf "%s\n" "#  功能层（与 RISK_LEVEL 是双重门控）"
		printf "%s\n" "#    ENABLE_PROPS         true    属性注入（Layer 1）"
		printf "%s\n" "#    ENABLE_XML           true    配置文件补丁（Layer 2；RISK_LEVEL=safe 时仍跳过）"
		printf "%s\n" "#    ENABLE_LIB           false   HAL 库替换（Layer 3，变砖级，别开）"
		printf "%s\n" "#  监控与自动化"
		printf "%s\n" "#    ENABLE_AUTO_CHECK    true    开机自动套用当前档位"
		printf "%s\n" "#    ENABLE_VERSION_WATCH true    比对相机 App/HAL/配置指纹，变了就告警"
		printf "%s\n" "#                                  （厂商更新后旧键名可能失效，这个能提醒你）"
		printf "%s\n" "#    USE_RUST_CORE        false   用 Rust 核心做识别/选档（跑不了会自动回退）"
		printf "%s\n" "#  安全阀（自动熔断）"
		printf "%s\n" "#    ENABLE_FUSE          true    相机连续异常时自动回滚并停用"
		printf "%s\n" "#    FUSE_FAIL_LIMIT      3       连续几次 HAL 失败触发熔断（建议 3）"
		printf "%s\n" "#    BACKUP_KEEP          5       保留最近几份配置备份"
		printf "%s\n" "#  日志"
		printf "%s\n" "#    DEBUG                false   详细日志（排查时开）；xcamweb logs 抓日志"
		printf "%s\n" "#"
		printf "%s\n" "#   ⚠ 不在本文件里的开关："
		printf "%s\n" "#      ENABLE_VOLUME_KEY_CONFIRM —— 安装时按键确认，只在安装那一刻读"
		printf "%s\n" "#        （写在这里不生效；要开得改刷入包里的 customize.sh）"
		printf "%s\n" "#"
		printf "%s\n" "# 改坏了怎么办"
		printf "%s\n" "#    xcamctl set RISK_LEVEL safe    回到最保守状态（不再改任何文件）"
		printf "%s\n" "#    xcamctl rollback               撤销全部改动（从最近备份还原）"
		printf "%s\n" "#    xcamctl apply safe-runtime     换成零风险档"
		printf "%s\n" "#    命令都跑不了：touch /data/adb/modules/xcam_no_slack/disable 后重启"
		printf "%s\n" "# ============================================================================"
		cat "$_f" 2>/dev/null
	} > "$_tmp" 2>/dev/null
	if [ -s "$_tmp" ]; then
		mv "$_tmp" "$_f" 2>/dev/null || rm -f "$_tmp" 2>/dev/null
	fi
}

# ---------------------------------------------------------------------------
# 设备探测
# ---------------------------------------------------------------------------
# 输出: xiaomi|other
xc_oem() {
	case "$(getprop ro.product.brand 2>/dev/null)$(getprop ro.product.manufacturer 2>/dev/null)" in
		*[Xx]iaomi*|*[Rr]edmi*|*[Pp]oco*) printf 'xiaomi' ;;
		*) printf 'other' ;;
	esac
}

# 输出: qcom|mtk|exynos|unknown
#
# 注意 MTK 的特殊性：有些天玑机型的 ro.board.platform 是空的，
# 或者只返回 "mtk" 这种没有具体型号的值。所以这里要多探几个属性，
# 否则会把一台正常的天玑机判成 unknown，然后所有 MTK 专属处理都不会触发。
xc_platform() {
	_p="$(getprop ro.board.platform 2>/dev/null)"
	_h="$(getprop ro.hardware 2>/dev/null)"
	# MTK 专属探测：这些属性只在联发科平台上有值
	_mtk="$(getprop ro.vendor.mediatek.platform 2>/dev/null)$(getprop ro.mediatek.platform 2>/dev/null)"
	_soc_m="$(getprop ro.soc.manufacturer 2>/dev/null)"
	_soc_n="$(getprop ro.soc.model 2>/dev/null)"

	# 先看明确的联发科标记（比字符串猜前缀可靠）
	case "$_mtk$_soc_m" in
		*[Mm]ediatek*|*[Mm][Tt][Kk]*) printf 'mtk'; return 0 ;;
	esac
	case "$_soc_n" in
		[Dd]imensity*|mt[0-9]*) printf 'mtk'; return 0 ;;
	esac

	case "$_p$_h" in
		# 高通平台串有两代前缀，必须都覆盖：
		#   sm*  —— sm8150 / sm8250 / sm8350 / sm8450 / sm8650 / sm8750
		#   sdm* —— sdm845 / sdm710 / sdm660 / sdm636（845 及更早）
		# 只写 *sm* 会漏掉全部 sdm*：`sdm845` 里 s 后面是 d 不是 m，
		# 不存在 "sm" 子串 —— 实测表现为整机被判成 unknown，
		# 连带"画质可调性"也报成"平台未识别"。
		*sm*|*sdm*|*msm*|*qcom*|*kona*|*kalama*|*taro*|*cape*|*waipio*|*pineapple*|*sun*|*canoe*|*kaanapali*) printf 'qcom' ;;
		*mt*|*mtk*|*mediatek*) printf 'mtk' ;;
		*exynos*|*universal*) printf 'exynos' ;;
		*) printf 'unknown' ;;
	esac
}

# 输出 SoC 世代标签，用于回退匹配 profile
# 例：sdm845 -> qcom-845 ; sm8550 -> qcom-8gen2 ; mt6985 -> mtk-d9200
#
# ⚠ 匹配顺序有讲究：sdm845/sm8150 这类字符串互相包含，
#   必须把更具体的（数字更长的老平台）放在前面，否则会误匹配。
#   这一点写错过一次：sdm845 曾被 *sm* 规则吃掉当成 8gen1。
xc_soc_series() {
	_p="$(getprop ro.board.platform 2>/dev/null)"
	[ -z "$_p" ] && _p="$(getprop ro.hardware 2>/dev/null)"
	case "$_p" in
		# --- 骁龙 8 系新旧顺序：先精确的老平台 -------------------------
		sdm845|sdm845p|sda845)      printf 'qcom-845' ;;
		msm8998|msm8998p)           printf 'qcom-835' ;;
		msm8996|msm8996pro)         printf 'qcom-820' ;;
		# --- 骁龙 8 至尊版 后续世代（2025+）------------------------------
		# 注意：平台串除了 smXXXX 之外，高通还会同时用 SoC 内部代号
		# （如 kona/kalama/pineapple/canoe 都在 ro.board.platform 上出现过）。
		# 两者都要认，否则新机型会被判成 unknown 而落到通用档。
		#
		# 真机实测教训：Xiaomi 15（dada）报的是 sun 而不是 sm8750，
		# 而这里原先只写了 sm8750 —— 于是平台认得出是高通（xc_platform 有
		# *sun*），世代却认不出，档位退化成字符串 "sun"，比 unknown 更糟
		# （它会去找一个叫 soc-sun 的档位，找不到才发现不对）。
		# 教训：往 xc_platform 加代号时，必须同步加到这张世代表。
		#
		# 代号 -> 世代对应（高通官方 SoC 代号）：
		#   sun       = SM8750  8 至尊版          pineapple = SM8650  8 Gen 3
		#   kalama    = SM8550  8 Gen 2           taro      = SM8450  8 Gen 1
		#   cape      = SM8475  8+ Gen 1          waipio    = SM8450  8 Gen 1
		#   kona      = SM8250  865/870           lahaina   = SM8350  888
		#   canoe/kaanapali = SM8850  8 至尊版 Gen 5
		sm8950|sm8950p|glyph)                  printf 'qcom-8elite-gen6' ;;
		sm8850|sm8850p|sm8850_ac|canoe|kaanapali) printf 'qcom-8elite-gen5' ;;
		sm8750|sm8750p|sun)         printf 'qcom-8elite' ;;
		sm8650|sm8650p|pineapple)   printf 'qcom-8gen3' ;;
		sm8550|sm8550p|kalama)      printf 'qcom-8gen2' ;;
		sm8475|cape|sm8450|taro|waipio) printf 'qcom-8gen1' ;;
		sm8350|sm8350p|lahaina)     printf 'qcom-888' ;;
		sm8250|sm8250_ac|sm8250ab|kona)  printf 'qcom-870' ;;
		sm8150|sm8150p)             printf 'qcom-855' ;;
		sm7325|sm7350)              printf 'qcom-7series' ;;
		# --- 联发科 -----------------------------------------------------
		mt6989)                     printf 'mtk-d9300' ;;
		mt6985)                     printf 'mtk-d9200' ;;
		mt6983)                     printf 'mtk-d9000' ;;
		mt6895|mt6893|mt6877)       printf 'mtk-d8xxx' ;;
		mt6789|mt6833)              printf 'mtk-d6xxx' ;;
		# --- 兜底：按前缀粗判，别返回空 --------------------------------
		sdm*|msm*)                  printf 'qcom-legacy' ;;
		sm*)                        printf 'qcom-unknown' ;;
		mt*)                        printf 'mtk-unknown' ;;
		*)                          printf '%s' "$_p" ;;
	esac
}

# 粗判机型世代（用于给 845 这类老机器更贴合的提示）
# 输出：flagship | midrange | unknown
xc_device_tier() {
	case "$(getprop ro.board.platform 2>/dev/null)" in
		sdm845|msm8998|sm8150|sm8250|sm8350|sm8450|sm8475|sm8550|sm8650|sm8750|sm8850|sm8950)
			printf 'flagship' ;;
		mt6983|mt6985|mt6989|mt6895|mt6893)
			printf 'flagship' ;;
		sm7325|sm7350|mt6877|mt6789|mt6833|sdm7*)
			printf 'midrange' ;;
		*) printf 'unknown' ;;
	esac
}

# 系统相机包名（MIUI/HyperOS 各版本不同，全列出来）
xc_stock_camera_pkgs() {
	printf '%s\n' \
		com.android.camera \
		com.miui.camera \
		com.android.camera2
}

# 已知的第三方相机 / GCam 包名关键字（用于诊断泛白成因）
xc_thirdparty_camera_hints() {
	printf '%s\n' \
		com.google.android.GoogleCamera \
		com.google.android.apps.cameralite \
		net.sourceforge.opencamera \
		com.footej.camera \
		com.motioncam \
		com.dslr.camera \
		org.codeaurora.snapcam \
		com.ws.camera
}

# 摄像头库所在目录（不同 MIUI/HyperOS 版本路径不一致，逐个探测）
xc_camera_dirs() {
	for _d in \
		/vendor/etc/camera \
		/vendor/etc/camera/config \
		/odm/etc/camera \
		/system/etc/camera \
		/vendor/lib64/camera \
		/vendor/lib/camera \
		/vendor/lib/camera/components/etc \
		/vendor/lib64/camera/components/etc \
		/odm/lib/camera \
		/odm/lib64/camera
	do
		[ -d "$_d" ] && printf '%s\n' "$_d"
	done
}

xc_has_cmd() { command -v "$1" >/dev/null 2>&1; }

# ---------------------------------------------------------------------------
# 机型注册表
#
# 为什么需要它：光按 SoC 世代选档只能给泛化参数。要"按机型给最合适的参数"，
# 前提是先认出这是哪台机器。
#
# 字段：代号|机型名|平台|SoC世代|档次|主摄sensor|备注
#   · 平台串用同一列，便于按平台聚合
#   · sensor 只写有公开依据的；无依据写 unknown（不猜）
#   · 一个机型可能有多个代号（地区版），用逗号分隔，任一命中即算
#
# 新增机型：往这里加一行，再建一个 profiles/device-<代号>/ 即可。
# ---------------------------------------------------------------------------
xc_device_registry() {
	# ⚠ 紧跟着的这一行 here-doc 起始语句不能删。
	#   它一旦丢失，下面的注册表数据就会被 shell 当成命令逐行执行
	#   （表现为几百行 "polaris: not found" 之类的报错），
	#   且函数永远不会定义完成 → 所有依赖它的函数一起失效。
	#   这个坑真实发生过，排查了很久，所以在这里留下警告。
	cat <<'EOF'
polaris|Xiaomi MIX 2S|sdm845|qcom-845|flagship|IMX363|骁龙845/Spectra280；相机链为早期CamX，可用override键较少，改前必须先 xcam-scan keys 确认键名存在
dipper|Xiaomi Mi 8|sdm845|qcom-845|flagship|IMX363|骁龙845，与 MIX 2S 同代；键名可互相参照
sirius|Xiaomi Mi 8 SE|sdm845|qcom-845|flagship|IMX576|骁龙845 中端变体，键更少
perseus|Xiaomi MIX 3|sdm845|qcom-845|flagship|IMX363|骁龙845，滑盖机型
beryllium|POCO F1|sdm845|qcom-845|flagship|IMX363|骁龙845，CamX 早期实现
cepheus|Xiaomi Mi 9|sm8150|qcom-855|flagship|IMX586|骁龙855，CamX 支持开始完整
grus|Xiaomi Mi 9 SE|sm8150|qcom-855|flagship|IMX586|骁龙855
raphael,raphaelin|Redmi K20 Pro|sm8150|qcom-855|flagship|IMX586|骁龙855，升降前摄机型
andromeda|Xiaomi MIX 3 5G|sm8150|qcom-855|flagship|IMX363|骁龙855
davinci,davinciin|Redmi K20|sm8150|qcom-855|flagship|IMX582|骁龙855 标准版
umi,cmi|Xiaomi Mi 10 / 10 Pro|sm8250|qcom-870|flagship|S5KHMX|骁龙865，与870同为sm8250家族（相机链同一世代）
lmi,lmipro|Redmi K30 Pro / POCO F2 Pro|sm8250|qcom-870|flagship|IMX686|骁龙865
alioth,aliothin|Redmi K40 / POCO F3|sm8250|qcom-870|flagship|IMX582|骁龙870；CamX成熟+性能余量足，参数可玩性最好的一代，认真调有实际收益
thyme|Xiaomi Mi 10S|sm8250|qcom-870|flagship|S5KHMX|骁龙870
star,ares,venus|Xiaomi Mi 11|sm8350|qcom-888|flagship|S5KHM2|骁龙888；这一代发热明显，厂商功耗与画质取舍更激进，改多帧参数时注意温度与掉帧（ares/venus 为同代 Mi 11 系列变体）
mars|Xiaomi Mi 11 Ultra|sm8350|qcom-888|flagship|S5KGN2|骁龙888，副屏大底机型
haydn,haydnin|Redmi K40 Pro|sm8350|qcom-888|flagship|IMX686|骁龙888
renoir|Xiaomi Mi 11 Lite 5G|sm8350|qcom-888|midrange|OV64B|骁龙888 轻薄机型
cupid,rubens,matisse|Xiaomi 12|sm8450|qcom-8gen1|flagship|IMX766|骁龙8Gen1；CamX控制面变复杂，厂商默认开始偏直出好看，盲改易破坏平衡
zeus|Xiaomi 12 Pro|sm8450|qcom-8gen1|flagship|IMX707|骁龙8Gen1
psyche|Xiaomi 12X|sm8450|qcom-8gen1|flagship|IMX766|骁龙8Gen1
ingres|Redmi K50 Gaming|sm8450|qcom-8gen1|flagship|IMX686|骁龙8Gen1，游戏向机型
mayfly|Xiaomi 12S|sm8475|qcom-8gen1|flagship|IMX707|骁龙8+ Gen1（sm8475）。与8 Gen 1 同世代档；这一代换了台积电工艺，发热明显改善，性能余量比8 Gen1 更足，多帧相关项收益相对更好
diting|Xiaomi 12S Pro|sm8475|qcom-8gen1|flagship|IMX707|骁龙8+ Gen1（sm8475）
unicorn|Xiaomi 12S Ultra|sm8475|qcom-8gen1|flagship|IMX989|骁龙8+ Gen1（sm8475），1英寸大底。厂商默认策略已很激进，建议只调确认有问题的项
thor|Xiaomi 12 Pro 天玑版|mt6983|mtk-d9000|flagship|IMX707|天玑9000+。联发科平台，画质参数闭源改不了，模块只做诊断与降开销
yuechu|Redmi K50 Ultra / K50 至尊版|sm8475|qcom-8gen1|flagship|S5KHM6|骁龙8+ Gen1（sm8475）
ziyi|Xiaomi Civi 2|sm8475|qcom-8gen1|midrange|IMX766|骁龙8+ Gen1（sm8475）轻薄机型
fuxi,mondrian,redwood|Xiaomi 13|sm8550|qcom-8gen2|flagship|IMX800|骁龙8Gen2；大底+厂商激进默认策略，改动收益递减，只调确认有问题的项
nuwa|Xiaomi 13 Pro|sm8550|qcom-8gen2|flagship|IMX989|骁龙8Gen2，1英寸大底
ishtar|Xiaomi 13 Lite|sm8550|qcom-8gen2|midrange|IMX766|骁龙8Gen2 轻薄机型
socrates|Redmi K60 Pro|sm8550|qcom-8gen2|flagship|IMX800|骁龙8Gen2
corot|REDMI K60 Ultra|mt6985|mtk-d9200|flagship|IMX800|天玑9200+；联发科平台，厂商 tuning 表闭源，模块只做降 HAL 开销与诊断留证，改不了噪点影调色彩
houji,duchamp,aurora|Xiaomi 14|sm8650|qcom-8gen3|flagship|OV50H|骁龙8Gen3；默认策略已成熟，改差比改好容易，建议只开零风险项
shennong|Xiaomi 14 Pro|sm8650|qcom-8gen3|flagship|OV50H|骁龙8Gen3
manet|Redmi K70 Pro|sm8650|qcom-8gen3|flagship|OV50E|骁龙8Gen3
vermeer|Redmi K70|sm8650|qcom-8gen3|flagship|OV50E|骁龙8Gen3
dada,zorn,amethyst|Xiaomi 15|sm8750|qcom-8elite|flagship|OV50H|骁龙8至尊版；多帧/HDR默认全开且帧数充足，可提升空间最小，重点应放在留证（sig / fw）
haotian|Xiaomi 15 Pro|sm8750|qcom-8elite|flagship|OV50H|骁龙8至尊版
miro|Redmi K80 Pro|sm8750|qcom-8elite|flagship|OV50E|骁龙8至尊版
pudding,nezha|Xiaomi 17|sm8850|qcom-8elite-gen5|flagship|OV50X|骁龙8至尊版Gen5（SM8850-AC，SoC代号canoe/kaanapali）；⚠ 本世代尚无实地验证的参数，先跑 xcam-scan keys 看真实键名，不要直接套用旧世代结论
pandora|Xiaomi 17 Pro|sm8850|qcom-8elite-gen5|flagship|OV50X|骁龙8至尊版Gen5；⚠ 参数需自行用 xcam-scan 确认
popsicle|Xiaomi 17 Pro Max|sm8850|qcom-8elite-gen5|flagship|OV50X|骁龙8至尊版Gen5；⚠ 参数需自行用 xcam-scan 确认
xaga,xagapro|Redmi Note 11T Pro / K50i|mt6895|mtk-d8xxx|flagship|S5KGW1|天玑8100；走联发科Imagiq链（非CamX），dwp参数表闭源，画质参数改不了，本模块在此机型只提供诊断留证。注：本机型有两个版本且主摄不同 —— Note 11T Pro 是 64MP（S5KGW1），Pro+ 是 108MP（S5KHM2）；此处填销量更大的 Pro，实际以底尺寸反推为准
EOF
}

# ---------------------------------------------------------------------------
# 各平台的"画质可调性上限"
#
# 为什么把这件事写进代码而不是只写在文档里：
#   "MTK 上改了没用"如果不显式告知，用户会反复折腾、以为是配置没对。
#   与其让人猜，不如让模块在 status / check 里直接给出这台机器
#   能达到什么、达不到什么。
#
# 返回：0 = 能改变成像策略   1 = 只能做属性与诊断   2 = 平台未识别
# ---------------------------------------------------------------------------
xc_iq_capability() {
	case "$1" in
		qcom)   printf '0' ;;   # 高通 CamX：有文本 override 机制，能改策略
		mtk)    printf '1' ;;   # 联发科：dwp 参数表闭源，只能属性 + 诊断
		exynos) printf '1' ;;
		*)      printf '2' ;;   # 平台都认不出来就别承诺任何东西
	esac
}

# ---------------------------------------------------------------------------
# 抬高 thermal 配置里的降频阈值。只抬高，有上限。
#
# thermal 配置是 INI 风格（[节名] + set_point 49000），不是 key=value，
# 所以走不了 xc_patch_override。
#
# 安全约束（碰的是系统保护机制，必须保守）：
#   · 只抬高不降低，现值已达标就不动
#   · 抬高量有硬上限，绝不无界放热
#   · 改前备份，可精确还原
#   · 只动 set_point 触发点，不动 device_max_limit（降频后的频率上限）
#
# 入参：文件 抬高量(毫度) 上限(毫度)
#       抬高量允许负数，只在"退回上一次的抬高量"时用（见 xcam_apply.sh 的
#       thermal-raise 分支：两个档位都想抬时只按最大的那个生效，不叠加）。
#       正常应用档位永远传正数。
# 返回：0 = 改了，1 = 文件不可读，3 = 无需改动
# ---------------------------------------------------------------------------
xc_patch_thermal() {
	_f="$1"; _delta="$2"; _cap="$3"
	[ -f "$_f" ] || return 1
	# 允许前导负号，其余必须是数字
	case "${_delta#-}$_cap" in *[!0-9]*) return 1 ;; esac
	[ -n "${_delta#-}" ] || return 1
	[ "${_delta#-}" -gt 0 ] || return 1
	# 防护 1：只读分区直接放弃（/vendor 常是 EROFS，裸写会失败甚至损坏文件）。
	#   与 xc_patch_override 用同一套判据，不自己另写一套。
	#   少了这一步的后果：往只读分区丢一个 .xcamtmp 残file，
	#   日志只报"修改失败"，看不出真正原因。
	_d="$(dirname "$_f")"
	if command -v xc_can_write >/dev/null 2>&1 && ! xc_can_write "$_d"; then
		xc_warn "目录只读，跳过 thermal-raise: $_d"
		xc_warn "  （挂载选项: $(xc_mount_opts "$_d" 2>/dev/null)；只读机型请用 xcamctl overlay build 生成叠加层后重启）"
		return 1
	fi
	# 防护 2 前半：记录改动前状态，改完核对
	_before="$(command -v xc_stat_sig >/dev/null 2>&1 && xc_stat_sig "$_f" 2>/dev/null)"
	# 备份（与其它改动共用同一套备份机制，rollback 能一起还原）
	command -v xc_backup_file >/dev/null 2>&1 && xc_backup_file "$_f" >/dev/null 2>&1
	awk -v d="$_delta" -v cap="$_cap" '
		BEGIN { changed = 0 }
		# 只改 set_point / set_point_clr —— 这是 `ss`（step-wise）算法
		# 用来触发 CPU 降频的阈值，也就是"拍照时被砍到 1.25GHz"的那个点。
		#
		# 刻意不碰 thresholds / thresholds_clr：那批是 monitor 算法用的，
		# 对应电池充电、LCD 亮度、CPU 热插拔、高温状态等系统保护动作。
		# 实测踩到过：不限定键名时把 [BATTERY] 段的充电阈值一起抬了 ——
		# 那不是在优化相机，是在拆电池保护。
		/^[ \t]*(set_point|set_point_clr)[ \t]+[0-9]/ {
			key = $1
			out = key
			for (i = 2; i <= NF; i++) {
				v = $i + 0
				# 负 d 是"退回已抬高的量"，没有上限判断（退回去不会更热），
				# 但要保证不退到 0 以下 —— 温度阈值没有负值。
				if (d < 0) {
					# 负 d 是退回上一次的抬高量。原值超出上限的那些格当时
					# 根本没被抬过（正向分支要求 v + d <= cap），退的时候
					# 不能再退 —— 判据同上，保证退回是抬高的严格逆运算。
					if (v > 0 && v - d <= cap) {
						v = v + d
						if (v < 1) v = 1
						changed = 1
					}
				} else if (v > 0 && v + d <= cap) {
					v = v + d
					changed = 1
				}
				out = out " " v
			}
			print out
			next
		}
		{ print }
		END { if (!changed) exit 3 }
	' "$_f" > "$_f.xcamtmp" || {
		_rc=$?
		rm -f "$_f.xcamtmp" 2>/dev/null
		return "$_rc"
	}
	# 防护 2 后半：改后核对 —— 确认没变成 0 字节。
	#   thermal 配置被写坏会导致热管理失效，比不生效严重得多，
	#   所以宁可回滚这次改动也不能留下半截文件。
	if [ ! -s "$_f.xcamtmp" ]; then
		xc_warn "thermal 改写结果为空，已放弃（原文件未动）: $_f"
		rm -f "$_f.xcamtmp" 2>/dev/null
		return 1
	fi
	# 行数不能少 —— 少了说明把配置段吃掉了
	_nb="$(wc -l < "$_f" 2>/dev/null | tr -d ' ')"
	_na="$(wc -l < "$_f.xcamtmp" 2>/dev/null | tr -d ' ')"
	if [ -n "$_nb" ] && [ -n "$_na" ] && [ "$_na" -lt "$_nb" ]; then
		xc_warn "thermal 改写后行数变少（$_nb -> $_na），已放弃（原文件未动）: $_f"
		rm -f "$_f.xcamtmp" 2>/dev/null
		return 1
	fi
	# 防护 3：原子替换
	mv "$_f.xcamtmp" "$_f" || { rm -f "$_f.xcamtmp" 2>/dev/null; return 1; }
	return 0
}

# ---------------------------------------------------------------------------
# thermal 抬高量记账：同一个文件一轮应用里只按最大的那个值生效
#
# 为什么需要：perf-thermal 抬 4 度、video-stable 抬 6 度。两个档位一起被应用时，
# 同一个 set_point 被抬两次就是 10 度 —— 撞上 55 度上限后实际结果
# 跟只开大的那档完全不同，用户看机身温度会莫名其妙。
#
# 关键点：不能"先抬 4 度、再补 2 度就等价于一次抬 6 度"。
#   set_point 52000 + 4000 = 56000 > 55000 上限 → 4 度那次跳过这一格；
#   接着 52000 + 2000 = 54000 <= 55000 → 2 度那次抬了。
#   而一次抬 6 度会跳过它（58000 > 55000）。
#   同一条步进规则分两步走就是不等价。
#
# 所以做法是：先把这一轮所有档位想要的抬高量收集起来，同一文件取最大，
# 应用时每个文件只跑一次。记账文件 run/thermal.applied 一行一个：
#   文件路径|抬高量|上限
# 第二轮开始前清空；apply 结束后按记账结果统一落盘。
# ---------------------------------------------------------------------------
xc_thermal_ledger() {
	printf '%s' "${MODDIR:-.}/run/thermal.applied"
}

# 记：xc_thermal_plan <文件> <毫度数> <上限>
# 同文件已有记录时取较大的抬高量（上限也跟着那次走，取较大值）。
xc_thermal_plan() {
	_tp_f="$1"; _tp_d="$2"; _tp_c="$3"
	case "${_tp_d}${_tp_c}" in *[!0-9]*) return 1 ;; esac
	_led="$(xc_thermal_ledger)"
	[ -d "$(dirname "$_led")" ] || mkdir -p "$(dirname "$_led")" 2>/dev/null
	[ -f "$_led" ] || : > "$_led" 2>/dev/null || return 1
	awk -F'|' -v k="$_tp_f" -v v="$_tp_d" -v c="$_tp_c" '
		BEGIN { done = 0 }
		$1 == k {
			if (!done) {
				# 已记过：留大的。上限跟着大面积那次，不然会自相矛盾。
				pv = $2 + 0; pc = $3 + 0
				if (v + 0 > pv) print k "|" v "|" c
				else            print k "|" pv "|" pc
				done = 1
			}
			next
		}
		{ print }
		END { if (!done) print k "|" v "|" c }
	' "$_led" > "$_led.tmp" 2>/dev/null && mv "$_led.tmp" "$_led" 2>/dev/null
	return 0
}

# 清空本轮记账（每次 xcamctl apply 开始时调一次）
xc_thermal_reset() {
	rm -f "$(xc_thermal_ledger)" "$(xc_thermal_ledger).done" 2>/dev/null
	return 0
}

# 把记账里待处理的抬高量全部落盘。每个文件只跑一次，量取最大。
# 返回实际改动的文件数（写进 _XC_THERMAL_N 给摘要用）。
xc_thermal_commit() {
	_led="$(xc_thermal_ledger)"
	[ -f "$_led" ] || return 0
	_XC_THERMAL_N=0
	_XC_THERMAL_D=0
	while IFS='|' read -r _cf _cd _cc; do
		[ -n "$_cf" ] || continue
		case "${_cd}${_cc}" in *[!0-9]*|'') continue ;; esac
		# 取本轮最大抬高量，用于摘要里说"按哪档算"
		[ "$_cd" -gt "$_XC_THERMAL_D" ] && _XC_THERMAL_D="$_cd"
		xc_patch_thermal "$_cf" "$_cd" "$_cc"
		case "$?" in
			0) xc_info "thermal 阈值抬高 ${_cd}（上限 ${_cc}）: $_cf"; _XC_THERMAL_N=$((_XC_THERMAL_N + 1)) ;;
			3) xc_debug "thermal 阈值已达标，未改: $_cf" ;;
			*) xc_warn "thermal 修改失败: $_cf" ;;
		esac
	done < "$_led"
	return 0
}

# 应用完之后把 thermal 这块的最终结果说清楚。
# 用户最可能踩的坑：perf-thermal 和 video-stable 两个开关都开着，
# 以为会叠成 10 度，实际只按 6 度算。不说明白就会看着机身温度疑惑。
xc_thermal_summary() {
	[ "${_XC_THERMAL_N:-0}" -gt 0 ] || return 0
	printf '\n'
	printf '  thermal：本次实际抬高 %s 度（上限 55 度）\n' "$(( _XC_THERMAL_D / 1000 ))"
	printf '           两个 thermal 开关同时开时取较大的那个，不叠加\n'
	return 0
}

# 平台串 -> 芯片商品名。档位名（mtk-d8xxx）是给程序用的，不是给人看的。
# 找不到就原样返回，不编。
# 系统版本名（厂商那层，给人看的）。
#
# 各厂商写法不同：
#   HyperOS（小米新系统）  ro.mi.os.version.name / ro.mi.os.version.incremental
#   MIUI（小米旧系统）     ro.miui.ui.version.name
# 拿不到就输出空，不编 —— 底层安卓版本由 xc_android_version 单独出，
# 两者是两行，不要混在一起（厂商系统版本号不等于安卓版本号）。
xc_os_version() {
	# 属性值有的机型只有版本号（1.0.7.0），有的自带前缀（OS1.0.7.0）。
	# 统一处理，避免出现 "HyperOS HyperOS 1.0.7.0" 这种重复前缀。
	_osv_add() {
		case "$1" in
			*[Hh]yper[Oo][Ss]*|*[Mm][Ii][Uu][Ii]*) printf '%s' "$1" ;;
			OS*|os*) printf '%s %s' "$2" "${1#OS}" ;;
			*)       printf '%s %s' "$2" "$1" ;;
		esac
	}
	_v="$(getprop ro.mi.os.version.name 2>/dev/null)"
	[ -n "$_v" ] && { _osv_add "$_v" "HyperOS"; return 0; }
	_v="$(getprop ro.mi.os.version.incremental 2>/dev/null)"
	[ -n "$_v" ] && { _osv_add "$_v" "HyperOS"; return 0; }
	_v="$(getprop ro.miui.ui.version.name 2>/dev/null)"
	[ -n "$_v" ] && { _osv_add "$_v" "MIUI"; return 0; }
	printf ''
	return 0
}

# 底层安卓版本（给人看的）。拿不到输出空。
xc_android_version() {
	_v="$(getprop ro.build.version.release 2>/dev/null)"
	if [ -n "$_v" ]; then
		printf 'Android %s' "$_v"
	else
		printf ''
	fi
	return 0
}

xc_chip_name() {
	case "$1" in
		sm8950|sm8950p|glyph)                      printf '骁龙 8 至尊版 Gen 6' ;;
		sm8850|sm8850p|sm8850_ac|canoe|kaanapali)  printf '骁龙 8 至尊版 Gen 5' ;;
		sm8750|sm8750p|sun)                        printf '骁龙 8 至尊版' ;;
		sm8650|sm8650p|pineapple)                  printf '骁龙 8 Gen 3' ;;
		sm8550|sm8550p|kalama)                     printf '骁龙 8 Gen 2' ;;
		sm8475|cape)                               printf '骁龙 8+ Gen 1' ;;
		sm8450|taro|waipio)                        printf '骁龙 8 Gen 1' ;;
		sm8350|sm8350p|lahaina)                    printf '骁龙 888' ;;
		sm8250|sm8250_ac|sm8250ab|kona)            printf '骁龙 865 / 870' ;;
		sm8150|sm8150p)                            printf '骁龙 855' ;;
		msm8998)                                   printf '骁龙 835' ;;
		sdm845)                                    printf '骁龙 845' ;;
		mt6989)                                    printf '天玑 9300' ;;
		mt6985)                                    printf '天玑 9200 / 9200+' ;;
		mt6983)                                    printf '天玑 9000 / 9000+' ;;
		mt6895)                                    printf '天玑 8100' ;;
		mt6893)                                    printf '天玑 1200' ;;
		mt6877)                                    printf '天玑 900' ;;
		mt6789)                                    printf 'Helio G99' ;;
		mt6833)                                    printf '天玑 700' ;;
		"")                                        printf '' ;;
		*)                                         printf '%s' "$1" ;;
	esac
}

# 该平台"画质可调性"的一句话结论（给人看的）
xc_iq_capability_text() {
	case "$(xc_iq_capability "$1")" in
		0) printf '可改变成像策略（高通 CamX 有文本调参机制）' ;;
		1) printf '无法改变成像策略（联发科 dwp 参数表闭源，无公开 override 机制）' ;;
		*) printf '平台未识别，无法判断画质可调性' ;;
	esac
}

# ---------------------------------------------------------------------------
# 本机能开哪些档位（安装引导与操作按钮共用这一份判断）
#
# 为什么需要：刷完之后用户看到的是一堆命令，没有任何一句"我这台机器
# 到底能开什么"。档位有 30 个，绝大多数跟平台无关（写了也会被跳过），
# 真正的分歧只有平台这一条：高通能改成像策略，联发科只能降开销和留证。
#
# 输出每行一个：档位名|一句话收益
# 调用方自己决定怎么排版，这里只管"有哪些、什么意思"。
# ---------------------------------------------------------------------------
xc_recommend_profiles() {
	# 平台可以由调用方传进来。不传就自己算 —— 但调用方（customize.sh /
	# action.sh）本来就已经算过一次了，再算一遍等于白跑一轮 getprop。
	_plat="${1:-$(xc_platform 2>/dev/null)}"
	case "$_plat" in
		qcom)
			printf '%s\n' \
				'fast-camera|关掉高通 CamX 的日志与 dump，取景和连拍不再被写日志拖住' \
				'night-multiframe|保住暗光多帧合成的参数下限，夜里成片率更高' \
				'perf-thermal|抬高相机场景的降频触发点，连续拍照不因降频掉帧（机身会更热）' \
				'video-stable|录像专用的降频点，录几分钟后不因过热开始掉帧（发热与耗电更明显）' \
				'perf-thread|抬高相机 HAL 线程优先级，切换镜头更稳（不提升画质）'
			;;
		mtk)
			printf '%s\n' \
				'fast-camera|关掉联发科的 ulog / olog 写入，HAL 开销降下来' \
				'night-multiframe|保住暗光多帧合成的参数下限，夜里成片率更高' \
				'perf-thermal|抬高相机场景的降频触发点，连续拍照不因降频掉帧（机身会更热）' \
				'video-stable|录像专用的降频点，录几分钟后不因过热开始掉帧（发热与耗电更明显）'
			;;
		*)
			# 平台没认出来就只推一个最保守的：不承诺任何平台专属行为
			printf '%s\n' 'night-multiframe|保住暗光多帧合成的参数下限，夜里成片率更高'
			;;
	esac
}

# 本机不该开的档位，以及为什么。
# 这些档位确实存在，但在当前平台上要么无效、要么只有诊断价值，
# 与其让人一个个试，不如直接说清楚。
xc_avoid_profiles() {
	_plat="${1:-$(xc_platform 2>/dev/null)}"
	case "$_plat" in
		qcom)
			printf '%s\n' \
				'mtk-liveview|只有联发科 HAL 认这个取景叠加开关，高通上没有任何效果'
			;;
		mtk)
			printf '%s\n' \
				'mtk-liveview|能用，但只在取景画面上叠字看参数，是排查问题的工具，日常开着会拖慢取景' \
				'perf-thread|联发科不读这个线程优先级键，写了不生效'
			;;
	esac
}

# 查注册表某字段：xc_dev_lookup <代号> <字段序号 1..7>
# 命中则输出字段值，未命中输出空串
xc_dev_lookup() {
	_dev="$1"; _f="$2"
	[ -n "$_dev" ] || return 1
	# 同样用命令替换，保证输出可靠（本函数只输出，不靠退出码）
	xc_device_registry | while IFS='|' read -r _codes _name _plat _soc _tier _sensor _note; do
		case ",$_codes," in
			*",$_dev,"*)
				case "$_f" in
					1) printf '%s' "$_codes" ;;
					2) printf '%s' "$_name" ;;
					3) printf '%s' "$_plat" ;;
					4) printf '%s' "$_soc" ;;
					5) printf '%s' "$_tier" ;;
					6) printf '%s' "$_sensor" ;;
					7) printf '%s' "$_note" ;;
				esac
				return 0
				;;
		esac
	done
}

# ---------------------------------------------------------------------------
# sensor 型号识别
#
# 来源按可靠度：厂商 tuning 表文件名（com.qti.tuned.*.bin，高通，一次可给多颗）
# → 相机报告里的型号字串（dumpsys / getprop，平台无关）
# → 机型注册表主摄条目（兜底，只给一颗）。
#
# 三条约束：
#   · com.qti.tuned.default.bin 是厂商兜底表，不是 sensor，必须丢弃
#   · 型号后缀是字母数字混合（S5KHM2 / OV50H / S5K3M3），只匹配纯数字会漏掉
#     小米中高端最常用的一批；MTK 没有 tuning 表兜底，漏了只剩主摄一颗
#   · 无法把型号对应到 camera id（厂商不公开映射），所以只列型号不编造角色，
#     角色看 xcamctl cams（走 Camera2）
# ---------------------------------------------------------------------------
xc_sensor_pattern() {
	printf '%s' '(S5K[A-Z0-9]{3,5}|IMX[0-9]{3,4}|OV[0-9]{2,4}[A-Z0-9]{0,3}|GC[0-9]{2,4}[A-Z0-9]{0,2}|SC[0-9]{2,4}[A-Z0-9]{0,3}|HI[0-9]{3,4})'
}

# ---------------------------------------------------------------------------
# 本机摄像头数量
#
# 必须区分两个数，混用会得出错误结论：
#   逻辑 ID 数     Camera2 报的设备数。一颗物理摄像头常被暴露成多个逻辑 ID，
#                  所以这个数会大于物理数量。
#   物理摄像头数   按规格指纹去重后的数量，只有这个能跟识别出的型号数相比。
#
# MIX 2S 实测：逻辑 5 个、物理 3 颗、型号 3 颗全识别到。
# 拿 5 去比 3 会报「有 2 颗未能识别」，纯属假警报。
# ---------------------------------------------------------------------------

# 逻辑 ID 数（Camera2 原始报数）
xc_camera_count_logical() {
	_n="$(xc_camera_list 2>/dev/null | grep -c .)"
	case "$_n" in ''|*[!0-9]*) _n=0 ;; esac
	printf '%s' "$_n"
}

# 物理去重后的摄像头列表（格式同 xc_camera_list）。
#
# Camera2 给的是逻辑 ID，一颗物理摄像头常有多个。
# Xiaomi 15 实测：id 0/2/5/6 规格逐字段相同，遍历会列出 4 条一样的。
# 指纹与 xc_cam_role_map 一致，两边共用一套判据。
xc_camera_list_physical() {
	_cams="$(xc_camera_list 2>/dev/null)"
	[ -n "$_cams" ] || return 1
	printf '%s\n' "$_cams" | awk -F'|' '
		{
			sig = tolower($2) "|" $3 "|" $4 "|" $5 "|" $6
			if (seen[sig]++) next
			print
		}'
}
# 物理摄像头数（按规格指纹去重）—— 与 sensor 型号数比较时用这个
xc_camera_count() {
	_n="$(xc_cam_role_map 2>/dev/null | grep -c .)"
	case "$_n" in ''|*[!0-9]*) _n=0 ;; esac
	# 去重拿不到结果时退回逻辑数，总比报 0 强
	[ "$_n" -gt 0 ] 2>/dev/null && { printf '%s' "$_n"; return 0; }
	xc_camera_count_logical
}

# 小米自有的模块清单属性。两种键名与两种值格式，都要认：
#   persist.vendor.camera.mi.module.info    = back_main=imx800;back_ultra=imx355;
#   persist.vendor.camera.mi.module.infoext = front_main=imx596;back_macro=gc02m1;
#   persist.camera.module.info              = back_camera=Sony_imx363_I;back_aux_camera=Samsung_s5k3m3_I;
# 老机型（MIX 2S / polaris）用不带 vendor 的键名，且型号带厂商前缀；
# 新机型（K100 Pro Max / songyuan）改用十六进制代号：
#   back_main=0x9B;back_ultra=0x77;  front_main=0x95;back_tele4x=0x88_ii;
# 十六进制代号是厂商内部编号，没有公开对照表，只能原样显示（0x88_ii 这种
# 带后缀的同样照抄）。格式为「角色=型号;」循环，末尾带分号。
# 这是目前唯一能在联发科机型上稳定拿到全部 sensor 型号的来源
# （实测 REDMI K60 Ultra / corot：dumpsys 与 logcat 全文零型号命中，
#   而这两条属性一次给全四颗）。非小米机型不会有这些属性，返回空即可。
# 输出每行「型号<TAB>角色」，角色保留原样（back_main / front_main …），
# 由调用方决定怎么呈现。
xc_mi_sensor_map() {
	_e1="$(getprop persist.vendor.camera.mi.module.info 2>/dev/null)"
	_e2="$(getprop persist.vendor.camera.mi.module.infoext 2>/dev/null)"
	# 老键名：不带 vendor。polaris 上只有这一对，新机型上通常为空。
	_e3="$(getprop persist.camera.module.info 2>/dev/null)"
	_e4="$(getprop persist.camera.module.infoext 2>/dev/null)"
	_all="$_e1 $_e2 $_e3 $_e4"
	case "$_all" in
		*"="*) ;;
		*) return 1 ;;
	esac
	# 空格换成 ; 再按 ; 切，角色与型号按第一个 = 切
	printf '%s\n' "$_all" | tr ' ' ';' | tr ';' '\n' | awk -F= '
		$1 != "" && $2 != "" {
			role = $1
			mod  = $2
			gsub(/^[ \t]+|[ \t]+$/, "", role)
			gsub(/^[ \t]+|[ \t]+$/, "", mod)
			# 老键名的角色带 _camera 后缀（back_camera），统一去掉，
			# 否则下面的角色匹配全部落空。front_camera 同样处理。
			sub(/_camera$/, "", role)
			sub(/^back_aux$/, "back_aux", role)
			if (role != "" && mod != "") printf "%s\t%s\n", mod, role
		}' | sort -u
}

# 按模块角色表 + 我们判出的角色/朝向，取这一颗的 sensor 型号。
#   $1 = 我们判出的角色（主摄 / 超广角 / 长焦 / 前置 / 微距（辅助） / 副摄…）
#   $2 = facing（back / front）
# 厂商角色名与我们的角色名对不上时（例如它只写 back_main），
# 按前缀语义匹配：back_main->主摄、back_ultra->超广角、back_tele*->长焦、
# back_macro->微距、front_*->前置。匹配不到返回空，绝不乱猜。
xc_mi_sensor_of_role() {
	_want="$1"
	_face="$(printf '%s' "$2" | tr 'A-Z' 'a-z')"
	_map="$(xc_mi_sensor_map 2>/dev/null)"
	[ -n "$_map" ] || return 1
	printf '%s\n' "$_map" | awk -F'\t' -v w="$_want" -v fc="$_face" '
		BEGIN {
			# 我们的角色 -> 厂商后缀可能用的词
			if (w == "主摄")                 want = "main"
			else if (w == "超广角")          want = "ultra"
			else if (w ~ /^长焦/)            want = "tele"
			else if (w ~ /微距/)             want = "macro"
			else if (w == "前置")            want = "front"
			else if (w ~ /副摄/)             want = "aux"
			else                             want = ""
		}
		{
			role = tolower($2)
			# 朝向必须一致：前半段是 back_ 还是 front_
			if (fc == "front" && role !~ /^front/) next
			if (fc == "back"  && role !~ /^back/)  next
			if (want == "") next
			if (want == "front") { if (role ~ /^front/) { print $1; exit } next }
			# 老机型把主摄写成裸 "back"（back_camera 去掉后缀后），新机型写
			# back_main。两者都算主摄，但必须排在超广角/长焦/微距之前判断，
			# 否则裸 "back" 会被 index(role, "aux") 之类误伤。
			if (want == "main") {
				if (role == "back_main" || role == "back") { print $1; exit }
				# 只写了 back_* 且没有更精确后缀的，也算主摄
				if (role ~ /^back/ && role !~ /ultra|tele|macro|aux|depth|mono/) { print $1; exit }
				next
			}
			if (want == "aux" && role ~ /^back_aux$/) { print $1; exit }
			if (index(role, want) > 0) { print $1; exit }
		}'
}

xc_sensor_all() {
	_out=""
	# ⓪ 小米模块清单属性（联发科机型唯一完整的来源，放最前面）
	#    拿到型号后统一走 xc_sensor_strip_prefix 归一化，与其它来源同格式。
	_mi="$(xc_mi_sensor_map 2>/dev/null | cut -f1)"
	if [ -n "$_mi" ]; then
		for _s in $_mi; do
			_s="$(xc_sensor_strip_prefix "$_s")"
			[ -n "$_s" ] || continue
			case "$_out" in
				*"|$_s|"*) ;;
				*) _out="$_out|$_s|" ;;
			esac
		done
	fi
	# ① 厂商 tuning 表（高通机型最可靠，且能一次给出多颗）
	_ts="$(xc_tuning_sensors 2>/dev/null)"
	if [ -n "$_ts" ]; then
		for _s in $_ts; do
			_s="$(xc_sensor_strip_prefix "$_s")"
			[ -n "$_s" ] || continue
			case "$_out" in
				*"|$_s|"*) ;;
				*) _out="$_out|$_s|" ;;
			esac
		done
	fi
	# ② 从各处文本里扫型号（广谱模式，平台无关）
	#    MTK 机型没有 tuning 表，这一步是它们唯一的型号来源。
	_pat="$(xc_sensor_pattern)"
	for _src in "dumpsys media.camera" \
	            "getprop ro.vendor.camera.sensor" \
	            "getprop persist.vendor.camera.sensor"; do
		case "$_src" in
			dumpsys*) xc_has_cmd dumpsys || continue ;;
			getprop*) xc_has_cmd getprop || continue ;;
		esac
		_hits="$($_src 2>/dev/null | grep -oiE "$_pat" 2>/dev/null | sort -u)"
		[ -n "$_hits" ] || continue
		for _s in $_hits; do
			_s="$(xc_sensor_strip_prefix "$_s")"
			[ -n "$_s" ] || continue
			case "$_out" in
				*"|$_s|"*) ;;
				*) _out="$_out|$_s|" ;;
			esac
		done
	done
	# 说明：这里刻意不扫 /sys/bus/i2c/devices/*/name、/proc/device-tree、
	#   /vendor/lib/modules 这些位置。
	#   曾加过一段去扫，结果把充电 IC 的 I2C 设备名 sc8561 / sc8551 当成了
	#   sensor 型号报出来 —— 那两颗是南芯的充电芯片，不是摄像头。
	#   I2C 上挂着大量非摄像头设备，按名字模式匹配根本分不清，
	#   与其报假的，不如如实说"识别不出"。
	# ③ 注册表兜底（只能给一颗 —— 主摄）
	if [ -z "$_out" ]; then
		_g="$(xc_sensor_guess 2>/dev/null)"
		case "$_g" in
			""|unknown|Unknown) ;;
			*) _out="|$_g|" ;;
		esac
	fi
	[ -n "$_out" ] || return 1
	# |a|b|c| -> 一行一个
	printf '%s\n' "$_out" | tr '|' '\n' | grep -v '^$'
}

# 判断"本机 sensor 识别是否完整"：
#   0 = 完整（每颗物理摄像头都能给出型号，或摄像头数拿不到）
#   1 = 不完整（有摄像头既没有厂商清单型号，底尺寸也反推不出候选）
#
# ⚠ 不能拿 xc_sensor_all 的条数去比摄像头数。
#   实测 MIX 2S：xc_sensor_all 只给出 1 颗（IMX363，来自 vendor 目录），
#   但另外两颗（前置 OV5675、长焦 S5K3M3）都能用底尺寸反推出候选 ——
#   三颗全有型号，旧判据却报"有 2 颗未能识别"。
#   判据要落在"每颗摄像头到底有没有型号"，不是"型号清单有多长"。
xc_sensor_coverage() {
	_nc="$(xc_camera_count 2>/dev/null)"
	case "$_nc" in ''|*[!0-9]*) return 0 ;; esac
	[ "$_nc" -gt 0 ] 2>/dev/null || return 0
	_nm="$(xc_sensor_all 2>/dev/null | grep -c .)"
	case "$_nm" in ''|*[!0-9]*) _nm=0 ;; esac
	# 有厂商清单/文件名来源的型号够用就直接算完整
	[ "$_nm" -ge "$_nc" ] 2>/dev/null && return 0
	# 不够时逐颗数：能反推出候选的也算有型号
	xc_camera_list_physical 2>/dev/null | while IFS='|' read -r _id _fc _ap _fl _psz _px _iso _lvl; do
		[ -n "$_id" ] || continue
		_s=""
		if [ -n "$_fc" ]; then
			case "$_fc" in
				front) _s="$(xc_mi_sensor_of_role front front 2>/dev/null)" ;;
				back)  _s="$(xc_mi_sensor_of_role main back 2>/dev/null)" ;;
			esac
		fi
		[ -n "$_s" ] && { printf '1\n'; continue; }
		if [ -n "$_psz" ]; then
			case "$_psz" in
				*' '*) set -- $_psz; _s="$(xc_sensor_by_size "$1" "$2" 2>/dev/null)" ;;
				*)     _s="" ;;
			esac
		fi
		[ -n "$_s" ] && printf '1\n'
	done | grep -c . | {
		read -r _got
		case "$_got" in ''|*[!0-9]*) _got=0 ;; esac
		[ "$_got" -ge "$_nc" ] 2>/dev/null && exit 0
		exit 1
	}
}

# ---------------------------------------------------------------------------
# 把 tuning 表名归一成"纯 sensor 型号"
#   semco_imx363   → imx363       （去掉模组厂前缀）
#   primax_ov5675  → ov5675
#   s5k3m3sn03     → s5k3m3sn03   （无前缀，原样）
#   default        → （空）        ← 不是 sensor，丢掉
#
# 为什么必须做（用户真机回传暴露）：
#   · `com.qti.tuned.default.bin` 是厂商的兜底表，不是某颗 sensor。
#     不丢掉就会被算成"一颗 default sensor"，把摄像头数量报错。
#   · 带前缀的名字在 config/sensors.list 里查不到 → 规格栏全空。
#
# ⚠ 前缀去掉后如果长度不足（比如 `default` 这种词），判定为非型号。
# ---------------------------------------------------------------------------
xc_sensor_strip_prefix() {
	_v="$1"
	[ -n "$_v" ] || return 0
	# 去掉模组厂前缀：只在"下划线前那截明显是厂牌"时才切
	case "$_v" in
		semco_*|primax_*|sunny_*|ofilm_*|liteon_*|qtech_*|truly_*|camera_*|sensor_*)
			_v="${_v#*_}"
			;;
	esac
	# 去掉 sensor 厂前缀。老机型（polaris）的清单属性写成
	# Sony_imx363_I / Samsung_s5k3m3_I / OV_ov5675_I，前缀是厂牌不是型号的一部分。
	# 末尾的 _I / _M 之类是批次或封装后缀，同样不属于型号。
	case "$_v" in
		[Ss]ony_*|[Ss]amsung_*|[Oo][Vv]_*|[Oo]mnivision_*|[Gg]alaxycore_*|[Ss]mart[Ss]ens_*|[Hh]ynix_*|[Aa]ptina_*|[Tt]oshiba_*|[Ss]tl_*)
			_v="${_v#*_}"
			;;
	esac
	# 末尾的 _I / _M 之类是批次或封装后缀，同样不属于型号。
	# 只剥「下划线 + 单个字母」这种形态，避免把 s5k3m3sn03 这类正常型号砍掉。
	case "$_v" in
		*_[A-Za-z]) _v="${_v%_?}" ;;
	esac
	# 丢弃非型号项（厂商兜底表、占位值）
	case "$(printf '%s' "$_v" | tr 'A-Z' 'a-z')" in
		default|unknown|none|dummy|generic|"") return 0 ;;
	esac
	# 型号至少要像个型号：含字母且含数字（imx363 / ov5675 / s5k3m3sn03）
	case "$_v" in
		*[0-9]*)
			case "$_v" in
				*[A-Za-z]*) printf '%s' "$_v" ;;
			esac
			;;
	esac
	return 0
}

# 按底尺寸反推 sensor 型号。
#
# 底尺寸 = 像素数 x 单像素尺寸，是型号的物理指纹。联发科不给型号，
# 但底尺寸一定有 —— 拿它比对公开规格就能报出候选，对任何机型都成立。
#
# 入参：宽 高（mm）
# 输出：候选型号（逗号分隔），找不到输出空
# 容差：面积相对误差 8%（各机型报的尺寸有轻微出入）
xc_sensor_by_size() {
	_w="$1"; _h="$2"
	case "$_w$_h" in ''|*[!0-9.]*) printf ''; return 0 ;; esac
	_l="${MODDIR:-.}/config/sensor-sizes.list"
	[ -f "$_l" ] || { printf ''; return 0; }
	awk -F'|' -v w="$_w" -v h="$_h" '
		BEGIN { target = w * h; best = 0; out = "" }
		/^[ \t]*#/ || NF < 2 { next }
		{
			n = split($1, a, "x")
			if (n != 2) next
			area = (a[1] + 0) * (a[2] + 0)
			if (area <= 0) next
			# 相对误差
			d = (area > target) ? (area - target) / area : (target - area) / target
			if (d <= 0.08) {
				if (out == "") { out = $2; best = d }
				else if (d < best - 0.001) { out = $2; best = d }
			}
		}
		END { printf "%s", out }
	' "$_l" 2>/dev/null
}

# 统一取"本机代号"：优先 ro.product.device，其次 ro.build.product
xc_device_code() {
	_dev="$(getprop ro.product.device 2>/dev/null)"
	[ -z "$_dev" ] && _dev="$(getprop ro.build.product 2>/dev/null)"
	printf '%s' "$_dev"
}

# 给人看的机型名：优先市场名（Redmi K60 Pro），退回型号（22127RK46C）。
# 型号是一串字母数字，用户认不出来是哪台机器；市场名才是包装盒上写的。
# 返回值已经带品牌（Xiaomi 15 / Redmi K60 Pro），调用方不要再拼品牌，
# 否则会出 "Xiaomi Xiaomi 15"。
xc_model_display() {
	_brd="$(getprop ro.product.brand 2>/dev/null)"
	_mkt="$(getprop ro.product.marketname 2>/dev/null)"
	if [ -n "$_mkt" ]; then
		# 极少数机型的 marketname 不带品牌（如 MIX 2S），这时才补上。
		# 比较要忽略大小写：K60 Ultra 的 marketname 写作 "REDMI K60 Ultra"、
		# brand 写作 "Redmi"，逐字比会拼出 "Redmi REDMI K60 Ultra"。
		_lc_mkt="$(printf '%s' "$_mkt" | tr 'A-Z' 'a-z')"
		_lc_brd="$(printf '%s' "$_brd" | tr 'A-Z' 'a-z')"
		case "$_lc_mkt" in
			"$_lc_brd "*) printf '%s' "$_mkt" ;;
			*) printf '%s %s' "$_brd" "$_mkt" ;;
		esac
		return 0
	fi
	_mdl="$(getprop ro.product.model 2>/dev/null)"
	[ -n "$_brd" ] && printf '%s %s' "$_brd" "$_mdl" || printf '%s' "$_mdl"
}

xc_sha256() {
	if xc_has_cmd sha256sum; then
		sha256sum "$1" 2>/dev/null | cut -d' ' -f1
	elif xc_has_cmd busybox; then
		busybox sha256sum "$1" 2>/dev/null | cut -d' ' -f1
	else
		# 兜底：用大小+mtime 做弱指纹
		printf 'weak:%s:%s' "$(wc -c < "$1" 2>/dev/null)" "$(stat -c %Y "$1" 2>/dev/null)"
	fi
}

xc_sha256_str() {
	# 对字符串取指纹（用于"设备签名变了没有"的比较，只求稳定，不求密码学强度）
	_s="$1"
	if xc_has_cmd sha256sum; then
		printf '%s' "$_s" | sha256sum 2>/dev/null | cut -d' ' -f1
	elif xc_has_cmd busybox; then
		printf '%s' "$_s" | busybox sha256sum 2>/dev/null | cut -d' ' -f1
	else
		printf 'weak:%s' "$(printf '%s' "$_s" | wc -c | tr -d ' ')"
	fi
}

# ---------------------------------------------------------------------------
# 设备指纹 / 相机版本
#
# 为什么要这一组：
#   1. 「选最合适的算法档」的前提是知道"这台机器到底是什么"。其中
#      SoC 世代决定基线，而相机 App 版本 + 相机 HAL 库决定了厂商有没有
#      在版本迭代里改掉你依赖的那些键。
#   2. 更实际的价值是"变化告警"：相机 App 或相机 HAL 一变，你之前验证过的
#      参数结论就作废了，必须重新验证。没人提醒的话，你会在错误结论上继续调。
# ---------------------------------------------------------------------------

# 系统相机包名 + 版本号
# 输出：<包名>|<版本名>|<版本号>   找不到则输出空串
xc_cam_pkg_version() {
	# 版本号必须从完整的 dumpsys 输出里抓，不能截断。
	#
	# 出现过的坑：早期写成 `dumpsys package "$_p" | head -n 60`，
	# 而 dumpsys 开头是 Activity/Service/Provider 的解析表，
	# Packages 段（含 versionName/versionCode）常在 60 行之后 ——
	# MTK 机型元数据更多，更容易超出。表现就是相机明明装着，
	# 版本号却一直显示"未知"。
	#
	# grep -m1 命中第一条就退出，所以不加 head 也不会更慢。
	for _p in $(xc_stock_camera_pkgs); do
		_vn=""; _vc=""
		# 取值顺序：先 cut 再取第一个字段。
		#   不能先 tr -d ' ' —— 那会把空格删掉，让相邻字段粘在一起：
		#   `versionCode=420010000 minSdk=29` -> `420010000minSdk=29`
		#   于是版本号被解析成 `420010000minSdk`（实测踩到）。
		if xc_has_cmd dumpsys; then
			_vn="$(dumpsys package "$_p" 2>/dev/null | grep -m1 -E 'versionName=' \
				| cut -d= -f2- | tr -d '\r' | awk '{print $1}')"
			_vc="$(dumpsys package "$_p" 2>/dev/null | grep -m1 -E 'versionCode=' \
				| cut -d= -f2- | tr -d '\r' | awk '{print $1}')"
		fi
		# dumpsys 拿不到时再试 cmd package（新 ROM 上更快更稳）
		if [ -z "$_vn" ] && xc_has_cmd cmd; then
			_dv="$(cmd package dump "$_p" 2>/dev/null | grep -m1 -E 'versionName=' \
				| cut -d= -f2- | tr -d '\r' | awk '{print $1}')"
			[ -n "$_dv" ] && _vn="$_dv"
		fi
		if [ -z "$_vn" ] && ! xc_pkg_exists "$_p"; then
			continue
		fi
		printf '%s|%s|%s' "$_p" "${_vn:-未知}" "${_vc:-未知}"
		return 0
	done
	# 一个都没匹配到 -> 如实返回空，由调用方显示"未检测到"。
	# （这里原先是三段与相机版本无关的残留代码，引用了夜景下限函数的
	#   变量 $_tag，属误编辑留下的死代码，已删除。）
	return 1
}

# 判断包是否存在。
#
# 这里和 xcamctl 里的 xc_pkg_installed 曾经是同一功能的两份实现，
# 只差最后一条 `pm list packages` 兜底 —— 同一件事两种写法，
# 改一处忘一处是这类分裂的必然结局（本仓库已经在 _skipped/_nskip、
# 门禁文案上踩过两次）。现在两边逻辑一致，xcamctl 那份直接转调本函数。
xc_pkg_exists() {
	_p="$1"
	[ -n "$_p" ] || return 1
	if xc_has_cmd pm; then
		if pm path "$_p" >/dev/null 2>&1; then return 0; fi
	fi
	for _d in /data/app/*"$_p"* /data/app/*/*"$_p"* /system/app/*"$_p"* /system/priv-app/*"$_p"*; do
		if [ -e "$_d" ]; then return 0; fi
	done
	# 最后尝试 pm list packages：少数 ROM 上 pm path 不返回，
	# 但包确实装着（只有这一条能判出来）。
	if xc_has_cmd pm; then
		if pm list packages 2>/dev/null | grep -q "package:$_p\$"; then return 0; fi
	fi
	return 1
}

# 相机 HAL 库指纹（只取存在的前几个，避免在慢设备上耗时过久）
# 输出：逗号分隔的 <basename>:<sha前12位>
xc_cam_hal_sig() {
	_out=""
	_n=0
	# ⚠ 同时覆盖 lib 与 lib64：不同机型/不同代把相机 HAL 放在不同目录。
	#   实测依据（小米 MIX 2S / polaris 的 OS4.0.0.31 固件 vendor.img）：
	#     lib/   512 个文件，lib64/ 623 个文件，两个目录都存在，
	#     但 camera.qcom.so 只出现在 lib/ 下 —— 原本只查 lib64 会完全找不到。
	for _l in /vendor/lib64/hw/camera.qcom.so \
	          /vendor/lib/hw/camera.qcom.so \
	          /vendor/lib64/libcamxcore.so \
	          /vendor/lib/libcamxcore.so \
	          /odm/lib64/libcamxcore.so \
	          /odm/lib/libcamxcore.so \
	          /vendor/lib64/hw/camera.msm8998.so \
	          /vendor/lib/hw/camera.msm8998.so \
	          /vendor/lib64/libmtkcam3.so \
	          /vendor/lib/libmtkcam3.so \
	          /vendor/lib64/hw/camera.mt*.so \
	          /vendor/lib/hw/camera.mt*.so ; do
		[ -f "$_l" ] || continue
		[ -L "$_l" ] && continue
		_h="$(xc_sha256 "$_l")"
		[ -n "$_h" ] || continue
		_out="$_out$(basename "$_l"):$(printf '%s' "$_h" | cut -c1-12),"
		_n=$((_n + 1))
		[ "$_n" -ge 3 ] && break
	done
	printf '%s' "${_out%,}"
}

# 相机配置指纹（camxoverridesettings.txt 等；用于判断固件有没有换过调参）
xc_cam_conf_sig() {
	_out=""
	_n=0
	# ⚠ 后三个是实测挖出来的真实配置文件（MIX 2S 固件里确实存在）：
	#   morpho_lowlight4.0*.xml —— Morpho 低光算法配置，里面就有多帧合成帧数
	#   （<mergenumber>）与降噪强度（<y_nr_level>/<c_nr_level>），按机型×摄像头×ISO 分档。
	#   这是厂商真正控制"夜景噪点"的地方，比 camxoverridesettings.txt 更关键。
	for _f in /vendor/etc/camera/camxoverridesettings.txt \
	          /odm/etc/camera/camxoverridesettings.txt \
	          /vendor/etc/camera/camera_config.xml \
	          /odm/etc/camera/camera_config.xml \
	          /vendor/lib/camera/components/etc/morpho_lowlight4.0.xml \
	          /vendor/lib64/camera/components/etc/morpho_lowlight4.0.xml \
	          /vendor/lib/camera/components/etc/morpho_lowlight4.0_adrc_high.xml \
	          /vendor/lib64/camera/components/etc/morpho_lowlight4.0_adrc_high.xml ; do
		[ -f "$_f" ] || continue
		_h="$(xc_sha256 "$_f")"
		_out="$_out$(basename "$_f"):$(printf '%s' "$_h" | cut -c1-12),"
		_n=$((_n + 1))
		[ "$_n" -ge 3 ] && break
	done
	printf '%s' "${_out%,}"
}

# 尽力识别 sensor 型号。识别不出来是常态 —— 此时明确说"未知"，
# 而不是猜一个填上去（猜错会让你按错误的 sensor 去调参）。
xc_sensor_guess() {
	if [ -r /sys/class/camera/rear/rear_camtype ]; then
		cat /sys/class/camera/rear/rear_camtype 2>/dev/null | tr -d '\r\n'
		return 0
	fi
	if xc_has_cmd dumpsys; then
		_m="$(dumpsys media.camera 2>/dev/null | grep -m1 -oE '(IMX|imx|S5K|s5k|OV|ov)[0-9]{3,4}')"
		[ -n "$_m" ] && { printf '%s' "$_m"; return 0; }
	fi
	for _f in /vendor/etc/camera/camera_config.xml /odm/etc/camera/camera_config.xml; do
		[ -f "$_f" ] || continue
		_m="$(grep -m1 -oE '(IMX|imx|S5K|s5k|OV|ov)[0-9]{3,4}' "$_f" 2>/dev/null)"
		[ -n "$_m" ] && { printf '%s' "$_m"; return 0; }
	done
	# 4) 兜底：查模块自带的机型注册表
	#
	# 为什么必须有这一层：硬件探测（前面的 sysfs / dumpsys / camera_config.xml）
	# 在不少机型上都会失败 —— 实测 MIX 2S（polaris / Android 17 固件）三个都不中，
	# 于是报 unknown。而注册表里 polaris 明明写着 IMX363。
	#
	# 「识别不到」不是"不知道"，而是"这几种探测方式不适用于这台机器" ——
	# 明明有按机型记载的知识却不用，是浪费。
	_dev="$(xc_device_code 2>/dev/null)"
	if [ -n "$_dev" ]; then
		_m="$(xc_device_registry 2>/dev/null | awk -F'|' -v d="$_dev" '
			{
				n = split($1, a, ",")
				for (i = 1; i <= n; i++)
					if (a[i] == d) { print $6; exit }
			}' 2>/dev/null)"
		case "$_m" in
			""|unknown|Unknown) ;;
			*) printf '%s' "$_m"; return 0 ;;
		esac
	fi
	printf 'unknown'
}

# ---------------------------------------------------------------------------
# 手工指定的 sensor 型号
#
# 为什么需要：联发科机型不把 sensor 型号放在任何可读位置 ——
# dumpsys、camera_config.xml、sysfs、注册表四条路实测全空。
# 这时硬件规格只能按底尺寸反推，多颗同规格就列一堆候选。
# 让用户填一次，比反复解释"识别不出"有用。
#
# 空表等于什么都不改，所以对能自动识别的机型没有影响。
# ---------------------------------------------------------------------------
xc_sensor_manual_file() {
	printf '%s' "${MODDIR:-.}/config/sensor-manual.list"
}

# 读某个相机 id 手工填的型号。没有就输出空。
xc_sensor_manual() {
	_mid="$1"
	[ -n "$_mid" ] || return 0
	_mf="$(xc_sensor_manual_file)"
	[ -f "$_mf" ] || return 0
	awk -F'|' -v id="$_mid" '
		/^[[:space:]]*#/ { next }
		/^[[:space:]]*$/ { next }
		{
			k = $1; v = $2
			gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
			gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
			if (k == id && v != "") { print v; exit }
		}
	' "$_mf" 2>/dev/null
}

# 写入或覆盖一条。型号传空等于删除。
xc_sensor_manual_set() {
	_mid="$1"
	_mmodel="$2"
	[ -n "$_mid" ] || return 1
	_mf="$(xc_sensor_manual_file)"
	[ -f "$_mf" ] || return 1
	[ -w "$_mf" ] || return 1
	_tmp="${_mf}.tmp.$$"
	awk -F'|' -v id="$_mid" -v m="$_mmodel" '
		/^[[:space:]]*#/ { print; next }
		/^[[:space:]]*$/ { print; next }
		{
			k = $1
			gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
			if (k == id) {
				# 碰到同 id 的行就地替掉（只替第一条），多出来的丢掉
				if (m != "" && !wrote) { print id "|" m; wrote = 1 }
				next
			}
			print
		}
		END {
			if (m != "" && !wrote) print id "|" m
		}
	' "$_mf" > "$_tmp" 2>/dev/null || { rm -f "$_tmp"; return 1; }
	mv -f "$_tmp" "$_mf" 2>/dev/null || { rm -f "$_tmp"; return 1; }
	return 0
}

# 清掉某一条，或全部（传 all）。
xc_sensor_manual_clear() {
	_mid="$1"
	_mf="$(xc_sensor_manual_file)"
	[ -f "$_mf" ] || return 0
	[ -w "$_mf" ] || return 1
	_tmp="${_mf}.tmp.$$"
	awk -F'|' -v id="$_mid" '
		/^[[:space:]]*#/ { print; next }
		/^[[:space:]]*$/ { print; next }
		{
			k = $1
			gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
			if (id == "all") next
			if (k == id) next
			print
		}
	' "$_mf" > "$_tmp" 2>/dev/null || { rm -f "$_tmp"; return 1; }
	mv -f "$_tmp" "$_mf" 2>/dev/null || { rm -f "$_tmp"; return 1; }
	return 0
}

# 列出整张表（去掉注释和空行）。
xc_sensor_manual_list() {
	_mf="$(xc_sensor_manual_file)"
	[ -f "$_mf" ] || return 0
	awk -F'|' '
		/^[[:space:]]*#/ { next }
		/^[[:space:]]*$/ { next }
		{
			k = $1; v = $2; n = $3
			gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
			gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
			gsub(/^[[:space:]]+|[[:space:]]+$/, "", n)
			if (k == "" || v == "") next
			print k "|" v "|" n
		}
	' "$_mf" 2>/dev/null
}

# ---------------------------------------------------------------------------
# LOFIC 能力探测（Lateral Overflow Integration Capacitor）
#
# LOFIC 是 sensor 的物理结构：每个像素多一个电容存溢出电荷，
# 大幅提高满阱容量 → 高动态范围（不需要多帧合成就能保住高光）。
#
# ⚠ 它是硬件，软件不能给没有这个结构的 sensor 开启。
#   相机 App 里的 com.xiaomi.sessionparams.enableLofic 是会话参数
#   （不是系统属性），由 App 在创建拍照会话时传入 —— 模块写不进去。
#
# 所以模块能做的只有一件事：如实探测并报告，
# 免得对 LOFIC 机型说"进光量就这样"而造成误导。
# 返回: yes / maybe / no
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# Morpho 低光配置的运行时自动发现（这是让档位能通用的关键）
#
# 为什么需要它：原本的 night-multiframe 档位把三件事写死了 ——
#   路径  /vendor/lib/camera/components/etc/morpho_lowlight4.0.xml
#   标签  mergenumber / y_nr_level
#   数值  2 / 3
# 写死 = 只能用于实测过的那台机器。改成运行时发现后，
# 任何机型都能自己找到文件、自己认出标签、自己判断当前值。
# ---------------------------------------------------------------------------

# 找 Morpho 低光配置。搜索而不是写死单一路径。
xc_morpho_find() {
	for _d in /vendor/lib/camera/components/etc \
	          /vendor/lib64/camera/components/etc \
	          /odm/lib/camera/components/etc \
	          /odm/lib64/camera/components/etc \
	          /vendor/etc/camera /odm/etc/camera ; do
		[ -d "$_d" ] || continue
		for _f in "$_d"/morpho_lowlight*.xml ; do
			[ -f "$_f" ] && { printf '%s' "$_f"; return 0; }
		done
	done
	return 1
}

# 从设备自己的配置推导目标值 —— 这是最可靠的依据来源。
#
# 原理：厂商在本机的 morpho 配置里，已经为每个摄像头选好了值。
#   如果前摄 mergenumber=4，说明这台机器的 ISP 与热预算支持 4 帧
#   —— 这是设备自己给出的证据，比任何外部数字都可靠。
#
# 所以目标值 = 本机该标签在全部摄像头上的最大值：
#   主摄 1 < 前摄 4   -> 抬到 4（厂商已证明跑得动）
#   全部都是 1        -> 没有任何证据 -> 输出空（不动）
#   全部已经 2+       -> 配合"只抬高不降低"，本来就不会被动
#
# 这样就不需要"拿某台机器的数值当别的机型的默认" —— 目标是每台机器
# 自己算出来的。
xc_night_floor_self() {
	_tag="$1"
	_dev="$(xc_device_code 2>/dev/null)"
	[ -n "$_dev" ] || { printf ''; return 0; }
	_max=0
	for _f in $(xc_morpho_find_all 2>/dev/null) ; do
		[ -f "$_f" ] || continue
		_m="$(awk -v dev="$_dev" -v tag="$_tag" '
			BEGIN { inDev = 0; mx = 0 }
			/<device[ \t]+name="/ {
				if (match($0, /name="[^"]*"/))
					inDev = (substr($0, RSTART + 6, RLENGTH - 7) == dev)
				next
			}
			{
				if (inDev) {
					# ⚠ 扫描式而不是整行匹配。
					#   整行匹配要求"标签独占一行" —— 真实固件文件确实是这样，
					#   但那是观察到的现象，不是保证。换个 Morpho 版本、
					#   或厂商改了排版，整行匹配就会静默失配（表现为"标签找不到"）。
					#   扫描式对两种排版都成立。
					line = $0
					while (match(line, "<" tag ">[0-9]+</" tag ">")) {
						seg = substr(line, RSTART, RLENGTH)
						gsub(/[^0-9]/, "", seg)
						seg = seg + 0
						if (seg > mx) mx = seg
						line = substr(line, RSTART + RLENGTH)
					}
				}
			}
			END { print mx + 0 }
		' "$_f" 2>/dev/null)"
		case "$_m" in ''|*[!0-9]*) continue ;; esac
		[ "$_m" -gt "$_max" ] && _max="$_m"
	done
	# 只有 >= 2 才算"有证据"
	if [ "$_max" -lt 2 ]; then
		printf ''
		return 0
	fi
	# ⚠ 按标签分别设上限 —— 因为两者的"可跨摄像头程度"不同：
	#
	#   mergenumber：帧数是设备级能力（ISP 吞吐、热预算）。
	#       本机某颗摄像头能跑 4 帧，说明整机跑得动 4 帧 -> 可以跨摄像头推。
	#       上限取 4：再多会让曝光时间线性增长，手抖风险明显上升。
	#
	#   y_nr_level：降噪强度是 sensor 特性。
	#       前摄 sensor 更小、本身噪点更多，厂商才给它更高降噪。
	#       把前摄的 12 直接套到主摄，很可能过度涂抹、糊掉细节 ——
	#       这不是"更干净"，是"更假"。
	#       所以上限取 5：依据是厂商自己在 adrc_high_1.xml 里
	#       给主摄用过的值，属于厂商认可的范围内。
	case "$_tag" in
		mergenumber) [ "$_max" -gt 4 ] && _max=4 ;;
		y_nr_level)  [ "$_max" -gt 5 ] && _max=5 ;;
		*)           [ "$_max" -gt 5 ] && _max=5 ;;
	esac
	printf '%s' "$_max"
	return 0
}
# 查「夜景下限」—— 按机型 → 世代 → 全局 逐级回落。
#
# 这是"借鉴一台机器、推广到所有机器"的正确做法：
#   MIX 2S 的实测值写进表里成为它自己的条目，
#   别的机型落到各自世代或全局的保守值，
#   而不是共用一台机器的结论。
#
# 用法: xc_night_floor <标签名>   -> 输出数字，或空（表示该项不动）
xc_night_floor() {
	_tag="$1"
	_list="${MODDIR:-.}/config/night-floors.list"
	[ -f "$_list" ] || { printf ''; return 0; }
	_dev="$(xc_device_code 2>/dev/null)"
	_soc="$(xc_soc_series 2>/dev/null)"
	# 优先级：① 表里有明确条目（人工决定）→ 用表
	#           ② 否则从设备自己的配置推导
	#           ③ 再没有 → 不动
	# ⚠ 没有全局兜底 —— 不在表里的机型就是"不动"。
	#   早期版本这里是 "all:default"，等于拿一台机器的结论套所有机型，已移除。
	for _want in "code:$_dev" "soc:$_soc" ; do
		_how="${_want%%:*}"; _val="${_want#*:}"
		[ -n "$_val" ] || continue
		_r="$(awk -F'|' -v how="$_how" -v val="$_val" -v tag="$_tag" '
			$1 == how && $2 == val {
				if (tag == "mergenumber") { print $3; exit }
				if (tag == "y_nr_level")  { print $4; exit }
			}
			$1 == how && $2 == val && tag == "c_nr_level" { print $5; exit }
		' "$_list" 2>/dev/null)"
		# ⚠ 命中即定：一旦某一级有本机对应的行，就不再往下一级找。
		#   ""  = 这一级没有本机的行 -> 继续往下一级
		#   "-" = 本机这一级显式声明不动 -> 必须尊重，不能再去套全局默认
		#         （否则机型表里写的 "-" 会被 all|default 覆盖，等于没写）
		case "$_r" in
			"") continue ;;
			"-"|"0") printf ''; return 0 ;;
			[0-9]*) printf '%s' "$_r"; return 0 ;;
			*) continue ;;
		esac
	done
	# ② 表里没有 -> 从设备自己的配置推导（最可靠的依据来源）
	_self="$(xc_night_floor_self "$_tag" 2>/dev/null)"
	[ -n "$_self" ] && { printf '%s' "$_self"; return 0; }
	# ③ 设备自身也无证据 -> 不动
	printf ''
}
# 取本机在某标签上的依据说明（"实测" / "推断" / 空="本机无数据"）。
# 用于告诉用户"为什么模块动了 / 为什么没动" —— 不解释清楚，
# 用户会以为模块坏了。
xc_night_floor_reason() {
	_tag="$1"
	_list="${MODDIR:-.}/config/night-floors.list"
	[ -f "$_list" ] || { printf ''; return 0; }
	_dev="$(xc_device_code 2>/dev/null)"
	_soc="$(xc_soc_series 2>/dev/null)"
	for _want in "code:$_dev" "soc:$_soc" ; do
		_how="${_want%%:*}"; _val="${_want#*:}"
		[ -n "$_val" ] || continue
		_r="$(awk -F'|' -v how="$_how" -v val="$_val" '
			$1 == how && $2 == val { print $5; exit }
		' "$_list" 2>/dev/null)"
		[ -n "$_r" ] && { printf '%s' "$_r"; return 0; }
	done
	# ② 表里没有 -> 从设备自己的配置推导（最可靠的依据来源）
	_self="$(xc_night_floor_self "$_tag" 2>/dev/null)"
	[ -n "$_self" ] && { printf '%s' "$_self"; return 0; }
	# ③ 设备自身也无证据 -> 不动
	printf ''
}
# ---------------------------------------------------------------------------
# 列出 morpho 配置里每颗摄像头的 id、ISO 范围、当前合成帧数范围
#
# 为什么要它：morpho 的 camera id 与 dumpsys 的 camera id 可能不是同一套编号
#   （实例：morpho 只有 id 0/1，dumpsys 报 4 后摄 + 1 前摄）。按角色解析出的
#   id 若不在 morpho 里，补丁会打到不存在的段上 —— 静默无效。
#   所以先让用户看到真实可用的 id。
#
# 输出（| 分隔）：camera_id|ISO最小值|ISO最大值|mergenumber最小值|mergenumber最大值
# ---------------------------------------------------------------------------
xc_morpho_cam_summary() {
	_dev="$(xc_device_code 2>/dev/null)"
	[ -n "$_dev" ] || return 1
	for _f in $(xc_morpho_find_all 2>/dev/null) ; do
		awk -v dev="$_dev" '
			BEGIN { inDev = 0; cam = "" }
			/<device[ \t]+name="/ {
				if (match($0, /name="[^"]*"/))
					inDev = (substr($0, RSTART + 6, RLENGTH - 7) == dev)
				next
			}
			# ⚠ 这三条规则都没有 next —— 因为 XML 可能把多个标签放在同一行
			#   （实测：紧凑排版下 <camera><iso><mergenumber> 会在一行里）。
			#   加了 next 的话，同一行后面的标签会被跳过，表现为"读到 ISO 但读不到帧数"。
			inDev && /<camera[ \t]+id="[0-9]+"/ {
				if (match($0, /id="[0-9]+"/)) {
					if (cam != "") printf "%s|%s|%s|%s|%s\n", cam, imin, imax, mmin, mmax
					cam = substr($0, RSTART + 4, RLENGTH - 5)
					imin = 999999; imax = 0; mmin = 999999; mmax = 0
					rest = substr($0, RSTART + RLENGTH)
					$0 = rest
				}
			}
			inDev && /<iso[ \t]+value="[0-9]+"/ {
				if (match($0, /value="[0-9]+"/)) {
					v = substr($0, RSTART + 7, RLENGTH - 8) + 0
					if (v < imin) imin = v
					if (v > imax) imax = v
				}
			}
			inDev && /<mergenumber>[0-9]+<\/mergenumber>/ {
				if (match($0, /<mergenumber>[0-9]+/)) {
					v = substr($0, RSTART + 13, RLENGTH - 13) + 0
					if (v < mmin) mmin = v
					if (v > mmax) mmax = v
				}
			}
			END { if (cam != "") printf "%s|%s|%s|%s|%s\n", cam, imin, imax, mmin, mmax }
		' "$_f" 2>/dev/null
	done | sort -u
}
# ---------------------------------------------------------------------------
# 摄像头 ID -> 角色 映射（主摄 / 超广角 / 长焦 / 前置）
#
# 为什么要它：morpho 按 <camera id="N"> 分档，但 N 只是数字。
#   用户说"只调主摄"时，得知道 N 是几。
#
# 判据，按可靠度：
#   ① 物理指纹去重：(facing, 光圈, 焦距, sensor 尺寸, 像素阵列) 全同 = 同一颗。
#      设备常把一颗摄像头暴露成多个逻辑 ID（多摄分组），不去重会误判角色。
#   ② 主摄 = 后摄里 sensor 面积最大的那颗；面积读不到才退回光圈最快。
#      不依赖"有几颗摄像头"，也不依赖 id 顺序。
#   ③ 焦距明显短于主摄 -> 超广角；明显长于主摄 -> 长焦。
# 前摄按 facing 直接判。
#
# 输出（| 分隔）：camera_id|角色|焦距|光圈
# 焦距或光圈读不到时标"未知"，不猜。
# ---------------------------------------------------------------------------
xc_cam_role_map() {
	_cams="$(xc_camera_list 2>/dev/null)"
	[ -n "$_cams" ] || return 1
	# 先按物理指纹去重，再判角色（真机实测教训见上方注释）
	printf '%s\n' "$_cams" | awk -F'|' '
		function num(x) { return x + 0 }
		# ⚠ 指纹必须完整：曾经漏掉焦距，于是
		#     "光圈同为 f/2.4 的超广角(1.85mm) 与长焦(7.0mm)"
		#   指纹相同 -> 被误并成一颗 -> 长焦整个消失。
		#   去重只有在"各项规格全同"时才安全，所以这里逐项列全。
		#   注意：像素阵列/尺寸在某些机型上读不到（为空），
		#   此时仍要求其它项全同才合并 —— 宁可少合并，不可错合并。
		function sig(i) {
			return tolower(_f[i]) "|" _a[i] "|" _fl[i] "|" _p[i] "|" _x[i]
		}
		# sensor 面积（宽 × 高）。读不到返回 0。
		# 像素阵列的乘积 = 分辨率。用来区分微距（1~2MP）与超广角（8MP+）。
		function res(i,   arr, k) {
			if (dx[i] == "") return 0
			k = split(dx[i], arr, " ")
			if (k >= 2) return (arr[1] + 0) * (arr[2] + 0)
			return 0
		}
		function area(p,   arr, k) {
			k = split(p, arr, " ")
			if (k >= 2 && arr[1] + 0 > 0 && arr[2] + 0 > 0) return arr[1] * arr[2]
			return 0
		}
		{
			n++
			_id[n] = $1; _f[n] = tolower($2); _a[n] = $3; _fl[n] = num($4)
			_p[n] = $5; _x[n] = $6
		}
		END {
			# ---- ① 物理指纹去重：同一颗摄像头的多个逻辑 ID 只留一个 ----
			for (i = 1; i <= n; i++) {
				if (seen[sig(i)]) continue
				seen[sig(i)] = 1
				nd++
				did[nd] = _id[i]; df[nd] = _f[i]; da[nd] = _a[i]; dfl[nd] = _fl[i]
				dp[nd] = _p[i]; dx[nd] = _x[i]
			}
			# ---- ② 主摄判定 ----
			# 以 sensor 面积最大为准，面积读不到才退回"光圈最快"。
			#
			# 为什么面积优先：厂商一定把最大的底放在主摄上，这是产品定义决定的。
			# 光圈则不然 —— 副摄也可能给大光圈。
			# 真机实测（xaga / Note 11T Pro，MTK）：
			#   id 0  f/1.89  5.43mm  7.40×5.60mm  ← 面积 41.4，正是 108MP 主摄规格
			#   id 4  f/1.79  4.71mm  6.40×4.80mm  ← 面积 30.7，光圈反而更快
			# 旧规则（只看光圈）选了 id 4，把真正的主摄判成了副摄。
			mi = 0; best = 0
			for (i = 1; i <= nd; i++) {
				if (df[i] != "back") continue
				a = area(dp[i])
				if (a > best) { best = a; mi = i }
			}
			if (mi == 0) {
				for (i = 1; i <= nd; i++) {
					if (df[i] != "back") continue
					if (da[i] == "" || da[i] + 0 <= 0) continue
					if (mi == 0 || da[i] + 0 < da[mi] + 0) mi = i
				}
			}
			mainfl = (mi > 0) ? dfl[mi] : 0
			for (i = 1; i <= nd; i++) {
				# 外接 USB 摄像头不属于本机摄像头，不参与角色判定与计数
				if (df[i] == "external") continue
				if (df[i] == "front") {
					printf "%s|前置|%s|%s\n", did[i], dfl[i], da[i]
					continue
				}
				if (df[i] != "back") continue
				if (dfl[i] <= 0) {
					printf "%s|未知（焦距不可读）|?|%s\n", did[i], da[i]
					continue
				}
				if (mainfl <= 0) {
					printf "%s|未知（光圈不可读，无法定主摄）|%s|%s\n", did[i], dfl[i], da[i]
					continue
				}
				if (dfl[i] == mainfl && da[i] == da[mi]) {
					printf "%s|主摄|%s|%s\n", did[i], dfl[i], da[i]
				} else if (dfl[i] < mainfl * 0.7) {
					# 短焦 + 极低分辨率 = 微距/辅助，不是超广角。
					# 实测（xaga）：id 2 是 1600×1200 = 1.9MP，被判成超广角；
					# 而真正的超广角是 id 3（3264×2448 = 8MP）。
					# 判据用分辨率而不是焦距：两者焦距都远短于主摄，
					# 只有分辨率能把"微距"和"超广角"分开。
					if (res(i) > 0 && res(i) < 3000000)
						printf "%s|微距（辅助）|%s|%s\n", did[i], dfl[i], da[i]
					else
						printf "%s|超广角|%s|%s\n", did[i], dfl[i], da[i]
				} else if (dfl[i] > mainfl * 1.15) {
					printf "%s|长焦|%s|%s\n", did[i], dfl[i], da[i]
				} else {
					printf "%s|副摄（与主摄同焦段）|%s|%s\n", did[i], dfl[i], da[i]
				}
			}
		}'
}

# 角色名 -> camera id（取第一个匹配）
xc_cam_id_of_role() {
	_want="$1"
	xc_cam_role_map 2>/dev/null | awk -F'|' -v w="$_want" '
		{ r = $2
		  if (r == w) { print $1; exit }
		  # 支持"长焦"匹配"长焦1"/"长焦2"
		  if (w == "长焦" && r ~ /^长焦/) { print $1; exit } }'
}

# 列出 morpho 配置里实际存在的 camera id（用于校验目标是否有效）
xc_morpho_cam_ids() {
	_dev="$(xc_device_code 2>/dev/null)"
	[ -n "$_dev" ] || return 1
	for _f in $(xc_morpho_find_all 2>/dev/null) ; do
		awk -v dev="$_dev" '
			/<device[ \t]+name="/ {
				if (match($0, /name="[^"]*"/))
					inDev = (substr($0, RSTART + 6, RLENGTH - 7) == dev)
				next
			}
			inDev {
				if (match($0, /<camera[ \t]+id="[0-9]+"/))
					print substr($0, RSTART + 12, RLENGTH - 13)
			}' "$_f" 2>/dev/null
	done | sort -u
}
xc_sensor_lookup() {
	# 输出整行（型号|规格|角色），查不到则输出空
	_f="${MODDIR:-.}/config/sensors.list"
	[ -f "$_f" ] || return 1
	awk -F'|' -v m="$1" '
		/^[[:space:]]*#/ { next }
		NF < 2 { next }
		tolower($1) == tolower(m) { print; exit }
	' "$_f" 2>/dev/null
}

# sensor 型号 -> 规格说明（查不到输出空）
xc_sensor_desc() {
	[ -n "$1" ] || { printf ''; return 0; }
	_r="$(xc_sensor_lookup "$1")"
	[ -n "$_r" ] || { printf ''; return 0; }
	printf '%s' "$_r" | cut -d'|' -f2
}

# sensor 型号 -> 典型角色（查不到输出"未知"）
xc_sensor_role() {
	_r="$(xc_sensor_lookup "$1")"
	[ -n "$_r" ] || { printf '未知'; return 0; }
	printf '%s' "$_r" | cut -d'|' -f3
}
# 列出全部同族 morpho 配置文件（不只 4.0，也不只主文件）。
#
# 为什么需要：不同机型/不同 Morpho 版本的文件名不一样 ——
# 实测 MIX 2S 上是 morpho_lowlight4.0.xml（外加 adrc_high 两份），
# 别的机型可能是 5.0、或别的命名。把文件名写死 = 只对一台机器有效。
# 所以这里用通配符发现，而不是假设。
# 输出：一行一个完整路径。
xc_morpho_find_all() {
	for _d in /vendor/lib/camera/components/etc \
	          /vendor/lib64/camera/components/etc \
	          /odm/lib/camera/components/etc \
	          /odm/lib64/camera/components/etc \
	          /vendor/etc/camera /odm/etc/camera ; do
		[ -d "$_d" ] || continue
		for _f in "$_d"/morpho_lowlight*.xml ; do
			[ -f "$_f" ] && printf '%s\n' "$_f"
		done
	done
}
# 发现本机型段里有哪些可调标签，以及当前值域。
# 输出（=分隔）：标签=最小值=最大值=出现次数
#
# 标签候选是"探测"出来的，不是假设的：不同 Morpho 版本命名可能不同，
# 找不到的标签直接不出现在输出里。
xc_morpho_tags() {
	_f="$1"
	_dev="$(xc_device_code 2>/dev/null)"
	[ -n "$_dev" ] || _dev="__none__"
	[ -f "$_f" ] || return 1
	for _t in mergenumber y_nr_level c_nr_level y_nr_times c_nr_times sharpness; do
		awk -v dev="$_dev" -v tag="$_t" '
			BEGIN { inDev = 0; n = 0; mn = 999999; mx = -1 }
			/<device[ \t]+name="/ {
				if (match($0, /name="[^"]*"/))
					inDev = (substr($0, RSTART + 6, RLENGTH - 7) == dev)
				next
			}
			{
				if (inDev) {
					pat = "^[ \t]*<" tag ">[0-9]+</" tag ">[ \t\r]*$"
					if ($0 ~ pat) {
						v = $0; gsub(/[^0-9]/, "", v)
						v = v + 0
						if (v < mn) mn = v
						if (v > mx) mx = v
						n++
					}
				}
			}
			END { if (n > 0) printf "%d=%d=%d=%d\n", mn, mx, n, 0 }
		' "$_f" 2>/dev/null | while IFS= read -r _r; do
			[ -n "$_r" ] && printf '%s=%s\n' "$_t" "$_r"
		done
	done
}


# ---------------------------------------------------------------------------
# 全摄像头参数探测
#
# 为什么要做：原来只报主摄 sensor —— 但一台手机有 4~5 个摄像头，
# 规格、光圈、sensor 尺寸全都不一样，"进光量"这个结论对不同摄像头
# 完全不同（比如主摄 f/1.75 + 1/2.55"，而微距可能是 f/2.4 + 1/5"）。
# 只报主摄会给出误导性的结论。
#
# 数据来源（按可靠性排序）：
#   1. `dumpsys media.camera` —— Camera2 的 standard 接口，所有机型通用，
#      能拿到光圈 / 焦距 / sensor 物理尺寸 / ISO 范围 / 硬件等级。
#      这是最权威的一层，因为它就是相机 App 实际看到的参数。
#   2. 厂商 tuning 表文件名 —— 每颗 sensor 独立标定，所以厂商必为
#      每颗 sensor 各留一个表，表名直接暴露 sensor 型号。很可靠。
#   3. 模块自带的机型注册表 —— 按机型记载的知识（兜底）。
#
# ⚠ dumpsys 的字段名在不同 Android 版本上略有差异，所以这里用宽松匹配
#   （忽略大小写与前后空白），并且解析不到时原样打印匹配到的行 ——
#   宁可显示原始数据，也不要因为格式差异而谎报"没有"。
# ---------------------------------------------------------------------------

# 输出（|分隔）：id|位置|光圈|焦距|sensor尺寸|像素阵列|ISO范围|硬件等级
#
# ⚠ 重要（真机实测 2026-10-03，MIX 2S）：
#   `dumpsys media.camera` 的摄像头信息是惰性的 —— 相机 provider 按需启动，
#   开机后如果没人开过相机，dumpsys 会报 `Number of camera devices: 0`，
#   于是这里解析出空。实测那一瞬间正好发生：
#       18:07:31 CS_HAL_PROVIDER_DEAD
#       18:07:32 : REMOVE device 0..4
#   而同一份 dumpsys 的其它段落照样有内容（events log / vendor tags），
#   所以"命令成功但没摄像头"这种情况不会报错，只会静默返回空。
#
#   后果：xc_cam_role_map / xc_cam_id_of_role 全空 -> night-multiframe 档位里
#   写"主摄"的条目会因为解析不出 camera id 而全部跳过，用户看到"生效 0 项"
#   却不知道为什么。
#
#   所以这里做三件事：
#     ① 探测设备数，为 0 就尝试把 provider 拉起来，等一会再取一次
#     ② 成功时把结果缓存到 run/lastcams（角色不会天天变）
#     ③ 仍然拿不到就回退到缓存，并在 stderr 说明"这是缓存值"
#
#   为什么加缓存（实测两次刷包都撞上这个问题）：
#     KernelSU 每次装模块都会重启，而模块自检是开机后立刻跑的 ——
#     那一刻相机 App 从没被打开过，provider 必然处于停止状态。
#     也就是说"刷机后自检"这条路，每次都必然拿不到摄像头数据。
#     缓存让第二次以后都有值可回退（第一次仍然拿不到，属正常）。
xc_camera_list() {
	xc_has_cmd dumpsys || return 1
	_cf="${MODDIR:-.}/run/lastcams"
	_dump="$(dumpsys media.camera 2>/dev/null)"
	# 设备数为 0 时尝试唤醒后再取一次（provider 惰性启动）
	if printf '%s' "$_dump" | grep -qE '^[[:space:]]*Number of camera devices:[[:space:]]*0[[:space:]]*$'; then
		# 尝试拉起 provider：不同版本命令不同，逐个试，失败无害
		if xc_has_cmd cmd; then
			cmd media.camera 2>/dev/null >/dev/null
		fi
		if xc_has_cmd service; then
			service check media.camera 2>/dev/null >/dev/null
		fi
		sleep 1 2>/dev/null
		_dump="$(dumpsys media.camera 2>/dev/null)"
	fi
	_out="$(printf '%s\n' "$_dump" | awk '
		# 数值格式化：dumpsys 给的是 float32 原始值，直接打印会得到
		# 1.88999999 / 5.42999983 这种 —— 看着像坏了。
		# 统一round到 2 位小数，在解析层做，所有消费者
		# （xcamctl cams / xcam-night / 角色映射）一起受益。
		function r2(x) {
			if (x == "") return ""
			return sprintf("%.2f", x + 0)
		}
		# "7.40000010 5.59999990" -> "7.40 5.60"（保留两个数，不合并）
		function r2pair(s,   a, k) {
			if (s == "") return ""
			k = split(s, a, " ")
			if (k >= 2) return sprintf("%.2f %.2f", a[1] + 0, a[2] + 0)
			return r2(a[1])
		}
		function flush() {
			if (!active) return
			printf "%s|%s|%s|%s|%s|%s|%s|%s\n", id, face, r2(ap), r2(fl), r2pair(psz), px, iso, lvl
		}
		# 显式 ID（一般出现在每个摄像头块里、Facing 之前）
		/^[ \t]*Camera[ \t]+ID[ \t]*:/ {
			v = $0; sub(/.*:[ \t]*/, "", v); pend = v
			next
		}
		# ------------------------------------------------------------------
		# 用 Facing 作为摄像头分界，不依赖分节标题
		#
		# 为什么改成这样：原实现要求标题写成
		#     `Camera N information:` / `Device N information:`
		# 但实测设备上这个格式不匹配，解析结果全空 —— 表现为
		# "光圈/焦距栏一直是空的"，且不报错。dumpsys 的排版跨 Android
		# 版本变化很大，认标题就是脆的。
		#
		# 而 `Facing:` 每个摄像头块必有，拿它当分界就与标题格式无关；
		# Camera ID 能读到就用读到的，读不到按出现顺序编号（0,1,2…）。
		# ------------------------------------------------------------------
		/^[ \t]*Facing[ \t]*:/ {
			flush()
			n++
			if (pend != "") { id = pend; pend = "" } else { id = n - 1 }
			v = $0; sub(/.*:[ \t]*/, "", v); face = v
			ap=""; fl=""; psz=""; px=""; iso=""; lvl=""
			active = 1
			next
		}
		# ---- 取值（两种排版都支持）--------------------------------------
		# 跨 Android 版本实测到两种排版：
		#
		#  (a)「值在字段名下一行」—— Android 10（实测 MIX 2S）:
		#        android.lens.info.availableApertures (90000): float[1]
		#        [1.8]
		#      注意字段名那行里的 `float[1]` 是类型不是值。
		#  (b)「字段名: [值] 同行」—— 部分旧版/厂商 ROM:
		#        Available apertures: [1.8]
		#
		# 原实现只认 (b) 且字段名写成 `Available apertures`，
		# 而实测设备是 (a) 且字段名是 `android.lens...` → 从来没匹配过，
		# 表现为「光圈/焦距栏一直是空的」且不报错。两种排版都试。
		#
		# ⚠ 用 `want` 而不是复用 Camera ID 用的 `pend`：
		#   同名变量互相踩且不报错，本仓库已经因此出现过大坑（见 STATE）。
		#
		# ⚠ 不能对字段名行做 `.*\[` 取方括号 —— 没有方括号的字段名本来是好的，
		#   那样会被整行吃掉、取到空值。所以只有值行才去方括号。

		# (b) 同行排版：`Available apertures: [1.75]`
		#
		# ⚠ 判据是「冒号紧跟方括号」，不是「行里含方括号」。
		#   本仓库曾出现这个坑：Android 10 的字段名行写成
		#       android.lens.info.availableApertures (90000): float[1]
		#   行里也有方括号，但那是类型 float[1]，不是值。
		#   用「含 [」当判据会把类型当值取走 → 光圈显示成 "1"。
		/^[ \t]*(Available|android\.)/ && /:[ \t]*\[/ {
			v = $0
			sub(/^[^:]*:[ \t]*\[/, "", v); sub(/\].*$/, "", v)
			# ⚠ 字段名匹配要忽略大小写：实测旧排版写的是小写
			#   `Available apertures: [...]`（不是 `Apertures`），
			#   只匹配大写会静默漏掉光圈，且不报错。
			_l = tolower($0)
			if      (_l ~ /apertures/)                            ap  = v
			else if (_l ~ /focal ?lengths/)                       fl  = v
			else if (_l ~ /physical ?size/)                       psz = v
			else if (_l ~ /pixel ?array ?size/)                   px  = v
			else if (_l ~ /sensitivity ?range/)                   iso = v
			want = ""
			next
		}
		# 字段名行 → 记住「下一个方括号行」属于哪个字段
		#
		# ⚠ 这条必须在上面那条之后 —— 本仓库已因「同一条记录被多条规则
		#   重复处理、顺序一变结果全错」出错（变量名冲突那次）。
		/^[ \t]*(Available apertures[ \t]*:|android\.lens\.info\.availableApertures)/        { want = "ap";  next }
		/^[ \t]*(Available focal lengths[ \t]*:|android\.lens\.info\.availableFocalLengths)/ { want = "fl";  next }
		/^[ \t]*(Physical size[ \t]*:|android\.sensor\.info\.physicalSize)/                  { want = "psz"; next }
		/^[ \t]*(Pixel array size[ \t]*:|android\.sensor\.info\.pixelArraySize)/             { want = "px";  next }
		/^[ \t]*(Sensitivity range[ \t]*:|android\.sensor\.info\.sensitivityRange)/          { want = "iso"; next }
		# (a) 值行：只在刚出现过字段名时才取值，否则会误吃别的方括号行
		want != "" && /^[ \t]*\[/ {
			v = $0
			sub(/^[ \t]*\[/, "", v); sub(/\].*$/, "", v)
			if      (want == "ap")  ap  = v
			else if (want == "fl")  fl  = v
			else if (want == "psz") psz = v
			else if (want == "px")  px  = v
			else if (want == "iso") iso = v
			want = ""
			next
		}
		# 新摄像头块开始 → 清掉挂起状态，避免跨块错配
		/^[ \t]*Facing[ \t]*:/ { want = ""; wantface = 0 }
		# 外接设备（USB 摄像头）靠 android.lens.facing 判定最可靠：
		# 它的 Facing 行写的是 Front，只有这条写 EXTERNAL。
		# 实测 REDMI K100 Pro Max：id 7/8 的 metadata 只有 42 项（正常 420+），
		# 不排掉就会被算成两颗前置，摄像头数量报多。
		/^[ \t]*android\.lens\.facing[ \t]*\(/ { wantface = 1; next }
		wantface && /^[ \t]*\[[ \t]*EXTERNAL[ \t]*\]/ {
			face = "external"
			wantface = 0
			next
		}
		wantface && /^[ \t]*\[/ { wantface = 0 }
		/^[ \t]*(Hardware level|Info supported hardware level)[ \t]*:/ {
			v = $0; sub(/.*:[ \t]*/, "", v); if (lvl == "") lvl = v; next
		}
		# android.info.supportedHardwareLevel 是数值枚举，值在下一行：
		#     android.info.supportedHardwareLevel (150000): byte[1]
		#       [3 ]
		# 实测设备用这个格式（不是 "Hardware level: LIMITED" 文本），
		# 所以之前那一栏全是 "?"。数值映射按 Android 官方定义。
		# 值有两种形态，两种都要认：
		#     [3 ]     数字枚举（较新 dump 常见）
		#     [FULL ]  文本枚举（较新 dump 也常见）
		# 只处理数字的话，遇到文本会匹配不上，而 wantlvl 标记还挂着 ——
		# 于是后面某条无关的数值行会被当成硬件等级吃掉，
		# 表现为整机硬件等级全错（实测 MIX 2S 五颗全报 LEGACY，实际是 FULL）。
		/^[ \t]*android\.info\.supportedHardwareLevel[ \t]*\(/ {
			wantlvl = 1
			next
		}
		wantlvl && /^[ \t]*\[[ \t]*[A-Za-z0-9_]+[ \t]*\]/ {
			v = $0; sub(/^[ \t]*\[[ \t]*/, "", v); sub(/[ \t]*\].*$/, "", v)
			name = ""
			if (v == "0" || v == "LIMITED") name = "LIMITED"
			else if (v == "1" || v == "FULL") name = "FULL"
			else if (v == "2" || v == "LEGACY") name = "LEGACY"
			else if (v == "3" || v == "LEVEL_3") name = "LEVEL_3"
			else if (v == "4" || v == "EXTERNAL") name = "EXTERNAL"
			else name = "级别 " v
			if (lvl == "") lvl = name
			# 外接设备（USB 摄像头）的 Facing 会写成 Front，但它不是本机的前置。
			# 实测 REDMI K100 Pro Max：id 7/8 是 Facing: Front + EXTERNAL，
			# 不标出来就会被算成两颗前置，把摄像头数量报多。
			if (name == "EXTERNAL") face = "external"
			wantlvl = 0
			next
		}
		# 标记挂着但下一行不是值（空行/别的字段）→ 撤销标记，别让它
		# 一直挂到后面某条无关的数值行上
		wantlvl && !/^[ \t]*\[/ {
			wantlvl = 0
		}
		END { flush() }
	')"

	# 拿到了 -> 更新缓存（只写模块自己的 run/，不碰系统）
	if [ -n "$_out" ]; then
		_d="$(dirname "$_cf" 2>/dev/null)"
		[ -d "$_d" ] || mkdir -p "$_d" 2>/dev/null
		printf '%s\n' "$_out" > "$_cf" 2>/dev/null
		printf '%s\n' "$_out"
		return 0
	fi

	# 没拿到 -> 回退缓存，但必须让用户知道这是旧值
	if [ -f "$_cf" ] && [ -s "$_cf" ]; then
		printf '%s\n' 'xc_camera_list: 本次读不到摄像头（provider 未运行），以下为上次成功读到的缓存值，仅供参考' >&2
		cat "$_cf" 2>/dev/null
		return 0
	fi
	# 连缓存都没有 -> 如实说明怎么才能拿到
	printf '%s\n' 'xc_camera_list: 本机此刻没有摄像头设备（dumpsys 报 0 颗），且无缓存可用' >&2
	printf '%s\n' '  原因：相机 provider 按需启动，开机后没开过相机时它是停的' >&2
	printf '%s\n' '  解决：先打开一次相机 App（随便拍一张），再重试本命令' >&2
	return 1
}

# 把光圈值翻成"进光量"的人话（f 值越小，光圈越大，进光越多）
xc_aperture_note() {
	case "$1" in
		""|*[!0-9.]*) printf '' ;; 
	esac
	_a="$1"
	case "$_a" in
		1.[0-5]*) printf '（大光圈，进光充足）' ;;
		1.[6-9]*|1.*) printf '（主流大光圈）' ;;
		2.[0-3]*) printf '（中等光圈）' ;;
		*) printf '（较小光圈，靠延长曝光或多帧补）' ;;
	esac
}

# 位置翻中文
xc_facing_note() {
	case "$(printf '%s' "$1" | tr 'A-Z' 'a-z')" in
		back)  printf '后摄' ;;
		front) printf '前摄' ;;
		external) printf '外接' ;;
		*) printf '%s' "${1:-未知}" ;;
	esac
}

# 从厂商 tuning 表文件名反推 sensor（每颗 sensor 一个表，很可靠）
xc_tuning_sensors() {
	_out=""
	for _d in /vendor/lib/camera /vendor/lib64/camera /odm/lib/camera /odm/lib64/camera \
	          /vendor/lib/hw /vendor/lib64/hw ; do
		[ -d "$_d" ] || continue
		for _f in "$_d"/com.qti.tuned.*.bin "$_d"/*_tuning.so "$_d"/*_IdxMgr.so ; do
			[ -f "$_f" ] || continue
			_b="$(basename "$_f")"
			case "$_b" in
				com.qti.tuned.*) _s="${_b#com.qti.tuned.}"; _s="${_s%.bin}" ;;
				*) _s="${_b%%_mipi_raw*}" ;;
			esac
			case "$_out" in *"$_s"*) ;; *) _out="$_out $_s" ;; esac
		done
	done
	printf '%s' "${_out# }"
}

# ---------------------------------------------------------------------------
# 已知支持 LOFIC 的机型清单
#
# 来源：用户提供的实测清单（2026-10）。
#   LOFIC 机型：小米17 Pro / 小米17 Pro Max / 小米17 Ultra / 小米18 Pro Max
#
# ⚠ 基础版小米17（pudding/nezha）不在这份清单里 —— 不要误标。
#   同一代里只有 Pro 以上才带 LOFIC，这正是需要按机型逐条记的原因。
#
# 格式：匹配方式|匹配值|机型名
#   code = 匹配 ro.product.device（最可靠）
#   name = 匹配 ro.product.model / ro.product.marketname（大小写不敏感）
#
# 为什么单独一张表、不写进注册表：
#   注册表字段是「代号|名称|平台|世代|定位|sensor|备注」，加字段要同时改
#   shell 版、Rust 版和两份一致性测试。而 17 Ultra 与 18 Pro Max 的
#   代号尚无可靠来源 —— 不编造，只能按机型名匹配，硬塞进注册表反而别扭。
#   等拿到可靠代号，再把对应行从 name| 改成 code| 即可。
xc_lofic_devices() {
	# ⚠ 这里刻意用 = 分隔而不是 |：
	#   注册表一致性测试会扫描 xcam_common.sh 里所有「行首小写 + 含 | +
	#   首字段无空格」的行并当成机型代号。用 | 的话，本表的 code/name
	#   会被误读成两个机型代号，导致测试报"Rust 缺失代号 code, name"。
	#   用 = 分隔就与注册表格式彻底区分开。
	cat <<'EOF'
code=pandora=Xiaomi 17 Pro
code=popsicle=Xiaomi 17 Pro Max
name=17 Ultra=Xiaomi 17 Ultra
name=18 Pro Max=Xiaomi 18 Pro Max
EOF
}

xc_lofic_probe() {
	# 0) 先查已知机型表 —— 这是最可靠的一层（按机型记载的知识，不是猜的）
	_dev="$(getprop ro.product.device 2>/dev/null)"
	_mdl="$(getprop ro.product.model 2>/dev/null) $(getprop ro.product.marketname 2>/dev/null | tr 'A-Z' 'a-z')"
	_mdl="$(printf '%s' "$_mdl" | tr 'A-Z' 'a-z')"
	while IFS='=' read -r _how _val _nm; do
		[ -n "$_how" ] || continue
		case "$_how" in
			code)
				[ "$_dev" = "$_val" ] && { printf 'yes'; return 0; }
				;;
			name)
				_lv="$(printf '%s' "$_val" | tr 'A-Z' 'a-z')"
				case "$_mdl" in
					*"$_lv"*) printf 'yes'; return 0 ;;
				esac
				;;
			*) continue ;;
		esac
	done <<XCEOF
$(xc_lofic_devices)
XCEOF
	# 1) 厂商相机配置 / HAL 库里有没有 lofic 字样（最直接）
	for _d in /vendor/etc/camera /odm/etc/camera \
	          /vendor/lib/camera/components/etc /vendor/lib64/camera/components/etc ; do
		[ -d "$_d" ] || continue
		if grep -rli "lofic" "$_d" 2>/dev/null | head -n1 | grep -q . ; then
			printf 'yes'; return 0
		fi
	done
	# 2) HAL 库里搜（新平台会把能力位编译进 HAL）
	for _l in /vendor/lib64/hw/camera.qcom.so /vendor/lib/hw/camera.qcom.so \
	          /vendor/lib64/libcamxcore.so /vendor/lib/libcamxcore.so \
	          /vendor/lib64/hw/com.qti.chi.override.so /vendor/lib/hw/com.qti.chi.override.so ; do
		[ -f "$_l" ] || continue
		if grep -qai "lofic" "$_l" 2>/dev/null ; then
			printf 'yes'; return 0
		fi
	done
	# 3) sensor 型号兜底（已知量产的 LOFIC sensor，可能不全）
	_s="$(xc_sensor_guess 2>/dev/null)"
	case "$_s" in
		*OV50K*|*ov50k*|*OV50X*|*ov50x*|*OV50M*|*ov50m*)
			printf 'maybe'; return 0 ;;
	esac
	printf 'no'
}

# 把探测结果翻成人话
xc_lofic_describe() {
	case "$1" in
		yes)
			printf '本机支持 LOFIC（厂商配置或 HAL 里有该能力）'
			;;
		maybe)
			printf 'sensor 型号属于已知 LOFIC 系列，但配置里没找到明确开关'
			;;
		*)
			printf '未发现 LOFIC 能力（这台机器高光靠多帧/HDR 合成）'
			;;
	esac
}

# 相机相关库的文件名模式（glob，供 xcam-libs / xcam-scan 共用）。
# 放在公共库的原因：这份清单曾经在 xcam-libs 与 xcam-scan 各写一份，
# 结果两边悄悄漂移 —— xcam-libs 多了 libAlgo* / libdepth*，xcam-scan 少了，
# 于是同一个问题（这台机器有哪些相机库）两个工具给出不同答案。
# 以后加模式只改这里。
xc_cam_lib_patterns() {
	cat <<'EOF'
camera.*
libcamx*
libchi*
libmtkcam*
libmmcamera*
libQCamera*
libsnpe*
libarcsoft*
libais*
libimage*
libtuning*
libengine*
libAlgo*
libdepth*
EOF
}

# 相机核心库指纹（HAL / CamX core / 相机服务）。
# 这是判断"相机实现换过没有"最直接的证据：厂商有时只更新 App，
# 有时连 HAL 一起换 —— 后者会让底层可用键整批变化，影响更大。
xc_cam_lib_sig() {
	_out=""
	_n=0
	# 注意：camera.provider* 在部分机型上是目录（hw/ 下的软链或容器），
	#       对目录跑 sha256sum 得到的是目录项哈希，既没意义还会随机变化。
	#       xc_sha256 里已经做了 -f 判断，这里保证只在普通文件上取。
	# ⚠ 同时覆盖 lib 与 lib64（实测 MIX 2S 的相机 HAL 在 lib/，只查 lib64 会漏）。
	#   provider 用通配符而不是写死版本号 —— 实测命名会变：
	#     旧 (Android 10): android.hardware.camera.provider@2.4-service
	#     新 (Android 17): android.hardware.camera.provider-V1-service
	#   从 HIDL(@x.y) 换成了 AIDL(-V1)，写死任何一个都会在另一个版本上失效。
	#   也注意这些服务名没有 _64 后缀（早先代码里加了 _64，永远匹配不到）。
	for _l in /vendor/lib64/hw/camera.qcom.so \
	          /vendor/lib/hw/camera.qcom.so \
	          /vendor/lib64/hw/camera.msm8998.so \
	          /vendor/lib/hw/camera.msm8998.so \
	          /vendor/lib64/hw/camera.mt*.so \
	          /vendor/lib/hw/camera.mt*.so \
	          /vendor/lib64/hw/com.qti.chi.override.so \
	          /vendor/lib/hw/com.qti.chi.override.so \
	          /vendor/lib64/libcamxcore.so \
	          /vendor/lib/libcamxcore.so \
	          /odm/lib64/libcamxcore.so \
	          /odm/lib/libcamxcore.so \
	          /vendor/lib64/libmtkcam3.so \
	          /vendor/lib/libmtkcam3.so \
	          /vendor/bin/hw/android.hardware.camera.provider* ; do
		[ -f "$_l" ] || continue
		[ -L "$_l" ] && continue        # 软链跳过，避免拿到悬空/跳转后的不确定性
		_h="$(xc_sha256 "$_l")"
		[ -n "$_h" ] || continue
		_out="$_out$(basename "$_l"):$(printf '%s' "$_h" | cut -c1-12),"
		_n=$((_n + 1))
		[ "$_n" -ge 3 ] && break
	done
	printf '%s' "${_out%,}"
}

# 拼出设备签名：本机所有影响"该用哪套参数"的维度
xc_devsig() {
	_cam="$(xc_cam_pkg_version)"
	_cpkg="${_cam%%|*}"
	_crest="${_cam#*|}"
	_cver="${_crest%%|*}"
	printf 'model=%s(%s);platform=%s;soc=%s;tier=%s;miui=%s;android=%s;sdk=%s;cam=%s@%s;hal=%s;lib=%s;conf=%s;sensor=%s' \
		"$(getprop ro.product.model 2>/dev/null)" \
		"$(getprop ro.product.device 2>/dev/null)" \
		"$(getprop ro.board.platform 2>/dev/null)" \
		"$(xc_soc_series)" \
		"$(xc_device_tier)" \
		"$(getprop ro.miui.ui.version.name 2>/dev/null)" \
		"$(getprop ro.build.version.release 2>/dev/null)" \
		"$(getprop ro.build.version.sdk 2>/dev/null)" \
		"${_cpkg:-none}" "${_cver:-none}" \
		"$(xc_cam_hal_sig)" \
		"$(xc_cam_lib_sig)" \
		"$(xc_cam_conf_sig)" \
		"$(xc_sensor_guess)"
}

xc_sig_file() { printf '%s' "${MODDIR:-.}/run/lastsig"; }

# 对比并记录设备签名。
# 返回：0=无变化  1=首次记录  2=有变化（并打印变化摘要）
xc_sig_check() {
	_sig="$(xc_devsig)"
	_h="$(xc_sha256_str "$_sig")"
	_f="$(xc_sig_file)"
	_old=""
	[ -f "$_f" ] && _old="$(cat "$_f" 2>/dev/null)"

	mkdir -p "$(dirname "$_f")" 2>/dev/null

	if [ -z "$_old" ]; then
		printf '%s\n' "$_sig" > "$_f"
		printf '%s\n' "$_h" >> "$_f"
		# 顺手留一份带日期的，方便以后回溯"上次是什么版本"
		cp -f "$_f" "${_f}-$(date '+%Y%m%d' 2>/dev/null)" 2>/dev/null
		return 1
	fi

	_old_sig="$(head -n 1 "$_f" 2>/dev/null)"
	_old_h="$(sed -n '2p' "$_f" 2>/dev/null)"

	if [ "$_h" = "$_old_h" ]; then
		return 0
	fi

	# 有变化：打印逐项差异（只比 key=value 段，避免整行刷屏）
	printf '%s\n' "$_sig" > "$_f"
	printf '%s\n' "$_h" >> "$_f"
	cp -f "$_f" "${_f}-$(date '+%Y%m%d-%H%M%S' 2>/dev/null)" 2>/dev/null

	if [ "$XC_STAGE" = "boot" ] || [ "$XC_STAGE" = "runtime" ]; then
		xc_warn "设备签名发生变化："
		_old_n="$(printf '%s' "$_old_sig" | tr ';' '\n' | wc -l | tr -d ' ')"
		_i=1
		while [ "$_i" -le "$_old_n" ]; do
			_o="$(printf '%s' "$_old_sig" | tr ';' '\n' | sed -n "${_i}p")"
			_n2="$(printf '%s' "$_sig" | tr ';' '\n' | sed -n "${_i}p")"
			if [ "$_o" != "$_n2" ]; then
				xc_warn "  - 旧: $_o"
				xc_warn "  + 新: $_n2"
			fi
			_i=$((_i + 1))
		done
	fi
	return 2
}

# ---------------------------------------------------------------------------
# 属性注入：用 resetprop（Magisk/APatch/KernelSU 都提供）
#
# 记账方式：写入 run/applied_props.txt（每行 KEY=VALUE，空值表示原本不存在）。
# 早期版本用一个内存变量记，但 apply 与 rollback 是两次独立进程，
# 变量活不过进程边界 —— 现在统一走文件。
# ---------------------------------------------------------------------------
xc_prop_path() { printf '%s' "${MODDIR:-.}/run/applied_props.txt"; }

xc_setprop() {
	# xc_setprop KEY VALUE   —— 幂等注入 + 记账
	_key="$1"; _val="$2"
	if ! xc_has_cmd resetprop; then
		xc_warn "resetprop 不存在，跳过属性 $_key"
		return 1
	fi
	_old="$(getprop "$_key" 2>/dev/null)"
	# 记账：第一次注入前记录原值
	_pf="$(xc_prop_path)"
	if ! grep -qE "^${_key}=" "$_pf" 2>/dev/null; then
		printf '%s=%s\n' "$_key" "$_old" >> "$_pf"
	fi
	resetprop -n "$_key" "$_val" 2>/dev/null || resetprop "$_key" "$_val" 2>/dev/null
	if [ "$(getprop "$_key" 2>/dev/null)" = "$_val" ]; then
		xc_debug "prop ok  $_key=$_val (was: ${_old:-<unset>})"
		return 0
	fi
	xc_warn "prop fail $_key=$_val"
	return 1
}

# ---------------------------------------------------------------------------
# xc_setprop_if_exists —— 只有该属性在本机已存在时才写它
#
# 为什么需要这个（专为 MTK 设计）：
#   高通侧我们能靠公开文档确认 camxoverridesettings.txt 里有哪些键；
#   但 MTK 侧没有公开的键名清单 —— persist.vendor.mtk.camera.* 这一族
#   只有 MTK 内部文档才有，且随平台/固件变化。
#
#   本模块的原则是"不编造键名"，因为往一个不存在的键里塞值有两个坏处：
#     1. 完全无效果，但你以后看日志会以为"已经调过了"
#     2. 万一某天撞上语义不同的同名键，行为不可预期
#
#   所以这里改成白名单式：先用 getprop 确认这个键在本机真实存在，
#   存在才写（且写前照常记账，可精确回滚）。这样：
#     · 没编造任何键名
#     · 在没这个键的机型上自动跳过，无副作用
#     · 你能从日志清楚看到"生效"还是"跳过"
# ---------------------------------------------------------------------------
xc_setprop_if_exists() {
	_key="$1"; _val="$2"
	_cur="$(getprop "$_key" 2>/dev/null)"
	if [ -z "$_cur" ]; then
		xc_debug "prop skip $_key（本机不存在此属性，未编造写入）"
		return 2          # 2 = 跳过（区别于 1 = 失败）
	fi
	xc_setprop "$_key" "$_val"
}

# ---------------------------------------------------------------------------
# xc_setprop_soft —— 属性不存在也写入，但只写内存
#
# 为什么需要它（真实已知问题）
#   早先 safe-runtime 档位 14 条属性全用 prop-if-exists，结果在 MIX 2S 上
#   一条都没生效，操作按钮显示"已注入属性 0 条"。原因：
#   persist.vendor.camera.* 这一族是相机 HAL 自己读取的运行时配置，
#   系统里本来就不存在，要等 HAL 第一次读时才可能有值。于是"只在已存在时
#   才写"等于"永远不写"，档位形同虚设。
#
# 为什么"不存在也写"仍然零风险
#   走的是 resetprop（不是 setprop）：
#     · resetprop 改的是内存属性区，不碰 /dev/__properties__ 的磁盘副本
#     · 断电/重启即消失，物理上不可能变砖
#     · 相机 HAL 读不到该键时用内置默认值，写不写都不影响它启动
#   最坏情况只是"这个键没人读，白写一条"，不会更糟。
#
# 记账与回滚
#   照常写进 applied_props.txt（记录原值，通常为空）。
#   回滚时按记录把原本不存在的属性删掉，恢复原状。
# ---------------------------------------------------------------------------
xc_setprop_soft() {
	_key="$1"; _val="$2"
	_cur="$(getprop "$_key" 2>/dev/null)"
	if [ "$_cur" = "$_val" ]; then
		xc_debug "prop same $_key=$_val（已是目标值，无需写入）"
		return 0
	fi
	xc_setprop "$_key" "$_val"
}

# ---------------------------------------------------------------------------
# xc_camera2_caps —— Camera2 硬件能力探测
#
# 为什么这个重要：它决定了"用 GCam 拿 HDR+ 画质"这条路在你这台机器上
# 到底走不走得通。具体说：
#   · 硬件等级 FULL/LEVEL_3 → 能拿 RAW 与每帧控制，GCam 条件很好
#   · LIMITED → 可能拿不到 RAW，GCam 只能退化成单帧 YUV，夜景提升有限
#   · LEGACY → 基本别想
#
# 命令行没有 100% 可靠的读取方式（dumpsys media.camera 的输出格式随版本变），
# 所以这里尽力而为，读不到就明确输出 unknown，绝不猜一个等级给用户。
# ---------------------------------------------------------------------------
xc_camera2_caps() {
	# 1) 硬件等级：先从 Camera2 的 dump 里读，再退回属性。
	#
	# 顺序不能反。原实现只查 getprop 的 ro.camera.hardware.level 与
	# persist.vendor.camera.hardware.level —— 这两条是非标准属性，绝大多数
	# 机型根本没有，于是等级永远显示 unknown，而同一台机器的
	# `xcamctl cams` 却能逐颗报出 LIMITED/FULL（它是从 dumpsys 读的）。
	# 实测凭据：xaga 的 dumpsys media.camera 里每颗都有
	# `Hardware level: LIMITED`，属性却一条都没有 -> status 说 unknown，
	# cams 说 LIMITED，同一台机器两个说法。
	#
	# dumpsys media.camera 的等级有两种排版，都要认（与 xc_camera_list
	# 里那份解析保持一致）：
	#   (a) 文本：`Hardware level: LIMITED`
	#   (b) 数值：`android.info.supportedHardwareLevel (150000): byte[1]`
	#       值在下一行，形如 `[3 ]` / `[FULL ]`
	# 只补 (a) 的话，polaris 那种走 (b) 的机型仍然显示 unknown。
	_lvl=""
	# dumpsys media.camera 一次就够：下面三项都从这份输出里取。
	# 原先是每项各跑一遍 dumpsys，真机上一份 380 KB，白跑两遍。
	_dump_c2=""
	if xc_has_cmd dumpsys; then
		_dump_c2="$(dumpsys media.camera 2>/dev/null)"
	fi
	if [ -n "$_dump_c2" ]; then
		_lvl="$(printf '%s\n' "$_dump_c2" \
			| grep -m1 -E '(Hardware level|Info supported hardware level)[[:space:]]*:' \
			| sed -e 's/.*:[[:space:]]*//' -e 's/[[:space:]]*$//')"
		if [ -z "$_lvl" ]; then
			_lvl="$(printf '%s\n' "$_dump_c2" \
				| grep -A1 -m1 -E 'android\.info\.supportedHardwareLevel' \
				| tail -n 1 \
				| sed -e 's/[][[:space:]]//g')"
		fi
	fi
	[ -z "$_lvl" ] && _lvl="$(getprop ro.camera.hardware.level 2>/dev/null)"
	[ -z "$_lvl" ] && _lvl="$(getprop persist.vendor.camera.hardware.level 2>/dev/null)"
	# 先判 FULL 再判 LIMITED：LEVEL_3 里含 "3" 也含 "_"，数字分支不能抢先。
	case "$_lvl" in
		*FULL*|*full*|*LEVEL_3*|*level_3*|*LEVEL_3*) _norm="FULL" ;;
		*LIMITED*|*limited*)                         _norm="LIMITED" ;;
		*LEGACY*|*legacy*)                           _norm="LEGACY" ;;
		*3*)                                         _norm="FULL" ;;
		*1*)                                         _norm="LIMITED" ;;
		*0*)                                         _norm="LEGACY" ;;
		*)                                           _norm="unknown" ;;
	esac
	printf 'level=%s' "$_norm"

	# 2) RAW 能力：看能力列表里到底有没有 RAW，而不是"整段 dump 里出现过 RAW 这个词"。
	#
	# 原实现是 `grep -m1 -iE 'RAW|BACKWARD_COMPATIBLE|availableCapabilities'`
	# 取第一行命中 —— 三个问题：
	#   · 命中的可能是任意一颗摄像头，不看是哪颗（前摄通常不支持 RAW）
	#   · 值行里出现 "RAW" 子串就算有，而 RAW10/RAW12 这类输出格式名也含 RAW，
	#     同样会被误判成 yes
	#   · 只看第一行，多摄机型必然只反映第一颗
	#
	# 取值形态（polaris 真机 dumpsys 实测）：
	#       android.request.availableCapabilities (c000c): byte[9]
	#         [BACKWARD_COMPATIBLE ... RAW ... MANUAL_POST_PROCESSING ]
	#   键名行只写类型（byte[9]），真正的列表在下一行。
	#   所以要先定位键名行，再取它的下一行，不能直接 grep RAW。
	_raw="unknown"
	if [ -n "$_dump_c2" ]; then
		_d="$(printf '%s\n' "$_dump_c2" \
			| grep -A1 -m1 -E 'android\.request\.availableCapabilities' \
			| tail -n 1)"
		# 只在能力列表这一段里找独立词 RAW（前后是非字母数字才算），
		# 免得 RAW10 / RAW_SENSOR 这类格式名把结论带偏。
		if [ -n "$_d" ]; then
			if printf '%s' "$_d" | grep -qE '(^|[^A-Za-z0-9_])RAW([^A-Za-z0-9_]|$)'; then
				_raw="yes"
			else
				_raw="no"
			fi
		fi
	fi
	printf ';raw=%s' "$_raw"

	# 3) 相机 ID 数量（能从中大致判断是否多摄可见）
	#
	# 原来数的是 `^[[:space:]]*Camera [0-9]+` 这种行 —— 实测两个真机
	# dumpsys 里都没有这种行（xaga 是 `== Camera device 0 information ==`，
	# polaris 是 `Device 0 maps to "0"`），所以这一项永远是 unknown。
	#
	# 权威来源是开头那句 `Number of camera devices: N`，
	# 两种 dumpsys 排版都有，也跟 xc_camera_count_logical 用的是同一句。
	_n="unknown"
	if [ -n "$_dump_c2" ]; then
		_c="$(printf '%s\n' "$_dump_c2" \
			| grep -m1 -E 'Number of camera devices:' \
			| sed -e 's/.*:[[:space:]]*//' -e 's/[[:space:]]*$//')"
		# 拿不到就退回按设备块计数（不同 ROM 的排版差异很大，两条路都留着）
		if [ -z "$_c" ]; then
			_c="$(printf '%s\n' "$_dump_c2" \
				| grep -cE '^[[:space:]]*(Camera device [0-9]+|Device [0-9]+ maps to)' 2>/dev/null)"
		fi
		[ -n "$_c" ] && [ "$_c" -gt 0 ] 2>/dev/null && _n="$_c"
	fi
	printf ';ids=%s' "$_n"
}

# ---------------------------------------------------------------------------
# 冲突与兼容性防护
#
# 这三组函数解决的是"刷进去会不会跟别的东西打架 / 会不会把系统搞坏"。
# 全部只读探测，不改任何东西。
# ---------------------------------------------------------------------------

# --- 1) 能不能真的写这个目录 -----------------------------------------------
#
# 现代 Android（含 HyperOS）的 /vendor 通常是 EROFS 只读，Magisk 的
# system-as-root 也不允许裸写系统分区。直接覆盖 /vendor 下的原文件
# 在部分机型上会失败，甚至可能损坏文件。
#
# 所以写之前必须先实测"这个目录能不能写"：不仅看权限位，还要真的
# 创建再删除一个探测文件 —— 只读挂载点上权限位常常仍显示可写。
#
# 返回：0 = 可写   1 = 不可写
xc_can_write() {
	_dir="$1"
	[ -d "$_dir" ] || return 1
	# 只读挂载点：先看 /proc/mounts（比 test -w 可靠得多）
	_mnt="$(awk -v d="$_dir" '$2 == d { print $4; exit }' /proc/mounts 2>/dev/null)"
	[ -z "$_mnt" ] && _mnt="$(grep -m1 " $_dir " /proc/mounts 2>/dev/null | awk '{print $4}')"
	case "$_mnt" in
		*ro,*|*,ro|ro) return 1 ;;
	esac
	# 实测：建一个探测文件再删掉
	_probe="$_dir/.xcam-wtest.$$"
	if ( : > "$_probe" ) 2>/dev/null; then
		rm -f "$_probe" 2>/dev/null
		return 0
	fi
	return 1
}

# 挂载类型（用于诊断报告，说明为什么写不进去）
xc_mount_opts() {
	_dir="$1"
	awk -v d="$_dir" '$2 == d { print $4; exit }' /proc/mounts 2>/dev/null
}

# --- 2) 幂等性护栏 ---------------------------------------------------------
#
# 为什么要这个：唯一会真正把系统配置搞坏的操作，就是重复修改同一个文件。
# 如果补丁逻辑是"追加"，每次开机应用一次就多一行，几轮下来配置文件会烂掉。
# 所以改动前先记录文件状态，改动后核对：
#   · 行数不能增长（除非本来就打算新增，而我们不新增 XML/JSON 的键）
#   · 文件不能变成 0 字节（写失败最危险的后果）
xc_stat_sig() {
	_f="$1"
	[ -f "$_f" ] || { printf 'missing'; return; }
	_sz=$(wc -c < "$_f" 2>/dev/null | tr -d ' ')
	_nl=$(wc -l < "$_f" 2>/dev/null | tr -d ' ')
	printf '%s:%s' "${_sz:-0}" "${_nl:-0}"
}

# 补丁后自检。返回 0 = 正常，1 = 异常（已尝试还原）
xc_verify_patch() {
	_f="$1"; _before="$2"
	_after="$(xc_stat_sig "$_f")"
	case "$_after" in
		missing)
			xc_err "补丁后文件消失，这是严重问题: $_f"
			return 1
			;;
		0:*)
			xc_err "补丁后文件变成 0 字节（写入失败），尝试还原: $_f"
			xc_restore_file "$_f"
			return 1
			;;
	esac
	# 行数增长超过 1 行说明可能产生了重复追加
	_bnl="${_before##*:}"
	_anl="${_after##*:}"
	if [ -n "$_bnl" ] && [ -n "$_anl" ] && [ "$_anl" -gt "$((_bnl + 1))" ] 2>/dev/null; then
		xc_warn "补丁后行数从 $_bnl 增到 $_anl，可能产生了重复行: $_f"
	fi
	return 0
}

# 从最近一份备份还原单个文件
xc_restore_file() {
	_f="$1"
	_broot="${MODDIR:-.}/run/backup"
	_last="$(ls -1dt "$_broot"/* 2>/dev/null | head -n 1)"
	[ -n "$_last" ] && [ -f "$_last/root$_f" ] || return 1
	cp -af "$_last/root$_f" "$_f" 2>/dev/null && {
		xc_info "已从备份还原: $_f"
		return 0
	}
	return 1
}

# --- 3) 与其他模块/组件的冲突检测 ------------------------------------------
#
# 相机是本模块生态里冲突最密集的地方：另一个相机模块、GCam 的 lib patcher、
# LSPosed 的相机 hook，都可能和本模块改同一批文件或属性。
# 两个模块往同一个文件写补丁，结果不可预期 —— 所以必须能查出来并告知用户。
xc_detect_conflicts() {
	# 输出每行：<类型>|<对象>|<说明>
	# 类型：module=另一个 Magisk 模块   pkg=已安装应用   prop=属性被占用

	# a) 其他 Magisk/KernelSU 模块
	for _m in /data/adb/modules/*/; do
		[ -d "$_m" ] || continue
		_mid="$(basename "$_m")"
		case "$_mid" in
			xcam_no_slack) continue ;;   # 排除自己
		esac
		# 已停用的模块不算冲突
		[ -f "$_m/disable" ] && continue

		# 该模块是否也碰相机？（只要碰就可能冲突，不管是不是同一个键）
		_hit=""
		if [ -d "$_m/system" ] || [ -d "$_m/vendor" ] || [ -d "$_m/odm" ]; then
			# 模块文件树里有没有相机相关路径
			if find "$_m" -maxdepth 4 \( -path '*camera*' -o -name 'libcamx*' -o -name 'camxoverride*' -o -name 'libmtkcam*' \) 2>/dev/null | head -n 1 | grep -q .; then
				_hit="modifies camera files"
			fi
		fi
		# 脚本里有没有设置相机属性
		if [ -z "$_hit" ]; then
			if grep -rls -E 'persist\.vendor\.camera|persist\.vendor\.mtk\.camera|camxoverride' \
				"$_m" --include='*.sh' --include='*.prop' 2>/dev/null | head -n 1 | grep -q .; then
				_hit="sets camera properties"
			fi
		fi
		if [ -z "$_hit" ] && [ -f "$_m/module.prop" ]; then
			# 模块描述里自称和相机有关（最弱但有用的信号）
			if grep -qiE 'camera|相机|gcam' "$_m/module.prop" 2>/dev/null; then
				_hit="describes itself as camera-related"
			fi
		fi
		[ -n "$_hit" ] && printf 'module|%s|%s\n' "$_mid" "$_hit"
	done

	# b) 已安装的、可能抢相机链的应用
	for _p in \
		com.google.android.GoogleCamera \
		com.google.android.GoogleCameraEng \
		org.codeaurora.snapcam \
		com.miui.camera \
		com.android.camera
	do
		if xc_pkg_exists "$_p"; then
			case "$_p" in
				com.google.android.GoogleCamera*|org.codeaurora.snapcam)
					printf 'pkg|%s|GCam 类应用：绕开厂商链，本模块参数对它无效（两者不叠加，也不冲突）\n' "$_p"
					;;
				*)
					printf 'pkg|%s|系统相机（正常）\n' "$_p"
					;;
			esac
		fi
	done

	# c) 相机相关属性是否已被别的模块改过（对比我们记账里的原值）
	_pf="$(xc_prop_path)"
	if [ -f "$_pf" ]; then
		while IFS= read -r _line; do
			case "$_line" in ''|'#'*) continue ;; esac
			_k="${_line%%=*}"; _orig="${_line#*=}"
			_cur="$(getprop "$_k" 2>/dev/null)"
			# 当前值既不等于我们写的、也不等于我们记录的原值 → 有第三方在动
			if [ -n "$_cur" ] && [ "$_cur" != "$_orig" ]; then
				_written="$(grep -h "^${_k}|" "${MODDIR:-.}"/profiles/*/overrides.list 2>/dev/null | tail -n1 | cut -d'|' -f3)"
				if [ -n "$_written" ] && [ "$_cur" != "$_written" ]; then
					printf 'prop|%s|当前值 %s 既非原值(%s)也非本模块所写(%s)，可能有其他模块在改\n' \
						"$_k" "$_cur" "${_orig:-<空>}" "$_written"
				fi
			fi
		done < "$_pf"
	fi
}

# 分区可写性总览（诊断用）
xc_write_survey() {
	for _d in /vendor/etc/camera /odm/etc/camera /system/etc/camera; do
		[ -d "$_d" ] || continue
		_opts="$(xc_mount_opts "$_d")"
		if xc_can_write "$_d"; then
			printf 'writable|%s|挂载选项: %s\n' "$_d" "${_opts:-未知}"
		else
			printf 'readonly|%s|挂载选项: %s\n' "$_d" "${_opts:-未知}"
		fi
	done
}

xc_restore_props() {
	_pf="$(xc_prop_path)"
	[ -f "$_pf" ] || return 0
	while IFS= read -r _line; do
		case "$_line" in ''|'#'*) continue ;; esac
		_key="${_line%%=*}"
		_val="${_line#*=}"
		[ -z "$_key" ] && continue
		if [ -z "$_val" ]; then
			resetprop --delete "$_key" 2>/dev/null
		else
			resetprop -n "$_key" "$_val" 2>/dev/null
		fi
	done < "$_pf"
	: > "$_pf"
	xc_info "属性已回滚"
}

# ---------------------------------------------------------------------------
# 原子写文件 + 备份
# ---------------------------------------------------------------------------
xc_backup_file() {
	# xc_backup_file <abs_path> —— 备份到 run/backup/<时间戳>/ 下镜像原目录树
	# 用镜像树而不是把 / 替换成 _，否则无法可靠反解原始路径。
	# ⚠⚠ 变量名必须与调用方区分开：本函数原先用 _src / _dst，
	#   而 xc_write_atomic 也用 _src / _dst —— shell 变量是全局的。
	#   后果：xc_write_atomic 调完本函数后，自己的 _src/_dst 已被改成备份路径，
	#   于是它那句 cp -af "$_src" "$_dst" 实际是"把原文件复制到备份目录" ——
	#   原文件根本没改，却返回成功。
	#   影响面：所有 file| / xml-floor| 补丁静默失效，从未真正生效过。
	#   教训：POSIX sh 没有 local，跨函数复用变量名 = 隐形地雷。
	_bk_src="$1"
	[ -f "$_bk_src" ] || return 1
	_bk_root="${MODDIR:-.}/run/backup"
	_bk_dir="$_bk_root/$(date '+%Y%m%d-%H%M%S' 2>/dev/null)"
	# 时间戳目录内：镜像树 / 与一个记录了原始根路径的元数据文件
	_bk_dst="$_bk_dir/root${_bk_src}"
	mkdir -p "$(dirname "$_bk_dst")" 2>/dev/null
	cp -af "$_bk_src" "$_bk_dst" 2>/dev/null && {
		printf '%s\n' "$_bk_src" >> "$_bk_dir/index.txt"
		xc_debug "backup $_bk_src -> $_bk_dst"
	}
	# 只保留最近 N 份
	_bk_keep="$(xc_conf BACKUP_KEEP 5)"
	ls -1dt "${MODDIR:-.}/run/backup"/* 2>/dev/null | tail -n +$((_bk_keep + 1)) | while IFS= read -r _bk_old; do
		rm -rf "$_bk_old" 2>/dev/null
	done
}

xc_write_atomic() {
	# xc_write_atomic <src_tmp> <dst_path>
	_src="$1"; _dst="$2"
	[ -f "$_src" ] || return 1
	[ -f "$_dst" ] && xc_backup_file "$_dst"
	# 优先保持原有 SELinux 上下文
	_ctx=""
	if xc_has_cmd ls; then
		_ctx="$(ls -Zd "$_dst" 2>/dev/null | awk '{print $1}')"
	fi
	cp -af "$_src" "$_dst" 2>/dev/null || return 1
	chmod 0644 "$_dst" 2>/dev/null
	if [ -n "$_ctx" ] && xc_has_cmd chcon; then
		chcon "$_ctx" "$_dst" 2>/dev/null
	fi
	return 0
}

# ---------------------------------------------------------------------------
# XML/文本 配置补丁：只改值，不动结构，改前必备份
#   override 表格式： <file_glob>|<key>|<value>
# ---------------------------------------------------------------------------
xc_patch_override() {
	# xc_patch_override <base_dir> <glob> <key> <value>
	#
	# 三道防护（都是为了防止"把系统搞坏"）：
	#   1. 写之前实测目录可写 —— /vendor 常是 EROFS 只读，裸写会失败甚至损坏文件
	#   2. 改前记文件状态，改后核对没变成 0 字节、行数没暴涨
	#   3. 全部改动走 .tmp + 原子替换，失败不影响原文件
	_bdir="$1"; _glob="$2"; _key="$3"; _val="$4"

	# 防护 1：只读分区直接放弃（并明确告知原因，不静默失败）
	if ! xc_can_write "$_bdir"; then
		xc_warn "目录只读，跳过 file| 补丁: $_bdir"
		xc_warn "  （挂载选项: $(xc_mount_opts "$_bdir")；这类机型请改用 prop| 指令，属性不受只读分区限制）"
		return 1
	fi

	_hit=0
	for _f in "$_bdir"/$_glob; do
		[ -f "$_f" ] || continue
		# 防护 2 前半：记录改动前状态
		_before="$(xc_stat_sig "$_f")"
		_tmp="$_f.xcam.tmp"
		if grep -qE "name=\"${_key}\"" "$_f" 2>/dev/null; then
			# <Setting name="KEY" value="OLD"/> 形式
			sed -E "s#(name=\"${_key}\"[^>]*value=\")[^\"]*#\1${_val}#" "$_f" > "$_tmp" 2>/dev/null
		elif grep -qE "^[[:space:]]*${_key}=" "$_f" 2>/dev/null; then
			# key=value 形式（camxoverridesettings.txt 风格）
			sed -E "s#^[[:space:]]*${_key}=.*#${_key}=${_val}#" "$_f" > "$_tmp" 2>/dev/null
		else
			# 不存在则追加（仅对 key=value 形式安全）
			case "$_f" in
				*.xml|*.json) xc_debug "skip append (xml/json): $_key @ $_f"; rm -f "$_tmp"; continue ;;
			esac
			# 幂等保护：追加前确认文件末尾没有同名键（防止重复开机后堆积）
			if tail -n 20 "$_f" 2>/dev/null | grep -qE "^[[:space:]]*${_key}="; then
				xc_debug "键已存在（尾部分支），跳过追加: $_key @ $_f"
				rm -f "$_tmp"; continue
			fi
			cp -f "$_f" "$_tmp" && printf '\n%s=%s\n' "$_key" "$_val" >> "$_tmp"
		fi
		if [ -s "$_tmp" ] && xc_write_atomic "$_tmp" "$_f"; then
			# 防护 2 后半：核对改完的文件是否健康
			if xc_verify_patch "$_f" "$_before"; then
				xc_info "patch $_key=$_val -> $_f"
				_hit=$((_hit + 1))
			else
				xc_err "补丁自检未通过，已回滚该文件: $_f"
			fi
		else
			xc_warn "写入失败（可能分区只读或空间不足）: $_f"
		fi
		rm -f "$_tmp" 2>/dev/null
	done
	[ "$_hit" -gt 0 ]
}

# ---------------------------------------------------------------------------
# XML 标签补丁 —— 语义是「抬高到至少 N」，不是「设为 N」
#
# 为什么要单独一个函数：camxoverridesettings.txt 是 key=value 格式，
# 而厂商真正的低光算法配置 morpho_lowlight4.0.xml 是 XML：
#
#   <device name="polaris">      <- 按机型分段
#     <camera id="0">            <- 按摄像头分段（0=主摄，1=前摄）
#       <iso value="300">        <- 按 ISO 分段
#         <mergenumber>1</mergenumber>   <- 多帧合成帧数
#         <y_nr_level>1</y_nr_level>     <- 亮度降噪档位
#
# 实测（MIX 2S 固件）：主摄全部 ISO 档 mergenumber=1、y_nr_level=1；
# 而前摄是 mergenumber=2~4、y_nr_level=4~12。
#
# ⚠ 所以绝对不能"设为 N"：前摄本来就有 4 帧，无脑设成 2 是把好配置改坏。
#   必须是「现值 < N 才抬高，现值 >= N 就不动」。
#
# 只在本机型的 <device name="X"> 段内生效，不碰文件里其它机型的段。
# ---------------------------------------------------------------------------
xc_patch_xml_floor() {
	# xc_patch_xml_floor <file> <device> <tag> <min_value> [camera_id]
	#
	# 第 5 个参数（可选）用于只改指定摄像头：
	#   省略 / all  = 全部摄像头（原行为）
	#   0 / 1 / 2…  = 只改该 camera id
	# 用户需求："我只想调主摄不想动其他" / "只想优化长焦" —— 就靠这个。
	_f="$1"; _dev="$2"; _tag="$3"; _min="$4"; _cam="${5:-}"
	[ -f "$_f" ] || return 1
	case "$_min" in ''|*[!0-9]*) xc_warn "xml 补丁: min 必须是数字（收到 $_min）"; return 1 ;; esac
	[ -n "$_dev" ] || { xc_warn "xml 补丁: 机型代号为空，跳过 $_f"; return 1; }
	_dir="$(dirname "$_f")"
	if ! xc_can_write "$_dir"; then
		xc_warn "目录只读，跳过 XML 补丁: $_f"
		xc_warn "  只读分区机型请改用叠加层: xcam-overlay build（然后重启一次）"
		return 1
	fi
	_before="$(xc_stat_sig "$_f")"
	_tmp="$_f.xcam.tmp"
	awk -v dev="$_dev" -v tag="$_tag" -v mn="$_min" -v cam="$_cam" '
		BEGIN { inDev = 0; ch = 0; curCam = "" }
		/<device[ \t]+name="/ {
			if (match($0, /name="[^"]*"/))
				inDev = (substr($0, RSTART + 6, RLENGTH - 7) == dev)
			print; next
		}
		# 跟随 <camera id="N"> —— cam 为空时不过滤，指定时只改匹配的那一颗
		/<camera[ \t]+id="[0-9]+"/ {
			if (inDev && match($0, /id="[0-9]+"/))
				curCam = substr($0, RSTART + 4, RLENGTH - 5)
			print; next
		}
		{
			if (inDev && (cam == "" || cam == "all" || curCam == cam)) {
				pat = "^[ \t]*<" tag ">[0-9]+</" tag ">[ \t\r]*$"
				if ($0 ~ pat) {
					cur = $0
					gsub(/[^0-9]/, "", cur)
					if (cur + 0 < mn + 0) { sub(">[0-9]+<", ">" mn "<"); ch++ }
				}
			}
			print
		}
		END { exit (ch > 0 ? 0 : 3) }
	' "$_f" > "$_tmp" 2>/dev/null
	_rc=$?
	if [ "$_rc" = "3" ]; then
		xc_debug "xml $_tag 已不低于 $_min，无需改动: $_f"
		rm -f "$_tmp" 2>/dev/null
		return 0
	fi
	if [ "$_rc" != "0" ] || [ ! -s "$_tmp" ]; then
		xc_warn "XML 补丁生成失败（awk 返回 $_rc）: $_f"
		rm -f "$_tmp" 2>/dev/null
		return 1
	fi
	if xc_write_atomic "$_tmp" "$_f" && xc_verify_patch "$_f" "$_before"; then
		xc_info "xml $_tag 抬高到 >= $_min: $_f"
		rm -f "$_tmp" 2>/dev/null
		return 0
	fi
	xc_err "XML 补丁自检未通过（已从备份还原）: $_f"
	rm -f "$_tmp" 2>/dev/null
	return 1
}

# ---------------------------------------------------------------------------
# 熔断器
# ---------------------------------------------------------------------------
xc_fuse_file() { printf '%s' "${MODDIR:-.}/run/fuse.count"; }

xc_fuse_trip() {
	# ENABLE_FUSE=false 时不做熔断（用户显式关掉了自我保护）。
	# 这个开关在 xcam.conf 里是文档化的，所以必须真的生效 ——
	# 否则就成了"配置里写了但代码从不读取"的死开关（之前确实是）。
	if [ "$(xc_conf ENABLE_FUSE true)" != "true" ]; then
		xc_debug "熔断已关闭（ENABLE_FUSE=false），跳过"
		return 0
	fi
	# 记录一次失败；超过阈值则自动停用
	_ff="$(xc_fuse_file)"
	_n=$(cat "$_ff" 2>/dev/null)
	[ -z "$_n" ] && _n=0
	_n=$((_n + 1))
	printf '%s' "$_n" > "$_ff"
	_limit="$(xc_conf FUSE_FAIL_LIMIT 3)"
	xc_warn "相机异常计数 $_n/$_limit"
	if [ "$_n" -ge "$_limit" ]; then
		xc_err "触发熔断：自动停用模块并回滚"
		xc_conf_set ENABLE false
		xc_restore_props
		touch "${MODDIR:-.}/disable"
	fi
}

xc_fuse_reset() { : > "$(xc_fuse_file)"; }

# 检测相机 HAL 是否健康：Camera provider 服务在不在
xc_camera_health() {
	if xc_has_cmd getprop; then
		# Android 10+ 相机 HAL 跑在 vendor.camera-provider-* 下
		_pid="$(getprop init.svc.vendor.camera-provider-2-4 2>/dev/null)"
		[ -z "$_pid" ] && _pid="$(getprop init.svc.vendor.camera-provider-2-7 2>/dev/null)"
		[ -z "$_pid" ] && _pid="$(getprop init.svc.vendor.camera-provider-2-6 2>/dev/null)"
		case "$_pid" in
			running|restarting) return 0 ;;
			"") return 0 ;;  # 探测不到就当健康，避免误熔断
			*) return 1 ;;
		esac
	fi
	return 0
}