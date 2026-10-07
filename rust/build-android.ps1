# ============================================================================
#  rust/build-android.ps1 —— 交叉编译 xcamd 到 Android（arm64 / armv7 / x86_64）
#
#  为什么需要独立的构建脚本：
#    Rust 交叉编译到 Android 必须有 NDK —— 链接阶段要用 NDK 的 clang 和
#    bionic 的 crt 启动文件（crt1.o / libc.so）。Rust 自己能生成目标代码，
#    但链接不出可执行文件。
#    所以本脚本会先检查 NDK，找不到就明确报错并给出获取方式，
#    绝不"假装构建成功"或者悄悄产出一个跑不了的二进制。
#
#  兼容性（这是参数化的，不是写死的）：
#    -a <API>   最低 Android API level，默认 21
#               21 = Android 5.0。二进制在 >= 该版本的设备上都能跑。
#               你要"Android 10 起"就传 -a 29（更小更省，但覆盖面窄）。
#               默认 21 是为了向下兼容到老机型（覆盖你四台里的 MIX 2S）。
#
#  用法:
#    pwsh -File rust/build-android.ps1                     # arm64, API 21
#    pwsh -File rust/build-android.ps1 -Abi armv7          # 32 位老机
#    pwsh -File rust/build-android.ps1 -Api 29             # Android 10 起
#    pwsh -File rust/build-android.ps1 -Abi all            # 三种 ABI 全构建
# ============================================================================
[CmdletBinding()]
param(
	[ValidateSet('arm64', 'armv7', 'x86_64', 'all')]
	[string]$Abi = 'arm64',
	[int]$Api = 21,
	[string]$NdkPath = '',
	[switch]$SkipVerify
)

$ErrorActionPreference = 'Stop'

$ScriptDir = $PSScriptRoot
$CrateDir  = Join-Path $ScriptDir 'xcamd'
$OutDir    = Join-Path $ScriptDir 'out'

Write-Host "== xcamd Android 交叉编译 ==" -ForegroundColor Cyan
Write-Host "  API level : $Api   （二进制在 API >= $Api 的所有设备上可运行）"
Write-Host "  ABI       : $Abi"

# ---------------------------------------------------------------------------
# 1. 找 NDK
# ---------------------------------------------------------------------------
function Find-Ndk {
	param([string]$Explicit)

	if ($Explicit) {
		if (Test-Path $Explicit) { return (Resolve-Path $Explicit).Path }
		throw "-NdkPath 指定的路径不存在: $Explicit"
	}

	# 环境变量优先
	foreach ($v in @($env:ANDROID_NDK_HOME, $env:ANDROID_NDK_ROOT, $env:NDK_HOME)) {
		if ($v -and (Test-Path $v)) { return (Resolve-Path $v).Path }
	}

	# SDK 下的 ndk/<version>，取版本号最大的
	$sdkCandidates = @(
		$env:ANDROID_HOME
		$env:ANDROID_SDK_ROOT
		"$env:LOCALAPPDATA\Android\Sdk"
		"C:\Android\Sdk"
		"$env:USERPROFILE\AppData\Local\Android\Sdk"
	) | Where-Object { $_ -and (Test-Path $_) }

	foreach ($sdk in $sdkCandidates) {
		$ndkRoot = Join-Path $sdk 'ndk'
		if (Test-Path $ndkRoot) {
			$ver = Get-ChildItem $ndkRoot -Directory -ErrorAction SilentlyContinue |
				Sort-Object { try { [version]($_.Name -replace '[^\d\.].*$','') } catch { [version]'0.0' } } -Descending |
				Select-Object -First 1
			if ($ver) { return $ver.FullName }
		}
		# 老式布局：sdk/ndk-bundle
		$bundle = Join-Path $sdk 'ndk-bundle'
		if (Test-Path $bundle) { return (Resolve-Path $bundle).Path }
	}

	# 独立解压的 NDK 常见位置
	foreach ($p in @("C:\android-ndk", "C:\ndk", "$env:USERPROFILE\android-ndk")) {
		if (Test-Path $p) { return (Resolve-Path $p).Path }
	}

	# fetch-ndk.ps1 的缓存目录：~/.xcam-ndk/ndk-<版本>/<android-ndk-rXX>/
	# 这里要往内再钻一层，因为压缩包内层还有个 android-ndk-rXX 目录。
	$cache = Join-Path $env:USERPROFILE '.xcam-ndk'
	if (Test-Path $cache) {
		foreach ($ver in (Get-ChildItem $cache -Directory -Filter 'ndk-*' -ErrorAction SilentlyContinue)) {
			# 先看是不是直接就是 NDK 根
			if (Test-Path (Join-Path $ver.FullName 'toolchains\llvm')) { return $ver.FullName }
			# 再看内层的 android-ndk-rXX
			$inner = Get-ChildItem $ver.FullName -Directory -Filter 'android-ndk-*' -ErrorAction SilentlyContinue |
				Select-Object -First 1
			if ($inner -and (Test-Path (Join-Path $inner.FullName 'toolchains\llvm'))) {
				return $inner.FullName
			}
		}
	}

	return $null
}

