# 相机不摆烂

> 小米 / Redmi / POCO 相机调参模块 ｜ Magisk · KernelSU · APatch
> 版本 v1.8.10 ｜ 作者 SakuraTears ｜ 刷入即生效，全程离线

## 下载与安装

最新版在 [Releases](https://github.com/306266563/xcam-no-slack/releases/latest) 下载 `xcam_no_slack-vX.Y.Z.zip`，用 Magisk / KernelSU / APatch 直接刷入，重启后在管理器里看到模块即为成功。

模块自带 `update.json`，管理器里点模块卡片的「检查更新」即可看到新版并一键下载安装。
更新源是 GitHub raw（`module.prop` 的 `updateJson`），缓存以分钟计；如果刚发布就点检查还是旧版本，等一会再点，或直接去 Releases 下 zip。
更新弹窗只显示当前版本，内容来自 `changelogs/vX.Y.Z.md`；完整历史见下方的 CHANGELOG。

源码与更新日志：[仓库主页](https://github.com/306266563/xcam-no-slack) ｜ [CHANGELOG](project-docs/CHANGELOG.md)

---

## 一、模块做什么

把厂商相机里本来就存在、但默认没打开或被保守策略压掉的可调项打开，
并做到可验证、可回滚、按机型分层。它不创造画质，只是不让厂商的省电策略拖后腿。

| 会做的事 | 不会做的事 |
|---|---|
| 注入相机相关系统属性（内存层，断电即消失） | 不替换相机 HAL 库（默认关闭，且换库不提升画质） |
| 可选修改相机配置文件（有备份、可回滚） | 不碰启动分区，不会导致开不了机 |
| 开机自动应用选定档位 | 不联网、不需要账号、不上传任何数据 |
| 相机版本变化时提示 | 不下载任何固件或二进制 |

---

## 二、能力边界

### 2.1 决定成像质量的四层

| 层次 | 内容 | 能否改动 |
|---|---|---|
| 光学 | 光圈、传感器尺寸、单像素面积 | 硬件固定 |
| 标定 | 工厂单机标定（OTP/EEPROM：暗角补偿、AF 行程、AWB 色温曲线） | 只读，改了更差 |
| 算法 | tuning 参数表（高通 tuning bin / MTK dwp） | 闭源，只能同机型跨版本比对 |
| 运行条件 | 多帧是否有算力跑完、HAL 开销多大 | 本模块工作在这一层 |

tuning 参数表是每颗 sensor 在工厂单独标定的，且引用本机 sensor 的 OTP 数据，
因此：

- 用别的机型的参数改善本机，结果必然偏色偏亮，物理上不成立
- 换 `.so` 库，画质差异不在库代码里；库与参数表不配套只会更差

### 2.2 有效改善出片的多数不是参数

| 做法 | 效果 |
|---|---|
| 用厂商相机的夜景模式 | 最明显，第三方相机拿不到厂商的多帧合成链 |
| 专业模式：ISO 400~800 + 快门 1/4s~2s + 三脚架/2 秒定时 | 夜景纯净度的主要抓手 |
| 不开高像素模式（九合一机型） | 全像素让单像素进光量降到 1/9，暗光明显变差 |
| 擦净镜头、摘掉镜头膜 | 雾化与眩光在夜景最明显，零成本 |

这几条加起来的效果通常超过任何参数调整。

### 2.3 进光量不能提升

传感器尺寸、光圈、单像素面积都是出厂固定的。

- 延长快门在 3A 决策链里，模块改不了（专业模式可手动做）
- 提高 ISO 不提升进光量，只是放大信号与噪声，暗光反而更差

模块能做的只有一件事：确保多帧合成有足够算力跑完，且厂商没把它砍掉。

---

## 三、技术原理

### 3.1 原理

厂商相机拍照（尤其暗光）是连拍多张、对齐、合成、降噪（多帧合成 / MFNR）。
这条链任何一环被拖慢，结果都会变差：

```
连拍 N 张 ──→ 帧间对齐 ──→ 合成 ──→ 降噪
   │              │           │
   │              │           └─ 合成帧数越少 → 降噪越弱 → 噪点越多
   │              └─ 帧率不稳 → 位移变大 → 对齐失败 → 合成图变糊
   └─ CPU/IO 被占 → 掉帧 → 实际只合成到更少的帧
```

厂商为省电、降发热、提高快门响应，会主动把多帧帧数压到 1 甚至关掉 MFNR、
压低相机管线性能档位、开着大量与成像无关的日志与统计。模块做的事是把这些被省掉的拿回来。

### 3.2 默认档的 14 条属性

默认档 `safe-runtime` 分四组注入。

**技术① 降低 HAL 自身开销（依据最确定）**

| 属性 | 值 |
|---|---|
| `persist.vendor.camera.logVerboseMask` | `0x0` |
| `persist.vendor.camera.logPerfInfoMask` | `0x0` |
| `persist.vendor.camera.logInfoMask` | `0x0` |
| `persist.vendor.camera.enableFPSLog` | `FALSE` |

verbose 日志、性能统计、FPS 日志与成像无关，但每次拍照都在写。关掉后省下的
CPU 与 IO 让给合成管线，连拍时少掉帧。老机型收益最明显，骁龙 845/855 那代
CPU 余量本来就小，省下的算力占比更大。这条只做减法，不改任何成像策略。

**技术② 打开多帧降噪**

| 属性 | 值 |
|---|---|
| `persist.vendor.camera.overrideEnableMFNR` | `1` |

厂商为省电常把多帧帧数压到 1，这条把开关强制打开。写入幂等：厂商默认已开时
无变化，被砍过时恢复多帧。

MFNR 的实际控制点在 Camera3 会话参数，不在 HAL 属性：

```
org.codeaurora.qcamera3.sessionParameters.enableMFNR
useSingleCaptureForHdrMfnr
enableFrontMFNR
```

相机 App 在每次拍照会话里显式传这个参数，开不开多帧的决定权在 App 手里。
模块写的 `overrideEnableMFNR` 是 HAL 层属性，可能被 App 的会话参数覆盖：

| 情况 | 本键是否有效 |
|---|---|
| App 没显式传，走 HAL 默认 | 可能生效 |
| App 显式传 `enableMFNR=0` | 被会话参数覆盖 |
| App 显式传 `enableMFNR=1` | 本来就开着 |

让主摄真正多合成几帧的可靠路径是实验档位 `night-multiframe`，它改厂商低光算法
配置里的 `mergenumber`，作用于算法层而非 HAL 层。联发科机型没有这个键，
MTK 的多帧策略在闭源 dwp 里，模块会自动跳过。

**技术③ 提高相机管线性能档位**

| 属性 | 值 |
|---|---|
| `persist.vendor.camera.perf.mode` | `1` |
| `persist.vendor.camera.performance.mode` | `1` |
| `vendor.camera.perf.level` | `2` |

给相机 HAL 一个高性能提示，让它不为省电压低帧率。帧率更稳则多帧之间位移更小，
对齐成功率提高，合成图不糊。

代价是功耗与发热，而过热会让处理管线降频，反而可能更差：

| 机型情况 | 建议 |
|---|---|
| 性能余量足（骁龙 870 / 8 系） | 收益小、发热也小，可开 |
| 本来就热（骁龙 888） | 可能得不偿失 |
| 算力紧张（骁龙 845 / 855） | 收益最明显，但也最容易热 |

不同机型对这组提示的命名不同，所以四个键都写，存在哪个用哪个。

**技术④ 对焦链固定与调试 dump 清零**

| 属性 | 值 | 作用 |
|---|---|---|
| `persist.vendor.camera.disablePDAF` | `0` | 防止 PDAF 被其它模改包改坏 |
| `persist.vendor.camera.af.depthfocus` | `1` | 固定深度对焦状态 |
| `persist.vendor.camera.imageDumpMask` | `0x0` | 清掉调试 dump |
| `persist.vendor.camera.autoImageDump` | `0` | 同上 |
| `persist.vendor.camera.offlineImageDumpOnly` | `0` | 同上 |
| `persist.vendor.camera.reprocessDump` | `0` | 同上 |

调试 dump 若之前为排查开过却忘了关，会一直往 `/data` 写 RAW 大文件，拖慢 IO 并
占满存储，直接影响多帧连拍的成功率。

### 3.3 有效性依据

四条依据按强度递减：

| 依据类型 | 含义 | 对应技术 |
|---|---|---|
| A. 逻辑必然 | 只做减法，不改厂商策略，省下的资源一定归合成管线 | 技术① |
| B. 厂商语义明确 | 键名说明用途，且是 HAL 主动读取的开关 | 技术②、技术④ |
| C. 公开实现可查 | 高通 CamX/CHI 与 AOSP 相机栈里有对应读取点 | 技术③ |
| D. 社区经验 | 有实际反馈但无公开文档支撑 | 技术④的对焦固定两项 |

A 类和 B 类是主力，C 类作补充，D 类只占 2 条。更强的改动（改 `usecase`、强制
sensor mode、改 HDR/ADRC 开关）属于 C/D 类甚至无依据，写错会黑屏或让逆光过曝，
不在模块范围内。

### 3.4 多帧与信噪比

三项技术指向同一瓶颈：多帧合成能不能跑完。

```
技术① 省掉无关开销 ─┐
                    ├─→ 连拍不掉帧 ─→ 合成帧数足够 ─→ 降噪充分
技术③ 帧率更稳    ─┘

技术② 直接把多帧开关打开 ─→ 从单帧硬扛变回多帧合成
```

多帧降噪的增益来自噪声在多次采样间不相关、信号相关这个统计特性。合成帧数越多，
随机噪声被平均得越彻底：

```
合成 N 帧后，随机噪声约降为 1/√N
  1 帧 → 无增益（单帧硬扛）
  4 帧 → 噪声降到 1/2
  8 帧 → 噪声降到约 1/2.8
```

把多帧从 1 帧恢复到 4~8 帧，是属性层能拿到的最大一块真实收益，其他属性调整
做不到这个量级。

### 3.5 实测来源与一条历史缺陷

技术内容与真实运行日志来自一台 Xiaomi MIX 2S（`polaris` / `sdm845`）。

早期版本有一个影响面很大的缺陷：14 条属性全部用 `prop-if-exists|` 写入，而
`persist.vendor.camera.*` 这一族是相机 HAL 自己读取的运行时配置，系统里本来
不存在，于是"只在已存在时才写"等于永远不写，已注入属性为 0 条，档位形同虚设。
`_base-qcom`（所有高通世代档的父档）与 `perf-camera` 也是同样写法，所有高通档位
在修复前都一条不注入。

修法是新增 `prop-set|`：不存在也写，但只写内存（`resetprop`），断电即消失，
风险仍为零。对本机最坏的情况只是这个键没人读，白写一条。

### 3.6 对照测试方法

改属性、重启、固定参数拍同一场景、对比。

```sh
xcam-iso start before        # 记录当前 ISO/快门作为基准
xcamctl disable              # 停用模块（属性立即恢复原值）
# 用厂商相机拍 3 张：夜景 / 室内暗光 / 逆光
xcamctl enable               # 重新启用
# 同一场景、同一构图，再拍 3 张
xcam-iso compare before after
```

同一场景但 ISO/快门不同的两张照片，差异归因不到模块上。这也是模块不给
"提升 XX%"数字的原因：没有受控对比的数字没有意义。

可能变化的指标（按可能性排序）：

| 指标 | 预期 | 原因 |
|---|---|---|
| 夜景噪点 | 可能明显改善 | 技术②恢复多帧合成 |
| 暗部细节 | 可能改善 | 同上，更多帧参与合成 |
| 连拍成功率 | 可能改善 | 技术①省 CPU/IO，少掉帧 |
| 合成清晰度 | 可能略改善 | 技术③帧率稳，对齐成功率高 |
| 进光量 | 不会变 | 硬件固定 |
| 色彩/影调 | 不会变 | 在闭源 tuning 参数表里 |
| 像素数/解析力 | 不会变 | 同上 |

---

## 四、不做的事

每一条都实际试过或评估过。区分两类：受物理或结构限制做不到的，与做得到但
代价大于收益的。

**云端下发"最优算法"** — 不存在可下载的最优 tuning 参数。厂商调参数据是闭源
二进制（高通 tuning bin / MTK dwp），不与硬件标定分离，且引用本机 sensor 的
OTP 标定数据（暗角补偿、AWB 色温曲线、AF 行程、SPC）。同一型号不同机器的标定值
都不同，跨机型搬参数必然偏色偏亮。模块完全离线，只做本地能验证的事。

**替换相机 HAL 库** — 画质参数不在库代码里，在独立的 tuning 参数表里。库与参数表
必须配套，换库不换参数表会让参数解析错位，相机直接打不开，写坏 `/vendor` 是变砖级
操作。模块只提供 `xcamctl libs` 做清点与风险评估（架构校验、依赖缺失检测），
`ENABLE_LIB` 默认 `false`。

**直接改 tuning 参数表** — 参数表是每颗 sensor 在工厂单独标定并带校验的二进制，
改的是别人的标定，必然偏色，校验失败则相机启动失败。唯一可行的做法是
`xcamctl fw`：同机型跨固件版本比对，把旧版本里更好的配置整体回退，工具会拒绝
跨机型比对。

**用 GCam 算法替代原厂链** — 两条链互斥，不存在注入接口；GCam 是专有软件，
不能内置分发。详见第五节。

**只在刷入时改一次** — 系统更新会替换相机配置文件与 App 版本，依赖的键名可能
被改掉，此时 `file|` 类条目会静默失效。模块的 `service.sh` 每次开机重新应用，
并比对相机指纹（`ENABLE_VERSION_WATCH`），一变就告警。

**提供图形界面配置** — 管理器 WebView 的 shell 桥接在多种设备与管理器组合下
不可靠，是持续的问题源头，已移除。交互改为刷入即生效、命令行、管理器操作按钮。

**默认用最激进的参数** — 最激进的参数在所有机型上平均效果最差，因为过热会让
处理管线降频。默认档只做只做减法、不改策略的三项技术。

---

## 五、与谷歌相机的关系

模块和 GCam 不是竞争关系，是两条互不相干的管线。GCam 相当于换一台相机，模块是
把原来那台相机调到位。

| | 本模块 | GCam（Google Camera 移植版） |
|---|---|---|
| 作用对象 | 小米相机这条链（CamX/CHI + 厂商 tuning） | 完全绕开小米链，自建 HDR+ 管线 |
| 数据入口 | 不接触图像数据 | 在 Camera2 层接走 RAW / YUV |
| 改的是什么 | 算法的运行条件（算力、帧数、帧率稳定性） | 算法的实现本身 |
| 依赖厂商 | 依赖厂商 HAL 与 tuning 表 | 不依赖厂商算法，但依赖厂商开放的能力 |
| 对副摄 | 无影响，原厂全可用 | 通常不可用或需 config 映射 |
| 对视频 | 无影响 | 一般不如原厂 |
| 风险 | 内存属性，断电即消失 | 装 APK，可能闪退或功能缺失 |
| 回滚 | `xcamctl rollback` | 卸载 APK |
| 能否叠加 | 可以同时用，唯一交集是关日志省 CPU/IO | |

各机型的选择：

| 情况 | 建议 |
|---|---|
| 要主摄白天/暗光最好效果，且能找到本机型的 GCam config | 优先试 GCam，HDR+ 是一整套成熟管线 |
| 本机型没有可用移植版，或副摄/视频是刚需 | 用本模块，把原厂链调到它本该有的水平 |
| 怀疑厂商砍了多帧、夜景噪点多 | 先跑 `xcamctl night` 判断，这是属性层能治的 |
| 两个都要 | 可以同时用，但对比测试时分开测 |
| Camera2 等级是 LIMITED / LEGACY | 用本模块，GCam 拿不到 RAW，HDR+ 增益大打折扣 |

模块不内置 GCam 算法的理由：

1. 结构上不存在接口。拍照是单向管线，GCam 完全绕开小米链，在 Camera2 层就把
   数据接走了。把谷歌算法注入小米相机管线需要改 App 与改 HAL，不是模块能做的事。
2. 法律上不能分发。Google Camera 是专有软件，社区移植版是逆向修改的产物，
   内置或捆绑等于侵犯版权。
3. 算法论文公开、模型不公开。HDR+ 框架有正式论文（SIGGRAPH Asia 2016,
   Hasinoff 等），但决定观感的影调映射与学习型组件权重不在公开渠道里。
   照着论文写一个类 HDR+，在影调和色彩上不会像 Pixel。
4. 对 JPEG 做事方向反了。HDR+ 的增益来自拿到 RAW/多帧之前，噪声在 RAW 域就被
   平均掉了。对已压成 8-bit 的 JPEG 再套算法，会把噪点与涂抹一起放大，
   暗部更脏。各种"AI 画质增强"看着锐、实际更糊，原因在这里。

模块对 GCam 提供的是：`xcamctl gcam` 检测本机 Camera2 能力（硬件等级、RAW 支持）
与已装相机类应用，给出选型结论；`xcam-iso` 帮你做出可信的 A/B 对比。不检测
GCam 画质好坏，不下载任何 APK。

---

## 六、支持范围

档位按相机链世代分，不按市场型号分。详细清单见 [`SUPPORTED.md`](project-docs/SUPPORTED.md)。

| 芯片 | 平台串 | 档位 |
|---|---|---|
| 骁龙 8 至尊版 Gen 6 | `sm8950` | `soc-qcom-8elite-gen6` |
| 骁龙 8 至尊版 Gen 5 | `sm8850` / `canoe` / `kaanapali` | `soc-qcom-8elite-gen5` |
| 骁龙 8 至尊版 | `sm8750` | `soc-qcom-8elite` |
| 骁龙 8 Gen 3 | `sm8650` | `soc-qcom-8gen3` |
| 骁龙 8 Gen 2 | `sm8550` | `soc-qcom-8gen2` |
| 骁龙 8 Gen 1 / 8+ Gen 1 | `sm8450` / `sm8475` | `soc-qcom-8gen1` |
| 骁龙 888 | `sm8350` | `soc-qcom-888` |
| 骁龙 865 / 870 | `sm8250` | `soc-qcom-870` |
| 骁龙 855 | `sm8150` | `soc-qcom-855` |
| 骁龙 845 | `sdm845` | `soc-qcom-845` |
| 天玑 9300 / 9200 / 9000 / 8000 / 6000 系 | `mt6989` / `mt6985` / `mt6983` / `mt6895` 等 | `soc-mtk-*` |

未收录机型也能用：模块按平台串匹配世代档，功能完整。注册表含 56 个机型代号。

联发科机型：MTK 的 tuning 参数表（dwp）闭源且无公开覆盖机制，画质参数改不了。
本模块在 MTK 上的作用是诊断、相机版本监控、降低 HAL 日志开销。

---

## 七、安装

### 7.1 刷入

1. 下载 zip，核对 SHA256（见发布说明）
2. 在 Magisk / KernelSU / APatch 里刷入
3. 重启

刷入时会打印环境检测（机型代号与型号、芯片平台到世代的映射、相机厂商、系统版本、
ABI、相机 App 与版本、sensor、当前管理器）、配置生效检测（各相机配置目录的可写性，
当前档位有多少条目在本机适用）、安装自检（必需文件、档位文件可读性、旧模块清理）。

需要人工按键确认时，把安装脚本里的 `ENABLE_VOLUME_KEY_CONFIRM` 设为 `true` 再刷。
早期版本的音量键确认段在部分设备上会导致刷入失败，现默认关闭。

### 7.2 刷入即生效

安装脚本自动选定档位并写入状态，之后每次开机由模块自己应用，不需要手动操作：

- `post-fs-data.sh` 在**相机 HAL 起来之前**注入属性。这一步是关键 —— 相机在 init 阶段就把
  `persist.vendor.camera.*` / `vendor.camera.*` 读进内存了，等开机完成再 `resetprop` 已经晚了一步，
  属性改得再对也影响不到那一次开机。
- `service.sh` 在开机后期接手：改厂商配置文件、抬 thermal 阈值、生成叠加层、比对版本指纹、熔断检查。
  属性会在这一步幂等重写一遍，兜住「早期阶段 `resetprop` 不可用」的机型。

默认档位 `safe-runtime` 零风险，只注入内存属性，不写任何文件。

### 7.3 命令位置

重启后在任意 root 终端直接敲命令名，不需要 `cd` 或全路径：

```sh
xcamctl status
```

模块的 `system/bin` 会被管理器加入 `PATH`，`system/etc/profile.d/xcam.sh` 兜底
（某些管理器或受限 `su` 环境不会自动加）。

### 7.4 不装终端也能看状态

在管理器的模块列表里点操作按钮，执行 `action.sh`，输出直接显示在管理器界面。
输出运行状态、已开启功能摘要、增强档逐项开关、生效条数、当前档位、相机版本与 HAL 指纹；有熔断、HAL 异常、
其它相机模块冲突时才追加 `⚠` 行。改档位、开关这类动手的事都在 WebUI，两边不重复。
末尾顺带列出 WebUI 里几个顺手入口：搜索开关与只看已开、查看并导出全部操作记录、检查更新日志摘要，
以及夜景调参只抬高不降回；action 只报状态和指路，不执行修改。
需要较新的管理器（Magisk 27+ / KernelSU / APatch），老版本上按钮可能无响应。

### 7.5 网页界面（WebUI）

刷入后包里带一个页面 `webroot/index.html`，能点按钮就不用记命令：

- KernelSU / APatch：模块卡片上会多一个 WebUI 入口，点开就是。
- Magisk：管理器没有 WebUI，用 KSUWebUI 这类壳打开同一个页面。

页面分三页，底部导航切换（选中项带滑动指示胶囊）：

- **首页**：设备（机型、代号、平台、芯片、SoC 世代、Android、HyperOS/MIUI）、相机（包名、版本、HAL 指纹）、当前状态。
- **配置**：「本机推荐」开关、风险等级分段（safe / file / lib）、19 个选项开关（每项标着「立即生效」或「重启后生效」）、档位列表（需 file / lib 的档位带标记）。
- **设置**：主题风格（跟随系统 / 浅色 / 深色）、悬浮底栏、紧凑模式、生成诊断包、成片 LUT 后处理、关于与捐赠作者。外观偏好存在页面 localStorage，不进配置文件。
  底栏本身就是玻璃质感（极薄底 + 强模糊饱和 + 边缘镜面高光），没有单独的开关；关掉「悬浮底栏」它才退成贴底的纯色条。

没有「启用」这一步：点开关、套用推荐、改夜景参数直接生效；点档位会先打开差异预览，
点「确认切换」后才应用（取消不发写入请求）。
模块若被 `xcamctl disable` 停用过，页面第一次改配置会自动重新启用后再应用
（等同于先跑一次 `xcamctl enable`），不需要先去别处点按钮。
第一次进入页面会先画出上次读到的状态再后台刷新，慢设备上不会白屏干等。
页面没有手动「刷新状态」按钮：后台 apply 完成后自己会静默同步一次。
硬件事实短时缓存，整页状态也复用短时快照；配置、档位、相机版本或模块版本变化时重新读取，
缓存损坏、超时或写回失败都会自愈，不展示残缺的假状态。隔离主机复测见
[PRD 第十节](project-docs/PRD-v1.8.1-media-ui.md)：热路径显著缩短，数值仅代表主机壳，
不代表手机上的绝对耗时。

相机版本优先显示 `versionName`；系统包信息拿不到版本名但能确认数字 `versionCode` 时，
页面与控制台回退显示版本码，不再用「未知」盖住真实值。格式兼容与回退规则见
[相机版本修复 PRD](project-docs/PRD-v1.8.2-camera-version.md)。

开关点击先即时显示，再按落盘结果确认。同一开关在途时不会并发发送冲突请求；连续改目标只保留
最新值，旧回包不会把新目标误认成成功。失败回滚到已确认值并保留后端原文。不同开关互不阻塞；
需要落系统的连续修改由后台合并，只执行最新状态的完整 apply，不靠少写或跳过步骤提速。

点档位不再盲切：预览弹层先显示当前档位 → 目标档位、当前与目标所需风险等级、风险是否足够、
门控跳过数、是否要重开相机，以及新增 / 变更 / 不再应用三类计数和最多 40 条声明级明细
（超出注明剩余条数）。预览只读，按当前 `RISK_LEVEL`、开关和已启用增强项估算，不调用 apply；
目标档位不存在时不能切换，其他预览失败仍可点「仍然切换」。属性类不再需要的条目会自动撤销；
文件 / 温控 / XML 历史改动不会随切档回退，完整回退用 `xcamctl rollback`。切档不会自动提高
风险等级、打开开关或重启；实际缺键、缺文件与最终写入以 apply 日志为准。切到同一档位仅提示重新应用。

开关区会汇总「已开 N / 共 M 项」。点「只看已开」只保留当前已开启项，按钮带 `aria-pressed` 状态；
与搜索叠加时分组和总计都按实际可见项重算，没有结果会明确提示，而不是留一片空白。乐观切换和失败回滚
也会同步计数；切档后开关列表重建，搜索词和「只看已开」仍保留。

首页「最近操作」卡保留最近 8 条；卡头「查看全部」打开底部弹层，按新到旧列出最多 30 条，含日期时间到秒、
成功 / 失败、耗时与详情；「导出」把全部记录复制为可读纯文本（标题、导出时间、逐条编号、操作与详情），
空记录时按钮禁用。导出只写剪贴板，不联网、不发分享；「清空」仍需二次确认。

设置页「检查更新」读取仓库的 `update.json`。发现新版本时，若其中带 HTTPS 的 `changelog` 地址，会再读取一次
更新日志并显示最多 4 条纯文本摘要（合并折行、去掉 Markdown 标记、截断加省略号）。日志为空、字段缺失、
读取失败或 6 秒超时都不会推翻版本检查结果，仍保留新版提示与手动查看指引；原首请求 8 秒超时不变。
日志只接受 HTTPS 地址，不接受任意外链或 HTML 注入。

夜景多帧 / 降噪弹层顶部新增只读的「当前 XML 值」卡：打开弹层和切换作用范围（全部 / 主摄 /
超广角 / 长焦 / 前置）时读取本机 morpho 低光配置，分别显示 `mergenumber` 与 `y_nr_level`
的最小–最大值及出现次数。无配置、无本机型段、无有效标签、角色无法解析会各有空态提示；
只读展示，不写回下方输入框，apply 成功后再刷新。下方才是「本次调校值」：0 = 不改（不是当前值，
也不恢复厂商原值）；调参只抬高、不降低，已调高的值不会自动降回。

每次点击都落到 `xcamctl webui <动作>`：
`state` / `toggle` / `profile` / `profile-preview` / `recommend` / `tune` / `night-live` /
`risk` / `diag` / `enable` / `disable`。
动作名、档位名、开关名都在后端查白名单，页面传不进别的字符串。
切换增强档类开关会自动重新 apply；日志、熔断这类开关直接生效。
`toggle` 会按开关类型决定要不要 apply，不再一律写系统。

没有执行桥的环境下页面只读显示状态 — 不是坏了。

最底部「关于」卡里的「捐赠作者」会打开弹层：上方是作者赞赏码，下方是开源开发者插画。
弹层只展示随包本地图片，不会发起支付或网络请求；点右上角关闭按钮、点遮罩或按 Esc 可退出。
捐赠完全自愿，不影响模块功能。

### 7.6 成片 LUT 后处理（M9 / M3）与徕卡水印

设置页的「成片 LUT 后处理」卡片可把 `/sdcard/DCIM/Camera` 最新一张非模块生成的照片用随包
M9 或 M3 的 64³ LUT 调色，同目录另存为 `原名_m9.jpg` 或 `原名_m3.jpg`，不覆盖原片。
点击后先显示「正在生成 M9/M3 成片」进度胶囊与按钮忙碌文案，再启动耗时的执行桥命令；
调色和媒体库登记结束后切换为完成或告警提示。即使管理器桥接同步阻塞，处理中提示也会先上屏。
同一套提示也覆盖诊断包、档位、风险等级、多帧/降噪、自动启用与开关保存；风险等级点击后
先更新预览，失败时再刷新回服务端真值，不会用后台成功冒充实际失败。
只支持 Android API 21+ 的 arm64 设备和 8 位 JPEG；不处理 RAW / HEIF / PNG / 视频，也不改相机
APK 或 HAL，原厂相机不会自动出这种效果。输出有损重编码（默认质量 95、4:4:4），保留
EXIF / ICC / XMP，不重生成 EXIF 内的旧缩略图。真实查表调色不等同于徕卡 HAL 直出，也不保证逐像素一致。

```sh
xcamctl lut m9                         # 最新一张，另存 _m9.jpg
xcamctl lut m3 latest --quality 95     # 指定质量
xcamctl lut m9 --in /sdcard/DCIM/Camera/IMG_0001.jpg --out /sdcard/DCIM/Camera/IMG_0001_m9.jpg
xcam-lut --help                        # 原生 CLI：单张或顶层目录批处理
```

批处理跳过已有 `_m9` / `_m3` 成片；单项失败不中断其他照片，最终汇总并非零退出。
成片落盘后请求系统媒体库登记，CLI 与 WebUI 区分 `indexed`（已确认入库）、`submitted`
（已通知，尚未确认）和 `failed`（登记失败）；登记失败不会删除已经生成的照片，可手动刷新相册。
LUT 与诊断包同时运行时各有独立进度胶囊，互不清除。真机媒体库显示与耗时待验收。

#### 7.6.1 徕卡水印叠加（v1.8.13）

调色成片可以再叠一枚徕卡风格红标和可选的参数栏（机型 / 拍摄参数 / 日期 / GPS 经纬度，取自原片 EXIF），
输出名在调色后缀后加 `_wm`：`原名_m9_wm.jpg`、`原名_m3_wm.jpg`；也可以不调色只加水印（`原名_wm.jpg`）。
这些派生图不会被「最新一张」挑中，也不会被批处理再次处理。

classic / light 为整宽通栏底条：红标在底条偏右（x≈370/635 处）并带 1px 竖分隔线，右侧上下两行
（参数 + ISO、经纬度）统一左对齐；左侧机型行整行粗体（含 `xiaomi` 品牌段）。
outline / minimal 仍按所选位置四角布局。

「成片 LUT 后处理」卡片里有水印设置区：预设（`classic` 默认，黑半透明底栏白字四行 / `light` 白半透明底栏黑字 / `outline` 无底栏白字带深色描边 / `minimal` 仅红标）、
位置（`br` 右下 / `bl` 左下 / `tr` 右上 / `tl` 左上，默认 `br`）、红标大小（5..200，默认 60，指红标直径 ÷ 图像短边 × 1000）、
边距（0..200，默认 20，同样按短边千分比换算）、显示字段（`model` / `params` / `date` / `gps` 任意组合，默认全开；原片无 GPS 数据时自动省略经纬度行；`none` 不写参数栏文字、只保留红标）。点「保存」整体校验后写入模块的 `run/watermark.conf`；「恢复默认」写回默认值。
旁边的「给最近一张加水印」按钮只叠加水印、不做 LUT 调色，处理时沿用 LUT 按钮的忙碌门闩与结果提示。

```sh
xcamctl watermark show                            # 查看当前水印设置（缺省值不落盘）
xcamctl watermark set preset light                # 预设：classic | light | outline | minimal
xcamctl watermark set pos bl                      # 位置：br | bl | tr | tl
xcamctl watermark set scale 72                    # 红标大小 5..200
xcamctl watermark set margin 24                   # 边距 0..200
xcamctl watermark set fields model,date,gps       # 字段子集；none 只画红标
xcamctl watermark reset                           # 恢复默认（classic / br / 60 / 20 / model,params,date,gps）
xcamctl lut m9 --watermark                        # 调色并加水印，另存 原名_m9_wm.jpg
xcamctl lut m3 latest --watermark --wm-preset minimal   # 一次性选项优先于配置
xcam-lut --watermark --in /sdcard/DCIM/Camera/IMG_0001.jpg --out /sdcard/DCIM/Camera/IMG_0001_wm.jpg   # 仅水印
```

配置只有五个键 `WM_PRESET` / `WM_POS` / `WM_SCALE` / `WM_MARGIN` / `WM_FIELDS`，缺键或坏值回默认；
`xcamctl watermark set` 遇到非法值报错并返回 1，且不写配置。`lut ... --watermark` 自动读这份配置并转成
`--wm-*` 参数；命令行显式给出的 `--wm-*` 优先，不会被配置覆盖。只有用户主动保存/恢复默认时才写该文件。
带水印时会按 EXIF Orientation 先把像素旋正，并把输出 EXIF 的 Orientation 改写为 1；日期、机型、拍摄参数取自原片 EXIF。
水印是后处理叠加在成片上的，不等于原厂相机直出。

#### 7.6.2 徕卡主题联动自动水印（v1.8.14）

开启 `ENABLE_LEICA_THEME=true` 后，相机新拍的 JPEG 成片落盘数秒内会自动另存一张 `原名_wm.jpg`（只叠水印、不做 LUT 调色，原图不改不删）；
`ENABLE_AUTO_WATERMARK=true`（默认开启）可单独关掉自动水印。首次启用只处理此后的新照片，旧照不补，已有 `_wm` 成片不重复生成。
后台轮询由 `service.sh` 开机按两个开关拉起或停止（默认 2 秒一次，空闲只做一次目录 stat）。
样式沿用 `run/watermark.conf`（`xcamctl watermark set` 或 WebUI 里保存的那份），文件不存在时回默认 classic/br/60/20。
轮询会随拍随推进基准；若停摆（关机/杀进程/模块停用）后恢复，只补扫最近 `XCAM_AUTOWM_CATCHUP` 秒（默认 60）内的新照，更早的仍不碰。

```sh
xcamctl autowm status                             # 徕卡主题 / 自动水印 / 后台轮询状态
xcamctl autowm once                               # 立刻对已落盘新照跑一次
xcamctl autowm off                                # 关闭自动水印并停掉后台轮询
xcamctl autowm on                                 # 重新开启自动水印
```

WebUI 里切换 `ENABLE_LEICA_THEME` 或 `ENABLE_AUTO_WATERMARK` 时会联动拉起或停止自动水印轮询（两个开关都开才轮询）；`xcamctl disable` 会一并停掉。

水印预设只保留经典（classic）；浅色 / 描边 / 极简三个预设已砍掉，旧配置里的这三个值读取时自动回退 classic。

---

## 八、风险等级

由应用引擎强制执行，配置在 `config/xcam.conf`：

| 等级 | 行为 | 变砖风险 |
|---|---|---|
| `safe`（默认） | `file\|` / `add\|` / `copy\|` 条目被直接跳过，一个字节都不写进系统分区 | 零（属性在内存里，断电即消失） |
| `file` | 允许改相机配置文件（改前备份、原子替换、改后自检） | 低（走叠加挂载，不碰原分区） |
| `lib` | 允许替换 HAL 库 | 变砖级，且换库不提升画质 |

```sh
xcamctl set RISK_LEVEL file     # 允许改配置文件
xcamctl set RISK_LEVEL safe     # 退回零风险
```

---

## 九、命令参考

### 9.1 状态

| 命令 | 作用 |
|---|---|
| `xcamctl status` | 模块状态、生效情况、HAL 健康度、熔断计数、风险等级 |
| `xcamctl check` | 问题诊断（可写性、冲突、成因判定，不改任何东西） |
| `xcamctl dump` | 打印相机相关属性与关键配置 |
| `xcamctl version` | 显示模块版本 |

### 9.2 诊断

诊断全部在本机生成、本机查看，不上传任何内容。

| 命令 | 作用 |
|---|---|
| `xcamctl diag` | 采集诊断包（属性、配置清单、指纹、日志）到 `/sdcard` |
| `sh diagnose.sh` | 一键诊断，9 个检查小节 |
| `xcamctl scan report` | 生成完整扫描报告到 `/sdcard` |
| `xcamctl fuse reset` | 清除相机异常计数（熔断后重置） |

诊断包是本机上的一个文件，用来自查或发给作者排查，模块本身不联网。

### 9.3 档位

| 命令 | 作用 |
|---|---|
| `xcamctl profiles` | 列出所有档位 |
| `xcamctl apply <档位>` | 应用指定档位 |
| `xcamctl auto` | 按本机平台自动选档 |
| `xcamctl enable` / `disable` | 启用 / 停用（disable 会同时回滚改动） |
| `xcamctl rollback` | 回滚全部改动（文件与属性一起还原） |

### 9.4 侦查

| 命令 | 作用 |
|---|---|
| `xcamctl scan keys` | 看本机厂商配置里真实存在哪些可调键（调参前必跑） |
| `xcamctl scan files` | 相机配置目录清单与算法库体积 |
| `xcamctl scan props` | 相机属性现状（区分已设置与未设置） |
| `xcamctl scan sysfs` | 相机内核节点实况：V4L2 子设备、闪光灯 LED、模块参数、高通 debugfs |
| `xcamctl libs` | 相机 HAL 库清点与替换风险评估 |
| `xcamctl night` | 夜景与进光量能力检查 |
| `xcamctl sig` | 配置指纹，判断厂商是否更新过相机栈 |
| `xcamctl gcam` | Camera2 / RAW 能力检查 |
| `xcamctl tuning` | 厂商 tuning 库盘点（ISP_param.db 与 3A 库的路径、大小、魔数） |

`xcamctl scan sysfs` 是只读探测，回答这台机器的相机暴露了什么。V4L2 子设备名
（`cam-ois` / `cam-flash-dev` / `cam-csiphy-driver` 等）能看出有没有 OIS、闪光灯、
几路 CSIPHY；闪光灯 LED 的 `brightness` 是高通平台上唯一能直接调的相机参数；
高通 debugfs 那一批（错误恢复、寄存器 dump、时钟档位）只在 eng/userdebug 固件上
存在，量产 user 版内核按 `arch/arm64/configs/vendor/debugfs.config` 关掉了
`CONFIG_DEBUG_FS`。它同时是抬高曝光/增益上限这个想法的实证结论：相机内核树里
没有曝光、增益、帧率、OIS 的 sysfs 节点，可写的高通节点只有错误恢复、时钟档位
与 dump 开关，而曝光增益只走 V4L2 ioctl，shell 发不了。

### 9.5 选档、夜景与观察工具

| 命令 | 作用 |
|---|---|
| `xcamctl resolve` | 选档依据全展开：本机是什么、为什么选这个档位、不选其它档位的原因 |
| `xcamctl night-tune probe` | 自动发现本机 morpho 低光配置并列出可调标签；只报告不改 |
| `xcamctl night-tune apply [帧数] [降噪] [范围]` | 调整多帧/降噪，只抬高不降低；需 `RISK_LEVEL=file` |
| `xcamctl night-tune revert` | 撤销 night-tune 的改动 |
| `xcamctl cams` | 全摄像头参数：光圈、焦距、sensor 尺寸、像素、硬件等级 |
| `xcamctl sensor list\|set <id> <型号>\|clear <id>` | 手工指定 sensor 型号（平台不暴露型号时用） |
| `xcamctl morpho` | Morpho 低光配置真实参数（每个 camera/ISO 的帧数与降噪），只读 |
| `xcamctl diff [时间戳]` | 对比模块改动前后的实际差异，只读 |
| `xcamctl boot [次数]` | 相机冷启动耗时测量（默认 1 次，建议 3 次取中位数） |
| `xcamctl apk-keys` | 相机 App 实证键名检查（与 `scan keys` 区分：这个查系统属性） |
| `xcamctl pipeline [功能]` | 相机处理管线算法清单（多帧/降噪/夜景/解析力…），只读 |
| `xcamctl vignette [check <图>]` | 镜头暗角自检：拍一张纯白图，比四角与中心的亮度 |
| `xcamctl overlay [build\|list\|clear\|diff]` | 只读分区机型：生成配置叠加层（需重启生效） |
| `xcamctl evidence [档位] [等级] ["依据"]` | 各档证据等级（实测/推断/未验证），只读 |
| `xcamctl lut m9\|m3 [latest\|输入] [--out 输出] [--quality 1..100] [--watermark]` | 成片 LUT 后处理：默认处理相机目录最新原图并另存，不覆盖原片；带 `--watermark` 时读 `run/watermark.conf` 并叠加水印 |
| `xcamctl watermark [show\|set 键 值\|reset]` | 查看 / 修改 / 恢复徕卡水印样式（预设、位置、红标大小、边距、显示字段），存 `run/watermark.conf` |

这组命令都是只读或探测为主，不写系统分区。`night-tune apply` 是唯一会写配置的
（且只在 `RISK_LEVEL=file` 下）；`overlay build` 生成叠加层后需重启才生效。

### 9.6 固件版本比对

厂商固件升级有时会把某个机型的拍照改差（案例见 [`FIRMWARE.md`](project-docs/FIRMWARE.md)）。
`xcamctl fw` 不用降级整个系统，只回退相机配置：

```sh
xcam-fw baseline miui-v1.0.15        # 记录满意的版本
xcam-fw compare miui-v1.0.15         # 升级后比对，看哪些配置被改过
xcam-fw make-profile miui-v1.0.15 restore-old-cam   # 生成回退档位
xcamctl set RISK_LEVEL file && xcamctl apply restore-old-cam
xcamctl rollback                     # 不满意就撤
```

只能同机型比对。工具会拒绝跨机型比对，因为 tuning 参数引用各自的 sensor 标定与
OTP，跨机型搬参数必然偏色。

### 9.7 固定参数对照测试

```sh
xcam-iso start before      # 固定 ISO/快门拍一组
xcam-iso start after       # 改动后再拍一组
xcam-iso compare before after
```

---

## 十、档位与 overrides.list 语法

档位是 `profiles/<名字>/overrides.list`，逐行一条指令：

| 指令 | 格式 | 说明 |
|---|---|---|
| `prop` | `prop\|键\|值` | 无条件注入属性（改内存） |
| `prop-set` | `prop-set\|键\|值` | 属性不存在也写，只写内存。用于 `persist.vendor.camera.*` 这类 HAL 自读的键 |
| `prop-if-exists` | `prop-if-exists\|键\|值` | 仅当本机已存在该属性时才注入。用于键名无公开清单的场景（如 MTK），不编造键名 |
| `file` | `file\|目录\|文件glob\|键\|值` | 修改配置文件里的键值 |
| `add` | `add\|目录\|文件名` | 把模块 `local/` 下的同名文件安装到目标目录 |
| `copy` | `copy\|源相对路径\|目标绝对路径` | 复制单个文件 |
| `raw` | `raw\|任意shell` | 逃生舱，默认被忽略 |

档位目录里可以放 `base` 文件声明继承其它档位，带循环保护。

默认档用 `prop-set` 而不是 `prop-if-exists`：`persist.vendor.camera.*` 这一族是
HAL 自读的运行时配置，系统里本来不存在，用 `prop-if-exists` 会永远不写。`prop-set`
不存在也写，风险仍是零，`resetprop` 只改内存，断电即消失。

### 三个档位怎么选

完整说明写在 `run/applied.conf` 顶部，打开文件就能看到。
下表只列三个主档；另有 6 个专用档位（快门提速 / 夜景多帧 / 录像稳定 /
线程优先级 / 降频阈值 / 联发科取景参数），见下面「内置档位」。

| 档位 | 定位 | 风险 |
|---|---|---|
| `safe-runtime` | 默认。只注入内存属性，不写任何文件 | 零 |
| `perf-camera` | 进取档：多帧/HDR 与管线性能更激进，功耗与发热会增加，888 这类机型可能得不偿失 | 低 |
| `soc-<世代>` / `device-<代号>` | 最强档：修改厂商配置文件，唯一能碰成像策略的一层 | 低但非零 |

```sh
xcamctl apply safe-runtime      # 第 1 档
xcamctl apply perf-camera       # 第 2 档
xcamctl set RISK_LEVEL file     # 第 3 档需要先放开风险门控
xcamctl apply soc-qcom-845      # 换成本机世代
```

### 内置档位

| 档位 | 定位 |
|---|---|
| `safe-runtime` | 默认，零风险，只注入属性 |
| `perf-camera` | 进取档：相机管线性能与多帧组合 |
| `platform-qcom` / `platform-mtk` | 按相机厂商分层 |
| `soc-qcom-*` / `soc-mtk-*` | 按芯片世代分层（10 个高通世代 + 6 个 MTK 世代） |
| `fast-camera` | 快门就绪提速：关 HAL 启动期日志与调试缓冲，缩短快门键变灰的等待 |
| `night-multiframe` | 实验档：改厂商低光算法的多帧帧数与降噪，效果以实拍 A/B 为准 |
| `video-stable` | 录像档：相机场景降频点抬到 +6 度，长视频不撞温控 |
| `perf-thread` | 抬高相机 HAL 合成线程优先级，减小帧间隔抖动 |
| `perf-thermal` | 抬高相机场景 CPU 降频阈值（+4 度），多帧合成不掉帧 |
| `mtk-liveview` | 联发科诊断档：取景框叠加 ISO/曝光/增益实时数值 |
| `leica-theme` | 徕卡主题：三个 theme 属性打开徕卡水印环境与传奇一瞬入口门控（只写内存属性，重开相机后生效） |
| `leica-m9` | 传奇一瞬 M9：继承 `leica-theme`，并把随包 64³ LUT `leica_m9_64.bin` 装到 `/vendor/etc/camera/`（文件层需 `RISK_LEVEL≠safe` + `ENABLE_LIB=true`；只读分区写进叠加层，重启生效） |
| `leica-m3` | 传奇一瞬 M3：同 M9，LUT 为 `leica_m3_64.bin` |
| `device-*` | 机型专属（MIX 2S / K40 / Note 11T Pro / 小米 15 等） |
| `_base-qcom` / `safe-defaults` | 基底与最小安全集 |

共 35 个档位，`_base-qcom` 是模板不计入。徕卡三档默认全关（`ENABLE_LEICA_THEME` / `ENABLE_LEICA_M9` / `ENABLE_LEICA_M3`），证据等级 inferred，真机表现待 A/B。

### 哪些属性真的存在

只有本机厂商配置里存在的键才可能生效，调参前先跑：

```sh
xcamctl scan keys
```

档位里用 `prop-if-exists` 的条目，本机没有该键时自动跳过，不报错也不改坏文件。

---

## 十一、安全机制

**三层防护**

| 机制 | 做什么 |
|---|---|
| 备份 + 原子替换 | 改前备份原文件，写入用临时文件加原子 rename，改后自检 |
| 熔断器 | 相机 HAL 连续启动失败达 `FUSE_FAIL_LIMIT`（默认 3）次时自动回滚 |
| 精确回滚 | `xcamctl rollback` 按备份索引逐个还原，属性逐个恢复原值 |

**只读分区**：现代小米的 `/vendor`、`/odm` 多为 EROFS。模块不硬改原分区，把改好的
文件放到 `system/vendor/...` 下，由管理器的 magic mount 在开机时叠加。原始文件
一个字节没动，撤销等于删掉叠加层或卸载模块，代价是需要重启一次才生效。

**幂等性**：重复开机、重复 apply 不会把配置写坏，写入前比对内容，相同则跳过。

**冲突检测**：`xcamctl check` 扫描其它相机相关模块与已装的相机类应用，提示是否
存在改同一批文件的冲突。

**出问题的兜底顺序**

```sh
xcamctl check       # ① 先分清成因（不改任何东西）
xcamctl status      # ② 看状态、HAL 健康度、熔断计数
xcamctl rollback    # ③ 有异常就回滚（文件与属性一起还原）
xcamctl disable     # ④ 还不放心就停用整个模块
```

相机挂了但系统能起时，创建 `disable` 文件后重启：

```sh
touch /data/adb/modules/xcam_no_slack/disable
```

**卸载**：用管理器删除模块时，`uninstall.sh` 自动执行四步：

1. 从备份精确还原本模块改过的所有文件
2. 撤销已注入的运行时属性（`resetprop`，立即生效）
3. 清理备份、叠加层、命令软链、PATH 初始化文件
4. 清理模块在自身目录之外留下的东西（`/data/adb/xcam/`、`/data/local/tmp/xcam-*`、
   `modules_update/` 暂存副本），并在 `/data/adb/service.d/` 留一个一次性脚本，
   下次开机确认残留清干净后自删

持久化属性（`persist.*`）的持久化值需下次重启才彻底清除，它只在开机早期可写。
模块已删除，下次开机不会再注入，属性自然回到原值。

---

## 十二、目录结构

```
xcam_no_slack/
├── module.prop                 模块声明
├── customize.sh                安装脚本（环境检测 + 生效检测 + 安装自检）
├── post-fs-data.sh             开机极早期注入属性（相机 HAL 起来之前）
├── service.sh                  开机后期：文件/thermal/叠加层/指纹/熔断
├── uninstall.sh                卸载自动还原
├── action.sh                   管理器操作按钮入口
├── diagnose.sh                 一键诊断
├── webroot/index.html          网页界面（KernelSU / APatch / KSUWebUI 打开）
├── config/
│   ├── xcam.conf               默认配置
│   ├── sensor-manual.list      手工指定 sensor 型号（MTK 拿不到型号时用）
│   ├── sensor-sizes.list       传感器尺寸表（型号反推依据）
│   ├── sensors.list            型号登记表
│   ├── night-floors.list       夜景阈值表
│   ├── apk-keys.list           相机 App 键名表
│   └── pipeline.list           相机算法管线节点表
├── assets/leica/               随包的两份徕卡 64³ LUT（leica_m9_64.bin / leica_m3_64.bin，各 786432 B）
├── profiles/                   档位（35 个，_base-qcom 是模板不算档位）
│   ├── safe-runtime/           默认档位
│   ├── perf-camera/
│   ├── soc-qcom-*/             10 个高通世代档
│   ├── soc-mtk-*/              6 个联发科世代档
│   ├── device-*/               机型专属
│   └── ...
├── system/
│   ├── bin/                    xcamctl / xcam-iso / xcam-night / xcam-libs
│   │                           / xcam-fw / xcam-scan / xcam-overlay / xcamweb
│   │                           / xcam_common.sh（公共函数）/ xcam_apply.sh（配置应用器）
│   └── etc/profile.d/xcam.sh   把命令加入 PATH
├── local/                      放自己的文件（换库源文件等）
├── run/                        运行时状态、备份、日志
│   ├── applied.conf            运行时覆盖值（优先级最高，自带档位说明）
│   ├── applied_props.txt       实际注入了哪些属性与原值（回滚依据）
│   ├── watermark.conf          水印样式（WM_PRESET/WM_POS/WM_SCALE/WM_MARGIN/WM_FIELDS，仅主动设置时生成）
│   └── state                   当前档位
```

模块包里不放任何说明文档，也没有 `docs/` 和 `tools/`。刷入输出预览与 reference
取证材料只留在源码树（`test/morpho-fields.sh` 要用其中一份 xml），`tools/` 里的
出包与分析脚本是 PC 端工具（pwsh / python / 7z），手机上一次也跑不起来。说明文档
全在项目仓库的 `project-docs/`：

| 文件 | 看什么 |
|---|---|
| `README.md` | 仓库首页说明 |
| `PROFILES.md` | 32 个档位分别改什么、什么机型用哪个 |
| `SUPPORTED.md` | 支持机型清单与平台串 |
| `KEYS.md` | 相机 App 与 CamX 的键名实证记录 |
| `FIRMWARE.md` | 固件取证与历代版本对照 |
| `LEICA.md` | 徕卡模式与影像技术拆解 |
| `CHANGELOG.md` | 完整更新日志 |
| `CODE-STYLE.txt` | 代码风格约定 |
| `STATE.md` | 项目当前进度与交接说明 |
| `TODO.md` | 还没做的事 |
| `ANALYSIS.md` | 库文件与竞品相机分析 |
| `PRD-*.md` | 各版本的问题清单与开发计划 |

三个配置文件的分工：

| 文件 | 作用 |
|---|---|
| `config/xcam.conf` | 默认值（出厂设置） |
| `run/applied.conf` | 运行时覆盖值，优先级最高，顶部自带档位选择说明 |
| `run/applied_props.txt` | 实际注入了哪些属性与原值 |
| `run/watermark.conf` | 徕卡水印样式（五键；不存在或坏值按默认，不被自动生成） |

改动一律走命令，会自动记账，方便精确回滚：

```sh
xcamctl set RISK_LEVEL file
xcamctl set DEBUG true
```

---

## 十三、常见问题

**刷了没感觉？**
先确认模块已启用（点操作按钮或 `xcamctl status`）。`safe-runtime` 档位的收益取决于
本机被厂商砍了多少，厂商默认已开多帧且算力充足的机器提升很小。

**操作按钮显示"已注入属性 0 条"？**
说明档位条目在本机都不适用。默认档用 `prop-set`，不存在也写，正常情况下应有十几条
生效。若为 0，把 `xcamctl status` 的输出发出来。

**相机打不开了？**
```sh
xcamctl rollback
```
连命令都跑不了时，创建 `disable` 文件后重启：
```sh
touch /data/adb/modules/xcam_no_slack/disable
```

**怎么知道改了哪些？**
```sh
xcamctl status      # 已注入属性条数与叠加层文件数
cat /data/adb/modules/xcam_no_slack/run/applied_props.txt   # 逐条明细与原值
```

**能提升进光量吗？** 不能，见 2.3。

**能换别的机型的相机库来提升画质吗？** 不能，而且会更差，见 2.1。

**系统更新后模块失效了？** 正常。系统更新会替换相机配置文件，`xcamctl check`
会重新检测，`xcamctl auto` 可重新选档应用。

**支持我的机型吗？** 按平台串匹配世代档，未收录机型一样能用，见
[`SUPPORTED.md`](project-docs/SUPPORTED.md)。

---

## 十四、构建与自测

```powershell
# 构建 zip（Windows）
.\build.ps1

# 全量自测
.\rust\check.ps1            # Rust 单元测试 + CLI 冒烟
.\test\syntax-check.ps1     # shell 静态守门（here-doc 配对 / 残留关键词 / 孤儿关键字）
.\test\check-scripts.ps1    # shell 静态检查（编码/换行/shebang/配对/权限/未定义函数）
.\test\lint-profiles.ps1    # 档位语法 + 继承环检测
.\test\verify-zip.ps1       # 包结构与默认安全性断言
```

`build.ps1` 在打包前自动跑 39 道门禁（并行执行，耗时随机器负载变化），任何一道
不过就中止打包。每道门禁的由来写在 `test/run-gates.ps1` 里，逐条对着真实事故。
日常改完想快一点可以用 `pwsh -File test/run-gates.ps1 -Fast`，只跑核心门约 15 秒；
出包一律走完整模式。

语法验证用真 bash（`D:\Git\bin\bash.exe -n`），与设备上 `sh -n` 的判据一致。
自制解析器容易误报，真 shell 才是准的，不需要为此刷机。

验证包（`dist/诊断包/统一验证.zip`）是门禁内部产物，不发给用户刷。

Rust 核心（`rust/xcamd/`）是并行的参考实现，负责机型识别、指纹、档位解析、备份
索引，零第三方依赖，只用 `std`。**模块运行不依赖它**：没有开关、代码里也没有调用
点，所以从 v1.2.2 起不再把二进制打进包里——源码留在 `rust/`，想自己编用
`rust/build-android.ps1`。

---

## 十五、免责

修改相机行为属于对系统组件的改写，可能出现相机闪退、取景黑屏、拍照偏色、
录像掉帧、系统更新后失效。

模块内置精确回滚与自动熔断，但没有任何自动机制能替代一份能用的备份。
出问题先跑 `sh diagnose.sh`，再 `xcamctl rollback`。

---

## 十六、更新日志

完整更新日志见 [CHANGELOG.md](project-docs/CHANGELOG.md)。
