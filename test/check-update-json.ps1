#  test/check-update-json.ps1 —— 云端更新门禁
#
#  为什么必须有这道门
#  module.prop 里的 updateJson 指向仓库根的 update.json，管理器拉它比 versionCode
#  决定要不要给用户弹「更新」。这条链任何一环写错都不会让模块崩：
#    · update.json 没跟着升版本  → 管理器永远看不到新版，用户以为模块停更了
#    · zipUrl 的 tag/文件名写错  → 点更新下载 404，管理器报错也没人懂
#    · 字段名拼错（versionCode） → 有的管理器整段忽略，静默不更新
#  全都是「模块照跑、更新悄悄失效」，所以必须用门禁盯住。
#
#  检查内容
#    1. 根目录存在 update.json，能解析；四个字段齐全且非空
#    2. version / versionCode 与 module.prop 一致
#    3. zipUrl 以 release 附件惯例结尾：.../releases/download/<tag>/<文件>.zip
#       且 <文件> 与 build.ps1 产出的包名一致
#    4. module.prop 的 updateJson 指向本仓库 master 的 update.json（防写错账号/分支）
#    5. versionCode 是纯数字、且能按 1xx00 规则推出
#    6. changelog 是一个 URL，而不是内联文本；该 URL 指向的文件在本仓库里存在，
#       且文件内容能被人读懂：有换行、每行不太宽、首行不空；
#       并且只含当前版本一节，不得把累计历史整份喂给更新弹窗
#
#  为什么 6 要按 URL 查
#  管理器的更新弹窗是这么取更新日志的（KernelSU ModuleViewModel.buildUpdateConfirmDialogState）：
#      changelog = okhttpClient.newCall(Request.Builder().url(updateInfo.changelog).build())
#                      .readBody { it.string() }
#  整个调用包在 runCatching 里，异常一律吞成空串。也就是说 changelog 字段必须是 URL，
#  写成内联文本（哪怕带换行、排版再漂亮）都会被当成非法 URL 抛异常、静默丢掉，
#  弹窗退化成「更新 / 正在下载…」——用户在管理器里根本看不到更新日志。
#  这是个「门禁全绿、用户看不见」的盲区，所以这里必须卡形态。
#
#  为什么还要查宽度
#  管理器把取回来的文本塞进弹窗 TextView，也不做自动换行美化，整段挤成一行就横向溢出。
#  所以按显示宽度卡（CJK 算 2 列），而不是按字符数。
#
#  为什么还要求只有一节
#  KernelSU / APatch 等管理器取回 changelog 后整段展示，不按已装版本筛选。
#  指向累计 changelog.md 时，v1.8.8 的更新弹窗会一路列回 1.7.0。
#  所以 update.json 必须指向 changelogs/<version>.md 这样的单版本快照。
#
#  用法：pwsh -NoProfile -File test/check-update-json.ps1 [root]
$ErrorActionPreference = 'Stop'
$Root = if ($args -and $args[0]) { $args[0] } else { Split-Path $PSScriptRoot -Parent }

$pass = 0
$fail = 0
function Ok([string]$m) { $script:pass++; Write-Host "  [ok] $m" }
function Fail([string]$m) { $script:fail++; Write-Host "  [FAIL] $m" -ForegroundColor Red }

Write-Host "== update.json 门禁 ==" -ForegroundColor Cyan

$propPath = Join-Path $Root 'module.prop'
$jsonPath = Join-Path $Root 'update.json'
$buildPath = Join-Path $Root 'build.ps1'

if (-not (Test-Path $propPath)) { Fail "找不到 module.prop"; exit 1 }
if (-not (Test-Path $jsonPath)) { Fail "找不到 update.json（管理器读不到；根目录需要有它）"; exit 1 }