$ndk = Find-Ndk -Explicit $NdkPath
if (-not $ndk) {
	Write-Host ""
	Write-Host "!! 找不到 Android NDK —— 无法交叉编译。" -ForegroundColor Red
	Write-Host ""
	Write-Host "Rust 交叉编译到 Android 必须有 NDK：链接阶段要用 NDK 的 clang" -ForegroundColor Yellow
	Write-Host "和 bionic 的 crt 启动文件。Rust 自己能生成目标代码，但链接不出可执行文件。" -ForegroundColor Yellow
	Write-Host ""
	Write-Host "获取方式（任选其一）："
	Write-Host "  · Android Studio → SDK Manager → SDK Tools → 勾选 NDK (Side by side)"
	Write-Host "  · 或命令行（需要 sdkmanager）："
	Write-Host "      sdkmanager --install `"ndk;27.0.12077973`""
	Write-Host "  · 或从 https://developer.android.com/ndk/downloads 下载压缩包解压后，"
	Write-Host "    用 -NdkPath <解压目录> 指定"
	Write-Host ""
	Write-Host "装好后重跑本脚本即可。"
	exit 1
}
Write-Host "  NDK       : $ndk"

# ---------------------------------------------------------------------------
# 2. 组装目标列表与链接器
# ---------------------------------------------------------------------------
$targets = switch ($Abi) {
	'arm64'  { @(@{ Name = 'aarch64-linux-android';    Triple = 'aarch64-linux-android';    Cc = "$ndk\toolchains\llvm\prebuilt\windows-x86_64\bin\aarch64-linux-android$Api-clang.cmd" }) }
	'armv7'  { @(@{ Name = 'armv7-linux-androideabi';  Triple = 'armv7-linux-androideabi';  Cc = "$ndk\toolchains\llvm\prebuilt\windows-x86_64\bin\armv7a-linux-androideabi$Api-clang.cmd" }) }
	'x86_64' { @(@{ Name = 'x86_64-linux-android';     Triple = 'x86_64-linux-android';     Cc = "$ndk\toolchains\llvm\prebuilt\windows-x86_64\bin\x86_64-linux-android$Api-clang.cmd" }) }
	'all'    {
		@(
			@{ Name = 'aarch64-linux-android';   Triple = 'aarch64-linux-android';   Cc = "$ndk\toolchains\llvm\prebuilt\windows-x86_64\bin\aarch64-linux-android$Api-clang.cmd" }
			@{ Name = 'armv7-linux-androideabi'; Triple = 'armv7-linux-androideabi'; Cc = "$ndk\toolchains\llvm\prebuilt\windows-x86_64\bin\armv7a-linux-androideabi$Api-clang.cmd" }
			@{ Name = 'x86_64-linux-android';    Triple = 'x86_64-linux-android';    Cc = "$ndk\toolchains\llvm\prebuilt\windows-x86_64\bin\x86_64-linux-android$Api-clang.cmd" }
		)
	}
}

# NDK 较新版本里 clang 包装脚本可能不是 .cmd 而是无扩展名，做个兜底探测
foreach ($t in $targets) {
	if (-not (Test-Path $t.Cc)) {
		$alt = $t.Cc -replace '\.cmd$', ''
		if (Test-Path $alt) {
			$t.Cc = $alt
		} else {
			# 再试 llvm 目录下不带 API 后缀的形式
			Write-Warning "链接器包装脚本不存在: $($t.Cc)"
		}
	}
}

# ---------------------------------------------------------------------------
# 3. 确保 rust target 已安装
# ---------------------------------------------------------------------------
$rustup = Get-Command rustup -ErrorAction SilentlyContinue
if (-not $rustup) {
	$cand = "$env:USERPROFILE\.cargo\bin\rustup.exe"
	if (Test-Path $cand) { $rustup = Get-Item $cand }
}
if (-not $rustup) { throw "找不到 rustup，无法添加交叉编译目标" }

foreach ($t in $targets) {
	Write-Host "`n-- 目标 $($t.Name)"
	$installed = & rustup target list --installed 2>&1
	if ($installed -notcontains $t.Name) {
		Write-Host "   添加 target..."
		& rustup target add $t.Name 2>&1 | Select-Object -Last 3 | ForEach-Object { Write-Host "   $_" }
	} else {
		Write-Host "   target 已安装"
	}
}

# ---------------------------------------------------------------------------
# 4. 构建
# ---------------------------------------------------------------------------
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

