#  test/run-gates.ps1 —— 打包前的全部门禁，并行执行
#
#  为什么单独拎出来
#  门禁从 4 道长到 35 道。本机（4 核 + Git Bash）并发执行，耗时随机器负载变化。
#  串行 1033 秒 —— 并发仍然更快，但四核跑四道重门时 CPU 本来就是满的，
#  所以「提速」主要取决于减少工作量，不是调并发数。
#  这些门之间没有依赖，全是只读检查，各自用 mktemp 建临时目录，
#  所以抽成一个调度器统一跑：不改工作区、不改 dist，跑完才有打包动作。
#
#  用法
#    pwsh -NoProfile -File test/run-gates.ps1              自动并行
#    pwsh -NoProfile -File test/run-gates.ps1 -Sequential  串行（调试用）
#    pwsh -NoProfile -File test/run-gates.ps1 -Throttle 4  限制并发数
[CmdletBinding()]
param(
	[int]$Throttle = 0,
	[switch]$Sequential,
	[switch]$Fast
)

$ErrorActionPreference = 'Continue'
$Root = Split-Path $PSScriptRoot -Parent
$R    = $Root -replace '\\', '/'

# ---------------------------------------------------------------------------
# bash 路径只解析一次
#
# 踩过的坑：本仓库曾有门 A 引用门 B 之后才定义的变量，于是 if (-not $var)
# 永远成立，整道门被静默跳过 —— 比没有门更糟，你以为有检查，其实什么都没有。
# ---------------------------------------------------------------------------
$gateBash = $null
foreach ($cand in @(
	'D:\Git\bin\bash.exe',
	'D:\Git\usr\bin\bash.exe',
	'C:\Program Files\Git\bin\bash.exe',
	'C:\Program Files (x86)\Git\bin\bash.exe',
	"$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
)) {
	if (Test-Path $cand) { $gateBash = $cand; break }
}
if (-not $gateBash) {
	$c = Get-Command bash -ErrorAction SilentlyContinue
	if ($c) { $gateBash = $c.Source }
}

# python：功能验证门要用
$pyExe = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $pyExe -and $env:DSH_PYTHON) { $pyExe = $env:DSH_PYTHON }

# ---------------------------------------------------------------------------
# 门禁清单
#
# 每条写清「为什么必须有」，因为这些都是真实踩出来的，删之前先读一遍。
# 缺文件直接判失败，不允许静默跳过 —— 静默跳过等于没门。
# ---------------------------------------------------------------------------
$gates = @()

function NewGate {
	# 参数名绝不能叫 $Args
	#
	# $Args 是 PowerShell 自动变量（当前作用域的参数集合），做 param 名会被它盖掉，
	# 传进来的命令参数变成空数组。后果是 bash 无参数启动、立即读 EOF、退出码 0 ——
	# 所有门都「通过」、总耗时 9 秒。假通过比没有门更危险：
	# 你以为全检查了，其实一条命令都没执行。
	# 这是本项目第二次踩「检查器自己不生效」，所以在这里留记录。
	param($GateName, $GateExe, $ArgList, $GateWhy, $NeedsBash, $NeedsPy)
	[pscustomobject]@{
		Name    = $GateName
		Exe     = $GateExe
		ArgList = $ArgList
		Why     = $GateWhy
		Missing = $(
			if ($NeedsBash -and -not $gateBash) { 'bash' }
			elseif ($NeedsPy -and -not $pyExe) { 'python' }
			else { '' }
		)
	}
}

# 1 语法守门
#   真实事故：删云控功能时留下 orphan else/fi，xcamweb 语法错误，刷入直接失败。
#   shell 整体解析后才执行，一个语法错误让整个脚本一行都跑不起来。
$gates += NewGate '语法守门' 'pwsh' @('-NoProfile','-File',"$Root\test\syntax-check.ps1") '孤儿 else/fi 导致刷入直接失败' $false $false

# 2 bash 权威语法检查
#   本仓库曾多次自写括号/关键字检查器，至少三次把正确代码报成不配对
#   （双引号里嵌单引号再嵌 $( ) 时）。真 bash 的 sh -n 与设备判据一致。
$gates += NewGate 'bash语法' 'pwsh' @('-NoProfile','-File',"$Root\test\bash-check.ps1") '自写检查器误报过三次' $false $false