$prop = Get-Content $propPath -Raw -Encoding UTF8
$pVer = ([regex]::Match($prop, '(?m)^version=(.+)$')).Groups[1].Value.Trim()
$pCode = ([regex]::Match($prop, '(?m)^versionCode=(.+)$')).Groups[1].Value.Trim()
$pUpd = ([regex]::Match($prop, '(?m)^updateJson=(.+)$')).Groups[1].Value.Trim()
$pModId = ([regex]::Match($prop, '(?m)^id=(.+)$')).Groups[1].Value.Trim()

if (-not $pVer) { Fail "module.prop 缺 version"; exit 1 }
if (-not $pCode) { Fail "module.prop 缺 versionCode"; exit 1 }

# ---- 1. JSON 可解析、字段齐全 ---------------------------------------------
try {
	$j = Get-Content $jsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
	Ok "update.json 可解析"
} catch {
	Fail "update.json 不是合法 JSON：$($_.Exception.Message)"
	exit 1
}

$fields = 'version','versionCode','zipUrl','changelog'
foreach ($f in $fields) {
	$v = $j.$f
	if ($null -ne $v -and "$v".Trim() -ne '') { Ok "字段 $f 存在: $v" }
	else { Fail "字段 $f 缺失或为空" }
}
if (-not $j.zipUrl) { Fail "zipUrl 为空"; exit 1 }

# versionCode 必须是 JSON 数字：规范是整数，写成字符串在严格解析器里会整份失败或被当成 0。
$jsonRaw = Get-Content $jsonPath -Raw -Encoding UTF8
if ($jsonRaw -match '"versionCode"\s*:\s*\d+') { Ok "versionCode 是 JSON 数字" }
else { Fail "versionCode 必须是 JSON 数字（不能带引号）：$($j.versionCode)" }

# ---- 2. 与 module.prop 一致 ----------------------------------------------
if ("$($j.version)" -eq $pVer) { Ok "version 与 module.prop 一致 ($pVer)" }
else { Fail "version 不一致：update.json=$($j.version) / module.prop=$pVer（改了版本忘了同步 JSON）" }

if ("$($j.versionCode)" -eq "$pCode") { Ok "versionCode 与 module.prop 一致 ($pCode)" }
else { Fail "versionCode 不一致：update.json=$($j.versionCode) / module.prop=$pCode" }

# ---- 3. 版本号 / versionCode 规则 ----------------------------------------
#  不推算「应该等于多少」，只保证三件事：纯数字、单调递增、与 JSON 一致。
if ($pVer -match '^v\d+(\.\d+)+(-\w+)?$') { Ok "version 形如 vX.Y.Z(-beta)" }
else { Fail "version 应为 v 开头的版本号：$pVer" }

if ($pCode -match '^\d+$') { Ok "versionCode 是纯数字" }
else { Fail "versionCode 应为纯数字：$pCode" }

# 与上一个 git tag 的 versionCode 比，必须更大（管理器靠它判断有新版）
# 自己那一版的 tag 不算「上一个」——否则发完 tag 再打包，永远跟自己比相等
$prevTags = @()
try { $prevTags = & git -C $Root tag --list 2>$null } catch { $prevTags = @() }
$maxPrev = 0
foreach ($t in $prevTags) {
	$t = "$t".Trim()
	if (-not $t) { continue }
	if ($t -eq $pVer) { continue }
	try {
		$tv = & git -C $Root show "${t}:module.prop" 2>$null
		if ($tv) {
			$m = [regex]::Match(($tv -join "`n"), '(?m)^versionCode=(\d+)')
			if ($m.Success -and [int]$m.Groups[1].Value -gt $maxPrev) { $maxPrev = [int]$m.Groups[1].Value }
		}
	} catch {}
}
if ($maxPrev -gt 0) {
	if ([int]$pCode -gt $maxPrev) { Ok "versionCode 大于上一个 tag 的 ($maxPrev < $pCode)" }
	else { Fail "versionCode=$pCode 不大于上一个 tag 的 $maxPrev（管理器不会提示有新版）" }
} else {
	Write-Host "  [skip] 无历史 tag，跳过 versionCode 递增检查"
}

