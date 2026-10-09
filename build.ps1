# ============================================================================
#  build.ps1 —— 打包 相机不摆烂 为可刷入的 zip
#  用法: pwsh -File build.ps1
# ============================================================================
[CmdletBinding()]
param(
	[switch]$KeepStage
)

$ErrorActionPreference = 'Stop'
$Root    = $PSScriptRoot
$DistDir = Join-Path $Root 'dist'
$Stage   = Join-Path $Root '.stage'

# 从 module.prop 读版本，避免两处版本号不一致
$PropPath = Join-Path $Root 'module.prop'
if (-not (Test-Path $PropPath)) { throw "找不到 module.prop: $PropPath" }
$Prop    = Get-Content $PropPath -Raw
$Version = ([regex]::Match($Prop, '(?m)^version=(.+)$')).Groups[1].Value.Trim()
$Id      = ([regex]::Match($Prop, '(?m)^id=(.+)$')).Groups[1].Value.Trim()
if (-not $Version -or -not $Id) { throw "module.prop 缺少 version 或 id" }

# 包名用「模块显示名 + 版本 + 时间戳」：
#   · 用显示名而不是 id —— 用户在文件管理器/管理器列表里一眼能认出来
#   · 带时间戳 —— 反复重新打包时不会和旧包重名，避免刷错（真实踩过的坑：
#     用户手机上留着同名旧包，结果刷了几次都是旧版）
$Name    = ([regex]::Match($Prop, '(?m)^name=(.+)$')).Groups[1].Value.Trim()
if (-not $Name) { $Name = $Id }
$Stamp   = Get-Date -Format 'yyyyMMdd-HHmm'
$ZipName = "$Name-$Version-$Stamp.zip"
$ZipPath = Join-Path $DistDir $ZipName

# 只保留最新的包，避免 dist 里堆积多个 zip 让人选错
Get-ChildItem $DistDir -File -Filter '*.zip' -ErrorAction SilentlyContinue |
	Where-Object { $_.FullName -ne $ZipPath } | Remove-Item -Force -ErrorAction SilentlyContinue

# ---------------------------------------------------------------------------
# 打包前语法守门 —— 有语法错误的脚本绝不能出货
#
# 真实事故：删云控功能时留下 orphan else/fi，xcamweb 语法错误，刷入直接失败。
# shell 整体解析后才执行，一个语法错误让整个脚本一行都跑不起来。
# ---------------------------------------------------------------------------
Write-Host "== 打包前语法守门 ==" -ForegroundColor Cyan
$syn = & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'test\syntax-check.ps1') 2>&1
$syn | ForEach-Object { Write-Host $_ }
if ($LASTEXITCODE -ne 0) {
	Write-Host "`n语法守门未通过，已中止打包。" -ForegroundColor Red
	exit 1
}

# ---------------------------------------------------------------------------
# 权威语法检查：真 bash 跑 sh -n
#
# 为什么不用自写解析器：本仓库曾多次用"自己写的括号/关键字检查器"，
# 结果至少三次把正确代码报成不配对（双引号里嵌单引号再嵌 $( ) 时）。
# D:\Git\bin\bash.exe 带的是真 bash，判据与设备上的 sh -n 一致。
# ---------------------------------------------------------------------------
& "$PSScriptRoot/test/bash-check.ps1"
if ($LASTEXITCODE -ne 0) {
	Write-Host "`nbash 语法检查未通过，已中止打包。" -ForegroundColor Red
	exit 1
}

# ---------------------------------------------------------------------------
# 功能验证门：查「函数被删/被吞/门控丢失」
#
# 为什么必须有：sh -n 只查语法。而实测踩过的坑全都是语法合法但功能坏了：
#   · RISK_LEVEL 门控在重写分支时被删掉（安全机制失效）
#   · xc_sensor_desc 在替换代码块时被删掉两次
#   · xc_dt_model 尾部被拼接进别的函数的代码
#   · night_morpho_find 被吞进上层函数，只在子 shell 里定义
# 不通过就不打包 —— 宁可不出包，也不出坏包。
# ---------------------------------------------------------------------------
$fnPy = Join-Path $PSScriptRoot "test/check-functions.py"
if (Test-Path $fnPy) {
	$pyExe = "C:\Users\1\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
	if (-not (Test-Path $pyExe)) { $pyExe = (Get-Command python -ErrorAction SilentlyContinue).Source }
	if ($pyExe) {
		Write-Host "== 功能验证门 ==" -ForegroundColor Cyan
		& $pyExe $fnPy $PSScriptRoot
		if ($LASTEXITCODE -ne 0) {
			Write-Host "`n功能验证未通过，已中止打包（不出坏包）。" -ForegroundColor Red
			exit 1
		}
	}
}

