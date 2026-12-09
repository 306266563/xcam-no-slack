# 二进制与竞品分析

库文件与竞品相机的对照分析。原 BINARY-ANALYSIS.md / GCAM-ANALYSIS.md 并入本文件。


---

## 二进制分析

（原文件 BINARY-ANALYSIS.md，已并入本文件）

## 四个相机底层文件：能不能改，改了有没有用

> 结论先行：**三个文件里只有 `com.qti.tuned.*.bin` 的修改真正影响画质，
> 但它没有 schema；而 `CAMERA_ICP.elf` 虽然可读性极高，改它却改不了画质。**
>
> 这份文档的每一项都是**从固件实物里读出来的**，不是推测。
> 分析工具：`tools/bootinfo.py`、7-Zip、以及下面的结构分析脚本。

---

### 零、先理解这三者的分工（这是关键）

从 `CAMERA_ICP.elf` 的符号表里读出的实证：

```
BPS_ABF_LUT_PROGRAM              自适应贝叶斯滤波（亮度降噪）
BPS_HNR_LUT_PROGRAM              色度降噪
BPS_GTM_LUT_PROGRAM              全局色调映射（HDR）
BPS_GLUT_LUT_PROGRAM             伽马
BPS_LENS_ROLLOFF_LUT_PROGRAM     镜头暗角补偿
BPS_BPC_PDPC_LUT_PROGRAM         坏点 / 相位检测点校正
BPS_GIC_LUT_PROGRAM              绿平衡校正
BPS_LINEARIZATION_LUT_PROGRAM    线性化
BPS_COLOR_CORRECT_MODULE_CFG     色彩校正
BPS_COLOR_XFORM_MODULE_CFG       色彩变换
```

**全部以 `_LUT_PROGRAM` 结尾** —— 说明这些硬件块是 **LUT（查找表）驱动**的。

所以三者的分工是：

| 层 | 文件 | 职责 | 类比 |
|---|---|---|---|
| 固件 | `CAMERA_ICP.elf` | **怎么用表** —— 编程 LUT、配硬件、搬数据 | 一台机器的**操作手册** |
| 调参数据 | `com.qti.tuned.*.bin` | **表里填什么值** | 手册里那些**参数格子填的数字** |
| 用户态框架 | `com.qti.chi.override.so` | **什么时候用哪套流程** | **调度员** |

**画质由第二层决定。** 第一层改不了画质（它只会"按手册办事"）。

---

### 一、`CAMERA_ICP.elf` —— 可读性极高，但改了没用且极危险

#### 实测结构

```
32 位 ARM ELF，ET_EXEC（可执行），3,313,880 字节
section(23): REX_CORE_RO, SysLibArmRom, REX_CORE_RW, REX_CORE_ZI,
             AMSS_HEAP_SEG, PAGE_TABLE, .ARM.attributes, .comment,
             .debug_info, .debug_abbrev, .debug_aranges, .debug_line
符号表   : **有 .symtab —— 没有 strip**
调试信息 : **有完整 DWARF（.debug_info/.debug_line 等）**
```

`REX_CORE` = 高通的 **REX 实时操作系统**。所以这是一个跑在专用核上的 RTOS 镜像。

#### 可读性到底有多高（实测）

- **390 个源文件路径**，例：
  ```
  CDMHal.c          CDMPrivate.c       CDMInterface.h
  DALConfig_core.c  DALDevice.c        DALInterruptController.c
  DALModDir_core.c  DALModEnv.c        DALProps.c
  ```
- **298 个 `BPS_*` / `ICP_*` 标识符**（上面已列）
- 含源码级断言字符串，例：
  ```
  !(!isValidBayerArgbOutForChip && ((format == IMAGE_FORMAT_BAYER_8) || ...
  isBayerOrArgbEnabled(topology->images[BPS_OUTPUT_IMAGE_DS4].info.format) || ...
  ```
- 关键词出现次数：`NR` 88 次、`HDR` 54 次

#### 所以能不能改？

