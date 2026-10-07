# 徕卡一瞬 / 传奇一瞬：技术实现链路

> 本文是**纯技术分析**，不含任何代码或模型文件。
> 分析来源：`Leica_M9_M3_B54_MoreCamera.apk`（小米徕卡相机，286 MB）的实物解析，
> 以及公开报道。用途是让用户理解这两个功能**到底做了什么**，
> 从而判断"老机型能不能有类似效果、该走哪条路"。

---

## 一、两个功能是什么

| 功能 | 技术本质 | 公开来源 |
|---|---|---|
| **徕卡一瞬** | **端侧模型 + 胶片建模** —— 不是滤镜 | [网易：小米揭秘徕卡一瞬如何实现](https://m.163.com/dy/article/KI3KGQ8F0511CPVM.html) |
| **传奇一瞬** | **大模型影像**，小米 18 Pro 系列首发，**支持上传云端无损处理** | [IT之家](https://m.ithome.com/html/1007474.htm)、[PConline](https://m.pcpop.com/article_6950994.html) |

**关键区别**：
- 徕卡一瞬 = **端侧**（手机本地跑模型）
- 传奇一瞬 = **大模型 + 云端**（[原片数据可上传云端无损处理](https://m.ithome.com/html/1007474.htm)）

---

## 二、技术链路（从 APK 实物解析出来的）

### 2.1 实际存在的文件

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

### 2.2 链路还原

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

### 2.3 关键线索：那些名字是**徕卡相机型号**

```
m9      → Leica M9      （2009 年，CCD，色彩以"厚重"著称）
q51     → Leica Q (Typ 116) 系列
b43     → Leica 机身代号
```

**所以"胶片建模"的准确含义是：模拟特定徕卡机身的色彩响应曲线。**

这不是"加个滤镜"——滤镜是全局的色彩映射表；这里是**神经网络学习出来的、带场景与人像感知的风格迁移**。

---

## 三、为什么老机型跑不了（三重门槛）

### 门槛 1：NPU 代次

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

### 门槛 2：模型运行环境

`.minn` 是 **MNN**（阿里推理框架）格式。要用它需要：
- MNN 运行时库
- 正确的输入张量（尺寸、格式、归一化方式）
- **接入拍照管线**（拿到原始帧、在正确时机插入、输出回管线）

**这是一整套工程，不是一个文件的事。**

### 门槛 3：传奇一瞬还要**云端**

[公开报道](https://m.ithome.com/html/1007474.htm)明确说"原片数据可在相册上传云端无损处理"——
**大模型在小米的服务器上跑**。本地既没有模型也没有算力。

**云端服务无法被"下载"或"搬进"任何本地模块。**

---

## 四、更直接的问题：这些功能**在你机器里根本不存在**

- **徕卡一瞬** —— 徕卡联名旗舰才有（小米 14/15 Ultra、17T 系列等）
- **传奇一瞬** —— **小米 18 Pro 系列首发**

**MIX 2S（2018 年）、Redmi K40、Note 11T Pro 都没有徕卡联名。**

所以这不是"功能被藏起来了可以解锁"，是**这些机型的相机 App 里压根没有这套东西**。

---

## 五、老机型想要类似效果：正路在哪

### ✅ 正路：自己装第三方相机 App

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

### ✅ 关掉已有的 AI 风格化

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

### ❌ 不做的事

| 项 | 原因 |
|---|---|
| 下载徕卡算法 | 专有技术，无公开实现；能找到的只有盗版 APK |
| 打包进模块 | 侵权（与拒绝内置 GCam 同一条线） |
| 移植模型到你机器 | 硬件不支持 + 无框架 + 无管线接入点 |
| 复刻传奇一瞬 | 它是云端服务，本地无法实现 |

---

## 六、一句话总结

> **徕卡一瞬 = 场景分割 + 人像分割 + 神经风格迁移 + 胶片建模，全部跑在 NPU 上。**
> **传奇一瞬 = 大模型，还要上传云端。**
>
> 它们是**新旗舰的硬件 + 软件 + 云服务**三者结合的产品，不是一段可以搬走的代码。
>
> 老机型想要类似观感，**正路是自己装第三方相机 App**（走标准 Camera2，不挑 NPU）；
> 想要"少一点 AI 味"，模块能帮你查有没有 `styletrans.bypass` 这类开关。