# ---------------------------------------------------------------------------
# 解析器回归门：拿真实结构的样本数据跑 xc_camera_list 的 awk 解析器
#
# 为什么必须有：上面的三道门都抓不到它。
# 实测教训：`xc_camera_list`（全摄像头参数）的解析器从来没被验证过，
# 它同时踩了两个坑 ——
#   · 认的分节标题 `Camera N information:` 在实测设备上根本不是那个格式
#   · 认的字段名 `Available apertures:` 实测是
#     `android.lens.info.availableApertures`，而且值在下一行
# 两次都是「语法合法 + 不报错 + 结果全空」，光圈/焦距栏一直空着。
# 负向测试已验证：把实现退回修复前，本门会失败。
# ---------------------------------------------------------------------------
# ⚠⚠ 先解析一次 bash，放在所有需要它的门之前。
#   本文件里已经两次踩过同一个坑：门 A 引用了门 B 之后才定义的变量，
#   结果是 `if (-not $var)` 永远成立 -> 静默跳过整道门。
#   这比没有门更糟——你以为有检查，其实什么都没有。
#   所以：共享的 bash 路径只解析一次，放在最前面。
$gateBash = $null
foreach ($cand in @(
	'D:\Git\bin\bash.exe',
	'D:\Git\usr\bin\bash.exe',
	'C:\Program Files\Git\bin\bash.exe',
	'C:\Program Files (x86)\Git\bin\bash.exe',
	"$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
)) {
	if (Test-Path $cand) { $gateBash = $cand; break }
}
if (-not $gateBash) {
	$c = Get-Command bash -ErrorAction SilentlyContinue
	if ($c) { $gateBash = $c.Source }
}
if (-not $gateBash) {
	Write-Warning "  未找到 bash —— 依赖 bash 的门（解析器回退/字段/scope）将无法运行"
}

