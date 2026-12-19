#  build.ps1 —— 打包 相机不摆烂 为可刷入的 zip
#  用法: pwsh -File build.ps1
[CmdletBinding()]
param(
	[switch]$KeepStage
)

$ErrorActionPreference = 'Stop'
$Root    = $PSScriptRoot
$DistDir = Join-Path $Root 'dist'
$Stage   = Join-Path $Root '.stage'

# 从 module.prop 读版本，避免两处版本号不一致
$PropPath = Join-Path $Root 'module.prop'
if (-not (Test-Path $PropPath)) { throw "找不到 module.prop: $PropPath" }
$Prop    = Get-Content $PropPath -Raw
$Version = ([regex]::Match($Prop, '(?m)^version=(.+)$')).Groups[1].Value.Trim()
$Id      = ([regex]::Match($Prop, '(?m)^id=(.+)$')).Groups[1].Value.Trim()
if (-not $Version -or -not $Id) { throw "module.prop 缺少 version 或 id" }

# 包名用「模块显示名 + 版本」：
#   · 用显示名而不是 id —— 用户在文件管理器/管理器列表里一眼能认出来
#   · 不带时间戳 —— 用户实测反馈：一堆同名不同时间的包分不清哪个过了验证。
#     版本号本身就能区分，改了东西就升版本，不要靠时间戳认包。
#     重打包会覆盖同名旧包（下面那段先清 dist，再写新的），不留残骸。
$Name    = ([regex]::Match($Prop, '(?m)^name=(.+)$')).Groups[1].Value.Trim()
if (-not $Name) { $Name = $Id }
$ZipName = "$Name-$Version.zip"
$ZipPath = Join-Path $DistDir $ZipName

# Build the WebAssembly UI from the upstream Miuix Compose components.
$WebUiDir = Join-Path $Root 'webui'
$WebUiGradle = Join-Path $WebUiDir 'gradlew.bat'
if (-not (Test-Path $WebUiGradle)) { throw "找不到 Miuix WebUI Gradle Wrapper: $WebUiGradle" }
$BuildLog = Join-Path ([System.IO.Path]::GetTempPath()) "xcam-webui-$PID.log"
try {
	for ($Attempt = 1; $Attempt -le 3; $Attempt++) {
		& $WebUiGradle -p $WebUiDir --no-daemon wasmJsBrowserDistribution *> $BuildLog
		$BuildExitCode = $LASTEXITCODE
		Get-Content $BuildLog -ErrorAction SilentlyContinue

		if ($BuildExitCode -eq 0) { break }

		$TransientFailure = Select-String -Path $BuildLog -Pattern '(?i)Could not (GET|HEAD|resolve|download)|UnknownHostException|ConnectException|SocketTimeoutException|Read timed out|Connection reset|Temporary failure in name resolution|429 Too Many Requests|502 Bad Gateway|503 Service Unavailable|504 Gateway Timeout' -Quiet -ErrorAction SilentlyContinue
		if (-not $TransientFailure) {
			throw "Miuix WebUI compilation failed with exit code $BuildExitCode; retry skipped"
		}
		if ($Attempt -ge 3) {
			throw "Miuix WebUI dependency resolution failed after 3 attempts"
		}
		Write-Warning "Transient Gradle dependency/network failure; retrying ($Attempt/3)"
		Start-Sleep -Seconds (20 * $Attempt)
	}
} finally {
	if (Test-Path $BuildLog) { Remove-Item $BuildLog -Force -ErrorAction SilentlyContinue }
}
$WebUiDist = Join-Path $WebUiDir 'build/dist/wasmJs/productionExecutable'
if (-not (Test-Path (Join-Path $WebUiDist 'index.html'))) { throw "WebUI 编译产物不完整: $WebUiDist" }
$WebRoot = Join-Path $Root 'webroot'
if (Test-Path $WebRoot) { Remove-Item $WebRoot -Recurse -Force }
New-Item -ItemType Directory -Path $WebRoot -Force | Out-Null
Copy-Item (Join-Path $WebUiDist '*') $WebRoot -Recurse -Force
Get-ChildItem $WebRoot -Recurse -File -Filter '*.map' -ErrorAction SilentlyContinue | Remove-Item -Force

# 只保留最新的包，避免 dist 里堆积多个 zip 让人选错
Get-ChildItem $DistDir -File -Filter '*.zip' -ErrorAction SilentlyContinue |
	Where-Object { $_.FullName -ne $ZipPath } | Remove-Item -Force -ErrorAction SilentlyContinue

# ---------------------------------------------------------------------------
# 全部门禁
#
# 23 道门各自为什么存在，写在 test/run-gates.ps1 里，逐条对照真实事故。
# 这里只负责调用与失败处理。
#
# 为什么搬走：门禁越长，改动时等得越久。抽成独立调度器之后，
# 可以按需并发，也可以单独跑某一道门调试，不必每次都从头串到尾。
#
# 门禁必须在打包之前全部跑完。宁可不出包，也不出坏包。
# ---------------------------------------------------------------------------
& pwsh -NoProfile -File (Join-Path $PSScriptRoot 'test\run-gates.ps1')
if ($LASTEXITCODE -ne 0) {
	Write-Host ""
	Write-Host "门禁未通过，已中止打包。" -ForegroundColor Red
	exit 1
}