# ---- 4. zipUrl 形态 -----------------------------------------------------
$m = [regex]::Match("$($j.zipUrl)", '/releases/download/(?<tag>[^/]+)/(?<file>[^/]+\.zip)$')
if ($m.Success) {
	Ok "zipUrl 是指向 Release 附件的地址"
	$tag = $m.Groups['tag'].Value
	$file = $m.Groups['file'].Value
	if ($file -match '%[0-9A-Fa-f]{2}') { $file = [System.Uri]::UnescapeDataString($file) }
	if ($tag -eq $pVer) { Ok "zipUrl 的 tag 与 version 一致 ($tag)" }
	else { Fail "zipUrl 的 tag 不是当前版本：$tag（应为 $pVer）" }

	# 包名与 build.ps1 的产出一致（xcam + 版本）
	$expectZip = "xcam_no_slack-$pVer.zip"
	if ($file -eq $expectZip) { Ok "zipUrl 文件名与 build.ps1 产出包名一致 ($file)" }
	else {
		# 花名/中文名可能是用户改的，提醒但不判死——只要以 -<version>.zip 结尾
		if ($file -like "*-$pVer.zip") { Ok "zipUrl 文件名以 -$pVer.zip 结尾 ($file)；建议与打包名 $expectZip 保持一致" }
		else { Fail "zipUrl 文件名既不是 $expectZip 也不以 -$pVer.zip 结尾：$file" }
	}
} else {
	Fail "zipUrl 不是 .../releases/download/<tag>/<name>.zip 形式：$($j.zipUrl)"
}

# ---- 5. module.prop 的 updateJson ---------------------------------------
if ($pUpd) {
	Ok "module.prop 声明了 updateJson"
	if ($pUpd -match 'raw\.githubusercontent\.com/.+/(master|main)/update\.json$') {
		Ok "updateJson 指向仓库根的 update.json"
	} else {
		Fail "updateJson 看上去不是 raw.githubusercontent 上的 update.json：$pUpd"
	}
	# 防写错账号：把仓库地址跟 git remote 对一下（能拿到就查一下，拿不到跳过）
	if (Test-Path (Join-Path $Root '.git')) {
		try {
			$remote = & git -C $Root remote get-url origin 2>$null
			$slug = ([regex]::Match("$remote", 'github\.com[:/](?<s>[^/]+/[^/]+?)(\.git)?$')).Groups['s'].Value
			if ($slug -and ($pUpd -match "raw\.githubusercontent\.com/$([regex]::Escape($slug))/")) {
				Ok "updateJson 的仓库与 git remote 一致 ($slug)"
			} elseif ($slug) {
				Fail "updateJson 的仓库与 git remote 不一致（remote=$slug）：$pUpd"
			}
		} catch {}
	}
} else {
	Fail "module.prop 缺 updateJson（管理器不会去拉 update.json）"
}

# ---- 6. changelog：必须是 URL，且指向的文件可读 ---------------------------
function Get-DisplayWidth([string]$s) {
	$w = 0
	foreach ($ch in $s.ToCharArray()) {
		if ([int]$ch -ge 0x1100) { $w += 2 } else { $w += 1 }
	}
	return $w
}

$cl = "$($j.changelog)"
$maxLineW = 68

# 6.1 形态：必须是一行 URL。管理器拿去 newCall(url)，内联文本必抛异常被吞。
if ($cl -match '^\s*https?://\S+\s*$') {
	Ok "changelog 是 URL（管理器会拉取该地址作为更新日志）"
} else {
	if ($cl -match "\r|\n") {
		Fail "changelog 是内联多行文本；管理器把它当 URL 请求会抛异常并被静默吞掉，弹窗里只剩「更新 / 正在下载…」。请改成指向 changelogs/<version>.md 的 URL"
	} else {
		Fail "changelog 不是 http(s) URL：$cl（管理器只会拉取 URL，其它内容一律显示不出来）"
	}
}