$parseTest = Join-Path $PSScriptRoot 'test/camera-parse.ps1'
if (Test-Path $parseTest) {
	Write-Host "== 解析器回归门 ==" -ForegroundColor Cyan
	& pwsh -NoProfile -File $parseTest
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`n解析器回归未通过，已中止打包（不出坏包）。" -ForegroundColor Red
		exit 1
	}
}

# ---------------------------------------------------------------------------
# 摄像头读取回退门：xc_camera_list 在「相机 provider 未运行」时的行为
#
# 为什么必须有（真机实测）：用户两次刷包自检，xc_camera_list 两次都返回空。
# 根因不是解析器错，而是相机 provider 惰性启动 —— 开机后没开过相机时
# dumpsys 报 `Number of camera devices: 0`，解析结果为空而且不报错。
# 更关键：KernelSU 每次装模块都重启，自检是开机后立刻跑的，
# 所以"刷机后自检"这条路必然拿不到摄像头数据。
#
# 本门锁住三态：成功写缓存 / 失败回退缓存并说明 / 无缓存则非零并解释。
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# 角色判定通用性门：不许把某一台机型写死进角色判定
#
# MIX 2S 只是测试机，不代表所有机型。角色判定（主摄/超广角/长焦 -> camera id）
# 是"按摄像头定向修改"的地基，必须对单摄/双摄/三摄/四摄/无超广角/逻辑 ID 多于
# 物理摄像头等各种形态都成立。真机样本放 test/fixtures/role/，逻辑保持通用。
# ---------------------------------------------------------------------------
$roleTest = Join-Path $PSScriptRoot 'test/test-role-map.sh'
if (-not (Test-Path $roleTest)) {
	Write-Host "`n角色判定门缺失（test/test-role-map.sh 不见了），已中止打包。" -ForegroundColor Red
	exit 1
}
if (-not $gateBash) {
	Write-Host "  [跳过] 未找到 bash —— 角色判定门无法运行" -ForegroundColor DarkYellow
} else {
	Write-Host "== 角色判定门 ==" -ForegroundColor Cyan
	& $gateBash ($roleTest -replace '\\', '/') ($PSScriptRoot -replace '\\', '/')
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`n角色判定未通过，已中止打包（不出坏包）。" -ForegroundColor Red
		exit 1
	}
}
# ---------------------------------------------------------------------------
# 平台判定门
#
# 为什么必须有：xc_platform 曾把 sdm845 判成 unknown —— 匹配模式只写了
#   *sm*，而 sdm845 里 s 后面是 d，不存在 "sm" 子串。整机平台未识别，
#   连带"画质可调性"报成"平台未识别"、档位退到 platform-unknown。
#   本门覆盖全部已知高通/联发科/三星平台串，防止再漏一代前缀。
# ---------------------------------------------------------------------------
$platTest = Join-Path $PSScriptRoot 'test/test-platform.sh'
if (-not (Test-Path $platTest)) {
	Write-Host "`n平台判定门缺失（test/test-platform.sh 不见了），已中止打包。" -ForegroundColor Red
	exit 1
}
if (-not $gateBash) {
	Write-Host "  [跳过] 未找到 bash —— 平台判定门无法运行" -ForegroundColor DarkYellow
} else {
	Write-Host "== 平台判定门 ==" -ForegroundColor Cyan
	& $gateBash ($platTest -replace '\\', '/') ($PSScriptRoot -replace '\\', '/')
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`n平台判定未通过，已中止打包（不出坏包）。" -ForegroundColor Red
		exit 1
	}
}
# ---------------------------------------------------------------------------
# 全命令审计门：把用户会跑的每条命令跑一遍，抓"崩/空/静默失败"
#
# 为什么必须有：之前是"用户测一次 -> 我修一个 -> 再测 -> 又发现一个"。
# 根因是我只测刚改的那条路径，没把整条用户流程一次跑完。
# 本门用假 dumpsys/假 getprop/真配置，断言每条命令不崩、不空、含关键输出。
# ---------------------------------------------------------------------------
$auditTest = Join-Path $PSScriptRoot 'test/audit-commands.sh'
if (-not (Test-Path $auditTest)) {
	Write-Host "`n全命令审计门缺失（test/audit-commands.sh 不见了），已中止打包。" -ForegroundColor Red
	exit 1
}
if (-not $gateBash) {
	Write-Host "  [跳过] 未找到 bash —— 全命令审计门无法运行" -ForegroundColor DarkYellow
} else {
	Write-Host "== 全命令审计门 ==" -ForegroundColor Cyan
	& $gateBash ($auditTest -replace '\\', '/') ($PSScriptRoot -replace '\\', '/')
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`n全命令审计未通过，已中止打包（不出坏包）。" -ForegroundColor Red
		exit 1
	}
}
$fbTest = Join-Path $PSScriptRoot 'test/camera-list-fallback.sh'
if (-not (Test-Path $fbTest)) {
	Write-Host "`n摄像头读取回退门缺失（test/camera-list-fallback.sh 不见了），已中止打包。" -ForegroundColor Red
	exit 1
}
if (-not $gateBash) {
	Write-Host "  [跳过] 未找到 bash —— 摄像头读取回退门无法运行" -ForegroundColor DarkYellow
} else {
	Write-Host "== 摄像头读取回退门 ==" -ForegroundColor Cyan
	& $gateBash ($fbTest -replace '\\', '/') ($PSScriptRoot -replace '\\', '/')
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`n摄像头读取回退未通过，已中止打包（不出坏包）。" -ForegroundColor Red
		exit 1
	}
}

# ---------------------------------------------------------------------------
# morpho 字段门：night_morpho_rows 必须解析出全部可调字段
#
# 为什么必须有：夜景报告原来只解析 mergenumber / y_nr_level，漏了
# sharpness（清晰度）与 spike_noise_level（亮噪点抑制）——
# 而这两个正是"清晰度/解析力"和"夜景亮噪点"需求真正的抓手。
# 解析器一旦漏字段、报告就静默少两列，用户以为厂商没这能力，白白放弃优化空间。
#
# 本门用真实固件样本断言：主摄 sharpness 全 0、前置全 100、
# 主摄 spike_noise_level 全 0 —— 这些是档位策略的事实依据，变了必须知道。
# ---------------------------------------------------------------------------
$morphoTest = Join-Path $PSScriptRoot 'test/morpho-fields.sh'
if (-not (Test-Path $morphoTest)) {
	Write-Host "`nmorpho 字段门缺失（test/morpho-fields.sh 不见了），已中止打包。" -ForegroundColor Red
	exit 1
}
$morphoBash = $null
foreach ($cand in @(
	'D:\Git\bin\bash.exe',
	'D:\Git\usr\bin\bash.exe',
	'C:\Program Files\Git\bin\bash.exe',
	'C:\Program Files (x86)\Git\bin\bash.exe',
	"$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
)) {
	if (Test-Path $cand) { $morphoBash = $cand; break }
}
if (-not $morphoBash) {
	$c = Get-Command bash -ErrorAction SilentlyContinue
	if ($c) { $morphoBash = $c.Source }
}
if (-not $morphoBash) {
	Write-Host "  [跳过] 未找到 bash —— morpho 字段门无法运行" -ForegroundColor DarkYellow
} else {
	Write-Host "== morpho 字段门 ==" -ForegroundColor Cyan
	& $morphoBash ($morphoTest -replace '\\', '/') ($PSScriptRoot -replace '\\', '/')
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`nmorpho 字段未通过，已中止打包（不出坏包）。" -ForegroundColor Red
		exit 1
	}
}

# ---------------------------------------------------------------------------
# 逐摄像头定向修改门：night-tune 的 scope 链路（dumpsys -> 角色 -> camera id -> 补丁）
#
# 为什么必须有：`xcamctl night-tune apply 2 3 主摄` 是用户最关心的功能之一，
# 但它从来没有端到端验证过 —— PROJECT-STATE 附二明确写着
# "函数级已验证，链路未过"，附三又指出 camera id 校验当时还没加。
# 这条链要是不通，用户看到的是"生效 0 项"这种静默失效，很难查。
#
# 本门用假 dumpsys + 假 morpho 在本地跑真实函数，覆盖：
#   · 焦距排序定角色（超广角/主摄/长焦/前置）
#   · scope 只改指定那一颗（0 / 1 / 省略）
#   · 只抬高不降低、幂等、不碰其它机型段
#   · 负向：id 不在 morpho 里时被校验拦住（否则静默无效）
# 负向测试已验证：把 camera id 过滤/只抬高/机型段过滤改坏，本门都会失败。
# ---------------------------------------------------------------------------
# ⚠ 这里自己找一次 bash，不要复用文件后面才定义的 $bash ——
#   那个变量在这一行还是 $null，会变成"静默跳过本门"，等于没有门。
#   本项目多次踩过"检查器自己不生效"的坑，所以宁可就地解析一次。
$scopeBash = $null
foreach ($cand in @(
	'D:\Git\bin\bash.exe',
	'D:\Git\usr\bin\bash.exe',
	'C:\Program Files\Git\bin\bash.exe',
	'C:\Program Files (x86)\Git\bin\bash.exe',
	"$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
)) {
	if (Test-Path $cand) { $scopeBash = $cand; break }
}
if (-not $scopeBash) {
	$c = Get-Command bash -ErrorAction SilentlyContinue
	if ($c) { $scopeBash = $c.Source }
}
$scopeTest = Join-Path $PSScriptRoot 'test/scope-morpho.sh'
if (-not (Test-Path $scopeTest)) {
	Write-Host "`n逐摄像头定向修改门缺失（test/scope-morpho.sh 不见了），已中止打包。" -ForegroundColor Red
	exit 1
}
if (-not $scopeBash) {
	Write-Host "  [跳过] 未找到 bash —— 逐摄像头定向修改门无法运行" -ForegroundColor DarkYellow
} else {
	Write-Host "== 逐摄像头定向修改门 ==" -ForegroundColor Cyan
	$su = ($scopeTest -replace '\\', '/')
	$sr = ($PSScriptRoot -replace '\\', '/')
	& $scopeBash $su $sr
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`nscope 链路未通过，已中止打包（不出坏包）。" -ForegroundColor Red
		exit 1
	}
}

# ---------------------------------------------------------------------------
# 文档不入包门
#
# 规则：模块包里不能出现任何 .md 文件。
# 说明文档属项目级（统一放 project-docs/），随用户刷入没有意义。
# 靠人工记得会漏 —— 实测漏过一次，11 个 .md 全被打进了包，所以用门禁强制。
# ---------------------------------------------------------------------------
Write-Host "== 文档不入包门 ==" -ForegroundColor Cyan
$mdInModule = Get-ChildItem -Path $PSScriptRoot -Recurse -File -Filter *.md -ErrorAction SilentlyContinue |
	Where-Object { $_.FullName -notmatch '\\project-docs\\|\\target\\|\\dist\\|\\rust\\' }
if ($mdInModule) {
	Write-Host "  模块内发现 .md（必须移到 project-docs/）：" -ForegroundColor Red
	$mdInModule | ForEach-Object { Write-Host "    $($_.FullName.Replace($PSScriptRoot, ''))" -ForegroundColor Red }
	Write-Host "`n文档不入包门未通过，已中止打包。" -ForegroundColor Red
	exit 1
}
Write-Host "  通过: 模块内无 .md" -ForegroundColor DarkGray

