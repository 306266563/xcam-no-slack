# ============================================================================
#  rust/fetch-ndk.ps1 —— 下载并解压 Android NDK（用于交叉编译 xcamd）
#
#  为什么需要它：Rust 交叉编译到 Android 必须链接 bionic 的 crt 启动文件，
#  那些文件只在 NDK 里。Rust 自己能生成目标代码，但链接不出可执行文件。
#
#  这个脚本从 Google 官方仓库元数据里挑出合适的 NDK 版本，
#  校验 sha1 后解压。不接受"下载失败就算了"—— 校验不过就报错退出。
#
#  用法:
#    pwsh -File rust/fetch-ndk.ps1              # 挑最新稳定版
#    pwsh -File rust/fetch-ndk.ps1 -Rev 27      # 指定主版本（推荐 27，LTS）
# ============================================================================
[CmdletBinding()]
param(
	[string]$Rev = '',
	[string]$CacheDir = "$env:USERPROFILE\.xcam-ndk"
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null

Write-Host "== 获取 Android NDK ==" -ForegroundColor Cyan
Write-Host "  缓存目录: $CacheDir"

# ---------------------------------------------------------------------------
# 1. 拉官方仓库元数据
# ---------------------------------------------------------------------------
$metaPath = Join-Path $CacheDir 'repository2-3.xml'
if (-not (Test-Path $metaPath) -or ((Get-Item $metaPath).Length -lt 100000)) {
	Write-Host "  下载仓库元数据..."
	Invoke-WebRequest -Uri 'https://dl.google.com/android/repository/repository2-3.xml' `
		-OutFile $metaPath -TimeoutSec 180 -UseBasicParsing
}
$raw = Get-Content $metaPath -Raw

# 用正则切出每个 ndk remotePackage 块，避免依赖 XML 命名空间
$blocks = [regex]::Matches($raw, '(?s)<remotePackage path="ndk;([^"]+)">(.*?)</remotePackage>')
if ($blocks.Count -eq 0) { throw "元数据里没有解析到任何 ndk 包" }
Write-Host "  元数据里共 $($blocks.Count) 个 NDK 包"

# ---------------------------------------------------------------------------
# 2. 挑版本：优先指定主版本里最新的；未指定则取最新
#    注意 revision 是 major.minor.micro，major 是 NDK 大版本（如 27）
# ---------------------------------------------------------------------------
$candidates = foreach ($b in $blocks) {
	$ver = $b.Groups[1].Value
	$body = $b.Groups[2].Value

	# 该包的 windows 归档
	$w = [regex]::Match($body, '(?s)<complete>\s*<size>(\d+)</size>\s*<checksum type="(\w+)">([0-9a-f]+)</checksum>\s*<url>([^<]+)</url>\s*</complete>\s*<host-os>windows</host-os>')
	if (-not $w.Success) { continue }

	[pscustomobject]@{
		Version = $ver
		Major   = [int]($ver -split '\.')[0]
		Minor   = [int]($ver -split '\.')[1]
		Size    = [int64]$w.Groups[1].Value
		HashAlg = $w.Groups[2].Value
		Hash    = $w.Groups[3].Value
		# 注意：元数据里的 <url> 是相对路径（如 android-ndk-r27d-windows.zip），
		# 需要自己拼仓库基址。漏了这一步会得到
		# "Could not find file '...\android-ndk-r27d-windows.zip'" —— 踩过一次。
		Url     = if ($w.Groups[4].Value -match '^https?://') {
					$w.Groups[4].Value
				  } else {
					'https://dl.google.com/android/repository/' + $w.Groups[4].Value
				  }
	}
}

if (-not $candidates) { throw "没有找到带 windows 归档的 NDK 包" }

if ($Rev) {
	$want = [int]$Rev
	$pick = $candidates | Where-Object { $_.Major -eq $want } |
		Sort-Object Minor -Descending | Select-Object -First 1
	if (-not $pick) { throw "没有找到主版本 $Rev 的 NDK（可用: $(($candidates.Major | Sort-Object -Unique) -join ', ')）" }
} else {
	$pick = $candidates | Sort-Object Major, Minor -Descending | Select-Object -First 1
}

Write-Host "  选定版本 : $($pick.Version)"
Write-Host "  下载地址 : $($pick.Url)"
Write-Host "  大小     : $([math]::Round($pick.Size/1MB,0)) MB"

# ---------------------------------------------------------------------------
# 3. 下载（带校验）
# ---------------------------------------------------------------------------
$zipName = Split-Path $pick.Url -Leaf
$zipPath = Join-Path $CacheDir $zipName

if (Test-Path $zipPath) {
	$have = (Get-Item $zipPath).Length
	if ($have -eq $pick.Size) {
		Write-Host "  已存在且大小一致，跳过下载"
	} else {
		Write-Host "  已存在但大小不符（$have vs $($pick.Size)），重新下载"
		Remove-Item $zipPath -Force
	}
}

if (-not (Test-Path $zipPath)) {
	Write-Host "  下载中（$([math]::Round($pick.Size/1MB,0)) MB，可能需要几分钟）..."
	$sw = [System.Diagnostics.Stopwatch]::StartNew()
	# 用 WebClient 以支持进度回调；不设超时上限（大文件）
	$wc = New-Object System.Net.WebClient
	$wc.DownloadFile($pick.Url, $zipPath)
	$sw.Stop()
	Write-Host "  下载完成，用时 $([math]::Round($sw.Elapsed.TotalSeconds,0)) 秒"
}

# ---------------------------------------------------------------------------
# 4. 校验哈希（不通过就删掉并报错，绝不"凑合用"）
# ---------------------------------------------------------------------------
Write-Host "  校验 $($pick.HashAlg)..."
$actual = switch ($pick.HashAlg.ToLower()) {
	'sha1'   { (Get-FileHash $zipPath -Algorithm SHA1).Hash.ToLower() }
	'sha256' { (Get-FileHash $zipPath -Algorithm SHA256).Hash.ToLower() }
	default  { throw "不支持的校验算法: $($pick.HashAlg)" }
}
if ($actual -ne $pick.Hash.ToLower()) {
	Remove-Item $zipPath -Force -ErrorAction SilentlyContinue
	throw "校验失败！期望 $($pick.Hash)，实际 $actual。已删除损坏文件，请重试。"
}
Write-Host "  校验通过" -ForegroundColor Green

# ---------------------------------------------------------------------------
# 5. 解压
# ---------------------------------------------------------------------------
$extractRoot = Join-Path $CacheDir "ndk-$($pick.Version)"
if (Test-Path (Join-Path $extractRoot 'toolchains\llvm')) {
	Write-Host "  已解压，跳过"
} else {
	Write-Host "  解压中..."
	if (Test-Path $extractRoot) { Remove-Item $extractRoot -Recurse -Force }
	New-Item -ItemType Directory -Path $extractRoot -Force | Out-Null
	Expand-Archive -Path $zipPath -DestinationPath $extractRoot -Force
}

# NDK 压缩包内层通常还有一层 android-ndk-rXX 目录
$inner = Get-ChildItem $extractRoot -Directory | Where-Object { $_.Name -like 'android-ndk-*' } | Select-Object -First 1
$ndkRoot = if ($inner) { $inner.FullName } else { $extractRoot }

# 验证关键文件确实存在（否则后面构建会以很难懂的方式失败）
$clangDir = Join-Path $ndkRoot 'toolchains\llvm\prebuilt\windows-x86_64\bin'
if (-not (Test-Path $clangDir)) {
	throw "解压后找不到 clang 目录: $clangDir —— NDK 包结构可能变了"
}
$wrappers = Get-ChildItem $clangDir -Filter 'aarch64-linux-android*-clang*' | Select-Object -First 3
Write-Host "  找到 clang 包装脚本: $(($wrappers.Name) -join ', ')"

Write-Host ""
Write-Host "NDK 就绪: $ndkRoot" -ForegroundColor Green
Write-Host ""
Write-Host "下一步：" -ForegroundColor Cyan
Write-Host "  pwsh -File rust/build-android.ps1 -NdkPath `"$ndkRoot`""
Write-Host ""
# 输出成机器可读，方便构建脚本串起来
Write-Host "XCAM_NDK_PATH=$ndkRoot"
