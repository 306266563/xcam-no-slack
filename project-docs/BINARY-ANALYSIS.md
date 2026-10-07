# 四个相机底层文件：能不能改，改了有没有用

> 结论先行：**三个文件里只有 `com.qti.tuned.*.bin` 的修改真正影响画质，
> 但它没有 schema；而 `CAMERA_ICP.elf` 虽然可读性极高，改它却改不了画质。**
>
> 这份文档的每一项都是**从固件实物里读出来的**，不是推测。
> 分析工具：`tools/bootinfo.py`、7-Zip、以及下面的结构分析脚本。

---

## 零、先理解这三者的分工（这是关键）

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

## 一、`CAMERA_ICP.elf` —— 可读性极高，但改了没用且极危险

### 实测结构

```
32 位 ARM ELF，ET_EXEC（可执行），3,313,880 字节
section(23): REX_CORE_RO, SysLibArmRom, REX_CORE_RW, REX_CORE_ZI,
             AMSS_HEAP_SEG, PAGE_TABLE, .ARM.attributes, .comment,
             .debug_info, .debug_abbrev, .debug_aranges, .debug_line
符号表   : **有 .symtab —— 没有 strip**
调试信息 : **有完整 DWARF（.debug_info/.debug_line 等）**
```

`REX_CORE` = 高通的 **REX 实时操作系统**。所以这是一个跑在专用核上的 RTOS 镜像。

### 可读性到底有多高（实测）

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

### 所以能不能改？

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

## 二、`com.qti.chi.override.so` —— 官方留的扩展点，但要重编译

### 实测结构

```
32 位 ARM ELF，ET_DYN（共享库），1,096,208 字节
section(25): .note.android.ident, .note.gnu.build-id, .ARM.exidx,
             .dynsym, .gnu.version, .gnu.version_r, .gnu.hash,
             .dynstr, .rel.dyn, .rel.plt, .ARM.extab, .rodata
符号表   : 无 .symtab（**已 strip**）
动态符号 : 有 .dynsym（能看到导出/导入函数名）
```

### 它在这台机器上干什么（从字符串读出）

```
[ZoomTranslator] zoom_translator_init_data_t:previewDimension[%d,%d],fovRectIFEWide(l,t,w,h)...
[ZoomTranslator] GetZoomCropRegion Preview:userZoom(l,t,w,h)[%d,%d,%d,%d],zoomWideTotal[...]
[ZoomTranslator] GetZoomCropRegion Capture:userZoom(l,t,w,h)[%d,%d,%d,%d],zoomWideTotal[...]
```

**MIX 2S 上的 CHI override 主要实现 `ZoomTranslator`** —— 变焦裁剪区域的换算。
（也就是说它做几何变换的调度，不是画质算法。）

### 所以能不能改？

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

## 三、`com.qti.tuned.*.bin` —— ⭐ 唯一真正决定画质的，但没有 schema

### 实测结构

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

### 所以能不能改？

| 维度 | 结论 |
|---|---|
| 值可以 patch 吗 | ✅ 可以，浮点数组直接改 |
| **改了会影响画质吗** | ✅ **会 —— 这是三者中唯一真正影响画质的** |
| 有 schema 吗 | ❌ **没有**。不知道哪个偏移对应哪个参数（伽马？暗角？降噪强度？） |
| 另一道锁 | 这些表**引用该 sensor 的 OTP/EEPROM 工厂标定**（暗角补偿、AWB 色温曲线、AF 行程） |
| 乱改的后果 | 偏色、色带、暗角异常、噪点更差 —— **不是"没效果"，是"明确变差"** |

**这是"能做但不能盲做"的典型**：格式是二进制浮点，你改得动；
但**没有字段名**，等于闭着眼睛改一张没有标注的表。

### 它和模块已经做的事的关系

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

## 四、汇总对照表

| 文件 | 能改吗 | 改了提升画质吗 | 风险 | 决定性障碍 |
|---|---|---|---|---|
| `CAMERA_ICP.elf` | ✅ 可替换 | ❌ **不能** | **极高** | 它是"怎么用表"；改它要逆向 ARM 汇编；PIL 可能签名校验 |
| `com.qti.chi.override.so` | ✅ 可 patch / 重编译 | ⚠️ **有限** | 高 | 重编译需匹配版本的 CHI 头文件；属调度层，不决定表值 |
| `com.qti.tuned.*.bin` | ✅ 值可 patch | ✅ **能** | 中高 | **无 schema**（不知道偏移含义）+ 引用 OTP 标定 |

### 三句话总结

1. **`CAMERA_ICP.elf` 可读性极高（未 strip，带 DWARF），但它是硬件驱动，改它改不了画质。**
2. **`com.qti.chi.override.so` 是官方留的扩展点，但门槛是"重编译"，不是"改配置"，而且它不决定画质表的值。**
3. **`com.qti.tuned.*.bin` 是唯一真正决定画质的，值也确实能改 —— 但它是没有字段名的二进制浮点数组，盲改等于赌。**

### 还有一道所有文件共有的锁

**`/vendor` 是只读分区。** 三个文件都在 `/vendor` 下，直接写会失败。
模块的 `xcam-overlay build` 就是为这个准备的（生成叠加层 + 重启生效）。

---

## 五、对模块的实际影响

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
