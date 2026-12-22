#  test/verify-zip.ps1 —— 验证打包结果是不是真的能刷
#
#  为什么单独写这个：包内容错了，往往要刷进手机、重启、发现相机没反应才察觉。
#  本脚本把该在电脑上查完的都查掉。
#
#  用法: pwsh -File test/verify-zip.ps1 [-ZipPath <路径>]
[CmdletBinding()]
param(
	[string]$ZipPath,
	[string]$Root = (Join-Path $PSScriptRoot '..')
)

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path $Root).Path

if (-not $ZipPath) {
	$dist = Join-Path $Root 'dist'
	$cand = Get-ChildItem $dist -Filter '*.zip' -ErrorAction SilentlyContinue |
		Sort-Object LastWriteTime -Descending | Select-Object -First 1
	if (-not $cand) { throw "dist 下没有 zip，请先运行 build.ps1" }
	$ZipPath = $cand.FullName
}

$script:Fail = 0
$script:Pass = 0
function Ok   ($m) { $script:Pass++; Write-Host "  [ok]   $m" -ForegroundColor DarkGray }
function Bad  ($m) { $script:Fail++; Write-Host "  [FAIL] $m" -ForegroundColor Red }
function Warn ($m) { Write-Host "  [warn] $m" -ForegroundColor Yellow }

