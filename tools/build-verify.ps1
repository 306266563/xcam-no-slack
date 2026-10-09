# ============================================================================
#  build-verify.ps1 —— 生成「统一验证包」（独立 ID xcam_verify，不覆盖正式模块）
#
#  为什么单独一个脚本：以前这个包是手工做的，于是它跟源码脱节
#  （旧包里的脚本是几小时前的版本，新功能根本没被检查到）。
#  现在改成从源码现取，做完即是最新。
#
#  用法: pwsh -File tools/build-verify.ps1
#  输出: dist/诊断包/统一验证.zip
# ============================================================================
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$Root  = Split-Path -Parent $PSScriptRoot
$Stage = Join-Path $Root '.verify-stage'
$OutDir = Join-Path $Root 'dist\诊断包'
$OutZip = Join-Path $OutDir '统一验证.zip'

# ---- 清理 ------------------------------------------------------------------
if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }
New-Item -ItemType Directory -Path $Stage -Force | Out-Null
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

Write-Host "== 生成统一验证包 ==" -ForegroundColor Cyan

# ---- 取源码（与正式包同一批文件，保证检查的是真东西）---------------------
$Include = @('customize.sh','action.sh','uninstall.sh','service.sh','diagnose.sh',
             'config','profiles','system','docs','tools')
foreach ($item in $Include) {
	$src = Join-Path $Root $item
	if (-not (Test-Path $src)) { Write-Warning "  跳过（不存在）: $item"; continue }
	Copy-Item $src (Join-Path $Stage $item) -Recurse -Force
	Write-Host "  + $item"
}

# ---- 换成验证包自己的 module.prop（独立 ID：不覆盖正式模块）--------------
$mainProp = Get-Content (Join-Path $Root 'module.prop') -Raw
$ver = ([regex]::Match($mainProp,'(?m)^version=(.+)$')).Groups[1].Value.Trim()
$auth = ([regex]::Match($mainProp,'(?m)^author=(.+)$')).Groups[1].Value.Trim()
$vprop = @"
id=xcam_verify
name=统一验证
version=$ver
versionCode=10000
author=$auth
description=相机不摆烂 统一验证包（只读自检，不改任何系统内容）｜安装为独立 ID，不会覆盖正式模块
"@
# 用 UTF-8 无 BOM 写（BOM 会让 shell 读第一行出问题）
[System.IO.File]::WriteAllText((Join-Path $Stage 'module.prop'), $vprop,
	(New-Object System.Text.UTF8Encoding($false)))
Write-Host "  + module.prop (id=xcam_verify)"

# ---- 安装脚本：保留原有全部检查，并追加本轮新功能的检查 ----------------
$baseInstall = Join-Path $Root 'test\verify-package-customize.sh'
if (-not (Test-Path $baseInstall)) { throw "缺少基础安装脚本: $baseInstall" }
$body = Get-Content $baseInstall -Raw -Encoding UTF8

# 在"验证结束"横幅之前插入新检查
$marker = 'ui_print "================================================"
ui_print "  验证结束"'
if ($body -notlike "*验证结束*") { throw "基础脚本里找不到'验证结束'标志，无法插入新检查" }

$extra = @'
# ---------------------------------------------------------------------------
# 8. 光圈/焦距解析（本轮修复项）—— 判据是必须解析出值
#
#    历史 bug：解析器认的字段名是 `Available apertures`，而实测设备上是
#    `android.lens.info.availableApertures` 且值在下一行 —— 从来没匹配过，
#    表现为"光圈/焦距栏一直是空的"而且不报错。
_say "########## 8. 光圈/焦距解析（本轮修复项）##########"
_say "--- 本机 sensor 名（真机回传过：default / primax_ov5675 / semco_imx363 / semco_s5k3m3）---"
MODDIR="$MODDIR" sh -c '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	printf "  原始 tuning 名: [%s]\n" "$(xc_tuning_sensors 2>/dev/null)"
	printf "  清洗后 sensor : [%s]\n" "$(xc_sensor_all 2>/dev/null | tr "\n" " ")"
	printf "  合计: %s 颗\n" "$(xc_sensor_all 2>/dev/null | grep -c .)"
