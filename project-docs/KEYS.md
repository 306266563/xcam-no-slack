# 相机键名总表

相机 App 与 CamX 的键名实证记录。

## 一、从小米相机 App 里提取到的键名

来源 `Leica_M9_M3_B54_MoreCamera.apk`（小米徕卡相机，286 MB），用 `tools/apk-info.py <apk> props` 从 `classes*.dex` 与 `lib/**/*.so` 里提取字符串。这些是相机 App 里真实出现的字面量，不是按公开文档推断的名字。

### 1.1 MFNR 是会话级参数

```
org.codeaurora.qcamera3.sessionParameters.enableMFNR
useSingleCaptureForHdrMfnr
enableFrontMFNR
```

`org.codeaurora.qcamera3.sessionParameters.*` 是 Camera3 的会话参数键，由相机 App 在每次创建拍照会话时显式传入，即 App 自己决定这次会话是否开 MFNR。

模块的 `persist.vendor.camera.overrideEnableMFNR` 是 HAL 层属性，App 在会话参数里显式传了 `enableMFNR` 时会覆盖 HAL 属性的效果。

| 情况 | 属性是否有效 |
|---|---|
| App 没传 `enableMFNR`，走 HAL 默认 | 可能生效 |
| App 显式传了 `enableMFNR=0` | 被会话参数覆盖 |
| App 显式传了 `enableMFNR=1` | 本来就开着，写入无变化 |

因此该键的准确表述是「App 没显式控制时可能生效，不保证」。

`useSingleCaptureForHdrMfnr` 说明 App 内部存在「HDR 与 MFNR 用单次拍摄」这个选项，单帧与多帧的选择权在 App 手里。

### 1.2 App 真实读取的 persist.vendor.camera.*

以下全部是 APK 里提取到的字面量，`xN` 是出现次数：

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

可用于模块的键：

| 键 | 用途 | 价值 |
|---|---|---|
| `persist.vendor.camera.styletrans.bypass.enable` | 绕过风格迁移 | 不接受 AI 风格化痕迹时可用，也是算法层少见的可绕过开关 |
| `persist.vendor.camera.aipose.isBypass` | 绕过 AI 姿态识别 | 拍人像时少一层介入 |
| `persist.vendor.camera.mibokeh.depth.scale` | 虚化深度系数 | 可调景深强度 |

这三个改变成像行为，不是只做减法的安全项。要加应放在进取档或实验档，不进 `safe-runtime`。

### 1.3 App 自己的 vendor.camera.* 调试键

```
vendor.camera.debug.xrisp.evlist
vendor.camera.debug.bracket.interval
vendor.camera.sensor.logsystem
```

### 1.4 小米私有会话参数

```
com.xiaomi.sessionParams.enableVideoSuperEis          视频超级防抖
com.xiaomi.camera.masterLivePhoto.enableMiviEis
com.xiaomi.miCam.isoExpPriority.useIsoValue           ISO/曝光优先
com.xiaomi.miCam.isoExpPriority.useIsoExpPriority
xiaomi.hdr.disableRTStream
ro.camerax.extensions.enabled
```

`com.xiaomi.*` 是 App 内部的键（SharedPreferences 或它自己传给 HAL 的 session key），不是系统属性，`resetprop` 写不进去。列出的意义是这些能力确实存在，控制权在 App。

例外是 `ro.camerax.extensions.enabled`，它是系统属性。

### 1.5 App 内部的算法行为开关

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

App 的成像策略随 EV 动态决策：曝光值一变就可能关掉 HDR 或超级夜景，三脚架长曝光时会关掉 OIS，也存在强制开 OIS 的开关。同一场景稍微动一下角度画质差别很大，原因就是 EV 变化触发了降级逻辑。

### 1.6 提取结果不能做什么

不能把算法搬进模块。APK 里的算法是三种形态，都不是可移动的代码：