| 维度 | 结论 |
|---|---|
| 文件本身可替换吗 | ✅ 是普通文件，叠加层能换 |
| 能读懂吗 | ✅ **可读性异常高**（符号表 + 调试信息 + 源文件名） |
| **改了能提升画质吗** | ❌ **不能** —— 它是"怎么用表"，不是表的值 |
| 风险 | **极高** —— 它初始化 ISP 硬件、管 DMA 与中断，改错 = 相机彻底不工作 |
| 另一道锁 | PIL（Peripheral Image Loader）加载，可能有签名校验 |

**唯一"合理"的改法**：改它内部的**默认兜底值**或**能力上限常量**（比如某个模块被硬编码关闭）。
但这需要逆向 ARM 汇编去定位常量，收益不确定，风险是"相机打不开"。

**结论：不建议碰。** 它可读性高不等于改它有用。

---

### 二、`com.qti.chi.override.so` —— 官方留的扩展点，但要重编译

#### 实测结构

```
32 位 ARM ELF，ET_DYN（共享库），1,096,208 字节
section(25): .note.android.ident, .note.gnu.build-id, .ARM.exidx,
             .dynsym, .gnu.version, .gnu.version_r, .gnu.hash,
             .dynstr, .rel.dyn, .rel.plt, .ARM.extab, .rodata
符号表   : 无 .symtab（**已 strip**）
动态符号 : 有 .dynsym（能看到导出/导入函数名）
```

#### 它在这台机器上干什么（从字符串读出）

```
[ZoomTranslator] zoom_translator_init_data_t:previewDimension[%d,%d],fovRectIFEWide(l,t,w,h)...
[ZoomTranslator] GetZoomCropRegion Preview:userZoom(l,t,w,h)[%d,%d,%d,%d],zoomWideTotal[...]
[ZoomTranslator] GetZoomCropRegion Capture:userZoom(l,t,w,h)[%d,%d,%d,%d],zoomWideTotal[...]
```

**MIX 2S 上的 CHI override 主要实现 `ZoomTranslator`** —— 变焦裁剪区域的换算。
（也就是说它做几何变换的调度，不是画质算法。）

#### 所以能不能改？

| 维度 | 结论 |
|---|---|
| 性质 | **这是高通官方设计给 OEM 的扩展点**（CHI = Camera Hardware Interface，"override" 就是定制层） |
| 改了有用吗 | ⚠️ **有限** —— 它能改"用哪条流程 / 怎么裁剪调度"，不能创造硬件不支持的画质能力 |
| 怎么改 | 两条路：① 二进制 patch（已 strip，靠 `.dynsym` 定位导出函数）② **用 CAF 的 `chi-cdk` 头文件重编译** |
| 障碍 | 重编译需要**与 CamX 版本精确匹配**的头文件与工具链；版本不匹配 = 相机起不来 |
| 风险 | **高** |

**结论：这是三者中"最正当"的改造对象，但门槛是重编译，不是改配置。**
而且它属于用户态调度层，**不决定 LUT 的值**，所以对"噪点/泛白"的直接改善有限。

---

### 三、`com.qti.tuned.*.bin` —— ⭐ 唯一真正决定画质的，但没有 schema

#### 实测结构

```
com.qti.tuned.semco_imx363.bin    5,956,822 字节   （主摄）
com.qti.tuned.semco_s5k3m3.bin    1,193,680 字节   （长焦）
（另有 primax_ov5675.bin           前摄）

**不是 ELF**（无 magic）
**不是 XML** —— 搜 <?xml / <chromatix / <Chromatix / <tuning / <TuningData
                全部 0 命中
```

**是纯二进制数据**，可打印串呈现出**重复的定长模式**：

```
@ff&@ff&@ff&@ff&@ff&@ff&@ff&@ff&@ff&@ff&@...        ← 0x40/0x3F 字节重复
Cfff?fff?fff?fff?fff?fff?fff?fff?fff?fff?...
C333?333?333?333?333?333?333?333?333?333?...
```

这些模式是 **IEEE754 浮点数组**的特征（0x3F/0x40 是浮点的指数区高字节）。
对应上面那些 `BPS_*_LUT_PROGRAM` —— **这就是要填进硬件 LUT 的表值**。

#### 所以能不能改？

