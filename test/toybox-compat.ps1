# ============================================================================
#  test/toybox-compat.ps1 —— 检查 shell 代码里用了 GNU 专有、toybox 不支持的东西
#
#  为什么必须有：
#    模块跑在 Android 的 toybox 上，不是 GNU coreutils。GNU 的扩展正则
#    （\s \b \d \w）在 toybox 里不报错，而是被当成字面字符 ——
#    于是匹配悄悄失配，功能静默失效。本地在 PC 上用 GNU grep 测是全通过的，
#    只有刷到设备上才暴露。
#
#  实测踩到的例子：
#    grep -cE '^\s*Camera [0-9]+'   -> 数不对缩进的摄像头行
#    grep -qE "^\s*KEY="            -> 找不到缩进的配置键
#    grep -vE '^\s*(#|$)'           -> 跳过不缩进的注释行
#    两个诊断节的 grep 直接输出为空（等于白采集证据）
#
#  判据：只看会打到设备上的 shell 文件；工具/测试脚本（PC 上跑）不查。
# ============================================================================

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot

# 会安装到设备并运行的脚本
$files = @(
	'customize.sh', 'service.sh', 'uninstall.sh', 'action.sh', 'diagnose.sh',
	'system/bin/xcam_common.sh', 'system/bin/xcam_apply.sh',
	'system/bin/xcamctl', 'system/bin/xcamweb', 'system/bin/xcam-scan',
	'system/bin/xcam-overlay', 'system/bin/xcam-iso', 'system/bin/xcam-night',
	'system/bin/xcam-libs', 'system/bin/xcam-fw',
	'system/etc/profile.d/xcam.sh'
)

# GNU 专有、toybox 不支持的正则转义 -> 对应的 POSIX 写法
$badPatterns = @(
	@{ re = '\\s';        fix = '[[:space:]]'; note = '空白' }
	@{ re = '\\S';        fix = '[^[:space:]]'; note = '非空白' }
	@{ re = '\\b';        fix = '(词边界无 POSIX 等价，改用具体模式)'; note = '词边界' }
	@{ re = '\\d';        fix = '[0-9]'; note = '数字' }
	@{ re = '\\w';        fix = '[A-Za-z0-9_]'; note = '单词字符' }
	@{ re = 'grep\s+-P';  fix = '改用 -E 或 awk'; note = 'PCRE（toybox 无 -P）' }
)

Write-Host "== toybox 兼容性门禁 ==" -ForegroundColor Cyan
Write-Host "   检查 $($files.Count) 个会安装到设备的脚本`n"

$pass = 0
$fail = 0

foreach ($f in $files) {
	$p = Join-Path $root $f
	if (-not (Test-Path $p)) {
		Write-Host "  [缺失] $f" -ForegroundColor Red
		$fail++
		continue
	}
	$lines = Get-Content $p -Encoding UTF8
	$hits = @()
	for ($i = 0; $i -lt $lines.Count; $i++) {
		$ln = $lines[$i]
		# 只看调用 grep / sed 的行（注释行跳过）
		if ($ln.TrimStart().StartsWith('#')) { continue }
		if ($ln -notmatch 'grep|sed') { continue }
		foreach ($bp in $badPatterns) {
			if ($ln -cmatch $bp.re) {
				$hits += "    行$($i+1): $($ln.Trim())"
				$hits += "           ^ $($bp.note) 用了 GNU 转义，改用 $($bp.fix)"
			}
		}
	}
	if ($hits.Count -eq 0) {
		$pass++
	} else {
		Write-Host "  [问题] $f" -ForegroundColor Red
		$hits | ForEach-Object { Write-Host $_ -ForegroundColor DarkYellow }
		$fail++
	}
}

# 再查一个常见坑：grep -o 后面接 \s 之类；以及 sed -i 带 GNU 后缀
# （已由上面的 \s 系列覆盖，这里只补 -r 这个 GNU 选项：toybox 用 -E）
foreach ($f in $files) {
	$p = Join-Path $root $f
	if (-not (Test-Path $p)) { continue }
	$lines = Get-Content $p -Encoding UTF8
	for ($i = 0; $i -lt $lines.Count; $i++) {
		$ln = $lines[$i]
		if ($ln.TrimStart().StartsWith('#')) { continue }
		if ($ln -cmatch 'grep\s+[^\n]*-r\s' -or $ln -cmatch 'sed\s+[^\n]*-r\s') {
			Write-Host "  [问题] $f 行$($i+1): grep/sed 的 -r 是 GNU 选项，toybox 用 -E" -ForegroundColor Red
			Write-Host "         $($ln.Trim())" -ForegroundColor DarkYellow
			$fail++
		}
	}
}

Write-Host "`n  通过: $pass   失败: $fail"
if ($fail -gt 0) { exit 1 }
exit 0