| 形态 | 实例 | 无法搬移的原因 |
|---|---|---|
| Java/Kotlin 逻辑 | `classes*.dex` | 跑在 App 自己的进程里，开机脚本无法调用另一个 App 的 Java 方法 |
| 原生算法 | `libmialgo_monopan.so`（17 MB）、`libmialgo_styletrans.so`（13 MB）、`libLMSceneSeg.so`（7.9 MB） | ARM 机器码加 JNI 接口，需要 `JNIEnv*`、App 构造的数据结构、特定格式的相机帧，从开机脚本调用会直接崩。模块手里也没有帧 |
| 模型权重 | `assets/leica-v4/*.minn`、`human_segmentation_768_model` | 需要 MNN 推理框架、输入张量和管线接入，孤立模型文件不起作用 |

根本原因是模块在拍照管线之外，App 的算法在管线之内。模块只能改管线读取的条件（属性、配置数值），无法加入管线，没有 API、没有 hook、没有插件点。

模块能从 APK 得到的只有键名。

App 算法库清单，都是独立 `.so`：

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

## 二、五机型相机 App 横向对比（2026-10）

分析的 5 个 APK：

| 文件 | 大小 | 家族 | 属性命中 |
|---|---|---|---|
| `相机_6.7.000180.0.apk` | 189.6 MB | 小米 | 12 条 `persist.vendor.camera.*` |
| `com.android.camera_6.8.001770.0_MemeOSUpdates.com.apk` | 189.6 MB | 小米（MemeOS） | 与 6.7 完全相同 |
| `相机_8.4.300.414775575.18.apk` | 143.8 MB | Google | `com.google.pixel.camera.hal` |
| `AGC_v8.4.300_9.3.apk` | 146.3 MB | GCam 移植 | 与上面完全一致 |
| `相机_16.apk` | 7.6 MB | 未知 | 0 条，空壳 |

### 2.1 AGC 是 GCam 8.4.300 的二次修改版

`AGC_v8.4.300_9.3` 与 `相机_8.4.300.414775575.18` 提取到的键完全一致，版本号都含 `8.4.300`。

对模块的意义是 `xcamctl gcam` 判断兼容性应按 Camera2 能力等级判断，而不是按 GCam 版本号，因为所有 GCam 系（含各移植版）走的都是同一套标准 Camera2 接口，不用厂商属性。

### 2.2 sessionParameters 是一个完整族

从这些 APK 里共找到三个同族键：

```
org.codeaurora.qcamera3.sessionParameters.enableMFNR            多帧降噪
org.codeaurora.qcamera3.sessionParameters.enableHVXSHDRMode     HVX(DSP) HDR
org.codeaurora.qcamera3.sessionParameters.enableStatsVisualizer 3A 统计可视化
```

这是高通 Camera3 的会话参数命名空间，不是系统属性。MFNR 属于这个族，与第一节结论一致，且有了第二个独立来源的佐证。

能碰到这一层的只有相机 App 自己。模块（以及任何 Magisk 模块）都在 App 之外，够不到 capture request。

### 2.3 小米私有会话参数

```
com.xiaomi.gpu.enableGPURotation                    GPU 旋转，省 CPU
com.xiaomi.sessionparams.enableLofic                LOFIC 高动态范围（新 sensor 特性）
com.xiaomi.sessionParams.enableVideoSuperEis        视频超级防抖
com.xiaomi.miCam.isoExpPriority.useIsoExpPriority   ISO/曝光优先
com.xiaomi.miCam.isoExpPriority.useIsoValue         按 ISO 值优先
com.xiaomi.camera.masterLivePhoto.enableMiviEis     Live Photo 防抖
com.xiaomi.camera.smoothTransition.enableOptZoomratio 变焦平滑过渡
```

`enableLofic` 中的 LOFIC（Lateral Overflow Integration Capacitor）是新 sensor 的硬件技术，用于提升高动态范围。它出现在会话参数里，说明这是硬件能力加 App 开关的组合，不能靠改配置变出来。

