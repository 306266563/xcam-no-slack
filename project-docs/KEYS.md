# 相机键名总表

相机 App 与 CamX 的键名实证记录。原 APK-KEYS.md / CAMX-KEYS.md 并入本文件。


---

## 相机 App 实测键名

（原文件 APK-KEYS.md，已并入本文件）

## 从小米相机 App 里提取到的真实键名

> 来源：`Leica_M9_M3_B54_MoreCamera.apk`（小米徕卡相机，286 MB）
> 方法：`tools/apk-info.py <apk> props` —— 从 `classes*.dex` 与 `lib/**/*.so` 里提取字符串
>
> **这份清单的价值**：模块原来的键名多是按公开文档推断的。下面这些是**相机 App 里
> 真实出现的字面量**，属于"有实物依据"的一档。

---

### 一、⚠ 一个重要的诚实修正：MFNR 是**会话级**参数

```
org.codeaurora.qcamera3.sessionParameters.enableMFNR
useSingleCaptureForHdrMfnr
enableFrontMFNR
```

**`org.codeaurora.qcamera3.sessionParameters.*` 是 Camera3 的会话参数键**，
由相机 App **在每次创建拍照会话时显式传入**。

**这意味着**：App 自己决定这次会话要不要开 MFNR。

**对模块的影响（必须写进文档）**：

模块的 `persist.vendor.camera.overrideEnableMFNR` 是 **HAL 层属性**。
App 在会话参数里显式传了 `enableMFNR`，**很可能覆盖 HAL 属性的效果**。

所以「技术②打开多帧降噪」的**实际效果要打折扣**：

| 情况 | 技术②是否有效 |
|---|---|
| App 没传 `enableMFNR`（走 HAL 默认） | ✅ 属性可能生效 |
| App 显式传了 `enableMFNR=0` | ❌ 属性被会话参数覆盖 |
| App 显式传了 `enableMFNR=1` | ➖ 本来就开着，写了无变化 |

**结论**：技术②从"夜景噪点最直接的抓手"降级为
**"在 App 没显式控制时可能生效，但不保证"**。

**另有一个值得注意的串**：`useSingleCaptureForHdrMfnr` ——
App 内部存在"HDR+MFNR 用单次拍摄"这个选项。也就是说
**"单帧 vs 多帧"确实是可以选的，选择权在 App 手里**。

---

### 二、App 真实读取的 `persist.vendor.camera.*`

以下全部是从 APK 里提取到的字面量（`xN` 表示出现次数）：

```
persist.vendor.camera.styletrans.bypass.enable      x1    风格迁移绕过
persist.vendor.camera.styletrans.debug.level        x1
persist.vendor.camera.styletrans.debugmode          x1
persist.vendor.camera.styletrans.dump.level         x1
persist.vendor.camera.styletrans.exif2img.enable    x1
persist.vendor.camera.mibokeh.depth.scale           x1    虚化深度系数
persist.vendor.camera.miaihighlight.gyro            x2    MiAI 高光（陀螺）
persist.vendor.camera.miaihighlight.accel           x2
persist.vendor.camera.miaihighlight.gyroshake       x2
persist.vendor.camera.aipose.isBypass               x1    AI 姿态绕过
persist.vendor.camera.aipose.isDumpImage            x1
persist.vendor.camera.aipose.dumpPath               x1
persist.vendor.camera.aipose.log                    x1
persist.vendor.camera.ocr.log                       x1
persist.vendor.camera.sensorffrlist                 x1
persist.vendor.camera.provider.restart.time         x1
persist.vendor.camera.errorFrameworkId              x1
persist.vendor.camera.mtbf.test                     x1
persist.vendor.camera.mivi.version                  x1
persist.vendor.camera.EnableShowCatchlogInfo        x1
persist.vendor.camera.pms                          x3
persist.vendor.cameraid.totalnum                    x1
```

**可直接用于模块的（值得加进档位或检查清单）**：

