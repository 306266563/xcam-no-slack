# 档位总览与逐项功能对照

本文对照 `profiles/*/overrides.list` 说明每个档位的配置项对应什么功能，以及档位之间的差异。单个档位的完整理由写在该档位 `overrides.list` 的头部注释里。

## 一、五个层次

档位分为五类能力，不是同一功能的不同强度。

| 层 | 档位 | 改什么 | 风险 | 默认 |
|---|---|---|---|---|
| 1 | `safe-runtime` | 只注入内存属性 | 零 | 装机默认 |
| 2 | `perf-camera` | 抬高 HAL 性能档（继承 `safe-runtime`） | 零，功耗与发热上升 | 关 |
| 3 | `soc-*` / `device-*` / `platform-*` | 属性加改厂商配置文件 | 低，不再是零 | 关 |
| 4 | `night-multiframe` | 改 morpho 多帧帧数 | 中，改成像策略 | 关 |
| 5 | `safe-defaults` | 跨平台保守兜底，只写已存在的键 | 零 | 兜底用 |

- 第 1、2 层只碰内存属性，重启即消失，不存在变砖路径。
- 第 3、4 层会写文件，改变厂商的成像策略，可能改差，需要 `RISK_LEVEL=file`。
- 第 5 层 `safe-defaults` 不是更强的档位，而是最弱的兜底：只在认不出机型时使用，只写本机已有的属性，不编造键名。

`perf-camera` 的 `base` 指向 `safe-runtime`，应用时先跑第 1 层的 11 条，再跑自己的 4 条性能项。它只维护第 1 层没有的部分，不复制完整清单。

下表数字是档位自身文件里的生效条目数，不含继承。带继承的档位实际应用的是自身加全部祖先，例如 `device-polaris` 自身 1 条，加 `soc-qcom-845`（0 条）与 `_base-qcom`（19 条），实际生效 20 条。

## 二、条目格式（5 种指令）

| 指令 | 写法 | 功能 | 门控 |
|---|---|---|---|
| `prop` | `prop\|键\|值` | 注入属性，不存在也写 | `ENABLE_PROPS` |
| `prop-set` | `prop-set\|键\|值` | 同上，当前两种等价 | `ENABLE_PROPS` |
| `prop-if-exists` | `prop-if-exists\|键\|值` | 本机已有该键才写，没有就跳过 | `ENABLE_PROPS` |
| `file` | `file\|目录\|文件名\|键\|值` | 就地改厂商配置，改前备份、原子替换 | `ENABLE_XML` 且 `RISK_LEVEL≠safe` |
| `xml-floor-auto` | `xml-floor-auto\|标签\|auto` | 抬高 morpho 的标签值，只抬高不降低 | `RISK_LEVEL≠safe` |

以下三种指令当前没有任何档位使用，属于第 5 层能力，仅清单存档：

| 指令 | 功能 | 门控 |
|---|---|---|
| `add` | 把模块 `local/` 里的文件装到目标目录 | `ENABLE_LIB` 且 `RISK_LEVEL≠safe` |
| `copy` | 直接复制单个文件，高风险 | 同上 |
| `raw` | 逃生舱，默认被忽略 | 安全策略 |

`prop`、`prop-set`、`prop-if-exists` 的选择依据：

```
键名有公开依据，且是相机 HAL 自己去读的键
   （persist.vendor.camera.*）      → prop-set
       这些键本来就不在系统属性里，prop-if-exists 会永远不写

键名没有公开清单（典型是联发科 MTK）  → prop-if-exists
       不编造键名，本机没有就跳过
```

## 三、继承机制

`profiles/<名字>/base` 写一个父档位名，父档位先执行，本档位再覆盖上去。

```
device-polaris  → soc-qcom-845  → _base-qcom
device-alioth   → soc-qcom-870  → _base-qcom
device-dada     → soc-qcom-8elite → _base-qcom
device-xaga     → soc-mtk-d8100 → soc-mtk-d8xxx → platform-mtk → safe-defaults
device-songyuan → soc-qcom-8elite-gen5 → _base-qcom
soc-mtk-d6xxx / d9000 / d9200 / d9300 → platform-mtk → safe-defaults
```

有环检测：A→B→A 会被忽略并警告。`RUN` 时 `_XC_DEPTH` 递增，父档位先应用。

自动选档优先级：

```
device-<代号>  →  soc-<世代>  →  platform-<平台>  →  safe-defaults
```

安装时若 `profiles/safe-runtime` 存在，`customize.sh` 直接使用 `safe-runtime`，不走上面的自动链，因为它要求全机型通用且无变砖风险。要用第 3 层需自行执行 `xcamctl apply soc-<世代>`。

## 四、逐档位说明