# 3 功能验证门
#   sh -n 只查语法。实测踩过的坑全是语法合法但功能坏了：
#   RISK_LEVEL 门控被删（安全机制失效）、xc_sensor_desc 被删两次、
#   xc_dt_model 尾部被拼进别的函数、night_morpho_find 被吞进上层函数。
$gates += NewGate '功能验证' $pyExe @("$Root\test\check-functions.py", $Root) '语法合法但函数被删或被吞' $false $true

# 3.5 mksh 参数模式门
#   Android 的 MIRBSD KSH 会把 ${x%%|*} 的裸 | 当作模式分支，返回空串；
#   语法合法且 bash 能解析，却在真机上让相机版本、条目解析全部静默变空。
$gates += NewGate 'mksh模式' $pyExe @("$Root\test\check-mksh-patterns.py", $Root) '参数展开裸 | 被 mksh 当分支，解析静默变空' $false $true

# 4 解析器回归门
#   xc_camera_list 的解析器同时踩两个坑：认的分节标题在实测设备上不是那个格式，
#   认的字段名实测是 android.lens.info.availableApertures 且值在下一行。
#   两次都是语法合法、不报错、结果全空 —— 光圈焦距栏一直空着。
$gates += NewGate '解析器回归' 'pwsh' @('-NoProfile','-File',"$Root\test\camera-parse.ps1") '解析器静默返回空，光圈焦距栏空白' $false $false

# 5 角色判定通用性门
#   MIX 2S 只是测试机。角色判定（主摄/超广角/长焦 -> camera id）是按摄像头
#   定向修改的地基，必须对单摄到四摄、逻辑 ID 多于物理摄像头等各种形态成立。
$gates += NewGate '角色判定' $gateBash @("$R/test/test-role-map.sh", $R) '把某一台机型写死进角色判定' $true $false

# 6 平台判定门
#   xc_platform 曾把 sdm845 判成 unknown —— 模式只写了 *sm*，
#   而 sdm845 里 s 后面是 d，不存在 sm 子串。整机平台未识别，
#   连带画质可调性、档位选择全部退化。
$gates += NewGate '平台判定' $gateBash @("$R/test/test-platform.sh", $R) 'sdm845 被判成 unknown' $true $false

# 7 全命令审计门
#   只测刚改的路径，漏掉的命令流程只能等真机暴露。
#   本门用假 dumpsys / 假 getprop / 真配置，把每条用户命令跑一遍。
$gates += NewGate '全命令审计' $gateBash @("$R/test/audit-commands.sh", $R) '只测改动路径，其余命令静默失败' $true $false

# 8 摄像头读取回退门
#   真机实测：开机后没开过相机时 dumpsys 报 Number of camera devices: 0，
#   解析结果为空且不报错。而 KernelSU 每次装模块都重启，自检必然撞上这个状态。
$gates += NewGate '读取回退' $gateBash @("$R/test/camera-list-fallback.sh", $R) '相机 provider 未启动时静默返回空' $true $false

# 8.5 Camera2 字段契约门
#   camera 列表的 | 协议被多处以 $1…$11 手动消费，加列时会静默错位。
#   本门锁住字段表的唯一来源、按名取值的空列/旧 8 列兼容，以及 parser/cams 实际读数。
$gates += NewGate '字段契约' $gateBash @("$R/test/camera-contract.sh", $R) '加列后消费者按位置取错值' $true $false

# 9 morpho 字段门
#   夜景报告原来只解析 mergenumber / y_nr_level，漏了 sharpness 与
#   spike_noise_level —— 而这两个正是清晰度和夜景亮噪点的抓手。
#   漏字段的后果是用户以为厂商没这能力，白白放弃优化空间。
$gates += NewGate 'morpho字段' $gateBash @("$R/test/morpho-fields.sh", $R) '解析漏字段，报告静默少两列' $true $false

# 10 逐摄像头定向修改门
#     xcamctl night-tune apply 是最关心的功能之一，但从没端到端验证过。
#     这条链不通，用户看到的是"生效 0 项"这种静默失效，很难查。
$gates += NewGate 'scope链路' $gateBash @("$R/test/scope-morpho.sh", $R) '逐摄像头定向修改静默失效' $true $false

