# 档位总览与逐项功能对照

> 这份文档回答两个问题：
> **① 档位里每条配置到底对应什么功能？**
> **② 这些档位之间到底有什么区别？**
>
> 每一行都对着实际文件核对过（`profiles/*/overrides.list`）。
> 想看某个档位的完整理由，看它自己的 `overrides.list` 头部注释。

---

## 一、一句话看清五个层次

档位不是"同一个东西的不同强度"，而是**五类能力完全不同的东西**。

| 层 | 档位 | 改什么 | 风险 | 默认 |
|---|---|---|---|---|
| **1** | `safe-runtime` | 只注入内存属性 | **零** | ★ **装机默认** |
| **2** | `perf-camera` | 抬高 HAL 性能档（继承 `safe-runtime`） | 零（功耗/发热上升） | 关 |
| **3** | `soc-*` / `device-*` / `platform-*` | 属性 **+ 改厂商配置文件** | 低（不再是零） | 关 |
| **4** | `night-multiframe` | 改 morpho 多帧帧数 | 中（改成像策略） | 关 |
| **5** | `safe-defaults` | 跨平台保守兜底（只写已存在的键） | **零** | 兜底用 |

**关键区别一句话**：

- **第 1、2 层**：只碰**内存属性** → 重启即消失，物理上不可能变砖。
- **第 3、4 层**：会**写文件** → 改变厂商的成像策略，可能改差，需要 `RISK_LEVEL=file`。
- **第 5 层**（`safe-defaults`）：不是"更强的档位"，而是**最弱的兜底** ——
  只在认不出机型时用，只写本机**已经存在**的属性，一个键都不编造。

> **第 2 层继承第 1 层**：`perf-camera` 的 `base` 写的是 `safe-runtime`，
> 应用时先跑第 1 层的 11 条，再跑自己的 4 条性能项。所以它只需要维护
> "第 1 层没有的那部分"，不用抄一份完整清单。

> ⚠ **本表数字是"自己文件里的生效条目数"，不是合并后总数。** 带继承的档位实际应用的是
> 自己 + 全部祖先。例：`device-polaris` 自己 5 条，加 `soc-qcom-845`（0 条）
> 与 `_base-qcom`（19 条）→ 实际生效 24 条。

---

## 二、条目格式速查（5 种指令）

| 指令 | 写法 | 功能 | 门控 |
|---|---|---|---|
| `prop` | `prop\|键\|值` | 注入属性，**不存在也写** | `ENABLE_PROPS` |
| `prop-set` | `prop-set\|键\|值` | 同上（当前两种等价） | `ENABLE_PROPS` |
| `prop-if-exists` | `prop-if-exists\|键\|值` | **本机已有该键才写**，没有就跳过 | `ENABLE_PROPS` |
| `file` | `file\|目录\|文件名\|键\|值` | 就地改厂商配置（改前备份、原子替换） | `ENABLE_XML` **且** `RISK_LEVEL≠safe` |
| `xml-floor-auto` | `xml-floor-auto\|标签\|auto` | 抬高 morpho 的 `<标签>`，**只抬高不降低** | `RISK_LEVEL≠safe` |

还有两种本仓库当前**没有任何档位使用**（属于第 5 层能力，仅清单存档）：

| 指令 | 功能 | 门控 |
|---|---|---|
| `add` | 把模块 `local/` 里的文件装到目标目录 | `ENABLE_LIB` 且 `RISK_LEVEL≠safe` |
| `copy` | 直接复制单个文件（高风险） | 同上 |
| `raw` | 逃生舱，**默认被忽略** | 安全策略 |

**`prop` / `prop-set` / `prop-if-exists` 到底怎么选**（这是最容易搞错的地方）：

```
键名有公开依据，且是相机 HAL 自己去读的键
   （persist.vendor.camera.*）      → prop-set
       理由：这些键本来就不在系统属性里，用 prop-if-exists 会永远不写

键名没有公开清单（典型是联发科 MTK）  → prop-if-exists
       理由：不编造键名，本机没有就跳过
```

---

## 三、继承机制

`profiles/<名字>/base` 里写**一个父档位名**，父档位先执行，本档位再覆盖上去。

```
device-polaris ──→ soc-qcom-845 ──→ _base-qcom
device-alioth  ──→ soc-qcom-870 ──→ _base-qcom
device-dada    ──→ soc-qcom-8elite ─→ _base-qcom
device-xaga    ──→ soc-mtk-d8100 ──→ soc-mtk-d8xxx ──→ platform-mtk ──→ safe-defaults
device-songyuan ──→ soc-qcom-8elite-gen5 ──→ _base-qcom
soc-mtk-d6xxx / d9000 / d9200 / d9300 ──→ platform-mtk ──→ safe-defaults
```