### 第 1 层 · safe-runtime（零风险，装机默认，11 条）

| 组 | 条目 | 对应功能 |
|---|---|---|
| 1 | `logVerboseMask` / `logPerfInfoMask` / `logInfoMask` = `0x0`，`enableFPSLog`=`FALSE` | 关闭相机 HAL 的日志与统计，省 CPU 与 IO，多帧连拍不易掉帧 |
| 2 | `overrideEnableMFNR`=`1` | 尝试打开多帧降噪，不保证生效，见下方说明 |
| 3 | `disablePDAF`=`0`，`af.depthfocus`=`1` | 固定对焦链状态，防止被其它魔改包改坏导致失焦 |
| 4 | `imageDumpMask`=`0x0`，`autoImageDump`/`offlineImageDumpOnly`/`reprocessDump`=`0` | 清掉残留调试 dump，避免持续往 `/data` 写 RAW 拖慢 IO |

不含 `file|` 条目、HDR/ADRC 开关、usecase/sensor mode 强制，那些有策略风险。

`overrideEnableMFNR` 的生效范围：

该键是 HAL 层属性，「本次会话是否开多帧」的决定权在相机 App 手里。App 创建拍照会话时会显式传 `org.codeaurora.qcamera3.sessionParameters.enableMFNR`（从 APK 提取到的真实字面量），可能覆盖 HAL 属性的效果。见 `KEYS.md` 第一节。

| 情况 | 属性是否有效 |
|---|---|
| App 没传 `enableMFNR`，走 HAL 默认 | 可能生效 |
| App 显式传了 `enableMFNR=0` | 被会话参数覆盖 |
| App 显式传了 `enableMFNR=1` | 本来就开着，写入无变化 |

该键只能算可能生效。可靠的降噪抓手是 morpho XML（`night-multiframe` 档位走这条路径），那是 Morpho 低光算法库自己读的配置文件，不经过 App 的会话参数。

### 第 2 层 · perf-camera（进取，4 条 + 继承 11 条）

`base` 指向 `safe-runtime`，只写第 1 层没有的性能项：

| 内容 | 键 |
|---|---|
| 相机 HAL 性能档位 | `persist.vendor.camera.perf.mode` / `.performance.mode` / `.highperf`、`vendor.camera.perf.level` |

四条都走 `prop-if-exists`，本机没有对应键就跳过。

代价是功耗与发热上升。888 这类本来就热的机型慎用，过热会让管线降频，反而更差；845 这类老机型算力紧张，收益最明显但也最容易热。

### 第 3 层 · soc-* / device-* / platform-*

这一层的 `soc-*` 档位生效条目都是 0 条，属于设计而非缺失。它们承载本世代的说明，并提供默认关闭的逐条验证区。实际生效内容来自继承的 `_base-qcom`（19 条）或 `platform-mtk`（4 条）。

#### _base-qcom（高通基底，19 条，所有 soc-qcom-* 继承）

| 技术 | 条目 | 对应功能 |
|---|---|---|
| ① 降 HAL 开销 | 3 条日志 + `disablePDAF` | 同 `safe-runtime` 第 1、3 组 |
| ② 多帧降噪 | `overrideEnableMFNR`=`1` | 同 `safe-runtime` 第 2 组，同样不保证生效 |
| ③ 管线性能 | `perf.mode`/`performance.mode`/`highperf`=`1`，`perf.level`=`2` | 同第 2 层 |
| 附带 | 4 条 dump 清零 | 同 `safe-runtime` 第 4 组 |
| EIS（高通专属） | `eisv2enable`/`eisv3enable`=`1` | 硬件防抖开关，与画质无关 |
| file 层 | `numPCRsBeforeStreamOn`=`1` | stream on 前多跑 1 帧，曝光与白平衡更稳，代价是首帧延迟加 1 帧 |
| file 层 | `statsProcessingSkipFactor`=`1` | 3A 每帧都收敛，避免曝光忽明忽暗造成的发灰 |

最后 4 条 `file|` 在 `RISK_LEVEL=safe` 时整条跳过，属性项不受影响。

#### platform-mtk（联发科，4 条）

MTK 与高通的根本区别在于画质参数编译进 `.so` 与闭源 `dwp`，从外部改不了。这一档不声明任何 `file|`，只做保守的已存在键注入。`platform-mtk` 继承 `safe-defaults`，所以除自己的 4 条外还带 5 条兜底项。

#### platform-qcom（高通，10 条）

没有 `base`，是独立顶层档，在自动选档链里排在 `soc-<世代>` 之后，只有认不出世代时才会被选到。

| 内容 | 条目 |
|---|---|
| `file|` 4 条 | `numPCRsBeforeStreamOn`、`statsProcessingSkipFactor`（各 `vendor` 与 `odm` 两份） |
| `prop|` 6 条 | EIS v2/v3 开关、`disablePDAF`、3 条日志掩码 |

