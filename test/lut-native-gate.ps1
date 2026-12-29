# ============================================================================
#  xcam-lut 原生算法与主机端到端门禁
# ============================================================================
#  随包的 Android ELF 无法在这台 Windows 机器直接执行，所以用同一份
#  native/xcam-lut/xcam_lut.c 编译主机测试二进制：
#    - xcam-lut-host.exe      完整 CLI / JPEG 编解码 / 元数据 / 目录批处理
#    - xcam-lut-test-core.exe 只调用 apply_lut()，与独立 Python 整数参考逐字节比
#  编译器优先 XCAM_ZIG → PATH 的 zig → 本机 pip 包 tools/zigpy。
#  已有且不比源码旧的测试二进制可在无 Zig 的机器复用；不会用过期二进制糊弄。
#  产物只写 native/xcam-lut/build（不是模块打包目录），通过: N / 失败: 0。
# ============================================================================
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$srcDir = Join-Path $root 'native\xcam-lut'
$build = Join-Path $srcDir 'build'
$hostExe = Join-Path $build 'xcam-lut-host.exe'
$coreExe = Join-Path $build 'xcam-lut-test-core.exe'
$source = Join-Path $srcDir 'xcam_lut.c'
$coreSrc = Join-Path $srcDir 'test_core.c'
$testPy = Join-Path $srcDir 'test_xcam_lut.py'

$py = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $py -and $env:DSH_PYTHON) { $py = $env:DSH_PYTHON }
if (-not $py) { Write-Host '找不到 python，无法运行 xcam-lut 原生门禁'; exit 2 }
if (-not (Test-Path $testPy)) { Write-Host "缺少测试脚本: $testPy"; exit 2 }

$zig = $null
$zigCandidates = @()
if ($env:XCAM_ZIG) { $zigCandidates += $env:XCAM_ZIG }
$zigCmd = Get-Command zig -ErrorAction SilentlyContinue
if ($zigCmd) { $zigCandidates += $zigCmd.Source }
if ($env:USERPROFILE) { $zigCandidates += (Join-Path $env:USERPROFILE 'tools\zigpy\ziglang\zig.exe') }
foreach ($cand in $zigCandidates) {
	if ($cand -and (Test-Path -LiteralPath $cand)) { $zig = $cand; break }
}

function Needs-Build([string]$artifact, [string[]]$inputs) {
	if (-not (Test-Path -LiteralPath $artifact)) { return $true }
	$when = (Get-Item -LiteralPath $artifact).LastWriteTimeUtc
	foreach ($i in $inputs) {
		if ((Get-Item -LiteralPath $i).LastWriteTimeUtc -gt $when) { return $true }
	}
	return $false
}

$headers = @('wm_render.h', 'wm_mask.h', 'wm_font.h') | ForEach-Object { Join-Path $srcDir $_ }
$needHost = Needs-Build $hostExe (@($source) + $headers)
$needCore = Needs-Build $coreExe (@($source, $coreSrc) + $headers)
if ($zig -and ($needHost -or $needCore -or $env:XCAM_LUT_FORCE_REBUILD)) {
	if (-not (Test-Path $build)) { New-Item -ItemType Directory -Path $build | Out-Null }
	$common = @('cc', '-O2', '-std=c11', '-Wall', '-Wextra', '-Wno-unused-function', '-Wno-unused-parameter', '-Wno-sign-compare', '-static')
	if ($needHost -or $env:XCAM_LUT_FORCE_REBUILD) {
		Write-Host '编译 xcam-lut 主机 CLI...'
		& $zig @common -o $hostExe $source
		if ($LASTEXITCODE -ne 0) { Write-Host '主机 CLI 编译失败'; exit 2 }
	}
	if ($needCore -or $env:XCAM_LUT_FORCE_REBUILD) {
		Write-Host '编译 apply_lut 核心对照程序...'
		& $zig @common "-I$srcDir" -o $coreExe $coreSrc
		if ($LASTEXITCODE -ne 0) { Write-Host '核心对照程序编译失败'; exit 2 }
	}
} elseif (-not $zig -and ($needHost -or $needCore)) {
	Write-Host '缺少 Zig，且 native/xcam-lut/build 下没有与当前源码配套的测试二进制。'
	Write-Host '安装 Zig（或设置 XCAM_ZIG）后重跑；不会跳过原生 LUT 编译/对照检查。'
	exit 2
}
if (-not (Test-Path -LiteralPath $hostExe) -or -not (Test-Path -LiteralPath $coreExe)) {
	Write-Host '找不到 xcam-lut 测试二进制'; exit 2
}

$tmp = Join-Path $build 'test-tmp'
if (-not (Test-Path $tmp)) { New-Item -ItemType Directory -Path $tmp | Out-Null }
$env:PYTHONIOENCODING = 'utf-8'
& $py $testPy --bin $hostExe --core-bin $coreExe --tmp $tmp
exit $LASTEXITCODE
