# 设备与平台支持矩阵

更新：2026-12-18 · 模块版本：v1.5.1

本页由当前设备注册表和 profile 目录整理。**已登记、可识别、存在 profile、有参数依据、实机验证通过是不同状态。** 登记不代表所有系统、相机 App、HAL 和 sensor 组合均已通过实机测试。

## 状态定义

| 状态 | 含义 |
|---|---|
| 已登记 | 设备代号存在于 Shell/Rust 注册表，可用于识别和诊断 |
| SoC 档可用 | 平台映射到现有世代 profile |
| 设备档 | 有设备专属 profile 和可执行条目 |
| 空设备模板 | 只保存设备信息；选档时跳过模板，实际使用父级 SoC profile |
| 已采集 | 仓库保存该型号的设备或配置资料；不代表模块效果已验证 |
| 实机验证通过 | 指定系统、相机 App、HAL 和 sensor 组合完成安装、应用、拍摄对照和回滚 |

## SoC 档位

| SoC 标签 | 平台串/代号 | Profile |
|---|---|---|
| `qcom-845` | `sdm845` / `sda845` | `soc-qcom-845` |
| `qcom-855` | `sm8150` | `soc-qcom-855` |
| `qcom-870`（历史 profile family key） | `sm8250` / `kona` | `soc-qcom-870` |
| `qcom-888` | `sm8350` | `soc-qcom-888` |
| `qcom-8gen1` | `sm8450` / `sm8475` / `taro` / `waipio` | `soc-qcom-8gen1` |
| `qcom-8gen2` | `sm8550` / `kalama` | `soc-qcom-8gen2` |
| `qcom-8gen3` | `sm8650` / `pineapple` | `soc-qcom-8gen3` |
| `qcom-8elite` | `sm8750` / `sun` | `soc-qcom-8elite` |
| `qcom-8elite-gen5` | `sm8850` / `canoe` / `kaanapali` | `soc-qcom-8elite-gen5` |
| `qcom-8elite-gen6` | `sm8950` / `glyph` | `soc-qcom-8elite-gen6` |
| `mtk-d9000` | `mt6983` | `soc-mtk-d9000` |
| `mtk-d9200` | `mt6985` | `soc-mtk-d9200` |
| `mtk-d9300` | `mt6989` | `soc-mtk-d9300` |
| `mtk-d8xxx` | `mt6895` / `mt6893` / `mt6877` | `soc-mtk-d8xxx` |
| `mtk-d6xxx` | `mt6789` / `mt6833` | `soc-mtk-d6xxx` |

`qcom-870` 是沿用的相机 profile family key，不是精确芯片型号。Snapdragon 865、865 Plus 与 870 的平台属性可能同属 `sm8250` / `kona`；有登记设备代号或精确 `ro.soc.model` 时，WebUI 会分别显示 865、865 Plus 或 870；只有 `kona` 等模糊值时显示 SM8250 family，不猜具体型号。现有相机 profile 仍共用 `soc-qcom-870`，本次没有擅自把同平台设备拆成未经验证的新 tuning profile。旧引用 `soc-mtk-d8100` 保留为兼容别名，继承到 `soc-mtk-d8xxx`。Exynos 有基础平台识别，但没有专属世代档；未知平台回退到 `safe-defaults`。

## 设备注册表

sensor 列为注册表提示值，不覆盖设备实时探测结果。未知值保持 `unknown`。

注册表中的 `SoC 标签` 列表示 profile family key，不应直接当作芯片市场型号。`umi` / `cmi` / `lmi` 的实际芯片为 Snapdragon 865；`alioth` / `thyme` 为 Snapdragon 870。