# ---------------------------------------------------------------------------
# toybox 兼容性门禁
#
# 为什么必须有：模块跑在 Android 的 toybox 上，不是 GNU coreutils。
# GNU 的 \s \b \d \w 在 toybox 里不报错，被当成字面字符 —— 匹配悄悄失配，
# 功能静默失效。PC 上用 GNU grep 测是全通过的，只有设备上才暴露。
# 实测已在 8 个文件里抓到 13 处，其中两处导致诊断输出现空白。
# ---------------------------------------------------------------------------
& pwsh -NoProfile -File (Join-Path $PSScriptRoot 'test\toybox-compat.ps1')
if ($LASTEXITCODE -ne 0) {
	Write-Host "`ntoybox 兼容性未通过，已中止打包（这类问题只在设备上静默失效）。" -ForegroundColor Red
	exit 1
}

# ---------------------------------------------------------------------------
# 验证包结构门
#
# 真机踩到的类别：验证包里的 shell 代码整体包在 sh -c 的单引号里，
# 里面再出现单引号（如 awk '...'）就会提前结束外层引号，
# 后面的行掉出去被当命令执行 —— 真机报过 "END: not found"。
# 语法检查查不出来（脚本本身合法），只有跑到那段才炸。
# 这道门静态扫这种写法，并在生成物上复查一遍。
# 首跑就抓到 2 处（_pad 与角色列各一处，后者是修完前者又漏的）。
# ---------------------------------------------------------------------------
$vp = Join-Path $PSScriptRoot 'test/test-verify-package.sh'
if (-not (Test-Path $vp)) {
	Write-Host "`n验证包结构门缺失，已中止打包。" -ForegroundColor Red
	exit 1
}
if ($gateBash) {
	Write-Host "== 验证包结构门 ==" -ForegroundColor Cyan
	& $gateBash ($vp -replace '\\', '/')
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`n验证包结构有问题（真机上会报错），已中止打包。" -ForegroundColor Red
		exit 1
	}
}
# ---------------------------------------------------------------------------
# 跨平台输出门
#
# 复盘出来的教训：我反复出的 bug 是同一类 —— 平台相关的内容没按平台隔离。
# 已发生的例子：联发科机型上顶着「高通相机 debugfs」标题、结论段里
# 出现高通专属节点名；高通机型上又出现联发科驱动名。
# 这类问题人眼看不出（要两台机器都跑），但机器能查：
# 把用户可见命令在两种模拟环境下各跑一遍，检查有没有另一个平台的词汇。
# 第二类反复出的问题（功能没接进所有路径）也在这道门里查。
# 首跑就抓到 2 处平台串词。
# ---------------------------------------------------------------------------
$xp = Join-Path $PSScriptRoot 'test/test-cross-platform.sh'
if (-not (Test-Path $xp)) {
	Write-Host "`n跨平台门缺失（test/test-cross-platform.sh 不见了），已中止打包。" -ForegroundColor Red
	exit 1
}
if ($gateBash) {
	Write-Host "== 跨平台输出门 ==" -ForegroundColor Cyan
	& $gateBash ($xp -replace '\\', '/')
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`n平台相关内容没隔离干净，已中止打包。" -ForegroundColor Red
		exit 1
	}
}
# ---------------------------------------------------------------------------
# 通用性一致性门
#
# 模块是通用型的，但 bug 总在某台真机上被发现，改的时候容易"就着那台修"——
# 结果这台对了那台又不对。这道门把辅助表与设备注册表交叉核对：
# 注册表认得的每台机器，芯片名与主摄型号都必须能解析出来。
# 首跑就抓到 7 个主摄型号漏收，正是这类问题。
# ---------------------------------------------------------------------------
$genCov = Join-Path $PSScriptRoot 'test/test-generic-coverage.sh'
if (-not (Test-Path $genCov)) {
	Write-Host "`n通用性门缺失（test/test-generic-coverage.sh 不见了），已中止打包。" -ForegroundColor Red
	exit 1
}
if ($gateBash) {
	Write-Host "== 通用性一致性门 ==" -ForegroundColor Cyan
	& $gateBash ($genCov -replace '\\', '/')
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`n通用性覆盖不全（某些机型会缺功能），已中止打包。" -ForegroundColor Red
		exit 1
	}
}
# ---------------------------------------------------------------------------
# 新增功能端到端门
#
# 为什么单独一道：perf-thermal / perf-thread / mtk-liveview / oplus-3a-log /
# scan sysfs 是分几轮加的，每轮只测了自己那一小块，
# 边界条件（只读分区、文件缺失、值已到上限、节点不存在、缺依赖文件）
# 从没一起跑过。这些正是"真机上才炸、PC 上测不出"的类别。
# ---------------------------------------------------------------------------
$newFeat = Join-Path $PSScriptRoot 'test/test-new-features.sh'
if (-not (Test-Path $newFeat)) {
	Write-Host "`n新增功能门缺失（test/test-new-features.sh 不见了），已中止打包。" -ForegroundColor Red
	exit 1
}
if ($gateBash) {
	Write-Host "== 新增功能端到端门 ==" -ForegroundColor Cyan
	& $gateBash ($newFeat -replace '\\', '/')
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`n新增功能在边界条件下有问题，已中止打包。" -ForegroundColor Red
		exit 1
	}
}
# ---------------------------------------------------------------------------
# 输出正确性门（根因级）
#
# 为什么必须有：之前的门禁只断言"不崩、含某关键词"，从不检查输出内容对不对。
# 于是"数据源用错""格式串了"这类 bug 全能溜过去，只能靠真机一轮一轮暴露 ——
# 实测漏掉的正是这两类：
#   · xcam-night 硬件规格走 sensor 型号驱动，联发科拿不到型号 -> 只剩主摄一行
#   · 多值字段被 tr -d ' ' 粘连（"7.40 5.60" 变 "7.405.60"）
# 本门用两台真机的完整样本，逐项断言具体内容。
# ---------------------------------------------------------------------------
$outTest = Join-Path $PSScriptRoot 'test/output-correctness.sh'
if (-not (Test-Path $outTest)) {
	Write-Host "`n输出正确性门缺失（test/output-correctness.sh 不见了），已中止打包。" -ForegroundColor Red
	exit 1
}
if (-not $gateBash) {
	Write-Host "  [跳过] 未找到 bash —— 输出正确性门无法运行" -ForegroundColor DarkYellow
} else {
	Write-Host "== 输出正确性门 ==" -ForegroundColor Cyan
	& $gateBash ($outTest -replace '\\', '/') ($PSScriptRoot -replace '\\', '/')
	if ($LASTEXITCODE -ne 0) {
		Write-Host "`n输出内容不正确，已中止打包。" -ForegroundColor Red
		exit 1
	}
}

