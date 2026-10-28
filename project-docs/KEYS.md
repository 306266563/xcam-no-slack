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

三个 `tuningDumpDataSize*` 对应芯片里的三个硬件处理单元，是各自的调参缓冲区大小：`IFE` 图像前端（sensor 出来后的第一站，预览与拍照都过）、`IPE` 图像处理引擎（预览/录像路径）、`BPS` Bayer 处理段（拍照路径，之后接 JPEG 编码器）。IPE 值最大，与预览路径走得最频繁相符。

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

## 五、跨机型实测：小米 15 系列（dada / haotian，SM8750，HyperOS 2）

来源：真机采集（2026-10-28）。机型 24129PN74C、代号 dada、平台 sun、SoC SM8750，KernelSU 环境。
整套采集输出 187186 字节 / 4311 行，原件不入库（`local/` 在 `.gitignore` 里）。
采集脚本为 `tools/grab-camx.sh`，真机上 `su` 后执行 `sh /sdcard/grab-camx.sh`。

### 5.1 文件位置：不在 /vendor，在 /odm

`/vendor/etc/camera/` 在这台机上只有两个 JSON：

```
-rw-r--r-- 1 root root 7928 cameraopt_perf.json
-rw-r--r-- 1 root root 8032 cameraopt_vendor.json
```

**没有 camxoverridesettings.txt。** 正文在 `/odm/etc/camera/camxoverridesettings.txt`：
624 行 / 16368 字节 / 287 个键（289 行 key=value，两个键各写了两遍）。
首行 `# xiaomi dada setting file`，其下 `multiCameraLogicalXMLFile=dada.xml`。

固件层核对（2026-10-28，从完整 OTA 拆出的 `vendor.img` 1,480,765,440 字节与
`odm.img` 2,611,531,776 字节，均为 EROFS + LZ4，超块 `blocks×4096` 与实际文件大小吻合）：
全盘扫描 `camxoverridesettings` 这个字符串，vendor.img **0 处**，odm.img **1 处**，
位置在 `/odm/etc/camera/` 的目录项里。原厂只给了 odm 一份，vendor 分区从头到尾没有这个文件。
`/odm/etc/camera/` 的目录项（明文可见，275 项）包含 `camdfx_config.json`、`cameracustomize.json`、
`cameraopt.json`、`cameraopt_perf.json`、`camerascene.json`、`camxoverridesettings.txt`、
`colorsensorfactor.xml`、`com.xiaomi.dcal.*` 等。

`multiCameraLogicalXMLFile=dada.xml` 指向的 XML 本体在两个分区里都没找到；vendor.img 里
`dada.xml` 出现 3 次，两次是 ELF 内的字符串（`Cam` 与 `dada.xml` 之间隔一个 NUL 字节），一次是无关文件
`hal_uuid_map_dada.xml`。

### 5.2 各代的原厂键数

| 机型 | 代号 | 平台 | 原厂键数 |
|---|---|---|---|
| MIX 2S | polaris | sdm845 | 28 |
| 小米 10S | thyme | sm8250 | 53 |
| 小米 15 | dada | sm8750 | 287 |
| 小米 15 Pro | haotian | sm8750 | 293 |

dada 独有 263 个键（同代 haotian 的对照见 5.8）。polaris 有而 dada 没有的 18 个：
`disableAECconvergeDependency`、`dualCamLtmEnable`、`enableDualIFE`、`enableIPEDependencies`、
`fovcEnable`、`getAccelInfoUsingVendorTag`、`gravityDataReportRate`、`gyroDataReportRate`、
`ignoreChromatixRGammaFlag`、`logPerfInfoMask`、`logWarningMask`、`multiCamera3ASync`、
`overrideLogLevels`、`singleIFESupportedHeight`、`singleIFESupportedWidth`、`tintlessEnable`、
`useDeviceOrientationInFD`、`useHardcodedGamma`。

其中 `overrideLogLevels` 值得单独记一笔：polaris 上是 `0x1`，dada 上整个键都不存在。

### 5.3 模块档位的 15 个键在 dada 上的命中情况

| 键 | dada 原厂 |
|---|---|
| `debugDataSizeAEC` | 110000 |
| `debugDataSizeAF` | 110000 |
| `debugDataSizeAWB` | 250000 |
| `numPCRsBeforeStreamOn` | 1 |
| `afFullsweep` | 无 |
| `disableAECconvergeDependency` | 无 |
| `overrideDisableZSL` | 无 |
| `overrideEnableMFNR` | 无 |
| `overrideForceUsecaseId` | 无 |
| `overrideLogLevels` | 无 |
| `overrideUseAdvancedUsecase` | 无 |
| `statsProcessingSkipFactor` | 无 |
| `tuningDumpDataSizeBPS` | 无 |
| `tuningDumpDataSizeIFE` | 无 |
| `tuningDumpDataSizeIPE` | 无 |

4 个原厂已有、11 个原厂没有。按 3.6 节的规则，`xc_patch_override` 对 key=value 文件是
「键不存在就追加」，所以「原厂没有」不构成障碍——前提是 CamX 确实读这个文件，见 5.5。

### 5.4 日志类键：dada 原厂基本全开

这是 P1 想找的东西。dada 文件里与日志、转储、统计相关的键共 27 个，原厂取值如下：