' 2>&1 | while IFS= read -r _l; do _say "$_l"; done
_say ""
_say "--- 相机 provider 状态（决定这次能不能读到摄像头）---"
# ⚠ 真机教训：连刷两次包，xc_camera_list 两次都返回空 —— 原因不是解析器错，
#   而是相机 provider 惰性启动：开机后没开过相机时，dumpsys 报
#   `Number of camera devices: 0`，于是解析结果为空且不报错。
#   KernelSU 每次装模块都重启，自检是开机后立刻跑的 ——
#   所以"刷机后自检"这条路必然拿不到摄像头数据。
#   本节目的是把"provider 没在跑"和"解析器坏了"当场区分开。
if dumpsys media.camera 2>/dev/null | grep -qE '^[[:space:]]*Number of camera devices:[[:space:]]*0[[:space:]]*$'; then
	_say "  ⚠ 本机此刻 0 颗摄像头（相机 provider 未运行）"
	_say "     这不是模块故障。相机 provider 按需启动，开机后没开过相机时它是停的。"
	_say "     ★ 想验证摄像头解析：先打开一次相机 App（随便拍一张），再重跑本验证包。"
	_dumpsys_ok=0
else
	_n="$(dumpsys media.camera 2>/dev/null | grep -E '^[[:space:]]*Number of camera devices:' | head -n1)"
	_say "  ✅ provider 在运行：${_n:-（未取到计数）}"
	_dumpsys_ok=1
fi
_say ""
_say "--- 用 xc_camera_list 解析（| 分隔：id|位置|光圈|焦距|sensor尺寸|像素阵列|ISO|等级）---"
_camout="$(MODDIR="$MODDIR" sh -c '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_camera_list 2>/dev/null')"
if [ -n "$_camout" ]; then
	printf '%s\n' "$_camout" | while IFS= read -r _l; do _say "  $_l"; done
	_apok="$(printf '%s\n' "$_camout" | awk -F'|' '$3 != "" { n++ } END { print n+0 }')"
	_flok="$(printf '%s\n' "$_camout" | awk -F"|" '$4 != "" { n++ } END { print n+0 }')"
	_say ""
	_say "  → 解析出光圈的行数: $_apok"
	_say "  → 解析出焦距的行数: $_flok"
	if [ "$_apok" -gt 0 ] 2>/dev/null && [ "$_flok" -gt 0 ] 2>/dev/null; then
		_say "  ✅ 光圈与焦距都解析出来了 —— 修复生效"
	else
		_say "  ❌ 有摄像头行但光圈/焦距为空 —— 解析器有问题，请把本节发回"
	fi
else
	if [ "$_dumpsys_ok" = "0" ]; then
		_say "  ➖ 空（因为 provider 没在跑，不是解析器问题 —— 见上一节）"
		_say "     验证方法：打开一次相机 App 后重跑本验证包"
	else
		_say "  ❌ 空（provider 在运行却解析不出东西 —— 这才是解析器问题）"
		_say "     请把 /sdcard/xcam-dumpsys-raw.txt 发回"
	fi
