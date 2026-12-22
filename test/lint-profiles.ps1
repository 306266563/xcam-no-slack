#  test/lint-profiles.ps1 —— 校验所有 profile 的 overrides.list 语法
#
#  为什么需要：overrides.list 的 `file|` 语法有 5 个字段，少写一个竖线
#  在设备上不会报错，只会"静默不生效"。这种错光看很难发现，必须机检。
#
#  用法: pwsh -File test/lint-profiles.ps1
[CmdletBinding()]
param([string]$Root = (Join-Path $PSScriptRoot '..'))

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path $Root).Path

$script:Fail = 0
$script:Pass = 0
$script:Warn = 0
function Ok   ($m) { $script:Pass++; Write-Host "  [ok]   $m" -ForegroundColor DarkGray }
function Bad  ($m) { $script:Fail++; Write-Host "  [FAIL] $m" -ForegroundColor Red }
function Warn ($m) { $script:Warn++; Write-Host "  [warn] $m" -ForegroundColor Yellow }

# 已知的合法 profile 名（用于校验 base 指向是否存在）
$KnownProfiles = @(
	Get-ChildItem (Join-Path $Root 'profiles') -Directory -ErrorAction SilentlyContinue |
		Select-Object -ExpandProperty Name
)

Write-Host "== 校验 profiles 语法 ==" -ForegroundColor Cyan
Write-Host "   已知档位: $($KnownProfiles -join ', ')`n"

$files = Get-ChildItem (Join-Path $Root 'profiles') -Recurse -File -Filter 'overrides.list' -ErrorAction SilentlyContinue
if (-not $files) { Bad "没有找到任何 overrides.list"; exit 1 }