Write-Host ""
Write-Host "== 相机不摆烂 打包 ==" -ForegroundColor Cyan
Write-Host "  版本: $Version"
Write-Host "  输出: $ZipPath"
# ---- 清理 ----------------------------------------------------------------
if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }
New-Item -ItemType Directory -Path $Stage -Force | Out-Null
if (-not (Test-Path $DistDir)) { New-Item -ItemType Directory -Path $DistDir -Force | Out-Null }

# ---- 需要打进包的内容 ----------------------------------------------------
# 注意：local/ 与 run/ 是每台机器自己的运行时数据，绝不入包。
#       rust/ 是开发期源码与构建产物（Release 二进制应单独放进 system/bin），也不入包。
#       README.md / CHANGELOG.md 不入包 —— 它们是项目级文档，
#       随用户刷入模块没有意义（管理器里也读不到），
#       所以只留在工程目录，见 project-docs/ 的说明。
#       docs/ 也不入包：里面是 MIX 2S 的 morpho 参考 xml 与安装预览，
#       没有任何模块代码读它，v1.1.1 起只留在源码树里备查。
#       tools/ 同样不入包（v1.1.2 起）：19 个文件压缩后 48.7 KB，
#       全是 PC 端脚本（pwsh / python / 7z），刷进手机一次也跑不起来，
#       模块运行时对它的引用为零。出包和分析在原仓库里照旧用。
$Include = @(
	'module.prop',
	'customize.sh',
	'action.sh',
	'uninstall.sh',
	'service.sh',
	'diagnose.sh',
	'config',
	'profiles',
	'system',
	'webroot',
	'THIRD_PARTY_NOTICES.md',
	'third_party'
)

foreach ($item in $Include) {
	$src = Join-Path $Root $item
	if (-not (Test-Path $src)) {
		Write-Warning "  跳过（不存在）: $item"
		continue
	}
	$dst = Join-Path $Stage $item
	if ((Get-Item $src).PSIsContainer) {
		Copy-Item $src $dst -Recurse -Force
	} else {
		Copy-Item $src $dst -Force
	}
	Write-Host "  + $item"
}

# ---- Rust 核心二进制：不打包 ----------------------------------------------
# rust/xcamd 是并行的参考实现，没有接进模块调用链（system/bin/*.sh、service.sh、
# action.sh 里零引用），打包它只是白占 384 KB。源码留在 rust/，想自己编用
# rust/build-android.ps1。源码树里若残留旧的 xcamd 同样不能带进包：架构不
# 对会误导用户。
$stale = Join-Path (Join-Path $Stage 'system\bin') 'xcamd'
if (Test-Path $stale) { Remove-Item $stale -Force }

# ---- 剔除不该入包的东西 --------------------------------------------------
$StripNames = @('.git', '.gitignore', '__pycache__', '.DS_Store', 'Thumbs.db')
# 文件工具写盘时会在同目录留下 0 字节的 .dsh-ops-update-*.lock，
# 那不是模块内容，带进包里只会让用户看到一堆莫名其妙的空文件。
$StripGlobs = @('.dsh-ops-update-*.lock', '.dsh-*.lock')
$Stripped = 0
Get-ChildItem $Stage -Recurse -Force | Where-Object {
	$n = $_.Name
	if ($StripNames -contains $n) { return $true }
	foreach ($g in $StripGlobs) { if ($n -like $g) { return $true } }
	return $false
} | ForEach-Object {
	Remove-Item $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
	$Stripped++
}
if ($Stripped -gt 0) { Write-Host "  清理冗余项: $Stripped" }

# ---- shell 语法自检（有 bash 才做）---------------------------------------
$bash = $null
foreach ($cand in @('bash', 'D:\Git\bin\bash.exe', 'D:\Git\usr\bin\bash.exe', 'C:\Program Files\Git\bin\bash.exe', 'C:\Program Files (x86)\Git\bin\bash.exe', "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe")) {
	$cmd = Get-Command $cand -ErrorAction SilentlyContinue
	if ($cmd) { $bash = $cmd.Source; break }
	if (Test-Path $cand) { $bash = $cand; break }
}

