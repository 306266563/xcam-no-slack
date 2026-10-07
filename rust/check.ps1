# ============================================================================
#  rust/check.ps1 —— xcamd 一键验证（编译 + 测试 + 实跑 CLI）
#
#  为什么单独有这个脚本：
#    `cargo test` 只编测试壳，不产出可执行文件。所以"测试全过"之后
#    直接去跑 .\target\debug\xcamd.exe，跑到的其实是上一次 cargo build
#    留下的旧二进制，于是新加的子命令报"未知命令"——
#    这个坑连着踩了两次，所以固化成脚本：任何改动后只跑这一个命令。
#
#  用法: pwsh -File rust/check.ps1
# ============================================================================
[CmdletBinding()]
param(
	[switch]$SkipCli
)

$ErrorActionPreference = 'Continue'
$env:Path = "$env:USERPROFILE\.cargo\bin;$env:Path"

$ScriptDir = $PSScriptRoot
$CrateDir = Join-Path $ScriptDir 'xcamd'
Set-Location $CrateDir

# 本机 Windows 没有 MSVC 的 link.exe，用 gnu 工具链跑测试
$Toolchain = '+stable-x86_64-pc-windows-gnu'
$script:Failed = 0

function Section($t) { Write-Host "`n=== $t ===" -ForegroundColor Cyan }

Section "1. 编译（含可执行文件）"
# 关键：这一步才会产出可执行文件。只跑 test 是不够的。
& cargo $Toolchain build 2>&1 | ForEach-Object {
	if ($_ -match '^error|^warning') { Write-Host "  $_" -ForegroundColor Yellow }
}
if ($LASTEXITCODE -ne 0) {
	Write-Host "  编译失败" -ForegroundColor Red
	exit 1
}
$bin = Join-Path $CrateDir 'target\debug\xcamd.exe'
if (-not (Test-Path $bin)) {
	Write-Host "  编译成功但找不到产物: $bin" -ForegroundColor Red
	exit 1
}
Write-Host "  产物: $bin" -ForegroundColor Green

Section "2. 单元测试 + 集成测试"
# 注意：不能写成 `& cargo test | Select-String ...` 之后再看 $LASTEXITCODE ——
# 管道会把 $LASTEXITCODE 覆盖成 Select-String 的退出码。所以先取回结果，
# 再用 cargo 自己的退出码判断（这个坑踩过一次，误报成"测试失败"）。
$testOut = & cargo $Toolchain test 2>&1
$testRc = $LASTEXITCODE
$testOut | Select-String -Pattern 'test result|panicked|^error' | ForEach-Object { Write-Host "  $_" }
$testText = $testOut -join "`n"
# 注意：不能用 -match 'FAILED' —— 会误匹配 "0 failed" 里的 "failed"
# （大小写不敏感 + 子串匹配），从而把成功报成失败。用词边界 + 区分大小写。
$hasFailure = [regex]::IsMatch($testText, '\bFAILED\b') -or
			  [regex]::IsMatch($testText, '[1-9]\d* failed\b') -or
			  [regex]::IsMatch($testText, 'panicked')
if ($testRc -ne 0 -or $hasFailure) {
	Write-Host "  测试失败（cargo 退出码 $testRc）" -ForegroundColor Red
	$script:Failed++
} else {
	Write-Host "  全部通过（cargo 退出码 0）" -ForegroundColor Green
}

if (-not $SkipCli) {
	Section "3. 实跑 CLI（用新编译的二进制）"
	$sandbox = Join-Path $CrateDir 'target\test-sandbox'
	# $ScriptDir 是 rust/，往上一层才是模块根。
	# 注意：这里不能套两次 Split-Path —— 那会得到工作区根，profiles/ 不存在，
	# 于是 resolve 静默退回 safe-defaults，断言全挂（踩过一次）。
	$env:XCAM_MODDIR = Split-Path $ScriptDir -Parent

	# 3a. version —— xcamweb 靠它判断核心是否可用
	$v = & $bin version 2>&1
	if ($v -match '^xcamd ') {
		Write-Host "  [ok]   version -> $v" -ForegroundColor DarkGray
	} else {
		Write-Host "  [FAIL] version 子命令无效: $v" -ForegroundColor Red
		$script:Failed++
	}

	# 3b. --version 同样要认（xcamweb 用的是这个形式）
	$v2 = & $bin --version 2>&1
	if ($v2 -match '^xcamd ') {
		Write-Host "  [ok]   --version -> $v2" -ForegroundColor DarkGray
	} else {
		Write-Host "  [FAIL] --version 子命令无效: $v2" -ForegroundColor Red
		$script:Failed++
	}

	# 3c. 四台基准机型必须都能识别
	$cases = @(
		@{code='polaris';plat='sdm845';soc='qcom-845'},
		@{code='alioth'; plat='sm8250';soc='qcom-870'},
		@{code='xaga';   plat='mt6895';soc='mtk-d8xxx'},
		@{code='dada';   plat='sm8750';soc='qcom-8elite'}
	)
	foreach ($c in $cases) {
		$d = Join-Path $sandbox "live-$($c.code)"
		if (-not (Test-Path $d)) {
			Write-Host "  [warn] 缺少模拟设备数据: $d" -ForegroundColor Yellow
			continue
		}
		$env:XCAM_ROOT = (Resolve-Path $d).Path
		$out = & $bin identify 2>&1
		if ($out -match "XCAM_SOC=$($c.soc)") {
			Write-Host "  [ok]   $($c.code) -> $($c.soc)" -ForegroundColor DarkGray
		} else {
			Write-Host "  [FAIL] $($c.code) SoC 识别错误（期望 $($c.soc)）" -ForegroundColor Red
			$script:Failed++
		}
		# 选档必须落在机型专属档。
		# 断言方式刻意避开中文与 \b —— 前者依赖脚本文件编码（PS7 对非 ASCII
		# 字面量当正则时行为不一致），后者在 "polaris " 这种尾随空格的场景下
		# 不可靠。这里直接抓 ASCII 形态的档位名：device-<code> / soc-* / platform-*。
		$res = & $bin resolve 2>&1
		$resText = $res -join "`n"
		$names = [regex]::Matches($resText, '(device-[A-Za-z0-9_-]+|soc-[A-Za-z0-9_.-]+|platform-[A-Za-z0-9_-]+|safe-defaults)') |
			ForEach-Object { $_.Groups[1].Value }
		$first = if ($names.Count -gt 0) { $names[0] } else { '' }
		if ($first -eq "device-$($c.code)") {
			Write-Host "  [ok]   $($c.code) 首选候选 -> $first" -ForegroundColor DarkGray
		} else {
			Write-Host "  [FAIL] $($c.code) 首选候选应为 device-$($c.code)，实际: '$first'" -ForegroundColor Red
			$script:Failed++
		}
	}
	$env:XCAM_ROOT = ''

	# 3d. backup 子命令必须存在（这里只验命令能跑，不验还原效果）
	$bk = & $bin backup list 2>&1
	if ($bk -match '备份列表') {
		Write-Host "  [ok]   backup list 可用" -ForegroundColor DarkGray
	} else {
		Write-Host "  [FAIL] backup list 无效: $($bk | Select-Object -First 1)" -ForegroundColor Red
		$script:Failed++
	}
}

Write-Host ""
if ($script:Failed -eq 0) {
	Write-Host "全部检查通过。" -ForegroundColor Green
	exit 0
}
Write-Host "有 $script:Failed 项失败。" -ForegroundColor Red
exit 1
