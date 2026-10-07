# 从官方固件里挖出来的实证数据

> 这份文档记录的是**从真实固件镜像里读出来的事实**，不是文档推断。
> 用途：给模块的键名选择、机型数据、能力边界提供实物依据。
>
> 读取方法见 `tools/lpunpack.py`（拆 super.img）与 `tools/erofs.py`（读 EROFS）。

---

## 一、读了哪些固件

| 机型 | 代号 | 固件 | Android | 分区格式 |
|---|---|---|---|---|
| 小米 MIX 2S | polaris | `OS4.0.0.31.XPCCNXM.D01`（2026-09） | 17 | ext4（sparse） |
| 小米 MIX 2S | polaris | `V12.5.1.0.QDGCNXM`（2021-07） | 10 | ext4（sparse） |
| Redmi Note 11T Pro | xaga | `OS2.0.3.0.ULOCNXM`（2025-03） | 12（SDK 31） | EROFS（LZ4），在 super.img 里 |

---

## 二、MIX 2S（polaris / 骁龙 845）

### 2.1 `camxoverridesettings.txt` —— 两个版本**逐字节相同**

```
/vendor/etc/camera/camxoverridesettings.txt   680 字节
SHA256 = 7F659AB28FB7BA10084C73BBF60D05E7AFB6BAE7087F474A88EA40907DE2AEBF
（Android 10 与 Android 17 两个版本完全一致）
```

完整内容（27 个键，副本见 `references/polaris-camxoverridesettings.txt`）：

```
dualCamLtmEnable=TRUE              enableIPEDependencies=TRUE
ignoreChromatixRGammaFlag=FALSE    useHardcodedGamma=FALSE
singleIFESupportedWidth=4928       singleIFESupportedHeight=3696
multiCameraEnable=TRUE             disablePDAF=FALSE
tintlessEnable=TRUE                disableAECconvergeDependency=FALSE
disableFocusIndication=1           multiCamera3ASync=MultiCamera3ASyncQTI
fovcEnable=0                       overrideFlashTorchCurrent=300
enableNCSService=TRUE              enableDualIFE=TRUE
logPerfInfoMask=0                  logInfoMask=0
logWarningMask=0                   overrideLogLevels=7
debugDataSizeAEC=6000              debugDataSizeAWB=650000
debugDataSizeAF=70000              gyroDataReportRate=0
gravityDataReportRate=0            enableOISOptimization=TRUE
useDeviceOrientationInFD=TRUE      getAccelInfoUsingVendorTag=FALSE
```

**两个必须写进文档的结论：**

1. **厂商 5 年跨版本没动过这个文件** —— 键名是稳定的，模块选键名的方向没错。
2. **日志键厂商本来就已经是 0**（`logPerfInfoMask=0` / `logInfoMask=0` / `logWarningMask=0`）
   → 模块的「技术①降低 HAL 开销」在 MIX 2S 上**收益为零**，因为它没被拖累。
   这条必须诚实写出来，不能笼统宣传"关日志能省算力"。

### 2.2 ⭐ `morpho_lowlight4.0.xml` —— 真正的画质抓手

```
/vendor/lib/camera/components/etc/morpho_lowlight4.0.xml              14,680 字节
/vendor/lib/camera/components/etc/morpho_lowlight4.0_adrc_high.xml    17,084 字节
/vendor/lib/camera/components/etc/morpho_lowlight4.0_adrc_high_1.xml  17,084 字节
```

**这是 Morpho（虹软系）的低光算法配置，按「机型 × 摄像头 × ISO」分档。**
关键字段：`<mergenumber>`（多帧合成帧数）、`<y_nr_level>`（亮度降噪）、
`<c_nr_level>`（色度降噪）、`<sharpness>`、`<saturation>`、`<contrast>`、`<gamma>`。

**polaris（MIX 2S）主摄实测值：**

| ISO | y_nr_level | c_nr_level | mergenumber |
|---|---|---|---|
| 300 | 1 | 1 | **1** |
| 1200 | 1 | 2 | **1** |
| 1600 | 1 | 3 | **1** |
| 3200 | 1 | 3 | **1** |
| 4800 | 1 | 3 | **1** |
| 6400 | 1 | 3 | **1** |
| 12801 | 1 | 3 | **1** |

**polaris 前摄（camera id=1）实测值：**

| ISO | y_nr_level | mergenumber |
|---|---|---|
| 100 | 1 | 1 |
| 200 | 1 | 1 |
| 400 | 1 | 1 |
| 800 | 1 | 1 |
| 1600 | 1 | 1 |

