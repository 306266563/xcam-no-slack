# 支持机型清单

> 模块 v1.2.2 ｜ 作者 SakuraTears

档位按相机链世代划分，不按市场型号。tuning 参数随 SoC 世代整体换代：同世代机型的可用键高度相似，跨世代经常完全不通用。因此查到芯片就等于查到档位。

## 一、按芯片查

| 芯片 | 平台串 | 档位 | 收录机型 | 收益预期 |
|---|---|---|---|---|
| 骁龙8 至尊版 Gen 6 | `sm8950`（含 Pro） | `soc-qcom-8elite-gen6` | 机型代号暂无可靠来源 | 未验证 |
| 骁龙8 至尊版 Gen 5 | `sm8850` / `canoe` / `kaanapali` | `soc-qcom-8elite-gen5` | Xiaomi 17 / 17 Pro / 17 Pro Max | 未验证 |
| 骁龙8 至尊版 | `sm8750` | `soc-qcom-8elite` | Xiaomi 15 / 15 Pro、Redmi K80 Pro | 小 |
| 骁龙8 Gen 3 | `sm8650` | `soc-qcom-8gen3` | Xiaomi 14 / 14 Pro、Redmi K70 / K70 Pro | 小 |
| 骁龙8 Gen 2 | `sm8550` | `soc-qcom-8gen2` | Xiaomi 13 / 13 Pro、Redmi K60 Pro | 递减 |
| 骁龙8 Gen 1 + 骁龙8+ Gen 1 | `sm8450` / `sm8475` | `soc-qcom-8gen1` | Xiaomi 12 / 12 Pro / 12X、12S / 12S Pro / 12S Ultra、K50 Gaming、K50 Ultra / K50 至尊版、Civi 2 | 中（8+ Gen1 更好） |
| 骁龙888 | `sm8350` | `soc-qcom-888` | Mi 11 / 11 Ultra、K40 Pro、Mi 11 Lite | 中 |
| 骁龙865 + 骁龙870 | `sm8250` | `soc-qcom-870` | K40 / POCO F3、Mi 10 / 10 Pro、Mi 10S、K30 Pro / POCO F2 Pro | 最大 |
| 骁龙855 | `sm8150` | `soc-qcom-855` | Mi 9 / 9 SE、K20 / K20 Pro、MIX 3 5G | 中 |
| 骁龙845 | `sdm845` | `soc-qcom-845` | MIX 2S、Mi 8 / 8 SE、MIX 3、POCO F1 | 中（键较少） |
| 天玑9300 | `mt6989` | `soc-mtk-d9300` | Redmi K70 至尊版、Xiaomi 14T Pro | 改不了 |
| 天玑9200 | `mt6985` | `soc-mtk-d9200` | Xiaomi 13T Pro、Redmi K60 至尊版 | 改不了 |
| 天玑9000 / 9000+ | `mt6983` | `soc-mtk-d9000` | Xiaomi 12 Pro 天玑版、Redmi K50 Pro | 改不了 |
| 天玑8000 / 8100 / 8200 | `mt6895` / `mt6893` / `mt6877` | `soc-mtk-d8xxx` | Note 11T Pro / K50i | 改不了 |
| 天玑 6000 / 7000 系 | `mt6789` / `mt6833` | `soc-mtk-d6xxx` | 中低端机型 | 改不了 |

865 与 870 的 `ro.board.platform` 都是 `sm8250`，无法从平台串区分，因此同属一档。分档粒度与「哪些键真的存在」对齐。

查平台串：

```sh
getprop ro.board.platform
```

## 二、按机型查

每次发布回归验证的机型：

| 代号 | 机型 | 芯片 | 主摄 | 专属档 |
|---|---|---|---|---|
| `alioth` / `aliothin` | Redmi K40 / POCO F3 | 骁龙870 | IMX582 | `device-alioth` |
| `polaris` | Xiaomi MIX 2S | 骁龙845 | IMX363 | `device-polaris` |
| `xaga` / `xagapro` | Redmi Note 11T Pro / K50i | 天玑8100 | S5KHM6 | `device-xaga` |
| `dada` | Xiaomi 15 | 骁龙8至尊版 | OV50H | `device-dada` |
| `songyuan` | REDMI K100 Pro Max | 骁龙8至尊版Gen5 | 代号 0x9B | `device-songyuan` |

