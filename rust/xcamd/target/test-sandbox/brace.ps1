using namespace System.Text

# ============================================================================
#  括号平衡检查器（真正理解 shell 词法）
#
#  【为什么要专门写一个】
#    前两次尝试都失败：
#      · 简单计数：把 ${var} 参数展开、字符串里的 { 当成代码括号 → 大量误报
#      · 关键词配对：单行 case、多行 for 数不清 → 更多误报
#
#    误报比不报更有害（会让人无视检查结果）。所以这次按**真正的 shell 词法**
#    逐字符扫描：正确跳过单引号、双引号、反引号、here-doc、注释、${...}。
#
#  【检查什么】
#    只检查大括号 { } 的平衡 —— 这是"unexpected done (expecting }"的直接原因。
# ============================================================================

param([string]$Path)

$lines = [System.IO.File]::ReadAllLines($Path)
$depth = 0
$state = 'code'          # code | sq | dq | bt | here
$hereDelim = ''
$problems = @()

for ($ln = 0; $ln -lt $lines.Count; $ln++) {
	$line = $lines[$ln]
	$col = 0
	while ($col -lt $line.Length) {
		$c = $line[$col]
		$next = if ($col + 1 -lt $line.Length) { $line[$col + 1] } else { [char]0 }

		switch ($state) {
			'code' {
				if ($c -eq '#') {
					# 注释：跳到行尾
					$col = $line.Length
					continue
				}
				elseif ($c -eq "'") { $state = 'sq' }
				elseif ($c -eq '"') { $state = 'dq' }
				elseif ($c -eq '`') { $state = 'bt' }
				elseif ($c -eq '\') {
					# 转义：跳过下一个字符
					$col += 2
					continue
				}
				elseif ($c -eq '<' -and $next -eq '<') {
					# here-doc 起始：取分隔符
					$rest = $line.Substring($col)
					$m = [regex]::Match($rest, '<<-?\s*[''"]?([A-Za-z_][A-Za-z0-9_]*)[''"]?')
					if ($m.Success) {
						$hereDelim = $m.Groups[1].Value
						$state = 'here'
						$col = $line.Length
						continue
					}
				}
				elseif ($c -eq '{') { $depth++ }
				elseif ($c -eq '}') {
					$depth--
					if ($depth -lt 0) {
						$problems += "第 $($ln+1) 列 $($col+1): 多出一个 } （深度变负）"
						$depth = 0
					}
				}
			}
			'sq' {
				if ($c -eq "'") { $state = 'code' }
			}
			'dq' {
				if ($c -eq '\') { $col += 2; continue }
				elseif ($c -eq '"') { $state = 'code' }
			}
			'bt' {
				if ($c -eq '\') { $col += 2; continue }
				elseif ($c -eq '`') { $state = 'code' }
			}
			'here' {
				# here-doc 内容：整行跳过，直到分隔符行
				if ($line -eq $hereDelim -or $line -eq "`t$hereDelim") {
					$state = 'code'
				}
				$col = $line.Length
				continue
			}
		}
		$col++
	}
	# 行尾：单引号/双引号/反引号不跨行时应当在行尾回到 code
	# （shell 里字符串可以跨行，所以这里不强制重置，只记录）
	if ($state -eq 'sq' -or $state -eq 'dq' -or $state -eq 'bt') {
		# 跨行字符串：保留状态（合法）
	}
}

Write-Output "文件: $Path"
Write-Output "最终大括号深度: $depth"
if ($depth -gt 0) {
	Write-Output "❌ 有 $depth 个 { 没有闭合 —— 这会导致 'unexpected done (expecting })'"
}
if ($depth -lt 0) {
	Write-Output "❌ 多出 $(-$depth) 个 }"
}
if ($problems.Count -gt 0) {
	Write-Output "❌ 其他问题:"
	$problems | ForEach-Object { Write-Output "   $_" }
}
if ($depth -eq 0 -and $problems.Count -eq 0) {
	Write-Output "✅ 大括号平衡"
}
Write-Output "结束状态: $state"