| 键 | 用途 | 为什么值得加 |
|---|---|---|
| `persist.vendor.camera.styletrans.bypass.enable` | 绕过风格迁移 | **有人不喜欢 AI 风格化痕迹时可以用**；而且这是"算法层"少见的可绕过开关 |
| `persist.vendor.camera.aipose.isBypass` | 绕过 AI 姿态识别 | 拍人像时少一层介入 |
| `persist.vendor.camera.mibokeh.depth.scale` | 虚化深度系数 | 可调景深强度 |

> ⚠ 这三个都是**改变成像行为**的，不是"只做减法"的安全项。
> 如果要加，应该放在**进取档 / 实验档**，不能进 `safe-runtime`。

---

### 三、App 自己的 `vendor.camera.*` 调试键

```
vendor.camera.debug.xrisp.evlist
vendor.camera.debug.bracket.interval
vendor.camera.sensor.logsystem
```

---

### 四、小米私有会话参数（`com.xiaomi.*`）

```
com.xiaomi.sessionParams.enableVideoSuperEis          视频超级防抖
com.xiaomi.camera.masterLivePhoto.enableMiviEis
com.xiaomi.miCam.isoExpPriority.useIsoValue           ISO/曝光优先
com.xiaomi.miCam.isoExpPriority.useIsoExpPriority
xiaomi.hdr.disableRTStream
ro.camerax.extensions.enabled
```

**注意**：`com.xiaomi.*` 这些是 **App 内部的键**（可能是 SharedPreferences 或
它自己传给 HAL 的 session key），**不是系统属性** —— 模块用 `resetprop` 写不进去。
列在这里是为了让你知道"这些能力确实存在，但控制权在 App"。

---

### 五、App 内部的算法行为开关（从代码串里看到的）

```
disableHdrWhenEvChanged=
disableHdrCaptureWhenEvChanged=
disableSuperNightWhenEvChanged && APPLY_CAPTURE && aeLocked
disableRtStreamForHdr=
disableRtStreamForHdrOnlyFirstFrame=
disableRtStreamTargetForHDRIfNeed: EV not 0
enablePreviewAsThumbnailInCaptureModeHdrOn=
disableOisForLongExpCaptureInTripodMode
forceOISOn =
```

**这些说明 App 的成像策略是"随 EV（曝光值）动态决策"的**：
- 曝光值一变，就可能**关掉 HDR 或超级夜景**
- 三脚架长曝光时会**关掉 OIS**
- 存在强制开 OIS 的开关

**这解释了一个常见现象**：为什么"同一个场景，稍微动一下角度，画质差别很大" ——
因为 EV 变化触发了 App 的降级逻辑（关 HDR / 关超级夜景）。

---

### 六、这份提取**不能**做什么（避免期待错位）

**不能把算法搬进模块。** APK 里的算法是三种形态，都不是"能移动的代码"：

| 形态 | 实例 | 为什么搬不走 |
|---|---|---|
| Java/Kotlin 逻辑 | `classes*.dex` | 跑在 App 自己的进程里。模块是开机脚本，**shell 无法调用另一个 App 的 Java 方法** |
| 原生算法 | `libmialgo_monopan.so`（17 MB）<br>`libmialgo_styletrans.so`（13 MB）<br>`libLMSceneSeg.so`（7.9 MB） | 是 ARM 机器码 + JNI 接口。需要 `JNIEnv*`、App 构造的数据结构、特定格式的相机帧 —— **从开机脚本调它会直接崩**。最根本的是：**模块手里没有帧** |
| 模型权重 | `assets/leica-v4/*.minn`<br>`human_segmentation_768_model` | 需要 MNN 推理框架 + 输入张量 + 接入管线。**孤立模型文件什么也不做** |

**核心原因**：

> **模块在拍照管线之外，App 的算法在管线之内。**
> 模块只能改管线**读取的条件**（属性、配置数值），**无法加入管线** ——
> 没有 API、没有 hook、没有插件点。