| 键 | 原厂值 |
|---|---|
| `chiLogInfoMask` | `0xF03FFF` |
| `chiLogTraceMask` | `0x3FFF` |
| `chiLogWarningMask` | `0x1` |
| `logInfoMask` | `0x6C5029A` |
| `logVerboseMask` | `0x2` |
| `logConfigMask` | `0x2000002` |
| `CamxLogCoreCfg` | `0x80` |
| `traceGroupsEnable` | `0x10000000000104C2` |
| `enableTxtLogging` | 1 |
| `enableCustomLogging` | 1 |
| `enableBinaryLogging` | 0 |
| `enableXiaomiBinLogging` | 1 |
| `customLogNumber` | 10 |
| `offlineLogNumber` | 15 |
| `xiaomiBinLogNumber` | 10 |
| `offlineLoggerEnableBackupLog` | FALSE |
| `enableDRQTrace` | FALSE |
| `enable3ADebugData` | TRUE |
| `enable3ADebugDataCustomFilter` | TRUE |
| `enablePostCustomized3ADebugData` | TRUE |
| `isDump3ADebuginfoEnabled` | FALSE |
| `dumpSOTLibImageData` | `0x0` |
| `debugDataSizeAEC` | 110000 |
| `debugDataSizeAF` | 110000 |
| `debugDataSizeAFC` | 0 |
| `debugDataSizeAFD` | 1000 |
| `debugDataSizeAWB` | 250000 |

三个掩码都开得很宽：`chiLogInfoMask=0xF03FFF`、`chiLogTraceMask=0x3FFF`、
`logInfoMask=0x6C5029A`。三个日志通道全开：`enableTxtLogging` / `enableCustomLogging` /
`enableXiaomiBinLogging`。3A 调试数据一族全 TRUE。转储缓冲 `debugDataSizeAWB` 给到 250000。

早先「新平台上日志键大面积消失、收益要下调」的判断不成立——那是 Redmi K100 Pro Max 的
getprop 取样偏差（见 TODO.md 的 2026-10-27 补正）。dada 这批键不但存在，而且开着。

可减的纯开销候选（不碰成像行为）：`chiLogInfoMask`、`chiLogTraceMask`、`chiLogWarningMask`、
`logInfoMask`、`logVerboseMask`、`logConfigMask`、`CamxLogCoreCfg`、`traceGroupsEnable`、
`enableTxtLogging`、`enableCustomLogging`、`enableXiaomiBinLogging`、`customLogNumber`、
`offlineLogNumber`、`xiaomiBinLogNumber`、`enable3ADebugData`、
`enable3ADebugDataCustomFilter`、`enablePostCustomized3ADebugData`、
`debugDataSizeAEC` / `AF` / `AFC` / `AFD` / `AWB`。

不必动的：`enableDRQTrace`（原厂已 FALSE）、`isDump3ADebuginfoEnabled`（已 FALSE）、
`dumpSOTLibImageData`（已 `0x0`）、`offlineLoggerEnableBackupLog`（已 FALSE）。

**档位落地（2026-10-28）**：`profiles/device-dada/overrides.list` 已按上表补齐 —— 13 条低风险
文件键默认生效（`logInfoMask` / `logVerboseMask` / `logConfigMask` / `CamxLogCoreCfg` /
`enableTxtLogging` / `enableCustomLogging` / `customLogNumber` / `offlineLogNumber` /
`xiaomiBinLogNumber` / `enable3ADebugData` / `enable3ADebugDataCustomFilter` /
`enablePostCustomized3ADebugData` / `debugDataSizeAFD`），连同三个 `debugDataSize` 共 16 个键、
32 条 `file|` 行（vendor 与 odm 各一份）。四个语义未公开的（`chiLogInfoMask` /
`chiLogTraceMask` / `traceGroupsEnable` / `enableXiaomiBinLogging`）写成注释，需要时手动开一个试。

补在机型档而不是父档的原因：父档 `_base-qcom` 的日志项全是属性形式
（`prop-if-exists|persist.vendor.camera.logInfoMask` 等），而 dada 的 4100 余条属性里这些键
一条都没有 —— 同名的 `persist.vendor.camera.logInfoMask` / `logVerboseMask` / `logPerfInfoMask`
在 polaris 上存在，且原厂值本来就是 `0x0`。`prop-if-exists` 遇到本机没有的键直接跳过，
所以父档的日志项在 dada 上逐条失效；dada 把日志开关全写在文件里，只能走 `file|`。

两代平台以两种不同方式让原有档位在日志项上无收益：老机型属性在、但原厂已关到 0（写了是同值
重复）；新机型属性根本不存在（写了整条跳过）。

**补记：还有一类是「原厂压根没写」**。上面这 16 个键都走「原厂写了、模块压下去」的路子，
另有一条正好相反 —— `overrideLogLevels` 在 dada 的 287 个原厂键里**根本不存在**，chi-cdk
于是走内置默认 `0x1F`（bit0–4 全开，error / warn / config / info / dump 五级），而 polaris
原厂写的就是 `0x1`（只留 error）。档位已补 `overrideLogLevels|0x1`（vendor 与 odm 各一行），
现共 **17 个键、34 条 `file|` 行**。这一条是 `xcamctl check` 新增的第 3.4 步查出来的：
那一步逐个核对 `config/camx-log-keys.list` 里的 13 个日志键在本机配置文件里写没写，
专治「原厂没写、模块也没管」这个盲区。

### 5.5 写入路径：两份都写，与「CamX 读哪份」无关

先修一处自己数错的数：档位里以 `file|` 开头的有效行只有 **24 条**，覆盖 **10 个键**；
另有 33 条 `# file|` 开头的行是文档注释里的示例，不是生效配置。此前记的
「53 处 / 38 处写 vendor」是两种格式混在一起数的，作废。

按 `(文件名, 键)` 聚合，这 10 个键**每一个都在两个目录各写一份**：

| 档位 | 生效 file\| 行数 | 覆盖键数 |
|---|---|---|
| fast-camera | 16 | 8 |
| platform-qcom | 4 | 2 |
| _base-qcom（模板） | 4 | 2 |

十个键：`debugDataSizeAEC`、`debugDataSizeAF`、`debugDataSizeAWB`、`numPCRsBeforeStreamOn`、
`overrideDisableZSL`、`overrideLogLevels`、`statsProcessingSkipFactor`、
`tuningDumpDataSizeBPS`、`tuningDumpDataSizeIFE`、`tuningDumpDataSizeIPE`。