### 2.4 有意没写进模块的项

| 项 | 原因 |
|---|---|
| `com.xiaomi.*` 全部 | 不是系统属性，`resetprop` 写不进去，写进档位只是空转 |
| `org.codeaurora.qcamera3.sessionParameters.*` | 同上，会话级参数 |
| GCam/AGC 的任何参数 | GCam 的参数是它自己的 XML 配置（在 `/sdcard/AGC/` 下），与厂商管线无关，塞给小米相机没有作用 |
| `相机_16.apk` | 7.6 MB 空壳，0 条属性，无可用信息 |

`xcamctl apk-keys` 把这些 session 类键标成 `○` 而不是 `➖`，因为查不到对它们来说是正确结果，不是缺陷。

## 三、高通 CamX 覆盖键名册

来源是高通平台 Camera 调试文档整理（社区版）加本机出厂配置实读。用于查某个键的真实名字、取值以及它会改变什么。本文件不进模块包，模块用的键写在 `profiles/` 里。

键名有两种写法，作用相同：属性 `persist.vendor.camera.<key>`，或写进 `/vendor/etc/camera/camxoverridesettings.txt`。

### 3.1 日志类

| 键 | 取值 | 说明 |
|---|---|---|
| `logVerboseMask` | 0x0 关 | 逐帧详细日志，最啰嗦的一档 |
| `logInfoMask` | 0x0 关 | 常规信息日志 |
| `logWarningMask` | 0x0 关 | 警告日志 |
| `logPerfInfoMask` | 0x0 关 | 性能统计日志 |
| `logEntryExitMask` | 0x0 关 | 函数进出日志，量大 |
| `assertMask` | 0x0 关 | 断言日志 |
| `logDRQEnable` | FALSE | DRQ（数据请求）日志 |
| `traceGroupsEnable` | 0x0 | atrace 分组 |
| `systemLogEnable` | FALSE | 系统日志转发 |
| `enableFPSLog` | FALSE | 帧率日志 |
| `overrideLogLevels` | 1 | 总详细度，出厂常见 7（最高），0x1F 是开 CHI 日志 |

mask 是位掩码，按模块分 bit，需要精确定位某个模块日志时按位或。例如只开 AF：

```
logVerboseMask = 0x8000000      # (1<<27) = AF
```

常见位：`Sensor 1<<1`、`ISP 1<<3`、`HAL 1<<7`、`JPEG 1<<8`、`Stats 1<<9`、`FD 1<<20`、`NCS 1<<23`、`AEC 1<<25`、`AWB 1<<26`、`AF 1<<27`。

### 3.2 调试转储缓冲

不采集调试数据时只占内存，不影响成像路径。出厂值偏大。

| 键 | 出厂常见值 | 说明 |
|---|---|---|
| `debugDataSizeAEC` | 6000 | 3A 调试数据缓冲 |
| `debugDataSizeAWB` | 550000~650000 | AWB 最大，有 650 KB |
| `debugDataSizeAF` | 70000 | AF 调试数据缓冲 |
| `tuningDumpDataSizeIFE` | 5000 | IFE 调参转储 |
| `tuningDumpDataSizeBPS` | 20000 | BPS 调参转储 |
| `tuningDumpDataSizeIPE` | 150000 | IPE 调参转储 |

### 3.3 图像转储

| 键 | 取值 | 说明 |
|---|---|---|
| `imageDumpMask` | 0x0 关 | 0x1=IFE、0x2=IPE、0x4=BPS |
| `offlineImageDumpOnly` | 0 | |
| `reprocessDump` | 0 | |
| `autoImageDump` | 0 | 自动转储，产出 `.RAWMIPI` |
| `dumpSensorEEPROMData` | 0 | 会往 `/data/misc/camera/` 写 OTP 数据 |

转储落盘位置是 `/data/misc/camera/` 或 `/data/vendor/camera/`。