**结论：**
- **主摄在全部 ISO 档位都是 `mergenumber=1`（单帧硬扛），降噪只有最低的 1 档。**
- **前摄也全部是 1 帧、降噪 1 档。**
- 也就是说 **polaris 上没有任何一颗摄像头在做多帧合成。**

> ⚠ **本文档曾有一处严重错误**（已修正）：
> 早期版本写"前摄有 2~4 帧、降噪 4~12 档"，并据此推论
> "厂商有能力做多帧，只是没给主摄默认开"。
> 后来在设备上实测（`xcamctl night` 第 3 节）发现前摄同样是 1 帧，
> 于是重新解析固件原文，确认**当初解析错了**（读值时没有正确跟随 camera 段）。
>
> **这个错误推论影响了两处结论**：
>   1. `night-multiframe` 档位文档里的"厂商已证明跑得动多帧"依据 —— **不成立**
>   2. `night-tune` 的"设备自推导"逻辑（拿本机某摄像头的最大帧数当目标）
>      —— 在 polaris 上会**正确地找不到证据**，从而不自动改动
>
> **教训**：跨段解析 XML 时必须显式跟随层级；只看数值不验证它属于哪一段，
> 就会把别段的值当成这一段的。而且**这种错误 sh -n / 语法检查全都查不出**。

### 2.3 相机 HAL 与库的**真实路径**（模块原先写错了）

```
/vendor/lib/hw/camera.qcom.so                    3.27 MB   ← 注意在 lib/ 不在 lib64/
/vendor/lib/hw/com.qti.chi.override.so                     ← CHI 自定义入口，读 camxoverridesettings
/vendor/lib/camera/com.qti.tuned.semco_imx363.bin  6.0 MB  ← 主摄 tuning 表
/vendor/lib/camera/com.qti.tuned.semco_s5k3m3.bin  1.2 MB  ← 长焦
/vendor/lib/camera/com.qti.tuned.primax_ov5675.bin 1.3 MB  ← 前摄
/vendor/lib/camera/com.qti.sensormodule.imx363.bin  179 KB ← sensor 模块标定
/vendor/bin/hw/android.hardware.camera.provider-V1-service  ← Android 17 的命名
/vendor/bin/hw/android.hardware.camera.provider@2.4-service  ← Android 10 的命名
```

**两个实测修正：**
1. **相机 HAL 在 `lib/`，不在 `lib64/`**（`lib/` 512 个文件、`lib64/` 623 个，
   两个目录都存在，但相机相关只在 `lib/`）。模块原来只查 `lib64`，永远找不到。
2. **provider 服务名跨版本变了**（HIDL `@2.4-service` → AIDL `-V1-service`），
   而且**都没有 `_64` 后缀**。模块原来写死 `@2.4-service_64`，永远匹配不到。

**tuning 表按 sensor 分开**（`tuned.semco_imx363` / `tuned.semco_s5k3m3` / `tuned.primax_ov5675`）
并各自配套 `sensormodule.*.bin` —— 这是"跨机型搬参数必然偏色"的**实物证据**。

### 2.4 ArcSoft 算法组件（多帧合成的实现方）

```
/vendor/lib/camera/components/com.arcsoft.node.superlowlight.so      ← 超级夜景
/vendor/lib/camera/components/com.arcsoft.node.capturefusion.so      ← 多帧融合
/vendor/lib/camera/components/com.arcsoft.node.hdr.so                ← HDR
/vendor/lib/camera/components/com.arcsoft.node.capturebokeh.so
/vendor/lib/camera/components/com.arcsoft.node.realtimebokeh.so
/vendor/lib/camera/components/com.arcsoft.node.skinbeautifier.so
/vendor/lib/camera/components/com.qti.node.eisv2.so / eisv3.so       ← 防抖
/vendor/lib/camera/components/com.qti.node.sr.so                     ← 超分
/vendor/lib/camera/components/com.qti.stats.aec.so / af.so / awb.so  ← 3A
/vendor/lib/camera/components/com.qti.stats.pdlib.so                 ← PDAF
```

### 2.5 热控与相机固件

- `/vendor/etc/thermal-engine-sdm845-camera.conf` —— **高熵字节，加密/编码，读不了**。
  说明"过热降频"的具体阈值不在可读配置里。
- `/vendor/firmware/CAMERA_ICP.elf` —— 相机 ICP 固件（闭源二进制）。