foreach ($f in $files) {
	$rel = $f.FullName.Substring($Root.Length).TrimStart('\') -replace '\\', '/'
	$prof = $f.Directory.Name
	Write-Host "-- $rel" -ForegroundColor White

	$lines = Get-Content $f.FullName
	$cmdCount = 0
	$lineno = 0

	foreach ($line in $lines) {
		$lineno++
		$t = $line.Trim()
		if ($t -eq '' -or $t.StartsWith('#')) { continue }
		$cmdCount++

		# 拆指令
		$parts = $t -split '\|'
		$kind = $parts[0]

		switch ($kind) {
			'prop' {
				# prop|KEY|VALUE  -> 3 段
				if ($parts.Count -ne 3) {
					Bad "$rel`:$lineno prop 需要 3 段(prop|KEY|VALUE)，实际 $($parts.Count) 段: $t"
				} elseif ([string]::IsNullOrWhiteSpace($parts[1])) {
					Bad "$rel`:$lineno prop 的 KEY 为空"
				} else {
					Ok "$rel`:$lineno prop $($parts[1])=$($parts[2])"
				}
			}
			'thermal-raise' {
				# thermal-raise|DIR|GLOB|抬高量|上限 -> 5 段
				# thermal 配置是 INI 风格（[节名] + "键 值"），不是 key=value，
				# 所以单独一种指令。只改 set_point（CPU 降频触发点），
				# 不碰电池/LCD/热插拔等系统保护阈值。
				if ($parts.Count -ne 5) {
					Bad "${rel}:$lineno thermal-raise 需要 5 段（DIR|GLOB|抬高量|上限），实际 $($parts.Count) 段: $t"
				} elseif ($parts[3] -notmatch '^[0-9]+$' -or $parts[4] -notmatch '^[0-9]+$') {
					Bad "${rel}:$lineno thermal-raise 的抬高量与上限必须是数字: $t"
				} elseif ([int]$parts[3] -le 0) {
					Bad "${rel}:$lineno thermal-raise 的抬高量必须大于 0（本指令只抬高不降低）: $t"
				} elseif ([int]$parts[3] -gt 10000) {
					Bad "${rel}:$lineno thermal-raise 抬高量超过 10 度，过于激进（放热无界）: $t"
				} elseif ([int]$parts[4] -gt 60000) {
					Bad "${rel}:$lineno thermal-raise 上限超过 60 度，过于激进: $t"
				} elseif ([int]$parts[3] -gt [int]$parts[4]) {
					Bad "${rel}:$lineno thermal-raise 抬高量大于上限，永远不会生效: $t"
				} else {
					Ok "${rel}:$lineno thermal-raise $($parts[1])/$($parts[2]) +$($parts[3]) 上限 $($parts[4])"
				}
			}
			'xml-floor-auto' {
				# xml-floor-auto|标签|最小值[|范围] -> 3 或 4 段
				# 不写文件路径：运行时发现本机全部同族 morpho 配置。
				# 第 4 段是范围（可选）—— 把"按摄像头定向修改"搬进档位文件：
				#   省略/all/全部 | 主摄|main | 超广角|wide | 长焦|tele | 前置|front | 数字ID
				if ($parts.Count -ne 3 -and $parts.Count -ne 4) {
					Bad "${rel}:$lineno xml-floor-auto 需要 3 或 4 段（第4段=范围，可省略），实际 $($parts.Count) 段: $t"
				} elseif ($parts[2] -ne 'auto' -and $parts[2] -notmatch '^[0-9]+$') {
					Bad "${rel}:$lineno xml-floor-auto 的最小值必须是数字或 auto，实际: $($parts[2])"
				} elseif ($parts.Count -eq 4 -and [string]::IsNullOrWhiteSpace($parts[3])) {
					Bad "${rel}:$lineno xml-floor-auto 的范围为空（要么整段省略，要么写 主摄/长焦/all/数字ID）: $t"
				} else {
					$scope = if ($parts.Count -eq 4) { $parts[3] } else { '全部' }
					Ok "${rel}:$lineno xml-floor-auto $($parts[1]) >= $($parts[2]) 范围=$scope（运行时发现文件）"
				}
			}
			'xml-floor' {
				# xml-floor|文件路径|机型代号|标签|最小值 -> 5 段
				# 语义：只把 XML 标签抬高到至少 N，绝不降低（防把好配置改小）。
				if ($parts.Count -ne 5) {
					Bad "$rel`:$lineno xml-floor 需要 5 段，实际 $($parts.Count) 段: $t"
				} elseif ([string]::IsNullOrWhiteSpace($parts[1])) {
					Bad "$rel`:$lineno xml-floor 的路径为空"
				} elseif ($parts[4] -notmatch '^[0-9]+$') {
					Bad "$rel`:$lineno xml-floor 的最小值必须是数字，实际: $($parts[4])"
				} else {
					Ok "$rel`:$lineno xml-floor $($parts[3]) >= $($parts[4]) @ $($parts[1])"
				}
			}
			'prop-set' {
				# prop-set|KEY|VALUE -> 3 段
				# 语义：属性不存在也写，但只写内存（resetprop，断电即消失）。
				# 用于 persist.vendor.camera.* 这类相机 HAL 自读的键 ——
				# 它们本来不在系统属性里，用 prop-if-exists 会永远不写。
				if ($parts.Count -ne 3) {
					Bad "$rel`:$lineno prop-set 需要 3 段，实际 $($parts.Count) 段: $t"
				} elseif ([string]::IsNullOrWhiteSpace($parts[1])) {
					Bad "$rel`:$lineno prop-set 的 KEY 为空"
				} else {
					Ok "$rel`:$lineno prop-set $($parts[1])=$($parts[2])（不存在也写，仅内存）"
				}
			}
			'prop-if-exists' {
				# prop-if-exists|KEY|VALUE -> 3 段
				# 语义：只有该属性在本机已存在时才写。专为 MTK 设计，
				# 避免在没有公开键名清单的平台上编造键名。
				if ($parts.Count -ne 3) {
					Bad "$rel`:$lineno prop-if-exists 需要 3 段，实际 $($parts.Count) 段: $t"
				} elseif ([string]::IsNullOrWhiteSpace($parts[1])) {
					Bad "$rel`:$lineno prop-if-exists 的 KEY 为空"
				} else {
					Ok "$rel`:$lineno prop-if-exists $($parts[1])=$($parts[2])（本机无此键则跳过）"
				}
			}
			'file' {
				# file|DIR|GLOB|KEY|VALUE -> 5 段
				if ($parts.Count -ne 5) {
					Bad "$rel`:$lineno file 需要 5 段(file|DIR|GLOB|KEY|VALUE)，实际 $($parts.Count) 段: $t"
				} elseif (-not $parts[1].StartsWith('/')) {
					Bad "$rel`:$lineno file 的 DIR 必须是绝对路径: $($parts[1])"
				} elseif ([string]::IsNullOrWhiteSpace($parts[3])) {
					Bad "$rel`:$lineno file 的 KEY 为空"
				} else {
					Ok "$rel`:$lineno file $($parts[2]) @ $($parts[1]) -> $($parts[3])=$($parts[4])"
				}
			}
			'add' {
				# add|TARGET_DIR|FILENAME -> 3 段
				if ($parts.Count -ne 3) {
					Bad "$rel`:$lineno add 需要 3 段(add|TARGET_DIR|FILENAME)，实际 $($parts.Count) 段: $t"
				} elseif (-not $parts[1].StartsWith('/')) {
					Bad "$rel`:$lineno add 的 TARGET_DIR 必须是绝对路径: $($parts[1])"
				} elseif (Test-Path (Join-Path $Root "assets/leica/$($parts[2])")) {
					Ok "$rel`:$lineno add $($parts[2])（随包资源 assets/leica/，需 ENABLE_LIB=true；只读分区走叠加层）"
				} else {
					Warn "$rel`:$lineno add 需要 local/$($parts[2]) 存在且 ENABLE_LIB=true 才生效"
				}
			}
			'copy' {
				# copy|SRC_REL|DST_ABS -> 3 段
				if ($parts.Count -ne 3) {
					Bad "$rel`:$lineno copy 需要 3 段(copy|SRC_REL|DST_ABS)，实际 $($parts.Count) 段: $t"
				} elseif (-not $parts[2].StartsWith('/')) {
					Bad "$rel`:$lineno copy 的 DST 必须是绝对路径: $($parts[2])"
				} else {
					Warn "$rel`:$lineno copy 会替换 $($parts[2])，需 ENABLE_LIB=true"
				}
			}
			'raw' {
				Warn "$rel`:$lineno raw 指令在应用时会被忽略（安全策略）"
			}
			default {
				Bad "$rel`:$lineno 未知指令 '$kind': $t"
			}
		}
	}

	if ($cmdCount -eq 0) {
		# 空模板是允许的，但必须带标记
		# 别名档（用 base 继承父档）不写自己的条目是正常的，不该警告
		$hasBase = Test-Path (Join-Path (Split-Path $f.FullName -Parent) 'base')
		if ($hasBase) {
			Ok "$rel 是别名档（通过 base 继承），本身不需要条目"
		} elseif ($lines -match 'XCAM_EMPTY_TEMPLATE') {
			Ok "$rel 是空模板（有 XCAM_EMPTY_TEMPLATE 标记，会被自动选档跳过）"
		} else {
			Warn "$rel 没有任何生效条目，且没有空模板标记"
		}
	} else {
		Ok "$rel 共 $cmdCount 条生效指令"
	}

	# base 文件校验
	$baseFile = Join-Path $f.Directory.FullName 'base'
	if (Test-Path $baseFile) {
		$base = (Get-Content $baseFile | Where-Object { $_.Trim() -ne '' -and -not $_.Trim().StartsWith('#') } | Select-Object -First 1)
		if ($base) {
			$base = $base.Trim()
			if ($KnownProfiles -contains $base) {
				Ok "$rel 继承 base=$base（存在）"
			} elseif ($base -eq $prof) {
				Bad "$rel 的 base 指向自己，会造成继承环"
			} else {
				Bad "$rel 的 base=$base 不存在"
			}
		} else {
			Warn "$rel 有 base 文件但内容为空"
		}
	}
	Write-Host ""
}

# --- 继承环检测（A->B->A）-------------------------------------------------
Write-Host "-- 继承环检测" -ForegroundColor White
function Get-Base {
	param($Prof)
	$bf = Join-Path $Root "profiles/$Prof/base"
	if (-not (Test-Path $bf)) { return $null }
	$b = Get-Content $bf | Where-Object { $_.Trim() -ne '' -and -not $_.Trim().StartsWith('#') } | Select-Object -First 1
	if ($b) { return $b.Trim() } else { return $null }
}
$ringFound = $false
foreach ($p in $KnownProfiles) {
	$seen = New-Object System.Collections.Generic.List[string]
	$cur = $p
	while ($true) {
		if ($seen.Contains($cur)) {
			Bad "继承环: $($seen -join ' -> ') -> $cur"
			$ringFound = $true
			break
		}
		$seen.Add($cur)
		$next = Get-Base $cur
		if (-not $next) { break }
		$cur = $next
	}
}
if (-not $ringFound) { Ok "所有档位的继承链无环" }

Write-Host ""
Write-Host "== 结果 ==" -ForegroundColor Cyan
Write-Host "  通过: $script:Pass   警告: $script:Warn   失败: $script:Fail"
if ($script:Fail -gt 0) { Write-Host "`nprofile 语法有问题，必须修（静默不生效的条目很难在设备上发现）。" -ForegroundColor Red; exit 1 }
Write-Host "`nprofile 语法全部合法。警告项是提示，不是错误。" -ForegroundColor Green
exit 0
# ---------------------------------------------------------------------------
Section "平台隔离检查（防止 MTK 档继承高通基底）"
# ---------------------------------------------------------------------------
# 这是个真实修过的 bug：生成器曾硬编码 base=_base-qcom，导致所有 soc-mtk-*
# 世代档也继承了高通基底 —— 在 MTK 机器上会声明 camxoverridesettings.txt
# 这类根本不存在的文件条目，并注入 persist.vendor.camera.*（高通命名空间）。
foreach ($d in (Get-ChildItem $ProfilesDir -Directory | Where-Object { $_.Name -like 'soc-mtk-*' })) {
	$bf = Join-Path $d.FullName 'base'
	if (-not (Test-Path $bf)) {
		Warn "soc-mtk 档缺少 base 文件: $($d.Name)"
		continue
	}
	$parent = (Get-Content $bf -TotalCount 1).Trim()
	if ($parent -ne 'platform-mtk') {
		Fail "$($d.Name) 的父档是 $parent，应为 platform-mtk（MTK 不能继承高通基底）"
	} else {
		Ok "$($d.Name) 正确继承 platform-mtk"
	}
}