Write-Host "== 验证 zip: $ZipPath ==" -ForegroundColor Cyan
Write-Host ""

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
try {
	$names = $zip.Entries | ForEach-Object { $_.FullName }

	# --- 1. 必需文件必须在根目录（Magisk 靠这个结构识别模块） -------------
	Write-Host "-- 1. 模块结构" -ForegroundColor White
	foreach ($must in @('module.prop', 'customize.sh', 'post-fs-data.sh', 'service.sh')) {
		if ($names -contains $must) { Ok "$must 在包根目录" }
		else { Bad "$must 不在包根目录（Magisk 会认不出模块）" }
	}
	$lutEntry = $zip.Entries | Where-Object { $_.FullName -eq 'system/bin/xcam-lut' } | Select-Object -First 1
	if (-not $lutEntry) {
		Bad 'system/bin/xcam-lut 不在包内（成片 LUT 后处理不可用）'
	} else {
		$lutStream = $lutEntry.Open()
		$lutMem = New-Object System.IO.MemoryStream
		try { $lutStream.CopyTo($lutMem); $lutBytes = $lutMem.ToArray() } finally { $lutMem.Dispose(); $lutStream.Dispose() }
		$sha = [System.Security.Cryptography.SHA256]::Create()
		try { $lutHash = [Convert]::ToHexString($sha.ComputeHash($lutBytes)).ToLowerInvariant() } finally { $sha.Dispose() }
		$isElf = $lutBytes.Length -ge 20 -and $lutBytes[0] -eq 0x7f -and $lutBytes[1] -eq 0x45 -and
			$lutBytes[2] -eq 0x4c -and $lutBytes[3] -eq 0x46 -and $lutBytes[4] -eq 2 -and $lutBytes[18] -eq 0xb7 -and $lutBytes[19] -eq 0
		if ($isElf -and $lutBytes.Length -gt 50000) { Ok "包内 xcam-lut 是 AArch64 ELF（$($lutBytes.Length) 字节）" }
		else { Bad "包内 xcam-lut 不是预期的 AArch64 ELF 或已被截断（$($lutBytes.Length) 字节）" }
		$srcBin = Join-Path $Root 'system\bin\xcam-lut'
		if ((Test-Path $srcBin) -and ((Get-FileHash $srcBin -Algorithm SHA256).Hash.ToLowerInvariant() -eq $lutHash)) {
			Ok "包内 xcam-lut 与源码树二进制 SHA256 一致（$lutHash）"
		} else {
			Bad '包内 xcam-lut 与源码树二进制不一致（打包过程损坏或包已过期）'
		}
		if ($names -contains 'native/xcam-lut/xcam_lut.c' -or $names -contains 'native/xcam-lut/vendor/stb_image.h') {
			Bad 'native 源码头文件被塞进模块包'
		} else {
			Ok 'native 源码与构建目录未入包'
		}
	}

	# --- 2. 绝对不能入包的东西 -------------------------------------------
	Write-Host "`n-- 2. 不该入包的内容" -ForegroundColor White
	$forbidden = @(
		@{ pat = '^run/';             why = '运行时状态（含备份、日志、凭据）' },
		@{ pat = '^local/';           why = '用户私有文件（可能含云端凭据）' },
		@{ pat = '^dist/';            why = '打包产物' },
		@{ pat = '^\.stage/';         why = '打包暂存目录' },
		@{ pat = '\.git/';            why = 'git 仓库' },
		@{ pat = '\.apk$';            why = 'APK（版权风险，且本模块不捆绑任何 APK）' },
		@{ pat = '\.so$';             why = '二进制库（会让包体积失控，且不应内置）' },
		@{ pat = 'credential';        why = '凭据文件' },
		@{ pat = '\.zip$';            why = '嵌套压缩包' },
		@{ pat = 'test/';             why = '开发期自测脚本（不必入包）' },
		@{ pat = '^rust/';            why = 'Rust 源码与构建产物（二进制应单独放进 system/bin）' },
		@{ pat = '^native/';          why = '主机测试源码/构建产物（只应发布 arm64 release 二进制）' },
		@{ pat = '^\.stage/';         why = '打包暂存目录' }
	)
	$hit = 0
	foreach ($f in $forbidden) {
		$m = $names | Where-Object { $_ -match $f.pat }
		if ($m) { Bad "包含 $($f.why): $($m -join ', ')"; $hit++ }
	}
	if ($hit -eq 0) { Ok "没有运行时数据 / 私有文件 / APK / 二进制库混入" }

	# --- 3. 逐个条目检查换行符与 BOM -------------------------------------
	Write-Host "`n-- 3. 文本条目换行符与 BOM" -ForegroundColor White
	$crlfFiles = @()
	$bomFiles  = @()
	$textExts  = @('.sh', '.prop', '.conf', '.list', '.md', '.txt')
	foreach ($e in $zip.Entries) {
		if ($e.Length -eq 0) { continue }
		$isText = $false
		foreach ($ext in $textExts) { if ($e.Name -like "*$ext") { $isText = $true } }
		if ($e.Name -eq 'base' -or $e.Name -eq 'README') { $isText = $true }
		if (-not $isText) { continue }

		$sr = New-Object System.IO.StreamReader($e.Open())
		$content = $sr.ReadToEnd()
		$sr.Close()
		if ($content.Contains("`r`n")) { $crlfFiles += $e.FullName }
		if ($content.Length -gt 0 -and $content[0] -eq [char]0xFEFF) { $bomFiles += $e.FullName }
	}
	if ($crlfFiles.Count -eq 0) { Ok "所有文本条目换行符为 LF" }
	else { Bad "存在 CRLF（Android sh 会报错）: $($crlfFiles -join ', ')" }
	if ($bomFiles.Count -eq 0) { Ok "所有文本条目无 BOM" }
	else { Bad "存在 BOM: $($bomFiles -join ', ')" }

	# --- 3b. 可执行脚本必须无 CRLF 且带执行权限提示 ----------------------
	# 单独再查一遍 shebang 脚本：CRLF 会让 sh 在第一行就失败，
	# 这类错误在设备上表现为"模块完全没反应"，很难定位，所以值得专门一道关。
	Write-Host "`n-- 3b. 脚本可执行性前提" -ForegroundColor White
	$shScripts = @(
		'customize.sh', 'post-fs-data.sh', 'service.sh',
		'system/bin/xcamctl', 'system/bin/xcam-iso',
		'system/bin/xcam_common.sh', 'system/bin/xcam_apply.sh'
	)
	$badSh = @()
	foreach ($s in $shScripts) {
		$e = $zip.Entries | Where-Object { $_.FullName -eq $s } | Select-Object -First 1
		if (-not $e) { $badSh += "$s(缺失)"; continue }
		$rd = New-Object System.IO.StreamReader($e.Open())
		$txt = $rd.ReadToEnd(); $rd.Close()
		$first = ($txt -split "`n")[0].TrimEnd("`r")
		if ($txt.Contains("`r`n")) { $badSh += "$s(CRLF)" }
		elseif (-not $first.StartsWith('#!')) { $badSh += "$s(无shebang)" }
	}
	if ($badSh.Count -eq 0) { Ok "$($shScripts.Count) 个 shell 脚本均无 CRLF 且带 shebang（可执行前提满足）" }
	else { Bad "脚本可执行前提不满足: $($badSh -join ', ')" }
	# customize.sh 必须给这些脚本设执行权限，否则装了也跑不起来
	$cust = $zip.Entries | Where-Object { $_.FullName -eq 'customize.sh' } | Select-Object -First 1
	$rd = New-Object System.IO.StreamReader($cust.Open()); $custTxt = $rd.ReadToEnd(); $rd.Close()
	if ([regex]::IsMatch($custTxt, 'set_perm_recursive\s+"\$MODDIR/system/bin"')) {
		Ok "customize.sh 为 system/bin 递归设置了执行权限"
	} else {
		Bad "customize.sh 没有为 system/bin 设置执行权限 —— 脚本会无法执行"
	}

	# --- 4. 关键脚本第一行必须是 shebang ---------------------------------
	Write-Host "`n-- 4. 脚本 shebang" -ForegroundColor White
	foreach ($s in @('customize.sh', 'post-fs-data.sh', 'service.sh', 'system/bin/xcamctl', 'system/bin/xcam-iso',
	                 'system/bin/xcam_common.sh', 'system/bin/xcam_apply.sh')) {
		$e = $zip.Entries | Where-Object { $_.FullName -eq $s } | Select-Object -First 1
		if (-not $e) { Bad "$s 缺失"; continue }
		$sr = New-Object System.IO.StreamReader($e.Open())
		$first = $sr.ReadLine()
		$sr.Close()
		if ($first -like '#!*') { Ok "$s -> $first" }
		else { Bad "$s 第一行不是 shebang: $first" }
	}

	# --- 5. 关键内容抽查 -------------------------------------------------
	# 注意：这里必须用 [regex]::IsMatch 而不是 -match 操作符。
	#   -match 会写 PowerShell 的自动变量 $Matches，在循环里连续调用时
	#   会出现"模式明明是对的却报 False"的假阳性（第一版就踩了这个坑）。
	Write-Host "`n-- 5. 关键内容抽查" -ForegroundColor White
	$checks = @(
		@{ file = 'module.prop';        pat = '(?m)^id=';                      desc = 'module.prop 有 id' },
		@{ file = 'module.prop';        pat = '(?m)^version=';                 desc = 'module.prop 有 version' },
		@{ file = 'module.prop';        pat = '(?m)^versionCode=';             desc = 'module.prop 有 versionCode' },
		@{ file = 'customize.sh';       pat = 'xcam_apply\.sh';                desc = 'customize.sh 加载了应用引擎' },
		# 注意：这里不检查 customize.sh 是否调用 xc_apply_profile。
		# 安装阶段不改系统文件是刻意设计：首启由 service.sh 应用，才有熔断保护。
		@{ file = 'service.sh';         pat = 'xc_apply_profile';              desc = 'service.sh 会开机应用' },
		@{ file = 'service.sh';         pat = 'pending_check';                 desc = 'service.sh 有熔断检查' },
		# v1.6.0 起属性改在 post-fs-data 阶段注入：那一阶段 HAL 还没起，属性才吃得进去。
		# 少了这个脚本，模块会退回「开机后手动 apply 才有效」的老毛病。
		@{ file = 'post-fs-data.sh';    pat = 'XC_PROP_ONLY=1';                desc = 'post-fs-data 只跑属性类条目' },
		@{ file = 'post-fs-data.sh';    pat = 'xc_apply_profile';              desc = 'post-fs-data 在 HAL 之前应用档位' },
		@{ file = 'post-fs-data.sh';    pat = 'early-props\.stamp';            desc = 'post-fs-data 留属性记账' },
		@{ file = 'system/bin/xcam_apply.sh'; pat = 'XC_PROP_ONLY';            desc = '应用引擎支持属性-only 模式' },
		@{ file = 'system/bin/xcamctl'; pat = 'xc_cmd_check';                  desc = 'xcamctl 有 check 命令' },
		@{ file = 'system/bin/xcamctl'; pat = 'xc_cmd_gcam';                   desc = 'xcamctl 有 gcam 命令' },
		@{ file = 'system/bin/xcamctl'; pat = 'xc_cmd_sig';                    desc = 'xcamctl 有 sig 命令（相机版本指纹）' },
		@{ file = 'system/bin/xcamctl'; pat = 'xc_cmd_resolve';                desc = 'xcamctl 有 resolve 命令（选档依据）' },
		@{ file = 'system/bin/xcamctl'; pat = 'xc_cam_pkg_version';            desc = 'xcamctl 读取相机 App 版本' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'xc_cam_pkg_version';     desc = '公共库能取相机版本' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'xc_cam_lib_sig';         desc = '公共库有相机库指纹' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'xc_sig_check';           desc = '公共库有签名变化检测' },
		@{ file = 'service.sh';         pat = 'xc_sig_check';                  desc = '开机比对相机版本/签名' },
		@{ file = 'system/bin/xcamctl'; pat = 'XCAM_EMPTY_TEMPLATE';           desc = 'xcamctl 会跳过空模板档' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'sdm845\|sdm845p\|sda845'; desc = 'SoC 映射含 sdm845 精确匹配' },
		@{ file = 'profiles/_base-qcom/overrides.list'; pat = 'overrideEnableMFNR'; desc = '高通基底含多帧降噪（各世代继承）' },
		@{ file = 'profiles/soc-qcom-845/base';           pat = '_base-qcom';  desc = '845 档继承 _base-qcom' },
		@{ file = 'profiles/soc-qcom-8elite/base';        pat = '_base-qcom';  desc = '8至尊版 档继承 _base-qcom' },
		@{ file = 'customize.sh';                         pat = '默认直接继续';        desc = '安装默认直接继续（不读按键，避免脆弱段导致刷入失败）' },
		@{ file = 'customize.sh';                         pat = 'ENABLE_VOLUME_KEY_CONFIRM'; desc = '保留可选的人工确认开关' },
		@{ file = 'system/bin/xcam_common.sh';            pat = "cat <<'EOF'";        desc = '注册表 here-doc 起始存在（丢失会导致刷入失败）' }
		@{ file = 'profiles/safe-runtime/overrides.list'; pat = 'prop-set|persist.vendor.camera.logVerboseMask'; desc = '默认档位用 prop-set（不存在也写，否则永不生效）' },
		@{ file = 'system/bin/xcam_apply.sh';             pat = 'prop-set\|';            desc = '应用引擎支持 prop-set 指令' },
		@{ file = 'system/bin/xcam_common.sh';            pat = 'xc_setprop_soft';     desc = 'prop-set 的实现函数存在' },
		@{ file = 'config/xcam.conf';                     pat = 'xcamctl set';   desc = '配置文件写清了改法' },
		@{ file = 'profiles/safe-runtime/overrides.list'; pat = '三个档位怎么选';       desc = '档位文档写明三档区别' }
		@{ file = 'system/bin/xcam_common.sh';            pat = 'xc_conf_doc';        desc = '有往 applied.conf 写说明的函数' },
		@{ file = 'system/bin/xcam_common.sh';            pat = 'ACTIVE_PROFILE\s+该填什么'; desc = 'applied.conf 说明含档位填法' },
		@{ file = 'customize.sh';                         pat = 'xc_conf_doc';        desc = '安装时写入档位说明' },
		@{ file = 'system/etc/profile.d/xcam.sh';         pat = 'PATH=';              desc = 'shell 初始化把命令加入 PATH' },
		@{ file = 'customize.sh';                         pat = '路径：/data/adb/xcam/bin/'; desc = '安装时告知命令可直接执行' },
		@{ file = 'customize.sh';                         pat = '配置检测';            desc = '安装时检测哪些配置会生效' },
		@{ file = 'customize.sh';                         pat = 'ENABLE=true';        desc = '刷入即生效' },
		@{ file = 'action.sh';                            pat = '状态';               desc = '操作按钮脚本在包内' },
		@{ file = 'action.sh';                            pat = '模块库加载失败';      desc = '操作按钮有兜底输出' },
		@{ file = 'uninstall.sh';                         pat = 'xc_rollback';        desc = '卸载时自动还原改动' },
		@{ file = 'uninstall.sh';                         pat = 'broot=';             desc = '卸载有兜底还原（库加载失败也能还原）' },
		@{ file = 'config/xcam.conf';                     pat = '(?m)^ENABLE=true';   desc = '配置默认启用' },
		# 四台基准机型专属档必须都在包里（v1 的承诺）
		@{ file = 'profiles/device-polaris/overrides.list'; pat = 'persist\.vendor\.camera'; desc = 'MIX 2S 专属档在包内' },
		@{ file = 'profiles/device-alioth/overrides.list';  pat = 'overrideEnableMFNR';      desc = 'K40 专属档含多帧降噪项' },
		@{ file = 'profiles/device-xaga/overrides.list';    pat = 'mtkcam';                  desc = 'Note 11T Pro 专属档（MTK 机制说明）' },
		@{ file = 'profiles/device-xaga/overrides.list';    pat = 'prop-if-exists';          desc = 'MTK 档用 prop-if-exists（不编造键名）' },
		@{ file = 'system/bin/xcam_apply.sh';  pat = 'prop-if-exists';        desc = '引擎支持 prop-if-exists 指令' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'xc_setprop_if_exists';  desc = '公共库有"仅在属性存在时写入"' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'xc_camera2_caps';       desc = '公共库有 Camera2 能力探测' },
		@{ file = 'system/bin/xcamctl';        pat = 'xc_camera2_caps';       desc = 'xcamctl 用上 Camera2 能力探测' },
		@{ file = 'profiles/device-dada/overrides.list';    pat = '收益空间最小|默认';        desc = 'Xiaomi 15 专属档（保守策略）' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'polaris';        desc = '机型注册表含 polaris' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'alioth';         desc = '机型注册表含 alioth' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'xaga';           desc = '机型注册表含 xaga' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'dada';           desc = '机型注册表含 dada' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'mt6895';         desc = 'SoC 映射含 mt6895（天玑8100）' },
		@{ file = 'module.prop';               pat = 'SakuraTears';    desc = '作者为 SakuraTears' },
		@{ file = 'module.prop';               pat = '(?m)^name=相机不摆烂$'; desc = '显示名为 相机不摆烂' },
		@{ file = 'module.prop';               pat = '(?m)^id=xcam_no_slack$';       desc = '模块 id 为 xcam_no_slack' },
		@{ file = 'module.prop';               pat = '(?m)^name=相机不摆烂$';     desc = '模块名为「相机不摆烂」' },
		# 介绍会被反复重写，别把某一版的具体文案写死在这里 ——
		# 上一版断言「不让厂商的省电策略拖累相机」，文案一换就报假失败。
		# 只查它说的是不是本模块真正在做的事。
		@{ file = 'module.prop';               pat = '(?m)^description=.+great again'; desc = '模块介绍是 Let the Xiaomi camera great again!' },
		@{ file = 'config/xcam.conf';          pat = '(?m)^ENABLE_VERSION_WATCH=true'; desc = '相机版本监控默认开启' },
		@{ file = 'service.sh';                pat = 'ENABLE_VERSION_WATCH'; desc = 'service.sh 尊重版本监控开关' },
		# 全系高通世代档：必须覆盖 845 → 8 至尊版
		@{ file = 'profiles/soc-qcom-845/overrides.list';    pat = 'sdm845';      desc = '骁龙845 世代档' },
		@{ file = 'profiles/soc-qcom-855/overrides.list';    pat = 'sm8150';      desc = '骁龙855 世代档' },
		@{ file = 'profiles/soc-qcom-870/overrides.list';    pat = 'sm8250';      desc = '骁龙870 世代档（含865）' },
		@{ file = 'profiles/soc-qcom-888/overrides.list';    pat = 'sm8350';      desc = '骁龙888 世代档' },
		@{ file = 'profiles/soc-qcom-8gen1/overrides.list';  pat = 'sm8450';      desc = '骁龙8Gen1 世代档' },
		@{ file = 'profiles/soc-qcom-8gen2/overrides.list';  pat = 'sm8550';      desc = '骁龙8Gen2 世代档' },
		@{ file = 'profiles/soc-qcom-8gen3/overrides.list';  pat = 'sm8650';      desc = '骁龙8Gen3 世代档' },
		@{ file = 'profiles/soc-qcom-8elite/overrides.list'; pat = 'sm8750';      desc = '骁龙8至尊版 世代档' },
		@{ file = 'profiles/_base-qcom/overrides.list';      pat = 'numPCRsBeforeStreamOn'; desc = '高通通用基底档' },
		# 扫描器与生成器（扫描器跑在手机上，必须在包内；生成器是 PC 端脚本，
		# v1.1.2 起不再随包分发，所以那条断言一起去掉）
		@{ file = 'system/bin/xcam-scan';      pat = 'scan_keys';           desc = '厂商键名扫描器在包内' },
		@{ file = 'system/bin/xcamctl';        pat = 'xc_cmd_scan';         desc = 'xcamctl 有 scan 子命令' },
		@{ file = 'system/bin/xcam-overlay';   pat = 'OVERLAY_ROOT';        desc = 'magic mount 叠加工具在包内' },
		@{ file = 'system/bin/xcamctl';        pat = 'xc_cmd_overlay';      desc = 'xcamctl 有 overlay 子命令' },
		@{ file = 'system/bin/xcam-night';     pat = '进光量在软件层唯一真实的抓手'; desc = '夜景工具讲清了进光量边界' },
		@{ file = 'system/bin/xcam-libs';      pat = '换库不会提升画质';     desc = '库工具讲清了换库不提升画质' },
		@{ file = 'system/bin/xcam-fw';        pat = '跨机型搬参数必然偏色';  desc = '固件比对工具拒绝跨机型' },
		@{ file = 'system/bin/xcam-fw';        pat = 'make-profile';        desc = '固件工具能生成回退档位' },
		@{ file = 'system/bin/xcamctl';        pat = 'xc_cmd_fw';           desc = 'xcamctl 有 fw 子命令' },
		@{ file = 'system/bin/xcam-libs';      pat = '变砖级别';             desc = '库工具讲清了替换风险' },
		@{ file = 'system/bin/xcamctl';        pat = 'xc_cmd_libs';         desc = 'xcamctl 有 libs 子命令' },
		@{ file = 'system/bin/xcam-night';     pat = '单帧硬扛';             desc = '夜景工具含多帧判定方法' },
		@{ file = 'system/bin/xcamctl';        pat = 'xc_cmd_night';        desc = 'xcamctl 有 night 子命令' },
		@{ file = 'profiles/safe-runtime/overrides.list'; pat = '零风险运行时档位'; desc = '零风险档位在包内' },
		@{ file = 'profiles/safe-runtime/overrides.list'; pat = 'prop-if-exists'; desc = '零风险档位只用 prop-if-exists' },
		# 三处断言原本写的是「底档含 perf.mode」「进取档含『相机管线性能档位』」「写明了
		# 『过热会让处理管线降频』」。性能提示后来从 safe-runtime 移到了 perf-camera，
		# 文案也重写过 —— 断言全部失效，报假失败三年没人跑，等于没有这道检查。
		# 现在按「结构」而不是「措辞」断言：性能提示项在进取档里，发热代价提到过即可。
		@{ file = 'profiles/perf-camera/overrides.list';  pat = 'perf\.mode'; desc = '进取档含相机管线性能提示项（perf.mode）' },
		@{ file = 'profiles/perf-camera/overrides.list';  pat = '过热';       desc = '进取档写明了发热代价' },
		@{ file = 'config/xcam.conf';          pat = '(?m)^RISK_LEVEL=safe'; desc = '风险等级默认 safe（硬约束）' },
		@{ file = 'system/bin/xcam_apply.sh';  pat = 'RISK_LEVEL';          desc = '应用引擎强制风险门控' },
		@{ file = 'system/bin/xcamctl';        pat = '风险等级';             desc = 'xcamctl 显示风险等级' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'sm8850';              desc = 'SoC 映射含 sm8850（8 Elite Gen5）' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'sm8950';              desc = 'SoC 映射含 sm8950（8 Elite Gen6）' },
		@{ file = 'system/bin/xcam_common.sh'; pat = 'pudding';             desc = '注册表含小米17系列' },
		# WebUI 时代的后端接口已全部删除：v1.1.1 去掉 identify / detect-hints /
		# matrix / consent；v1.2.0 又去掉 status / profiles / apply / toggle / verify
		# （连同 valid_profile_name / valid_toggle_name / xcamd_available 三个校验函数）。
		# selftest 与 logs 保留 —— logs 抓日志时会调一次 selftest。
		@{ file = 'system/bin/xcamweb';        pat = 'cmd_selftest';        desc = '后端保留设备侧自检（logs 内部调用）' },
		@{ file = 'service.sh';                pat = 'xcam-overlay';        desc = '开机自动生成叠加层（只读分区机型）' },
		@{ file = 'system/bin/xcamctl';        pat = 'xc_iq_capability';    desc = 'xcamctl 报告画质可调性上限' },
		@{ file = 'system/bin/xcamctl';        pat = 'xc_cmd_tuning';       desc = 'xcamctl 有 tuning 子命令（MTK 参数表体检）' },
		# ---- WebUI（v1.4.1）----
		# 页面是 KSU / APatch 内置 WebUI 的入口，必须进包；后端只有 xcamctl webui 一个。
		# 断言按「结构」写，不写死文案：页面变样不算失败，协议没了才算。
		@{ file = 'webroot/index.html';        pat = '@XKV';                desc = 'WebUI 页面认 @XKV 协议' },
		@{ file = 'webroot/index.html';        pat = 'xcamctl webui ';      desc = 'WebUI 页面调 xcamctl webui 后端' },
		@{ file = 'webroot/index.html';        pat = 'ksu\.exec';           desc = 'WebUI 页面探测 KernelSU 执行桥' },
		@{ file = 'webroot/index.html';        pat = 'APatch';              desc = 'WebUI 页面探测 APatch 执行桥' },
		@{ file = 'system/bin/xcamctl';        pat = 'xc_cmd_webui';        desc = 'xcamctl 有 webui 子命令' },
		@{ file = 'system/bin/xcamctl';        pat = 'xc_webui_allowed_key'; desc = 'webui 开关有白名单校验' }
		@{ file = 'system/bin/xcamctl';        pat = 'xc_cmd_lut';          desc = 'xcamctl 有 lut 成片后处理子命令' }
		@{ file = 'system/bin/xcamctl';        pat = 'xc_lut_latest_photo'; desc = 'webui 后端支持 lut 动作' }
		@{ file = 'webroot/index.html';        pat = 'runLut';             desc = 'WebUI 有成片 LUT 处理入口' }
		@{ file = 'assets/leica/leica_m9_64.bin';  pat = '(?s).';           desc = 'M9 LUT 资源在包内' }
		@{ file = 'assets/leica/leica_m3_64.bin';  pat = '(?s).';           desc = 'M3 LUT 资源在包内' }
	)
	foreach ($check in $checks) {
		$entry = $zip.Entries | Where-Object { $_.FullName -eq $check.file } | Select-Object -First 1
		if (-not $entry) { Bad "$($check.file) 缺失，无法检查「$($check.desc)」"; continue }
		$stream = New-Object System.IO.StreamReader($entry.Open())
		$body = $stream.ReadToEnd()
		$stream.Close()
		if ([regex]::IsMatch($body, $check.pat)) { Ok $check.desc }
		else { Bad "$($check.desc)（未在 $($check.file) 中匹配到 $($check.pat)）" }
	}

	# --- 6. 风险提示：默认不得开启 HAL 库替换 ----------------------------
	Write-Host "`n-- 6. 默认安全性" -ForegroundColor White
	$confEntry = $zip.Entries | Where-Object { $_.FullName -eq 'config/xcam.conf' } | Select-Object -First 1
	$stream = New-Object System.IO.StreamReader($confEntry.Open())
	$confText = $stream.ReadToEnd()
	$stream.Close()
	if ([regex]::IsMatch($confText, '(?m)^ENABLE=true')) { Ok "ENABLE 默认 true（v1.0 刷入即生效）" }
	if ([regex]::IsMatch($confText, '(?m)^ENABLE_LIB=false')) { Ok "ENABLE_LIB 默认 false（不替换 HAL 库）" }
	else { Bad "ENABLE_LIB 默认不是 false —— 会让首次开机就有变砖风险" }
	if ([regex]::IsMatch($confText, '(?m)^ENABLE_FUSE=true')) { Ok "熔断默认开启" }
	else { Warn "熔断未默认开启" }

	# --- 汇总 -------------------------------------------------------------
	Write-Host "`n-- 汇总" -ForegroundColor White
	Write-Host "  条目数 : $($zip.Entries.Count)"
	Write-Host "  解压后 : $([math]::Round((($zip.Entries | Measure-Object Length -Sum).Sum)/1KB,1)) KB"
	Write-Host "  压缩包 : $([math]::Round((Get-Item $ZipPath).Length/1KB,1)) KB"
}
finally { $zip.Dispose() }

Write-Host ""
Write-Host "== 结果 ==" -ForegroundColor Cyan
Write-Host "  通过: $script:Pass   失败: $script:Fail"
if ($script:Fail -gt 0) {
	Write-Host "`n包有问题，不要刷。" -ForegroundColor Red
	exit 1
}
Write-Host "`n包结构验证通过。" -ForegroundColor Green
exit 0