**结论：模块本来就规避了这个不确定性。** `overrides.list` 对每个键同时写
`/vendor/etc/camera/` 与 `/odm/etc/camera/` 两份，值是同一个，CamX 读哪份都读到模块要的值；
只读 odm 时，新建的 vendor 那份是死文件，无害。

固件层证据（见 5.1 末段）：dada 的 vendor 分区没有这个文件，原厂只在 odm 放了一份，
说明 odm 那份一定被读。vendor 那份读不读，不影响最终值。

残余风险只剩一条，与「读哪份」无关：**odm 分区能不能写下去**。vendor 是 A/B 只读分区、
模块的挂载接管已在 polaris 上验证过；odm 在 dada 上是不是同一套机制，还没有真机证据。
验证方法：装模块后 `ls -l /odm/etc/camera/camxoverridesettings.txt`，看内容是不是模块写的值。

四台真机的实际位置（全部来自固件镜像或真机采集，非传闻）：

| 机型 | 平台 | 原厂位置 | 字节 | 键数 |
|---|---|---|---|---|
| polaris（MIX 2S） | sdm845 | `/vendor/etc/camera/camxoverridesettings.txt` | 680 | 27 |
| thyme（小米 10S） | sm8250 | `/vendor/etc/camera/camxoverridesettings.txt` | 1527 | 53 |
| dada（小米 15） | sm8750 | `/odm/etc/camera/camxoverridesettings.txt` | 16368 | 287 |
| corot（K60 至尊版） | mt6985 | 无（联发科，不走 CamX） | — | 0 |

**位置由厂商决定，不是 CamX 写死的。** 同一条高通 CamX 链路，sdm845 与 sm8250 放 vendor，
sm8750 挪到 odm，联发科整个不用。所以「CamX 规定读哪个路径」这种说法不成立。

**代码层证据（2024 年的公开拆解，比此前所有转述都硬）：** `OverrideSettingsFile::Initialize()` 是
一个 `for` 循环套目录数组 `OverrideSettingsTextFileDirectories`：逐个拼出
`<目录>/camxoverridesettings.txt` 去 `FOpen`，打不开就试下一个，打得开就逐行解析进哈希表。
**循环里没有 break**，所以多个目录下都有这个文件时每一个都会被解析，后读到的值覆盖先读到的同名键。
该文给出的这版代码里，`camxosutils.h` 另有 `static const CHAR OverrideSettingsPath[] = "/vendor/etc/camera";`，
说明 **odm 那条是厂商往数组里加的，不是 CamX 自带**。

这把 5.5 的结论钉死了：读哪份不是「二选一」，而是**按数组顺序全部读、后者覆盖前者**。数组里 odm
排 vendor 之后时，odm 那份说了算；排之前时 vendor 那份覆盖 odm。两种排法对模块都无害，因为两份同值。

来源：CSDN《深入理解Android Camera架构四-高通CamX-CHI》（2024-04-20）的
`camxoverridesettingsfile.cpp` 与 `camxsettingsmanager.cpp` 片段。这是某厂商版本的片段，未经高通
确认，但函数名、变量名与循环结构不像编的，可信度高于此前所有二手转述；具体数组内容仍未公开。

唯一可靠的判定方式是真机读日志：CamX 拉起相机会打印它加载了哪个配置文件。
`tools/probe-camera.sh` 的 `CAMX_LOAD_TRACE` 段就是干这个的——清空 logcat 缓冲，
等机主开一次相机，再按文件名与 override 关键字过一遍。

### 5.6 镜像提取方法与局限

`tools/erofs.py` 读这两个镜像时目录解析不完整：vendor.img 的 `/etc` 只列出 41 项，
`camera` 之类 a~r 开头的名字整段缺失，名字区末尾还拼接进了相邻 inode 的原始字节。
`/vendor/etc/camera/cameraopt_perf.json`（7928 字节）与 `cameraopt_vendor.json`（8032 字节）
因此没提出来。装 `lz4`（pip）后压缩数据能解，目录边界仍然算错。
需要这两个 JSON 的内容时，直接在真机上 `cat` 比修工具快。

### 5.7 原文照录（289 行 key=value）

