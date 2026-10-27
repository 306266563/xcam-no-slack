#  test/no-md-in-module.ps1 —— 模块包里不能出现任何 .md
#
#  规则来源：说明文档属项目级，统一放 project-docs/，随用户刷入没有意义
#  （管理器里也读不到，只会把包撑大）。
#
#  为什么用门禁强制：靠人工记得必然漏。实测漏过一次，11 个 .md 全被打进了包。
#
#  查哪些位置：以 build.ps1 的 $Include 为准，只有它列出的路径会进 zip。
#  仓库根的 README.md 与 rust/ 下的说明是给代码托管首页看的，不进包，不该报。
#  判据必须与真实打包清单同源，不能在这里另写一份 —— 两份清单各写各的必然漂。
#
#  怎么找：有 git 就用 git 的索引（毫秒级）。不用 Get-ChildItem -Recurse 是因为
#  它会把 rust/xcamd/target 里 1864 个编译产物也遍历一遍，白花 30 秒。
#  git 不可用时退回递归扫描，功能一致只是慢。
#
#  用法: pwsh -NoProfile -File test/no-md-in-module.ps1
$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent

# 真实打包清单：从 build.ps1 的 $Include 解析
$packList = @()
$buildPs1 = Join-Path $Root 'build.ps1'
if (Test-Path $buildPs1) {
	$bt = Get-Content $buildPs1 -Raw -Encoding UTF8
	$mi = [regex]::Match($bt, '(?s)\$Include\s*=\s*@\((.*?)\)')
	if ($mi.Success) {
		$packList = @([regex]::Matches($mi.Groups[1].Value, "'([^']+)'") |
			ForEach-Object { $_.Groups[1].Value })
	}
}
if ($packList.Count -eq 0) {
	Write-Host "  没能从 build.ps1 里解析出 `$Include，判据无从锚定" -ForegroundColor Red
	Write-Host "  通过: 0   失败: 1"
	exit 1
}

# 这些目录里的 .md 本来就不入包
$SkipRe = '^project-docs/|(^|/)rust/|(^|/)target/|(^|/)dist/|(^|/)\.stage/|(^|/)local/|(^|/)run/'

$IsGit = $false
try {
	$null = & git -C $Root rev-parse --git-dir 2>$null
	if ($LASTEXITCODE -eq 0) { $IsGit = $true }
} catch { }

if ($IsGit) {
	# --cached: 已跟踪的；--others --exclude-standard: 新加但还没提交的（忽略 .gitignore 里的）
	$all = @(& git -C $Root ls-files --cached --others --exclude-standard '*.md' 2>$null)
	$all = @($all | Where-Object { $_ -and $_.Trim() })
} else {
	$all = @(Get-ChildItem -Path $Root -Recurse -File -Filter *.md -ErrorAction SilentlyContinue |
		ForEach-Object { $_.FullName.Substring($Root.Length + 1) -replace '\\', '/' })
}

$nDocs = @($all | Where-Object { $_ -match '^project-docs/' }).Count

# 只算落在打包清单里的：同名文件，或位于该目录之下
$mdInModule = @($all | Where-Object {
		$rel = $_
		if ($rel -match $SkipRe) { return $false }
		foreach ($p in $packList) {
			if ($rel -eq $p -or $rel.StartsWith("$p/")) { return $true }
		}
		return $false
	})

if ($mdInModule.Count -gt 0) {
	Write-Host "  会进包的 .md（必须移到 project-docs/）：" -ForegroundColor Red
	$mdInModule | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
	Write-Host ""
	Write-Host "  通过: 0   失败: $($mdInModule.Count)"
	exit 1
}

Write-Host "  会进包的 .md：0（打包清单 $($packList.Count) 项，project-docs/ 里 $nDocs 份不入包）"
Write-Host "  通过: 1   失败: 0"
exit 0