# 11 文档不入包门
#     规则：模块包里不能出现任何 .md。说明文档属项目级，放 project-docs/。
#     靠人工记得会漏 —— 实测漏过一次，11 个 .md 全被打进了包。
$gates += NewGate '文档不入包' 'pwsh' @('-NoProfile','-File',"$Root\test\no-md-in-module.ps1") '11 个 .md 被打进过包' $false $false

# 12 toybox 兼容性门
#     模块跑在 Android 的 toybox 上，不是 GNU coreutils。GNU 的 \s \b \d \w
#     在 toybox 里不报错，被当成字面字符 —— 匹配悄悄失配，功能静默失效。
#     PC 上用 GNU grep 测全通过，只有设备上才暴露。实测抓到 13 处。
$gates += NewGate 'toybox兼容' 'pwsh' @('-NoProfile','-File',"$Root\test\toybox-compat.ps1") 'toybox 把 \s 当字面量，静默失配' $false $false

# 13 验证包结构门
#     验证包里的 shell 代码整体包在 sh -c 的单引号里，里面再出现单引号
#     就会提前结束外层引号，后面的行掉出去被当命令执行 —— 真机报过 END: not found。
#     语法检查查不出来，只有跑到那段才炸。首跑就抓到 2 处。
$gates += NewGate '验证包结构' $gateBash @("$R/test/test-verify-package.sh") 'sh -c 引号被破坏，真机报 END: not found' $true $false

# 14 跨平台输出门
#     反复出的 bug 是同一类：平台相关内容没按平台隔离。已发生的例子：
#     联发科机型上顶着「高通相机 debugfs」标题；高通机型上又出现联发科驱动名。
#     人眼看不出（要两台机器都跑），但机器能查。
$gates += NewGate '跨平台' $gateBash @("$R/test/test-cross-platform.sh") '平台词汇串台，人眼查不出' $true $false

# 15 通用性一致性门
#     模块是通用型的，但 bug 总在某台真机上被发现，改的时候容易就着那台修，
#     结果这台对了那台又不对。本门把辅助表与设备注册表交叉核对。
#     首跑就抓到 7 个主摄型号漏收。
$gates += NewGate '通用性一致性' $gateBash @("$R/test/test-generic-coverage.sh") '就着真机修，别的机型缺数据' $true $false

# 16 新增功能端到端门
#     perf-thermal / perf-thread / mtk-liveview / scan sysfs 是分几轮加的，
#     每轮只测了自己那一小块。边界条件（只读分区、文件缺失、值已到上限、
#     节点不存在）从没一起跑过 —— 这些正是真机上才炸、PC 上测不出的类别。
$gates += NewGate '新增功能' $gateBash @("$R/test/test-new-features.sh") '分轮加的功能，边界条件没一起跑过' $true $false

# 17 输出正确性门
#     之前的门只断言不崩、含某关键词，从不检查内容对不对。于是数据源用错、
#     格式串了这类 bug 全能溜过去。实测漏掉的正是：xcam-night 硬件规格
#     走 sensor 型号驱动导致联发科只剩主摄一行、多值字段被 tr -d ' ' 粘连。
$gates += NewGate '输出正确性' $gateBash @("$R/test/output-correctness.sh", $R) '只查崩溃不查内容，数据源用错也过' $true $false

# 18 传感器手工表门
#     手工指定 sensor 型号是给「平台不暴露型号」的机型补数据的。
#     写错一行等于给用户报错的硬件 —— 比不显示更糟，而且一旦写错没人会发现。
#     它的入口有三条（配置文件 / xcamctl sensor / 硬件规格显示），手测必漏。
$gates += NewGate 'sensor手工表' $gateBash @("$R/test/test-sensor-manual.sh") '手工 sensor 表写错，给用户报假型号' $true $false

# 19 子命令冒烟门
#     27 个子命令里，转发类（fw/libs/scan/overlay/night）与破坏性类
#     （rollback/disable）从来没被自动测过 —— 手工点到的次数太少，
#     改别处时碰坏了没人发现。回滚更是整个模块最该保证的一条：
#     用户敢用就是因为「改坏了能退」。这道门第一次跑就抓出了
#     xc_err/xc_warn 在非终端环境被吞掉的真 bug。
$gates += NewGate '子命令冒烟' $gateBash @("$R/test/test-subcommands.sh") '子命令被改坏、回滚失效、报错看不见' $true $false