# ---------------------------------------------------------------------------
# 全盘排查门（最后一道，不通过不出包）
#
# 12 类检查：语法 / toybox 兼容 / 死函数 / 未定义函数 / 配置键 / 指令字段数 /
# 文件引用 / 版本号 / AI 痕迹 / 包内容 / 关键修复回归 / 危险写法。
# ---------------------------------------------------------------------------
& pwsh -NoProfile -File (Join-Path $PSScriptRoot 'test\full-audit.ps1')
if ($LASTEXITCODE -ne 0) {
	Write-Host "`n全盘排查未通过，已中止打包。" -ForegroundColor Red
	exit 1
}

Write-Host ""
Write-Host "== 相机不摆烂 打包 ==" -ForegroundColor Cyan
Write-Host "  版本: $Version"
Write-Host "  输出: $ZipPath"
# ---- 清理 ----------------------------------------------------------------
if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }
New-Item -ItemType Directory -Path $Stage -Force | Out-Null
if (-not (Test-Path $DistDir)) { New-Item -ItemType Directory -Path $DistDir -Force | Out-Null }

# ---- 需要打进包的内容 ----------------------------------------------------
# 注意：local/ 与 run/ 是每台机器自己的运行时数据，绝不入包。
#       rust/ 是开发期源码与构建产物（Release 二进制应单独放进 system/bin），也不入包。
#       README.md / CHANGELOG.md 不入包 —— 它们是项目级文档，
#       随用户刷入模块没有意义（管理器里也读不到），
#       所以只留在工程目录，见 project-docs/ 的说明。
$Include = @(
	'module.prop',
	'customize.sh',
	'action.sh',
	'uninstall.sh',
	'service.sh',
	'diagnose.sh',
	'docs',
	'config',
	'profiles',
	'system',
	'tools'
)