if ($bash) {
	Write-Host "  语法检查 (bash: $bash)" -ForegroundColor DarkGray
	$targets = @(
		'customize.sh',
		'service.sh',
		'system/bin/xcam_common.sh',
		'system/bin/xcam-conf-write',
		'system/bin/xcam_apply.sh',
		'system/bin/xcamctl',
		'system/bin/xcam-iso'
	)
	$fail = 0
	foreach ($t in $targets) {
		$p = Join-Path $Stage $t
		if (-not (Test-Path $p)) { continue }
		# 把 CRLF 转成 LF：Windows 上编辑过的文件若带 CRLF，Android 的 sh 会报错
		$raw = [System.IO.File]::ReadAllText($p)
		$lf  = $raw -replace "`r`n", "`n"
		if ($lf -ne $raw) {
			[System.IO.File]::WriteAllText($p, $lf, (New-Object System.Text.UTF8Encoding($false)))
			Write-Host "    换行符 CRLF->LF: $t" -ForegroundColor DarkYellow
		}
		# 用真正的 /bin/sh 语义检查（dash/bash 均可，这里用 bash --posix 近似）
		$out = & $bash -n $p 2>&1
		if ($LASTEXITCODE -ne 0) {
			Write-Host "    [语法错误] $t" -ForegroundColor Red
			Write-Host "      $out" -ForegroundColor Red
			$fail++
		} else {
			Write-Host "    ok  $t" -ForegroundColor DarkGray
		}
	}
	if ($fail -gt 0) { throw "有 $fail 个脚本语法检查未通过，已中止打包" }
} else {
	Write-Warning "  未找到 bash，跳过语法检查（建议安装 Git for Windows 后再打包）"
}

# ---- 确保关键文件是可执行的（zip 里保留不了权限，靠 customize.sh 设置）----
# Magisk 刷入时会执行 customize.sh，里面用 set_perm 修正权限。

# ---- 压缩 ----------------------------------------------------------------
if (Test-Path $ZipPath) { Remove-Item $ZipPath -Force }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$zip = [System.IO.Compression.ZipFile]::Open($ZipPath, 'Create')
try {
	$stageFull = (Resolve-Path $Stage).Path.TrimEnd('\')
	Get-ChildItem $Stage -Recurse -File -Force | ForEach-Object {
		# zip 内路径必须用正斜杠，且是相对 stage 根的路径 —— Magisk 靠这个结构识别模块
		$rel = $_.FullName.Substring($stageFull.Length).TrimStart('\') -replace '\\', '/'
		# Normalize known text assets only. Never decode/re-encode WASM or other binary files.
		$bytes = [System.IO.File]::ReadAllBytes($_.FullName)
		$extension = [System.IO.Path]::GetExtension($rel).ToLowerInvariant()
		$leaf = [System.IO.Path]::GetFileName($rel).ToLowerInvariant()
		$textExtensions = @('.sh', '.prop', '.conf', '.list', '.txt', '.json', '.xml', '.html', '.css', '.js', '.mjs', '.md', '.yml', '.yaml', '.toml', '.properties', '.kt', '.kts', '.gradle', '.map', '.svg')
		$textNames = @('xcamctl', 'xcam-iso', 'xcamweb', 'xcam-overlay', 'xcam-conf-write')
		if (($textExtensions -contains $extension) -or ($textNames -contains $leaf)) {
			$text = [System.Text.Encoding]::UTF8.GetString($bytes)
			$text = $text -replace "`r`n", "`n"
			# Do not add a BOM; Android sh must see the first byte as a command.
			$bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($text)
		}
		$entry = $zip.CreateEntry($rel, [System.IO.Compression.CompressionLevel]::Optimal)
		$stream = $entry.Open()
		try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
	}
} finally {
	$zip.Dispose()
}

$size = [math]::Round((Get-Item $ZipPath).Length / 1KB, 1)
Write-Host ""
Write-Host "打包完成: $ZipPath ($size KB)" -ForegroundColor Green

# ---- 出包自检：包结构断言 ------------------------------------------------
# 这一步以前不在流程里，结果 verify-zip 的三条档位断言过期了很久没人发现 ——
# 没人跑的检查等于没有检查，还会在别人偶尔跑的时候报假失败。
# 现在出包即验：包已经生成，但不过就停下，别拿去刷。
Write-Host ""
Write-Host "== 出包自检（verify-zip） ==" -ForegroundColor Cyan
& pwsh -NoProfile -File (Join-Path $PSScriptRoot 'test\verify-zip.ps1') -ZipPath $ZipPath
if ($LASTEXITCODE -ne 0) {
	Write-Host ""
	Write-Host "包结构自检未通过：包已生成但不要刷，先看上面的 FAIL 行。" -ForegroundColor Red
	if (-not $KeepStage) { Remove-Item $Stage -Recurse -Force -ErrorAction SilentlyContinue }
	exit 1
}

# ---- 列出包内容，方便肉眼核对 -------------------------------------------
Write-Host ""
Write-Host "包内文件：" -ForegroundColor Cyan
$z = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
try {
	$z.Entries | Sort-Object FullName | ForEach-Object {
		Write-Host ("  {0,8}  {1}" -f $_.Length, $_.FullName)
	}
	Write-Host ("  共 {0} 个文件" -f $z.Entries.Count)
} finally { $z.Dispose() }

if (-not $KeepStage) { Remove-Item $Stage -Recurse -Force -ErrorAction SilentlyContinue }
else { Write-Host "`n保留暂存目录: $Stage" -ForegroundColor DarkGray }