# 20 逻辑自检门
#     这脚本原本是开发期自查工具，一直没进门禁 —— 结果它自己烂了很久没人知道：
#     实测 13 项失败，其中 9 项是 SoC 映射表的验证逻辑写错（值和模式在同一行，
#     取值那段永远取空），另外几项是测试自己建目录/设风险等级漏了。
#     断言写错比没断言更糟：它天天报假失败，真问题就被淹了。
$gates += NewGate '逻辑自检' $gateBash @("$R/test/run-tests.sh") '配置解析、XML补丁、继承、SoC映射表的纯逻辑回归' $true $false

# 20.5 应用结果与诊断详情门
#     旧引擎把同值重写、门控跳过和缺键混成「生效」；status 只有冲突数量，无法定位。
#     这道门锁住六类真实计数、继承/增强档落盘、status/diag 的候选对象与原因展示。
$gates += NewGate '应用结果' $gateBash @("$R/test/test-apply-truth.sh") '应用结果虚报改值、增强档无记录或冲突只剩一个数量' $true $false
$gates += NewGate '预检明细' $gateBash @("$R/test/test-plan-detail.sh") '只读预检偷偷写入、与实际应用漂移，或逐条明细/脱敏导出不可信' $true $false

# 21 机型显示门
#     真机上 ro.product.model 是 22041216C、M098FE 这种内部编号，用户认不出。
#     该显示 ro.product.marketname，这个坑修过不止一次：xcamctl status 修好了，
#     action.sh / customize.sh / xcam-night / dump / gcam 段各自还写着旧的拼接，
#     同一台机器在不同界面显示出两种名字。这道门挨个界面核对。
$gates += NewGate '机型显示' $gateBash @("$R/test/test-model-display.sh") '同一台机器在不同界面显示两种机型名' $true $false

# 21.5 证据等级门
#     新增档位忘了登记、等级拼错、查不到时不兜底退回 unverified ——
#     这三种错都不会让模块崩，只会让输出把「实测」和「在试」显示成一个样子，
#     也就是这道门存在的全部理由。
$gates += NewGate '证据等级' $gateBash @("$R/test/evidence-tier.sh") '档位与证据表脱节、等级拼错、查不到不兜底' $true $false

# 21.6 更新链路门
#     update.json 与 module.prop 不同步、zipUrl 写错 tag/文件名，模块照跑但
#     「检查更新」永远看不到新版或下载 404 —— 全是静默失效，必须用门盯住。
$gates += NewGate '更新链路' 'pwsh' @('-NoProfile','-File',"$Root\test\check-update-json.ps1") 'update.json 与 module.prop 不同步，管理器永远看不到新版' $false $false
$gates += NewGate 'WebUI' $gateBash @("$R/test/test-webui.sh") 'WebUI 页面不在包内、协议被撑破、白名单失效' $true $false
# 26. 增量快照、硬件缓存与开关去抖不能以返回旧值为代价；后台 apply 必须串行并合并到最新档位。
$gates += NewGate 'WebUI性能' $gateBash @("$R/test/test-webui-perf.sh") '快照指纹漏项、脏缓存未自愈或 apply 并发覆盖' $true $false
# 26.5 可选增强档是叠加层：要实际写入条目，但不能改写用户主档；开关关闭后不能继续被无参 apply 应用。
$gates += NewGate '增强档状态' $gateBash @("$R/test/test-enhancement-state.sh") '增强档条目未生效，或内部档名覆盖主档导致关闭后仍应用' $true $false