| 维度 | 结论 |
|---|---|
| 值可以 patch 吗 | ✅ 可以，浮点数组直接改 |
| **改了会影响画质吗** | ✅ **会 —— 这是三者中唯一真正影响画质的** |
| 有 schema 吗 | ❌ **没有**。不知道哪个偏移对应哪个参数（伽马？暗角？降噪强度？） |
| 另一道锁 | 这些表**引用该 sensor 的 OTP/EEPROM 工厂标定**（暗角补偿、AWB 色温曲线、AF 行程） |
| 乱改的后果 | 偏色、色带、暗角异常、噪点更差 —— **不是"没效果"，是"明确变差"** |

**这是"能做但不能盲做"的典型**：格式是二进制浮点，你改得动；
但**没有字段名**，等于闭着眼睛改一张没有标注的表。

#### 与 night-multiframe 的关系

模块的 `night-multiframe` 档位改的是 `morpho_lowlight4.0.xml` —— 那是
**厂商自己写的、带字段名的**配置：

```xml
<device name="polaris"><camera id="0"><iso value="300">
    <mergenumber>1</mergenumber>      ← 字段名清清楚楚
    <y_nr_level>1</y_nr_level>
```

**对比**：

| | `com.qti.tuned.*.bin` | `morpho_lowlight4.0.xml` |
|---|---|---|
| 决定画质 | ✅ | ✅ |
| 有字段名 | ❌ 纯二进制浮点 | ✅ `<mergenumber>` 这种 |
| 有 ISO/摄像头分档 | 未知（无 schema） | ✅ 明确分档 |
| 改动可验证 | ❌ 不知道改了什么 | ✅ 知道改了什么 |
| 可回滚 | ✅ | ✅ |

**所以模块选了 morpho XML 而不是 tuning bin，不是因为后者"不能改"，
而是因为前者"改得明白"。** 这是工程判断，不是能力限制。

---

### 四、汇总对照表

| 文件 | 能改吗 | 改了提升画质吗 | 风险 | 决定性障碍 |
|---|---|---|---|---|
| `CAMERA_ICP.elf` | ✅ 可替换 | ❌ **不能** | **极高** | 它是"怎么用表"；改它要逆向 ARM 汇编；PIL 可能签名校验 |
| `com.qti.chi.override.so` | ✅ 可 patch / 重编译 | ⚠️ **有限** | 高 | 重编译需匹配版本的 CHI 头文件；属调度层，不决定表值 |
| `com.qti.tuned.*.bin` | ✅ 值可 patch | ✅ **能** | 中高 | **无 schema**（不知道偏移含义）+ 引用 OTP 标定 |

#### 三句话总结

1. **`CAMERA_ICP.elf` 可读性极高（未 strip，带 DWARF），但它是硬件驱动，改它改不了画质。**
2. **`com.qti.chi.override.so` 是官方留的扩展点，但门槛是"重编译"，不是"改配置"，而且它不决定画质表的值。**
3. **`com.qti.tuned.*.bin` 是唯一真正决定画质的，值也确实能改 —— 但它是没有字段名的二进制浮点数组，盲改等于赌。**

#### 还有一道所有文件共有的锁

**`/vendor` 是只读分区。** 三个文件都在 `/vendor` 下，直接写会失败。
模块的 `xcam-overlay build` 就是为这个准备的（生成叠加层 + 重启生效）。

---

### 五、对模块的实际影响

**本模块目前的路线是对的，这份分析给出了证据**：

| 路线 | 是否采用 | 理由（实测依据） |
|---|---|---|
| 改 `CAMERA_ICP.elf` | ❌ 不采用 | 改不了画质，风险极高 |
| 改 `com.qti.chi.override.so` | ❌ 不采用 | 需重编译；模块是用户态叠加层，无编译链 |
| 盲改 `com.qti.tuned.*.bin` | ❌ 不采用 | 无 schema，改错必偏色 |
| **改 `morpho_lowlight4.0.xml`** | ✅ **采用**（`night-multiframe` 档位） | **唯一带字段名、可验证、可回滚的画质配置** |
| 改 `camxoverridesettings.txt` | ✅ 采用（`file\|` 指令） | 文本 key=value，可读可验证 |

**结论：不是"不能碰底层"，而是"底层里只有配置文件是能改明白的"。**
模块改的就是那一个。


---