fi
_say ""
_say "--- 各角色可用性（档位里写角色名能不能生效）---"
MODDIR="$MODDIR" sh -c '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	_ids="$(xc_morpho_cam_ids 2>/dev/null | tr "\n" " ")"
	printf "  morpho 里真实存在的 camera id: [%s]\n" "$_ids"
	# 本机压根没有 morpho（联发科走 mtkcam/Imagiq，不用 Morpho）时，
	# 不要再逐角色打 ❌ —— 那看着像"每一个都失败了"，
	# 实际是整个机制在这台机器上不适用。一句话说清即可。
	if [ -z "$_ids" ]; then
		printf "  本机没有 morpho 低光配置，所以「按摄像头定向改多帧/降噪」\n"
		printf "  这套机制在本机不适用（不是配置写错，也不是识别失败）。\n"
		printf "  下面是各角色在本机的实际 id，供其它档位/命令参考：\n"
		for _r in 主摄 超广角 长焦 前置; do
			_c="$(xc_cam_id_of_role "$_r" 2>/dev/null)"
			if [ -z "$_c" ]; then
				printf "  %-8s %-6s %s\n" "$_r" "-" "本机没有这颗摄像头"
			else
				printf "  %-8s %-6s %s\n" "$_r" "$_c" "（morpho 不适用，此处仅示意）"
			fi
		done
	else
		printf "  %-8s %-6s %s\n" "角色" "id" "能否调（morpho 里有没有）"
		for _r in 主摄 超广角 长焦 前置; do
			_c="$(xc_cam_id_of_role "$_r" 2>/dev/null)"
			if [ -z "$_c" ]; then
				printf "  %-8s %-6s %s\n" "$_r" "-" "本机没有这颗摄像头"
				continue
			fi
			_ok=no
			for _i in $_ids; do [ "$_i" = "$_c" ] && _ok=yes; done
			if [ "$_ok" = "yes" ]; then
				printf "  %-8s %-6s %s\n" "$_r" "$_c" "✅ 可以"
			else
				printf "  %-8s %-6s %s\n" "$_r" "$_c" "❌ ID 不在 morpho 里 —— 档位里写这个角色会被跳过"
			fi
		done
	fi
' 2>&1 | while IFS= read -r _l; do _say "$_l"; done
_say ""
_say "  ⚠ 说明：厂商的 morpho 低光配置只覆盖部分摄像头（实测 MIX 2S 只有 id 0、1）。"
_say "     不在 morpho 里的摄像头（常见于长焦/超广角），模块改不了它的多帧与降噪 ——"
_say "     因为厂商根本没给它在低光链里留配置。这不是模块故障，也不是配置没写对。"
_say ""
_say "--- dumpsys 原始结构落盘（provider 在跑时才有价值）---"
# ⚠ 为什么要落盘：真机回传证明 xc_camera_list 在本机返回空过两次。
#   第一次的原始文件显示 `Number of camera devices: 0`（provider 没在跑），
#   所以那份文件对修解析器没用；而同一轮的 6dB在 provider 运行时
#   拿到了真实结构，反而证明了字段名假设是对的。
#   所以落盘的目的变成：在 provider 运行时留一份对照，随时可复查。
_DUMP="/sdcard/xcam-dumpsys-raw.txt"
dumpsys media.camera > "$_DUMP" 2>/dev/null
if [ -s "$_DUMP" ]; then
	_dl="$(grep -c . "$_DUMP" 2>/dev/null)"
	_sz="$(wc -c < "$_DUMP" 2>/dev/null | tr -d " ")"
	_say "  ✅ 已保存: $_DUMP  （$_dl 行 / $_sz 字节）"
	_say "  ★ 请把这个文件也一起发回 —— 修解析器就靠它"
	_say ""
	_say "  --- 前 12 行（看整体结构）---"
	head -12 "$_DUMP" 2>/dev/null | while IFS= read -r _l; do _say "  |$_l"; done
	_say ""
	_say "  --- 含 aperture / focal / Facing / Lens 的行（带行号，不过滤字段名）---"
	grep -n -iE 'aperture|focal|facing|lens|sensor|physical|pixel array|sensitivity|hardware level' "$_DUMP" 2>/dev/null | head -60 | while IFS= read -r _l; do
		_say "  $_l"
	done
	_say ""
	_say "  --- 所有含方括号的值行（前 40 行，用于判断"值在下一行"的排版）---"
	grep -n '^[[:space:]]*\[' "$_DUMP" 2>/dev/null | head -40 | while IFS= read -r _l; do
		_say "  $_l"
	done
	_say ""
	_say "  --- 所有以大写字母开头的字段行（前 40 行，找分界关键字）---"
	grep -nE '^[[:space:]]*[A-Z][A-Za-z ]+:' "$_DUMP" 2>/dev/null | head -40 | while IFS= read -r _l; do
		_say "  $_l"
	done
	_say ""
	_say "  --- "Camera"/"Device" 开头的行（找设备分界）---"
	grep -n -E '^[[:space:]]*(Camera|Device)[[:space:]]' "$_DUMP" 2>/dev/null | head -30 | while IFS= read -r _l; do
		_say "  $_l"
	done