- 有环检测（A→B→A 会被忽略并警告）。
- `RUN` 时 `_XC_DEPTH` 递增，父档位先应用。

### 自动选档优先级

```
device-<代号>  →  soc-<世代>  →  platform-<平台>  →  safe-defaults
```

⚠ 安装时若 `profiles/safe-runtime` 存在，`customize.sh` 会**直接用 `safe-runtime`**，
不走上面这条自动链 —— 因为它要求"全机型通用 + 无变砖风险"。
想要第 3 层必须自己 `xcamctl apply soc-<世代>`。

---

## 四、逐档位说明

### 第 1 层 · `safe-runtime`（零风险 · 装机默认 · 11 条）

| 组 | 条目 | 对应功能 |
|---|---|---|
| 1 | `logVerboseMask` / `logPerfInfoMask` / `logInfoMask` = `0x0`，`enableFPSLog`=`FALSE` | 关掉相机 HAL 的日志与统计 → 省 CPU/IO → 多帧连拍更不容易掉帧 |
| 2 | `overrideEnableMFNR`=`1` | 尝试打开多帧降噪（MFNR）—— ⚠ **不一定生效**，见下方说明 |
| 3 | `disablePDAF`=`0`，`af.depthfocus`=`1` | 固定对焦链状态，防止被别的魔改包改坏导致失焦 |
| 4 | `imageDumpMask`=`0x0`，`autoImageDump`/`offlineImageDumpOnly`/`reprocessDump`=`0` | 清掉残留的调试 dump（否则一直往 `/data` 写 RAW，拖慢 IO） |

**刻意不含**：`file|` 条目、HDR/ADRC 开关、usecase/sensor mode 强制 —— 那些有策略风险。

> ⚠ **关于 `overrideEnableMFNR` 的诚实说明（很重要）**
>
> 它是 **HAL 层属性**，而"这次会话开不开多帧"的真正决定权在**相机 App** 手里：
> App 创建拍照会话时会显式传
> `org.codeaurora.qcamera3.sessionParameters.enableMFNR`（从 APK 里提取到的真实字面量），
> **很可能覆盖** HAL 属性的效果。见 `KEYS.md` 第一节。
>
> | 情况 | 属性是否有效 |
> |---|---|
> | App 没传 `enableMFNR`（走 HAL 默认） | ✅ 可能生效 |
> | App 显式传了 `enableMFNR=0` | ❌ 被会话参数覆盖 |
> | App 显式传了 `enableMFNR=1` | ➖ 本来就开着，写了无变化 |
>
> **所以它只能算"可能生效，不保证"。**
> 真正可靠的降噪抓手是 **morpho XML**（`night-multiframe` 档位走的路径）——
> 那是 Morpho 低光算法库自己读的配置文件，不经过 App 的会话参数。

### 第 2 层 · `perf-camera`（进取 · 4 条 + 继承 11 条）

`base` 指向 `safe-runtime`，只写第 1 层没有的性能项：

| 内容 | 键 |
|---|---|
| 相机 HAL 性能档位 | `persist.vendor.camera.perf.mode` / `.performance.mode` / `.highperf`、`vendor.camera.perf.level` |

四条都走 `prop-if-exists`，本机没有对应键就跳过。

**代价**：功耗与发热上升。实测提示 ——
888 这类本来就热的机型**慎用**（过热会让管线降频，反而更差）；
845 这类老机型算力紧张，收益相对最明显但也最容易热。

### 第 3 层 · `soc-*` / `device-*` / `platform-*`

**这一层的 `soc-*` 档位生效条目全是 0 条 —— 这是设计，不是缺失。**
它们的作用是：①承载"本世代特点"的说明；②提供**默认关闭**的逐条验证区。
真正生效的内容来自它们继承的 `_base-qcom`（19 条）或 `platform-mtk`（4 条）。

#### `_base-qcom`（高通基底 · 19 条 · 所有 `soc-qcom-*` 都继承）

| 技术 | 条目 | 对应功能 |
|---|---|---|
| ① 降 HAL 开销 | 3 条日志 + `disablePDAF` | 同 `safe-runtime` 第 1、3 组 |
| 2 | `overrideEnableMFNR`=`1` | 同 `safe-runtime` 第 2 组（⚠ 同样不一定生效） |
| ③ 管线性能 | `perf.mode`/`performance.mode`/`highperf`=`1`，`perf.level`=`2` | 同第 2 层 |
| 附带 | 4 条 dump 清零 | 同 `safe-runtime` 第 4 组 |
| EIS（高通专属） | `eisv2enable`/`eisv3enable`=`1` | 硬件防抖开关（与画质无关） |
| **`file` 层** | `numPCRsBeforeStreamOn`=`1` | stream on 前多跑 1 帧 → 曝光/白平衡更稳（代价：首帧延迟 +1 帧） |
| **`file` 层** | `statsProcessingSkipFactor`=`1` | 3A 每帧都收敛 → 避免曝光忽明忽暗造成的"发灰" |