## 谷歌相机对照

（原文件 GCAM-ANALYSIS.md，已并入本文件）

## 为什么不能把谷歌相机算法"融入"本模块

> 这份文档回答一个反复出现的问题：**谷歌相机算法很强，能不能借鉴/搬进这个模块？**
> 结论：**不能**。但"用 GCam 拿到 HDR+ 画质"对部分机型是**可行的另一条路**。
> 下面把原因、证据和真正可行的路径讲清楚，省得你在错误方向上花时间。

---

### 1. 结构上就不可能：两条互斥的整链

拍照在 Android 上是一条**单向管线**。小米相机和 GCam 各自走一条完整的链，
中途没有可以"插入一段谷歌算法"的接口：

```
小米相机链：
  MIUI 相机 App
      ↓  (它自己的私有接口 / Camera2)
  小米 vendor 处理链
    ├─ CamX / CHI（高通）或 mtkcam（联发科）
    ├─ 厂商私有 tuning 参数表（每颗 sensor 单独标定）
    └─ 厂商私有色彩 / 降噪 / 影调标定
      ↓
    JPEG

GCam 链：
  Google Camera（移植版 APK）
      ↓  (标准 Camera2 API)
    ├─ RAW（若能拿到）或 YUV
      ↓
    HDR+ 管线（Google 私有实现）
      ├─ 多帧对齐
      ├─ 多帧合并
      ├─ 影调映射 / 降噪 / 色彩
      └─ 高度依赖 Google 自带的训练模型
      ↓
    JPEG
```

关键点：

- **GCam 不是"给小米相机加一个滤镜"，而是完全绕开小米的处理链。**
  它在 Camera2 层就把数据接走了，小米的 tuning、色彩、降噪一概不参与。
- 因此不存在"把谷歌算法注入小米相机管线"的接缝。硬要接，等于要求小米相机
  把自己的 RAW 交出来给另一套算法处理 —— 这是**改 App + 改 HAL 的工程量**，
  不是模块能做的事。
- 反过来也一样：本模块对 GCam 的出图**没有任何影响**，因为 GCam 那条链上
  没有本模块能碰的东西（唯一交集是关掉 HAL 日志省点 CPU/IO）。

---

### 2. 法律与分发：不可能"内置"

- Google Camera / Pixel Camera 是 **Google 的专有软件**，不是开源项目。
  所谓"GCam 移植版"，是社区开发者基于 Pixel 版 APK 做逆向修改的产物。
- 这意味着：
  - **本模块不会内置、不会下载、不会捆绑任何 GCam APK。**
  - 我也不建议你把 APK 塞进模块 zip 里再分发 —— 那是直接侵犯版权。
  - 正确做法：用户自己从社区聚合站点获取，自己判断风险。
- 社区获取入口（自行下载、自行验签、自行承担风险）：
  - GCam Hub（Celso Azevedo，社区最权威的聚合站）：
    <https://www.celsoazevedo.com/files/android/google-camera/>
  - 各移植版开发者页面：
    <https://www.celsoazevedo.com/files/android/google-camera/developers/>

---

### 3. 算法上：论文公开，实现和模型不公开

如果你真想"自己实现一套 HDR+"，需要知道这些：

**公开的部分（可以读、可以学）**

- HDR+ 的算法框架有正式论文：*Burst photography for high dynamic range and
  low-light imaging on mobile cameras*（SIGGRAPH Asia 2016, Hasinoff 等）。
  多帧对齐、合并、噪声模型这些**思路**是公开的。
- Night Sight 也有对应的技术说明。

**不公开的部分（决定了画质上限）**

- 论文给的是框架，不是可达到 Pixel 效果的完整实现。
- 真正让 Pixel 出图好看的，是**训练出来的模型**：影调映射、色彩、
  降噪里的学习型组件。这些权重不在任何公开渠道里。
- 所以：**你可以照着论文写一个"类 HDR+"，但它在影调和色彩上不会像 Pixel。**
  投入产出比极低。

**一个常见的误判**

> "我在小米相机上装个 XX 算法模块，就能把 JPEG 再处理成 Pixel 风格。"