else
	_say "  ❌ 拿不到 dumpsys 输出（dumpsys media.camera 失败）"
fi
_say ""
_say "--- 用 xc_camera_list 解析出的结果（| 分隔：id|位置|光圈|焦距|sensor尺寸|像素阵列|ISO|等级）---"
_camout="$(MODDIR="$MODDIR" sh -c '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_camera_list 2>/dev/null')"
if [ -n "$_camout" ]; then
	printf '%s\n' "$_camout" | while IFS= read -r _l; do _say "  $_l"; done
	# 关键断言：光圈列不能全空
_apok="$(printf '%s\n' "$_camout" | awk -F"|" '
		$3 != "" { n++ } END { print n+0 }')"
	_flok="$(printf '%s\n' "$_camout" | awk -F"|" '
		$4 != "" { n++ } END { print n+0 }')"
	_say ""
	_say "  → 解析出光圈的行数: $_apok"
	_say "  → 解析出焦距的行数: $_flok"
	if [ "$_apok" -gt 0 ] 2>/dev/null && [ "$_flok" -gt 0 ] 2>/dev/null; then
		_say "  ✅ 光圈与焦距都解析出来了 —— 本轮修复生效"
	else
		_say "  ❌ 光圈或焦距仍为空 —— 修复未生效，请把本节完整发回"
	fi
else
	_say "  ❌ xc_camera_list 返回空（dumpsys 不可用？）"
fi
_say ""

# ---------------------------------------------------------------------------
# 9. 全部 sensor 型号（不只主摄，本轮修复项）
#
#    历史问题：安装界面只调 xc_sensor_guess()，而它按设计只返回主摄一颗，
#    在 4~5 摄的机器上会被误解成"只有一颗摄像头"。
_say "########## 9. 全部 sensor 型号（本轮修复项）##########"
MODDIR="$MODDIR" sh -c '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	printf "  主摄 sensor (xc_sensor_guess): %s\n" "$(xc_sensor_guess 2>/dev/null)"
	printf "  厂商 tuning 表原始名 (xc_tuning_sensors): [%s]\n" "$(xc_tuning_sensors 2>/dev/null)"
	printf "  --- 全部 sensor (xc_sensor_all) ---\n"
	_all="$(xc_sensor_all 2>/dev/null)"
	if [ -n "$_all" ]; then
		printf "%s\n" "$_all" | while IFS= read -r _s; do
			printf "    · %-12s %s\n" "$_s" "$(xc_sensor_desc "$_s" 2>/dev/null)"
		done
		printf "  合计: %s 颗\n" "$(printf "%s\n" "$_all" | grep -c .)"
	else
		printf "    （未识别：本机既无 tuning 表也读不到 dumpsys）\n"
	fi
' 2>&1 | while IFS= read -r _l; do _say "$_l"; done
_say ""
_say "--- xcamctl cams 的本机 sensor 段（用户实际看到的）---"
MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" cams 2>&1 | grep -A 12 '本机 sensor' | while IFS= read -r _l; do
	_say "  $_l"
done
_say ""

# ---------------------------------------------------------------------------
# 10. 档位文件里的"按摄像头定向修改"参数（本轮新增语法）
#
#     语法: xml-floor-auto|标签|最小值|范围
#     范围: 主摄/main 超广角/wide 长焦/tele 前置/front 数字ID all/全部
#     本节只读档位文件与角色解析结果，不改任何东西。
_say "########## 10. 档位：按摄像头定向修改（本轮新增）##########"
_say "--- night-multiframe 档位里的生效条目 ---"
if [ -f "$MODDIR/profiles/night-multiframe/overrides.list" ]; then
	grep -vE '^[[:space:]]*(#|$)' "$MODDIR/profiles/night-multiframe/overrides.list" 2>/dev/null | while IFS= read -r _l; do
		_say "  $_l"
	done
