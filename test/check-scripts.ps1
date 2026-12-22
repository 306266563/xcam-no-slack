#  test/check-scripts.ps1 —— 无 bash 环境下的 shell 脚本静态检查
#
#  背景：打包机上没有 bash / WSL，没法 `sh -n`。但 Android 上脚本最常炸的
#  就那几类问题，可以机检。本脚本只报告确定的问题，不敢保证的宁可不报，
#  否则假阳性会把真问题淹掉（这个检查器第一版就有 3 类假阳性）。
#
#  检查项：
#    1. UTF-8 BOM（会让 #!/system/bin/sh 失效）
#    2. 换行符必须是 LF（CRLF 会让 Android 的 sh 报错）
#    3. 第一行必须是 #!
#    4. Windows 路径残留
#    5. case 集合数（case/esac、do/done 配对；按"集合差"判定，抗跨行）
#    6. 引号闭合（跨行累计，能区分"行内单个撇号"和"真的没闭合"）
#    7. here-doc 起止标记配对
#
#  用法: pwsh -File test/check-scripts.ps1
[CmdletBinding()]
param([string]$Root = (Join-Path $PSScriptRoot '..'))

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path $Root).Path

$Targets = @(
	'customize.sh',
	'post-fs-data.sh',
	'action.sh',
	'uninstall.sh',
	'system/etc/profile.d/xcam.sh',
	'diagnose.sh',
	'service.sh',
	'system/bin/xcam_common.sh',
	'system/bin/xcam_apply.sh',
	'system/bin/xcamctl',
	'system/bin/xcam-iso',
	'system/bin/xcam-night',
	'system/bin/xcam-libs',
	'system/bin/xcam-fw',
	'system/bin/xcamweb',
	'system/bin/xcam-scan',
	'system/bin/xcam-overlay',
	'build.sh',
	'test/run-tests.sh'
)

$script:Fail = 0
$script:Pass = 0
function Report-Ok   ($m) { $script:Pass++; Write-Host "  [ok]   $m" -ForegroundColor DarkGray }
function Report-Fail ($m) { $script:Fail++; Write-Host "  [FAIL] $m" -ForegroundColor Red }

# ---------------------------------------------------------------------------
# 逐行扫描，返回 (代码文本, 引号是否闭合, here-doc 起始标记)
# 规则：
#   · 不在引号里遇到 #  → 之后是注释，丢弃
#   · '...' 里一切字符都是字面量（包括 #）
#   · "..." 里 # 也是字面量
#   · [...] 括号表达式内不切换引号状态（case 模式里常见 [Xx]）
# ---------------------------------------------------------------------------
function Get-CodeParts {
	param([string[]]$Lines, [ref]$State)

	$here = $State.Value.Here
	$results = @()
	# 引号不是两个布尔值：$(...) 里的引号属于另一层词法上下文。比如
	#   _sql="$(printf '%s' "$path" | sed "s/'/''/g")"
	# 外层双引号里的单引号是字面量，不能把整行之后的内容都当成单引号字符串。
	# 用上下文栈分别记录普通代码、单引号、双引号和命令替换内的括号层数。
	$stack = $State.Value.Frames
	if ($null -eq $stack) {
		$stack = New-Object System.Collections.ArrayList
		[void]$stack.Add([pscustomobject]@{ Kind = 'U'; Depth = 0; Bracket = 0; Cmd = $false })
	}

	for ($li = 0; $li -lt $Lines.Count; $li++) {
		$line = $Lines[$li]
		$lineNo = $li + 1

		# here-doc 正文整段跳过
		if ($here) {
			if ($line.Trim() -eq $here) { $here = $null }
			$results += [pscustomobject]@{ Line = $lineNo; Code = ''; InS = (@($stack | Where-Object Kind -eq 'S').Count -gt 0); InD = (@($stack | Where-Object Kind -eq 'D').Count -gt 0) }
			continue
		}

		$sb = New-Object System.Text.StringBuilder
		$i = 0
		while ($i -lt $line.Length) {
			$c = $line[$i]
			$top = $stack[$stack.Count - 1]

			if ($top.Kind -eq 'S') {
				if ($c -eq "'") { $stack.RemoveAt($stack.Count - 1); [void]$sb.Append($c) }
				$i++; continue
			}
			if ($top.Kind -eq 'D') {
				if ($c -eq '\') {
					[void]$sb.Append($c)
					if ($i + 1 -lt $line.Length) { $i += 2 } else { $i++ }
					continue
				}
				if ($c -eq '"') { $stack.RemoveAt($stack.Count - 1); [void]$sb.Append($c); $i++; continue }
				if ($c -eq '$' -and $i + 1 -lt $line.Length -and $line[$i + 1] -eq '(') {
					[void]$stack.Add([pscustomobject]@{ Kind = 'U'; Depth = 0; Bracket = 0; Cmd = $true })
					[void]$sb.Append('$('); $i += 2; continue
				}
				$i++; continue
			}
			# 普通代码（含 $(...) 内部）
			if ($top.Bracket -gt 0) {
				if ($c -eq ']') { $top.Bracket-- }
				[void]$sb.Append($c); $i++; continue
			}
			if ($c -eq '#') { break }              # 注释
			if ($c -eq '[') { $top.Bracket++; [void]$sb.Append($c); $i++; continue }
			if ($c -eq "'") {
				[void]$stack.Add([pscustomobject]@{ Kind = 'S' }); [void]$sb.Append($c); $i++; continue
			}
			if ($c -eq '"') {
				[void]$stack.Add([pscustomobject]@{ Kind = 'D' }); [void]$sb.Append($c); $i++; continue
			}
			if ($c -eq '\') {
				[void]$sb.Append($c)
				if ($i + 1 -lt $line.Length) { $i += 2 } else { $i++ }
				continue
			}
			if ($c -eq '$' -and $i + 1 -lt $line.Length -and $line[$i + 1] -eq '(') {
				[void]$stack.Add([pscustomobject]@{ Kind = 'U'; Depth = 0; Bracket = 0; Cmd = $true })
				[void]$sb.Append('$('); $i += 2; continue
			}
			if ($c -eq '(') { $top.Depth++; [void]$sb.Append($c); $i++; continue }
			if ($c -eq ')') {
				if ($top.Depth -gt 0) { $top.Depth-- }
				elseif ($top.Cmd) { $stack.RemoveAt($stack.Count - 1) }
				[void]$sb.Append($c); $i++; continue
			}
			[void]$sb.Append($c); $i++
		}

		$code = $sb.ToString()

		# here-doc 起始标记
		$m = [regex]::Match($code, '<<-?\s*[''"]?([A-Za-z_][A-Za-z0-9_]*)[''"]?')
		if ($m.Success) { $here = $m.Groups[1].Value }

		$results += [pscustomobject]@{ Line = $lineNo; Code = $code; InS = (@($stack | Where-Object Kind -eq 'S').Count -gt 0); InD = (@($stack | Where-Object Kind -eq 'D').Count -gt 0) }
	}

	$State.Value.Frames = $stack
	$State.Value.InS = (@($stack | Where-Object Kind -eq 'S').Count -gt 0)
	$State.Value.InD = (@($stack | Where-Object Kind -eq 'D').Count -gt 0)
	$State.Value.Here = $here
	return $results
}

