# test/full-audit.ps1 —— 发包前全盘排查
#
# 12 类检查：语法 / toybox 兼容 / 死函数 / 未定义函数 / 配置键 / 指令字段数 /
# 文件引用 / 版本号 / AI 痕迹 / 包内容 / 关键修复回归 / 危险写法。
# 每类都对应一种"真机上静默失效、PC 上测不出来"的问题。

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

# 只枚举模块自己的文件。
# 不要用 `Get-ChildItem -Recurse` 从仓库根扫全树：rust/ 里有 1878 个文件，
# 占了全仓库的九成，扫完再用 Where-Object 过滤掉纯属浪费 ——
# 实测那样一次排查要 10.6 秒，改成按目录枚举后降到 1 秒级。
function ModuleFiles([string[]]$Include) {
	$dirs = @('system', 'config', 'profiles', 'test', 'tools', 'docs', 'project-docs')
	$found = @()
	foreach ($d in $dirs) {
		if (-not (Test-Path $d)) { continue }
		# project-docs 是项目文档，不进包也不算模块代码
		if ($d -eq 'project-docs') { continue }
		$found += Get-ChildItem $d -Recurse -File -ErrorAction SilentlyContinue
	}
	# 仓库根下的一级文件
	$found += Get-ChildItem . -File -ErrorAction SilentlyContinue
	if ($Include) {
		$found = $found | Where-Object { $Include -contains $_.Extension -or $Include -contains $_.Name }
	}
	$found | Where-Object { $_.FullName -notmatch '\\target\\' }
}

$fail = 0
function Fail($msg) { Write-Host "  [✘] $msg" -ForegroundColor Red; $script:fail++ }
function Ok($msg)   { Write-Host "  [✓] $msg" -ForegroundColor Green }
function Warn($msg) { Write-Host "  [!] $msg" -ForegroundColor DarkYellow }
function Head($t)   { Write-Host "`n=== $t ===" -ForegroundColor Cyan }

$devScripts = @(
	'customize.sh', 'post-fs-data.sh', 'service.sh', 'uninstall.sh', 'action.sh', 'diagnose.sh',
	'system/bin/xcam_common.sh', 'system/bin/xcam_apply.sh',
	'system/bin/xcamctl', 'system/bin/xcamweb', 'system/bin/xcam-scan',
	'system/bin/xcam-overlay', 'system/bin/xcam-iso', 'system/bin/xcam-night',
	'system/bin/xcam-libs', 'system/bin/xcam-fw',
	'system/etc/profile.d/xcam.sh'
)

# ---------------------------------------------------------------- 1 语法
# 语法检查**刻意不在这里做**：build.ps1 的 bash-check.ps1 已经用真 bash
# 对同一批文件跑过 sh -n。Windows 上每次起 bash 进程约 0.3 秒，
# 16 个文件重复跑一遍就是 5 秒白等。本脚本只做静态排查。
$bash = @('D:\Git\bin\bash.exe','D:\Git\usr\bin\bash.exe','C:\Program Files\Git\bin\bash.exe') |
	Where-Object { Test-Path $_ } | Select-Object -First 1

# ------------------------------------------------- 2 toybox 兼容性
Head '2. toybox 不支持的 GNU 专有写法'
$gnuPatterns = @(
	@{ re = '\\s';        why = '\s 空白转义（toybox 当字面 s）' }
	@{ re = '\\S';        why = '\S 非空白转义' }
	@{ re = '\\b';        why = '\b 词边界' }
	@{ re = '\\d';        why = '\d 数字' }
	@{ re = '\\w';        why = '\w 单词字符' }
	@{ re = "echo\s+-e\s"; why = 'echo -e（mksh 不解释转义）' }
	@{ re = "date\s+-d\s"; why = 'date -d（toybox 不支持）' }
	@{ re = "xargs\s+-r";  why = 'xargs -r（GNU 专有）' }
	@{ re = "sort\s+-V";   why = 'sort -V（GNU 专有）' }
	@{ re = "grep\s+-P";   why = 'grep -P（toybox 无 PCRE）' }
	@{ re = "readlink\s+-f"; why = 'readlink -f（旧 toybox 无）' }
)
$gnuHits = 0
foreach ($f in $devScripts) {
	if (-not (Test-Path $f)) { continue }
	$lines = Get-Content $f -Encoding UTF8
	for ($i = 0; $i -lt $lines.Count; $i++) {
		$ln = $lines[$i]
		if ($ln.TrimStart().StartsWith('#')) { continue }
		foreach ($p in $gnuPatterns) {
			if ($ln -cmatch $p.re) {
				Fail "$f 行$($i+1): $($p.why)"
				$gnuHits++
			}
		}
	}
}
if ($gnuHits -eq 0) { Ok '无 GNU 专有写法' }