foreach ($item in $Include) {
	$src = Join-Path $Root $item
	if (-not (Test-Path $src)) {
		Write-Warning "  跳过（不存在）: $item"
		continue
	}
	$dst = Join-Path $Stage $item
	if ((Get-Item $src).PSIsContainer) {
		Copy-Item $src $dst -Recurse -Force
	} else {
		Copy-Item $src $dst -Force
	}
	Write-Host "  + $item"
}

# ---- 部署 Rust 核心二进制（如果已交叉编译）-------------------------------
# 二进制不入源码库（.gitignore 里排除了 rust/），而是打包时从 rust/out 取。
# 没有它模块照样能用 —— xcamweb 会自动回退到 shell 实现。
$rustBin = Join-Path $Root 'rust\out\xcamd-aarch64-linux-android'
$modBinDir = Join-Path $Stage 'system\bin'
if (Test-Path $rustBin) {
	if (-not (Test-Path $modBinDir)) { New-Item -ItemType Directory -Path $modBinDir -Force | Out-Null }
	Copy-Item $rustBin (Join-Path $modBinDir 'xcamd') -Force
	$kb = [math]::Round((Get-Item $rustBin).Length / 1KB, 1)
	Write-Host "  + system/bin/xcamd  (Rust 核心, arm64, $kb KB)" -ForegroundColor Green
} else {
	Write-Host "  - 未找到 rust/out/xcamd-aarch64-linux-android，跳过 Rust 核心" -ForegroundColor DarkYellow
	Write-Host "    （模块仍可用，xcamweb 会回退到 shell 实现）" -ForegroundColor DarkGray
	Write-Host "    需要时先执行: pwsh -File rust/fetch-ndk.ps1 再 pwsh -File rust/build-android.ps1" -ForegroundColor DarkGray
	# 源码树里若残留旧的 xcamd，不能带进包：架构不对会误导用户
	$stale = Join-Path $modBinDir 'xcamd'
	if (Test-Path $stale) { Remove-Item $stale -Force }
}