```
multiCameraLogicalXMLFile=dada.xml
enableNCSService=TRUE
enableNCSQSEE2=TRUE
enableAONUsecase=TRUE
isActuatorNCSServiceEnable=TRUE
isEarlysettingsEnable=TRUE
isActuatorEarlyInitEnable=FALSE
pdafHWEnable=TRUE
disablePDAF=FALSE
disableFocusIndication=TRUE
MetaBufferPreAllocMask=0x0a0701
enable3ADebugData=TRUE
enable3ADebugDataCustomFilter=TRUE
enablePostCustomized3ADebugData=TRUE
debugDataSizeAWB=250000
debugDataSizeAEC=110000
debugDataSizeAFC=0
debugDataSizeAFD=1000
debugDataSizeAF=110000
enableTxtLogging=1
enableBinaryLogging=0
enableXiaomiBinLogging=1
xiaomiBinLogNumber=10
offlineLogNumber=15
offlineLoggerEnableBackupLog=FALSE
raiserecoverysigabrt=TRUE
numConsecutiveRecovery=3
logInfoMask=0x6C5029A
logVerboseMask=0x2
logConfigMask=0x2000002
CamxLogCoreCfg=0x80
chiLogInfoMask=0xF03FFF
chiLogWarningMask=0x1
enableCustomLogging=1
customLogNumber=10
enableSignal35Tombstone=FALSE
chiLogTraceMask=0x3FFF
traceGroupsEnable=0x10000000000104C2
enableDRQTrace=FALSE
overrideFlashTorchCurrent=85
overrideFlashVideoLightCurrent=85
overrideFlashSnapshotLightCurrent=85
overrideFlashPreviewLightCurrent=85
overrideTorchScanCurrent=85
FlashTorchCurrentSwitch=TRUE
FlashTorchTemperatureLevels=1@25|2@50
overrideFlashSnapshotLightDuration=5000
SelectTuningDataByRegion=TRUE
NeedCNTuningDataRegion=hk|tw|mo|jp|mm|th|kh|la|vn|ph|my|sg|bn|id|tl|in
NeedCNAndGLTuningDataBuildRegion=global
DisplayLeicaStyle=TRUE
enableMallopt=1
enableSensorBitSwitch=FALSE
wideBinningModeSwitchThre=0:0:9999:9999:9999:9999|0:9999:9999:9999:9999|1:1:9999:9999
wideBinningModeSwitchThre3Part=1:1:9999:9999:9999:9999|0:9999:9999:9999:9999|0:0:9999:9999
isVideoLogformatSupported=1
isVideoLogBitformatSupported=10
videologformatConfigurations=8@24|8@30|8@60
isVideoLogformatForEncodecSupported=FALSE
isFrontVideoBokehSupported=TRUE
isVideoFilterSupported=TRUE
superVideoFilterVersion=1
isVideoMimovieSupported=TRUE
minReprocessInputWidth=0x1FFF
minReprocessInputHeight=0x1FFF
overrideVideoDataspace=2
enableAIHighLight=TRUE
isCinelookSupported=TRUE
CinelookConfigurations=5@30|6@24|6@30|8@24|8@30
EnableSeamlessStgCapture=8
EnableSeamlessStgCam=0x1
enableAutoHDRCapability=1
VideoHDRPreferredMode=1
isDolbyHDREISSupported=TRUE
VideoHdrConfigurations=1@8@24|1@5@30|1@6@30|1@8@30|2@5@30|2@6@30|2@8@30
VideoHdrAvailableConfigurations=100:1080P@30|100:1080P@60|100:4K@24|100:4K@30|100:4K@60
VideoHdrAvailableConfigurationsForFontCamera=100:1080P@30|100:4K@30
allLensDolbySupport=TRUE;
allLensDolbyConfig=7:1080P@30|6:1080P@60|7:4K@24|7:4K@30|6:4K@60
VideoNightConfigurations=6@24|8@24
enableDCG14bitOfflinePreview=TRUE
whichCamSupportedSlowMotion=0xF
satSensorPolicyMask=17
multiCameraEnable=TRUE
isPhyicalMultiCameraSupported=TRUE
enableMFLOEMCustomization=TRUE
enablePostZoomFOV=1
maxDigitalZoom=60.0
videoSATSupportedRange=0x8F9F
satFallbackSwitch=0x02
disFbZoomRatio=0:0:0:0:0:0|0:0:0:0:0:0
luxFbZoomRatio=0:0:2.6:20:0:0|0:0:2.6:15.1:0:0
satFallbackT2W=0:0:410:370|0:0:370:330
satFallbackDelta=5:0:0:0:0|-5:0:0:0:0
SATWrapperType=2
enablePreviewFusion=TRUE
enableEarlyPipelineActivate=TRUE
enableSatZoomingButton=TRUE
satEnableNonCameraParameters=TRUE
satDisableOisCenteringOn=TRUE
isSatDistinguishVideoMode=TRUE
enableOverrideOFEOutputROI=0x3
validateOverrideOFEOutputROIUsingOEMConfig=0x1
enableQPDR=TRUE
EnableMultiPassISPRemosaic=FALSE
disableSATFusion=TRUE
xiaomiMaxRAWSizes=6
VideoHDRSupportFeature=0x10
enableInSensorZoom=TRUE
enableVideoInSensorZoom=FALSE
ISZEnableCameraRole=0x6
enableSnapshotOnlyInSensorZoom=FALSE
ISZThresholdInterval=1:360:420|1:360:420
ISZ3PartEnableCameraRole=0x02
ISZ3PartThresholdInterval=1:360:420|1:360:420
extendISZRangMax=19.9999
ISZSupportedCase=0xF
enableMFLSensorModeSelection=TRUE
enableInSensorZoomForOnlyPhysicalStream=TRUE
isSwitchAnimationSupported=TRUE
minDigitalZoomVideo=0.6
maxDigitalZoomVideo=15.0
satZoomButton=0.6:1:2:4:5:10:70|0.6:1:2:4:5:10:15
satZoomTime=950|590|2000|1000
satStreetFeatureMask=0x1F
minAuxFPS=10
enableSATWideAlwaysOn=TRUE
enableAuxAFAssist=TRUE
isSatPipSupported=TRUE
satPipCameraRoleId=3
satPipZoomRatioStarted=20.0
satPipOFECropFactor=0:0|408:306|1064:798|0:0
sat3PartFallbackSwitch=0x03
sat3PartFallbackEnbale=TRUE
sat3PartFallbackW2UW=0:0:9999:9999|0:0:9999:9999
fb3PartZoomRatio=1:10.1:100:100
halBufferCacheMax=8
enableMCXPipelineFlushMask=0x0
enableSOTTracker=TRUE
enableSOT=TRUE
dumpSOTLibImageData=0x0    // debug control flag
enableAI=1
overrideAIStrengthControlFactor=2
enableNCSOFD=1
enableBackPropagateLowerAISegCatMap=1
isBeautyVersion=72
isGLBeautyVersion=71
enableEGLCache=TRUE
isBeautyOptionConfigSupported=1
isBeautyRemoveNevusSupported=1
isBeautyMakeupGenderSupported=1
isBeautyManufactorAlgo=1
isAIBeautySupported=1
isAIBeautyGLSupported=0
isVideoBeautifierSupported=TRUE
isVideoBeautyEISSupported=TRUE
isVideoBeautyScreenshotSupported=TRUE
enableFaceAnimationFront=TRUE
MIVISuperNightSupportMask=0x3C1F0F3F
SupernightSEManualEVMask=0x0300FBF1
SupernightManualEVMask=0x0300FBF1
SupernightSEManualEVMaskForTele=0x03011DF1
SupernightManualEVMaskForTele=0x03011DF1
SupernightSEManualEVMaskForUW=0x030122F1
SupernightManualEVMaskForUW=0x030122F1
SupernightSEManualEVMaskForFront=0x020122F1
SupernightManualEVMaskForFront=0x020122F1
UIRelatedMetas=xiaomi.supernight.checker|xiaomi.ai.asd.DepthExtend|xiaomi.ai.misd.NonSemanticScene|xiaomi.ai.asd.asdExifInfo|xiaomi.ai.asd.SmartAE
EnableLowFpsForSATnNight=TRUE
isFrontBokehHDRsupported=1
offsetForNewStyleTuningParam=100
dualStyleOperationMode=9002|9000|9008|800A|9005|900B|900C|900D|900E|8032|8034
videoSizeCameraId=0xF
VideoSizeOpMode=8004|8019|8032|8033|8034|f010|8024
enableOisGyroSwitch=TRUE
is30fpsDynamicSupported=TRUE
is60fpsDynamicSupported=TRUE
dynamicFpsSupported=0@30|0@60|1@30|1@60|2@30|2@60|3@30|3@60|4@30|4@60|5@30|5@60
isVideoHDRSupportSetFreq=0
iseispreviewSupported=TRUE
vsquality=5@30|6@30|6@60|8@30|8@60|3001@24
isFrontVHdrSupported=TRUE
EISv2DisableAccel=1
EISv3DisableAccel=1
EISv2DisableOIS=0
EISv3DisableOIS=0
enableDMEbasedMCTF=1
enableVIULLProcessing=TRUE
isMiMotionSupported=TRUE
iseispreviewSupported=TRUE
EISOISMode=2
is3rdEISV2Enabled=TRUE
isDump3ADebuginfoEnabled=FALSE
isPreviewZoomEISSupported=1
isZoomEISPipSupported=1
isFront4K60fpsSupport=TRUE
isUW4K60fpsSupport=TRUE
availableFrontMaxResolutions=5@30|6@30|6@60|8@30|8@60
isLivePhotoEISSupported=0
extraBufferAlloc=0
multiCameraFPSMatchMask=0x1
XiaomiTrackAFSupportedMask=3
XiaomiTrackAFUseNewCoordinate=TRUE
XiaomiVideoTrackAFQuality=5@30|6@30|8@24|8@30
isLivePhotoEISSupported=1
enableMotionCapture=0x1919
isUltraRawSupported=true
isHdRawSupported=true
UltraRawFeatureMask=0x1367
isPortraitRepairSupportMask=0x26
isLargeRamPortraitRepairSupportMask=0x2e
enableTOFInterface=TRUE
isTofIntfTypeQSEE=TRUE
tofModeSupported=1
isstableDiffusionSRSupported=16847873
enableBackFlicker=TRUE
enableSpectralSensor=TRUE
MiBackSpectralSensorName=ColorSensor
enableALSLightSensor=TRUE
xiaomi3AFeaturesMask=0x7
luxIndexThreasholdForFlicker=400
enablePixelStatsNode=TRUE
AEExposureAdjustRatio=2
numPCRsBeforeStreamOn=1
is3rdPCREnabled=TRUE
AESyncRatiosVersion1=2850@4.40,3.55|4000@4.60,3.73|5000@4.65,3.75|6500@4.00,3.95
enableXiaomiMLAWBSnapshot=FALSE
isCustomQualitySupported=TRUE
XiaomiCIQLutConfigMask=0x3
customColortemperatureGainRatio = 1.1658:0.8346|1.1583:0.7424|1.1350:0.7806|1.1749:0.7238|0.8633:1.2862|0.8189:1.4421|0.7849:1.4663|0.8044:1.4977
customColortuneGainRatio = 1.1212:1.1997|1.1503:1.2415|1.1622:1.2363|1.1784:1.2370|0.8825:0.8658|0.8898:0.8535|0.8819:0.8389|0.9093:0.8199
customEntryCount = 800
enableECinMCTFProcessing=FALSE
enableOISHwSyncMode=TRUE
enableApoisQSEE2=TRUE
enableOISExposureSyncMode=TRUE
enableOISOptimization=TRUE
enableOISModeByFocus=TRUE
triggerSyncoffDistance=1.26
EnableWideFixedMaster=TRUE
oisSyncMode = 1
reconnectCountOfHeartBeatMgr=50
AIEnhancementVersion=2
EnableSNPECONFIG=FALSE
enableDynamicModeSwitchVCUpdate=TRUE
enableDRV=FALSE
enableHwBinary=TRUE
isdepthExpandSupported=TRUE
enableGPURotation=TRUE
isEdgeWideLDCSupported=TRUE
stylizationType=6
bokehPreviewInputBufferAlignment=0
bokehPreviewOutputBufferAlignment=0
disableSR=TRUE
reduceFrontFPS=FALSE
xiaomiAFParklensAsync=TRUE
xiaomiAFParklensSync=TRUE
ActuatorPowersavingThreadTime=2000
OISPowersavingThreadTime=3000
sensorModuleNumber=4
EnableSensorProbeOptimization=TRUE
SensorModuleRetryTimes=3
overrideMinIPEHeight = 960
lowResHeightThreshold = 600
enableDoCaptureDumpMoveExif=TRUE
enableFDResultsFilter=TRUE
enableFDFullStreamDimension=FALSE
mlshortGain=128.0
nofacemlEnable=1
drcThreshold=2.0
disable3PartLowLight=TRUE
enableFDManagerThreading=FALSE
enableApoisParklens=TRUE
powerSaveCodeForOis=200|3900|200|3900|1
panshotSupported=1
panshotMaxZoomRatio=3.0
isEnable3rdMFNR=1
videoDurationMask=0x3C
enableCmdBufferOptimization=FALSE
crcErrorDivisor=65535
enableInternalKMDRecovery=TRUE
enableForceFullRecoveryForCRC=FALSE
enableAutoEQ=TRUE
enableXiaomiCalibrationUpdate=TRUE
cameraIdForCalibration=2|3
enableMiCamSchedCaseMask=0x7
oisPixelPerHallLSB=0.035959|0.037967
MIGMESupport=1
supportISZFor3rd=FALSE
```

