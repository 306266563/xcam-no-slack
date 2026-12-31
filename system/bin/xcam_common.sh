#!/system/bin/sh
# 相机不摆烂 - 公共函数库（customize.sh / service.sh / xcamctl 均 source；函数名统一 xc_ 前缀）

XC_TAG="XCam"

# 属性读取兜底：KernelSU/APatch WebUI 壳里跑时 PATH 可能残、xc_gp 也可能不可用（实测机型/芯片全空）。
# 先 getprop；拿不到就从各分区 build.prop 兜。所有读属性的地方用 xc_gp，别直接写 getprop。
xc_gp() {
	_v=""
	for _gp in /system/bin/getprop /system/xbin/getprop /vendor/bin/getprop /debug_ramdisk/getprop; do
		[ -x "$_gp" ] || continue
		_v="$("$_gp" "$1" 2>/dev/null)"
		[ -n "$_v" ] && break
	done
	if [ -z "$_v" ] && command -v getprop >/dev/null 2>&1; then
		_v="$(getprop "$1" 2>/dev/null)"
	fi
	[ -n "$_v" ] && { printf '%s' "$_v"; return 0; }
	for _f in /system/build.prop /system_root/system/build.prop /my_product/build.prop \
		/product/build.prop /vendor/build.prop /odm/etc/build.prop /odm/build.prop; do
		[ -r "$_f" ] || continue
		_v="$(grep -m1 "^$1=" "$_f" 2>/dev/null | cut -d= -f2-)"
		[ -n "$_v" ] && { printf '%s' "$_v"; return 0; }
	done
	printf ''
}

# --- 日志 ---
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
	# 无 logrotate：超 256 KB 截到最近 200 行（改写前先备份，与备份的保留份数策略对齐）。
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
	# 回显：install 阶段全显；E/W 一律显；其余仅在交互终端显示。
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

# --- 配置读取（默认 conf + applied.conf 覆盖）---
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
	# xc_conf_set KEY VALUE —— 写 applied.conf
	# 就地初始化路径，不调用外部函数：早期调过已删函数，返回 127 在 set -e 下中断安装且无提示。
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

# --- xc_conf_doc：往 applied.conf 顶部写说明（档位清单与用法）---
# install / apply / xcamctl set 都会调用，配置重建时说明不丢。
# 自愈：去掉重复说明块只留第一块。判定＝连续 # 行且含「# 相机不摆烂 —— 运行时配置」标记；
# 用户自己加的注释不含标记，不受影响。幂等判断曾写错，真机堆过三段，修判断只能防新增。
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

	# 已有说明就跳过。匹配真实那行：写入时「# ====」与「# 相机不摆烂 —— 运行时配置」相邻两行。
	# 按写入时的首行判重，不匹配整块追加。
	if grep -q "^# 相机不摆烂 —— 运行时配置" "$_f" 2>/dev/null; then
		# 去重：已装过的机器可能留有重复块
		xc_conf_doc_dedup "$_f"
		return 0
	fi
	# 写入前也先清一遍，保证永远只有一份
	xc_conf_doc_dedup "$_f"

	_tmp="$_f.docnew"
	{
		cat <<'XCDOC'
# 相机不摆烂 —— 运行时配置（本文件由模块生成，优先级高于 config/xcam.conf）
#
# 推荐用命令改：xcamctl set <键名> <值>（会自动记账，便于精确回滚）。
# 属性类立即生效，档位类需要 xcamctl apply 或重启。
#
# 这里真正生效的键只有下面几行（# 开头是说明）：
#   ACTIVE_PROFILE   该填什么：profiles/ 下的档位名，由 xcamctl apply 自动写入
#   xcamctl set 过的键会追加在下面
#   没写在这里的键 = 用 config/xcam.conf 的默认值
#
# ---- 档位一览（风险从低到高，★ = 装机默认）----
#   safe-runtime ★        零    只写内存属性，重启即消失
#   perf-camera           零    抬高 HAL 性能档；功耗与发热上升
#   safe-defaults         零    兜底档，只写本机已存在的键
#   soc-<世代>            低    改厂商配置文件，可能改差
#   device-<代号>         低    同上，机型专属
#   video-stable          中    抬降频点 + 关帧率日志，适合长视频
#   night-multiframe      中    改多帧与降噪，效果以实拍 A/B 为准
#
# ---- 其余专用档位（默认全关，按需单独开）----
#   fast-camera    关掉 HAL 启动期日志，快门等待变短
#   perf-thread    抬高 HAL 合成线程优先级，减帧间隔抖动
#   perf-thermal   抬高相机场景 CPU 降频点，连拍不掉帧（机身更热）
#   mtk-liveview   联发科专用，取景框叠 ISO / 曝光 / 增益（会变卡）
#
# 认不出机型时用 safe-defaults：只写已存在的键，一个都不编造。
#
# 改配置文件类的档位（soc-* / device-* / video-stable / night-multiframe）
# 需要先放开 RISK_LEVEL，只读分区还要 overlay build 后重启一次：
#     xcamctl set RISK_LEVEL file
#     xcamctl apply <档位>
#     xcamctl overlay build     然后重启
#
# 可填的世代档：soc-qcom-845 855 870 888 8gen1 8gen2 8gen3 8elite
#               8elite-gen5 8elite-gen6；soc-mtk-d9300 d9200 d9000 d8100 d8xxx d6xxx
# 可填的机型档：device-polaris(MIX 2S) alioth(K40/POCO F3) dada(小米 15)
#               xaga(Note 11T Pro/K50i) songyuan(REDMI K100 Pro Max)
#
# 其余档位的详细说明与全部可选项：xcamctl profiles
# 当前在第几档：看下面的 ACTIVE_PROFILE，或 xcamctl status
#
# ---- 可配置键（带默认值）----
#   ENABLE                true    总开关，关掉等于模块停用
#   RISK_LEVEL            safe    风险等级：safe 只写内存，file 才允许改厂商配置
#   ENABLE_PROPS          true    第一层·属性注入，只写内存
#   ENABLE_XML            true    第二层·改配置文件，需要 RISK_LEVEL=file
#   ENABLE_LIB            false   第三层·换 HAL 库，变砖级，别开
#   ENABLE_AUTO_CHECK     true    开机自动套用档位
#   ENABLE_VERSION_WATCH  true    相机 App、HAL 或配置指纹变化时告警
#   ENABLE_FUSE           true    自动熔断：相机连续异常就回滚并停用
#   FUSE_FAIL_LIMIT       3       熔断阈值：连续几次 HAL 失败算异常
#   BACKUP_KEEP           5       备份份数
#   DEBUG                 false   详细日志
#
#   ⚠ ENABLE_VOLUME_KEY_CONFIRM 只在安装那一刻读，写在这里不生效，
#     要开得改刷入包里的 customize.sh。
#
# ---- 改坏了怎么办 ----
#   xcamctl set RISK_LEVEL safe    回到最保守状态
#   xcamctl rollback               撤销全部改动，从最近备份还原
#   xcamctl apply safe-runtime     换成零风险档
#   命令都跑不了：touch /data/adb/modules/xcam_no_slack/disable 后重启
XCDOC
		cat "$_f" 2>/dev/null
	} > "$_tmp" 2>/dev/null
	if [ -s "$_tmp" ]; then
		mv "$_tmp" "$_f" 2>/dev/null || rm -f "$_tmp" 2>/dev/null
	fi
}

# --- 设备探测（输出 xiaomi|other）---
xc_oem() {
	case "$(xc_gp ro.product.brand 2>/dev/null)$(xc_gp ro.product.manufacturer 2>/dev/null)" in
		*[Xx]iaomi*|*[Rr]edmi*|*[Pp]oco*) printf 'xiaomi' ;;
		*) printf 'other' ;;
	esac
}

# 输出 qcom|mtk|exynos|unknown。MTK 有些天玑的 ro.board.platform 为空或只给 "mtk"，
# 要多探几个属性，否则正常天玑机会被判 unknown，MTK 专属处理全不触发。
xc_platform() {
	_p="$(xc_gp ro.board.platform 2>/dev/null)"
	_h="$(xc_gp ro.hardware 2>/dev/null)"
	# MTK 专属探测：这些属性只在联发科平台上有值
	_mtk="$(xc_gp ro.vendor.mediatek.platform 2>/dev/null)$(xc_gp ro.mediatek.platform 2>/dev/null)"
	_soc_m="$(xc_gp ro.soc.manufacturer 2>/dev/null)"
	_soc_n="$(xc_gp ro.soc.model 2>/dev/null)"

	# 先看明确的联发科标记（比字符串猜前缀可靠）
	case "$_mtk$_soc_m" in
		*[Mm][Ee][Dd][Ii][Aa][Tt][Ee][Kk]*|*[Mm][Tt][Kk]*) printf 'mtk'; return 0 ;;
	esac
	case "$_soc_n" in
		[Dd]imensity*|mt[0-9]*) printf 'mtk'; return 0 ;;
	esac

	case "$_p$_h" in
		# 高通两代前缀都要认：sm*（sm8150…sm8750）、sdm*（sdm845/sdm710/sdm660/sdm636）。
		# 只写 *sm* 会漏掉全部 sdm*（"sdm845" 不含 "sm" 子串），实测整机被判 unknown。
		*sm*|*sdm*|*msm*|*qcom*|*kona*|*kalama*|*taro*|*cape*|*waipio*|*pineapple*|*sun*|*canoe*|*kaanapali*) printf 'qcom' ;;
		*mt*|*mtk*|*mediatek*) printf 'mtk' ;;
		*exynos*|*universal*) printf 'exynos' ;;
		*) printf 'unknown' ;;
	esac
}

# 输出 SoC 世代标签（sdm845 -> qcom-845 / sm8550 -> qcom-8gen2）。
# 顺序敏感：字符串互相包含，更具体的老平台必须排在前面（sdm845 会被 *sm* 当成 8gen1）。
xc_soc_series() {
	_p="$(xc_gp ro.board.platform 2>/dev/null)"
	[ -z "$_p" ] && _p="$(xc_gp ro.hardware 2>/dev/null)"
	case "$_p" in
		# --- 骁龙 8 系新旧顺序：先精确的老平台 -------------------------
		sdm845|sdm845p|sda845)      printf 'qcom-845' ;;
		msm8998|msm8998p)           printf 'qcom-835' ;;
		msm8996|msm8996pro)         printf 'qcom-820' ;;
		# --- 2025+ 世代：平台串之外还有内部代号，两者都认 ---
		# 实测 Xiaomi 15（dada）报 "sun" 而非 sm8750，只写 sm8750 会退化成字符串。
		# 代号：sun=SM8750 / pineapple=SM8650 / kalama=SM8550 / taro,waipio=SM8450 /
		#       cape=SM8475 / kona=SM8250 / lahaina=SM8350 / canoe,kaanapali=SM8850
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
	case "$(xc_gp ro.board.platform 2>/dev/null)" in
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
		com.xiaomi.camera \
		com.android.camera2
	# 兜底：ROM 改过相机包名时，从已装包里按关键字找小米系相机包
	if xc_has_cmd pm; then
		pm list packages 2>/dev/null | sed -n 's/^package://p' \
			| grep -E '^(com\.(android|miui|xiaomi)\.camera|com\.xiaomi\.camera|com\.miui\.camera)' \
			| head -n 5
	fi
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

# --- 机型注册表 ---
# 字段：代号|机型名|平台|SoC世代|档次|主摄sensor|备注
# sensor 只写有公开依据的，无依据写 unknown；多地区代号用逗号分隔，任一命中即算。
# 新增机型：加一行 + 建 profiles/device-<代号>/ 即可。
xc_device_registry() {
	# ⚠ 紧跟的 here-doc 起始行不能删：丢了会把下面的注册表数据当命令逐行执行（几百行 not found），
	# 且函数永远定义不完，所有依赖它的函数一起失效。坑真实发生过。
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
thor|Xiaomi 12 Pro 天玑版|mt6983|mtk-d9000|flagship|IMX707|天玑9000+。联发科平台，参数表能读不能改，模块只做诊断与降开销
yuechu|Redmi K50 Ultra / K50 至尊版|sm8475|qcom-8gen1|flagship|S5KHM6|骁龙8+ Gen1（sm8475）
ziyi|Xiaomi Civi 2|sm8475|qcom-8gen1|midrange|IMX766|骁龙8+ Gen1（sm8475）轻薄机型
fuxi,mondrian,redwood|Xiaomi 13|sm8550|qcom-8gen2|flagship|IMX800|骁龙8Gen2；大底+厂商激进默认策略，改动收益递减，只调确认有问题的项
nuwa|Xiaomi 13 Pro|sm8550|qcom-8gen2|flagship|IMX989|骁龙8Gen2，1英寸大底
ishtar|Xiaomi 13 Lite|sm8550|qcom-8gen2|midrange|IMX766|骁龙8Gen2 轻薄机型
socrates|Redmi K60 Pro|sm8550|qcom-8gen2|flagship|IMX800|骁龙8Gen2
corot|REDMI K60 Ultra|mt6985|mtk-d9200|flagship|IMX800|天玑9200+；联发科平台，厂商 tuning 表能读不能改，模块只做降 HAL 开销与诊断留证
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
xaga,xagapro|Redmi Note 11T Pro / K50i|mt6895|mtk-d8xxx|flagship|S5KGW1|天玑8100；走联发科Imagiq链（非CamX），dwp 参数表能读不能改，本模块在此机型只提供诊断留证。注：本机型有两个版本且主摄不同 —— Note 11T Pro 是 64MP（S5KGW1），Pro+ 是 108MP（S5KHM2）；此处填销量更大的 Pro，实际以底尺寸反推为准
EOF
}