# ---- 剔除不该入包的东西 --------------------------------------------------
$StripNames = @('.git', '.gitignore', '__pycache__', '.DS_Store', 'Thumbs.db')
$Stripped = 0
Get-ChildItem $Stage -Recurse -Force | Where-Object { $StripNames -contains $_.Name } | ForEach-Object {
	Remove-Item $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
	$Stripped++
}
if ($Stripped -gt 0) { Write-Host "  清理冗余项: $Stripped" }

# ---- shell 语法自检（有 bash 才做）---------------------------------------
$bash = $null
foreach ($cand in @('bash', 'C:\Program Files\Git\bin\bash.exe', 'C:\Program Files (x86)\Git\bin\bash.exe')) {
	$cmd = Get-Command $cand -ErrorAction SilentlyContinue
	if ($cmd) { $bash = $cmd.Source; break }
	if (Test-Path $cand) { $bash = $cand; break }
}

if ($bash) {
	Write-Host "  语法检查 (bash: $bash)" -ForegroundColor DarkGray
	$targets = @(
		'customize.sh',
		'service.sh',
		'system/bin/xcam_common.sh',
		'system/bin/xcam_apply.sh',
		'system/bin/xcamctl',
		'system/bin/xcam-iso'
	)
	$fail = 0
	foreach ($t in $targets) {
		$p = Join-Path $Stage $t
		if (-not (Test-Path $p)) { continue }
		# 把 CRLF 转成 LF：Windows 上编辑过的文件若带 CRLF，Android 的 sh 会报错
		$raw = [System.IO.File]::ReadAllText($p)
		$lf  = $raw -replace "`r`n", "`n"
		if ($lf -ne $raw) {
			[System.IO.File]::WriteAllText($p, $lf, (New-Object System.Text.UTF8Encoding($false)))
			Write-Host "    换行符 CRLF->LF: $t" -ForegroundColor DarkYellow
		}
		# 用真正的 /bin/sh 语义检查（dash/bash 均可，这里用 bash --posix 近似）
		$out = & $bash -n $p 2>&1
		if ($LASTEXITCODE -ne 0) {
			Write-Host "    [语法错误] $t" -ForegroundColor Red
			Write-Host "      $out" -ForegroundColor Red
			$fail++
		} else {
			Write-Host "    ok  $t" -ForegroundColor DarkGray
		}
	}
	if ($fail -gt 0) { throw "有 $fail 个脚本语法检查未通过，已中止打包" }
} else {
	Write-Warning "  未找到 bash，跳过语法检查（建议安装 Git for Windows 后再打包）"
}