# 27.5 属性持久化：关开关撤销、推荐绑定、回滚后不复活。
#     只测「写进去了」不测「关掉后撤没撤」的旧门禁，放过了回滚后旧 true 开机复活。
$gates += NewGate '属性持久化' $gateBash @("$R/test/test-property-lifecycle.sh", $R) '关开关或回滚后旧选择仍留在配置里，重启复活' $true $false
# 27. 捐赠入口不能丢原图、写错文案或把焦点困死在弹层；无头 Edge 实际加载正式页面脚本并模拟执行桥。
$gates += NewGate 'WebUI捐赠' $pyExe @("$Root\test\webui-donate-check.py") '捐赠弹层原图顺序、主题适配、焦点锁或关闭返还回归' $false $true
# 27.1 打磨四件套：操作记录、开关搜索、诊断摘要复制、检查更新。无头 Edge 加载正式页面，mock 桥必须在页面初始化发 state 前装好。
$gates += NewGate 'WebUI打磨' $pyExe @("$Root\test\webui-polish-check.py") '操作记录/开关搜索/诊断摘要复制/检查更新回归' $false $true
$gates += NewGate 'WebUI预检明细' $pyExe @("$Root\test\webui-plan-detail-check.py") '档位预检卡与最近应用卡片/导出状态回归' $false $true

# 28. 离线采集分析器：日志方言、动态 HAL、时间证据配对与两套真机回归。
#     只测能跑不测数字，会把旧报告里按开始时刻硬编码的 0,5 错配再放回来。
$gates += NewGate '采集分析' $pyExe @('-X','utf8','-m','unittest','discover','-s',"$Root\test",'-p','test_capture_analyzer.py') '拍照采集分析漏字段、方言回归或 HAL 相机错配' $false $true

# 24/25 LUT 成片后处理：脚本集成 + 同一份 C 源码的原生像素对照。
#     只测壳不测算法会漏掉 LUT 通道/轴序写反；只测算法不测转发会漏掉
#     显式输入缺 --in、WebUI @XOK/@XERR、跳过派生图等真实入口问题。
$gates += NewGate 'LUT集成' $gateBash @("$R/test/test-lut.sh") 'lut 转发参数丢失、最新照片选错、WebUI 调色协议断链' $true $false
$gates += NewGate 'LUT原生' 'pwsh' @('-NoProfile','-File',"$Root\test\lut-native-gate.ps1") 'LUT 三线性参考不一致、误覆盖原图、元数据/失败路径回归' $false $true
$gates += NewGate '自动水印' $gateBash @("$R/test/test-autowm.sh") 'ENABLE_LEICA_THEME 联动失效、旧照重复生成水印、派生图自激' $true $false

# 29.5 xaga 真机整包夹具：v1.8.7/v1.8.8 的 cams / 夜景 keys 真机金样，
#     Camera2 不可读的权限诊断，5 颗摄像头的去重与角色，以及主机批量读微基准。
#     只在主机模拟环境跑，不碰真机；避免每次改动都要上真机反复验收。
$gates += NewGate 'xaga真机夹具' $gateBash @("$R/test/xaga-real.sh", $R) '真机金样漂移、Camera2 诊断退化、误并微距或超广角、批量读退化' $true $false

# 29.6 属性测试门（PRD-bug-property-tests-20261227）：把修过的每个 bug 变成一条性质断言。
#     每条性质固定种子生成大量脏输入（空白/分隔符/占位值/截断/混写），
#     失败打印 PROP-FAIL <BUG-ID> seed=<n> input=<最小反例>；账本 project-docs/BUG-PROPERTY-LEDGER.md。
$gates += NewGate '属性测试' $gateBash @("$R/test/property/run-property.sh", $R) '修过的 bug 只锁了一种手写输入，换条脏输入再犯' $true $false

# 29 全盘排查门
#     12 类检查：语法 / toybox 兼容 / 死函数 / 未定义函数 / 配置键 /
#     指令字段数 / 文件引用 / 版本号 / AI 痕迹 / 包内容 / 关键修复回归 / 危险写法。
$gates += NewGate '全盘排查' 'pwsh' @('-NoProfile','-File',"$Root\test\full-audit.ps1") '兜底：前面各道门之外的一切' $false $false

# ---------------------------------------------------------------------------
# 快速模式
#
# 完整 35 道门耗时随机器负载变化（4 核 + Git Bash，进程启动 90ms 一次）。
# 改一个字符等五分钟不现实。快速模式只留六道覆盖面最广、互相不重叠的门：
# 语法能不能过、函数有没有被删、解析器对不对、角色判定还通不通、纯逻辑自检、全盘兜底。
#
# 拿它当日常反馈，出包一律走完整模式 —— build.ps1 不接受 -Fast。
# ---------------------------------------------------------------------------
if ($Fast) {
	$fastKeep = @('语法守门','功能验证','解析器回归','角色判定','逻辑自检','全盘排查')
	$gates = $gates | Where-Object { $fastKeep -contains $_.Name }
}