# --- 各平台的画质可调性上限 ---
# 写进代码而非只写文档：不显式告知，用户会反复折腾以为是配置没对。
# 返回：0=能改变成像策略 1=只能做属性与诊断 2=平台未识别
xc_iq_capability() {
	case "$1" in
		qcom)   printf '0' ;;   # 高通 CamX：有文本 override 机制，能改策略
		mtk)    printf '1' ;;   # 联发科：参数表能读不能改，只能属性 + 诊断
		exynos) printf '1' ;;
		*)      printf '2' ;;   # 平台都认不出来就别承诺任何东西
	esac
}

# --- 抬高 thermal 降频阈值（只抬不降，有上限）---
# thermal 是 INI 风格（[节] + set_point 49000），走不了 xc_patch_override；只动 set_point，
# 不动 device_max_limit，改前备份。
# 入参：文件 抬高量(毫度) 上限(毫度)。负数只用于退回上一次抬高量（两档都想抬时按最大
# 的算，不叠加），正常应用传正数。返回 0=改了 1=文件不可读 3=无需改动
xc_patch_thermal() {
	_f="$1"; _delta="$2"; _cap="$3"
	[ -f "$_f" ] || return 1
	# 允许前导负号，其余必须是数字
	case "${_delta#-}$_cap" in *[!0-9]*) return 1 ;; esac
	[ -n "${_delta#-}" ] || return 1
	[ "${_delta#-}" -gt 0 ] || return 1
	# 二进制配置（如 thermal-engine-sdm845-camera.conf）没法按行改写：
	# 老路径会走到 awk 匹配不到 set_point，然后报「已达标，未改」——那是假话，
	# 真实原因是文件根本不是文本。这里单独区分并返回 4，让上层如实告知用户。
	# 判据：文件里含 NUL 字节（文本配置不会有）。
	if [ "$(LC_ALL=C tr -d '\000' < "$_f" 2>/dev/null | wc -c | tr -d ' ')" != \
		"$(wc -c < "$_f" 2>/dev/null | tr -d ' ')" ]; then
		return 4
	fi
	# 只读分区直接放弃（/vendor 常是 EROFS）。判据与 xc_patch_override 一致。
	# 少这一步会往只读分区扔 .xcamtmp 残留文件，日志只报"修改失败"看不出原因。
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
		# 只改 set_point / set_point_clr：ss 算法触发 CPU 降频的阈值。
		# 不碰 thresholds：那是 monitor 算法的电池充电/LCD 亮度/热插拔等系统保护。
		# 不限定键名时会把 [BATTERY] 充电阈值一起抬了 —— 那是在拆电池保护。
		/^[ \t]*(set_point|set_point_clr)[ \t]+[0-9]/ {
			key = $1
			out = key
			for (i = 2; i <= NF; i++) {
				v = $i + 0
				# 负 d 是"退回已抬高的量"，没有上限判断（退回去不会更热），
				# 但要保证不退到 0 以下 —— 温度阈值没有负值。
				if (d < 0) {
					# 负 d 是退回。原值超上限的格当时没抬过（正向要求 v+d<=cap），
					# 退时不能再退 —— 判据同上，保证退回是抬高的严格逆运算。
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
	# 改后核对没变成 0 字节：写坏会让热管理失效，宁可回滚也不留半截文件。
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

# --- thermal 抬高量记账：同一文件一轮只按最大抬高量生效 ---
# 分两步走不等价：52000+4000=56000 超 55000 跳过这格，再 +2000=54000 却抬了；
# 一次 +6000 两格都跳过。所以先收集本轮所有档位的抬高量，同文件取最大，每文件只跑一次。
# 记账 run/thermal.applied 一行一条：路径|抬高量|上限，第二轮前清空，apply 结束统一落盘。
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
			4) xc_warn "thermal 配置是二进制（非文本），本档对它无效: $_cf" ;;
			*) xc_warn "thermal 修改失败: $_cf" ;;
		esac
	done < "$_led"
	return 0
}

# 应用完把 thermal 结果说清楚：perf-thermal 与 video-stable 都开时只按大的算，
# 不说明白用户会看着温度疑惑。
xc_thermal_summary() {
	[ "${_XC_THERMAL_N:-0}" -gt 0 ] || return 0
	printf '\n'
	printf '  thermal：本次实际抬高 %s 度（上限 55 度）\n' "$(( _XC_THERMAL_D / 1000 ))"
	printf '           两个 thermal 开关同时开时取较大的那个，不叠加\n'
	return 0
}

# 平台串 -> 芯片商品名（找不到原样返回，不编）。
# 系统版本名（厂商层）：HyperOS 用 ro.mi.os.version.name/.incremental，MIUI 用 ro.miui.ui.version.name。
# 拿不到给空。厂商系统版本与底层安卓版本分开读取，两行不要混。
xc_os_version() {
	# 属性值有的机型只有版本号（1.0.7.0），有的自带前缀（OS1.0.7.0）。
	# 统一处理，避免出现 "HyperOS HyperOS 1.0.7.0" 这种重复前缀。
	# 注意：HyperOS 3 的 ro.miui.ui.version.name 是 V816 这类代号，不是版本号；
	# 只有形如 数字 或 OS数字 / V数字 的值才拿来当版本显示。
	_osv_add() {
		case "$1" in
			*[Hh]yper[Oo][Ss]*|*[Mm][Ii][Uu][Ii]*) printf '%s' "$1" ;;
			OS*|os*|V[0-9]*) printf '%s %s' "$2" "${1#OS}" ;;
			*)       printf '%s %s' "$2" "$1" ;;
		esac
	}
	_osv_ok() { printf '%s' "$1" | grep -qE '^[0-9]+(\.[0-9]+)*$|^OS|^V[0-9]'; }
	_v="$(xc_gp ro.mi.os.version.name 2>/dev/null)"
	[ -n "$_v" ] && { _osv_add "$_v" "HyperOS"; return 0; }
	_v="$(xc_gp ro.mi.os.version.incremental 2>/dev/null)"
	[ -n "$_v" ] && { _osv_add "$_v" "HyperOS"; return 0; }
	_v="$(xc_gp ro.miui.ui.version.name 2>/dev/null)"
	if [ -n "$_v" ] && _osv_ok "$_v"; then
		_osv_add "$_v" "MIUI"; return 0
	fi
	printf ''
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
		1) printf '无法改变成像策略（联发科参数表能读不能改，无公开 override 机制）' ;;
		*) printf '平台未识别，无法判断画质可调性' ;;
	esac
}

# --- 本机能开哪些档位（安装引导与操作按钮共用这一份判断）---
# 30 个档位多数与平台无关（写了也会被跳过），真正的分歧只有一条：
# 高通能改成像策略，联发科只能降开销与留证。输出每行「档位名|一句话收益」，排版交给调用方。
xc_recommend_profiles() {
	# 平台由调用方传入可省掉重复的 getprop，不传则自行探测。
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

# 本机不该开的档位及原因：这些档位存在，但在当前平台要么无效、要么只有诊断价值。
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

# --- sensor 型号识别 ---
# 来源按可靠度：tuning 表文件名（com.qti.tuned.*.bin，高通，一次可给多颗）
# → dumpsys/xc_gp 型号字串（平台无关）→ 机型注册表主摄（兜底一颗）。
# 约束：com.qti.tuned.default.bin 是厂商兜底表不是 sensor，必须丢弃；型号后缀字母数字混合
# （S5KHM2/OV50H/S5K3M3），只匹配纯数字会漏；型号对不上 camera id，只列型号不编角色。
xc_sensor_pattern() {
	printf '%s' '(S5K[A-Z0-9]{3,5}|IMX[0-9]{3,4}|OV[0-9]{2,4}[A-Z0-9]{0,3}|GC[0-9]{2,4}[A-Z0-9]{0,2}|SC[0-9]{2,4}[A-Z0-9]{0,3}|HI[0-9]{3,4})'
}

# --- Camera2 字段契约 ---
# xc_camera_list 的 | 行是 parser、物理去重、角色判定、cams 展示与诊断共用的协议。
# 字段名和顺序只在这里定义一次；AWK 消费者按 col["名字"] 取列，shell 消费者用
# xc_camera_field <行> <名字>。加字段时改这里和解析取值，不再到处数 $N。
XC_CAMERA_FIELDS='id facing aperture focal physical pixel iso level rolling ae hyper'
# 批量读取用一个不会出现在参数/型号文本里的 ASCII US（0x1f）分隔，
# 这样空列保留，值里的空格也不会被 shell 按空白折叠。
XC_CAMERA_US="$(printf '\037')"

# 从一行 | 协议里按字段名取值；旧 8 列输入的后三个字段自然为空。未知字段返回 2。
xc_camera_field() {
	[ "$#" -eq 2 ] || return 2
	printf '%s\n' "$1" | awk -F'|' -v names="$XC_CAMERA_FIELDS" -v want="$2" '
		BEGIN {
			n = split(names, a, " ")
			for (i = 1; i <= n; i++) if (a[i] == want) { idx = i; break }
			if (idx == 0) { bad = 1; exit 2 }
		}
		NR == 1 { print $idx; done = 1 }
		END { if (!done && !bad) print "" }
	'
}

# 同一行一次 awk 取多个字段，按请求顺序用 $XC_CAMERA_US 连接并换行。
# 任一名为空或不在字段表：返回 2 且 stdout 一个字节也不输出（不能吐半行）。
# 调用方：fields="$(xc_camera_fields "$row" id facing ...)" || continue
#         IFS="$XC_CAMERA_US" read -r _id _face ... <<EOF
# $fields
# EOF
# 不要再为同一行逐字段调用 xc_camera_field——那会每字段起一次 awk。
xc_camera_fields() {
	[ "$#" -ge 2 ] || return 2
	_xcaf_row="$1"
	shift
	for _xcaf_name in "$@"; do
		case " $XC_CAMERA_FIELDS " in
			*" $_xcaf_name "*) ;;
			*) return 2 ;;
		esac
	done
	printf '%s\n' "$_xcaf_row" | awk -F'|' -v names="$XC_CAMERA_FIELDS" -v wants="$*" '
		BEGIN {
			us = sprintf("%c", 31)
			n = split(names, a, " ")
			for (i = 1; i <= n; i++) col[a[i]] = i
			m = split(wants, w, " ")
		}
		NR == 1 {
			for (j = 1; j <= m; j++) {
				if (j > 1) printf "%s", us
				printf "%s", $(col[w[j]])
			}
			printf "\n"
			done = 1
		}
		END { if (!done) printf "\n" }
	'
}

# --- 本机摄像头数量 ---
# 逻辑 ID 数（Camera2 设备数，一颗物理常暴露成多个）≠ 物理摄像头数（按规格指纹去重）。
# 只有物理数能跟识别出的型号数比：MIX 2S 实测逻辑 5、物理 3、型号 3 全识别，拿 5 比 3 会假报 2 颗未识别。

# 逻辑 ID 数（Camera2 原始报数）
xc_camera_count_logical() {
	_n="$(xc_camera_list 2>/dev/null | grep -c .)"
	case "$_n" in ''|*[!0-9]*) _n=0 ;; esac
	printf '%s' "$_n"
}

