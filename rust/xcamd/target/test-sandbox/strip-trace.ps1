$ErrorActionPreference = 'Continue'
$root = "C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-isp"
$p = "$root\customize.sh"
$lines = Get-Content $p
$enc = New-Object System.Text.UTF8Encoding($false)

# ---- 1) 删除追踪初始化块（XC_TRACE 定义 + 所有 xc_trace 调用 + 注释头）----
$out = New-Object System.Collections.Generic.List[string]
$inTraceHeader = $false
$removed = 0
foreach ($l in $lines) {
	# 追踪注释块：从 "# 安装追踪" 到下一个分隔线结束
	if ($l -match '^# 安装追踪') { $inTraceHeader = $true; $removed++; continue }
	if ($inTraceHeader) {
		if ($l -match '^# -{10,}') { $inTraceHeader = $false; $removed++; continue }
		$removed++; continue
	}
	# XC_TRACE 变量、清零、函数定义
	if ($l -match '^XC_TRACE=') { $removed++; continue }
	if ($l -match '^: > "\$XC_TRACE"') { $removed++; continue }
	if ($l -match '^xc_trace\(\)') { $removed++; continue }
	# xc_step 函数（只用于追踪）
	if ($l -match '^xc_step\(\)') {
		# 跳到它的结束 }
		$removed++; continue
	}
	# 任何 xc_trace 调用行
	if ($l -match 'xc_trace') { $removed++; continue }
	$out.Add($l)
}
Write-Output ("删除追踪相关 {0} 行，剩余 {1} 行" -f $removed, $out.Count)
Set-Content -Path $p -Value ($out -join "`n") -NoNewline -Encoding $enc