**模块能从 APK 得到的，只有"键名"这一件事。** 而这件事确实有价值 —— 就是本文档。

#### 顺带看到的 App 算法清单（证明它们都是独立 `.so`）

```
libmialgo_monopan.so        17.46 MB   全景
libmialgo_styletrans.so     13.04 MB   风格迁移
libDocumentProcess.so       10.24 MB   文档处理
libLMSceneSeg.so             7.86 MB   场景分割
libbarhopper_v3.so           4.72 MB   条码
libleicamodelembed.so        4.53 MB   徕卡模式
libQnnHtp.so / libQnnSystem.so         高通 QNN（NPU 推理）
libMiFilterSDK.so / libleicaq51base.so / libm9base.so / libb43tone.so  徕卡调色
assets/leica-v4/styletrans_low.minn / _high.minn / _colorfix.minn     风格迁移模型
assets/leica_filter_param_m9_preview.bin   1.6 MB   徕卡滤镜参数
```

**这张清单本身就是证据**：小米的成像算法全是**编译好的独立库 + 模型文件**，
没有任何一个是"可以抽出来放进另一个程序"的形态。
---

## 附录：五机型相机 App 横向对比（2026-10 补充）

### 分析的 5 个 APK

| 文件 | 大小 | 家族 | 属性命中 |
|---|---|---|---|
| `相机_6.7.000180.0.apk` | 189.6 MB | 小米 | 12 条 `persist.vendor.camera.*` |
| `com.android.camera_6.8.001770.0_MemeOSUpdates.com.apk` | 189.6 MB | 小米（MemeOS） | **与 6.7 完全相同** |
| `相机_8.4.300.414775575.18.apk` | 143.8 MB | **Google** | `com.google.pixel.camera.hal` |
| `AGC_v8.4.300_9.3.apk` | 146.3 MB | **GCam 移植** | **与上面完全一致** |
| `相机_16.apk` | 7.6 MB | ? | 0 条（空壳） |

### 三个结论

#### 1. AGC 就是 GCam 8.4.300 改的（版本号完全吻合）

`AGC_v8.4.300_9.3` 与 `相机_8.4.300.414775575.18` 提取到的键**一模一样**，
且版本号都含 `8.4.300`。所以 AGC 是**基于 GCam 8.4.300 的二次修改版**。

**对模块的意义**：`xcamctl gcam` 判断兼容性时，应该按 **Camera2 能力等级**
判断，而不是按"哪个 GCam 版本"——因为所有 GCam 系（含各移植版）
走的都是同一套标准 Camera2 接口，不用厂商属性。

#### 2. ⭐ `org.codeaurora.qcamera3.sessionParameters.*` 是一个完整族

从这些 APK 里共找到三个同族键：

```
org.codeaurora.qcamera3.sessionParameters.enableMFNR            多帧降噪
org.codeaurora.qcamera3.sessionParameters.enableHVXSHDRMode     HVX(DSP) HDR
org.codeaurora.qcamera3.sessionParameters.enableStatsVisualizer 3A 统计可视化
```

**这是高通 Camera3 的会话参数命名空间。它们不是系统属性。**

**证据链闭合**：MFNR 就在这个族里。所以——

> **"开不开多帧"由相机 App 在创建拍照会话时决定，模块写的
> `persist.vendor.camera.overrideEnableMFNR`（HAL 层属性）可能被覆盖。**

这条和正文第一节完全一致，现在有了第二个独立来源的佐证。

**能碰到这一层的，只有相机 App 自己。** 模块（以及任何 Magisk 模块）
都在 App 之外，够不到 capture request。

#### 3. 小米私有会话参数（`com.xiaomi.*`）