# 物理去重后的摄像头列表（格式同 xc_camera_list）。
# Xiaomi 15 实测 id 0/2/5/6 规格逐字段相同；指纹与 xc_cam_role_map 共用一套判据。
xc_camera_list_physical() {
	_cams="$(xc_camera_list 2>/dev/null)"
	[ -n "$_cams" ] || return 1
	printf '%s\n' "$_cams" | awk -F'|' -v cam_fields="$XC_CAMERA_FIELDS" '
		BEGIN {
			n = split(cam_fields, a, " ")
			for (i = 1; i <= n; i++) col[a[i]] = i
		}
		{
			sig = tolower($(col["facing"])) "|" $(col["aperture"]) "|" \
				$(col["focal"]) "|" $(col["physical"]) "|" $(col["pixel"])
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

# 小米模块清单属性，两种键名 + 两种值格式都要认：
#   persist.vendor.camera.mi.module.info / .infoext / persist.camera.module.info
# 值形如 back_main=imx800;back_ultra=imx355。老机型（MIX 2S）用不带 vendor 的键名、
# 型号带厂牌前缀；新机型改用十六进制代号（无公开对照表，原样显示）。
# 联发科唯一稳定拿到全部 sensor 型号的来源：K60 Ultra 实测 dumpsys 与 logcat 零命中，
# 这两条属性一次给全四颗。非小米返回空。输出每行「型号<TAB>角色」。
xc_mi_sensor_map() {
	_e1="$(xc_gp persist.vendor.camera.mi.module.info 2>/dev/null)"
	_e2="$(xc_gp persist.vendor.camera.mi.module.infoext 2>/dev/null)"
	# 老键名：不带 vendor。polaris 上只有这一对，新机型上通常为空。
	_e3="$(xc_gp persist.camera.module.info 2>/dev/null)"
	_e4="$(xc_gp persist.camera.module.infoext 2>/dev/null)"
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

# 按模块角色表取这一颗的 sensor 型号。$1=判出的角色，$2=facing。
# 厂商角色名对不上时按前缀语义匹配：back_main->主摄、back_ultra->超广角、
# back_tele*->长焦、back_macro->微距、front_*->前置。匹配不到返回空，不乱猜。
xc_mi_sensor_of_role() {
	_want="$1"
	_face="$(printf '%s' "$2" | tr 'A-Z' 'a-z')"
	_map="$(xc_mi_sensor_map 2>/dev/null)"
	[ -n "$_map" ] || return 1
	printf '%s\n' "$_map" | awk -F'\t' -v w="$_want" -v fc="$_face" '
		BEGIN {
			# 角色 -> 厂商后缀可能用的词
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
			# 老机型主摄写裸 "back"（back_camera 去后缀），新机型写 back_main，两者都算主摄；
			# 必须排在超广角/长焦/微距之前判断，否则裸 "back" 会被 index(role,"aux") 误伤。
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
	            "xc_gp ro.vendor.camera.sensor" \
	            "xc_gp persist.vendor.camera.sensor"; do
		case "$_src" in
			dumpsys*) xc_has_cmd dumpsys || continue ;;
			getprop*) xc_has_cmd xc_gp || continue ;;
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
	# 刻意不扫 /sys/bus/i2c、/proc/device-tree、/vendor/lib/modules：曾扫过，把充电 IC
	# （sc8561/sc8551，南芯）当 sensor 型号报出来。I2C 上非摄像头设备太多分不清，不如说"识别不出"。
	# ③ 注册表兜底（只能给主摄一颗）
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

# 判断 sensor 识别是否完整：0=完整 1=不完整（有摄像头既无清单型号、底尺寸也反推不出）。
# ⚠ 不能拿 xc_sensor_all 条数比摄像头数：MIX 2S 只给出 1 颗，另两颗靠底尺寸反推，三颗全有型号，
# 旧判据却报 2 颗未识别。判据落在"每颗有没有型号"，不是"清单多长"。
xc_sensor_coverage() {
	_nc="$(xc_camera_count 2>/dev/null)"
	case "$_nc" in ''|*[!0-9]*) return 0 ;; esac
	[ "$_nc" -gt 0 ] 2>/dev/null || return 0
	_nm="$(xc_sensor_all 2>/dev/null | grep -c .)"
	case "$_nm" in ''|*[!0-9]*) _nm=0 ;; esac
	# 有厂商清单/文件名来源的型号够用就直接算完整
	[ "$_nm" -ge "$_nc" ] 2>/dev/null && return 0
	# 不够时逐颗数：能反推出候选的也算有型号
	xc_camera_list_physical 2>/dev/null | while IFS= read -r _row; do
		_cov_fields="$(xc_camera_fields "$_row" id facing physical)" || continue
		IFS="$XC_CAMERA_US" read -r _id _fc _psz <<EOF
$_cov_fields
EOF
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

# --- tuning 表名归一成纯 sensor 型号 ---
#   semco_imx363 → imx363（去模组厂前缀）；primax_ov5675 → ov5675；s5k3m3sn03 原样；default → 空（丢弃）。
# com.qti.tuned.default.bin 是厂商兜底表，不丢会被算成一颗 default sensor 把摄像头数报错；
# 带前缀的名字在 sensors.list 查不到，规格栏全空。去过前缀后过短判定为非型号。
xc_sensor_strip_prefix() {
	_v="$1"
	[ -n "$_v" ] || return 0
	# 去掉模组厂前缀：只在"下划线前那截明显是厂牌"时才切。
	# 循环剥是因为名字可能叠了好几层（vili_sunny_s5khm2_wide），一轮只剥一层。
	_round=0
	while [ "$_round" -lt 4 ]; do
		_round=$((_round + 1))
		_before="$_v"
		case "$_v" in
			semco_*|primax_*|sunny_*|ofilm_*|liteon_*|qtech_*|truly_*|camera_*|sensor_*)
				_v="${_v#*_}"
				;;
		esac
		# 厂牌前缀（Sony_imx363_I / Samsung_s5k3m3_I / OV_ov5675_I）
		case "$_v" in
			[Ss]ony_*|[Ss]amsung_*|[Oo][Vv]_*|[Oo]mnivision_*|[Gg]alaxycore_*|[Ss]mart[Ss]ens_*|[Hh]ynix_*|[Aa]ptina_*|[Tt]oshiba_*|[Ss]tl_*)
				_v="${_v#*_}"
				;;
		esac
		[ "$_v" = "$_before" ] && break
	done
	# 机型代号前缀（vili_sunny_s5khm2_wide → sunny_s5khm2_wide）。
	# 代号动态取，写死只对一台机器有效；取不到就跳过这一层。
	_dev="$(xc_device_code 2>/dev/null)"
	if [ -n "$_dev" ]; then
		case "$_v" in
			"$_dev"_*) _v="${_v#"$_dev"_}" ;;
		esac
	fi
	# 末尾角色词（_wide/_ultra/_macro/_front…）是这颗 sensor 在本机上的用途，不属于型号；
	# 同一颗 sensor 在不同机型角色还可能不同，留着会让查表全空。
	_sfx="$(printf '%s' "${_v##*_}" | tr 'A-Z' 'a-z')"
	case "$_sfx" in
		wide|ultra|macro|front|rear|tele|main|depth|mono|aux|wideangle|telephoto|superwide)
			_v="${_v%_*}" ;;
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

# 按底尺寸（像素数 × 单像素尺寸）反推 sensor 型号 —— 型号的物理指纹，任何机型都成立。
# 入参：宽 高（mm）；输出候选型号（逗号分隔），找不到给空；容差面积相对误差 8%。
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
	_dev="$(xc_gp ro.product.device 2>/dev/null)"
	[ -z "$_dev" ] && _dev="$(xc_gp ro.build.product 2>/dev/null)"
	printf '%s' "$_dev"
}

# 给人看的机型名：优先市场名（Redmi K60 Pro），退回型号。返回值已带品牌，
# 调用方不要再拼，否则出 "Xiaomi Xiaomi 15"。
xc_model_display() {
	_brd="$(xc_gp ro.product.brand 2>/dev/null)"
	_mkt="$(xc_gp ro.product.marketname 2>/dev/null)"
	if [ -n "$_mkt" ]; then
		# 极少数机型的 marketname 不带品牌（MIX 2S）才补。比较忽略大小写：
		# K60 Ultra 的 marketname 是 "REDMI K60 Ultra"、brand 是 "Redmi"，逐字比会出重复品牌。
		_lc_mkt="$(printf '%s' "$_mkt" | tr 'A-Z' 'a-z')"
		_lc_brd="$(printf '%s' "$_brd" | tr 'A-Z' 'a-z')"
		case "$_lc_mkt" in
			"$_lc_brd "*) printf '%s' "$_mkt" ;;
			*) printf '%s %s' "$_brd" "$_mkt" ;;
		esac
		return 0
	fi
	_mdl="$(xc_gp ro.product.model 2>/dev/null)"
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

# --- 设备指纹 / 相机版本 ---
# 选档前提是知道"这台机器是什么"：SoC 定基线，相机 App 版本与 HAL 库决定厂商有没有改掉所依赖的键。
# 用途是变化告警：版本一变，此前的参数结论作废，需要重验。

# 从 dumpsys/cmd 的一行属性取值：兼容 `versionName=`、`versionName: ` 与等号后空白。
xc_cam_field_value() {
	_xcfv_raw="$1"
	_xcfv_key="$2"
	case "$_xcfv_raw" in
		*"$_xcfv_key"*) _xcfv_raw="${_xcfv_raw#*"$_xcfv_key"}" ;;
	esac
	# 只剥掉属性名之后的第一个分隔符，避免把后面的 minSdk=29 当版本值。
	_xcfv_raw="${_xcfv_raw#"${_xcfv_raw%%[![:space:]]*}"}"
	case "$_xcfv_raw" in
		[=:]*) _xcfv_raw="${_xcfv_raw#?}" ;;
	esac
	# 不能直接 ${var%%[[:space:]]*}：值以空白开头时会把真正的值一起删空。
	while :; do
		case "$_xcfv_raw" in
			[[:space:]]*) _xcfv_raw="${_xcfv_raw#?}" ;;
			*) break ;;
		esac
	done
	_xcfv_raw="${_xcfv_raw%%[[:space:]]*}"
	printf '%s' "$_xcfv_raw"
}

# 系统相机包名 + 版本号
# 输出：<包名>|<展示版本>|<版本号>   找不到则输出空串
# 展示版本优先 versionName；拿不到可用 versionName 时退回纯数字 versionCode。
xc_cam_pkg_fields() {
	# 只解析一个包的 versionName/versionCode，结果放 _xcpf_vn / _xcpf_vc。
	# 这里必须用自己的变量名：旧实现直接改调用方的 _p/_vn，嵌套函数与管道撞名后
	# 会把包名或空值塞进版本字段（真机状态曾打印 "版本 com.android.camera"）。
	# 管理器壳的 PATH 可能不含系统目录；补齐后 dumpsys 脚本内部的 cmd 才找得到。
	_xcpf_path="$PATH"
	for _xcpf_dir in /system/bin /system/xbin /vendor/bin /system_ext/bin /product/bin /odm/bin /debug_ramdisk; do
		case ":$PATH:" in
			*":$_xcpf_dir:"*) ;;
			*) PATH="${PATH:+$PATH:}$_xcpf_dir" ;;
		esac
	done
	export PATH
	_xcpf_pkg="$1"
	_xcpf_vn=""
	_xcpf_vc=""
	_xcpf_raw=""
	if xc_has_cmd dumpsys; then
		_xcpf_raw="$(dumpsys package "$_xcpf_pkg" 2>/dev/null | grep -m1 -E 'versionName[[:space:]]*[=:]' | tr -d '\r')"
		_xcpf_vn="$(xc_cam_field_value "$_xcpf_raw" versionName)"
		_xcpf_raw="$(dumpsys package "$_xcpf_pkg" 2>/dev/null | grep -m1 -E 'versionCode[[:space:]]*[=:]' | tr -d '\r')"
		_xcpf_vc="$(xc_cam_field_value "$_xcpf_raw" versionCode)"
	fi
	# dumpsys 拿不到时再试 cmd package（新 ROM 上更快更稳）；两项各自兜底。
	if xc_has_cmd cmd; then
		if [ -z "$_xcpf_vn" ]; then
			_xcpf_raw="$(cmd package dump "$_xcpf_pkg" 2>/dev/null | grep -m1 -E 'versionName[[:space:]]*[=:]' | tr -d '\r')"
			_xcpf_vn="$(xc_cam_field_value "$_xcpf_raw" versionName)"
		fi
		if [ -z "$_xcpf_vc" ]; then
			_xcpf_raw="$(cmd package dump "$_xcpf_pkg" 2>/dev/null | grep -m1 -E 'versionCode[[:space:]]*[=:]' | tr -d '\r')"
			_xcpf_vc="$(xc_cam_field_value "$_xcpf_raw" versionCode)"
		fi
		if [ -z "$_xcpf_vc" ]; then
			_xcpf_raw="$(cmd package list packages --show-versioncode "$_xcpf_pkg" 2>/dev/null | grep -m1 "package:$_xcpf_pkg" | tr -d '\r')"
			case "$_xcpf_raw" in
				*versionCode:*) _xcpf_vc="${_xcpf_raw#*versionCode:}" ;;
				*versionCode=*) _xcpf_vc="${_xcpf_raw#*versionCode=}" ;;
			esac
			[ -n "$_xcpf_vc" ] && _xcpf_vc="$(xc_cam_field_value "versionCode=$_xcpf_vc" versionCode)"
		fi
	fi
	# 两个 dump 入口都失败时，pm 的轻量清单仍可能给出纯数字版本号。
	if [ -z "$_xcpf_vc" ] && xc_has_cmd pm; then
		_xcpf_raw="$(pm list packages --show-versioncode "$_xcpf_pkg" 2>/dev/null | grep -m1 "package:$_xcpf_pkg" | tr -d '\r')"
		case "$_xcpf_raw" in
			*versionCode:*) _xcpf_vc="${_xcpf_raw#*versionCode:}" ;;
			*versionCode=*) _xcpf_vc="${_xcpf_raw#*versionCode=}" ;;
		esac
		[ -n "$_xcpf_vc" ] && _xcpf_vc="$(xc_cam_field_value "versionCode=$_xcpf_vc" versionCode)"
	fi
	if [ -n "$_xcpf_vc" ]; then
		_xcpf_vc="$(printf '%s' "$_xcpf_vc" | head -n 1 | tr -cd '0-9' | cut -c1-64)"
	fi
	# 占位值必须在清洗之前判：白名单 tr 会把 'N/A' 的 '/' 删掉变成 'NA'，清洗后再判就漏网了。
	case "$_xcpf_vn" in
		[Nn][Uu][Ll][Ll]|[Uu][Nn][Kk][Nn][Oo][Ww][Nn]|[Nn]/[Aa]|[Uu][Nn][Kk][Nn][Oo][Ww][Nn]/[Nn]/[Aa]|未知) _xcpf_vn="" ;;
	esac
	# 版本名/版本号只应是单行短串：dumpsys 格式异常时可能抓到整段文本，
	# 直接展开进 printf 会触发 "Argument list too long"，也把状态行拼乱。
	_xcpf_vn="$(printf '%s\n' "$_xcpf_vn" | head -n 1 | tr -cd '0-9A-Za-z._-' | cut -c1-64)"
	# 缺失字段可能输出 null；包名也可能被塞进版本字段。源头丢弃，不让脏值缓存。
	case "$_xcpf_vn" in
		[Nn][Uu][Ll][Ll]|[Uu][Nn][Kk][Nn][Oo][Ww][Nn]|[Nn]/[Aa]|未知) _xcpf_vn="" ;;
	esac
	[ "$_xcpf_vn" = "$_xcpf_pkg" ] && _xcpf_vn=""
	PATH="$_xcpf_path"
	export PATH
	return 0
}

