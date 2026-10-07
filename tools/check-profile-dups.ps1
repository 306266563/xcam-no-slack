# 检查各档位条目是否在其完整继承链的祖先里已存在（=冗余）
# ⚠ 必须走完整条链：只查直接父档会漏判（soc-qcom-845 自己是 0 条，
#   真正的内容在它的父档 _base-qcom 里）。
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot

function Get-ActiveEntries($name) {
	$f = Join-Path $Root "profiles\$name\overrides.list"
	if (-not (Test-Path $f)) { return @() }
	return @(Get-Content $f | Where-Object { $_.Trim() -ne '' -and -not $_.Trim().StartsWith('#') } |
		ForEach-Object { ($_ -replace '\s+$', '') })
}

function Get-Chain($name) {
	$chain = @()
	$cur = $name
	while ($cur -and ($chain -notcontains $cur)) {
		$chain += $cur
		$b = Join-Path $Root "profiles\$cur\base"
		$cur = if (Test-Path $b) { (Get-Content $b -Raw).Trim() } else { $null }
	}
	return $chain
}

Write-Host "== 档位条目冗余检查（沿完整继承链）==" -ForegroundColor Cyan
Write-Host ""

$dirs = Get-ChildItem (Join-Path $Root 'profiles') -Directory | Sort-Object Name
foreach ($d in $dirs) {
	$chain = Get-Chain $d.Name
	$own = Get-ActiveEntries $d.Name
	if ($own.Count -eq 0) { continue }
	# 祖先（不含自己）的全部条目
	$anc = @()
	foreach ($a in ($chain | Select-Object -Skip 1)) { $anc += Get-ActiveEntries $a }
	# 精确重复：整行相同
	$dupExact = @($own | Where-Object { $anc -contains $_ })
	# 语义重复：同一 KEY 被祖先写过（值可能不同 -> 自己的会覆盖祖先，属于"有意的覆盖"）
	$dupsem = @()
	foreach ($e in $own) {
		$k = ($e -split '\|')[1]
		if (-not $k) { continue }
		$hit = @($anc | Where-Object { ($_ -split '\|')[1] -eq $k })
		if ($hit.Count -gt 0) {
			$same = @($hit | Where-Object { $_ -eq $e })
			if ($same.Count -eq 0) { $dupsem += "$e   (祖先写的是: $($hit -join ' / '))" }
		}
	}
	if ($dupExact.Count -gt 0 -or $dupsem.Count -gt 0) {
		Write-Host "--- $($d.Name)  链: $($chain -join ' -> ')" -ForegroundColor Yellow
		Write-Host "    自身 $($own.Count) 条"
		foreach ($x in $dupExact) { Write-Host "    [整行重复] $x" -ForegroundColor Red }
		foreach ($x in $dupsem) { Write-Host "    [同键覆盖] $x" -ForegroundColor DarkYellow }
		Write-Host ""
	}
}