> ⚠ 最后 4 条 `file|` 在 `RISK_LEVEL=safe` 时**整条跳过**，上面的属性项不受影响。

#### `platform-mtk`（联发科 · 4 条）

MTK 与高通的根本区别：**MTK 的画质参数编译进 `.so` 与闭源 `dwp` 里，从外部改不了**。
所以这一档不声明任何 `file|`，只做保守的已存在键注入。
`platform-mtk` **继承 `safe-defaults`**（所以它的 4 条之外还带 5 条兜底项）。

#### `platform-qcom`（高通 · 10 条）

**没有 `base`，是独立顶层档** —— 自动选档链里排在 `soc-<世代>` **之后**，
所以只有认不出世代时才会被选到。

| 内容 | 条目 |
|---|---|
| `file|` 4 条 | `numPCRsBeforeStreamOn`、`statsProcessingSkipFactor`（各 `vendor` + `odm` 两份） |
| `prop|` 6 条 | EIS v2/v3 开关、`disablePDAF`、3 条日志掩码 |

> ⚠ 它用的是 `prop|`（不是 `prop-set|`）。两者当前实现等价，但别被写法差异误导。

#### `soc-qcom-845/855/870/888/8gen1/8gen2/8gen3/8elite/8elite-gen5/gen6`

生效条目 **0 条**。每档提供"世代特点"说明 + 一个**默认注释掉的逐条验证区**：

| 验证项 | 内容 | 风险提示 |
|---|---|---|
| `[1]` 零延迟快门 | `overrideDisableZSL`=`0` | ⚠ 部分平台 ZSL 与 MFNR 互斥，先只开一个 |
| `[2]` EIS 边距 | `eisv2margin`/`eisv3margin`=`0.3` | 与成像质量无关，只影响裁切/防抖 |
| `[3]` AdvancedCameraUsecase | `overrideUseAdvancedUsecase`=`1` | ⚠ **改动面最大，可能直接黑屏/闪退** |

#### `soc-mtk-*`（d6xxx / d8100 / d8xxx / d9000 / d9200 / d9300）

生效条目 **0 条**，只有世代说明。原因同上：MTK 参数改不了。

#### `device-*`（5 个机型档）

| 档位 | 继承 | 生效条目 | 说明 |
|---|---|---|---|
| `device-polaris` | `soc-qcom-845` | 5 | MIX 2S（唯一有实测数据的机型） |
| `device-alioth` | `soc-qcom-870` | 11 | K40 |
| `device-dada` | `soc-qcom-8elite` | 3 | 小米 15 |
| `device-xaga` | `soc-mtk-d8100` | 9 | Redmi Note 11T Pro |
| `device-songyuan` | `soc-qcom-8elite-gen5` | 0 | REDMI K100 Pro Max（四摄，型号存十六进制代号） |

### 第 4 层 · `night-multiframe`（实验档 · 2 条）

**这是唯一会改"成像策略"而不是"运行条件"的档位。**

| 条目 | 对应功能 |
|---|---|
| `xml-floor-auto\|mergenumber\|auto` | 抬高多帧合成帧数（下限查 `config/night-floors.list`） |
| `xml-floor-auto\|y_nr_level\|auto` | 抬高亮度降噪档位（同上） |

它改的是 `/vendor/lib/camera/components/etc/morpho_lowlight*.xml`：

```xml
<device name="polaris"><camera id="0"><iso value="300">
    <mergenumber>1</mergenumber>   ← 合成帧数（本档位抬高它）
    <y_nr_level>1</y_nr_level>     ← 亮度降噪档位（本档位抬高它）
```

**和别的档位的三点关键区别**：

1. **覆盖全部摄像头**，不只主摄 —— `xml-floor-auto` 只按 `<device name="机型">` 分界，
   不区分 `<camera id="N">`。配合"只抬高不降低"，效果天然正确。
2. **不写死文件名** —— 运行时用 `xc_morpho_find_all` 发现本机所有同族配置，
   所以叫 `4.0` 还是 `5.0`、有几份，都能覆盖（早期写死 `morpho_lowlight4.0.xml`，只对 MIX 2S 有效）。
3. **取值来自 `config/night-floors.list`，不是写死的** —— 只有 polaris 是【实测】，
   其余世代是【推断】，没数据的世代标记为【不动】。

> ⚠ 实验档，默认不启用。**必须实拍 A/B 对比才能下结论**，不能看参数就说有效。

### 兜底 · `safe-defaults`（5 条 · 最保守）

**它不是"更安全版本的 safe-runtime"，而是最弱的一层**：