xc_cam_pkg_version() {
	# 版本号必须从完整 dumpsys 抓，不能截断：早期写成 `| head -n 60`，而 Packages 段常在 60 行之后
	# （MTK 元数据更多），表现是相机装着却一直显示"未知"。grep -m1 命中即退出，不加 head 也不慢。
	# 先跑固定候选；若一个都没装上（ROM 改了包名），再从已装包里按 camera 关键字找。
	# 首个候选可能只是空壳或 dump 受限：继续找带版本名的候选，同时保留首个
	# “仅 versionCode / 仅确认安装”的兜底，避免 com.android.camera 占位符遮住真版本。
	_xcpp_cands="$(xc_stock_camera_pkgs)"
	_xcpp_fb_pkg=""
	_xcpp_fb_vn=""
	_xcpp_fb_vc=""
	_xcpp_fb_kind=0
	for _xcpp_pkg in $_xcpp_cands; do
		xc_cam_pkg_fields "$_xcpp_pkg"
		if [ -n "$_xcpf_vn" ]; then
			printf '%s|%s|%s' "$_xcpp_pkg" "$_xcpf_vn" "${_xcpf_vc:-未知}"
			return 0
		fi
		if [ -n "$_xcpf_vc" ]; then
			if [ "$_xcpp_fb_kind" -lt 2 ]; then
				_xcpp_fb_pkg="$_xcpp_pkg" _xcpp_fb_vn="$_xcpf_vn" _xcpp_fb_vc="$_xcpf_vc" _xcpp_fb_kind=2
			fi
			continue
		fi
		if [ "$_xcpp_fb_kind" -eq 0 ] && xc_pkg_exists "$_xcpp_pkg"; then
			_xcpp_fb_pkg="$_xcpp_pkg" _xcpp_fb_vn="" _xcpp_fb_vc="" _xcpp_fb_kind=1
		fi
	done
	if [ "$_xcpp_fb_kind" -eq 2 ]; then
		# 没有可用的 versionName 时展示 versionCode；两个字段都真实，不拿包名充数。
		printf '%s|%s|%s' "$_xcpp_fb_pkg" "$_xcpp_fb_vc" "$_xcpp_fb_vc"
		return 0
	fi
	if [ "$_xcpp_fb_kind" -eq 1 ]; then
		printf '%s|未知|未知' "$_xcpp_fb_pkg"
		return 0
	fi
	# 固定候选都不在：从已装包里找所有 camera 相关包，取第一个系统相机样子的
	if xc_has_cmd pm; then
		for _xcpp_pkg in $(pm list packages 2>/dev/null | sed -n 's/^package://p' | grep -iE 'camera' | grep -vE 'google|gcam|opencamera|dslr|motioncam|footej|camera360|cameramind|cameratools|cameraextensions' | head -n 10); do
			xc_pkg_exists "$_xcpp_pkg" || continue
			xc_cam_pkg_fields "$_xcpp_pkg"
			printf '%s|%s|%s' "$_xcpp_pkg" "${_xcpf_vn:-${_xcpf_vc:-未知}}" "${_xcpf_vc:-未知}"
			return 0
		done
	fi
	# 一个都没匹配到 -> 返回空，调用方显示"未检测到"。
	return 1
}

# 校验 WebUI/缓存里的相机三元组。结果：
#   XC_CAM_PKG = 合法包名（即使版本无效也保留，供页面显示包名）
#   XC_CAM_VER = 与包名不同、字符合法的非未知版本名；无效时为空
# 返回 0 仅当包名和版本名都有效。只读、不写文件；用基础文本工具取首行和去 CR。
xc_cam_tuple_parse() {
	XC_CAM_PKG=""
	XC_CAM_VER=""
	_xctp_raw="$(printf '%s' "${1:-}" | head -n 1 | tr -d '\r')"
	case "$_xctp_raw" in *'|'*'|'*) : ;; *) return 1 ;; esac
	_xctp_pkg="${_xctp_raw%%\|*}"
	_xctp_rest="${_xctp_raw#*\|}"
	_xctp_ver="${_xctp_rest%%\|*}"
	case "$_xctp_pkg" in ''|*[!0-9A-Za-z._]*) return 1 ;; esac
	XC_CAM_PKG="$_xctp_pkg"
	case "$_xctp_ver" in ''|未知|"$_xctp_pkg"|*[!0-9A-Za-z._-]*) return 1 ;; esac
	XC_CAM_VER="$_xctp_ver"
	return 0
}

# Action 与 WebUI 共用的一份相机版本查询：
#   · 10 分钟内的合法缓存直接复用，避免每次刷新都跑 dumpsys；
#   · 缓存过期或没有缓存时实时探测，成功就写回 run/.camcache；
#   · 探测失败但还留着上一次的合法结果时，继续展示旧版本（不把可用的版本号变成「未知」）。
# 输出 <包名>|<展示版本>|<版本号>。仅当实时探测成功时才刷新缓存，两种调用者都不再各写一套。
xc_cam_pkg_cached() {
	_xccpc_cache="${MODDIR:-.}/run/.camcache"
	_xccpc_old=""
	_xccpc_new=""
	_xccpc_mt=""
	_xccpc_now=""
	if [ -s "$_xccpc_cache" ]; then
		_xccpc_old="$(head -n 1 "$_xccpc_cache" 2>/dev/null | tr -d '\r')"
		if ! xc_cam_tuple_parse "$_xccpc_old"; then
			_xccpc_old=""
		fi
	fi
	if [ -n "$_xccpc_old" ]; then
		_xccpc_mt="$(stat -c %Y "$_xccpc_cache" 2>/dev/null)"
		_xccpc_now="$(date +%s 2>/dev/null)"
		case "$_xccpc_mt:$_xccpc_now" in
			*[!0-9:]*) _xccpc_mt="" ;;
		esac
		if [ -n "$_xccpc_mt" ]; then
			_xccpc_age=$((_xccpc_now - _xccpc_mt))
			if [ "$_xccpc_age" -ge 0 ] && [ "$_xccpc_age" -lt 600 ]; then
				printf '%s' "$_xccpc_old"
				return 0
			fi
		fi
	fi
	_xccpc_new="$(xc_cam_pkg_version 2>/dev/null | head -n 1 | tr -d '\r')"
	if xc_cam_tuple_parse "$_xccpc_new"; then
		mkdir -p "${_xccpc_cache%/*}" 2>/dev/null
		_xccpc_tmp="${_xccpc_cache}.tmp.$$"
		if printf '%s' "$_xccpc_new" > "$_xccpc_tmp" 2>/dev/null && mv -f "$_xccpc_tmp" "$_xccpc_cache" 2>/dev/null; then
			rm -f "$_xccpc_tmp" 2>/dev/null
		fi
		printf '%s' "$_xccpc_new"
		return 0
	fi
	if [ -n "$_xccpc_old" ]; then
		printf '%s' "$_xccpc_old"
		return 0
	fi
	[ -n "$_xccpc_new" ] && printf '%s' "$_xccpc_new"
	return 1
}

# 判断包是否存在。xcamctl 里的同名实现已合并到这里，只此一份。
xc_pkg_exists() {
	# 同样不写调用方的 _p：旧版直接复用通用变量，嵌套调用会污染外层包名。
	_xpe_pkg="$1"
	[ -n "$_xpe_pkg" ] || return 1
	if xc_has_cmd pm; then
		if pm path "$_xpe_pkg" >/dev/null 2>&1; then return 0; fi
	fi
	for _xpe_d in /data/app/*"$_xpe_pkg"* /data/app/*/*"$_xpe_pkg"* /system/app/*"$_xpe_pkg"* /system/priv-app/*"$_xpe_pkg"*; do
		if [ -e "$_xpe_d" ]; then return 0; fi
	done
	# 最后尝试 pm list packages：少数 ROM 上 pm path 不返回，
	# 但包确实装着（只有这一条能判出来）。
	if xc_has_cmd pm; then
		if pm list packages 2>/dev/null | grep -q "package:$_xpe_pkg\$"; then return 0; fi
	fi
	return 1
}

# 相机 HAL 库指纹（只取存在的前几个，避免在慢设备上耗时过久）
# 输出：逗号分隔的 <basename>:<sha前12位>
xc_cam_hal_sig() {
	_hcs_out=""
	_hcs_n=0
	_hcs_seen=" "
	_hcs_pre="${XCAM_HAL_PREFIX:-}"
	[ "$_hcs_pre" = "/" ] && _hcs_pre=""
	# ⚠ 同时覆盖 lib 与 lib64：MIX 2S 实测 lib/ 512 个文件、lib64/ 623 个，
	# 但 camera.qcom.so 只在 lib/ 下 —— 只查 lib64 会完全找不到。
	# MTK 真机常把入口库放 /odm 或 mt*/mtkimpl 子目录，且入口本身可能是软链。
	# [ -f ] 会跟随软链，交给 sha256sum 对目标内容取指纹；不再用 -L 跳过软链。
	for _hcs_l in \
		"$_hcs_pre/vendor/lib64/hw/camera.qcom.so" \
		"$_hcs_pre/vendor/lib/hw/camera.qcom.so" \
		"$_hcs_pre/vendor/lib64/libcamxcore.so" \
		"$_hcs_pre/vendor/lib/libcamxcore.so" \
		"$_hcs_pre/odm/lib64/libcamxcore.so" \
		"$_hcs_pre/odm/lib/libcamxcore.so" \
		"$_hcs_pre/vendor/lib64/hw/camera.msm8998.so" \
		"$_hcs_pre/vendor/lib/hw/camera.msm8998.so" \
		"$_hcs_pre/vendor/lib64/libmtkcam3.so" \
		"$_hcs_pre/vendor/lib/libmtkcam3.so" \
		"$_hcs_pre"/vendor/lib64/hw/camera.mt*.so \
		"$_hcs_pre"/vendor/lib/hw/camera.mt*.so \
		"$_hcs_pre"/odm/lib64/hw/camera.mt*.so \
		"$_hcs_pre"/odm/lib/hw/camera.mt*.so \
		"$_hcs_pre"/vendor/lib64/mt*/libmtkcam_hw.so \
		"$_hcs_pre"/vendor/lib/mt*/libmtkcam_hw.so \
		"$_hcs_pre"/odm/lib64/mt*/libmtkcam_hw.so \
		"$_hcs_pre"/odm/lib/mt*/libmtkcam_hw.so \
		"$_hcs_pre"/vendor/lib64/mtkimpl/libmtkcam*.so \
		"$_hcs_pre"/vendor/lib/mtkimpl/libmtkcam*.so \
		"$_hcs_pre"/odm/lib64/mtkimpl/libmtkcam*.so \
		"$_hcs_pre"/odm/lib/mtkimpl/libmtkcam*.so \
		"$_hcs_pre/vendor/lib64/libmtkcam_hw.so" \
		"$_hcs_pre/vendor/lib/libmtkcam_hw.so" \
		"$_hcs_pre/odm/lib64/libmtkcam_hw.so" \
		"$_hcs_pre/odm/lib/libmtkcam_hw.so" ; do
		[ -f "$_hcs_l" ] || continue
		_hcs_bn="$(basename "$_hcs_l")"
		case "$_hcs_seen" in *" $_hcs_bn "*) continue ;; esac
		_hcs_h="$(xc_sha256 "$_hcs_l" 2>/dev/null)"
		[ -n "$_hcs_h" ] || continue
		_hcs_seen="$_hcs_seen$_hcs_bn "
		_hcs_out="$_hcs_out$_hcs_bn:$(printf '%s' "$_hcs_h" | cut -c1-12),"
		_hcs_n=$((_hcs_n + 1))
		[ "$_hcs_n" -ge 3 ] && break
	done
	# 泛 camera*.so 只是最后的兜底：已识别到平台专用入口时不再混入旧版兼容库。
	if [ "$_hcs_n" -eq 0 ]; then
		for _hcs_l in \
			"$_hcs_pre"/vendor/lib64/hw/camera*.so \
			"$_hcs_pre"/vendor/lib/hw/camera*.so \
			"$_hcs_pre"/odm/lib64/hw/camera*.so \
			"$_hcs_pre"/odm/lib/hw/camera*.so \
			"$_hcs_pre"/vendor/lib64/libmtkcam*.so \
			"$_hcs_pre"/vendor/lib/libmtkcam*.so \
			"$_hcs_pre"/odm/lib64/libmtkcam*.so \
			"$_hcs_pre"/odm/lib/libmtkcam*.so ; do
			[ -f "$_hcs_l" ] || continue
			_hcs_bn="$(basename "$_hcs_l")"
			case "$_hcs_seen" in *" $_hcs_bn "*) continue ;; esac
			_hcs_h="$(xc_sha256 "$_hcs_l" 2>/dev/null)"
			[ -n "$_hcs_h" ] || continue
			_hcs_seen="$_hcs_seen$_hcs_bn "
			_hcs_out="$_hcs_out$_hcs_bn:$(printf '%s' "$_hcs_h" | cut -c1-12)," 
			_hcs_n=$((_hcs_n + 1))
			[ "$_hcs_n" -ge 3 ] && break
		done
	fi
	printf '%s' "${_hcs_out%,}"
}