---

## 三、Redmi Note 11T Pro（xaga / 天玑 8100）

### 3.1 ⭐ 真实 sensor 清单（模块注册表原先写错）

从 `/vendor/lib64` 下的 tuning 库名反推：

| 库名 | sensor | 用途 |
|---|---|---|
| `xagas5khm2_mipi_raw_tuning.so` | **S5KHM2** | **主摄 64MP** |
| `xagas5kgw1_mipi_raw_tuning.so` | S5KGW1 | 另一变体 |
| `xagas5k4h7_mipi_raw_tuning.so` | S5K4H7 | 超广角 8MP |
| `xagaov16a1_mipi_raw_tuning.so` | OV16A1 | 前摄 16MP |
| `xagaov02b10_mipi_raw_tuning.so` | OV02B10 | 景深 2MP |
| `xagagc02m1_mipi_raw_tuning.so` | GC02M1 | 微距 2MP |

每个 sensor 配一个 `_tuning.so` **和一个 `_IdxMgr.so`**，还有 `_2` / `_3` / `_4` 变体
（对应 xaga / xagain / xagapro / xagaproin 几个 SKU）。

**原先两份注册表都写成 `S5KHM6` —— 错的，已修正为 `S5KHM2`。**

### 3.2 MTK 的 tuning 是 `.so` 而不是参数表

高通是 `com.qti.tuned.*.bin`（独立参数表），
**MTK 是 `xaga<sensor>_mipi_raw_tuning.so`（编译进共享库）**。

这印证了模块文档里的判断：MTK 侧没有公开的键名清单与文本覆盖机制，
`dwp` 参数编译在库里，**外部改不了**。

### 3.3 `/odm` 里的相机配置

```
/odm/etc/camera/camerabooster.json    5,096 字节   ← MTK 相机性能策略
/odm/etc/cit_param_config.json
/odm/etc/build.prop
/odm/etc/xaga_build.prop  (还有 xagain / xagapro / xagaproin)
```

**注意**：`camerabooster.json` 是 **LZ4 压缩**存储的，当前解析器还没能正确解出
（见 `tools/erofs.py` 里 `_read_compressed` 的说明）—— 这是**待解决的遗留项**。
`/odm/etc/build.prop` 可正常读出。

### 3.4 系统信息（读 build.prop 得到）

```
ro.product.odm.device=xaga
ro.odm.build.version.sdk=31                → Android 12
ro.odm.build.version.release=12
ro.odm.build.fingerprint=Redmi/xaga/xaga:12/SP1A.210812.016/OS2.0.3.0.ULOCNXM
ro.odm.build.date=Tue Mar 25 07:32:29 UTC 2025
import /odm/etc/${ro.boot.product.hardware.sku}_build.prop   ← 解释了几个变体文件
```

---

## 四、这些数据带来了哪些改动

| 改动 | 依据 |
|---|---|
| 注册表 `xaga` 的 sensor：`S5KHM6` → **`S5KHM2`**（shell + Rust 两份） | §3.1 tuning 库名 |
| `xc_cam_hal_sig` / `xc_cam_lib_sig` / `xcamctl`：同时查 `lib` 与 `lib64` | §2.3 实测相机 HAL 在 `lib/` |
| provider 服务名改用通配符，去掉写死的 `_64` 与版本号 | §2.3 命名跨版本会变 |
| 补上 `com.qti.chi.override.so` 到指纹列表 | §2.3 它是读取 override 配置的入口 |
| `xc_cam_conf_sig` 加入三个 morpho XML | §2.2 它们才是低光画质配置 |
| `xc_camera_dirs` 补上 `lib/camera/components/etc` 等目录 | §2.2 配置实际位置 |

---

## 五、还没做完的

| 项 | 状态 |
|---|---|
| `tools/erofs.py` 的 LZ4 解压 | ⚠ 压缩文件（如 `camerabooster.json`）还读不出，目录树与非压缩文件已可用 |
| `super.img` 里的 `product_a` 是否还有相机配置 | 未查（4.2 GB） |
| MTK 的相机属性名（`persist.vendor.mtk.camera.*`） | 未查；需从 vendor 的 `build.prop` / init rc 里找 |
| MIX 2S 的 `product.img` / `system.img` 相机配置 | 未查 |
| 三个 morpho XML 的完整差异（`adrc_high` vs `adrc_high_1`） | 已看 polaris 主摄，未逐项比对全部机型 |
