# 跨行感知的大括号检查（正确处理跨行单引号/双引号/here-doc）
param([string]$Path)
$lines = [System.IO.File]::ReadAllLines($Path)
$depth = 0; $sq = $false; $dq = $false; $here = $null
$rep = @()
for ($ln = 0; $ln -lt $lines.Count; $ln++) {
    $l = $lines[$ln]
    if ($here -ne $null) { if ($l.TrimEnd("`r") -eq $here) { $here = $null }; continue }
    $i = 0
    while ($i -lt $l.Length) {
        $c = $l[$i]
        if (-not $sq -and -not $dq) {
            if ($c -eq '#') { break }
            if ($c -eq "'") { $sq = $true; $i++; continue }
            if ($c -eq '"') { $dq = $true; $i++; continue }
            if ($c -eq '<' -and $i+1 -lt $l.Length -and $l[$i+1] -eq '<') {
                $m = [regex]::Match($l.Substring($i), '<<-?\s*[''"]?([A-Za-z_][A-Za-z0-9_]*)')
                if ($m.Success) { $here = $m.Groups[1].Value; break }
            }
            if ($c -eq '{') { $depth++ }
            elseif ($c -eq '}') { $depth--; if ($depth -lt 0) { $rep += "第 $($ln+1) 行: 多出 }"; $depth = 0 } }
        } elseif ($sq) {
            if ($c -eq "'") { $sq = $false }
        } else {
            if ($c -eq '\') { $i += 2; continue }
            if ($c -eq '"') { $dq = $false }
        }
        $i++
    }
}
Write-Output "$Path"
Write-Output "  最终深度: $depth  (跨行单引号未闭合=$sq 双引号未闭合=$dq)"
if ($depth -gt 0) { Write-Output "  ❌ $depth 个 { 未闭合" }
elseif ($depth -lt 0) { Write-Output "  ❌ 多出 $(-$depth) 个 }" }
else { Write-Output "  ✅ 平衡" }
$rep | ForEach-Object { Write-Output "  $_" }