# 本机相机 HAL 是否带 legend LUT 成片调色通道：HAL 库里能查到 leica_m9_64.bin / leica_m3_64.bin 字面量。
# 只认 HAL 库，不认 /vendor/etc/camera 下的文件本身 —— 文件存在不代表 HAL 会查表。
xc_hal_has_legend_lut() {
	for _hal_lib in /vendor/lib64/hw/camera*.so /vendor/lib/hw/camera*.so \
	                /odm/lib64/hw/camera*.so /odm/lib/hw/camera*.so \
	                /vendor/lib64/hw/android.hardware.camera*.so /odm/lib64/hw/android.hardware.camera*.so \
	                /vendor/lib64/camera/*.so /vendor/lib/camera/*.so \
	                /odm/lib64/camera/*.so /odm/lib/camera/*.so \
	                /vendor/lib64/libcamx*.so /vendor/lib/libcamx*.so \
	                /vendor/lib64/libmtkcam*.so /vendor/lib/libmtkcam*.so \
	                /odm/lib64/libcamx*.so /odm/lib/libcamx*.so \
	                /odm/lib64/libmtkcam*.so /odm/lib/libmtkcam*.so \
	                /vendor/lib64/hw/com.qti.chi.override.so /vendor/lib/hw/com.qti.chi.override.so \
	                /odm/lib64/hw/com.qti.chi.override.so /odm/lib/hw/com.qti.chi.override.so ; do
		[ -f "$_hal_lib" ] || continue
		grep -qai 'leica_m9_64.bin' "$_hal_lib" 2>/dev/null && return 0
		grep -qai 'leica_m3_64.bin' "$_hal_lib" 2>/dev/null && return 0
	done
	return 1
}

# 徕卡档效果边界提示。status 与 apply 摘要共用：只在开了任一徕卡开关时输出。
# $1 是行首缩进（status 传空，apply 摘要传两个空格）。
# 两种结论：HAL 没有 legend LUT 通道 → 只有主题属性生效；
# M9/M3 被 safe 或 ENABLE_LIB=false 挡住 → 已跳过文件层（需要 lib）。
xc_leica_effect_notes() {
	_leica_prefix="${1:-}"
	_leica_any=0
	_leica_enh=0
	for _leica_k in ENABLE_LEICA_THEME ENABLE_LEICA_M9 ENABLE_LEICA_M3; do
		[ "$(xc_conf "$_leica_k" false)" = "true" ] || continue
		_leica_any=1
		case "$_leica_k" in
			ENABLE_LEICA_M9|ENABLE_LEICA_M3) _leica_enh=1 ;;
		esac
	done
	[ "$_leica_any" = "1" ] || return 0
	if xc_hal_has_legend_lut; then
		printf '%s徕卡通道   : 本机 HAL 带 legend LUT 调色通道\n' "$_leica_prefix"
	else
		printf '%s徕卡通道   : ⚠ 本机 HAL 无 legend LUT 调色通道，只有主题属性生效（M9/M3 不会有色彩效果）\n' "$_leica_prefix"
	fi
	if [ "$_leica_enh" = "1" ] && { [ "$(xc_conf RISK_LEVEL safe)" = "safe" ] || [ "$(xc_conf ENABLE_LIB false)" != "true" ]; }; then
		printf '%s徕卡文件层 : ⚠ 已跳过文件层（需要 lib）—— LUT 未写入，只有主题属性生效\n' "$_leica_prefix"
	fi
	return 0
}

# 相机配置指纹（camxoverridesettings.txt 等；用于判断固件有没有换过调参）
xc_cam_conf_sig() {
	_out=""
	_n=0
	# 后三个是 MIX 2S 固件里实测存在的配置：morpho_lowlight4.0*.xml 含 mergenumber
	# 与 y_nr_level/c_nr_level，按机型×摄像头×ISO 分档 —— 厂商真正控制夜景噪点的地方。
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
# 而不是猜一个填上去（猜错会按错误的 sensor 调参）。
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
	# 4) 兜底：模块自带的机型注册表。MIX 2S（polaris / Android 17 固件）三条探测全不中会报 unknown，
	# 而注册表里明明写着 IMX363。"识别不到"不是"不知道"，是明摆着的知识没用。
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

# --- 手工指定的 sensor 型号 ---
# 联发科机型把型号放在任何可读位置都没有：dumpsys、camera_config.xml、sysfs、注册表四条路实测全空，
# 只能按底尺寸反推、多颗同规格就列候选。让用户填一次比反复解释有用。空表对自动识别的机型无影响。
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

# --- LOFIC 能力探测（横向溢出积分电容）---
# 每像素多一个电容存溢出电荷，提高满阱容量 → 单帧保高光。
# com.xiaomi.sessionparams.enableLofic 是会话参数（App 建会话时传入），模块写不进去，
# 所以只做如实探测并报告（yes/maybe/no）。
# --- Morpho 低光配置运行时发现 ---
# 路径/标签/数值都不写死（写死等于只能用于实测过的那台机器），任何机型自己找文件、认标签、判当前值。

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

# 从设备自己的配置推导目标值：厂商已为本机每颗摄像头选好值，前摄 mergenumber=4
# 说明这台机器的 ISP 与热预算支持 4 帧 —— 设备自己给出的证据比任何外部数字可靠。
# 目标值 = 该标签在全部摄像头上的最大值；全是 1 = 没有证据 = 输出空（不动）。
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
					# 扫描式而非整行匹配：整行匹配要求标签独占一行，那是观察到的
					# 现象不是保证，换版本或改排版就静默失配。扫描式两种排版都成立。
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
	# 两个标签上限不同，因为"可跨摄像头程度"不同：
	#   mergenumber 是设备级能力（ISP 吞吐、热预算），某颗能跑 4 帧说明整机跑得动，
	#     上限取 4 —— 再多曝光时间线性增长，手抖风险明显上升。
	#   y_nr_level 是 sensor 特性：前摄 sensor 小、噪点多，厂商才给它更高降噪，
	#     直接套主摄会过度涂抹。上限取 5，依据是厂商自己在 adrc_high_1.xml 给主摄用过的值。
	case "$_tag" in
		mergenumber) [ "$_max" -gt 4 ] && _max=4 ;;
		y_nr_level)  [ "$_max" -gt 5 ] && _max=5 ;;
		*)           [ "$_max" -gt 5 ] && _max=5 ;;
	esac
	printf '%s' "$_max"
	return 0
}
# 查「夜景下限」：机型 → 世代 → 全局 逐级回落。MIX 2S 的实测值只作为它自己的条目，
# 别的机型落各自世代或全局保守值，不共用一台机器的结论。
# 用法: xc_night_floor <标签名> -> 数字，或空（该项不动）
xc_night_floor() {
	_tag="$1"
	_list="${MODDIR:-.}/config/night-floors.list"
	[ -f "$_list" ] || { printf ''; return 0; }
	_dev="$(xc_device_code 2>/dev/null)"
	_soc="$(xc_soc_series 2>/dev/null)"
	# 优先级：表里有明确条目 → 设备自己的配置推导 → 不动（没有 all:default 兜底）。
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
# 用于说明模块动了什么 / 没动什么 —— 不解释清楚，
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
# 需求来源：morpho 的 camera id 与 dumpsys 的 camera id 可能不是同一套编号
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
# 摄像头 ID -> 角色（主摄/超广角/长焦/前置）。morpho 按 <camera id="N"> 分档，
# 按角色名找 camera id 用。
# 判据按可靠度：
#   ① 物理指纹（facing/光圈/焦距/尺寸/像素阵列）全同 = 同一颗，先合并。
#      设备常把一颗摄像头暴露成多个逻辑 ID，不去重会误判角色。
#   ② 主摄 = 后摄里 sensor 面积最大那颗，面积读不到才退回光圈最快。
#   ③ 焦距明显短于主摄 -> 超广角；明显长于主摄 -> 长焦。前摄按 facing 判。
# 输出 id|角色|焦距|光圈；读不到标"未知"，不猜。
xc_cam_role_map() {
	_cams="$(xc_camera_list 2>/dev/null)"
	[ -n "$_cams" ] || return 1
	# 先按物理指纹去重，再判角色（真机实测教训见上方注释）
	printf '%s\n' "$_cams" | awk -F'|' -v cam_fields="$XC_CAMERA_FIELDS" '
		BEGIN {
			ncam = split(cam_fields, cam_name, " ")
			for (cam_k = 1; cam_k <= ncam; cam_k++) col[cam_name[cam_k]] = cam_k
		}
		function num(x) { return x + 0 }
		# 指纹必须列全：漏掉焦距时，f/2.4 的超广角(1.85mm) 与长焦(7.0mm)
		# 指纹相同，被并成一颗，长焦整个消失。像素阵列读不到时仍要求其它项全同。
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
			_id[n] = $(col["id"]); _f[n] = tolower($(col["facing"]))
			_a[n] = $(col["aperture"]); _fl[n] = num($(col["focal"]))
			_p[n] = $(col["physical"]); _x[n] = $(col["pixel"])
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
			# ---- ② 主摄判定：看 sensor 面积，不看光圈 ----
			# 厂商一定把最大的底放主摄。实测 xaga（Note 11T Pro, MTK）:
			#   id 0  f/1.89  5.43mm  7.40×5.60mm  面积 41.4 ← 108MP 主摄
			#   id 4  f/1.79  4.71mm  6.40×4.80mm  面积 30.7 光圈反而更快
			# 只看光圈的旧规则选了 id 4。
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
	#
	# 查表前先逐层剥前缀试一遍：tuning 表名可能带机型代号与模组厂
	# （vili_sunny_s5khm2_wide → vili_sunny_s5khm2 → sunny_s5khm2 → s5khm2），
	# 段数由厂商定，写死剥几层只对一台机器有效。
	# 每层先精确匹配，再退一步做「表里型号是查询串前缀」的匹配
	# （s5k5e9yx04 → S5K5E9，取最长命中，避免 ov16a1 抢在 ov16a1q 前）。
	_f="${MODDIR:-.}/config/sensors.list"
	[ -f "$_f" ] || return 1
	_try="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
	_i=0
	while [ -n "$_try" ]; do
		_r="$(awk -F'|' -v m="$_try" '
			/^[[:space:]]*#/ { next }
			NF < 2 { next }
			tolower($1) == m { print; exit }
		' "$_f" 2>/dev/null)"
		[ -n "$_r" ] && { printf '%s' "$_r"; return 0; }
		_r="$(awk -F'|' -v m="$_try" '
			/^[[:space:]]*#/ { next }
			NF < 2 { next }
			{ k = tolower($1); if (length(k) >= 5 && index(m, k) == 1 && length(k) > bl) { bl = length(k); out = $0 } }
			END { if (out != "") print out }
		' "$_f" 2>/dev/null)"
		[ -n "$_r" ] && { printf '%s' "$_r"; return 0; }
		_i=$((_i + 1))
		[ "$_i" -ge 4 ] && break
		case "$_try" in
			*_*) _try="${_try#*_}" ;;
			*) break ;;
		esac
	done
	return 0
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
# 文件名因机型和 Morpho 版本而异，写死只对一台机器有效：MIX 2S 是
# morpho_lowlight4.0.xml（外加 adrc_high 两份），别的机型可能是 5.0 或另起名字。
# 所以用通配符发现，不做假设。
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

# 全摄像头参数：id|位置|光圈|焦距|尺寸|像素阵列|ISO范围|硬件等级
# 只报主摄会误导 —— 一台机器 4~5 颗摄像头，规格各不相同。
# 来源按可靠度：dumpsys media.camera（Camera2 公有接口，即相机 App 实际看到的）
#   > 厂商 tuning 表文件名（每颗 sensor 独立标定，表名即型号）> 机型注册表（兜底）。
#
# provider 是惰性的：开机后没开过相机时 dumpsys 报 `Number of camera devices: 0`，
# 解析为空且不报错（同一份 dumpsys 的 events log 段仍有内容）。刷机后自检必撞这个。
# 所以：设备数为 0 先尝试拉起 provider 再取一次；成功就缓存到 run/lastcams（角色不会
# 天天变）；仍拿不到则回退缓存并在 stderr 标明是旧值。字段名跨版本有差异，用宽松
# 匹配，解析不到时原样打印匹配行，不谎报"没有"。
xc_camera_list() {
	xc_has_cmd dumpsys || return 1
	_cf="${MODDIR:-.}/run/lastcams"
	# 同一条命令里 xc_camera_list 会被 cams / status / night / 角色判定各调一次，
	# 每次都重跑 dumpsys media.camera（真机 382 KB、约 0.3 秒）是 status 慢的主因之一。
	# 用调用方 PID 做缓存键：$( ) 里 $$ 仍是父进程 PID，换一条命令就变，
	# 天然做到「同进程共享、换命令失效」。缓存文件与 lastcams 分开，
	# 不改变后者「上次成功读到的值」这个语义。
	_ccf="${MODDIR:-.}/run/camlist.cache"
	_ccp="${MODDIR:-.}/run/camlist.pid"
	if [ -f "$_ccf" ] && [ "$(cat "$_ccp" 2>/dev/null)" = "$$" ]; then
		cat "$_ccf" 2>/dev/null
		return 0
	fi
	# 落临时文件：dumpsys media.camera 可达几百 KB，外部 printf 会 E2BIG
	_tf="${MODDIR:-.}/run/.mcdump.$$"
	dumpsys media.camera > "$_tf" 2>/dev/null
	# 设备数为 0 时尝试唤醒后再取一次（provider 惰性启动）
	if grep -qE '^[[:space:]]*Number of camera devices:[[:space:]]*0[[:space:]]*$' "$_tf"; then
		# 尝试拉起 provider：不同版本命令不同，逐个试，失败无害
		if xc_has_cmd cmd; then
			cmd media.camera 2>/dev/null >/dev/null
		fi
		if xc_has_cmd service; then
			service check media.camera 2>/dev/null >/dev/null
		fi
		sleep 1 2>/dev/null
		dumpsys media.camera > "$_tf" 2>/dev/null
	fi
	_out="$(cat "$_tf" | awk -v cam_fields="$XC_CAMERA_FIELDS" '
		BEGIN {
			cam_n = split(cam_fields, cam_name, " ")
			if (cam_n < 1) exit 2
		}
		# dumpsys 给的是 float32 原始值（1.88999999），在解析层统一取两位小数，
		# 下游（cams / night / 角色映射）不用各管一遍。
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
		function trim(s) {
			gsub(/^[ \t]+/, "", s)
			gsub(/[ \t]+$/, "", s)
			return s
		}
		function flush() {
			if (!active) return
			# 输出列序只跟字段表走；这里只负责把解析变量对应到字段名。
			cv["id"] = id; cv["facing"] = face
			cv["aperture"] = r2(ap); cv["focal"] = r2(fl)
			cv["physical"] = r2pair(psz); cv["pixel"] = px
			cv["iso"] = iso; cv["level"] = lvl; cv["rolling"] = rs
			cv["ae"] = ae; cv["hyper"] = hf
			line = ""
			for (cam_k = 1; cam_k <= cam_n; cam_k++)
				line = line (cam_k > 1 ? "|" : "") cv[cam_name[cam_k]]
			printf "%s\n", line
		}
		# 显式 ID（一般出现在每个摄像头块里、Facing 之前）
		/^[ \t]*Camera[ \t]+ID[ \t]*:/ {
			v = $0; sub(/.*:[ \t]*/, "", v); pend = v
			next
		}
		# 用 Facing 分块，不认分节标题：标题格式跨 Android 版本变化大，
		# 实测设备上 `Camera N information:` 根本不匹配，解析结果全空且不报错。
		# Facing 每个摄像头块必有；Camera ID 读到就用，读不到按出现顺序编号。
		/^[ \t]*Facing[ \t]*:/ {
			flush()
			n++
			if (pend != "") { id = pend; pend = "" } else { id = n - 1 }
			v = $0; sub(/.*:[ \t]*/, "", v); face = v
			ap=""; fl=""; psz=""; px=""; iso=""; lvl=""; rs=""; ae=""; hf=""
			active = 1
			next
		}
		# 两种排版都认：
		#   (a) Android 10 实测（MIX 2S）：字段名一行，值在下一行方括号里
		#   (b) 旧版/厂商 ROM：字段名与值同行  `Available apertures: [1.8]`
		# 判据必须是「冒号紧跟方括号」—— 字段名行里的 float[1] 是类型不是值，
		# 按「行里含 [」取会把类型当值，光圈会变成 "1"。
		# want 不与 Camera ID 的 pend 共用：同名变量互相踩且不报错。
		/^[ \t]*(Available|android\.)/ && /:[ \t]*\[/ {
			v = $0
			sub(/^[^:]*:[ \t]*\[/, "", v); sub(/\].*$/, "", v)
			v = trim(v)
			# 字段名忽略大小写：旧排版写的是小写 apertures，
			# 只匹配大写会静默漏掉光圈。
			_l = tolower($0)
			if      (_l ~ /apertures/)                            ap  = v
			else if (_l ~ /focal ?lengths/)                       fl  = v
			else if (_l ~ /physical ?size/)                       psz = v
			else if (_l ~ /pixel ?array ?size/)                   px  = v
			else if (_l ~ /sensitivity ?range/)                   iso = v
			else if (_l ~ /rollingShutterSkew/)                   rs  = v
			else if (_l ~ /aeAvailableModes/)                     ae  = v
			else if (_l ~ /hyperfocalDistance/)                   hf  = v
			want = ""
			next
		}
		# 字段名行 → 记住下一个方括号行属于哪个字段（顺序必须在这一条之后）
		/^[ \t]*(Available apertures[ \t]*:|android\.lens\.info\.availableApertures)/        { want = "ap";  next }
		/^[ \t]*(Available focal lengths[ \t]*:|android\.lens\.info\.availableFocalLengths)/ { want = "fl";  next }
		/^[ \t]*(Physical size[ \t]*:|android\.sensor\.info\.physicalSize)/                  { want = "psz"; next }
		/^[ \t]*(Pixel array size[ \t]*:|android\.sensor\.info\.pixelArraySize)/             { want = "px";  next }
		/^[ \t]*(Sensitivity range[ \t]*:|android\.sensor\.info\.sensitivityRange)/          { want = "iso"; next }
		/^[ \t]*android\.sensor\.rollingShutterSkew[ \t]*\(/ { want = "rs"; next }
		/^[ \t]*android\.control\.aeAvailableModes[ \t]*\(/   { want = "ae"; next }
		/^[ \t]*android\.lens\.info\.hyperfocalDistance[ \t]*\(/ { want = "hf"; next }
		# (a) 值行：只在刚出现过字段名时才取值，否则会误吃别的方括号行
		want != "" && /^[ \t]*\[/ {
			v = $0
			sub(/^[ \t]*\[/, "", v); sub(/\].*$/, "", v)
			v = trim(v)
			if      (want == "ap")  ap  = v
			else if (want == "fl")  fl  = v
			else if (want == "psz") psz = v
			else if (want == "px")  px  = v
			else if (want == "iso") iso = v
			else if (want == "rs")  rs  = v
			else if (want == "ae")  ae  = v
			else if (want == "hf")  hf  = v
			want = ""
			next
		}
		# 新摄像头块开始 → 清掉挂起状态，避免跨块错配
		/^[ \t]*Facing[ \t]*:/ { want = ""; wantface = 0 }
		# 外接 USB 摄像头：Facing 写的是 Front，只有 android.lens.facing 写 EXTERNAL。
		# 实测 REDMI K100 Pro Max 的 id 7/8 metadata 只有 42 项（正常 420+），
		# 不排掉会被算成两颗前置，数量报多。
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
		# supportedHardwareLevel 是数值/文本枚举，值在下一行：
		#     android.info.supportedHardwareLevel (150000): byte[1]
		#       [3 ]   或   [FULL ]
		# 两种形态都要认：只认数字时文本匹配不上，wantlvl 还挂着，
		# 后续无关数值行会被当成等级吃掉 —— 实测 MIX 2S 五颗全报 LEGACY，实际 FULL。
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
			if (name == "EXTERNAL") face = "external"
			wantlvl = 0
			next
		}
		# 标记挂着但下一行不是值 → 撤销，别挂到后面无关的数值行上
		wantlvl && !/^[ \t]*\[/ {
			wantlvl = 0
		}
		END { flush() }
	' "$_tf")"
	rm -f "$_tf" 2>/dev/null

	# 拿到了 -> 更新缓存（只写模块自己的 run/，不碰系统）
	if [ -n "$_out" ]; then
		_d="$(dirname "$_cf" 2>/dev/null)"
		[ -d "$_d" ] || mkdir -p "$_d" 2>/dev/null
		printf '%s\n' "$_out" > "$_cf" 2>/dev/null
		# 进程内缓存：同一条命令里后续调用直接命中，避免重复解析 382 KB 的 dumpsys
		printf '%s\n' "$_out" > "$_ccf" 2>/dev/null
		printf '%s\n' "$$" > "$_ccp" 2>/dev/null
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
# 来源：实测清单（2026-10）。
#   LOFIC 机型：小米17 Pro / 小米17 Pro Max / 小米17 Ultra / 小米18 Pro Max
#
# ⚠ 基础版小米17（pudding/nezha）不在这份清单里 —— 不要误标。
#   同一代里只有 Pro 以上才带 LOFIC，这正是需要按机型逐条记的原因。
#
# 格式：匹配方式|匹配值|机型名
#   code = 匹配 ro.product.device（最可靠）
#   name = 匹配 ro.product.model / ro.product.marketname（大小写不敏感）
#
# 单独一张表而不写进注册表的原因：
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
	_dev="$(xc_gp ro.product.device 2>/dev/null)"
	_mdl="$(xc_gp ro.product.model 2>/dev/null) $(xc_gp ro.product.marketname 2>/dev/null | tr 'A-Z' 'a-z')"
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
# 两个工具共用同一份清单，保证对「本机有哪些相机库」给出一致答案。
# 新增模式只改这里。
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
	_cpkg="${_cam%%\|*}"
	_crest="${_cam#*\|}"
	_cver="${_crest%%\|*}"
	printf 'model=%s(%s);platform=%s;soc=%s;tier=%s;miui=%s;android=%s;sdk=%s;cam=%s@%s;hal=%s;lib=%s;conf=%s;sensor=%s' \
		"$(xc_gp ro.product.model 2>/dev/null)" \
		"$(xc_gp ro.product.device 2>/dev/null)" \
		"$(xc_gp ro.board.platform 2>/dev/null)" \
		"$(xc_soc_series)" \
		"$(xc_device_tier)" \
		"$(xc_gp ro.miui.ui.version.name 2>/dev/null)" \
		"$(xc_gp ro.build.version.release 2>/dev/null)" \
		"$(xc_gp ro.build.version.sdk 2>/dev/null)" \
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

# 一轮 apply 的期望属性清单。只记名单还不够：关机后内存里的值没了，
# run/applied_props.txt 却仍留着上一轮的原值，所以必须在同一轮把“这轮不再
# 需要、但上一轮改过”的键恢复并从账本里划掉，下次开机才不会复活。
xc_desired_props_begin() {
	XC_DESIRED_PROPS="${MODDIR:-.}/run/.desired_props.$$"
	if : > "$XC_DESIRED_PROPS" 2>/dev/null; then
		export XC_DESIRED_PROPS
		return 0
	fi
	XC_DESIRED_PROPS=""
	xc_warn "无法建立本轮属性清单，跳过属性撤销"
	return 1
}

xc_desired_props_mark() {
	[ -n "${XC_DESIRED_PROPS:-}" ] || return 0
	printf '%s=%s\n' "$1" "$2" >> "$XC_DESIRED_PROPS" 2>/dev/null
}

# 与 applied_props.txt 对账：只有本轮仍被某个档位要求的键保留目标值。
# 恢复失败的条目留在账本里，下次再试，不能报成功之后把它忘掉。
xc_desired_props_reconcile() {
	[ -n "${XC_DESIRED_PROPS:-}" ] || return 0
	_xdp_ledger="$(xc_prop_path)"
	_xdp_tmp="${_xdp_ledger}.tmp.$$"
	_xdp_restored=0
	_xdp_failed=""
	if [ -f "$_xdp_ledger" ]; then
		: > "$_xdp_tmp" || { rm -f "$XC_DESIRED_PROPS"; unset XC_DESIRED_PROPS; return 1; }
		while IFS= read -r _xdp_line || [ -n "$_xdp_line" ]; do
			[ -n "$_xdp_line" ] || continue
			# 按 key 对账：账本记的是原值，期望清单记的是目标值，两者本来就不相等。
			if grep -qF "${_xdp_line%%=*}=" "$XC_DESIRED_PROPS" 2>/dev/null; then
				printf '%s\n' "$_xdp_line" >> "$_xdp_tmp"
				continue
			fi
			_xdp_key="${_xdp_line%%=*}"
			_xdp_val="${_xdp_line#*=}"
			if [ -z "$_xdp_val" ]; then
				resetprop --delete "$_xdp_key" </dev/null 2>/dev/null
			else
				resetprop -n "$_xdp_key" "$_xdp_val" </dev/null 2>/dev/null
			fi
			if [ "$(xc_gp "$_xdp_key" </dev/null 2>/dev/null)" = "$_xdp_val" ]; then
				_xdp_restored=$((_xdp_restored + 1))
			else
				_xdp_failed="$_xdp_failed $_xdp_key"
				printf '%s\n' "$_xdp_line" >> "$_xdp_tmp"
			fi
		done < "$_xdp_ledger"
		mv -f "$_xdp_tmp" "$_xdp_ledger" 2>/dev/null || rm -f "$_xdp_tmp"
	fi
	rm -f "$XC_DESIRED_PROPS"
	unset XC_DESIRED_PROPS
	# 日志函数可能从 stdin 读内容，必须放在 while 之外，否则会吞掉账本后续行。
	[ "$_xdp_restored" -gt 0 ] && xc_info "本轮已撤销不再需要的属性: $_xdp_restored 条"
	[ -z "$_xdp_failed" ] || xc_warn "以下属性撤销失败，已保留账本:$_xdp_failed"
	return 0
}

xc_setprop() {
	# xc_setprop KEY VALUE   —— 幂等注入 + 记账
	# 调用方可读 XC_PROP_RESULT：changed=旧值不同且写后核对成功，same=旧值已是目标，
	# missing=prop-if-exists 未命中，failed=命令缺失/写入后核对失败。结果只描述本次调用。
	XC_PROP_RESULT=failed
	_key="$1"; _val="$2"
	if ! xc_has_cmd resetprop; then
		xc_warn "resetprop 不存在，跳过属性 $_key"
		command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit failed command_missing unknown unknown
		return 1
	fi
	_old="$(xc_gp "$_key" 2>/dev/null)"
	_xd_b="$(xc_detail_encode "$_old")"
	# 记账：第一次注入前记录原值
	_pf="$(xc_prop_path)"
	if ! grep -qE "^${_key}=" "$_pf" 2>/dev/null; then
		printf '%s=%s\n' "$_key" "$_old" >> "$_pf"
	fi
	# -n 直接改内存属性区，绕开 property_service；不带 -n 那条路会走 __system_property_set，
	# 而 property_service 对 persist.* 会异步写 /data/property/persistent_properties —— 那是真落盘：
	# 重启不清、模块卸载也不还原。早期阶段（XC_PROP_NO_FALLBACK=1）宁可不生效也不能把值写进磁盘，
	# 因为那时 HAL 只需要内存里的值；boot 阶段保持原退化行为，出问题时用户还能从日志看出走了哪条路。
	resetprop -n "$_key" "$_val" 2>/dev/null || {
		if [ "${XC_PROP_NO_FALLBACK:-0}" = "1" ]; then
			:   # 不降级，交给下面统一的失败分支记一条 prop fail
		else
			resetprop "$_key" "$_val" 2>/dev/null
		fi
	}
	if [ "$(xc_gp "$_key" 2>/dev/null)" = "$_val" ]; then
		xc_desired_props_mark "$_key" "$_val"
		if [ "$_old" = "$_val" ]; then
			XC_PROP_RESULT=same
			xc_debug "prop same $_key=$_val（已是目标值，本次没有值变化）"
		else
			XC_PROP_RESULT=changed
			xc_debug "prop ok  $_key=$_val (was: ${_old:-<unset>})"
		fi
		_xd_a="$(xc_detail_encode "$(xc_gp "$_key" 2>/dev/null)")"
		command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit "$XC_PROP_RESULT" "$XC_PROP_RESULT" "$_xd_b" "$_xd_a"
		return 0
	fi
	xc_warn "prop fail $_key=$_val"
	_xd_a="$(xc_detail_encode "$(xc_gp "$_key" 2>/dev/null)")"
	command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit failed verify_failed "$_xd_b" "$_xd_a"
	return 1
}

# xc_setprop_if_exists —— 本机已存在才写。MTK 侧没有公开键名清单
# （persist.vendor.mtk.camera.* 只在内部文档里且随平台变化），往不存在的键塞值不报错也不生效，
# 事后看日志还以为调过了。先 xc_gp 确认存在再写，写前记账可精确回滚。
xc_setprop_if_exists() {
	_key="$1"; _val="$2"
	_cur="$(xc_gp "$_key" 2>/dev/null)"
	if [ -z "$_cur" ]; then
		XC_PROP_RESULT=missing
		xc_debug "prop skip $_key（本机不存在此属性，未编造写入）"
		command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit missing prop_absent unset unset
		return 2          # 2 = 跳过（区别于 1 = 失败）
	fi
	xc_setprop "$_key" "$_val"
}

# xc_setprop_soft —— 属性不存在也写，但只写内存（resetprop）。
# 实测逼出来的：safe-runtime 档 14 条全用 if-exists，在 MIX 2S 上一条都没写进去 ——
# persist.vendor.camera.* 是 HAL 自己读的运行时配置，系统里本来不存在。
# resetprop 只改内存属性区、不碰磁盘，重启即消失，HAL 读不到就用内置默认值，最坏是白写一条。
xc_setprop_soft() {
	_key="$1"; _val="$2"
	_cur="$(xc_gp "$_key" 2>/dev/null)"
	if [ "$_cur" = "$_val" ]; then
		xc_desired_props_mark "$_key" "$_val"
		XC_PROP_RESULT=same
		xc_debug "prop same $_key=$_val（已是目标值，无需写入）"
		_xd_s="$(xc_detail_encode "$_cur")"
		command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit same same "$_xd_s" "$_xd_s"
		return 0
	fi
	xc_setprop "$_key" "$_val"
}

# xc_camera2_caps —— Camera2 硬件能力探测，决定"用 GCam 拿 HDR+ 画质"走不走得通。
# FULL/LEVEL_3 能拿 RAW 与逐帧控制，LIMITED 可能退化成单帧 YUV，LEGACY 基本没戏。
# dumpsys 排版随版本变，读不到就明确输出 unknown，不猜。
xc_camera2_caps() {
	# 硬件等级：先读 dumpsys 再退属性。顺序不能反 —— 原实现只查 ro.camera.hardware.level，
	# 这两条非标准属性绝大多数机型没有，实测 xaga 的 dumpsys 每颗都写 LIMITED、属性一条没有，
	# 于是 status 报 unknown 而 cams 报 LIMITED，同一台机器两个说法。
	# 两种排版都认：`Hardware level: LIMITED`，`android.info.supportedHardwareLevel (…): byte[1]`（值在下一行）。
	_lvl=""
	# dumpsys media.camera 一次就够：下面三项都从这份输出里取。
	# 三项共用这一份输出，避免重复跑 dumpsys（一次约 380 KB）。
	_tf2="${MODDIR:-.}/run/.mcdump2.$$"
	if xc_has_cmd dumpsys; then
		dumpsys media.camera > "$_tf2" 2>/dev/null
	fi
	if [ -s "$_tf2" ]; then
		_lvl="$(grep -m1 -E '(Hardware level|Info supported hardware level)[[:space:]]*:' "$_tf2" \
			| sed -e 's/.*:[[:space:]]*//' -e 's/[[:space:]]*$//')"
		if [ -z "$_lvl" ]; then
			_lvl="$(grep -A1 -m1 -E 'android\.info\.supportedHardwareLevel' "$_tf2" \
				| tail -n 1 \
				| sed -e 's/[][[:space:]]//g')"
		fi
	fi
	[ -z "$_lvl" ] && _lvl="$(xc_gp ro.camera.hardware.level 2>/dev/null)"
	[ -z "$_lvl" ] && _lvl="$(xc_gp persist.vendor.camera.hardware.level 2>/dev/null)"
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

	# RAW：看能力列表里到底有没有 RAW，不是"整段 dump 出现过 RAW 这个词"。
	# 原实现 grep -m1 'RAW|BACKWARD_COMPATIBLE|availableCapabilities' 有三处错：
	# 命中的是哪颗摄像头不确定（前摄通常不支持）、RAW10/RAW12 这类输出格式名也含 RAW、只看第一行。
	# 键名行只写类型 byte[9]，真列表在下一行，要先定位键名行再取下一行。
	_raw="unknown"
	if [ -s "$_tf2" ]; then
		_d="$(grep -A1 -m1 -E 'android\.request\.availableCapabilities' "$_tf2" \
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

	# 相机 ID 数：权威来源是 dumpsys 开头那句 `Number of camera devices: N`（与 xc_camera_count_logical 同源）。
	# 不能改数 `Camera [0-9]+`：真机 dumpsys 里没有这种行，数出来永远是 unknown。
	_n="unknown"
	if [ -s "$_tf2" ]; then
		_c="$(grep -m1 -E 'Number of camera devices:' "$_tf2" \
			| sed -e 's/.*:[[:space:]]*//' -e 's/[[:space:]]*$//')"
		# 拿不到就退回按设备块计数（不同 ROM 的排版差异很大，两条路都留着）
		if [ -z "$_c" ]; then
			_c="$(grep -cE '^[[:space:]]*(Camera device [0-9]+|Device [0-9]+ maps to)' "$_tf2" 2>/dev/null)"
		fi
		[ -n "$_c" ] && [ "$_c" -gt 0 ] 2>/dev/null && _n="$_c"
	fi
	rm -f "$_tf2" 2>/dev/null
	printf ';ids=%s' "$_n"
}

# 冲突与兼容性防护：全都只读探测，不改任何东西。

# --- 1) 这个目录能不能真的写 ---
# /vendor 常是 EROFS 只读，而只读挂载点上权限位往往仍显示可写，所以真创建一个探测文件再删。
# 返回：0=可写 1=不可写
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

# 挂载类型（诊断报告用，说明写不进去的原因）
xc_mount_opts() {
	_dir="$1"
	awk -v d="$_dir" '$2 == d { print $4; exit }' /proc/mounts 2>/dev/null
}

# --- 2) 幂等性护栏 ---
# 唯一能真把系统配置搞坏的操作是重复改同一个文件：追加型补丁每开一次机多一行，几轮就烂。
# 改前记状态，改后核对：行数不能增长、文件不能变成 0 字节。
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

# --- 3) 与其他模块/组件的冲突检测 ---
# 相机是冲突最密集的地方：另一个相机模块、GCam lib patcher、LSPosed 相机 hook 都可能改
# 同一批文件或属性，两方同时写结果不可预期。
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

		# 该模块是否也碰相机（只要碰就可能冲突，不限于同一个键）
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

	# c) 相机相关属性被别的模块改过（对比记账里的原值）
	_pf="$(xc_prop_path)"
	if [ -f "$_pf" ]; then
		while IFS= read -r _line; do
			case "$_line" in ''|'#'*) continue ;; esac
			_k="${_line%%=*}"; _orig="${_line#*=}"
			_cur="$(xc_gp "$_k" 2>/dev/null)"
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

# 把冲突候选的原始理由翻成可定位的中文，并保留信号强弱。模块命中只是启发式候选：
# 同名/描述提到相机不等于实际争抢同一个键，不能写成已确认冲突，也不能静默丢掉。
xc_conflict_reason_text() {
	case "$1" in
		"modifies camera files")
			printf '模块文件树含 camera/libcamx 等相机相关路径（仅路径关联，未比对具体键）' ;;
		"sets camera properties")
			printf '脚本或 .prop 文本含相机属性名（仅文本命中，未核对是否实际设置）' ;;
		"describes itself as camera-related")
			printf '仅 module.prop 的自我介绍提到相机（最弱信号，可能误报）' ;;
		*) printf '%s' "$1" ;;
	esac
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

# 原子写文件 + 备份
xc_backup_file() {
	# xc_backup_file <abs_path> —— 备份到 run/backup/<时间戳>/，用镜像树保留原始路径
	# （把 / 替换成 _ 无法反解）。变量名必须与调用方区分：本函数曾与 xc_write_atomic 共用 _src/_dst，
	# shell 变量是全局的，于是对方的 cp 变成"把原文件复制到备份目录"却返回成功，
	# 所有 file| / xml-floor| 补丁静默失效。POSIX sh 没有 local，跨函数复用变量名就是地雷。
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

# 只读取证：与 xc_patch_override 的两种识别形式一致，返回编码后的真实值。
xc_patch_probe_encoded() {
	_xdp_f="$1"; _xdp_k="$2"
	[ -r "$_xdp_f" ] || { printf 'unknown'; return 0; }
	if grep -qE "name=\"${_xdp_k}\"" "$_xdp_f" 2>/dev/null; then
		_xdp_v="$(sed -nE 's#.*name="'"${_xdp_k}"'"[^>]*value="([^"]*)".*#\1#p' "$_xdp_f" 2>/dev/null | head -n 1)"
		[ -n "$_xdp_v" ] && { xc_detail_encode "$_xdp_v"; return 0; }
		grep -qE 'value="[^"]*"' "$_xdp_f" 2>/dev/null && { printf 'empty'; return 0; }
		printf 'unknown'; return 0
	fi
	if grep -qE "^[[:space:]]*${_xdp_k}=" "$_xdp_f" 2>/dev/null; then
		_xdp_v="$(grep -m1 -E "^[[:space:]]*${_xdp_k}=" "$_xdp_f" 2>/dev/null | cut -d= -f2- | tr -d '\r')"
		xc_detail_encode "$_xdp_v"; return 0
	fi
	printf 'unset'
}

# XML/文本配置补丁：只改值不动结构，改前必备份。override 表格式 <file_glob>|<key>|<value>
xc_patch_override() {
	# xc_patch_override <base_dir> <glob> <key> <value>
	#
	# 三道防护：写前实测目录可写（/vendor 常 EROFS，裸写会失败甚至损坏文件）、
	# 改前记状态改后核对、全程 .tmp 原子替换。
	# 返回 0 表示至少一个文件写入成功；XC_PATCH_RESULT 另报 changed/same/missing/failed，
	# 供 apply 账本区分「真的改了值」与「无需改动」，不再从是否返回来猜。
	XC_PATCH_RESULT=failed
	_bdir="$1"; _glob="$2"; _key="$3"; _val="$4"

	# 防护 1：只读分区直接放弃（并明确告知原因，不静默失败）
	if ! xc_can_write "$_bdir"; then
		xc_warn "目录只读，跳过 file| 补丁: $_bdir"
		xc_warn "  （挂载选项: $(xc_mount_opts "$_bdir")；这类机型请改用 prop| 指令，属性不受只读分区限制）"
		command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit failed directory_readonly unknown unknown
		return 1
	fi

	_hit=0
	_xc_changed=0; _xc_same=0; _xc_missing=0; _xc_failed=0
	for _f in "$_bdir"/$_glob; do
		[ -f "$_f" ] || continue
		XC_DETAIL_TARGET="$_f"; XC_DETAIL_SUBKEY="$_key"; XC_DETAIL_WANT="$(xc_detail_encode "$_val")"
		_xd_old="$(xc_patch_probe_encoded "$_f" "$_key")"
		# 防护 2 前半：记录改动前状态
		_before="$(xc_stat_sig "$_f")"
		_tmp="$_f.xcam.tmp"
		if grep -qE "name=\"${_key}\"" "$_f" 2>/dev/null; then
			# <Setting name="KEY" value="OLD"/> 形式
			sed -E "s#(name=\"${_key}\"[^>]*value=\")[^\"]*#\1${_val}#" "$_f" > "$_tmp" 2>/dev/null
		elif grep -qE "^[[:space:]]*${_key}=" "$_f" 2>/dev/null; then
			# 原值已经等于目标值就不写：写一遍是空操作，却会让「生效 N 条」虚高，
			# 用户会以为改成功了某些一直是默认值的东西。fast-camera 的四个日志键
			# （logPerfInfoMask/logInfoMask/logWarningMask/overrideLogLevels）在原厂文件里
			# 本来就是 0/0/0/7，这条路径不写也不计数。
			# 取原值用 cut -d= -f2- 而不是 sed，因为键名里的点号是正则特殊字符。
			_old="$(grep -m1 -E "^[[:space:]]*${_key}=" "$_f" 2>/dev/null | cut -d= -f2- | tr -d '\r')"
			if [ "$_old" = "$_val" ]; then
				xc_info "已是目标值，跳过: $_key=$_val @ $_f"
				_xc_same=$((_xc_same + 1))
				command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit same same "$_xd_old" "$_xd_old"
				continue
			fi
			# key=value 形式（camxoverridesettings.txt 风格）
			sed -E "s#^[[:space:]]*${_key}=.*#${_key}=${_val}#" "$_f" > "$_tmp" 2>/dev/null
		else
			# 不存在则追加（仅对 key=value 形式安全）
			case "$_f" in
				*.xml|*.json) xc_debug "skip append (xml/json): $_key @ $_f"; _xc_missing=$((_xc_missing + 1)); rm -f "$_tmp"; command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit missing key_absent "$_xd_old" "$_xd_old"; continue ;;
			esac
			# 幂等保护：追加前确认文件末尾没有同名键（防止重复开机后堆积）
			if tail -n 20 "$_f" 2>/dev/null | grep -qE "^[[:space:]]*${_key}="; then
				xc_debug "键已存在（尾部分支），跳过追加: $_key @ $_f"
				_xc_missing=$((_xc_missing + 1))
				command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit missing key_absent "$_xd_old" "$_xd_old"
				rm -f "$_tmp"; continue
			fi
			cp -f "$_f" "$_tmp" && printf '\n%s=%s\n' "$_key" "$_val" >> "$_tmp"
		fi
		# name="KEY" value="..." 分支原先无论是否同值都重写。直接比目标内容与原文件，
		# 相同就是同值，不产生写入，也不能记成改值。
		if [ -s "$_tmp" ] && cmp -s "$_tmp" "$_f"; then
			xc_info "已是目标值，跳过: $_key=$_val @ $_f"
			_xc_same=$((_xc_same + 1))
			command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit same same "$_xd_old" "$_xd_old"
			rm -f "$_tmp" 2>/dev/null
			continue
		fi
		if [ -s "$_tmp" ] && xc_write_atomic "$_tmp" "$_f"; then
			# 防护 2 后半：核对改完的文件是否健康
			if xc_verify_patch "$_f" "$_before"; then
				xc_info "patch $_key=$_val -> $_f"
				_hit=$((_hit + 1))
				_xc_changed=$((_xc_changed + 1))
				_xd_new="$(xc_patch_probe_encoded "$_f" "$_key")"
				command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit changed changed "$_xd_old" "$_xd_new"
			else
				xc_err "补丁自检未通过，已回滚该文件: $_f"
				_xc_failed=$((_xc_failed + 1))
				_xd_new="$(xc_patch_probe_encoded "$_f" "$_key")"
				command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit failed verify_failed "$_xd_old" "$_xd_new"
			fi
		else
			xc_warn "写入失败（可能分区只读或空间不足）: $_f"
			_xc_failed=$((_xc_failed + 1))
			_xd_new="$(xc_patch_probe_encoded "$_f" "$_key")"
			command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit failed write_failed "$_xd_old" "$_xd_new"
		fi
		rm -f "$_tmp" 2>/dev/null
	done
	if [ "$_xc_failed" = "0" ] && [ "$_xc_changed" = "0" ] && [ "$_xc_same" = "0" ] && [ "$_xc_missing" = "0" ]; then
		command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit missing glob_no_match unknown unknown
	fi
	# 同一指令可能匹配多份文件：只要有一份写/自检失败，整条就不能报成功；
	# 失败优先于已改值，避免「部分写坏 + 部分成功」被聚合成 changed 掩盖。
	if [ "$_xc_failed" -gt 0 ]; then
		XC_PATCH_RESULT=failed
	elif [ "$_xc_changed" -gt 0 ]; then
		XC_PATCH_RESULT=changed
	elif [ "$_xc_same" -gt 0 ]; then
		XC_PATCH_RESULT=same
	elif [ "$_xc_missing" -gt 0 ]; then
		XC_PATCH_RESULT=missing
	else
		# 目录存在但通配符一个文件都没匹配到：这是本机缺项，不是写入失败。
		XC_PATCH_RESULT=missing
	fi
	[ "$_hit" -gt 0 ]
}

# XML 标签补丁 —— 语义是「抬高到至少 N」，不是「设为 N」。
#
# morpho_lowlight4.0.xml 按 机型 > 摄像头 > ISO 分段：<mergenumber> 帧数、<y_nr_level> 降噪、
# <sharpness> 锐化、<spike_noise_level> 亮噪点抑制。实测 MIX 2S 主摄全 ISO 档
# mergenumber=1、y_nr_level=1，前摄却是 mergenumber=2~4、y_nr_level=4~12 ——
# 无脑设成 2 是把好配置改坏，必须"现值 < N 才抬"。只在本机型 <device name="X"> 段内生效。
xc_patch_xml_floor() {
	# xc_patch_xml_floor <file> <device> <tag> <min_value> [camera_id]
	# 第 5 参数省略/all = 全部摄像头，0/1/2… = 只改该 camera id。
	XC_PATCH_RESULT=failed
	_f="$1"; _dev="$2"; _tag="$3"; _min="$4"; _cam="${5:-}"
	[ -f "$_f" ] || { XC_PATCH_RESULT=missing; return 1; }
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
	XC_DETAIL_TARGET="$_f"; XC_DETAIL_SUBKEY="${_tag}@${_cam:-all}"; XC_DETAIL_WANT="$(xc_detail_encode ">= $_min")"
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
		XC_PATCH_RESULT=same
		xc_debug "xml $_tag 已不低于 $_min，无需改动: $_f"
		rm -f "$_tmp" 2>/dev/null
		command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit same floor_satisfied unknown unknown
		return 0
	fi
	if [ "$_rc" != "0" ] || [ ! -s "$_tmp" ]; then
		xc_warn "XML 补丁生成失败（awk 返回 $_rc）: $_f"
		rm -f "$_tmp" 2>/dev/null
		command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit failed patch_generate_failed unknown unknown
		return 1
	fi
	if xc_write_atomic "$_tmp" "$_f" && xc_verify_patch "$_f" "$_before"; then
		XC_PATCH_RESULT=changed
		xc_info "xml $_tag 抬高到 >= $_min: $_f"
		rm -f "$_tmp" 2>/dev/null
		command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit changed floor_raised unknown unknown
		return 0
	fi
	xc_err "XML 补丁自检未通过（已从备份还原）: $_f"
	rm -f "$_tmp" 2>/dev/null
	command -v xc_detail_emit >/dev/null 2>&1 && xc_detail_emit failed verify_failed unknown unknown
	return 1
}

# 熔断器
xc_fuse_file() { printf '%s' "${MODDIR:-.}/run/fuse.count"; }

xc_fuse_trip() {
	# ENABLE_FUSE=false 时不做熔断。这个开关在 xcam.conf 里文档化了，必须真生效，
	# 否则就成了"配置里写了但代码从不读取"的死开关。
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
		_pid="$(xc_gp init.svc.vendor.camera-provider-2-4 2>/dev/null)"
		[ -z "$_pid" ] && _pid="$(xc_gp init.svc.vendor.camera-provider-2-7 2>/dev/null)"
		[ -z "$_pid" ] && _pid="$(xc_gp init.svc.vendor.camera-provider-2-6 2>/dev/null)"
		case "$_pid" in
			running|restarting) return 0 ;;
			"") return 0 ;;  # 探测不到就当健康，避免误熔断
			*) return 1 ;;
		esac
	fi
	return 0
}
# ============================================================================
# 证据等级
# ============================================================================
# 33 个档位里，真机做过前后对比的只有 MIX 2S（device-polaris）一条线，其余是
# 同世代推断，或键名实读过但取值没验证。这些差别只写在注释里、机器不读，
# 输出上看不出区别。
#
# 三级，口径对齐 OpenCamSilicon 的 unverified_draft / offline_candidate / live_verified：
#   verified   真机 A/B 对比过（改了、量了、有前后数据）
#   inferred   同世代推断，或键名/取值来自固件实读但没在本机量过
#   unverified 没有任何依据，纯占位（默认）
# 等级只影响「显示与提醒」，不影响执行 —— 推断的档位照样应用。
#
# 优先级：档位目录里的 evidence 文件 > EVIDENCE_TIERS 表 > unverified