不行，而且方向反了：**HDR+ 的增益来自"拿到 RAW/多帧之前"**，
噪声在 RAW 域就被多帧平均掉了。对已经压成 8-bit JPEG 的图再套算法，
只会把已经存在噪点和涂抹一起放大/锐化，暗部更脏。
这就是为什么各种"AI 画质增强"模块拍出来的图看着锐，实际更糊。

**一个硬约束：GCam 需要 RAW 或 YUV，而 RAW 不是所有机型都给**

- GCam 的 HDR+ 要拿多帧。最理想是 RAW，其次 YUV。
- 如果设备 Camera2 **硬件等级是 LIMITED 或 LEGACY**，RAW 可能根本拿不到，
  再好的移植版也只能退化成"单帧 YUV"，HDR+ 增益大打折扣甚至没有。
- 这是**厂商在 HAL 里裁掉的能力**，任何模块都补不回来。

---

### 4. 真正可行的路：用 GCam 这条独立管线

路线选择（成本从低到高，收益从高到低）：

| 方案 | 成本 | 实际收益 | 建议 |
|---|---|---|---|
| ① 装对应机型的 GCam 移植版 + 加载该机型的 config | 几十分钟 | **高**，主摄白天/暗光提升明显 | ✅ 首选 |
| ② 自己调 GCam config 参数（白平衡、曝光、HDR+ 张数） | 数天 | 中，能把 ① 再优化一档 | ✅ 值得 |
| ③ 移植/编译 GCam 源码（拿不到源码，只能改 smali） | 数百小时 | 中低 | ⚠ 只有开发者值得 |
| ④ 照论文自己重写 HDR+ 管线 | 数千小时 | 低（没有模型，影调不像 Pixel） | ❌ 不建议 |
| ⑤ 在小相机链上"注入谷歌算法" | 不可能 | 无 | ❌ 结构上不存在这个接口 |

**①的实际做法（以骁龙 845 为例，这是移植最成熟的世代之一）**

1. 选移植版。845 上有明确支持记录的包括 san1ty 的 `GC6.2-Mi845` 系列
   （changelog 明确写了支持 Mi8 / Mix2s / Mix3），以及 BSG、Arnova8G2 等常用系列。
   <https://www.celsoazevedo.com/files/android/google-camera/dev-san1ty/>
   > 没有"845 通用最强版"。同一版本的 APK 在不同机型上表现差异很大，必须自己试。
2. **加载 config（配置文件）**。这一步最容易被忽略，也最关键：
   GCam 默认按 Pixel 的 sensor 参数工作，直接放到你的 IMX363/IMX380 上，
   白平衡和曝光会偏。config 是别人针对你这颗 sensor 调好的参数集
   （白平衡、曝光补偿、HDR+ 张数、降噪强度、副摄映射等）。
   **不加载 config 的 GCam，出图可能还不如你的原生相机。**
   找法：搜「你的机型 + GCam + config」，或去机型的 Telegram/论坛群。
3. 装好后用 `xcam-iso` 固定 ISO 和快门，把 GCam / 原生相机各拍一组对比 ——
   不要凭感觉，光照一变结论就不可信。
4. 记住 GCam 在 845 上的已知短板：副摄基本不可用、视频不如原生、
   人像模式依赖 config 里的 depth 参数、部分功能直接闪退。

**模块能帮上什么**

- `xcamctl gcam` —— 检测本机 Camera2 能力、已装相机类应用，并按平台给出选型结论
  （含 845 的具体移植版与 config 说明）。
- `xcam-iso` —— 让你能做出**可信的 A/B 对比**，而不是"感觉好像好一点"。
- 本模块**不碰** GCam，也不声称能提升 GCam 画质。

---

### 5. 一句话总结

- **想"融合谷歌算法进小米相机"** → 结构上不存在这个接口，做不到。
- **想"拿到 HDR+ 那样的画质"** → 用 GCam 移植版 + 对应机型 config，这条路走得通，
  但对副摄、视频、人像有取舍，且受本机 Camera2 能力限制。
- **本模块的定位** → 管好小米相机这条链（可验证、可回滚地开厂商本来就有的能力），
  以及帮你把"到底该改什么、改完有没有用"这件事**测出来**。
  它不会、也不该假装自己是第二个 Google。