| 代号 | 机型 | 平台 | SoC 标签 | sensor 提示 | Profile 情况 |
|---|---|---|---|---|---|
| `polaris` | Xiaomi MIX 2S | `sdm845` | `qcom-845` | `IMX363` | 设备档 |
| `dipper` | Xiaomi Mi 8 | `sdm845` | `qcom-845` | `IMX363` | SoC 档 |
| `sirius` | Xiaomi Mi 8 SE | `sdm845` | `qcom-845` | `IMX576` | SoC 档 |
| `perseus` | Xiaomi MIX 3 | `sdm845` | `qcom-845` | `IMX363` | SoC 档 |
| `beryllium` | POCO F1 | `sdm845` | `qcom-845` | `IMX363` | SoC 档 |
| `cepheus` | Xiaomi Mi 9 | `sm8150` | `qcom-855` | `IMX586` | SoC 档 |
| `grus` | Xiaomi Mi 9 SE | `sm8150` | `qcom-855` | `IMX586` | SoC 档 |
| `raphael` / `raphaelin` | Redmi K20 Pro | `sm8150` | `qcom-855` | `IMX586` | SoC 档 |
| `andromeda` | Xiaomi MIX 3 5G | `sm8150` | `qcom-855` | `IMX363` | SoC 档 |
| `davinci` / `davinciin` | Redmi K20 | `sm8150` | `qcom-855` | `IMX582` | SoC 档 |
| `umi` / `cmi` | Xiaomi Mi 10 / 10 Pro | `sm8250` | `qcom-870` | `S5KHMX` | SoC 档 |
| `lmi` / `lmipro` | Redmi K30 Pro / POCO F2 Pro | `sm8250` | `qcom-870` | `IMX686` | SoC 档 |
| `alioth` / `aliothin` | Redmi K40 / POCO F3 | `sm8250` | `qcom-870` | `IMX582` | 设备档 |
| `thyme` | Xiaomi Mi 10S | `sm8250` | `qcom-870` | `S5KHMX` | SoC 档 |
| `star` / `ares` / `venus` | Xiaomi Mi 11 | `sm8350` | `qcom-888` | `S5KHM2` | SoC 档 |
| `mars` | Xiaomi Mi 11 Ultra | `sm8350` | `qcom-888` | `S5KGN2` | SoC 档 |
| `haydn` / `haydnin` | Redmi K40 Pro | `sm8350` | `qcom-888` | `IMX686` | SoC 档 |
| `renoir` | Xiaomi Mi 11 Lite 5G | `sm8350` | `qcom-888` | `OV64B` | SoC 档 |
| `cupid` / `rubens` / `matisse` | Xiaomi 12 | `sm8450` | `qcom-8gen1` | `IMX766` | SoC 档 |
| `zeus` | Xiaomi 12 Pro | `sm8450` | `qcom-8gen1` | `IMX707` | SoC 档 |
| `psyche` | Xiaomi 12X | `sm8450` | `qcom-8gen1` | `IMX766` | SoC 档 |
| `ingres` | Redmi K50 Gaming | `sm8450` | `qcom-8gen1` | `IMX686` | SoC 档 |
| `mayfly` | Xiaomi 12S | `sm8475` | `qcom-8gen1` | `IMX707` | SoC 档 |
| `diting` | Xiaomi 12S Pro | `sm8475` | `qcom-8gen1` | `IMX707` | SoC 档 |
| `unicorn` | Xiaomi 12S Ultra | `sm8475` | `qcom-8gen1` | `IMX989` | SoC 档 |
| `thor` | Xiaomi 12 Pro 天玑版 | `mt6983` | `mtk-d9000` | `IMX707` | SoC 档 |
| `yuechu` | Redmi K50 Ultra / K50 至尊版 | `sm8475` | `qcom-8gen1` | `S5KHM6` | SoC 档 |
| `ziyi` | Xiaomi Civi 2 | `sm8475` | `qcom-8gen1` | `IMX766` | SoC 档 |
| `fuxi` / `mondrian` / `redwood` | Xiaomi 13 | `sm8550` | `qcom-8gen2` | `IMX800` | SoC 档 |
| `nuwa` | Xiaomi 13 Pro | `sm8550` | `qcom-8gen2` | `IMX989` | SoC 档 |
| `ishtar` | Xiaomi 13 Lite | `sm8550` | `qcom-8gen2` | `IMX766` | SoC 档 |
| `socrates` | Redmi K60 Pro | `sm8550` | `qcom-8gen2` | `IMX800` | SoC 档 |
| `corot` | REDMI K60 Ultra | `mt6985` | `mtk-d9200` | `IMX800` | SoC 档 |
| `houji` / `duchamp` / `aurora` | Xiaomi 14 | `sm8650` | `qcom-8gen3` | `OV50H` | SoC 档 |
| `shennong` | Xiaomi 14 Pro | `sm8650` | `qcom-8gen3` | `OV50H` | SoC 档 |
| `manet` | Redmi K70 Pro | `sm8650` | `qcom-8gen3` | `OV50E` | SoC 档 |
| `vermeer` | Redmi K70 | `sm8650` | `qcom-8gen3` | `OV50E` | SoC 档 |
| `dada` / `zorn` / `amethyst` | Xiaomi 15 | `sm8750` | `qcom-8elite` | `OV50H` | 空设备模板 → `soc-qcom-8elite` |
| `haotian` | Xiaomi 15 Pro | `sm8750` | `qcom-8elite` | `OV50H` | SoC 档 |
| `miro` | Redmi K80 Pro | `sm8750` | `qcom-8elite` | `OV50E` | SoC 档 |
| `pudding` / `nezha` | Xiaomi 17 | `sm8850` | `qcom-8elite-gen5` | `OV50X` | SoC 档 |
| `pandora` | Xiaomi 17 Pro | `sm8850` | `qcom-8elite-gen5` | `OV50X` | SoC 档 |
| `popsicle` | Xiaomi 17 Pro Max | `sm8850` | `qcom-8elite-gen5` | `OV50X` | SoC 档 |
| `songyuan` | REDMI K100 Pro Max | `sm8850` | `qcom-8elite-gen5` | `unknown` | 空设备模板 → `soc-qcom-8elite-gen5` |
| `xaga` / `xagapro` | Redmi Note 11T Pro / Note 11T Pro+ / K50i | `mt6895` | `mtk-d8xxx` | `S5KGW1` | 设备档 |