> 注：`isLivePhotoEISSupported` 与 `iseispreviewSupported` 在原文各出现两次，原文件如此，
> 未去重，取值以最后一行生效。文件里另有 `//MMFNR` 注释行和一张
> `1 << 0  Unlimited recording time of 8K` 的位说明表，不属于 key=value 格式，未收录。

### 5.8 同代对照：小米 15 Pro（haotian）

第二份真机采集（`dada-camx(2).txt`，4369 行）来自同平台另一台机器：

```
device=haotian
model=2410DPN6CC
platform=sun
soc=SM8750
```

文件位置与 dada 完全相同：`/vendor/etc/camera/` 只有 `cameraopt_perf.json`（7928 字节）与
`cameraopt_vendor.json`（8032 字节），**没有 camxoverridesettings.txt**，`cat` 直接报
`No such file or directory`。正文在 `/odm/etc/camera/camxoverridesettings.txt`，首行
`# xiaomi haotian setting file`，其下 `multiCameraLogicalXMLFile=haotian.xml`，293 个键
（dada 287 个）。

两台各写各的文件，不是共用平台配置——`# xiaomi dada setting file` 与
`# xiaomi haotian setting file` 这两行就是证据。

haotian 独有 24 个键：

```
BinaryConfigFileSize        OISZoomModeSwitch           QuickCameraSupported
disableLightSensorInTorch   dumpNodeProcessingInfo      enableBinaryConfigLogging
enableResortSensorData      enableVideoExif             isSatFollowFingersOpt
isSatNearRangeSupported     isTofIntfTypeQSEE2          isfusionSupported
miReduceHalRequests         multiTofMode                nodeResponseTime
oisSyncMode                 overrideOFECaptureClockBoostFactor
overrideOFEDefaultClockBoostFactor
overrideOFEPreviewClockBoostFactor
satFallbackW2UW             sessionMaxFlushWaitTime     sessionResponseTimePadding
shakingOptimization         thresholdsthresholds        xiaomiBinConfigLogNumber
```