Push-Location $CrateDir
try {
	# 把当前 toolchain 固定成 msvc 默认（不指定 +toolchain，用 default）
	foreach ($t in $targets) {
		Write-Host "`n-- 编译 $($t.Name) (API $Api)"

		# 通过环境变量把链接器告诉 cargo。
		# 变量名规则：CARGO_TARGET_<TRIPLE 大写、'-' 换成 '_'>_LINKER
		# 注意：PowerShell 不支持 $env:FOO_$(...) 这种在变量名里做子表达式，
		#       必须用 Set-Item -Path "Env:NAME"，这里已经踩过一次。
		$upper = $t.Name.ToUpper() -replace '-', '_'
		Set-Item -Path "Env:CARGO_TARGET_${upper}_LINKER" -Value $t.Cc

		& cargo build --release --target $t.Triple 2>&1 | ForEach-Object {
			if ($_ -match 'error') { Write-Host "   $_" -ForegroundColor Yellow }
			elseif ($_ -match 'Compiling|Finished') { Write-Host "   $_" -ForegroundColor DarkGray }
		}
		if ($LASTEXITCODE -ne 0) {
			Write-Host "   [失败] $($t.Name) —— 编译未通过" -ForegroundColor Red
			Pop-Location
			exit 1
		}

		# 拷贝产物
		$artifact = Join-Path $CrateDir "target\$($t.Triple)\release\xcamd"
		if (-not (Test-Path $artifact)) { $artifact = "$artifact.exe" }
		if (Test-Path $artifact) {
			$dest = Join-Path $OutDir "xcamd-$($t.Name)"
			Copy-Item $artifact $dest -Force
			$size = [math]::Round((Get-Item $dest).Length / 1KB, 1)
			Write-Host "   产物: $dest ($size KB)" -ForegroundColor Green
		} else {
			Write-Host "   [失败] 找不到产物 $artifact" -ForegroundColor Red
		}
	}
} finally {
	Pop-Location
}

# ---------------------------------------------------------------------------
# 5. 验证产物：ELF 头 + 声明的 ANDROID_API
# ---------------------------------------------------------------------------
if (-not $SkipVerify) {
	Write-Host "`n== 产物验证 ==" -ForegroundColor Cyan
	foreach ($f in Get-ChildItem $OutDir -Filter 'xcamd-*' -File) {
		$bytes = [System.IO.File]::ReadAllBytes($f.FullName)
		if ($bytes.Length -lt 20) { Write-Host "  $($f.Name): 太小，可疑" -ForegroundColor Red; continue }

		# ELF magic
		$isElf = ($bytes[0] -eq 0x7F -and $bytes[1] -eq 0x45 -and $bytes[2] -eq 0x4C -and $bytes[3] -eq 0x46)
		# e_machine: 0xB7 = AArch64, 0x28 = ARM, 0x3E = x86-64  (小端，偏移 18)
		$machine = $bytes[18] -bor ($bytes[19] -shl 8)
		$machineName = switch ($machine) {
			0xB7 { 'AArch64 (arm64-v8a)' }
			0x28 { 'ARM (armeabi-v7a)' }
			0x3E { 'x86-64' }
			default { "未知 (0x$('{0:x}' -f $machine))" }
		}
		$size = [math]::Round($f.Length / 1KB, 1)

		if ($isElf) {
			Write-Host "  ✅ $($f.Name)  ELF / $machineName / $size KB" -ForegroundColor Green
		} else {
			Write-Host "  ❌ $($f.Name) 不是 ELF（交叉编译失败）" -ForegroundColor Red
		}

		# 尝试从 .note.android.ident 读 ANDROID_API。
		# 该 note 结构：namesz(4) descsz(4) type(4) name("Android\0") desc(ANDROID_API: u32)
		$marker = [System.Text.Encoding]::ASCII.GetBytes("Android")
		$found = $false
		for ($i = 0; $i -lt [Math]::Min($bytes.Length - 32, 2MB); $i++) {
			if ($bytes[$i] -eq $marker[0] -and $bytes[$i+1] -eq $marker[1] -and $bytes[$i+2] -eq $marker[2]) {
				$desc = $bytes[$i+8] -bor ($bytes[$i+9] -shl 8) -bor ($bytes[$i+10] -shl 16) -bor ($bytes[$i+11] -shl 24)
				if ($desc -gt 0 -and $desc -lt 100) {
					Write-Host "     声明的 ANDROID_API = $desc （该二进制可在 API >= $desc 的设备上运行）"
					$found = $true
					break
				}
			}
		}
		if (-not $found) {
			Write-Host "     未能从二进制中读出 ANDROID_API note（不影响运行，仅缺少自证）"
		}
	}
}

Write-Host "`n完成。产物在: $OutDir" -ForegroundColor Cyan
Write-Host "部署方式：把对应 ABI 的文件拷贝到模块的 system/bin/ 下，重命名为 xcamd" -ForegroundColor DarkGray