`dada` 与 `haotian` 两台都有真机采集的配置原文（`/odm/etc/camera/camxoverridesettings.txt`，
287 / 293 个键），日志类键取值一致，所以 17 个 CamX 日志键放在 `soc-qcom-8elite` 世代档，
两台共用一份。详见 `KEYS.md` 第五章。

其余收录机型走对应世代档，功能相同，只少了机型专属条目：

| 世代 | 收录代号 |
|---|---|
| 骁龙845 | `dipper`(Mi 8)、`sirius`(Mi 8 SE)、`perseus`(MIX 3)、`beryllium`(POCO F1) |
| 骁龙855 | `cepheus`(Mi 9)、`grus`(Mi 9 SE)、`raphael`(K20 Pro)、`andromeda`(MIX 3 5G)、`davinci`(K20) |
| 骁龙865 + 870 | `alioth`/`aliothin`(K40 / POCO F3)、`thyme`(Mi 10S)、`umi`/`cmi`(Mi 10 / 10 Pro)、`lmi`/`lmipro`(K30 Pro / POCO F2 Pro) |
| 骁龙888 | `star`(Mi 11)、`mars`(11 Ultra)、`haydn`(K40 Pro)、`renoir`(11 Lite) |
| 骁龙8Gen1 + 8+Gen1 | `cupid`(12)、`zeus`(12 Pro)、`psyche`(12X)、`ingres`(K50 Gaming)、`mayfly`(12S)、`diting`(12S Pro)、`unicorn`(12S Ultra)、`yuechu`(K50 Ultra / K50 至尊版)、`ziyi`(Civi 2) |
| 骁龙8Gen2 | `fuxi`(13)、`nuwa`(13 Pro)、`ishtar`(13 Lite)、`socrates`(K60 Pro) |
| 骁龙8Gen3 | `houji`(14)、`shennong`(14 Pro)、`manet`(K70 Pro)、`vermeer`(K70) |
| 天玑9200 系 | `corot`(K60 Ultra) |
| 骁龙8至尊版 | `dada`(15)、`haotian`(15 Pro)、`miro`(K80 Pro) |
| 骁龙8至尊版Gen5 | `pudding`(17)、`pandora`(17 Pro)、`popsicle`(17 Pro Max)、`songyuan`(K100 Pro Max) |
| 天玑9000 系 | `thor`(12 Pro 天玑版) |
| 天玑8000/8100/8200 | `xaga`/`xagapro`(Note 11T Pro / K50i) |

查机型代号：

```sh
getprop ro.product.device
```

不在清单里也能用：模块按平台串匹配世代档，功能完整，只少了机型专属参数。

## 三、收益预期的含义

这一列衡量的是调参价值，不是模块支持与否。

| 标记 | 含义 | 用法 |
|---|---|---|
| 最大 | CamX 机制完整，性能余量足 | 值得逐项验证 |
| 中 | 能改，但有取舍 | 按档位逐条验证，不要一次全开 |
| 小 | 厂商默认策略已很激进 | 改差比改好容易，只开零风险项，重点放在留证 |
| 未验证 | 刚发布或未发布 | 平台识别正确，参数未经验证，先用 `scan keys` 确认键名 |
| 改不了 | 联发科，tuning 参数表闭源 | 见下一节 |

## 四、联发科机型的限制

天玑机型的 tuning 参数表由 MTK 闭源控制，改不了。属性层虽然有同名键（见 4.1 实测），文件层没有 CamX 的文本调参入口。

| | 高通 CamX | 联发科 mtkcam |
|---|---|---|
| 文本调参文件 | `camxoverridesettings.txt` 有 | 没有 |
| 运行时属性 | `persist.vendor.camera.*` | 同名同前缀，见 4.1 |
| 决定画质的参数 | tuning 参数表 | dwp 二进制，只能用 MTK 私有工具解 |

降噪强度、影调映射、多帧合成这些参数改不了，原因是 MTK 没有开放接口。本模块在 MTK 机型上的价值是诊断留证与相机版本监控；「降低 HAL 日志开销」这条在 MTK 上还没有验证过。

可能改善出片的做法（模块无法代劳）：