xc_evidence_rank() {
	case "$1" in
		verified) printf '2' ;;
		inferred) printf '1' ;;
		*) printf '0' ;;
	esac
}

# 从表里取某档的等级。表格式: 档位|等级|依据
xc_evidence_from_table() {
	_lst="${MODDIR:-.}/config/evidence-tiers.list"
	[ -f "$_lst" ] || { printf ''; return 0; }
	awk -F'|' -v k="$1" '
		/^[ \t]*#/ { next }
		$1 == k && NF >= 2 { print $2; exit }
	' "$_lst" 2>/dev/null
}

# 档位目录里可以直接放一个 evidence 文件，内容第一行就是等级。
# 这样加新档位时不用改表，就近写在档位旁边。
xc_evidence_from_file() {
	_f="${MODDIR:-.}/profiles/$1/evidence"
	[ -f "$_f" ] || { printf ''; return 0; }
	# head + tr -d 而不是 sed -n '1s/.../gp'：sed 没做替换就不打印，
	# 首行恰好无空白时输出为空，等级会静默退回 unverified。head 行为确定。
	# 再用 grep 找三级的全词：手写文件的人常把等级单独成段、前后空行，
	# 只认第 1 行就会把「空首行 + 第二行 inferred」读成空。表里逐行都是
	# 档位|等级|依据，grep 撞不到一行三字段的，两种格式共用一条路。
	grep -m1 -oE 'verified|inferred|unverified' "$_f" 2>/dev/null | head -n 1
}

