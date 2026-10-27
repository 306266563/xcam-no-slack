# 参考资料台账

记录本项目查过的外部资料、判定结论与抓取渠道。原始文件不入库（版权与体积原因），要点已提取进 `KEYS.md`。

## 一、收录判据

资料是否与本项目相关，只看一件事：**它讲的是不是 CamX/HAL 这一层的运行条件**。

| 出现这些字样 | 判定 |
| --- | --- |
| `camxoverridesettings.txt`、`camxsettings.xml`、`persist.vendor.camera.*`、`/vendor/etc/camera`、`/odm/etc/camera`、CamX、chi-cdk、HAL3、Vendor Tag | 相关，收 |
| `CameraX`、`camera-core`、`UseCase`、`PreviewView`、`bindToLifecycle`、`ImageCapture.Builder`、`gradle` 依赖 | App 层，不收 |

理由：CameraX 是应用层 Jetpack 库，链路为 CameraX → Camera2 API → CameraService → camera provider → CamX/HAL，与本项目修改的位置隔两层。

## 二、有增量，要点已提取

| 文件 | 字节 | 提取到 |
| --- | --- | --- |
| `CamX-log系统详解.md` | 11615 | `KEYS.md` 6.1～6.4：日志开关四种方式、`<VariableName>` 取值规则、CamX 模块位表、chi-cdk 等级位表 |
| `深入理解高通-Camx-CHI-架构.md` | 45157 | `KEYS.md` 6.1：`HAL3Module` → `HwEnvironment` → `SettingsManager` → `OverrideSettingsFile` 初始化链路 |
| `Qcom-Camx-架构（二）.md` | 26538 | `KEYS.md` 6.3：位表交叉验证（`logWarningMask=0x82` = Sensor+HAL、`logInfoMask=0x50080` = hal/core/chi） |
| `Camx-chicdk.md` | 7770 | `KEYS.md` 6.1：`overrideLogLevels` 取等级位图的说明 |

## 三、通识，无新增可落地结论

读过，未发现能改变现有档位或结论的内容。

| 文件 | 字节 |
| --- | --- |
| `Camera-camx-hal-架构（一）.md` | 30144 |
| `【转】深入理解Camera-基础知识点.md` | 23916 |
| `【Camera】多摄像头支持.md` | 12276 |
| `【Camera】HAL-系统介绍.md` | 11260 |
| `Android-Camera-架构.md` | 10848 |
| `【Camera】Camera元数据与3A模式.md` | 7697 |
| `【Camera】Camera-HAL-3-&-HAL-1.md` | 5122 |

## 四、无关

| 文件 | 说明 |
| --- | --- |
| `线程、多线程和线程池面试专题.md`（19547） | Android 面试题合集，与相机链路无关 |
| `CamX-VendorTag解析.md`（1033） | 只有开头一节，后续全是空标题，半成品 |
| CameraX 系列（官方 overview / architecture / configuration 三篇 + 《Android Camera-CameraX源码分析》） | App 层，见第一节判据 |

## 五、抓取渠道备忘

本机网络环境下实测可用的渠道：

| 渠道 | 状态 |
| --- | --- |
| `api.github.com`（`git/trees`、`git/blobs`） | 可用 |
| `curl "https://ghproxy.net/https://raw.githubusercontent.com/..."` | 可用，能下原文 |
| `raw.githubusercontent.com` 直连 | 超时 |
| `cdn.jsdelivr.net`、`cdn.statically.io` | 超时（被网关重写成 raw 后同样超时） |
| `github.com` HTML 页 | `ECONNRESET` |
| CSDN（含 `blog`/`download`/`wenku`） | 521 安全验证 |
| 知乎 | 403；`api/v4/articles` 返回 `code 10003` |
| `icode.best` | 403 Cloudflare 挑战页 |
| `grep.app/api` | 429 |
| `jianshu.com` | 200 但正文为内联 SVG/HTML 外壳，取不到文字 |

## 六、原文留存位置

- 用户下载的 13 篇：`C:\Users\1\Downloads\*.md`
- GitHub 直取的三篇：`local/refs/log2.md`、`tag.md`、`chicdk.md`（与用户下载的对应文件逐字节一致）
- `local/` 在 `.gitignore` 内，不入库