# ------------------------------------------------------- 3/4 函数
Head '3+4. 函数：死代码 / 未定义'
$defs = @{}
foreach ($f in $devScripts) {
	if (-not (Test-Path $f)) { continue }
	$i = 0
	foreach ($line in (Get-Content $f -Encoding UTF8)) {
		$i++
		if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*\(\)\s*\{') {
			$n = $Matches[1]
			if (-not $defs.ContainsKey($n)) { $defs[$n] = @() }
			$defs[$n] += "$f`:$i"
		}
	}
}
$all = ''
foreach ($f in $devScripts) { if (Test-Path $f) { $all += "`n" + (Get-Content $f -Raw -Encoding UTF8) } }
$testTxt = ''
Get-ChildItem test -Recurse -File -Include *.sh,*.ps1 | ForEach-Object { $testTxt += "`n" + (Get-Content $_.FullName -Raw -Encoding UTF8) }

$dead = @()
foreach ($n in ($defs.Keys | Sort-Object)) {
	$a = ([regex]::Matches($all, "\b$([regex]::Escape($n))\b")).Count
	$e = ([regex]::Matches($testTxt, "\b$([regex]::Escape($n))\b")).Count
	if ($a -le $defs[$n].Count -and $e -eq 0) { $dead += $n }
}
if ($dead) { $dead | ForEach-Object { Fail "死函数: $_" } } else { Ok "无死函数（$($defs.Count) 个定义）" }

# 调用了但没定义（排除外部命令与内建）
$builtin = @('ui_print','abort','set_perm','set_perm_recursive','su','resetprop','getprop','setprop',
	'mount','umount','toybox','busybox','log','sh','awk','sed','grep','cat','ls','rm','mv','cp',
	'mkdir','date','sleep','kill','pkill','id','whoami','basename','dirname','find','head','tail',
	'wc','tr','cut','sort','uniq','printf','echo','test','command','type','read','expr','du','df',
	'chmod','chown','ln','sync','dd','stat','strings','xxd','od','sleep','true','false','env','nohup')
$undef = @()
foreach ($m in [regex]::Matches($all, '(?m)^\s*(?:if\s+)?(?:while\s+)?(xc_[a-z0-9_]+)\s')) {
	$n = $m.Groups[1].Value
	if (-not $defs.ContainsKey($n) -and $undef -notcontains $n) { $undef += $n }
}
# 只报"看起来像本模块函数但确实没定义"的
$reallyUndef = @()
foreach ($n in $undef) {
	if ($n -eq 'xc_' -or $n.Length -lt 5) { continue }
	$reallyUndef += $n
}
if ($reallyUndef) {
	foreach ($n in ($reallyUndef | Sort-Object -Unique)) { Warn "调用但未见定义（可能是外部注入）: $n" }
} else { Ok '无未定义的 xc_ 函数' }

# ------------------------------------------------------- 5 配置键
Head '5. 配置键 定义 / 使用'
$defined = @()
foreach ($line in (Get-Content 'config/xcam.conf' -Encoding UTF8)) {
	if ($line -match '^([A-Z_][A-Z0-9_]*)=') { $defined += $Matches[1] }
}
# 判定"键被读过"不要求键名紧跟在 xc_conf 后面。
# 增强档开关是间接引用：键名在映射表里（"ENABLE_PERF_THERMAL:perf-thermal"），
# 读取时用变量 xc_conf "$_key" false。老正则 `xc_conf\s+KEY` 匹配不到，
# 会误报"定义了但没读"。改成：键名在代码里作为独立词出现过即算引用。
$read = @()
foreach ($f in $devScripts) {
	if (-not (Test-Path $f)) { continue }
	$content = Get-Content $f -Raw -Encoding UTF8
	foreach ($k in $defined) {
		if ($content -match "\b$k\b") { $read += $k }
	}
}
$unused = $defined | Where-Object { $read -notcontains $_ }
if ($unused) { $unused | ForEach-Object { Fail "配置键定义了但代码没读: $_" } } else { Ok "$($defined.Count) 个键全部被使用" }