| 区别 | `safe-defaults` | `safe-runtime` |
|---|---|---|
| 指令 | **全部 `prop-if-exists`**（5 条） | `prop-set`（14 条） |
| 键不存在时 | **跳过，什么都不写** | 写入（resetprop -n） |
| 定位 | 认不出机型时的兜底 | 装机默认档 |
| 内容 | 3 条日志 + PDAF + 深度对焦 | 日志 + 性能 + MFNR + 对焦 + dump |

⚠ `safe-defaults` 里**已经不再有**高通的 `camxoverridesettings` 与 EIS 条目 ——
那些已上移到 `_base-qcom`（只由 `soc-qcom-*` 继承）。
真实修过的 bug：早期这些内容放在 `safe-defaults`，而 `platform-mtk` 继承它，
**结果联发科机型也去声明一个高通专属的文件**。

---

## 五、怎么选（决策表）

| 你的情况 | 用哪个 | 命令 |
|---|---|---|
| 我只要稳，别找麻烦 | `safe-runtime`（默认） | 已经是了，`xcamctl status` 确认 |
| 机器性能有余量，想要更好的夜景 | `perf-camera` | `xcamctl apply perf-camera` |
| 我想碰真正的成像策略 | `soc-<世代>` 或 `device-<代号>` | 见下 |
| 我想试多帧（实验性） | `night-multiframe` | 见下 |
| 只想诊断，不想改任何东西 | `safe-runtime` + 只看 `xcamctl night`/`cams` | — |

第 3 层的完整流程：

```sh
xcamctl profiles            # 先看有哪些档位
xcamctl scan keys           # 确认键在你机器上真实存在（写了不存在的键会静默失效）
xcamctl set RISK_LEVEL file # 放开文件门控（必须，否则 file| 全被跳过）
xcamctl apply soc-qcom-845  # 换成你的世代
xcamctl overlay build       # 只读分区需要生成叠加层
# 重启
xcamctl rollback            # 不满意就全撤
```

### 一个必须知道的现实

**第 3 层 `soc-*` 档位默认生效 0 条。** 想让改动真的发生，要：

1. `RISK_LEVEL` 设为 `file`（否则 `file|` 整条跳过）
2. 或者手动放开该档位里注释掉的"逐条验证区"

这是刻意的：**改了不生效，好过改了不知道改了什么。**

---

## 六、安全性对照（出问题怎么退）

| 层 | 退回方式 | 是否需要重启 |
|---|---|---|
| `safe-runtime` / `perf-camera` | `xcamctl disable` 或 `xcamctl rollback` | 否，属性立即恢复 |
| `soc-*` / `device-*`（属性部分） | `xcamctl rollback` | 否 |
| `soc-*` / `device-*`（`file|` 部分） | `xcamctl rollback` | 可能需要（叠加层） |
| `night-multiframe` | `xcamctl rollback` | 可能需要 |
| 命令都跑不了 | `touch /data/adb/modules/xcam_no_slack/disable` 后重启 | 是 |
| 彻底卸载 | 管理器里卸载（`uninstall.sh` 自动还原） | 是 |

改文件前一律自动备份到 `run/backup/<时间戳>/`，写入走临时文件 + 原子替换，
改后自检（文件不能变 0 字节），自检不过自动还原。

---

## 附：全档位清单（32 个 + 1 个模板）

数字是 `overrides.list` 里真正生效的指令条数，不含注释。

```
安全档（只写内存）
  safe-runtime        11 条   ★ 装机默认
  safe-defaults        5 条   兜底（全 prop-if-exists）
  perf-camera          4 条   进取（继承 safe-runtime，功耗/发热上升）
  fast-camera         33 条   快门就绪提速（关 ZSL 之外的日志与 dump 开销）

平台/世代档
  _base-qcom          19 条   ← soc-qcom-* 的父档（模板，不算档位）
  platform-qcom       10 条
  platform-mtk         4 条   ← soc-mtk-* 的父档
  soc-qcom-845 … 8elite-gen6  0 条（说明 + 验证区）
  soc-mtk-d6xxx … d9300       0 条（说明）

机型档
  device-polaris       1 条   MIX 2S（唯一有实测）
  device-alioth        1 条   K40
  device-dada          0 条   小米 15
  device-xaga          7 条   Redmi Note 11T Pro
  device-songyuan      0 条   REDMI K100 Pro Max

调优档（按需手动开）
  perf-thermal         4 条   抬高相机场景 CPU 降频阈值（面向拍照）
  video-stable         9 条   录像专用的降频点与日志开关（面向长视频）
  perf-thread         12 条   抬高相机 HAL 线程优先级
  mtk-liveview         4 条   MTK：取景画面叠加实时参数（诊断用）

实验档
  night-multiframe    14 条   改 morpho 多帧帧数
```

统计口径：`grep -vcE '^\s*(#|$)' profiles/<名字>/overrides.list`。
