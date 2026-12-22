# 徕卡影像技术拆解

徕卡模式与小米影像技术的研究记录。原 LEICA-MOMENT.md / LEICA-TECH-DECONSTRUCT.md 并入本文件。


---

## 徕卡模式

（原文件 LEICA-MOMENT.md，已并入本文件）

## 徕卡一瞬 / 传奇一瞬：技术实现链路

> 本文是**纯技术分析**，不含任何代码或模型文件。
> 分析来源：`Leica_M9_M3_B54_MoreCamera.apk`（小米徕卡相机，286 MB）的实物解析，
> 以及公开报道。用途是让用户理解这两个功能**到底做了什么**，
> 从而判断"老机型能不能有类似效果、该走哪条路"。

---

### 一、两个功能是什么

| 功能 | 技术本质 | 公开来源 |
|---|---|---|
| **徕卡一瞬** | **端侧模型 + 胶片建模** —— 不是滤镜 | [网易：小米揭秘徕卡一瞬如何实现](https://m.163.com/dy/article/KI3KGQ8F0511CPVM.html) |
| **传奇一瞬** | **大模型影像**，小米 18 Pro 系列首发，**支持上传云端无损处理** | [IT之家](https://m.ithome.com/html/1007474.htm)、[PConline](https://m.pcpop.com/article_6950994.html) |

**关键区别**：
- 徕卡一瞬 = **端侧**（手机本地跑模型）
- 传奇一瞬 = **大模型 + 云端**（[原片数据可上传云端无损处理](https://m.ithome.com/html/1007474.htm)）

---

### 二、技术链路（从 APK 实物解析出来的）

#### 2.1 实际存在的文件

从徕卡相机 APK 里提取到（都在 `lib/arm64-v8a/` 与 `assets/leica-v4/` 下）：

```
libmialgo_styletrans.so                        13.04 MB   风格迁移（核心）
assets/leica-v4/styletrans_low.minn             9.54 MB   MNN 模型
assets/leica-v4/styletrans_high.minn            9.48 MB   MNN 模型
assets/leica-v4/styletrans_colorfix.minn        8.01 MB   MNN 模型（色彩校正）
assets/leica-v4/human_segmentation_768/lm_human_segmentation_768_model
                                                5.95 MB   人像分割
libLMSceneSeg.so                                 7.86 MB   场景分割
libmialgo_monopan.so                            17.46 MB   全景
libleicamodelembed.so                            4.53 MB   徕卡模式
libleicaq51base.so                               0.44 MB
libm9base.so / libm9b2.so / libb43tone.so                  徕卡调色
assets/leica_filter_param_m9_preview.bin         1.60 MB   滤镜参数表
libQnnHtpV81.so                                 10.96 MB   高通 NPU 加速
libQnnHtpV81Skel.so                              8.35 MB   NPU 骨架
assets/leica-v4/dsp/libQnnHtpV81.so             10.96 MB   NPU（DSP 侧）
libQnnHtp.so / libQnnSystem.so                              QNN 运行时
```

#### 2.2 链路还原

```
拍照
  ↓
① 场景分割（libLMSceneSeg.so）
   判断这是什么场景 —— 人像？风景？夜景？
  ↓
② 人像分割（human_segmentation_768_model，768×768 输入）
   把人从背景里抠出来
   ← 这一步是关键：风格只作用于该作用的地方，不糊到脸上
  ↓
③ 神经风格迁移（libmialgo_styletrans.so + styletrans_*.minn）
   在 NPU 上跑 MNN 模型，把画面往目标色彩风格迁移
  ↓
④ 色彩修正（styletrans_colorfix.minn）
   防止风格迁移把颜色带偏
  ↓
⑤ 胶片建模叠加（libleicamodelembed.so / libm9base.so /
                libleicaq51base.so / libb43tone.so
                + leica_filter_param_m9_preview.bin）
   套上具体徕卡机身的色彩签名
  ↓
⑥ NPU 加速（libQnnHtpV81.so，高通 Hexagon Tensor Processor）
   上面这些推理全在 NPU 上跑，不然太慢
  ↓
出图
```

#### 2.3 关键线索：那些名字是**徕卡相机型号**

```
m9      → Leica M9      （2009 年，CCD，色彩以"厚重"著称）
q51     → Leica Q (Typ 116) 系列
b43     → Leica 机身代号
```

**所以"胶片建模"的准确含义是：模拟特定徕卡机身的色彩响应曲线。**

这不是"加个滤镜"——滤镜是全局的色彩映射表；这里是**神经网络学习出来的、带场景与人像感知的风格迁移**。

---

### 三、为什么老机型跑不了（三重门槛）

#### 门槛 1：NPU 代次

```
libQnnHtpV81.so     ← HTP = Hexagon Tensor Processor，V81 是架构版本
```

**V81 属于较新的 Hexagon HTP 架构**，对应近几代旗舰 SoC。

而本模块涉及的老机型：

| 机型 | SoC | Hexagon 代次 |
|---|---|---|
| MIX 2S | sdm845 | **远早于 V81** |
| K40 | sm8250 | 早于 V81 |
| Note 11T Pro | mt6895（联发科） | 根本不是 Hexagon |

**模型是为特定 NPU 架构编译的，代次不够就跑不了。** 这不是"慢一点"，是**无法加载**。

#### 门槛 2：模型运行环境

`.minn` 是 **MNN**（阿里推理框架）格式。要用它需要：
- MNN 运行时库
- 正确的输入张量（尺寸、格式、归一化方式）
- **接入拍照管线**（拿到原始帧、在正确时机插入、输出回管线）

**这是一整套工程，不是一个文件的事。**

#### 门槛 3：传奇一瞬还要**云端**

[公开报道](https://m.ithome.com/html/1007474.htm)明确说"原片数据可在相册上传云端无损处理"——
**大模型在小米的服务器上跑**。本地既没有模型也没有算力。

**云端服务无法被"下载"或"搬进"任何本地模块。**

---

### 四、更直接的问题：这些功能**在你机器里根本不存在**

- **徕卡一瞬** —— 徕卡联名旗舰才有（小米 14/15 Ultra、17T 系列等）
- **传奇一瞬** —— **小米 18 Pro 系列首发**

**MIX 2S（2018 年）、Redmi K40、Note 11T Pro 都没有徕卡联名。**

所以这不是"功能被藏起来了可以解锁"，是**这些机型的相机 App 里压根没有这套东西**。

---

### 五、老机型想要类似效果：正路在哪

#### ✅ 正路：自己装第三方相机 App

**为什么这条路真的走得通**：

| 原因 | 说明 |
|---|---|
| 用标准接口 | GCam 系走 **Camera2 API**，不依赖厂商私有管线 |
| 不挑 NPU | 它的处理在 CPU/GPU 上（或它自己带的模型），不要求特定 Hexagon 代次 |
| 色彩风格可换 | GCam 有大量第三方配置文件（XML），能调出接近胶片/徕卡的观感 |
| 合法 | 用户自己安装，模块不打包、不分发 |

**模块能帮的**：
```sh
xcamctl gcam      # 检测本机 Camera2 能力等级、给出选型建议（不下载任何 APK）
```

#### ✅ 关掉已有的 AI 风格化

如果你**不喜欢**现有相机 App 的 AI 味（过度锐化、过度提亮、风格化），
模块已经在键名清单里收录了对应的绕过开关：

```sh
xcamctl apk-keys    # 查本机有没有这些键
```

```
persist.vendor.camera.styletrans.bypass.enable    绕过风格迁移
persist.vendor.camera.aipose.isBypass             绕过 AI 姿态识别
```

> ⚠ 这两个属于 `behavior` 类（**会改变成像行为**，不是"只做减法"），
> 模块默认**不写**。要试需显式操作。

#### ❌ 不做的事

| 项 | 原因 |
|---|---|
| 下载徕卡算法 | 专有技术，无公开实现；能找到的只有盗版 APK |
| 打包进模块 | 侵权（与拒绝内置 GCam 同一条线） |
| 移植模型到你机器 | 硬件不支持 + 无框架 + 无管线接入点 |
| 复刻传奇一瞬 | 它是云端服务，本地无法实现 |

---

### 六、一句话总结

> **徕卡一瞬 = 场景分割 + 人像分割 + 神经风格迁移 + 胶片建模，全部跑在 NPU 上。**
> **传奇一瞬 = 大模型，还要上传云端。**
>
> 它们是**新旗舰的硬件 + 软件 + 云服务**三者结合的产品，不是一段可以搬走的代码。
>
> 老机型想要类似观感，**正路是自己装第三方相机 App**（走标准 Camera2，不挑 NPU）；
> 想要"少一点 AI 味"，模块能帮你查有没有 `styletrans.bypass` 这类开关。


---

## 技术拆解

（原文件 LEICA-TECH-DECONSTRUCT.md，已并入本文件）

## 徕卡一瞬：技术拆解与开源等价方案

> 本文是**技术研究**，不含任何小米/徕卡的专有资源。
> 目的：把"徕卡一瞬"拆成可理解的技术环节，并给出**每一环的开源等价实现**。
>
> 分析来源：`Leica_M9_M3_B54_M9_MoreCamera.apk`（286 MB）的实物解析。

---

### 一、先回答一个关键问题：模型能读吗？

**不能 —— 而且这是厂商刻意的。**

实测模型文件头：

```
styletrans_low.minn       前 16 字节: 4e 4e 69 4d 01 00 00 00 01 00 02 00 21 00 00 00
                                     ↑↑↑↑↑↑↑↑
                                     魔数 "NNiM"
```

- **不是标准 MNN 魔数**（标准是 `MNN `）—— 说明套了小米自制的容器
- **算子名一个都搜不到**（`Convolution` / `Pooling` / `ReLU` 等全部无命中，
  只偶然匹配到 `Add` / `Pad` / `Sub` 这种通用词）
- 同一 APK 里有 **`assets/obfu_res/` 目录，111 个文件** —— `obfu` = **obfuscated（混淆）**

**结论：模型被混淆/加密，内部结构不可读。** 这不是技术门槛问题，
而是**厂商明确表达了"不希望被提取"**。

**所以本文不拆模型内部，只拆"用了哪些技术"—— 而那恰恰是真正能借鉴的部分。**

---

### 二、完整技术链路（已完全掌握）

```
拍照
  ↓
① 场景分割          libLMSceneSeg.so (7.86 MB)
   判断场景：人像 / 风景 / 夜景 / 逆光
  ↓
② 人像分割          human_segmentation_768 (6.0 MB，768×768 输入)
   把人从背景里抠出来
   ← 关键一步：风格只作用于该作用的地方，不糊到脸上
  ↓
③ 神经风格迁移      styletrans_low.minn (9.54 MB) / styletrans_high.minn (9.48 MB)
   + libmialgo_styletrans.so (13.04 MB)
   在 NPU 上跑，把画面往目标色彩风格迁移
  ↓
④ 色彩修正          styletrans_colorfix.minn (8.01 MB)
   防止风格迁移把颜色带偏
  ↓
⑤ 胶片建模          libleicamodelembed.so (4.53 MB)
                    libleicaq51base.so / libm9base.so / libb43tone.so
                    assets/leica_filter_param_m9_*.bin (1.6 MB)
                    assets/legend18/*_m10r_*.bin (1.5 MB)   ← 传奇一瞬
   套上具体徕卡机身的色彩签名（M9 / M10-R / Q 系列）
  ↓
⑥ 普通过滤器        res/raw/lut_*.png  (271 个)
                    512×512 RGB = **8×8×8 HALD CLUT**（标准格式）
  ↓
⑦ NPU 加速          libQnnHtpV81.so (10.96 MB) + libQnnHtpV81Skel.so (8.35 MB)
                    高通 Hexagon Tensor Processor
  ↓
出图
```

---

### 三、逐环节的开源等价方案

#### ① 场景分割

| 项 | 内容 |
|---|---|
| 徕卡的实现 | `libLMSceneSeg.so`（闭源，7.86 MB） |
| 技术类别 | 轻量语义分割 / 场景分类 |
| **开源等价** | **SegFormer-B0**、**DeepLabV3-MobileNetV3**、**MobileNetV3 分类器** |
| 老机型可行性 | ✅ sdm845 跑得动 MobileNet 级别的模型 |

#### ② 人像分割 ← **最容易做好的一环**

| 项 | 内容 |
|---|---|
| 徕卡的实现 | `lm_human_segmentation_768_model`（6 MB，768×768） |
| 技术类别 | Portrait Matting / Segmentation |
| **开源等价** | **MODNet**（专为人像抠图设计，轻量）<br>**RVM**（Robust Video Matting，实时）<br>**MediaPipe Selfie Segmentation**（Google，极轻） |
| 老机型可行性 | ✅ **MODNet 和 MediaPipe 都能在手机 GPU/CPU 上实时跑** |
| 备注 | 这一环开源方案**完全不输**闭源，是最值得直接用的 |

#### ③ 神经风格迁移 ← **核心，也是最有开源积累的一环**

| 项 | 内容 |
|---|---|
| 徕卡的实现 | `styletrans_*.minn` + `libmialgo_styletrans.so` |
| 技术类别 | Neural Style Transfer |
| **开源等价** | **AdaIN**（任意风格实时迁移，经典）<br>**Johnson et al. fast-neural-style**（有现成 ONNX/TFLite）<br>**CycleGAN / CUT**（无配对训练）<br>**StyleGAN 系**（更重） |
| 老机型可行性 | ✅ **AdaIN 是实时的**，sdm845 GPU 可以跑到可用帧率 |
| 关键点 | 徕卡用 `.minn`（MNN 格式）—— 而 **MNN 本身是阿里开源的**，你可以用 MNN 部署自己的模型 |

#### ④ 色彩修正

| 项 | 内容 |
|---|---|
| 徕卡的实现 | `styletrans_colorfix.minn` |
| 技术类别 | 色彩一致性 / 色偏抑制 |
| **开源等价** | 直方图匹配、**色彩一致性损失（color consistency loss）**<br>训练风格迁移模型时加这一项即可 |
| 备注 | 这一环不需要单独模型 —— **训练时加损失函数**就够了 |

#### ⑤ 胶片建模 ← **格式是标准的**

| 项 | 内容 |
|---|---|
| 徕卡的实现 | `leica_filter_param_m9_*.bin`（1.6 MB，二进制） |
| 技术类别 | 3D LUT / 色彩查找表 |
| **开源等价** | **HALD CLUT**（标准格式！）<br>**.cube / .3dl**（Resolve、Adobe 通用） |
| 关键点 | **271 个 `lut_*.png` 实测是 512×512 = 8×8×8 HALD CLUT**<br>这是**完全公开、有文档的标准格式** |

**这一环的意义**：所谓"徕卡 M9 色彩"就是**一张查找表**。
而 LUT 是标准格式，**你可以自己做一张**（见第六节）。

#### ⑥ NPU 加速

| 项 | 内容 |
|---|---|
| 徕卡的实现 | `libQnnHtpV81.so` + `libQnnHtpV81Skel.so`（高通 QNN，HTP V81） |
| **开源等价** | **NCNN**（腾讯，Vulkan GPU + CPU）<br>**MNN**（阿里，OpenCL + Vulkan + CPU）<br>**TFLite GPU Delegate**<br>**ONNX Runtime**（含 NNAPI） |
| 老机型可行性 | ✅ **NCNN / MNN 都支持 Vulkan 和 CPU**，sdm845 完全可用 |
| 关键差异 | 徕卡用 HTP V81（新旗舰 NPU）→ **老机型没有，但用 GPU/CPU 也能跑，只是慢一些** |

---

### 四、这套方案在老机型上到底能做到什么程度？

**诚实评估**（以 sdm845 / MIX 2S 为例）：

| 环节 | 可行性 | 预期 |
|---|---|---|
| 人像分割 | ✅ 很可行 | MediaPipe Selfie Segmentation 可实时 |
| 场景分割 | ✅ 可行 | 轻量分类器 |
| 风格迁移 | ⚠️ 降级可行 | AdaIN 单次推理约几百毫秒；**照片够用，预览卡顿** |
| 色彩修正 | ✅ 训练时解决 | 无额外开销 |
| LUT 调色 | ✅ **完全可行** | 几乎零开销 |
| NPU 加速 | ➖ 无 | 用 GPU(OpenCL/Vulkan) 或 CPU 代替 |

**结论**：老机型**做不出和徕卡一样的实时体验**，但**做得出效果接近的单张照片处理**。
瓶颈在算力（NPU 代次），不在算法 —— **算法这一层，开源方案一样都不缺。**

---

### 五、为什么这些**不能**写进本模块

**架构原因，不是能力原因**：

> **模块在拍照管线之外。它只能改"管线读取的条件"，不能成为管线的一环。**

上面每一环都需要：**读图 → 处理 → 写回**。模块没有这个阶段，也拿不到图像数据。

**能跑这些的必须是"一个 App"** —— 它在管线之内，能拿到帧。

所以正确的分工是：

| 角色 | 做什么 |
|---|---|
| **本模块** | 相机链路的运行条件（属性、配置）+ 诊断留证 |
| **一个独立 App** | 实际的图像处理（分割、风格迁移、LUT） |

---

### 六、想自己做"徕卡风格"，最实际的路径

**按投入从低到高：**

#### 路径 A：用现成 LUT（零开发，效果最直接）

1. 找**开源/免费**的胶片风格 LUT（HALD CLUT 格式，网上很多明确可商用的）
2. 用一个支持自定义 LUT 的相机 App 加载它

**为什么可行**：LUT 是标准格式，App 自己就能应用 —— **它在管线内**。

#### 路径 B：自己做一张 LUT（低投入，效果可控）

**原理**：LUT 就是"输入 RGB → 输出 RGB"的映射表。做法：

1. 找一张你喜欢的色调参考图
2. 用免费工具（GIMP + 插件、或 Python + `colour-science`）做色彩匹配
3. 导成 512×512 的 HALD CLUT PNG，或 `.cube`

**优点**：完全属于你，**没有任何法律问题**，而且可以反复调。

#### 路径 C：自己训练一个风格迁移模型（中高投入，最接近徕卡）

1. 用 **AdaIN** 或 **Johnson fast-neural-style** 的开源实现
2. 准备你的风格参考图集
3. 训练（单卡几小时）
4. 用 **NCNN** 或 **MNN** 部署到手机（两者都支持 Vulkan/CPU）
5. **这一步需要一个 App** —— 用 Android Studio + NCNN 的 JNI 接口

**这条路能真的做出来。** 难度在"写一个 App"，不在"搞到算法"——**算法全是开源的**。

---

### 七、一句话总结

> **算法确实存在，但模型被厂商刻意混淆（自制容器 + `obfu_res`），内部不可读。**
>
> **不过"借鉴"不需要读模型** —— 整条链路的每一环都是**公开技术的组合**：
> 场景分割、人像分割（MODNet/MediaPipe）、神经风格迁移（AdaIN）、
> 色彩一致性、胶片 LUT（HALD CLUT）、推理加速（NCNN/MNN）。
>
> **这些开源方案一个都不缺，而且老机型用 GPU/CPU 也能跑。**
>
> 唯一真正的差距是**算力**（徕卡用新旗舰的 NPU），不是算法。
>
> 而这些**都不可能写进本模块** —— 因为模块在拍照管线之外，
> 只能改"管线读取的条件"，不能处理图像。**能跑它们的必须是一个 App。**


---

## 八、v1.7.0 落地方案（2026-12-22）：theme 属性 + 随包 64³ LUT

> 本节是 v1.7.0 调查后的更新：相机 App（v60）里确有「传奇一瞬 / LegendaryEnter」与 M9/M3 相关代码，
> HAL 里也确有读 LUT 给成片调色的通道。模块能碰到的只有两处「管线读取的条件」：**theme 属性**与 **LUT 文件**。

### 8.1 证据（实读自带 LUT 的固件与相机 App）

| 证据 | 内容 |
|---|---|
| 固件 `/vendor/etc/camera/` | `leica_m9_64.bin`、`leica_m3_64.bin`，各 786432 B = 64x64x64x3 的单字节 3D LUT |
| 相机 HAL 成片调色 | 按 legendMode 选 LUT 文件 → 校验 786432 字节 → JPEG 解码 → 查表 → 重编码；尺寸不符时打 `Leica LUT mode %u invalid size in %s` |
| 相机 HAL 入口校验 | 只接受 legendMode 为 1 或 2，其它值返回原图；调色失败只打日志，不阻断拍照 |
| 相机 App 启动缓存 | 进程启动时读 `ro.theme_customize`、`ro.boot.product.theme_customize`、`ro.product.mod_device`、`camera.debug.theme_customize.disabled` 并缓存 |
| 相机 App 水印环境 | 拿两个 theme 属性与 `leica` 比对，决定水印与主题环境 |
| 相机 App 传奇一瞬入口 | 比较 `ro.theme_customize == "LCC"`，再读 `camera.debug.theme_customize.disabled`，两者共同门控入口 |
| 固件 `build.prop` | `ro.leica.camera=true`、`ro.theme_customize=LCC`、`ro.boot.product.theme_customize=P1_Leica`、`ro.product.essential.support=1` |
| 相机侧属性清点 | 没有任何能强制 legendMode 或徕卡状态的属性；`ro.leica.camera` 只出现在 `build.prop` 与 selinux contexts |

### 8.2 模块能做到哪一步

- 能（属性层，safe）：`prop-set` 写三个 theme 属性（内存，重启即失效，靠 `post-fs-data.sh` + `service.sh` 每次开机重打）。
  这是水印环境与传奇一瞬入口门控的输入。相机 App 在**类加载时**缓存属性 → 必须划掉相机进程重开。
- **能（文件层，需 `RISK_LEVEL≠safe` + `ENABLE_LIB=true`）**：把随包的两份 LUT 放到 `/vendor/etc/camera/`。
  `/vendor` 只读（EROFS）时不硬写原分区，改写进模块叠加层 `system/vendor/etc/camera/`，magic mount 开机盖上，**重启生效**，关开关后下一次 apply 自动撤掉叠加层文件。
- **不能**：替 App 发 `legendMode`；在 HAL 没有成片 LUT 调色通道的机型上造出该通道（这类机型只有主题属性生效，status 里写明）；改相机 APK / hook / patch（改版相机要动底层分区，该路线不采用）。
- **注意**：入口是否出现还受编译期设备配置与机型白名单影响；`legendMode` 与文件的对应（1=m9 还是 m3）未真机抓 log 确认。
  证据等级一律 **inferred**，真机验证：开 `ENABLE_LEICA_THEME` → 划掉相机重开看水印/入口；开 `ENABLE_LEICA_M9` + lib 等级 → 重启 → 拍照看 logcat `applied Leica LUT mode`。

### 8.3 模块实现（v1.7.0，默认全关）

- 开关：`ENABLE_LEICA_THEME`（徕卡主题：水印 + 专属入口）、`ENABLE_LEICA_M9`、`ENABLE_LEICA_M3`。
- 档位：`profiles/leica-theme/`（3 条 `prop-set`）；`profiles/leica-m9/`、`leica-m3/`（`base=leica-theme` + `add|/vendor/etc/camera|leica_m*_64.bin`）。
- 资源：`assets/leica/leica_m9_64.bin`、`leica_m3_64.bin`（随包，不进 `local/`）；`add` 源先找 `local/` 再回退 `assets/leica/`。
- 四个功能目标对照：① 水印 → `ENABLE_LEICA_THEME`；② 专属入口 → 同一组 theme 属性；④ 传奇一瞬 M9/M3 → `ENABLE_LEICA_M9` / `ENABLE_LEICA_M3`；
  ③「特效风格实现（上传自己的特效）」→ 本版未实现，方向是自备 64³ LUT 覆盖 m9/m3 槽位（模块侧命令与文件槽位），
  不依赖 APK 改动，留待下一版 PRD。
