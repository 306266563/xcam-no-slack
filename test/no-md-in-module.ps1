# ============================================================================
#  test/no-md-in-module.ps1 —— 模块包里不能出现任何 .md
#
#  规则来源：说明文档属项目级，统一放 project-docs/，随用户刷入没有意义
#  （管理器里也读不到，只会把包撑大）。
#
#  为什么用门禁强制：靠人工记得必然漏。实测漏过一次，11 个 .md 全被打进了包。
#
#  怎么找：有 git 就用 git 的索引（毫秒级）。不用 Get-ChildItem -Recurse 是因为
#  它会把 rust/xcamd/target 里 1864 个编译产物也遍历一遍，白花 30 秒。
#  git 不可用时退回递归扫描，功能一致只是慢。
#
#  用法: pwsh -NoProfile -File test/no-md-in-module.ps1
# ============================================================================
$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent

# 这些位置本来就不入包，里面的 .md 不算
$SkipRe = '^project-docs/|(^|/)rust/|(^|/)target/|(^|/)dist/|(^|/)\.stage/|(^|/)local/|(^|/)run/'

$IsGit = $false
try {
	$null = & git -C $Root rev-parse --git-dir 2>$null
	if ($LASTEXITCODE -eq 0) { $IsGit = $true }
} catch { }

$mdInModule = @()
$nDocs = 0

if ($IsGit) {
	# --cached: 已跟踪的；--others --exclude-standard: 新加但还没提交的（忽略 .gitignore 里的）
	$all = @(& git -C $Root ls-files --cached --others --exclude-standard '*.md' 2>$null)
	$all = @($all | Where-Object { $_ -and $_.Trim() })
	$mdInModule = @($all | Where-Object { $_ -notmatch $SkipRe })
	$nDocs = @($all | Where-Object { $_ -match '^project-docs/' }).Count
} else {
	$skipDirs = '\\project-docs\\|\\target\\|\\dist\\|\\rust\\|\\\.git\\|\\\.stage\\|\\local\\|\\run\\'
	$mdInModule = @(Get-ChildItem -Path $Root -Recurse -File -Filter *.md -ErrorAction SilentlyContinue |
		Where-Object { $_.FullName -notmatch $skipDirs })
	$nDocs = (Get-ChildItem -Path $Root -Recurse -File -Filter *.md -ErrorAction SilentlyContinue |
		Where-Object { $_.FullName -match $skipDirs }).Count
}

if ($mdInModule.Count -gt 0) {
	Write-Host "  模块内发现 .md（必须移到 project-docs/）：" -ForegroundColor Red
	$mdInModule | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
	Write-Host ""
	Write-Host "  通过: 0   失败: $($mdInModule.Count)"
	exit 1
}

Write-Host "  模块内无 .md（project-docs/ 里有 $nDocs 份，不入包）"
Write-Host "  通过: 1   失败: 0"
exit 0
