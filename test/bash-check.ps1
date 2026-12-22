# 权威 shell 语法检查 —— 用真 bash 跑 `sh -n`
#
# 为什么需要它：本仓库此前用自己手写的解析器查 shell 语法，
# 那些解析器在处理「双引号里嵌单引号再嵌 $( )」这类嵌套引号时
# 反复误报（至少三次把正确代码报成括号不平衡）。
# 设备的 `sh -n` 才是唯一权威判据，但每验证一次都要刷机。
#
# 现在发现 Windows 上装了 Git 就带着 bash（D:\Git\bin\bash.exe），
# 于是可以在本地跑同一条 `sh -n` —— 与设备判据一致，且不用刷机。
#
# 没装 Git 的机器上会优雅跳过（不误报失败）。

$ErrorActionPreference = 'Continue'

$root = Split-Path -Parent $PSScriptRoot

# 找 bash（Git for Windows 自带，可能在不同位置）
$bash = $null
foreach ($p in @(
    'D:\Git\bin\bash.exe',
    'D:\Git\usr\bin\bash.exe',
    'C:\Program Files\Git\bin\bash.exe',
    'C:\Program Files (x86)\Git\bin\bash.exe',
    "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
)) {
    if (Test-Path $p) { $bash = $p; break }
}
if (-not $bash) {
    $c = Get-Command bash -ErrorAction SilentlyContinue
    if ($c) { $bash = $c.Source }
}
if (-not $bash) {
    Write-Host "  [跳过] 未找到 bash（装了 Git for Windows 即可启用本检查）"
    Write-Host "  通过: 0   失败: 0   警告: 1"
    exit 0
}

$files = @(
    'customize.sh', 'post-fs-data.sh', 'service.sh', 'uninstall.sh', 'action.sh', 'diagnose.sh',
    'system/bin/xcam_common.sh', 'system/bin/xcam_apply.sh',
    'system/bin/xcamctl', 'system/bin/xcamweb', 'system/bin/xcam-scan',
    'system/bin/xcam-overlay', 'system/bin/xcam-iso', 'system/bin/xcam-night',
    'system/bin/xcam-libs', 'system/bin/xcam-fw',
    'system/etc/profile.d/xcam.sh'
)

$pass = 0; $fail = 0
foreach ($f in $files) {
    $p = Join-Path $root $f
    if (-not (Test-Path $p)) {
        Write-Host "  [缺失] $f"
        $fail++
        continue
    }
    # bash 需要 POSIX 风格路径
    $u = ($p -replace '\\', '/')
    $out = & $bash -n $u 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  [OK]   $f"
        $pass++
    } else {
        Write-Host "  [语法错误] $f"
        ($out | Select-Object -First 4) | ForEach-Object { Write-Host "         $_" }
        $fail++
    }
}

Write-Host ""
Write-Host "  bash: $bash"
Write-Host "  通过: $pass   失败: $fail"
if ($fail -gt 0) { exit 1 }
exit 0