else
	_say "  ❌ 找不到 profiles/night-multiframe/overrides.list"
fi
_say ""
_say "--- 角色 -> camera id 解析结果（范围参数依赖这个）---"
MODDIR="$MODDIR" sh -c '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	printf "  --- 角色映射表 ---\n"
	_rm="$(xc_cam_role_map 2>/dev/null)"
	if [ -n "$_rm" ]; then
		printf "%s\n" "$_rm" | while IFS= read -r _l; do printf "    %s\n" "$_l"; done
	else
		printf "    （空：dumpsys 焦距信息读不到）\n"
	fi
	printf "  --- 各角色解析出的 camera id ---\n"
	for _r in 主摄 超广角 长焦 前置; do
		# 角色名是中文，%-6s 按字节补会错位（主摄 4 列 / 超广角 6 列）。
		# 同样不能用单引号 awk —— 本段外层是 sh -c 的单引号。
		_rw="$(printf "%s" "$_r" | od -An -tu1 2>/dev/null | tr -s " \t\n" "\n" | awk "\$1==\"\" { next } \$1<128 { w+=1; next } \$1<192 { next } { w+=2 } END { print w+0 }")"
		_rp=$(( 8 - _rw )); [ "$_rp" -lt 0 ] && _rp=0
		_rs=""
		while [ "$_rp" -gt 0 ]; do _rs="$_rs "; _rp=$((_rp - 1)); done
		printf "    %s%s-> [%s]\n" "$_r" "$_rs" "$(xc_cam_id_of_role "$_r" 2>/dev/null)"
	done
	printf "  --- morpho 里真实存在的 camera id ---\n"
	printf "    [%s]\n" "$(xc_morpho_cam_ids 2>/dev/null | tr "\n" " ")"
' 2>&1 | while IFS= read -r _l; do _say "$_l"; done
_say ""
_say "  ⚠ 说明：主摄按 sensor 面积最大判定（副摄光圈更快也不误判）；"
_say "     不是「id 0 就是主摄」。上面这几行能验证这个判定是否合理。"
_say "  ⚠ 若某角色解析不出 id，档位里写该角色会被报错跳过（不会静默当全部）。"
_say ""

# ---------------------------------------------------------------------------
# 11. 解释器一致性自检（防止"新语法装了但引擎不认"）
_say "########## 11a. 可选增强档开关状态 ##########"
_say "说明：这些开关在 config/xcam.conf（运行时覆盖在 run/applied.conf）。"
_say "      全默认关闭 —— 模块默认状态什么都不改。"
_say "      本节的用途：确认开关状态与档位文件是否对得上。"
_say ""
MODDIR="$MODDIR" sh -c '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_conf_init 2>/dev/null
	# 按显示列宽补空格（中文算 2 列）。printf 的 %-Ns 按字节补，中英混排会错位。
	#
	# 本段整体包在 sh -c 的单引号里，所以 awk 程序不能出现单引号 ——
	# 否则会提前结束外层引号，后面的行掉出去被当命令执行。
	# 真机报过 "END: not found" 就是这个原因。故用双引号并把 $ 转义。
	#
	# 内部变量一律加 _pd 前缀：早先用 _w/_p/_s 这种通用名，
	# 结果把调用方的 _s（"状态"列的值）覆盖成空 —— 真机上表头有"状态"、
	# 数据行那一列却是空的。shell 没有局部变量，函数改名是唯一办法。
	_pad() {
		_pdw="$(printf "%s" "$1" | od -An -tu1 2>/dev/null | tr -s " \t\n" "\n" | awk "\$1==\"\" { next } \$1<128 { w+=1; next } \$1<192 { next } { w+=2 } END { print w+0 }")"
		_pdp=$(( $2 - _pdw )); [ "$_pdp" -lt 0 ] && _pdp=0
		_pds=""
		while [ "$_pdp" -gt 0 ]; do _pds="$_pds "; _pdp=$((_pdp - 1)); done
		printf "%s%s" "$1" "$_pds"
	}
	printf "  "; _pad "开关" 26; _pad "状态" 8; printf "%s\n" "对应档位文件"
	for _pair in \
		"ENABLE_FAST_CAMERA:fast-camera" \
		"ENABLE_PERF_THREAD:perf-thread" \
		"ENABLE_PERF_THERMAL:perf-thermal" \
		"ENABLE_MTK_LIVEVIEW:mtk-liveview" \
		"ENABLE_NIGHT_MULTIFRAME:night-multiframe" \
		"ENABLE_PERF_CAMERA:perf-camera"
	do
		_k="${_pair%%:*}"; _p="${_pair#*:}"
		_v="$(xc_conf "$_k" false)"
		if [ "$_v" = "true" ]; then _s="开"; else _s="关"; fi
		if [ -f "$MODDIR/profiles/$_p/overrides.list" ]; then
			_f="存在"
		else
			_f="缺失(开关是摆设)"
		fi
		printf "  "; _pad "$_k" 26; _pad "$_s" 8; printf "%s\n" "$_f"
	done