### 3.4 行为开关

| 键 | 取值 | 说明 |
|---|---|---|
| `overrideDisableZSL` | 0 | 0 保住 ZSL（零延迟快门），1 关掉后按快门要等一次完整拍摄 |
| `overrideEnableMFNR` | 1 | 多帧降噪。HAL 属性，App 可用 session 参数覆盖 |
| `disableAECconvergeDependency` | FALSE | FALSE 时快门等 AE 收敛后放行，TRUE 时快门更早可点但可能曝光未稳 |
| `afFullsweep` | 0 | 0 关、1 远到近、2 近到远、3 双向。全行程更可靠但明显更慢 |
| `numPCRsBeforeStreamOn` | 1 | stream on 前多跑几帧，调高则启动慢一点但 3A 更稳 |
| `statsProcessingSkipFactor` | 1 | 1 不跳帧、2 跳 1 帧、3 跳 2 帧。调高省 CPU 但 3A 变迟滞 |
| `overrideImageBufferCount` | 8 | 初始化期分配的 buffer 数，调小有管线卡住的风险 |
| `overrideForceUsecaseId` | — | 强制某个 usecase，改错会黑屏 |
| `overrideForceSensorMode` | — | 强制 sensor 模式，改错会花屏或黑屏 |
| `overrideUseAdvancedUsecase` | 0/1 | 改动面最大的一类，可能直接闪退 |

### 3.5 不该碰的键

| 键 | 原因 |
|---|---|
| `tintlessEnable` | 去色阴影校正，关了省算力但颜色变差 |
| `dualCamLtmEnable` | 双摄局部影调映射 |
| `useHardcodedGamma` / `ignoreChromatixRGammaFlag` | 影调映射 |
| `fovcEnable` | 视场校正，开则多耗算力，关则畸变 |
| `enableNCSService` | 语义未公开，不猜 |
| `enableDualIFE` / `enableIPEDependencies` | 硬件吞吐路径配置 |
| `multiCamera3ASync` | 多摄 3A 同步策略 |
| `singleIFESupportedWidth/Height` | sensor 读出规格 |
| `gyroDataReportRate` / `gravityDataReportRate` | 传感器数据率，改了影响 EIS 与功耗 |
| `overrideFlashTorchCurrent` | 是手电筒（Torch）电流，不是闪光灯亮度，改它只是让手电筒变暗 |

### 3.6 确认本机有哪些键

不要照抄别的机型，先看本机真实情况：

```sh
xcamctl scan keys        # 扫厂商配置文件里的键
xcamctl dump             # 打印相机属性与配置文件
```

`file|` 指令写在档位里时，目录不存在会自动跳过；`prop-if-exists|` 在键不存在时自动跳过。
目录存在但键不存在时的处理分两种：XML / JSON 形式不追加（跳过），`key=value` 形式会追加到
文件末尾（`xc_patch_override`，带幂等保护）。追加进去的键能不能被 HAL 认下来取决于该世代的
libcamx，所以「文件里没有」不能证明键无效，只能说明厂商自己没用过。

## 四、跨机型实测：小米 10S（thyme，sm8250，MIUI 12）

来源：卡刷包 `miui_THYME_V12.0.7.0.RGACNXM` 里的 `vendor.img`（ext4，2,113,855,488 字节，
用 7-Zip 直接解，不需要 payload dumper），取出 `/etc/camera/camxoverridesettings.txt`
（1527 字节，54 行，53 个键）。原件不入库（`local/` 在 `.gitignore` 里），要复现按同路径重拆。

与 MIX 2S 只差两个世代，键名重合度已经很低：

- 档位里 `file|` 用到的 10 个 camx 键，thyme 上只有 `overrideLogLevels` 是厂商预设的（`0x1`）。
  其余 9 个文件里没有：`debugDataSizeAEC` / `debugDataSizeAF` / `debugDataSizeAWB`、
  `tuningDumpDataSizeBPS` / `tuningDumpDataSizeIFE` / `tuningDumpDataSizeIPE`、
  `statsProcessingSkipFactor`、`numPCRsBeforeStreamOn`、`overrideDisableZSL`。