```
com.xiaomi.gpu.enableGPURotation                    GPU 旋转（省 CPU）
com.xiaomi.sessionparams.enableLofic                LOFIC 高动态范围（新 sensor 特性）
com.xiaomi.sessionParams.enableVideoSuperEis        视频超级防抖
com.xiaomi.miCam.isoExpPriority.useIsoExpPriority   ISO/曝光优先
com.xiaomi.miCam.isoExpPriority.useIsoValue         按 ISO 值优先
com.xiaomi.camera.masterLivePhoto.enableMiviEis     Live Photo 防抖
com.xiaomi.camera.smoothTransition.enableOptZoomratio 变焦平滑过渡
```

**注意 `enableLofic`** —— LOFIC（Lateral Overflow Integration Capacitor）是
**新 sensor 的硬件技术**，用于提升高动态范围。它出现在会话参数里，
说明这是**硬件能力 + App 开关**的组合，不是能靠改配置变出来的。

### 有意没写进模块的东西

| 项 | 为什么不写 |
|---|---|
| `com.xiaomi.*` 全部 | **不是系统属性**，`resetprop` 写不进去，写进档位只会是空转 |
| `org.codeaurora.qcamera3.sessionParameters.*` | 同上，会话级参数 |
| GCam/AGC 的任何参数 | GCam 的参数是它自己的 XML 配置（在 `/sdcard/AGC/` 下），与厂商管线无关，塞给小米相机没有任何作用 |
| `相机_16.apk` | 7.6 MB 空壳，0 条属性，没有可用信息 |

**`xcamctl apk-keys` 会把这些 session 类键标成 `○` 而不是 `➖`** ——
因为"查不到"对它们来说是**正确结果**，不是缺陷。


---

## CamX 配置键与对照

（原文件 CAMX-KEYS.md，已并入本文件）

## 高通 CamX 覆盖键名册

> 来源：高通平台 Camera 调试文档整理（社区版）+ 本机出厂配置实读。
> 用途：查某个键的真实名字、取值、以及它会改变什么。
> **不进模块包** —— 模块用的键写在 `profiles/` 里，本文件只是查阅用。

### 一、日志类（纯开销，关掉不影响成像）

键名有**两种写法**，作用相同：

- 属性：`persist.vendor.camera.<key>`
- 文件：写进 `/vendor/etc/camera/camxoverridesettings.txt`

| 键 | 取值 | 说明 |
|---|---|---|
| `logVerboseMask` | 0x0 关 | 逐帧详细日志，最啰嗦的一档 |
| `logInfoMask` | 0x0 关 | 常规信息日志 |
| `logWarningMask` | 0x0 关 | 警告日志 |
| `logPerfInfoMask` | 0x0 关 | 性能统计日志 |
| `logEntryExitMask` | 0x0 关 | 函数进出日志（量大） |
| `assertMask` | 0x0 关 | 断言日志 |
| `logDRQEnable` | FALSE | DRQ（数据请求）日志 |
| `traceGroupsEnable` | 0x0 | atrace 分组 |
| `systemLogEnable` | FALSE | 系统日志转发 |
| `enableFPSLog` | FALSE | 帧率日志 |
| `overrideLogLevels` | 1 | **总详细度**，出厂常见 7（最高）。0x1F 是开 CHI 日志 |

#### mask 是位掩码，按模块分 bit

需要精确定位某个模块日志时按位或。例如只开 AF：

```
logVerboseMask = 0x8000000      # (1<<27) = AF
```

常见位：`Sensor 1<<1` `ISP 1<<3` `HAL 1<<7` `JPEG 1<<8` `Stats 1<<9`
`FD 1<<20` `NCS 1<<23` `AEC 1<<25` `AWB 1<<26` `AF 1<<27`

### 二、调试转储缓冲（纯内存占用）

不采集调试数据时只占内存，不影响成像路径。出厂值偏大。