# ------------------------------------------------- 6 profile 指令
Head '6. profile 指令字段数'
$badDirective = 0
Get-ChildItem profiles -Recurse -File -Filter overrides.list | ForEach-Object {
	$i = 0
	foreach ($ln in (Get-Content $_.FullName -Encoding UTF8)) {
		$i++
		$t = $ln.Trim()
		if ($t -eq '' -or $t.StartsWith('#')) { continue }
		$parts = $t -split '\|'
		$kind = $parts[0]
		# 指令的完整段数（含指令名本身）
		$want = switch ($kind) {
			'prop' { 3 } 'prop-set' { 3 } 'prop-if-exists' { 3 }
			'file' { 5 } 'add' { 3 } 'copy' { 3 } 'raw' { 2 }
			'thermal-raise' { 5 }   # DIR|GLOB|抬高量|上限
			'xml-floor-auto' { -1 }   # 3 或 4 段都合法
			default { -2 }
		}
		if ($want -eq -2) { Fail "未知指令 '$kind': $($_.Name):$i"; $badDirective++ }
		elseif ($want -eq -1) {
			if ($parts.Count -ne 3 -and $parts.Count -ne 4) { Fail "xml-floor-auto 段数应为 3 或 4，实际 $($parts.Count): $($_.Name):$i"; $badDirective++ }
		}
		elseif ($parts.Count -ne $want) { Fail "$kind 段数应为 $want，实际 $($parts.Count): $($_.Name):$i"; $badDirective++ }
	}
}
if ($badDirective -eq 0) { Ok '全部指令字段数合法' }

# --------------------------------------------- 7 模块内文件引用
Head '7. 引用的模块内文件是否存在'
$runtimeOk = @('disable','local','system/vendor','run/state','run/applied.conf','run/fuse.count',
	'run/applied_props.txt','run/lastsig','run/install.log','run/installed.marker','run/xcam.log',
	'run/pending_check','run/overlay.stamp','run/.ovl.stat','run/bench','local/firmware','system/bin/xcamd','run/.camcache','run/.halcache',
	'run/early-props.stamp','run/backup','run/.webuistate','run/.webuistate.key','run/autowm.pid','run/autowm.state')
$refBad = 0
foreach ($f in $devScripts) {
	if (-not (Test-Path $f)) { continue }
	$i = 0
	foreach ($ln in (Get-Content $f -Encoding UTF8)) {
		$i++
		foreach ($m in [regex]::Matches($ln, '\$\{?MODDIR\}?/([A-Za-z0-9_./-]+)')) {
			$p = $m.Groups[1].Value
			if ($p -match '\$') { continue }
			if ($runtimeOk -contains $p) { continue }
			if (-not (Test-Path $p)) { Fail "$f 行${i}: 引用了不存在的 $p"; $refBad++ }
		}
	}
}
if ($refBad -eq 0) { Ok '所有静态引用的文件都存在' }

# ------------------------------------------------------- 8 版本
Head '8. 版本号一致性'
$ver = (Select-String -Path module.prop -Pattern '^version=').Line -replace 'version=',''
$vc  = (Select-String -Path module.prop -Pattern '^versionCode=').Line -replace 'versionCode=',''
Ok "module.prop: $ver / $vc"
ModuleFiles @('.sh','.ps1','xcamctl','xcamweb') | ForEach-Object {
	$i = 0
	foreach ($ln in (Get-Content $_.FullName -Encoding UTF8 -EA SilentlyContinue)) {
		$i++
		if ($ln -match 'v1\.0\.[0-9]' -and $ln -notmatch [regex]::Escape($ver)) {
			Fail "旧版本号残留: $($_.FullName.Replace($root+'\','')):$i"
		}
	}
}

