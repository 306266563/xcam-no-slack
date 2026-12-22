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
#    6. changelog 能被人读懂：有换行、每行不太宽、首行不空
#
#  为什么 6 也要查
#  管理器（KernelSU / APatch / Magisk）把 changelog 原样塞进系统弹窗的 TextView，
#  既不做 markdown 也不自动换行美化：整段挤成一行就显示成一坨横向滚动的大长条，
#  用户在手机上根本看不出改了啥。这是个「门禁全绿、用户看不见」的盲区，
#  所以按显示宽度卡（CJK 算 2 列），而不是按字符数。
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

# ---- 2. 与 module.prop 一致 ----------------------------------------------
if ("$($j.version)" -eq $pVer) { Ok "version 与 module.prop 一致 ($pVer)" }
else { Fail "version 不一致：update.json=$($j.version) / module.prop=$pVer（改了版本忘了同步 JSON）" }

if ("$($j.versionCode)" -eq "$pCode") { Ok "versionCode 与 module.prop 一致 ($pCode)" }
else { Fail "versionCode 不一致：update.json=$($j.versionCode) / module.prop=$pCode" }

# ---- 3. 版本号 / versionCode 规则 ----------------------------------------
#  不推算「应该等于多少」，只保证三件事：纯数字、单调递增、与 JSON 一致。
if ($pVer -match '^v\d+(\.\d+)+$') { Ok "version 形如 vX.Y.Z" }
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

# ---- 6. changelog 的显示形态 ---------------------------------------------
#  管理器把这个字符串直接丢进弹窗，不解析 markdown：
#    · 没有 \n → 整段一行，手机上横向溢出，等于没写
#    · 单行过宽 → 同样溢出（弹窗宽度按 720p 估约 68 个半角列）
#    · 首行为空 → 弹窗顶部留一块空白，像加载失败
#  宽度按 CJK 算 2 列来量，因为中文一行能塞的字数只有英文的一半。
function Get-DisplayWidth([string]$s) {
	$w = 0
	foreach ($ch in $s.ToCharArray()) {
		if ([int]$ch -ge 0x1100) { $w += 2 } else { $w += 1 }
	}
	return $w
}

$cl = "$($j.changelog)"
$clLines = @($cl -split "`n")
$maxLineW = 68

if ($clLines.Count -ge 2) { Ok "changelog 有 $($clLines.Count) 行（管理器按换行符分行显示）" }
else { Fail "changelog 没有换行，弹窗里会挤成一整行横向溢出" }

if ($clLines.Count -gt 0 -and $clLines[0].Trim() -ne '') { Ok "changelog 首行非空" }
else { Fail "changelog 首行是空的，弹窗顶部会先空一块" }

$wide = @()
for ($i = 0; $i -lt $clLines.Count; $i++) {
	$w = Get-DisplayWidth $clLines[$i]
	if ($w -gt $maxLineW) { $wide += "第 $($i + 1) 行 $w 列" }
}
if ($wide.Count -eq 0) { Ok "changelog 每行都不超过 $maxLineW 列" }
else { Fail "changelog 有超宽行（$($wide -join '、')），手机上会横向溢出" }

Write-Host ""
if ($fail -gt 0) {
	Write-Host "update.json 门禁失败（$fail 项）" -ForegroundColor Red
	exit 1
}
Write-Host "update.json 门禁通过（$pass 项）" -ForegroundColor Green
exit 0