| 键 | 出厂常见值 | 说明 |
|---|---|---|
| `debugDataSizeAEC` | 6000 | 3A 调试数据缓冲 |
| `debugDataSizeAWB` | 550000~650000 | AWB 那个最大，有 650 KB |
| `debugDataSizeAF` | 70000 | AF 调试数据缓冲 |
| `tuningDumpDataSizeIFE` | 5000 | IFE 调参转储 |
| `tuningDumpDataSizeBPS` | 20000 | BPS 调参转储 |
| `tuningDumpDataSizeIPE` | 150000 | IPE 调参转储 |

### 三、图像转储（调试用，默认必须关）

| 键 | 取值 | 说明 |
|---|---|---|
| `imageDumpMask` | 0x0 关 | 0x1=IFE 0x2=IPE 0x4=BPS |
| `offlineImageDumpOnly` | 0 | |
| `reprocessDump` | 0 | |
| `autoImageDump` | 0 | 自动转储，产出 `.RAWMIPI` |
| `dumpSensorEEPROMData` | 0 | 会往 `/data/misc/camera/` 写 OTP 数据 |

转储落盘位置：`/data/misc/camera/` 或 `/data/vendor/camera/`。

### 四、行为开关（会改变成像或对焦，动之前想清楚）

| 键 | 取值 | 说明 |
|---|---|---|
| `overrideDisableZSL` | 0 | **0 = 保住 ZSL**（零延迟快门）。1 = 关掉，按快门要等一次完整拍摄 |
| `overrideEnableMFNR` | 1 | 多帧降噪。注意：它是 HAL 属性，App 可用 session 参数覆盖 |
| `disableAECconvergeDependency` | FALSE | FALSE = 快门等 AE 收敛后放行。TRUE = 不等，快门更早可点但可能曝光未稳 |
| `afFullsweep` | 0 | 0=关 1=远到近 2=近到远 3=双向。全行程更可靠但明显更慢 |
| `numPCRsBeforeStreamOn` | 1 | stream on 前多跑几帧。调高 = 启动慢一点但 3A 更稳 |
| `statsProcessingSkipFactor` | 1 | 1=不跳帧 2=跳1帧 3=跳2帧。调高省 CPU 但 3A 变迟滞 |
| `overrideImageBufferCount` | 8 | 初始化期分配的图像 buffer 数。**调小有管线卡住的风险，不建议动** |
| `overrideForceUsecaseId` | — | 强制某个 usecase，**改错会黑屏** |
| `overrideForceSensorMode` | — | 强制 sensor 模式，**改错会花屏/黑屏** |
| `overrideUseAdvancedUsecase` | 0/1 | 改动面最大的一类，可能直接闪退 |

### 五、明确不该碰的（会改画质或硬件配置）

| 键 | 原因 |
|---|---|
| `tintlessEnable` | 去色阴影校正，关了省算力但颜色变差 |
| `dualCamLtmEnable` | 双摄局部影调映射 |
| `useHardcodedGamma` / `ignoreChromatixRGammaFlag` | 影调映射 |
| `fovcEnable` | 视场校正，开=更多算力；关=畸变 |
| `enableNCSService` | 语义未公开，不猜 |
| `enableDualIFE` / `enableIPEDependencies` | 硬件吞吐路径配置 |
| `multiCamera3ASync` | 多摄 3A 同步策略 |
| `singleIFESupportedWidth/Height` | sensor 读出规格 |
| `gyroDataReportRate` / `gravityDataReportRate` | 传感器数据率，改了影响 EIS 与功耗 |
| `overrideFlashTorchCurrent` | 是**手电筒**电流（Torch），不是闪光灯亮度。改它只是让手电筒变暗，纯回退 |

### 六、怎么确认本机到底有哪些键

不要照抄别的机型。先看本机真实情况：

```sh
xcamctl scan keys        # 扫厂商配置文件里的键
xcamctl dump             # 打印相机属性与配置文件
```

`file|` 指令写在档位里时，目录不存在会自动跳过；
`prop-if-exists|` 在键不存在时自动跳过 —— 所以档位可以跨机型共用，
但**只有本机真有的键才会生效**，不会静默假装成功。