# ------------------------------------------------------- 9 AI 痕迹
Head '9. AI 痕迹'
$ai = 0
ModuleFiles @('.sh','.ps1','.list','.conf','xcamctl','xcamweb','index.html') |
	Where-Object { $_.FullName -notmatch 'strip-ai-style|full-audit|toybox-compat' } | ForEach-Object {
	$c = Get-Content $_.FullName -Raw -Encoding UTF8 -EA SilentlyContinue
	$n = ([regex]::Matches($c, '\*\*|【|】')).Count
	if ($n -gt 0) { Fail "$($_.FullName.Replace($root+'\','')): $n 处"; $ai += $n }
}
if ($ai -eq 0) { Ok '无粗体/方括号排版' }

# ------------------------------------------------------- 10 包内容
Head '10. 包内容'
$include = @('module.prop','customize.sh','post-fs-data.sh','action.sh','uninstall.sh','service.sh','diagnose.sh',
	'docs','config','profiles','system','tools')
foreach ($it in $include) { if (-not (Test-Path $it)) { Fail "打包清单里的 $it 不存在" } }
$md = @()
# 只有 build.ps1 的 $Include 会被打进 zip。仓库根的 README.md / LICENSE 是给代码托管首页
# 看的，不在这份清单里、不会进包，也不算模块文件 —— 所以 .md 按真打包清单查。
$packList = @('module.prop','customize.sh','post-fs-data.sh','action.sh','uninstall.sh','service.sh','diagnose.sh',
	'config','profiles','system','webroot','assets')
foreach ($p in $packList) {
	if (-not (Test-Path $p)) { continue }
	if ((Get-Item $p).PSIsContainer) {
		$md += Get-ChildItem $p -Recurse -File -Filter '*.md' -ErrorAction SilentlyContinue
	} elseif ([IO.Path]::GetExtension($p) -eq '.md') { $md += Get-Item $p }
}
if ($md) { $md | ForEach-Object { Fail "包内有 .md: $($_.FullName.Replace($root+'\',''))" } } else { Ok '包内无 .md' }
# 两份清单不能各写各的：上面 $packList 必须与 build.ps1 的 $Include 一致，否则判据会漂
$buildText = Get-Content (Join-Path $root 'build.ps1') -Raw
$mInc = [regex]::Match($buildText, '(?s)\$Include\s*=\s*@\((.*?)\)')
if ($mInc.Success) {
	$fromBuild = @([regex]::Matches($mInc.Groups[1].Value, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
	$here = @($packList | Sort-Object)
	if (Compare-Object $fromBuild $here) { Fail '第 10 项的打包清单与 build.ps1 的 $Include 不一致' } else { Ok '打包清单与 build.ps1 一致' }
} else { Fail '没能从 build.ps1 里解析出 $Include' }

# 第 11 节（角色/平台/审计的行为回归）**刻意不在这里跑**：
#   它们是 build.ps1 里的独立门禁，已经各跑一遍。
#   在这里再跑一次等于全部跑两遍，构建时间直接翻倍。
#   本脚本只做静态排查，不做重复的行为验证。

# ------------------------------------------------------- 12 危险写法
Head '12. 危险写法'
$danger = 0
foreach ($f in $devScripts) {
	if (-not (Test-Path $f)) { continue }
	$i = 0
	foreach ($ln in (Get-Content $f -Encoding UTF8)) {
		$i++
		if ($ln.TrimStart().StartsWith('#')) { continue }
		# rm -rf 后跟未加引号的变量（可能为空 -> 删到别处）
		if ($ln -cmatch 'rm\s+-rf\s+\$[A-Za-z_][A-Za-z0-9_]*[^"' + "'" + '/]' -and $ln -notmatch 'rm -rf "\$') {
			Warn "$f 行${i}: rm -rf 的参数变量未加引号/未校验: $($ln.Trim())"
			$danger++
		}
	}
}
if ($danger -eq 0) { Ok '未发现明显的危险删除写法' }

# ------------------------------------------------------------- 汇总
Write-Host ''
Write-Host ('=' * 60)
if ($fail -eq 0) {
	Write-Host "全盘排查通过：0 个问题" -ForegroundColor Green
	exit 0
} else {
	Write-Host "全盘排查发现 $fail 个问题" -ForegroundColor Red
	exit 1
}