- 第三章列的 44 个键，thyme 上只存在 5 个：`enableNCSService`、`fovcEnable`、
  `logInfoMask`、`overrideFlashTorchCurrent`、`overrideLogLevels`。

键名册里没有、10S 独有的几类：

- `miIfe*` 三个带宽键：`miIfeCamnocBandwidthMBytes=4317`、`miIfeExternalBandwidthMBytes=3746`、
  `miIfeBandwidthBoostCount=1`。带 `mi` 前缀，属于小米自己加的键。
- `algo*SupportedValue` 四个，按摄像头 id 给上限，格式 `0:99|21:99|1:39|G:33`（Normal / HQ /
  SuperNight / EIS 各一组）。
- 一长串 `isXxxSupported`（`ismfnrbokehsupported`、`isVideoBeautifierSupported`、
  `isSuperPortraitSupported` 等）：能力声明，改了等于向 App 虚报硬件能力。
- 与 MIX 2S 同名但值不同的开关：`enableRawHDR=0`、`enableICAInGrid=1`、
  `iseispreviewSupported=TRUE`、`fovcEnable=1`、`enableNCSService=1`。

原文照录（54 行）：

```
multiCameraEnable=TRUE
logInfoMask=0x0
overrideLogLevels=0x1
MPMSizeThresToDisableDelayedUnmap=0
MPMForceDisableDelayedUnmap=TRUE
pdafHWEnable=TRUE
enableResourceManager=TRUE
enableRawHDR=0
enableICAInGrid=1
enableNCSService=1
iseispreviewSupported=TRUE
ismfnrbokehsupported=TRUE
isBeautyMakeupSupported=TRUE
isVideoBeautifierSupported=TRUE
isSuperPortraitSupported=TRUE
is3rdLightWeightSupported=TRUE
overrideFlashlightCurrent=75
raiserecoverysigabrt=FALSE
minReprocessInputWidth=8000
minReprocessInputHeight=6000
gyroSensitivityLLS=0.04
gyroSensitivityLLSEnable=FALSE
disableFocusIndication=TRUE
overrideFlashTorchCurrent=550
overrideFlashlightCurrent=200
enableSensorHWSync=TRUE
enableSensorFpsMatch=TRUE
isSatNearRangeMode=FALSE
isVideoBokehSupported=TRUE
isVideoMimovieSupported=TRUE
isVideoLogformatSupported=TRUE
isFrontVideoBokehSupported=TRUE
isColorRetentionSupported=TRUE
isVideoFilterSupported=TRUE
AIEnhancementVersion=2
multiCameraFrameSync=TRUE
isParallelCameraDeviceSupported=TRUE
FDFilterEngine=FD_Standard_ARM
isVideoColorRetentionBackSupported=TRUE
fovcEnable=1
FDPreprocessing=GTM
miIfeCamnocBandwidthMBytes=4317
miIfeExternalBandwidthMBytes=3746
miIfeBandwidthBoostCount=1
algoNormalSupportedValue=0:99|21:99|1:39|G:33
algoHQSupportedValue=0:66|21:66|1:6|G:0
algoSuperNightSupportedValue=0:8|1:0|21:0|G:0
algoEISSupportedValue=0:16|1:0|21:0|G:0
enableGPURotation=TRUE
enableCHIPartialData=1
quickviewsupport=TRUE
sessionMaxFlushWaitTime=2000
isVideoBeautyScreenshotSupported=TRUE
superVideoFilterVersion=1
```

> 注：`overrideFlashlightCurrent` 出现两次（75 与 200），原文件如此，取值以最后一行生效。
> 这本身就是「同名键重复写」的实例，与 `xc_patch_override` 的幂等保护要防的是同一类问题。