# 打印某档的等级；查不到就是 unverified
xc_evidence_tier() {
	_r="$(xc_evidence_from_file "$1" 2>/dev/null)"
	[ -n "$_r" ] || _r="$(xc_evidence_from_table "$1" 2>/dev/null)"
	case "$_r" in
		verified|inferred|unverified) printf '%s' "$_r" ;;
		*) printf 'unverified' ;;
	esac
}

# 打印某档为什么是这个等级（人话）。查不到就给一句兜底，不留空。
xc_evidence_reason() {
	_f="${MODDIR:-.}/profiles/$1/evidence"
	if [ -f "$_f" ]; then
		_l="$(sed -n '2,$p' "$_f" 2>/dev/null | head -n 3 | tr '\n' ' ' | sed 's/[ \t]*$//')"
		[ -n "$_l" ] && { printf '%s' "$_l"; return 0; }
	fi
	_lst="${MODDIR:-.}/config/evidence-tiers.list"
	if [ -f "$_lst" ]; then
		_l="$(awk -F'|' -v k="$1" '
			/^[ \t]*#/ { next }
			$1 == k && NF >= 3 { print $3; exit }
		' "$_lst" 2>/dev/null)"
		[ -n "$_l" ] && { printf '%s' "$_l"; return 0; }
	fi
	case "$(xc_evidence_tier "$1")" in
		verified)   printf '真机前后对比过，但没有留下书面依据' ;;
		inferred)   printf '同世代推断，未在本机验证' ;;
		*)          printf '没有任何依据，只保证写了不崩、不生效也不报错' ;;
	esac
}