它用的是 `prop|` 而不是 `prop-set|`。两者当前实现等价。

#### soc-qcom-845/855/870/888/8gen1/8gen2/8gen3/8elite/8elite-gen5/8elite-gen6

生效条目 0 条。每档提供世代特点说明和一个默认注释掉的逐条验证区：

| 验证项 | 内容 | 风险提示 |
|---|---|---|
| [1] 零延迟快门 | `overrideDisableZSL`=`0` | 部分平台 ZSL 与 MFNR 互斥，先只开一个 |
| [2] EIS 边距 | `eisv2margin`/`eisv3margin`=`0.3` | 与成像质量无关，只影响裁切与防抖 |
| [3] AdvancedCameraUsecase | `overrideUseAdvancedUsecase`=`1` | 改动面最大，可能直接黑屏或闪退 |

#### soc-mtk-*（d6xxx / d8100 / d8xxx / d9000 / d9200 / d9300）

生效条目 0 条，只有世代说明。原因同上，MTK 参数改不了。

#### device-*（5 个机型档）

| 档位 | 继承 | 自身条目 | 合并后 | 说明 |
|---|---|---|---|---|
| `device-polaris` | `soc-qcom-845` | 1 | 20 | MIX 2S，唯一有实测数据的机型 |
| `device-alioth` | `soc-qcom-870` | 1 | 20 | K40 |
| `device-dada` | `soc-qcom-8elite` | 0 | 19 | 小米 15 |
| `device-xaga` | `soc-mtk-d8100` | 7 | 16 | Redmi Note 11T Pro |
| `device-songyuan` | `soc-qcom-8elite-gen5` | 0 | 19 | REDMI K100 Pro Max，四摄，型号存十六进制代号 |

#### qcom-3a-dump（显式诊断，14 条，不默认启用）

继承 `soc-qcom-8elite`，只面向需要 3A 落盘排查的 sm8750 设备。自身 14 条 file 指令：恢复 `enable3ADebugData`、`enable3ADebugDataCustomFilter`、`enablePostCustomized3ADebugData` 为 TRUE，并把 AEC/AF/AFD/AWB 四个 debugDataSize 恢复到原厂量，vendor/odm 各一份。依据是 dada/haotian 原厂配置，未在本轮真机验证；有写盘与 I/O 成本，不是画质档。`enableTuningMetadata`、`dumpDebugDataEveryProcessResult` 只有旧 TODO 提名，留注释候选。用法见该档 README。

### 第 4 层 · night-multiframe（实验档，14 条）

唯一改成像策略而不是运行条件的档位。共 14 条，按摄像头分四组，组内四项指标各一条：

| 摄像头 | 条目数 | 指标 |
|---|---|---|
| 主摄 | 4 | `mergenumber`、`y_nr_level`、`sharpness`、`spike_noise_level` |
| 超广角 | 4 | 同上 |
| 长焦 | 4 | 同上，`sharpness` 值为 25 |
| 前置 | 2 | `mergenumber`、`spike_noise_level` |

指令写法是 `xml-floor-auto|标签|最小值[|范围]`，范围可取 `主摄`、`超广角`、`长焦`、`前置`、具体摄像头 ID 或 `all`。最小值写 `auto` 时从 `config/night-floors.list` 查下限。

它改的是 `/vendor/lib/camera/components/etc/morpho_lowlight*.xml`：

```xml
<device name="polaris"><camera id="0"><iso value="300">
    <mergenumber>1</mergenumber>   ← 合成帧数（本档位抬高它）
    <y_nr_level>1</y_nr_level>     ← 亮度降噪档位（本档位抬高它）
```

与其它档位的三点区别：

1. 覆盖全部摄像头，不只主摄。`xml-floor-auto` 只按 `<device name="机型">` 分界，不区分 `<camera id="N">`，配合只抬高不降低，效果天然正确。
2. 不写死文件名。运行时用 `xc_morpho_find_all` 发现本机所有同族配置，叫 `4.0` 还是 `5.0`、有几份都能覆盖。早期写死 `morpho_lowlight4.0.xml`，只对 MIX 2S 有效。
3. 取值来自 `config/night-floors.list`，不写死。只有 polaris 是实测，其余世代是推断，无数据的世代标记为不动。

实验档默认不启用，需要实拍 A/B 对比才能下结论。

### 兜底 · safe-defaults（5 条，最保守）

它不是更安全版本的 `safe-runtime`，而是最弱的一层：

