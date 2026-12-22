# ============================================================================
#  xcam-lut Android arm64 构建（NDK clang，最低 API 21）
# ============================================================================
#  用法:
#    pwsh -NoProfile -File native/xcam-lut/build-android.ps1
#    XCAM_NDK=C:\path\to\android-ndk-r27d pwsh ... -Output ...
#  固定 stb 头文件在 vendor/；仅 C11，不需要 Gradle / Rust / 额外运行时。
#  构建后检查 ELF 架构与 NEEDED：只允许 Android 系统库，拒绝夹带非系统 .so。
# ============================================================================
param(
	[string]$Ndk = '',
	[string]$Output = ''
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$root = Split-Path (Split-Path $here -Parent) -Parent
if (-not $Output) { $Output = Join-Path $root 'system\bin\xcam-lut' }

$ndkCandidates = @()
foreach ($v in @($Ndk, $env:XCAM_NDK, $env:ANDROID_NDK_HOME, $env:ANDROID_NDK_ROOT, $env:NDK_HOME)) {
	if ($v) { $ndkCandidates += $v }
}
if ($env:USERPROFILE) {
	$localNdk = Join-Path $env:USERPROFILE '.xcam-ndk'
	if (Test-Path -LiteralPath $localNdk) {
		$ndkCandidates += (Get-ChildItem -LiteralPath $localNdk -Directory -ErrorAction SilentlyContinue |
			ForEach-Object { $_.FullName; Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName })
	}
}
$ndkDir = $null
foreach ($cand in $ndkCandidates) {
	if ($cand -and (Test-Path -LiteralPath (Join-Path $cand 'toolchains\llvm\prebuilt'))) { $ndkDir = $cand; break }
}
if (-not $ndkDir) {
	Write-Host '找不到 Android NDK。请设置 XCAM_NDK 或 ANDROID_NDK_HOME 后重跑。'
	exit 2
}

$clang = $null
$prebuiltRoot = Join-Path $ndkDir 'toolchains\llvm\prebuilt'
foreach ($hostDir in (Get-ChildItem -LiteralPath $prebuiltRoot -Directory -ErrorAction SilentlyContinue)) {
	$candidate = Join-Path $hostDir.FullName 'bin\aarch64-linux-android21-clang.cmd'
	if (Test-Path -LiteralPath $candidate) { $clang = $candidate; break }
}
if (-not $clang) {
	Write-Host "NDK 中找不到 aarch64-linux-android21-clang.cmd: $ndkDir"
	exit 2
}
$readelf = Join-Path (Split-Path $clang -Parent) 'llvm-readelf.exe'
if (-not (Test-Path -LiteralPath $readelf)) {
	Write-Host "NDK 中找不到 llvm-readelf.exe: $readelf"
	exit 2
}

$buildDir = Join-Path $here 'build'
if (-not (Test-Path -LiteralPath $buildDir)) { New-Item -ItemType Directory -Path $buildDir | Out-Null }
$tmpExe = Join-Path $buildDir 'xcam-lut-android.pending'
if (Test-Path -LiteralPath $tmpExe) { Remove-Item -LiteralPath $tmpExe -Force }

Write-Host "NDK: $ndkDir"
Write-Host '编译 arm64 Android xcam-lut (API 21)...'
$cflags = @('-O3', '-s', '-std=c11', '-Wall', '-Wextra', '-Wno-unused-function',
	'-Wno-unused-parameter', '-Wno-sign-compare', '-ffunction-sections', '-fdata-sections',
	'-Wl,--gc-sections', '-fPIE', '-pie')
& $clang @cflags -o $tmpExe (Join-Path $here 'xcam_lut.c')
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tmpExe)) {
	Write-Host 'NDK 编译失败，未替换现有 system/bin/xcam-lut。'
	if (Test-Path -LiteralPath $tmpExe) { Remove-Item -LiteralPath $tmpExe -Force }
	exit 2
}

$headers = & $readelf -h $tmpExe 2>&1
if ($LASTEXITCODE -ne 0 -or -not (($headers -join "`n") -match 'AArch64')) {
	Remove-Item -LiteralPath $tmpExe -Force
	Write-Host '产物不是 AArch64 ELF，拒绝发布。'
	exit 2
}
$dyn = & $readelf -d $tmpExe 2>&1
if ($LASTEXITCODE -ne 0) {
	Remove-Item -LiteralPath $tmpExe -Force
	Write-Host 'llvm-readelf 读取动态段失败，拒绝发布。'
	exit 2
}
$needed = @()
foreach ($line in $dyn) {
	if ($line -match '\(NEEDED\).*\[([^\]]+)\]') { $needed += $Matches[1] }
}
$allowed = @('libc.so', 'libdl.so', 'libm.so', 'liblog.so')
$bad = @($needed | Where-Object { $allowed -notcontains $_ })
if ($bad.Count -gt 0 -or $needed -notcontains 'libc.so') {
	Remove-Item -LiteralPath $tmpExe -Force
	Write-Host "动态依赖不符合预期（仅系统库 libc/libdl/libm/liblog）: $($needed -join ', ')"
	exit 2
}

$outDir = Split-Path $Output -Parent
if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
Move-Item -LiteralPath $tmpExe -Destination $Output -Force
$hash = (Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash.ToLowerInvariant()
$len = (Get-Item -LiteralPath $Output).Length
Write-Host "已生成 $Output ($len 字节)"
Write-Host "SHA256: $hash"
Write-Host "NEEDED: $($needed -join ', ')（均为 Android 系统库）"
exit 0
