# 固件取证记录

从原厂固件里取到的证据与历代固件对照。原 FIRMWARE-EVIDENCE.md / FIRMWARE-HISTORY.md 并入本文件。


---

## 固件证据

（原文件 FIRMWARE-EVIDENCE.md，已并入本文件）

## 从官方固件里挖出来的实证数据

> 这份文档记录的是**从真实固件镜像里读出来的事实**，不是文档推断。
> 用途：给模块的键名选择、机型数据、能力边界提供实物依据。
>
> 读取方法见 `tools/lpunpack.py`（拆 super.img）与 `tools/erofs.py`（读 EROFS）。

---

### 一、读了哪些固件

| 机型 | 代号 | 固件 | Android | 分区格式 |
|---|---|---|---|---|
| 小米 MIX 2S | polaris | `OS4.0.0.31.XPCCNXM.D01`（2026-09） | 17 | ext4（sparse） |
| 小米 MIX 2S | polaris | `V12.5.1.0.QDGCNXM`（2021-07） | 10 | ext4（sparse） |
| Redmi Note 11T Pro | xaga | `OS2.0.3.0.ULOCNXM`（2025-03） | 12（SDK 31） | EROFS（LZ4），在 super.img 里 |

---

### 二、MIX 2S（polaris / 骁龙 845）

#### 2.1 `camxoverridesettings.txt` —— 两个版本**逐字节相同**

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

#### 2.2 ⭐ `morpho_lowlight4.0.xml` —— 真正的画质抓手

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

#### 2.3 相机 HAL 与库的**真实路径**（模块原先写错了）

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

#### 2.4 ArcSoft 算法组件（多帧合成的实现方）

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

#### 2.5 热控与相机固件

- `/vendor/etc/thermal-engine-sdm845-camera.conf` —— **高熵字节，加密/编码，读不了**。
  说明"过热降频"的具体阈值不在可读配置里。
- `/vendor/firmware/CAMERA_ICP.elf` —— 相机 ICP 固件（闭源二进制）。

---

### 三、Redmi Note 11T Pro（xaga / 天玑 8100）

#### 3.1 ⭐ 真实 sensor 清单（模块注册表原先写错）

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

#### 3.2 MTK 的 tuning 是 `.so` 而不是参数表

高通是 `com.qti.tuned.*.bin`（独立参数表），
**MTK 是 `xaga<sensor>_mipi_raw_tuning.so`（编译进共享库）**。

这印证了模块文档里的判断：MTK 侧没有公开的键名清单与文本覆盖机制，
`dwp` 参数编译在库里，**外部改不了**。

#### 3.3 `/odm` 里的相机配置

```
/odm/etc/camera/camerabooster.json    5,096 字节   ← MTK 相机性能策略
/odm/etc/cit_param_config.json
/odm/etc/build.prop
/odm/etc/xaga_build.prop  (还有 xagain / xagapro / xagaproin)
```

**注意**：`camerabooster.json` 是 **LZ4 压缩**存储的，当前解析器还没能正确解出
（见 `tools/erofs.py` 里 `_read_compressed` 的说明）—— 这是**待解决的遗留项**。
`/odm/etc/build.prop` 可正常读出。

#### 3.4 系统信息（读 build.prop 得到）

```
ro.product.odm.device=xaga
ro.odm.build.version.sdk=31                → Android 12
ro.odm.build.version.release=12
ro.odm.build.fingerprint=Redmi/xaga/xaga:12/SP1A.210812.016/OS2.0.3.0.ULOCNXM
ro.odm.build.date=Tue Mar 25 07:32:29 UTC 2025
import /odm/etc/${ro.boot.product.hardware.sku}_build.prop   ← 解释了几个变体文件
```

---

### 四、这些数据带来了哪些改动

| 改动 | 依据 |
|---|---|
| 注册表 `xaga` 的 sensor：`S5KHM6` → **`S5KHM2`**（shell + Rust 两份） | §3.1 tuning 库名 |
| `xc_cam_hal_sig` / `xc_cam_lib_sig` / `xcamctl`：同时查 `lib` 与 `lib64` | §2.3 实测相机 HAL 在 `lib/` |
| provider 服务名改用通配符，去掉写死的 `_64` 与版本号 | §2.3 命名跨版本会变 |
| 补上 `com.qti.chi.override.so` 到指纹列表 | §2.3 它是读取 override 配置的入口 |
| `xc_cam_conf_sig` 加入三个 morpho XML | §2.2 它们才是低光画质配置 |
| `xc_camera_dirs` 补上 `lib/camera/components/etc` 等目录 | §2.2 配置实际位置 |

---

