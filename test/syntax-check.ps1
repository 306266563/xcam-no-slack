# ============================================================================
#  syntax-check.ps1 —— 打包前的 shell 静态守门
#
#  为什么要有这一步
#    真实事故：删云控功能时只删了 if，留下了 else/fi，xcamweb 产生语法错误。
#    shell 是整体解析后才执行的 —— 一个语法错误会让整个脚本一行都跑不起来，
#    表现为刷入失败（Error: Failed to install module script），
#    而前面输出看起来完全正常，极难定位。
#
#  设计原则：宁可漏报，不可误报
#    我先后写过两版更"全面"的检查器，都会误报：
#      · 把 ${var} 参数展开当括号 → 报"函数未闭合"
#      · 把多行 for 的续行数成两个 for → 报"未闭合"
#      · 剥离字符串后破坏单行 case → 报"case 未闭合"
#    误报比不报更有害：会让人开始无视检查结果。
#
#    所以这里只做确定无疑的检查：
#      1. 已移除功能的残留关键词（云控/WebUI）—— 这直接对应上面的真实事故
#      2. here-doc 结束符缺失 —— 会让后续内容被当成命令执行
#      3. CRLF、缺失 shebang
#      4. 收尾关键字出现在明显非法的位置（行首孤立）
#
#    真正的语法验证用设备上的 sh -n（发布前跑一次诊断包）。
# ============================================================================
$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent

$Targets = @(
	'customize.sh', 'action.sh', 'uninstall.sh', 'service.sh', 'diagnose.sh',
	'system/etc/profile.d/xcam.sh',
	'system/bin/xcam_common.sh', 'system/bin/xcam_apply.sh', 'system/bin/xcamctl',
	'system/bin/xcam-iso', 'system/bin/xcam-night', 'system/bin/xcam-libs',
	'system/bin/xcam-fw', 'system/bin/xcamweb', 'system/bin/xcam-scan',
	'system/bin/xcam-overlay'
)

# 已移除功能的关键词 —— 出现在代码里（非注释）就是删漏了
$RemovedFeatureKeywords = @(
	'云端凭据', 'ENABLE_CLOUD_SYNC', 'XC_CLOUD_STATE',
	'cmd_cloud', 'cmd_sources', 'cmd_fetch_source',
	'xcam-sources', 'sources.seed',
	'innerHTML', 'isSafeHttpUrl', 'isAllowedCommand',
	'normalizeExecResult'
)

$pass = 0; $fail = 0
function Ok($m)  { Write-Host "  [ok]   $m"; $script:pass++ }
function Bad($m) { Write-Host "  [FAIL] $m" -ForegroundColor Red; $script:fail++ }

Write-Host "== shell 静态守门（高置信度）==" -ForegroundColor Cyan

foreach ($rel in $Targets) {
	$p = Join-Path $Root $rel
	if (-not (Test-Path $p)) { continue }
	$lines = Get-Content $p
	$problems = @()

	# ---- 标记 here-doc 范围 ----
	$inHere = @{}
	$i = 0
	while ($i -lt $lines.Count) {
		$code = ($lines[$i] -split '(?<!\\)#')[0]
		$m = [regex]::Match($code, '<<-?\s*[''"]?([A-Za-z_][A-Za-z0-9_]*)')
		if ($m.Success) {
			$d = $m.Groups[1].Value
			$end = -1
			for ($k = $i + 1; $k -lt $lines.Count; $k++) {
				if ($lines[$k] -eq $d) { $end = $k; break }
			}
			if ($end -lt 0) {
				$problems += "第 $($i+1) 行 here-doc <<$d 没有结束符 —— 后续内容会被当成命令执行"
				break
			}
			for ($k = $i; $k -le $end; $k++) { $inHere[$k] = $true }
			$i = $end + 1
			continue
		}
		$i++
	}

	# ---- 1) 已移除功能的残留 ----
	for ($n = 0; $n -lt $lines.Count; $n++) {
		if ($inHere.ContainsKey($n)) { continue }
		if ($lines[$n].TrimStart().StartsWith('#')) { continue }
		foreach ($kw in $RemovedFeatureKeywords) {
			if ($lines[$n].IndexOf($kw) -ge 0) {
				$problems += "第 $($n+1) 行 残留已移除功能的关键词: $kw"
			}
		}
	}

	# ---- 2) 收尾关键字出现在行首且缩进为 0（多半是孤儿）----
	# 行首顶格的 else/fi/done/esac 几乎总是删漏的残骸：
	# 正常代码里它们都缩进在块内。
	for ($n = 0; $n -lt $lines.Count; $n++) {
		if ($inHere.ContainsKey($n)) { continue }
		$l = $lines[$n]
		if ($l -match '^(else|fi|done|esac)\s*;?\s*$') {
			# 允许：函数体的收尾（前一非空行缩进更深）
			$prev = ''
			for ($k = $n - 1; $k -ge 0; $k--) {
				if ($lines[$k].Trim() -ne '') { $prev = $lines[$k]; break }
			}
			if ($prev -match '^\S' -and $prev -notmatch '^(fi|done|esac|else|\})') {
				$problems += "第 $($n+1) 行顶格 $($Matches[1]) —— 疑似删代码时留下的孤儿"
			}
		}
	}

	# ---- 3) 换行与 shebang ----
	$raw = [System.IO.File]::ReadAllText($p)
	if ($raw.Contains("`r`n")) { $problems += "文件含 CRLF 换行（Android 上会执行失败）" }
	if (-not $raw.StartsWith('#!/')) { $problems += "缺少 shebang" }

	if ($problems.Count -eq 0) { Ok "$rel" }
	else {
		Bad "$rel 有 $($problems.Count) 处问题:"
		$problems | Select-Object -First 6 | ForEach-Object { Write-Host "         $_" -ForegroundColor Red }
	}
}