Write-Host "== shell 脚本静态检查 ==" -ForegroundColor Cyan
Write-Host "   根目录: $Root`n"

foreach ($t in $Targets) {
	$path = Join-Path $Root ($t -replace '/', '\')
	if (-not (Test-Path $path)) { Report-Fail "$t 不存在"; continue }

	Write-Host "-- $t" -ForegroundColor White
	$bytes = [System.IO.File]::ReadAllBytes($path)

	# 1. BOM
	if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
		Report-Fail "存在 UTF-8 BOM"
	} else { Report-Ok "无 BOM" }

	# 2. CRLF
	$crlf = 0
	for ($i = 0; $i -lt $bytes.Length - 1; $i++) {
		if ($bytes[$i] -eq 13 -and $bytes[$i + 1] -eq 10) { $crlf++ }
	}
	if ($crlf -gt 0) { Report-Fail "存在 $crlf 处 CRLF" } else { Report-Ok "换行符为 LF" }

	$text  = [System.Text.Encoding]::UTF8.GetString($bytes)
	$lines = $text -split "`n"

	# 3. shebang
	if ($lines[0].StartsWith('#!')) { Report-Ok "shebang: $($lines[0].Trim())" }
	else { Report-Fail "第一行不是 #!（实际: $($lines[0])）" }

	# 4. Windows 路径（字符串里出现反斜杠）
	$badWin = @()
	for ($i = 0; $i -lt $lines.Count; $i++) {
		if ($lines[$i] -match '^\s*#') { continue }
		if ($lines[$i] -match '[A-Za-z]:\\\\' -or $lines[$i] -match '\\\\') { $badWin += ($i + 1) }
	}
	if ($badWin.Count -gt 0) { Report-Fail "疑似 Windows 路径 (行 $($badWin -join ','))" }
	else { Report-Ok "无 Windows 路径残留" }

	# 5. 结构：case/esac、do/done 按集合差判定（抗跨行；if/fi 因单行写法太多不判）
	$state = [pscustomobject]@{ InS = $false; InD = $false; Here = $null; Frames = $null }
	$ref   = [ref]$state
	$parts = Get-CodeParts -Lines $lines -State $ref

	$caseN = 0; $esacN = 0; $doN = 0; $doneN = 0
	foreach ($p in $parts) {
		$code = $p.Code
		# 词边界统计：避免把变量名里的 case/done 算进去
		$caseN += ([regex]::Matches($code, '(^|[\s;&|(])case[\s]')).Count
		$esacN += ([regex]::Matches($code, '(^|[\s;&|])esac([\s;]|$)')).Count
		$doN   += ([regex]::Matches($code, '(^|[\s;&|])do([\s;]|$)')).Count
		$doneN += ([regex]::Matches($code, '(^|[\s;&|])done([\s;]|$)')).Count
	}
	if ($caseN -eq $esacN) { Report-Ok "case/esac 配对 ($caseN)" }
	else { Report-Fail "case=$caseN 但 esac=$esacN（不配对）" }

	if ($doN -eq $doneN) { Report-Ok "do/done 配对 ($doN)" }
	else { Report-Fail "do=$doN 但 done=$doneN（不配对）" }

	# 6. 引号闭合（跨行累计；文件末尾仍未闭合才是真问题）
	if ($ref.Value.InS) { Report-Fail "文件结束时单引号仍未闭合" }
	elseif ($ref.Value.InD) { Report-Fail "文件结束时双引号仍未闭合" }
	else { Report-Ok "引号全部闭合" }

	# 7. here-doc
	if ($ref.Value.Here) { Report-Fail "here-doc 未闭合: $($ref.Value.Here)" }
	else { Report-Ok "here-doc 配对" }

	Write-Host ""
}

