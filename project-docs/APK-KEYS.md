# 从小米相机 App 里提取到的真实键名

> 来源：`Leica_M9_M3_B54_MoreCamera.apk`（小米徕卡相机，286 MB）
> 方法：`tools/apk-info.py <apk> props` —— 从 `classes*.dex` 与 `lib/**/*.so` 里提取字符串
>
> **这份清单的价值**：模块原来的键名多是按公开文档推断的。下面这些是**相机 App 里
> 真实出现的字面量**，属于"有实物依据"的一档。

---

## 一、⚠ 一个重要的诚实修正：MFNR 是**会话级**参数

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

## 二、App 真实读取的 `persist.vendor.camera.*`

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

## 三、App 自己的 `vendor.camera.*` 调试键

```
vendor.camera.debug.xrisp.evlist
vendor.camera.debug.bracket.interval
vendor.camera.sensor.logsystem
```

---

## 四、小米私有会话参数（`com.xiaomi.*`）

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

## 五、App 内部的算法行为开关（从代码串里看到的）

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

## 六、这份提取**不能**做什么（避免期待错位）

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

### 顺带看到的 App 算法清单（证明它们都是独立 `.so`）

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

# 附录：五机型相机 App 横向对比（2026-10 补充）

## 分析的 5 个 APK

| 文件 | 大小 | 家族 | 属性命中 |
|---|---|---|---|
| `相机_6.7.000180.0.apk` | 189.6 MB | 小米 | 12 条 `persist.vendor.camera.*` |
| `com.android.camera_6.8.001770.0_MemeOSUpdates.com.apk` | 189.6 MB | 小米（MemeOS） | **与 6.7 完全相同** |
| `相机_8.4.300.414775575.18.apk` | 143.8 MB | **Google** | `com.google.pixel.camera.hal` |
| `AGC_v8.4.300_9.3.apk` | 146.3 MB | **GCam 移植** | **与上面完全一致** |
| `相机_16.apk` | 7.6 MB | ? | 0 条（空壳） |

## 三个结论

### 1. AGC 就是 GCam 8.4.300 改的（版本号完全吻合）

`AGC_v8.4.300_9.3` 与 `相机_8.4.300.414775575.18` 提取到的键**一模一样**，
且版本号都含 `8.4.300`。所以 AGC 是**基于 GCam 8.4.300 的二次修改版**。

**对模块的意义**：`xcamctl gcam` 判断兼容性时，应该按 **Camera2 能力等级**
判断，而不是按"哪个 GCam 版本"——因为所有 GCam 系（含各移植版）
走的都是同一套标准 Camera2 接口，不用厂商属性。

### 2. ⭐ `org.codeaurora.qcamera3.sessionParameters.*` 是一个完整族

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

### 3. 小米私有会话参数（`com.xiaomi.*`）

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

## 有意没写进模块的东西

| 项 | 为什么不写 |
|---|---|
| `com.xiaomi.*` 全部 | **不是系统属性**，`resetprop` 写不进去，写进档位只会是空转 |
| `org.codeaurora.qcamera3.sessionParameters.*` | 同上，会话级参数 |
| GCam/AGC 的任何参数 | GCam 的参数是它自己的 XML 配置（在 `/sdcard/AGC/` 下），与厂商管线无关，塞给小米相机没有任何作用 |
| `相机_16.apk` | 7.6 MB 空壳，0 条属性，没有可用信息 |

**`xcamctl apk-keys` 会把这些 session 类键标成 `○` 而不是 `➖`** ——
因为"查不到"对它们来说是**正确结果**，不是缺陷。