### 五、小米5c（松果 S1）

样本来自隔壁的 mi5c-rev（同一次逆向的另一条线），不在本仓库。本节每条都标了「读出来的」
还是「推断的」，能复验的部分只有一行命令能跑的那部分。

#### 5.1 /etc 下的四份 ISP 参数文本

松果平台把降噪与对焦参数摆在 `/etc` 的纯文本里，不是二进制标定表。四份原件：

| 文件 | 内容 | 首行标识 |
|---|---|---|
| `ydns_param.txt` | 小波金字塔 YUV420 降噪 | `CWaveletPyramidYUV420ProcessFilter_Hard` |
| `AFS.txt` | 对焦滤波系数 | `CAutoFocusFilter` |
| `awb1.txt` | AWB 灰点基准 | 无首行，6 行同值 |
| `8x8_70per.txt` | 3 块 8x8 网格（渐晕 + 增益） | 无首行，192 个 `0xNN` |

`tools/isp-params.py probe <文件…>` 能认这四类并摊开。认文件靠内容不靠文件名：
首行算法标识、十六进制行数是否为 64 的倍数、是否单值同值。

读出来的值：

`ydns_param.txt` —— 噪声阈值 8 级，Y 与 UV 逐级完全相同：

```
Y  : 4 6 8 10 14 16 18 18
UV : 4 6 8 10 14 16 18 18
```

Y 到第 8 个值到 18 后不再涨，最暗一档封顶。两条 9 点曲线（低光 / 正常）都在 16 封顶，
低光曲线第 4 个点到 16、正常曲线第 6 个点才到 —— 差别只在头三级，低光更快把噪声阈值
拉到上限，也就是暗端更早放弃降噪、改靠回加量保细节。回加量是 3 行 x 8 列，三行全
「两端高中间低」，峰值 16（行2）、谷值 4（行1）。行号与小波级的对应关系文件里没写，
候选是按尺度从细到粗。

`AFS.txt` —— 4 个 IIR 系数 `81406 / -85394 / 49071 / -13887`，符号 `+-+-` 交替，
绝对值峰值 85394。分母（极点）不在文件里，判不出真实阶数与稳定性；系数基准也没有公开
定义，候选 Q16 或 Q17。

`awb1.txt` —— 6 行同值 128。按 8 位尺度 128 是中性，全通道同值说明这份文件只给白平衡
起点，不做通道间微调。

`8x8_70per.txt` —— 192 个数 = 3 块 8x8：

| 块 | 范围 | 均值 | 判读 |
|---|---|---|---|
| 0 | 0..84 | 29.2 | 亮度渐晕补偿，中心 0、四角 82~84 |
| 1 | 120..128 | 125.2 | 乘性增益，0.978 倍 |
| 2 | 127..135 | 130.9 | 乘性增益，1.022 倍 |

块 1 与块 2 的差就是通道或色温之间的增益差。跨度只有 8，说明这份增益几乎是平的。

#### 5.2 libmorpho_easy_hdr.so 的参数上界

版本串 `Morpho EasyHDR Ver.3.0.7 xiaomi 32bit arm 2017/04/26`，带完整 DWARF 源文件名。
参数合法区间从各 setter 的 `cmp rX, #imm` 读出来：

| 函数 | 上界 |
|---|---|
| `setGhostDetectionSensitivityLevel` / `setGhostRemovalStrengthLevel` / `setMergeSmoothnessLevel` | 10 |
| `setMergeParameters` | 四个参数全 255 |
| `setReliableRectRateThreshold` / `setGhostRateThreshold` | 100 |
| `merge` / `mergeEx` 的帧数 | 9 |
| `getBufferSize` / `setImageFormat` | 24 |

帧数上界 9 是推断：入口先 `add.w r3, r8, #0x3ff` 再 `cmp r3, #9`，更像掩码加比较的取巧
写法，r3 是否就是帧数没有寄存器级证明。但越界时库在合并阶段直接拒、XML 写了也不生效，
所以 `night-tune apply` 现在按 9 拦手动输入（拦下来的代价只是让用户改小）。

降噪不设上界：`setMergeParameters` 收 0~255，库自己不拦。厂商固件里主摄的
`y_nr_level` 最高到过 5，超过只给告警不给拒绝 —— 没有实测依据，不能替用户判断。

#### 5.3 函数字节分布：多帧难在对齐，不在合并

979 个函数、全部函数字节 304,164：