1. 用厂商相机 App。第三方相机拿不到厂商的降噪与色彩链。
2. 专业模式手动压 ISO 并延长快门。这是物理上唯一有效的降噪手段。
3. 九合一机型不要开全像素模式。单像素进光量降到 1/9，暗光噪点反而变差。
4. `xcamctl gcam` 查看 Camera2 / RAW 能力，判断 GCam 是否值得试。

### 4.1 实测：Redmi K60 至尊版（corot，天玑 9200+，MT6985）

材料：2026-10-27 采集的整机 dump，20,289 行，原厂未解锁系统。判据是
`ro.boot.product.hardware.sku=corot`、`ro.board.platform=mt6985`、
`persist.sys.miui.camera.version=mtk`，传感器为 imx800 主摄、imx355 超广、
imx596 前摄、gc02m1 微距。

属性层与 polaris（高通 sdm845）对照，相机相关属性 polaris 47 条、corot 89 条：

| 类别 | 内容 |
|---|---|
| 两边都有 | `persist.vendor.camera.logInfoMask`、`logPerfInfoMask`、`logVerboseMask`、`imageDumpMask`、`autoImageDump`、`reprocessDump`、`offlineImageDumpOnly`、`enableFPSLog`、`performance.mode`、`perf.mode`、`disablePDAF`、`af.depthfocus`、`overrideEnableMFNR` |
| corot 独有 | `persist.vendor.camera3.pipeline.bufnum.{base,min.high_ram,min.low_ram}.*`、`oisAlgoParam` / `oisSensitivity` / `oisHvXyMatch`、`facetracker.*`、`mi.oiscal.state`、`mi.dualcal.state`、`madridMode`、`sensor.probe`、`st_repair.debug.log` |
| corot 没有 | `persist.vendor.camera.operationMask`、`gesture.emoji.support` / `.active`、`ro.leica.camera`、`vendor.camera.support.mivi`；模块信息键改名为 `persist.vendor.camera.mi.module.info` |

这批 CamX 日志与转储键在 MTK 机上照样存在，说明它们是小米相机 HAL 统一挂的属性，
与 SoC 无关。此前用 K100 Pro Max（sm8850）做差集得出「新平台全部消失」，那是取样偏差：
getprop 只反映本机设置过的属性。

文件层：`/vendor/etc/camera/` 实列没有 `camxoverridesettings.txt`，只有
`arcsoft_dynamicEV_config.ini`、`dualcam_*_params_*.json`、`monocam_bokeh_params.json`、
`libarcsoft_*.bin`、`ldc/*.bin`、`xiaomi/MiCamCPUControl.xml` 与 `VideoNight4K/` 目录。

对模块的直接后果：所有 `file|` 档位在 MTK 机型上等于空转（目标文件不存在，脚本按设计
静默跳过，不报错也不生效）；`prop-if-exists|` 按键是否存在决定是否生效。

局限：采集时该机 bootloader 仍锁着（`ro.boot.flash.locked=1`、`vbmeta` 为 `locked`），
没有装过本模块，所以只证明这些键存在，没验证设置之后有没有效果。

## 五、刷入即生效

v1.0 起不需要界面操作：

1. 刷入时检测环境，用音量键确认（音量上安装，音量下或超时取消）
2. 安装脚本自动选定档位，写入 `run/state`
3. 重启后 `service.sh` 自动应用，并比对相机版本是否变化

改档位或停用：

```sh
xcamctl profiles              # 列出档位
xcamctl apply device-alioth   # 换档位（alioth 换成自己的代号）
xcamctl disable               # 停用并回滚
xcamctl status                # 当前状态
```

## 六、免责

修改相机 HAL 行为属于改写系统组件，可能出现相机闪退、取景黑屏、拍照偏色、录像掉帧、系统更新后失效。

模块内置精确回滚与自动熔断，但任何自动机制都不能替代一份可用的备份。出问题先跑 `sh diagnose.sh`，再 `xcamctl rollback`。

## 七、零风险方案（全机型通用，默认配置）

要求不冒变砖风险、所有机型可用、稳定提升成像，使用这一节，它也是模块的默认配置。

### 7.1 为什么零风险

模块的全部动作只有三层，风险差异是数量级的：

| 层 | 动作 | 写磁盘 | 变砖风险 | 提升画质 |
|---|---|---|---|---|
| ① 运行时属性 | `resetprop` 改内存属性 | 不写 | 零 | 少部分有 |
| ② 配置文件 | 改 `/vendor/etc/camera/` | 写（有备份） | 低 | 部分有 |
| ③ 替换 HAL 库 | 换 `.so` 文件 | 写 | 高（变砖级） | 反而更差 |