#  执行

# 缺依赖或缺脚本先拦下来，不要跑到一半才发现
$fatal = @()
foreach ($g in $gates) {
	if ($g.Missing) { $fatal += "$($g.Name)：找不到 $($g.Missing)" }
}
$missingScripts = @()
$checkPaths = @{
	'语法守门'  = "$Root\test\syntax-check.ps1"
	'bash语法'  = "$Root\test\bash-check.ps1"
	'功能验证'  = "$Root\test\check-functions.py"
	'mksh模式'  = "$Root\test\check-mksh-patterns.py"
	'解析器回归' = "$Root\test\camera-parse.ps1"
	'角色判定'  = "$Root\test\test-role-map.sh"
	'平台判定'  = "$Root\test\test-platform.sh"
	'全命令审计' = "$Root\test\audit-commands.sh"
	'读取回退'  = "$Root\test\camera-list-fallback.sh"
	'字段契约'  = "$Root\test\camera-contract.sh"
	'morpho字段' = "$Root\test\morpho-fields.sh"
	'scope链路' = "$Root\test\scope-morpho.sh"
	'文档不入包' = "$Root\test\no-md-in-module.ps1"
	'toybox兼容' = "$Root\test\toybox-compat.ps1"
	'验证包结构' = "$Root\test\test-verify-package.sh"
	'跨平台'    = "$Root\test\test-cross-platform.sh"
	'通用性一致性' = "$Root\test\test-generic-coverage.sh"
	'新增功能'  = "$Root\test\test-new-features.sh"
	'逻辑自检'  = "$Root\test\run-tests.sh"
	'应用结果'  = "$Root\test\test-apply-truth.sh"
	'输出正确性' = "$Root\test\output-correctness.sh"
	'sensor手工表' = "$Root\test\test-sensor-manual.sh"
	'子命令冒烟' = "$Root\test\test-subcommands.sh"
	'机型显示'  = "$Root\test\test-model-display.sh"
	'更新链路'  = "$Root\test\check-update-json.ps1"
	'WebUI'     = "$Root\test\test-webui.sh"
	'WebUI性能' = "$Root\test\test-webui-perf.sh"
	'增强档状态' = "$Root\test\test-enhancement-state.sh"
	'属性持久化' = "$Root\test\test-property-lifecycle.sh"
	'WebUI捐赠' = "$Root\test\webui-donate-check.py"
	'WebUI打磨' = "$Root\test\webui-polish-check.py"
	'采集分析' = "$Root\test\test_capture_analyzer.py"
	'LUT集成'   = "$Root\test\test-lut.sh"
	'LUT原生'   = "$Root\test\lut-native-gate.ps1"
'自动水印'   = "$Root\test\test-autowm.sh"
	'xaga真机夹具' = "$Root\test\xaga-real.sh"
	'全盘排查'  = "$Root\test\full-audit.ps1"
}
foreach ($k in $checkPaths.Keys) {
	if (-not (Test-Path $checkPaths[$k])) { $missingScripts += "$k（$($checkPaths[$k])）" }
}
if ($missingScripts) {
	Write-Host "门禁脚本缺失，已中止：" -ForegroundColor Red
	$missingScripts | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
	exit 1
}
if ($fatal) {
	Write-Host "门禁依赖缺失，已中止：" -ForegroundColor Red
	$fatal | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
	exit 1
}

$cpus = [Environment]::ProcessorCount
$limit = if ($Throttle -gt 0) { $Throttle } else { [Math]::Min($cpus, 8) }
if ($Sequential) { $limit = 1 }

# PowerShell 5.1 没有 ForEach-Object -Parallel
$canParallel = $PSVersionTable.PSVersion.Major -ge 7 -and $limit -gt 1