| 族 | 函数数 | 字节 |
|---|---|---|
| `MILsm*`（最小二乘） | 128 | 50,406 |
| `SoftGyro*`（软陀螺） | 53 | 27,098 |
| `MvecDetect*` | 19 | 15,274 |
| `Mvec8Real*` | 19 | 5,104 |
| `Mvec6F32*` | 23 | 4,300 |
| `HDRUtilMvec*` | 15 | 2,408 |

对齐族（Mvec + align + SoftGyro + Lsm）合计 276 函数、109,946 字节，占 36.1%。
合并族小得多：`EasyHDR_merge` 3 函数 3,352 字节、`separateGhostMask` 3,516、
`epsmooth` 1,940、`blend*` 1,984、`applyLutY` 664、`sRGB_degamma` 256 —— 七项加起来
约 14KB。最大的四个函数是 `mor_ezhdr_MILsm8RFixedPoint_solve`（9,760）、
`morpho_EasyHDR_initialize`（8,092）、`mor_ezhdr_SoftGyroBlockICIA7x7_alignment`（4,916）、
`mor_ezhdr_EasyHDR_separateGhostMask`（3,516）。

#### 5.4 能借鉴什么

- 帧数有硬上界，不是随便填。`night-tune apply` 的手动模式已按此校验。
- 多帧效果的天花板在对齐，不在合并权重。这条支撑本模块一直以来的判断：
  `night-multiframe` 抬帧数才有意义，光调降噪参数是白忙。想改善夜景，
  先确认设备在跑多帧，再谈降噪。
- 噪声阈值在暗端封顶是普遍做法。松果这套降到第 8 级就不再加，靠回加量保细节；
  `tools/hdrplus.py` 的 `NOISE_K` / `NOISE_B` 能借的是这个形状，不是数值 ——
  两份文件的单位不同，不能直接代入。

#### 5.5 不能借鉴什么

- 参数值本身。松果的 `ydns_param.txt` 是自研 ISP 的滤波器配置，高通机型读的是
  CamX 的 tuning 二进制，两套东西没有对应关系，抄过去也没有读它的代码。
- 渐晕网格。每颗镜头的渐晕是工厂单独标定的，`8x8_70per.txt` 的块 0 只对小米5c 那颗
  镜头成立。
- 参数写入。Morpho 的 setter 只能在 JNI 层调用，本模块走不到那一层，所以只能读上界、
  不能改运行时参数。改的还是 XML，靠库自己加载。
- 参数文件不进本仓库。这里没有任何 `.so` 与固件样本，拷进来既没法验证也撑大仓库。

---

### 六、还没做完的

| 项 | 状态 |
|---|---|
| `tools/erofs.py` 的目录树 | ✓ 2026-10-29 修好跨块 dirent 解析（vili `/vendor/etc` 86→272 项；xaga 30 项、根 19 项全对）；**vili 第 2/3 块仍有名字粘连噪声**，跨块目录只信首块与可交叉验证项，见 `PRD-erofs-fix.md` 第七节 |
| `tools/erofs.py` 的 LZ4 解压 | ⚠ 压缩文件（如 `camerabooster.json`）还读不出；非压缩文件与目录树已可用 |
| MTK 的相机属性名 | ✓ 2026-10-29 查完（拆 xaga / MT6895 的 `vendor.img`）：真机读的是 `persist.vendor.mtk.camera.log_level`、`vendor.debug.camera.log`（9 处）、`debug.camera.log`（12 处）、`vendor.debug.aaa.perframe_prop.enable`；而 `persist.vendor.camera.logVerboseMask` / `logPerfInfoMask` / `enableFPSLog` / `disablePDAF` / `vendor.debug.camera.ulog.mode` / `olog.mode` 在 xaga 与 vili 固件里 **0 命中**（结论：保留不动，它们多由 `prop-if-exists` 包装） |
| `super.img` 里的 `product_a` 是否还有相机配置 | 未查（4.2 GB） |
| MIX 2S 的 `product.img` / `system.img` 相机配置 | 未查 |
| 三个 morpho XML 的完整差异（`adrc_high` vs `adrc_high_1`） | 已看 polaris 主摄，未逐项比对全部机型 |


---

## 固件版本历史

（原文件 FIRMWARE-HISTORY.md，已并入本文件）

## 固件版本与拍照质量：实证记录与方法论

> 这份文档回答一个问题：**"某机型哪个固件版本拍照最好"这件事是真的吗？
> 能借鉴吗？怎么借鉴才不会把手机搞坏？**
>
> 结论先给：**是真的，而且有实证；但只能在同一机型内部借鉴，
> 跨机型搬参数必然偏色。**

---

### 一、实证：厂商固件确实会造成"拍照变差"

以下是我能查到来源的公开反馈。**这些是社区/用户实证，不是厂商公告**，
请按这个权重看待。