# 等级的中文短标签，给列表用，避免满屏英文
xc_evidence_label() {
	case "$1" in
		verified)   printf '实测' ;;
		inferred)   printf '推断' ;;
		*)          printf '未验证' ;;
	esac
}

# 供 apply 摘要用：这一档够不够 EVIDENCE_MIN_SHOWN。
# 返回 0 = 低于门槛、值得单独提醒；非 0 = 不必提醒
_xc_evidence_below_min() {
	[ "$(xc_conf ENABLE_EVIDENCE_TIER true 2>/dev/null)" = "false" ] && return 1
	_min="$(xc_conf EVIDENCE_MIN_SHOWN verified 2>/dev/null)"
	case "$_min" in
		verified|inferred|unverified) ;;
		*) _min="verified" ;;
	esac
	_a="$(xc_evidence_rank "$(xc_evidence_tier "$1")")"
	_b="$(xc_evidence_rank "$_min")"
	[ "$_a" -lt "$_b" ]
}

# 一句话说清「这档的证据等级 + 依据」。给 status / apply 摘要调用。
xc_evidence_line() {
	_t="$(xc_evidence_tier "$1")"
	printf '%s（%s）— %s' "$(xc_evidence_label "$_t")" "$_t" "$(xc_evidence_reason "$1")"
}

# xcamctl evidence 的实现：打印全部档位等级，或改某一档。
# 参数约定（调用方先 shift 掉 "evidence" 本身）：
#   xc_evidence_apply                     列全部档位
#   xc_evidence_apply <档位>              只看这一档
#   xc_evidence_apply <档位> <等级> "<依据>"  改等级
# 传一个空字符串表示「用第 N 个位置参数」，避免 $2 在 $1 被 shift 后错位。
xc_evidence_apply() {
	# 逐个 shift：shift N 越过最后一个参数时 bash 返回 1，套了 || set -- 会把
	# 后面的依据文字一起吞掉（$@ 被清空）。这是实测踩出来的坑，别再改回 shift 2。
	_want="$1"; [ $# -gt 0 ] && shift
	_tier="${1-}"; [ $# -gt 0 ] && shift
	_reason="$*"
	_root="${MODDIR:-.}"
	if [ -z "$_want" ]; then
		printf '%-24s %-10s %s\n' '档位' '等级' '依据'
		for _p in "$_root"/profiles/*/; do
			[ -d "$_p" ] || continue
			_n="$(basename "$_p")"
			printf '%-24s %-10s %s\n' "$_n" "$(xc_evidence_label "$(xc_evidence_tier "$_n")")" "$(xc_evidence_reason "$_n")"
		done
		return 0
	fi
	if [ ! -d "$_root/profiles/$_want" ]; then
		xc_err "没有这个档位: $_want"
		return 1
	fi
	case "$_tier" in
		verified|inferred|unverified) ;;
		'')
			printf '%s：%s\n' "$_want" "$(xc_evidence_line "$_want")"
			return 0 ;;
		*)
			xc_err "等级只能是 verified / inferred / unverified，收到: $_tier"
			return 1 ;;
	esac
	if [ -z "$_reason" ]; then
		xc_err "改等级必须写依据，否则下次没人知道凭什么信它"
		return 1
	fi
	_f="$_root/profiles/$_want/evidence"
	{ printf '%s\n' "$_tier"; printf '%s\n' "$_reason"; } > "$_f"
	xc_info "已记录: $_want -> $_tier"
	xc_info "依据: $_reason"
	# 这里不能写成 xc_info "下一步：$(... && ... || ...)" ——
	# 函数里最后一条命令的返回码会成为函数返回码，结论对了 rc 也是 1，
	# 调用方 xcamctl 会以为失败。
	if [ "$_tier" = "verified" ]; then
		xc_info "下一步：跑一次 xcamctl apply $_want 确认没写坏"
	else
		xc_info "下一步：补真机前后对比，再升到 verified"
	fi
	return 0
}
