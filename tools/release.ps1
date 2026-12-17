#  tools/release.ps1 —— 一键发版：打包 → tag → Release → update.json → push
#
#  发版顺序是固定的，漏一步管理器就看不到新版：
#    1. 从 module.prop 读 version / versionCode
#    2. 更新 update.json 的 version / versionCode / zipUrl / changelog
#    3. build.ps1 出包（门禁全跑完才出）
#    4. git tag + git push
#    5. gh release create 上传 zip
#    6. git push 带 update.json 的提交
#
#  参数：
#    -Changelog "文本"   管理器里显示的更新说明（一两句）
#    -Message "文本"     git commit 信息（默认 "发布 vX.Y.Z"）
#    -DryRun             只打印将执行的命令，不动任何东西
#    -Force              跳过交互确认
#
#  用法：
#    pwsh -NoProfile -File tools/release.ps1 -Changelog "修了什么"
#    pwsh -NoProfile -File tools/release.ps1 -DryRun
$ErrorActionPreference = 'Stop'

param(
	[string]$Changelog = '',
	[string]$Message = '',
	[switch]$DryRun,
	[switch]$Force
)

$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

# ---- 1. 读版本 -------------------------------------------------------------
$propText = Get-Content (Join-Path $Root 'module.prop') -Raw -Encoding UTF8
$Version = ([regex]::Match($propText, '(?m)^version=(.+)$')).Groups[1].Value.Trim()
$VersionCode = ([regex]::Match($propText, '(?m)^versionCode=(.+)$')).Groups[1].Value.Trim()
$PropId = ([regex]::Match($propText, '(?m)^id=(.+)$')).Groups[1].Value.Trim()
$Name = ([regex]::Match($propText, '(?m)^name=(.+)$')).Groups[1].Value.Trim()
if (-not $Name) { $Name = $PropId }
if (-not $Version -or -not $VersionCode) { throw 'module.prop 缺少 version 或 versionCode' }
if (-not $Version.StartsWith('v')) { throw "version 应以 v 开头：$Version" }
if ($VersionCode -notmatch '^\d+$') { throw "versionCode 应为纯数字：$VersionCode" }

# 版本号与 versionCode 必须同步递进（1.4.0 -> 11400）
$expectCode = ($Version.TrimStart('v') -replace '\.', '') + '00'
if ($VersionCode -ne $expectCode) {
	Write-Warning "versionCode=$VersionCode 与 version=$Version 不匹配（按规则应为 $expectCode）"
}

# 资产名只用 ASCII：GitHub 会把非 ASCII 文件名剥成 "-vX.Y.Z.zip"，zipUrl 直接 404
$ZipName = "xcam_no_slack-$Version.zip"
$ZipPath = Join-Path $Root "dist\$ZipName"
$OwnerRepo = '306266563/xcam-no-slack'
$Tag = $Version
$ReleaseTitle = "相机不摆烂 $Version"
$ZipUrl = "https://github.com/$OwnerRepo/releases/download/$Tag/$ZipName"
$RepoUrl = "https://github.com/$OwnerRepo"
$RawBase = "https://raw.githubusercontent.com/$OwnerRepo/master"
$UpdateJsonPath = Join-Path $Root 'update.json'

if (-not $Message) { $Message = "发布 $Version" }
if (-not $Changelog) { throw '缺少 -Changelog（管理器里显示的更新说明）' }

Write-Host "== 发布 $Version（versionCode $VersionCode）==" -ForegroundColor Cyan
Write-Host "  仓库: $OwnerRepo"
Write-Host "  包名: $ZipName"
Write-Host "  更新说明: $Changelog"
Write-Host ""

# ---- 2. 更新 update.json ---------------------------------------------------
$update = [ordered]@{
	version     = $Version
	versionCode = $VersionCode
	zipUrl      = $ZipUrl
	changelog   = $Changelog
}
$updateJson = $update | ConvertTo-Json -Depth 3
# ConvertTo-Json 在 Windows PowerShell 5 会输出 CRLF；用 .NET 写 UTF-8 无 BOM 并确保 LF
$updateJson = ($updateJson -replace "`r`n", "`n") + "`n"

if ($DryRun) {
	Write-Host "[dry-run] 将写入 update.json:" -ForegroundColor Yellow
	Write-Host $updateJson
} else {
	[System.IO.File]::WriteAllText($UpdateJsonPath, $updateJson, (New-Object System.Text.UTF8Encoding($false)))
	Write-Host "  update.json 已更新" -ForegroundColor Green
}

# ---- 3. 打包（门禁在内） ---------------------------------------------------
if ($DryRun) {
	Write-Host "[dry-run] pwsh -NoProfile -File build.ps1" -ForegroundColor Yellow
} else {
	& pwsh -NoProfile -File (Join-Path $Root 'build.ps1')
	if ($LASTEXITCODE -ne 0) { throw 'build.ps1 失败，中止发版' }
}
if (-not (Test-Path $ZipPath)) { throw "找不到构建产物：$ZipPath" }

# ---- 4. 确认 ---------------------------------------------------------------
if (-not $DryRun -and -not $Force) {
	$ans = Read-Host "将推送到 $RepoUrl（tag $Tag + Release 资产 $ZipName）。确认？(y/N)"
	if ($ans -notmatch '^[yY]') { Write-Host '已取消，未推送。' -ForegroundColor Yellow; exit 0 }
}

# ---- 5. 提交 update.json ---------------------------------------------------
if ($DryRun) {
	Write-Host "[dry-run] git add update.json module.prop" -ForegroundColor Yellow
	Write-Host "[dry-run] git commit -m `"$Message`"" -ForegroundColor Yellow
	Write-Host "[dry-run] git tag $Tag" -ForegroundColor Yellow
	Write-Host "[dry-run] git push origin master --tags" -ForegroundColor Yellow
	Write-Host "[dry-run] gh release create $Tag `"$ZipPath`" --title `"$ReleaseTitle`" --notes `"$Changelog`"" -ForegroundColor Yellow
	Write-Host "[dry-run] git push origin master" -ForegroundColor Yellow
	exit 0
}

& git add update.json module.prop
& git commit -m $Message
if ($LASTEXITCODE -ne 0) { throw 'git commit 失败' }

# ---- 6. 推送代码与 tag -----------------------------------------------------
& git tag $Tag
& git push origin master
if ($LASTEXITCODE -ne 0) { throw 'git push master 失败' }
& git push origin $Tag
if ($LASTEXITCODE -ne 0) { throw 'git push tag 失败' }

# ---- 7. 建 Release 上传 zip ------------------------------------------------
& gh release create $Tag $ZipPath --title $ReleaseTitle --notes $Changelog
if ($LASTEXITCODE -ne 0) { throw 'gh release create 失败' }

Write-Host ""
Write-Host "== 发布完成 ==" -ForegroundColor Green
Write-Host "  Release : $RepoUrl/releases/tag/$Tag"
Write-Host "  update  : $RawBase/update.json"