dada 独有 18 个键：

```
CamxLogCoreCfg              EISOISMode                  EISv2DisableOIS
EISv3DisableAccel           EISv3DisableOIS             NeedCNAndGLTuningDataBuildRegion
NeedCNTuningDataRegion      SelectTuningDataByRegion    chiLogWarningMask
enableOISExposureSyncMode   enableOisGyroSwitch         isAIBeautyGLSupported
isActuatorEarlyInitEnable   isFrontBokehHDRsupported    isTofIntfTypeQSEE
logVerboseMask              numConsecutiveRecovery      triggerSyncoffDistance
```

日志类键上两台只有六处不同：

| 键 | dada | haotian |
|---|---|---|
| `logInfoMask` | `0x6C5029A` | `0x100000000685029A` |
| `logConfigMask` | `0x2000002` | `0x2000000` |
| `logVerboseMask` | `0x2` | 无此键 |
| `CamxLogCoreCfg` | `0x80` | 无此键 |
| `chiLogWarningMask` | `0x1` | 无此键 |
| `dumpNodeProcessingInfo` | 无此键 | `TRUE` |

其余 11 个日志键取值完全一致：`chiLogInfoMask=0xF03FFF`、`chiLogTraceMask=0x3FFF`、
`traceGroupsEnable=0x10000000000104C2`、`enableTxtLogging=1`、`enableCustomLogging=1`、
`enableXiaomiBinLogging=1`、`enable3ADebugData=TRUE`、`enable3ADebugDataCustomFilter=TRUE`、
`enablePostCustomized3ADebugData=TRUE`、`debugDataSizeAEC=110000`、`debugDataSizeAF=110000`、
`debugDataSizeAFD=1000`、`debugDataSizeAWB=250000`。

结论：同代同平台的日志开销结构一致。v1.1.7 因此把 17 个 CamX 日志键从
`profiles/device-dada/` 上移到 `profiles/soc-qcom-8elite/`——该档头注释写明覆盖
dada（小米 15）、haotian（15 Pro）、miro（K80 Pro），一份配置三台都能吃到；
`device-dada` 现在不放配置，只留机型说明。

## 六、CamX 日志开关的公开机制