| 区别 | `safe-defaults` | `safe-runtime` |
|---|---|---|
| 指令 | 全部 `prop-if-exists`（5 条） | `prop-set`（11 条） |
| 键不存在时 | 跳过，什么都不写 | 写入（resetprop -n） |
| 定位 | 认不出机型时的兜底 | 装机默认档 |
| 内容 | 3 条日志 + PDAF + 深度对焦 | 日志 + 性能 + MFNR + 对焦 + dump |

`safe-defaults` 里已不再有高通的 `camxoverridesettings` 与 EIS 条目，那些已上移到 `_base-qcom`，只由 `soc-qcom-*` 继承。早期这些内容放在 `safe-defaults`，而 `platform-mtk` 继承它，结果联发科机型也去声明一个高通专属的文件。

## 五、选档

| 需求 | 用哪个 | 命令 |
|---|---|---|
| 只要稳 | `safe-runtime`（默认） | 已经是，`xcamctl status` 确认 |
| 性能有余量，想要更好的夜景 | `perf-camera` | `xcamctl apply perf-camera` |
| 想碰真正的成像策略 | `soc-<世代>` 或 `device-<代号>` | 见下 |
| 想试多帧 | `night-multiframe` | 见下 |
| 只诊断，不改任何东西 | `safe-runtime` + `xcamctl night` / `cams` | — |
| sm8750 需要 3A 数据落盘排查 | `qcom-3a-dump`（显式诊断，需放开 file 门控） | `xcamctl set RISK_LEVEL file` 后 `xcamctl apply qcom-3a-dump` |

第 3 层的完整流程：

```sh
xcamctl profiles            # 列出档位
xcamctl scan keys           # 确认键在本机真实存在，写入不存在的键会静默失效
xcamctl set RISK_LEVEL file # 放开文件门控，否则 file| 全被跳过
xcamctl apply soc-qcom-845  # 换成对应世代
xcamctl overlay build       # 只读分区需要生成叠加层
# 重启
xcamctl rollback            # 不满意就全撤
```

第 3 层 `soc-*` 档位默认生效 0 条，改动要生效需满足其一：`RISK_LEVEL` 设为 `file`，否则 `file|` 整条跳过；或手动放开该档位里注释掉的逐条验证区。改了不生效好过改了不知道改了什么。

## 六、回退

| 层 | 退回方式 | 是否重启 |
|---|---|---|
| `safe-runtime` / `perf-camera` | `xcamctl disable` 或 `xcamctl rollback` | 否，属性立即恢复 |
| `soc-*` / `device-*`（属性部分） | `xcamctl rollback` | 否 |
| `soc-*` / `device-*`（`file|` 部分） | `xcamctl rollback` | 可能需要（叠加层） |
| `night-multiframe` | `xcamctl rollback` | 可能需要 |
| 命令都跑不了 | `touch /data/adb/modules/xcam_no_slack/disable` 后重启 | 是 |
| 彻底卸载 | 管理器里卸载，`uninstall.sh` 自动还原 | 是 |

改文件前自动备份到 `run/backup/<时间戳>/`，写入走临时文件加原子替换，改后自检（文件不能变 0 字节），自检不过自动还原。

## 附：全档位清单（以 `profiles/` 目录为准，旧统计已过时）

数字是 `overrides.list` 里生效的指令条数，不含注释。

```
安全档（只写内存）
  safe-runtime        11 条   装机默认
  safe-defaults        5 条   兜底，全 prop-if-exists
  perf-camera          4 条   进取，继承 safe-runtime，功耗与发热上升
  fast-camera         51 条   快门就绪提速，关掉 ZSL 之外的日志与 dump 开销

平台/世代档
  _base-qcom          19 条   soc-qcom-* 的父档（模板，不算档位）
  platform-qcom       10 条
  platform-mtk         4 条   soc-mtk-* 的父档
  soc-qcom-845 … 8elite-gen6  0 条（说明 + 验证区）
  soc-mtk-d6xxx … d9300       0 条（说明）

机型档
  device-polaris       1 条   MIX 2S，唯一有实测
  device-alioth        1 条   K40
  device-dada          0 条   小米 15
  device-xaga          7 条   Redmi Note 11T Pro
  device-songyuan      0 条   REDMI K100 Pro Max

调优档（按需手动开）
  perf-thermal         4 条   抬高相机场景 CPU 降频阈值，面向拍照
  video-stable         9 条   录像专用的降频点与日志开关，面向长视频
  perf-thread         12 条   抬高相机 HAL 线程优先级
  mtk-liveview         4 条   MTK 取景画面叠加实时参数，诊断用
  qcom-3a-dump        14 条   sm8750 3A 数据落盘，显式诊断、未真机验证

实验档
  night-multiframe    14 条   改 morpho 多帧帧数
```

统计口径：`grep -vcE '^\s*(#|$)' profiles/<名字>/overrides.list`。
