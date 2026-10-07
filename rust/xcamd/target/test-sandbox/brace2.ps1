using namespace System.Text

# shell 大括号平衡检查（简化但正确的词法）
# 关键：${...} 是参数展开，不是代码块，必须整体跳过
param([string]$Path)

$raw = [System.IO.File]::ReadAllText($Path)
$lines = $raw -split "`n"
$depth = 0
$hereDelim = $null
$report = New-Object System.Collections.ArrayList

for ($ln = 0; $ln -lt $lines.Count; $ln++) {
	$line = $lines[$ln]

	# here-doc 内容整行跳过
	if ($hereDelim -ne $null) {
		if ($line.TrimEnd("`r") -eq $hereDelim) { $hereDelim = $null }
		continue
	}

	$i = 0
	$len = $line.Length
	while ($i -lt $len) {
		$c = $line[$i]

		# 注释
		if ($c -eq '#') { break }

		# ${...} 参数展开：整体跳过（含嵌套）
		if ($c -eq '$' -and $i + 1 -lt $len -and $line[$i+1] -eq '{') {
			$j = $i + 2
			$nest = 1
			while ($j -lt $len -and $nest -gt 0) {
				if ($line[$j] -eq '{') { $nest++ }
				elseif ($line[$j] -eq '}') { $nest-- }
				$j++
			}
			$i = $j
			continue
		}

		# 单引号串
		if ($c -eq "'") {
			$j = $i + 1
			while ($j -lt $len -and $line[$j] -ne "'") { $j++ }
			$i = $j + 1
			continue
		}

		# 双引号串：内部可能含 ${...}，要一并跳过
		if ($c -eq '"') {
			$j = $i + 1
			while ($j -lt $len) {
				if ($line[$j] -eq '\') { $j += 2; continue }
				if ($line[$j] -eq '$' -and $j + 1 -lt $len -and $line[$j+1] -eq '{') {
					$k = $j + 2; $nest = 1
					while ($k -lt $len -and $nest -gt 0) {
						if ($line[$k] -eq '{') { $nest++ }
						elseif ($line[$k] -eq '}') { $nest-- }
						$k++
					}
					$j = $k
					continue
				}
				if ($line[$j] -eq '"') { break }
				$j++
			}
			$i = $j + 1
			continue
		}

		# here-doc 起始
		if ($c -eq '<' -and $i + 1 -lt $len -and $line[$i+1] -eq '<') {
			$m = [regex]::Match($line.Substring($i), '<<-?\s*[''"]?([A-Za-z_][A-Za-z0-9_]*)')
			if ($m.Success) {
				$hereDelim = $m.Groups[1].Value
				break
			}
		}

		if ($c -eq '{') { $depth++ }
		elseif ($c -eq '}') {
			$depth--
			if ($depth -lt 0) {
				[void]$report.Add("第 $($ln+1) 行: 多出一个 }")
				$depth = 0
			}
		}
		$i++
	}
}

Write-Output "$Path"
Write-Output "  最终深度: $depth"
if ($depth -gt 0) { Write-Output "  ❌ 有 $depth 个 { 未闭合 → 会导致 'unexpected done (expecting })'" }
elseif ($depth -lt 0) { Write-Output "  ❌ 多出 $(-$depth) 个 }" }
else { Write-Output "  ✅ 平衡" }
$report | ForEach-Object { Write-Output "  $_" }