零风险方案只用第 ① 层。属性在内存中，断电即消失，不存在变砖路径。

### 7.2 具体动作

| 动作 | 收益 | 作用范围 |
|---|---|---|
| 关闭 HAL verbose 日志、性能统计、FPS 日志 | 省 CPU 与 IO。连拍与夜景多帧合成时不易掉帧，多帧掉一帧会同时损失噪点与细节 | 全平台 |
| 打开多帧降噪（MFNR） | 幂等：厂商已开则无变化；被省电策略关掉时打开即恢复多帧，夜景噪点实质减少 | 高通全系 |
| 固定 PDAF / 深度对焦状态 | 防止被其它魔改包改坏 | 全平台 |
| 清掉残留调试 dump | 防止持续往 `/data` 写 RAW 大文件拖慢 IO，影响连拍 | 全平台 |

全部使用 `prop-if-exists`：本机没有该属性时自动跳过，不产生副作用。

### 7.3 能力上限

属性层改善的是管线状态，不是成像算法：

| 诉求 | 能否做到 |
|---|---|
| 减少噪点 | 部分。靠恢复多帧合成与减少掉帧 |
| 改善泛白 | 做不到。影调映射在独立参数表里，属性层碰不到 |
| 提升进光量 | 做不到。传感器尺寸与光圈是硬件固定 |
| 夜景拍摄能力 | 部分。靠多帧合成，延长快门只能靠专业模式手动做 |
| 老机器拍出新机器的效果 | 物理上不存在这种可能 |

改善泛白或调整影调必须碰第 ② 层。那一层走叠加挂载，不碰原分区，风险仍然很低，但不再是无条件安全，因为它会改变厂商的成像策略。

### 7.4 用法

刷入后即为这套配置。重启后在任意 root 终端直接敲命令名，`system/etc/profile.d/xcam.sh` 已把命令加入 PATH，不需要 cd 或全路径。

```sh
xcamctl status                     # 显示「风险等级 : safe」
xcamctl set RISK_LEVEL file        # 允许改配置文件
xcamctl apply soc-qcom-870         # 使用世代档（需上面的 file 级）
xcamctl rollback                   # 撤销全部改动
xcamctl disable                    # 停用，属性立即恢复，不用重启
```

不开终端也能看状态：支持管理器的模块列表提供操作按钮时，可运行 `action.sh` 并直接显示状态与诊断输出。Magisk、KernelSU、APatch 的操作按钮行为取决于管理器版本；这不等同于 WebUI JavaScript Bridge。KernelSU 与 APatch 的 WebUI 具备对应的 Root Shell 接口，Magisk 当前通过操作按钮或 root 终端管理模块。

### 7.5 风险等级是硬约束

`RISK_LEVEL` 由应用引擎强制执行：

| 等级 | 行为 |
|---|---|
| `safe` | `file\|` / `add\|` / `copy\|` 条目直接跳过，不写系统分区 |
| `file` | 允许改配置文件（改前备份、原子替换、改后自检） |
| `lib` | 允许替换 HAL 库。变砖级风险，且换库不会提升画质，tuning 参数不在 `.so` 里 |

### 7.6 成像提升的其它途径

对多数用户，最有效的提升来自使用方式而不是参数：

| 做法 | 效果 |
|---|---|
| 用厂商相机的夜景模式 | 最明显。第三方相机拿不到厂商的多帧合成链 |
| 专业模式：ISO 400~800，快门 1/4s~2s，三脚架或 2 秒定时 | 夜景纯净度的主要抓手 |
| 九合一机型不要开高像素模式 | 全像素让单像素进光量降到 1/9，暗光明显变差 |
| 擦净镜头，摘掉镜头膜 | 雾化与眩光在夜景最明显，零成本 |
| 手稳或用两秒定时 | 减少抖动，快门可以更慢，进光更多 |

这几条加起来的效果通常超过任何参数调整。模块的作用是不让厂商的保守策略拖后腿。

## 八、算法运行条件：三项技术

算法层碰不到算法本身，能碰的是算法的运行条件，分三项。

### 8.1 降低 HAL 自身开销