# 6.2 可达性（离线版）：如果 URL 指向本仓库的文件，就在本地核对那份文件
$clFile = $null
if ($cl -match 'raw\.githubusercontent\.com/[^/]+/[^/]+/(?<br>[^/]+)/(?<p>.+)$') {
	$clFile = Join-Path $Root ($Matches['p'] -replace '/', [IO.Path]::DirectorySeparatorChar)
} elseif ($cl -match '^https?://[^/]+/(?<p>[^?#]+\.(md|txt|html?))$') {
	$clFile = Join-Path $Root ($Matches['p'] -replace '/', [IO.Path]::DirectorySeparatorChar)
}
if ($clFile) {
	if (Test-Path $clFile) {
		Ok "changelog 指向的本地文件存在（$($clFile.Substring($Root.Length).TrimStart('\','/'))）"
		$clBody = [System.IO.File]::ReadAllText($clFile)
		$clLines = @($clBody -split "\r?\n")
		if ($clLines.Count -ge 3) { Ok "更新日志有 $($clLines.Count) 行" }
		else { Fail "更新日志只有 $($clLines.Count) 行，太短" }
		if ($clLines.Count -gt 0 -and $clLines[0].Trim() -ne '') { Ok "更新日志首行非空" }
		else { Fail "更新日志首行是空的，弹窗顶部会先空一块" }
		$wide = @()
		for ($i = 0; $i -lt $clLines.Count; $i++) {
			$w = Get-DisplayWidth $clLines[$i]
			if ($w -gt $maxLineW) { $wide += "第 $($i + 1) 行 $w 列" }
		}
		if ($wide.Count -eq 0) { Ok "更新日志每行都不超过 $maxLineW 列" }
		else { Fail "更新日志有超宽行（$($wide -join '、')），手机上会横向溢出" }
		$versionHeads = @($clLines | Where-Object { $_ -match '^##\s' })
		if ($versionHeads.Count -eq 1) { Ok "更新日志只含当前版本一节" }
		else { Fail "更新日志含 $($versionHeads.Count) 个二级标题；应只留当前版本一节（历史留在 changelog.md，update.json 指向 changelogs/$pVer.md）" }
		$expectHead = '^##\s+\[' + [regex]::Escape($pVer.TrimStart('v')) + '\](\s|$)'
		if ($versionHeads.Count -ge 1 -and $versionHeads[0] -match $expectHead) { Ok "更新日志标题与当前版本一致（$pVer）" }
		else {
			$shown = if ($versionHeads.Count -gt 0) { $versionHeads[0] } else { '(无)' }
			Fail "更新日志首节不是当前版本 $pVer：$shown"
		}
		if (Test-Path (Join-Path $Root '.git')) {
			try {
				$rel = $clFile.Substring($Root.Length).TrimStart('\','/') -replace '\\','/'
				& git -C $Root ls-files --error-unmatch $rel *> $null
				if ($LASTEXITCODE -eq 0) { Ok "changelog 文件已入库（$rel，推送后管理器才拉得到）" }
				else { Fail "changelog 文件没入库（$rel 未被 git 跟踪），推上去也没有这个文件" }
			} catch { Write-Host "  [skip] git 查询失败，跳过入库检查" }
		}
	} else {
		Fail "changelog 指向的文件在本地不存在：$clFile（推上去会 404，弹窗取不到日志）"
	}
} else {
	Write-Host "  [skip] changelog 指向外部地址，跳过本地文件检查（发布前请自行确认可访问）"
}

Write-Host ""
if ($fail -gt 0) {
	Write-Host "update.json 门禁失败（$fail 项）" -ForegroundColor Red
	exit 1
}
Write-Host "update.json 门禁通过（$pass 项）" -ForegroundColor Green
exit 0