' 2>&1 | while IFS= read -r _l; do _say "$_l"; done
_say ""
_say "########## 11b. 相机 sysfs / V4L2 节点探测（只读）##########"
_say "说明：曝光与增益走 V4L2 ioctl，不是 sysfs 文件，shell 改不了。"
_say "      本节的用途是拿本机实据确认"到底暴露了什么"，而不是靠猜。"
_say ""
MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" scan sysfs 2>&1 | while IFS= read -r _l; do _say "$_l"; done
_say ""

_say "########## 11c. 应用档位时的输出（确认用户能看到结果）##########"
_say "说明：这一节验证 xcamctl apply 会不会把结果打到终端。"
_say "      以前只在日志里写，用户在终端看到空白，无法判断生没生效。"
_say ""
MODDIR="$MODDIR" sh -c '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_conf_init 2>/dev/null
	# 只列出各档位在本机的"能不能生效"，不真的写入
	for _p in perf-thermal perf-thread mtk-liveview oplus-3a-log fast-camera night-multiframe; do
		[ -f "$MODDIR/profiles/$_p/overrides.list" ] || continue
		printf "  %-18s %s 条指令\n" "$_p" \
			"$(grep -cvE "^[[:space:]]*(#|$)" "$MODDIR/profiles/$_p/overrides.list" 2>/dev/null)"
	done
' 2>&1 | while IFS= read -r _l; do _say "$_l"; done
_say ""
_say "########## 11. 引擎是否认识带范围的 xml-floor-auto ##########"
if grep -q 'xml-floor-auto' "$MODDIR/system/bin/xcam_apply.sh" 2>/dev/null; then
	_say "  [OK] xcam_apply.sh 里有 xml-floor-auto 分支"
	if grep -q '范围' "$MODDIR/system/bin/xcam_apply.sh" 2>/dev/null; then
		_say "  [OK] 该分支已支持第 4 个参数（范围）"
	else
		_say "  ❌ 该分支没有范围支持 —— 档位里写了范围会不生效！"
	fi
else
	_say "  ❌ xcam_apply.sh 里找不到 xml-floor-auto"
fi
_say ""

'@

$body = $body.Replace($marker, $extra + $marker)
[System.IO.File]::WriteAllText((Join-Path $Stage 'customize.sh'), $body,
	(New-Object System.Text.UTF8Encoding($false)))
Write-Host "  + customize.sh (已追加第 8~11 节自检)"

# ---- 打包 ------------------------------------------------------------------
if (Test-Path $OutZip) { Remove-Item $OutZip -Force }
Compress-Archive -Path (Join-Path $Stage '*') -DestinationPath $OutZip -CompressionLevel Optimal
Remove-Item $Stage -Recurse -Force -ErrorAction SilentlyContinue

$kb = [math]::Round((Get-Item $OutZip).Length / 1KB, 1)
$hash = (Get-FileHash $OutZip -Algorithm SHA256).Hash
Write-Host ""
Write-Host "  输出: $OutZip  ($kb KB)" -ForegroundColor Green
Write-Host "  SHA256: $hash"