# ---- 确保关键文件是可执行的（zip 里保留不了权限，靠 customize.sh 设置）----
# Magisk 刷入时会执行 customize.sh，里面用 set_perm 修正权限。

# ---- 压缩 ----------------------------------------------------------------
if (Test-Path $ZipPath) { Remove-Item $ZipPath -Force }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$zip = [System.IO.Compression.ZipFile]::Open($ZipPath, 'Create')
try {
	$stageFull = (Resolve-Path $Stage).Path.TrimEnd('\')
	Get-ChildItem $Stage -Recurse -File -Force | ForEach-Object {
		# zip 内路径必须用正斜杠，且是相对 stage 根的路径 —— Magisk 靠这个结构识别模块
		$rel = $_.FullName.Substring($stageFull.Length).TrimStart('\') -replace '\\', '/'
		# 强制 LF：Android sh 不接受 CRLF
		$bytes = [System.IO.File]::ReadAllBytes($_.FullName)
		$text  = $null
		$isText = $false
		try {
			$text = [System.Text.Encoding]::UTF8.GetString($bytes)
			# 简单启发式：不含 NUL 就按文本处理
			$isText = ($text.IndexOf([char]0) -lt 0)
		} catch { $isText = $false }
		if ($isText) {
			$text = $text -replace "`r`n", "`n"
			# 不写 BOM，避免 sh 把 BOM 当成命令的一部分
			$bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($text)
		}
		$entry = $zip.CreateEntry($rel, [System.IO.Compression.CompressionLevel]::Optimal)
		$stream = $entry.Open()
		try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
	}
} finally {
	$zip.Dispose()
}

$size = [math]::Round((Get-Item $ZipPath).Length / 1KB, 1)
Write-Host ""
Write-Host "打包完成: $ZipPath ($size KB)" -ForegroundColor Green

# ---- 列出包内容，方便肉眼核对 -------------------------------------------
Write-Host ""
Write-Host "包内文件：" -ForegroundColor Cyan
$z = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
try {
	$z.Entries | Sort-Object FullName | ForEach-Object {
		Write-Host ("  {0,8}  {1}" -f $_.Length, $_.FullName)
	}
	Write-Host ("  共 {0} 个文件" -f $z.Entries.Count)
} finally { $z.Dispose() }

if (-not $KeepStage) { Remove-Item $Stage -Recurse -Force -ErrorAction SilentlyContinue }
else { Write-Host "`n保留暂存目录: $Stage" -ForegroundColor DarkGray }