#### 1.1 小米 14 Ultra —— 2.0.200 系列 vs 1.0

- 用户实测反馈：升级到 **2.0.200 系列**后，出现"数码味浓、涂抹感强、
  发白发灰不通透"，主摄与中长焦都有弱化；**降级回 1.0 后恢复如初**
- 该用户强调"降级后恢复如初，何来老化"，用以反驳"传感器老化"的解释
- 来源：[什么值得买用户实测对比](https://post.m.smzdm.com/zz/p/avv5vp4n/)
- 同页有黑猫投诉记录：[升级后拍照严重劣化，官方拒绝降级恢复](https://tousu.sina.cn/complaint/view/17396716123)

> ⚠ **方法论警告**（这条非常重要）：该帖唯一的评论是
> "参数都不一样有个蛋对比意义"。**这是对的。**
> 同一场景但曝光参数不同（ISO/快门/白平衡）的两张照片，
> 画质差异无法归因到固件上。任何对照必须固定拍摄参数 ——
> 这就是 `xcam-iso` 存在的原因。

#### 1.2 小米 14 Ultra —— 其他佐证

- XDA 论坛有用户专门求 **14 Ultra 的原厂相机 APK**
  （[链接](https://xdaforums.com/t/can-anybody-provide-me-with-the-stock-camera-app-of-14-ultra.4760483/)）
  —— 说明"想回到旧版相机"是真实需求
- NGA 有用户买 14 Ultra 前"主要担心的是相机负优化"
  （[链接](https://ngabbs.com/read.php?tid=42603705)）
- 4PDA 有专门的相机讨论帖，持续跟踪各版本表现

#### 1.3 Redmi K40 —— 降级到 MIUI 12.5 的讨论

社区存在"K40 降级 12.5 拍照更好"的讨论
（[参考](https://www.pconline.com.cn/ask/111938.html)）。
注：我无法验证具体版本对比结论，仅作为"该现象在同代机型上也存在"的线索。

#### 1.4 这类现象的通称

社区称其为 **"云控负优化"** —— 厂商通过固件更新或云端配置下发，
改变拍照策略（通常是降低多帧帧数、调整影调映射、加强涂抹以省电或
迎合大众口味）。这也是本模块 `xcamctl sig` 与 `xcamctl fw` 存在的原因：
**留指纹，才能证明"改过什么"。**

---

### 二、能借鉴什么，不能借鉴什么

这是全文最重要的一节。

| 做法 | 可行性 | 原因 |
|---|---|---|
| **同机型**换固件版本的相机配置 | ✅ **可行且有效** | 同一个 sensor、同一套工厂标定，参数直接适用 |
| 跨机型搬 tuning 参数 | ❌ **必然偏色** | tuning 参数表**每颗 sensor 在工厂单独标定**，且引用你 sensor 的 OTP/EEPROM |
| 跨机型换 `.so` 库 | ❌ **更差 + 变砖风险** | 画质差异**不在库代码里**；库与参数表不配套只会更乱 |
| 只换相机 APK（不换 vendor） | ⚠️ 有限 | APK 提供调用逻辑，但成像仍由 vendor 的 tuning 决定 |

#### 2.1 为什么跨机型搬参数一定不行

每台手机的镜头模组在出厂时都会做**单机标定**，数据写在 sensor 的
OTP/EEPROM 里，至少包括：

| 标定项 | 作用 | 用别人的值会怎样 |
|---|---|---|
| **LSC**（镜头阴影校正） | 补偿画面四角暗角 | 暗角补偿错位 → 四角偏亮或偏暗 |
| **AWB 色温曲线** | 白平衡基准 | **必然偏色**（每颗镜头镀膜不同） |
| **AF 行程标定** | 对焦马达位置-距离映射 | 对焦不准或来回拉风箱 |
| **SPC**（坏点/黑电平） | 暗电流基准 | 暗部出现异常噪点或色块 |

所以"用小米 15 出厂版的参数改善 K40"这件事，物理上就不成立 ——
**那些参数引用的是小米 15 那颗镜头的标定，不是你的。**

#### 2.2 那为什么"降级回旧版本"能恢复？

因为那是**同一台设备、同一颗 sensor、同一套标定**，只是换了
厂商后来改动过的配置。参数与硬件是配套的 —— 这正是它有效的原因，
也是它**只在该机型上有效**的原因。

---

### 三、怎么操作（工具与流程）

模块提供了 `xcam-fw` 工具，专做**同机型版本比对**：

```sh
# 1) 记录当前（你满意的那个版本）为基线
xcam-fw baseline miui-v1.0.15

# 2) 升级系统后，比对当前系统与基线
xcam-fw compare miui-v1.0.15
#    → 会列出哪些相机配置文件被改过（指纹不同）

# 3) 若确认基线版本拍照更好，生成候选档位
xcam-fw make-profile miui-v1.0.15 restore-old-cam

# 4) 三步验证（别跳）
xcamctl diag                      # 留底
xcam-iso start before             # 固定 ISO/快门拍一组
xcamctl set RISK_LEVEL file
xcamctl apply restore-old-cam
xcam-iso start after && xcam-iso compare before after

# 5) 不满意就撤
xcamctl rollback
```

#### 3.1 如果你想比对从固件包解出来的配置

从固件包（卡刷包/线刷包）里解出 `vendor/etc/camera/` 与 `odm/etc/camera/`
之后，直接比对两个目录：

```sh
xcam-fw diff /sdcard/fw-old/vendor/etc/camera /sdcard/fw-new/vendor/etc/camera
```

**重要提示**：`xcam-fw compare` 会检查设备代号。**跨机型比对会被拒绝** ——
这不是限制，是防止你做出偏色的结果。

#### 3.2 为什么工具不自动下载固件

- 固件包动辄 3~5 GB，且含厂商版权内容，不适合由模块分发
- 更重要的是：**我无法验证某个固件包的来源与完整性**。
  一个被篡改的固件包，可能包含任意系统组件 —— 那才是真正的变砖风险。
- 你自己从官方渠道下载的固件包，自己解、自己比对，链条是可信的。

---

### 四、"把相机调到位" —— 能做到什么，做不到什么

这个问题值得单独回答，因为它是很多人的期待。

#### 4.1 成像上限由什么决定

```
成像质量 = 光学（镜头+传感器） × 标定（工厂单机标定） × 算法（tuning 参数） × 算力（图像管线吞吐）
             ↑ 硬件固定              ↑ 只读，无法改        ↑ 本模块能碰的一部分      ↑ 本模块能碰一点
```

- **光学**：光圈、传感器尺寸、单像素面积 —— 出厂固定，任何软件都改不了
- **标定**：OTP/EEPROM 里的数据 —— 只读，改了只会更差
- **算法**：tuning 参数表 —— 厂商闭源；同机型跨版本可比对（本模块的 `xcam-fw`）
- **算力**：图像管线吞吐 —— 模块能做的只有"别让它被无谓开销拖累"
  （关 HAL verbose 日志、关调试 dump，这就是 `safe-runtime` 档位做的事）

#### 4.2 所以"调到位"的实际含义

| 你想要的 | 实际能做到的 |
|---|---|
| 让相机算出更好的照片 | ❌ 算法参数闭源，同机型内可比对版本差异 |
| 让相机别被拖累 | ✅ 关掉无谓开销（日志、调试 dump）——**这是真实收益** |
| 提升进光量 | ❌ 光学硬件固定；只能靠专业模式手动延长快门 |
| 减少噪点 | ⚠️ 靠恢复多帧合成 + 减少掉帧 |
| 改善泛白 | ⚠️ 同机型跨版本比对可回退到更好的影调 |

#### 4.3 诚实结论

**上限是"别被拖累、别被砍策略"。**
不存在"参数调到某个值就突破硬件上限"这回事 —— 那不是保守，
是 CMOS 的信噪比物理决定的。

而对绝大多数用户，**真正显著的效果来自使用方式**（夜景模式、
专业模式手动曝光、别开高像素、擦净镜头），而不是任何参数。

---

### 五、参考来源

- [小米 14 Ultra 新版本相机被"优化"（什么值得买，含实测对比）](https://post.m.smzdm.com/zz/p/avv5vp4n/)
- [小米 14 Ultra 升级后拍照劣化投诉（黑猫投诉）](https://tousu.sina.cn/complaint/view/17396716123)
- [XDA：求 14 Ultra 原厂相机 APK](https://xdaforums.com/t/can-anybody-provide-me-with-the-stock-camera-app-of-14-ultra.4760483/)
- [NGA：担心相机负优化的讨论](https://ngabbs.com/read.php?tid=42603705)
- [Redmi K40 降级 12.5 相关讨论](https://www.pconline.com.cn/ask/111938.html)
- [高通官方文档：相机调试与 CamX override 机制](https://dragonwingdocs.qualcomm.com/Technologies/Camera/troubleshoot-camera)

> 提醒：以上均为第三方来源。它们的价值在于指出"版本差异真实存在"这一现象，
> 不构成对某个具体版本好坏的权威结论。**你机器上的实际表现，
> 只有你自己的对照拍摄能证明。**