# ---------------------------------------------------------------------------
# here-doc 起止配对 —— 这是真实事故的根因，必须永久拦住
#
# 事故：xc_device_registry() 里的 `cat <<'EOF'` 起始行被误删，只留下 EOF。
# 后果链：
#   函数体第一行变成命令 → 函数定义永远不会完成 → 注册表 56 行数据被当命令
#   逐行执行（几百行 "xxx: not found"）→ 所有依赖该函数的函数一起失效
#   → 模块核心功能全废、刷入失败。
#
# 为什么之前没发现：here-doc 结束符在、数据在、`sh -n` 也说语法正确
#   （toybox sh 对这部分宽容），但运行时行为完全错误。
#   所以必须专门检查"有结束符必有起始"。
# ---------------------------------------------------------------------------
Write-Host "`n-- here-doc 起止配对" -ForegroundColor White
# 事故：xc_device_registry() 里的 here-doc 起始行被误删，只留下 EOF。
# 后果：函数定义永不完成 → 注册表 56 行数据被当命令执行 → 模块核心功能全废。
# 判据：只检查已知的 here-doc 分隔符名，跳过 shell 关键字与普通命令，
#       避免把 `continue` / `break` 这类合法顶格命令误判成结束符。
$HereDocNames = @('EOF', 'PY', 'XCAMEOF', 'EOFMARK', 'HEREDOC', 'END', 'TXT')
$hdBad = 0
$hdChecked = 0
foreach ($rel in $Targets) {
	$p = Join-Path $Root $rel
	if (-not (Test-Path $p)) { continue }
	$lines = Get-Content $p

	foreach ($d in $HereDocNames) {
		# 起始（排除注释行）
		$starts = @()
		for ($n = 0; $n -lt $lines.Count; $n++) {
			if ($lines[$n].TrimStart().StartsWith('#')) { continue }
			if ($lines[$n] -match ("<<-?\s*['`"]?" + [regex]::Escape($d) + "['`"]?(\s|$)")) { $starts += ($n + 1) }
		}
		# 结束符（顶格或制表符缩进）
		$ends = @()
		for ($n = 0; $n -lt $lines.Count; $n++) {
			if ($lines[$n] -eq $d -or $lines[$n] -eq "`t$d") { $ends += ($n + 1) }
		}
		if ($ends.Count -eq 0 -and $starts.Count -eq 0) { continue }
		$hdChecked++
		if ($ends.Count -gt $starts.Count) {
			Bad "$rel : here-doc '$d' 有 $($ends.Count) 个结束符（第 $($ends -join ',') 行）但只有 $($starts.Count) 个起始 —— 中间内容会被当成命令执行"
			$hdBad++
		} elseif ($starts.Count -gt $ends.Count) {
			Bad "$rel : here-doc '$d' 有 $($starts.Count) 个起始（第 $($starts -join ',') 行）但没有结束符"
			$hdBad++
		}
	}
}
if ($hdBad -eq 0) { Ok "here-doc 起止配对完整（检查了 $hdChecked 组）" }
Write-Host "`n== 结果 ==" -ForegroundColor White
Write-Host "  通过: $pass   失败: $fail"
if ($fail -gt 0) { exit 1 }
Write-Host "  提醒：权威语法验证请在设备上跑 sh -n（见 dist/诊断包/语法自检.zip）" -ForegroundColor DarkGray