相机 HAL 运行时会写 verbose 日志、性能统计、FPS 日志，占用 CPU 与 IO，与成像质量无关。关掉后省下的算力让给合成管线。

| 属性 | 作用 |
|---|---|
| `persist.vendor.camera.logVerboseMask` = `0x0` | 关 verbose 日志 |
| `persist.vendor.camera.logPerfInfoMask` = `0x0` | 关性能统计 |
| `persist.vendor.camera.logInfoMask` = `0x0` | 关信息级日志 |
| `persist.vendor.camera.enableFPSLog` = `FALSE` | 关帧率日志 |

多帧合成是连拍 N 张再对齐合成。IO 与 CPU 被日志占用时连拍容易掉帧，少合成一帧意味着噪点多一档、细节少一截。老机型（845/855 那代 CPU 余量小）收益最明显。

### 8.2 打开多帧降噪

| 属性 | 作用 |
|---|---|
| `persist.vendor.camera.overrideEnableMFNR` = `1` | 打开多帧降噪 |

厂商为省电和提高快门响应，常把多帧帧数压到 1 或关掉夜景合成，夜景变成单帧硬扛，噪点多、暗部死黑。

这条是幂等的：厂商默认已开则写入无变化，被砍过则打开即恢复多帧。联发科机型上该键不存在，会自动跳过。

### 8.3 提高相机管线性能档位

| 属性 | 说明 |
|---|---|
| `persist.vendor.camera.perf.mode` = `1` | 相机性能档位提示 |
| `persist.vendor.camera.performance.mode` = `1` | 同上，不同机型命名不同 |
| `persist.vendor.camera.highperf` = `1` | 同上 |
| `vendor.camera.perf.level` = `2` | 同上 |

物理链条：

```
帧率不稳  →  多帧之间位移变大  →  对齐失败  →  合成分辨率下降（糊）
掉帧      →  实际参与合成的帧数少于预设  →  降噪打折（噪点多）
算力不足  →  算法被动降级（多帧退化为单帧）
```

管线稳定程度直接决定合成质量。

代价：该档位默认不启用，因为需要权衡。

| 情况 | 建议 |
|---|---|
| 性能余量足（骁龙 870 / 8 系） | 收益小、发热也小，可开 |
| 本来就热（如骁龙 888） | 可能得不偿失，过热会让处理管线降频 |
| 算力紧张（如 845） | 收益最明显，但也最容易热 |

```sh
xcamctl apply perf-camera     # 启用性能档
xcamctl apply safe-runtime    # 换回零风险底档
xcamctl rollback              # 全部撤销
```

### 8.4 能触碰的范围

| 层次 | 能否触碰 | 本模块 |
|---|---|---|
| 光学（光圈/传感器/单像素） | 硬件固定 | 不碰 |
| 工厂标定（OTP/EEPROM） | 只读，改了更差 | 不碰 |
| 算法参数表（tuning bin / dwp） | 闭源，无法直接改 | 同机型跨版本比对（`xcamctl fw`） |
| 算法的运行条件 | 能碰 | 第 1/2/3 项 |
| CPU/GPU 调频、温控阈值 | 系统级，影响全局 | 不碰，过热可能损伤硬件 |

能触碰的部分不是改算法，而是确保算法有足够算力跑完、且厂商没把多帧砍掉。

### 8.5 预期收益

| 机型情况 | 预期 |
|---|---|
| 厂商默认已开多帧，算力充足 | 提升很小 |
| 厂商压了多帧或算力紧张 | 提升明显，夜景噪点与暗部细节改善 |
| 联发科 | 只有第 1 项有效，其余键不存在 |

幅度取决于机型被厂商策略压掉多少，不会出现肉眼可见的质变。

### 8.6 验证方法

```sh
xcamctl apply safe-runtime
xcam-iso start perf-before          # 固定 ISO/快门，拍 3 组

xcamctl apply perf-camera           # 或开启含第 3 项的档位
xcam-iso start perf-after
xcam-iso compare perf-before perf-after
```

对比时看三点：暗部彩噪是否减少（放大 100% 看平坦区域）、连拍是否有掉帧感、机身温度是否明显升高。温度明显升高说明这台机器不适合开第 3 项。

需固定拍摄参数。ISO 或快门不同的两张照片，画质差异无法归因到模块。
