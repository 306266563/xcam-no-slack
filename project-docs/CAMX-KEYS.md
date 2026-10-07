# 高通 CamX 覆盖键名册

> 来源：高通平台 Camera 调试文档整理（社区版）+ 本机出厂配置实读。
> 用途：查某个键的真实名字、取值、以及它会改变什么。
> **不进模块包** —— 模块用的键写在 `profiles/` 里，本文件只是查阅用。

## 一、日志类（纯开销，关掉不影响成像）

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

### mask 是位掩码，按模块分 bit

需要精确定位某个模块日志时按位或。例如只开 AF：

```
logVerboseMask = 0x8000000      # (1<<27) = AF
```

常见位：`Sensor 1<<1` `ISP 1<<3` `HAL 1<<7` `JPEG 1<<8` `Stats 1<<9`
`FD 1<<20` `NCS 1<<23` `AEC 1<<25` `AWB 1<<26` `AF 1<<27`

## 二、调试转储缓冲（纯内存占用）

不采集调试数据时只占内存，不影响成像路径。出厂值偏大。

| 键 | 出厂常见值 | 说明 |
|---|---|---|
| `debugDataSizeAEC` | 6000 | 3A 调试数据缓冲 |
| `debugDataSizeAWB` | 550000~650000 | AWB 那个最大，有 650 KB |
| `debugDataSizeAF` | 70000 | AF 调试数据缓冲 |
| `tuningDumpDataSizeIFE` | 5000 | IFE 调参转储 |
| `tuningDumpDataSizeBPS` | 20000 | BPS 调参转储 |
| `tuningDumpDataSizeIPE` | 150000 | IPE 调参转储 |

## 三、图像转储（调试用，默认必须关）

| 键 | 取值 | 说明 |
|---|---|---|
| `imageDumpMask` | 0x0 关 | 0x1=IFE 0x2=IPE 0x4=BPS |
| `offlineImageDumpOnly` | 0 | |
| `reprocessDump` | 0 | |
| `autoImageDump` | 0 | 自动转储，产出 `.RAWMIPI` |
| `dumpSensorEEPROMData` | 0 | 会往 `/data/misc/camera/` 写 OTP 数据 |

转储落盘位置：`/data/misc/camera/` 或 `/data/vendor/camera/`。

## 四、行为开关（会改变成像或对焦，动之前想清楚）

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

## 五、明确不该碰的（会改画质或硬件配置）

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

## 六、怎么确认本机到底有哪些键

不要照抄别的机型。先看本机真实情况：

```sh
xcamctl scan keys        # 扫厂商配置文件里的键
xcamctl dump             # 打印相机属性与配置文件
```

`file|` 指令写在档位里时，目录不存在会自动跳过；
`prop-if-exists|` 在键不存在时自动跳过 —— 所以档位可以跨机型共用，
但**只有本机真有的键才会生效**，不会静默假装成功。