来源：[guoben/LearnCamera · CamX-log系统详解.md](https://github.com/guoben/LearnCamera/blob/main/CamX-log%E7%B3%BB%E7%BB%9F%E8%AF%A6%E8%A7%A3.md)
（2026-10-28 取得全文，本地副本 `local/refs/log2.md`）。这是目前找到的唯一一份讲清了
`camxoverridesettings.txt` 键名与取值语义的公开文档，与 polaris/thyme/dada 三台真机
采到的键名逐条对得上，可信。

### 6.1 四种开关方式，只有一种对本模块有用

| 方式 | 做法 | 适用 |
|---|---|---|
| 1 | 改 `camx/src/settings/common/camxsettings.xml` 的 `DefaultValue`，重编 `camera.qcom.so` | 代码提交 |
| 2 | `setprop <SetpropKey> <值>` | 临时验证；`Dynamic` 为 FALSE 的节点失效 |
| 3 | 把 `键=值` 写进 `camxoverridesettings.txt` | **与 xml 配置无关，一直生效** |
| 4 | 改 `sys/module/cam_debug_util/parameters/debug_mdl` | 只对 kernel 模块 |

另有一处值得记下：本机收集的 14 篇中英文资料（含高通官方架构走读、CSDN/简书转载、
本文档的原始出处）在写到这个文件时**无一例外都只写 `/vendor/etc/camera/`**，
没有一篇提到 `odm`。说明「放到 odm」是厂商在 sm8750 一类的平台上自己改的，
不是 CamX 的通用行为。

方式 3 是模块唯一能用的。文档原话「与 xml 配置无关，一直可以生效」——包括 `Dynamic`
为 FALSE、连 setprop 都改不动的节点（`overrideLogLevels` 正是 FALSE）。

### 6.2 键名取 `VariableName`，不是 `SetpropKey`

`camxsettings.xml` 里一个设置项长这样：

```xml
<setting>
    <Name>Info log mask</Name>
    <VariableName>logInfoMask</VariableName>
    <SetpropKey>persist.vendor.camera.logInfoMask</SetpropKey>
    <DefaultValue>0</DefaultValue> <!--0x1C080-->
    <Dynamic>TRUE</Dynamic>
</setting>
```

写进 `camxoverridesettings.txt` 的是 **`logInfoMask=0x2`**，不是
`persist.vendor.camera.logInfoMask=0x2`。模块档位用的正是前者，格式正确；
`persist.*` 那套是 setprop 入口的名字，两个入口两套键名。

### 6.3 两套键的取值语义完全不同

**CamX 侧（`logInfoMask` / `logVerboseMask` / `logConfigMask` / `logWarningMask`）：
32 位，每一位 = 一个模块。**

| bit | 模块 | bit | 模块 | bit | 模块 | bit | 模块 |
|---|---|---|---|---|---|---|---|
| 0 | AFD | 8 | JPEG | 16 | Core | 24 | Meta |
| 1 | Sensor | 9 | Stats | 17 | HWL | 25 | AEC |
| 2 | Tracker | 10 | CSL | 18 | Chi | 26 | AWB |
| 3 | ISP | 11 | App | 19 | DRQ | 27 | AF |
| 4 | PProc | 12 | Utils | 20 | FD | 28 | SWP |
| 5 | MemMgr | 13 | Sync | 21 | IQMod | 29 | Hist |
| 6 | Power | 14 | MemSpy | 22 | LRME / CVP | 30 | BPS |
| 7 | HAL | 15 | Format | 23 | NCS | 31 | DebugData |

原文把 LRME 与 CVP 都写成 `1 << 22`，属文档笔误，照抄并标注，实际以 bit22 为准。

**chi-cdk 侧（`overrideLogLevels`）：32 位，每一位 = 一个日志等级。**

bit0 error / bit1 warning / bit2 config / bit3 info / bit4 dump / bit5 verbose / bit6 log。
文档原话「Bits 0,1,2,3,4 are enabled by default」，`DefaultValue` 注释 `0x1F`。

所以「关日志」是两种不同操作：CamX 侧清模块位，chi-cdk 侧清等级位（`0x1F` → `0x1`）。

位表交叉验证：三个独立来源给出的例子与上表逐位吻合——

- 《Qcom-Camx-架构（二）》：`logWarningMask=0x82` = bit1 + bit7，原文自注「Sensor 和 HAL 的 group」；`logInfoMask=0x50080` = bit7 + bit16 + bit18，原文自注「hal/core/chi」。
- 《高通 Camera Camx 架构》（程序员 Android，titan17x 世代）：推荐「开启全部日志」用 `overrideLogLevels=0x1F`、`logInfoMask=0x40080`、`logVerboseMask=0x40000`。按上表 `0x40080` = bit7 + bit18（HAL + Chi）、`0x40000` = bit18（Chi verbose）、`0x1F` = chi-cdk 侧 bit0–4 全开，与上表吻合。该文 pipeline 名带 `Miui` 前缀（`MiuiZSLSnapshotJpeg`、`MiuiZSLPreviewRaw`），说明其源码树为小米定制。

三个来源对同一套位定义给出相同结论，位表可用。

### 6.4 三台机型原厂的日志设置

| 键 | polaris（MIX 2S） | thyme（小米 10S） | dada（小米 15） |
|---|---|---|---|
| `logInfoMask` | `0x0` | `0x0` | **`0x6C5029A`** |
| `logVerboseMask` | 无 | 无 | **`0x2`** |
| `logConfigMask` | 无 | 无 | **`0x2000002`** |
| `overrideLogLevels` | `0x1` | `0x1` | 无（用默认 `0x1F`） |
| `chiLogInfoMask` | 无 | 无 | **`0xF03FFF`** |
| `chiLogTraceMask` | 无 | 无 | **`0x3FFF`** |

按 6.3 的位表解码 dada 的三个 CamX 掩码：

- `logInfoMask=0x6C5029A` → 11 个模块的 info 日志全开：
  Sensor、ISP、PProc、HAL、Stats、Core、Chi、LRME/CVP、NCS、AEC、AWB
- `logVerboseMask=0x2` → Sensor 的 verbose 开着
- `logConfigMask=0x2000002` → Sensor + AEC 的 config 开着

`chiLogInfoMask` / `chiLogTraceMask` 是小米在 chi 层自加的键，不在公开文档体系内，
置位分别是 bit0–13 加 bit20–23 与 bit0–13 全置，语义未知，只能当定性证据。

**这是 dada 与老机型最大的差别**：polaris 与 thyme 出厂就把 CamX info 日志全关了
（`logInfoMask=0x0`），dada 反着来，11 个模块全开、chi 层再叠一套。开关一次相机的日志
写盘量不是一个量级，模块在这里的收益比在 polaris 上大得多。

### 6.5 对档位的具体含义

`fast-camera` 档位现在的写法：

```
prop-if-exists|persist.vendor.camera.logVerboseMask|0x0
prop-if-exists|persist.vendor.camera.logInfoMask|0x0
prop-if-exists|persist.vendor.camera.logWarningMask|0x0
file|/vendor/etc/camera|camxoverridesettings.txt|overrideLogLevels|1
file|/odm/etc/camera|camxoverridesettings.txt|overrideLogLevels|1
```

- 前三行走 setprop，键名用 `SetpropKey` 形式，正确。
- 后两行走文件，键名用 `VariableName` 形式，也正确。
- dada 的 PROPS 里确实有 `persist.vendor.camera.logInfoMask`，`prop-if-exists` 能设上，
  `0x6C5029A` → `0x0`，11 个模块的 info 日志直接关掉。
- `overrideLogLevels=1` 把 chi-cdk 从默认 `0x1F` 压到只剩 error。
- **未覆盖**：`chiLogInfoMask`、`chiLogTraceMask` 这两个 dada 独有的键，档位里没写。
  补 `0x0` 是新的候选优化点，但 chi 层日志关太狠是否会让厂商逻辑走进异常分支，
  没有证据，需真机试。

### 6.6 属性也能覆盖同一套 settings，且可能不用重启

`SettingsManager::Initialize()` 里连着调了两个加载函数：

```c
result = LoadOverrideSettings(m_pOverrideSettingsStore);            // 读 camxoverridesettings.txt
if (CamxResultSuccess == result) {
    result = LoadOverrideProperties(m_pOverrideSettingsStore, TRUE); // 读属性
}
```

即 `persist.vendor.camera.*` 那套属性与文件是**同一个 settings 结构体的两个入口**，属性后加载、
覆盖同名键。这解释了为什么档位里 `prop-if-exists` 那三行能生效。

更能用的一点在 `Session::ProcessRequest()`：

```c
const SettingsManager* pSettingManager = HwEnvironment::GetInstance()->GetSettingsManager();
if (TRUE == pSettingManager->GetStaticSettings()->dynamicPropertiesEnabled) {
    const_cast<SettingsManager*>(pSettingManager)->UpdateOverrideProperties();
}
```

**每个 request 都重读一次属性**——只要 `dynamicPropertiesEnabled` 为真，改属性就是下一帧生效、
不必重启相机。另一处同理：`process_capture_request` 里 `enableLiveTuning == 1` 时每 5 帧调一次
`GetSensorInfo(cameraID)`，那是 live tuning 的刷新口。

对模块的意义（**尚未验证，是待办不是结论**）：

- 档位现在全靠文件，改完要重启一次相机。若原厂 `dynamicPropertiesEnabled` 为真，走 setprop
  改日志类键可以做到热生效。
- 前提两条：该键在 `camxsettings.xml` 里有 `SetpropKey`（见 6.2，键名与属性名不是一回事）；
  `dynamicPropertiesEnabled` 本身是否为 TRUE 未知，它也是 settings 的一个键，能用文件或属性改。
- 验证办法：装模块后 `setprop persist.vendor.camera.logInfoMask 0x0`，不重启，直接开一次相机，
  看 logcat 里 CamX 的日志量有没有变化。

来源同上（CSDN 2024-04-20 的 `camxsettingsmanager.cpp`、`camxsession.cpp`、
`camxhal3.cpp` 片段），同样未经高通确认。

### 6.7 清单之外还有这些日志类键

`config/camx-log-keys.list` 是手工维护的，只收了最常用的一批。两台真机的原厂文件里还有一批命名
同样指向日志与调试的键没被收进来。`xcamctl check` 第 3.4 步现在会按命名模式（含 `log` / `dump` /
`trace`，排除 `Logical`）扫一遍本机文件，把清单没收录的报出来。

小米 15（dada）原厂文件里未收录的 10 个：

| 键 | 原厂值 | 说明 |
|---|---|---|
| `enableBinaryLogging` | `0` | 二进制日志总开关，已关 |
| `offlineLoggerEnableBackupLog` | `FALSE` | 离线日志备份，已关 |
| `enableDRQTrace` | `FALSE` | DRQ 依赖调度的 trace，已关 |
| `dumpSOTLibImageData` | `0x0` | SOT 库图像 dump，已关 |
| `isDump3ADebuginfoEnabled` | `FALSE` | 3A 调试信息 dump，已关 |
| `enableDoCaptureDumpMoveExif` | `TRUE` | 拍照 dump 时搬运 exif |
| `isVideoLogformatSupported` | `1` | 视频日志格式支持 |
| `isVideoLogBitformatSupported` | `10` | 视频日志位格式支持 |
| `videologformatConfigurations` | `8@24\|8@30\|8@60` | 视频日志的帧率配置 |
| `isVideoLogformatForEncodecSupported` | `FALSE` | 编解码侧视频日志，已关 |

小米 15 Pro（haotian）多出 3 个、少 1 个：

| 键 | 原厂值 | 说明 |
|---|---|---|
| `dumpNodeProcessingInfo` | `TRUE` | 节点处理信息 dump，原厂开着 |
| `enableBinaryConfigLogging` | `0` | 配置二进制日志，已关 |
| `xiaomiBinConfigLogNumber` | `5` | 配置二进制日志缓冲个数 |

（haotian 没有 `enableDoCaptureDumpMoveExif`。）

这些目前都不进档位。它们大多原厂已经关着，改了没有收益；剩下几个（`dumpNodeProcessingInfo`、
`enableDoCaptureDumpMoveExif`、视频日志格式那四条）语义没有公开依据，`isVideoLogformatSupported`
这类改成 0 有可能连视频 EIS 的数据通道一起关掉，属于改对了没好处、改错了很麻烦。等真机有量化手段
再逐个验。

第 3.4 步把它们报出来，是为了让人知道清单不是全集，换机型时能看见厂商又换了什么名字。