# ---------------------------------------------------------------------------
Write-Host "`n-- 未定义的函数调用（静默失败的头号杀手）" -ForegroundColor White
# 为什么必须查这个：
#   xcam_common.sh 里曾经调用一个叫 _conf_init_applied 的函数，但它根本不存在
#   （早期叫 xc_conf_init_applied，清理死代码时删了定义，调用点漏改）。
#   调用不存在的函数返回 127，在 set -e 下会让整个安装脚本终止 ——
#   表现就是"刷写失败"，而且没有任何提示。这类问题靠肉眼几乎查不出来。
$depFiles = @()
foreach ($rel in $Targets) {
	$fp = Join-Path $Root $rel
	if (Test-Path $fp) { $depFiles += Get-Item $fp }
}
$allDefs = @{}
foreach ($f in $depFiles) {
	$t = Get-Content $f.FullName -Raw -ErrorAction SilentlyContinue
	if (-not $t) { continue }
	foreach ($m in [regex]::Matches($t, '(?m)^\s*([a-zA-Z_][a-zA-Z0-9_]*)\s*\(\)\s*\{')) { $allDefs[$m.Groups[1].Value] = $f.Name }
}
$undef = @()
foreach ($f in $depFiles) {
	$raw = Get-Content $f.FullName -Raw -ErrorAction SilentlyContinue
	if (-not $raw) { continue }
	$ln = 0
	foreach ($l in ($raw -split "`n")) {
		$ln++
		if ($l.TrimStart().StartsWith('#')) { continue }
		foreach ($m in [regex]::Matches($l, '(?:^|;|&&|\|\|)\s*(_?xc_[a-z0-9_]*)\s*(?=[\s;|&)]|$)(?![=])')) {
			$nm = $m.Groups[1].Value
			if ($l -match ("^\s*" + [regex]::Escape($nm) + "\s*\(\)")) { continue }
			if ($l -match ([regex]::Escape($nm) + "\s*=")) { continue }
			if ($allDefs.ContainsKey($nm)) { continue }
			$undef += "$($f.Name):$ln 调用了未定义的 $nm"
		}
	}
}
if ($undef.Count -eq 0) { Report-Ok "没有调用未定义的 xc_* 函数（共 $($allDefs.Count) 个定义）" }
else { $undef | Sort-Object -Unique | ForEach-Object { Report-Fail $_ } }
Write-Host "== 结果 ==" -ForegroundColor Cyan
Write-Host "  通过检查项: $script:Pass"
Write-Host "  失败检查项: $script:Fail"
if ($script:Fail -gt 0) {
	Write-Host "`n上面的失败项必须修。本脚本不能替代真机上的 sh -n。" -ForegroundColor Yellow
	exit 1
}
Write-Host "`n静态检查全部通过。" -ForegroundColor Green
Write-Host "（逻辑验证仍需在真机上跑 test/run-tests.sh）" -ForegroundColor DarkGray
exit 0
# ---------------------------------------------------------------------------
# 回归检查：xcamctl 里"会改文件"的分支必须带 RISK_LEVEL 门控
# 教训：重写 night-tune 的 apply 分支时漏掉了门控，导致手动模式会绕过
#       "默认绝不动系统文件"的保证。这类遗漏靠肉眼审不出来，得有自动检查。
# ---------------------------------------------------------------------------
$ctl = Join-Path $root 'system/bin/xcamctl'
if (Test-Path $ctl) {
    $lines = Get-Content $ctl
    # 找 night-tune 的 apply) 分支，检查其中是否出现 RISK_LEVEL
    $inApply = $false; $depth = 0; $hasGate = $false; $start = 0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if (-not $inApply -and $lines[$i] -match '^\s*apply\)') { $inApply = $true; $start = $i; continue }
        if ($inApply) {
            if ($lines[$i] -match 'RISK_LEVEL') { $hasGate = $true }
            if ($lines[$i] -match '^\s*revert\)') { break }
        }
    }
    if ($hasGate) {
        Ok "xcamctl night-tune apply 分支带 RISK_LEVEL 门控"
    } else {
        Bad "xcamctl night-tune apply 分支缺少 RISK_LEVEL 门控 —— 会绕过默认不改文件的保证"
    }
}