Write-Host ""
Write-Host "== 门禁 ==" -ForegroundColor Cyan
if ($canParallel) {
	Write-Host "  $($gates.Count) 道门，并发 $limit（CPU $cpus 核）" -ForegroundColor DarkGray
} else {
	Write-Host "  $($gates.Count) 道门，串行" -ForegroundColor DarkGray
}
Write-Host ""

$swAll = [System.Diagnostics.Stopwatch]::StartNew()
$results = @()

if ($canParallel) {
	$results = $gates | ForEach-Object -Parallel {
		$g = $_
		$sw = [System.Diagnostics.Stopwatch]::StartNew()
		$exit = 0
		$text = ''
		try {
			$exe = $g.Exe
			$argl = @($g.ArgList)
			# 必须用 splatting（@argl）。写成 @($g.ArgList) 是把数组当表达式求值，
			# 参数不会展开，外部程序收不到任何实参。
			$text = (& $exe @argl 2>&1 | Out-String)
			$exit = $LASTEXITCODE
		} catch {
			$text = "门禁执行异常: $($_.Exception.Message)"
			$exit = 99
		}
		$sw.Stop()
		[pscustomobject]@{
			Name = $g.Name
			Why  = $g.Why
			Ok   = ($exit -eq 0)
			Ms   = $sw.ElapsedMilliseconds
			Out  = $text
		}
	} -ThrottleLimit $limit
} else {
	foreach ($g in $gates) {
		$sw = [System.Diagnostics.Stopwatch]::StartNew()
		$exit = 0
		$text = ''
		try {
			$exe = $g.Exe
			$argl = @($g.ArgList)
			# 必须用 splatting（@argl）。写成 @($g.ArgList) 是把数组当表达式求值，
			# 参数不会展开，外部程序收不到任何实参。
			$text = (& $exe @argl 2>&1 | Out-String)
			$exit = $LASTEXITCODE
		} catch {
			$text = "门禁执行异常: $($_.Exception.Message)"
			$exit = 99
		}
		$sw.Stop()
		$results += [pscustomobject]@{
			Name = $g.Name
			Why  = $g.Why
			Ok   = ($exit -eq 0)
			Ms   = $sw.ElapsedMilliseconds
			Out  = $text
		}
	}
}
$swAll.Stop()

# ---------------------------------------------------------------------------
# 结果：按清单顺序打印，失败的门把完整输出贴出来
#
# 为什么失败要贴全文：这些门禁的输出本身就是诊断信息（哪一条断言错、
# 期望什么、实际什么）。只报"某门失败"等于让下一个人重新跑一遍。
# ---------------------------------------------------------------------------
$failed = @()
foreach ($g in $gates) {
	$r = $results | Where-Object { $_.Name -eq $g.Name } | Select-Object -First 1
	if (-not $r) {
		Write-Host ("  [??] {0} —— 没有跑到" -f $g.Name) -ForegroundColor Red
		$failed += $g.Name
		continue
	}
	if ($r.Ok) {
		$n = ([regex]::Match($r.Out, '通过:\s*(\d+)\s+失败:\s*(\d+)'))
		$cnt = if ($n.Success) { "  ($($n.Groups[1].Value) 项)" } else { '' }
		Write-Host ("  [ok] {0,-12} {1,6} ms{2}" -f $r.Name, $r.Ms, $cnt) -ForegroundColor DarkGray
	} else {
		Write-Host ("  [FAIL] {0,-12} {1,6} ms   {2}" -f $r.Name, $r.Ms, $g.Why) -ForegroundColor Red
		$failed += $g.Name
	}
}

Write-Host ""
Write-Host ("  总耗时 {0:N1} 秒（串行基准约 640 秒）" -f $swAll.Elapsed.TotalSeconds) -ForegroundColor DarkGray

if ($failed.Count -gt 0) {
	Write-Host ""
	foreach ($name in $failed) {
		$r = $results | Where-Object { $_.Name -eq $name } | Select-Object -First 1
		Write-Host "---- $name 未通过 ----" -ForegroundColor Red
		if ($r) { Write-Host $r.Out }
	}
	Write-Host ""
	Write-Host "有 $($failed.Count) 道门未通过（$($failed -join ' / ')），已中止打包。" -ForegroundColor Red
	exit 1
}

Write-Host ""
Write-Host "  全部通过。" -ForegroundColor Green
exit 0