当前注册表包含 63 个设备代号（45 条 Shell 记录）。Rust/Shell 注册表由 CI 测试校验代号与 SoC 映射一致性。

UMI 采集记录（传感器模组、CamX 配置目录与本次诊断边界）见 [`project-docs/devices/umi.md`](./devices/umi.md)。该记录属于“已采集”，不是实机调参验证。

## 设备档案

- `device-polaris`：MIX 2S 设备档。
- `device-alioth`：K40 / POCO F3 设备档。
- `device-xaga`：MTK 设备运行时属性与说明。
- `device-dada`：空模板；使用 `soc-qcom-8elite`。
- `device-songyuan`：空模板；使用 `soc-qcom-8elite-gen5`。

`songyuan` 的 `0x9B` 是厂商内部相机模组编号，不是可直接映射为 Sony、Samsung 或 OmniVision 型号的公开 sensor 型号，因此保持 `unknown`。

## 能力边界

### Qualcomm / CamX

使用对应 SoC profile。文件和属性是否生效，取决于本机 vendor/odm 文件、键名和权限：
- `RISK_LEVEL=safe` 跳过文件修改项；`file` 等级才允许备份、叠加、校验和回滚。
- 对本机不存在的目标文件不执行写入。
- 设备识别成功不代表该世代中的每个候选键都存在；修改前应执行扫描。

### MediaTek / Imagiq

MTK 使用独立 profile，不继承 Qualcomm CamX 文件规则。当前侧重设备识别、诊断、版本指纹和经本机确认存在的运行时属性。机型绑定的 tuning 数据不跨设备套用。
- `prop-if-exists` 在本机属性不存在时跳过。
- profile 中注释的候选项不是已启用功能；需要本机扫描后再逐项测试。
- 不将 CamX `camxoverridesettings.txt` 规则用于 mtkcam。

### 未知平台

不猜测 SoC、sensor 或厂商键。若没有已知平台 profile，则仅使用 `safe-defaults`。

## 运行时检查

在 root 终端执行：

```sh
xcamctl status
xcamctl resolve
xcamctl scan report
xcamctl scan keys
xcamctl sig
xcamctl cams
xcamctl sensor list
xcamctl check
```

## 管理器兼容性

| 管理器 | 模块脚本 | WebUI |
|---|---|---|
| KernelSU | 支持模块安装与服务脚本 | `window.ksu.exec` Root Shell Bridge；Kotlin/WASM 主界面，HTML fallback |
| SukiSU-Zako | 支持模块安装与服务脚本 | [WebView 源码](https://github.com/Lama3L9R/SukiSU-Zako/blob/zako/manager/app/src/main/java/zako/zako/zako/ui/webui/WebViewInterface.kt) 提供 `window.ksu.exec(cmd, callback)` 与 JSON `moduleInfo()`；Activity 自行处理 edge-to-edge 和 WebView Insets |
| APatch | 支持模块脚本 | 通过兼容的 `window.ksu.exec` Bridge；Insets 能力随版本变化 |
| FPatch / FolkPatch | 需按具体版本确认 | 仅在 WebView 提供兼容 `ksu.exec` API 时可用 |
| Magisk | 支持安装、服务和 CLI | 当前没有 Magisk 专属 WebUI Root Shell Bridge；通过操作按钮或 root CLI |

安装脚本、开机服务、操作按钮、Root Shell Bridge、Insets 和 WASM 是不同的兼容项。静态测试不能替代各管理器的设备侧验证。

## CI 与实机验证

CI 检查 Shell 回归、配置持久性和并发写入、平台映射、管理器 Bridge 静态接口、Rust 单元测试及模块打包。CI 不验证真实相机成像，也不代替不同 HyperOS/MIUI、Android、相机 App、HAL 和 sensor 组合的实机验证。

没有对应设备和系统组合的可复现记录时，状态应保持“已登记”或“可识别”，不能标为“实机验证通过”。
