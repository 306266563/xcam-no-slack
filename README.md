# 相机不摆烂

面向 Xiaomi、Redmi 和 POCO 设备的相机配置、性能档位与诊断模块。

当前版本：**v1.5.0**

源码：[mouya-q/xcam-no-slack](https://github.com/mouya-q/xcam-no-slack)  
更新记录：[CHANGELOG](project-docs/CHANGELOG.md) · 设备与平台清单：[SUPPORTED](project-docs/SUPPORTED.md)

## 功能范围

- 识别设备代号、SoC 平台、系统版本、相机应用版本及可读取的 sensor 信息。
- 根据 SoC 世代与已登记设备选择 profile。
- 应用受支持的相机运行时属性及厂商配置项。
- 对允许修改的文件执行备份、原子替换、写后校验和回滚。
- 开机应用当前 profile，并监测设备或相机栈指纹变化。
- 检查相机服务状态；连续异常时触发熔断与回滚。
- 提供相机配置扫描、冲突检查、日志导出、叠加层检查、传感器信息和 A/B 对照工具。
- 在提供兼容 WebUI Root Shell Bridge 的管理器中显示 Miuix 界面；Kotlin/WASM 无法启动时使用 HTML/JavaScript 降级界面。

模块不替换相机 HAL，不修改启动分区，不上传设备数据。默认风险等级为 `safe`，文件修改项不会在该等级下执行。

## 管理器支持

| 管理器 | 安装与开机服务 | 图形界面 |
|---|---|---|
| KernelSU | 支持 | 使用管理器 WebUI Root Shell Bridge，支持 Kotlin/WASM 与 HTML 降级界面 |
| APatch | 支持 | 使用兼容的 `ksu.exec` Bridge；通过 `enableInsets` 处理系统栏 Insets |
| FPatch / FolkPatch | 支持模块脚本 | WebView 提供兼容的 `window.ksu.exec(command, callback)` API 时可使用 |
| Magisk | 支持安装、开机服务、操作按钮与 root 终端命令 | 当前模块没有 Magisk 专属 WebUI Root Shell Bridge；通过操作按钮或命令行管理 |

安装脚本可以识别管理器，但这不代表每个管理器都提供图形界面所需的 JavaScript Bridge。缺少兼容 Bridge 时，模块的开机服务、操作按钮和命令行功能仍可使用。

## 设备与平台适配

识别顺序为平台属性、SoC 属性和设备代号。SoC 世代决定通用 profile；有专属 profile 的设备优先使用专属配置。未登记设备回退到可识别的 SoC profile；无法确认平台或 profile 时使用安全默认路径，不推测 sensor 型号，也不套用其他机型的专属参数。

| 平台 | 识别范围 | 能力边界 |
|---|---|---|
| Qualcomm / CamX | Snapdragon 845、855、865/870、888、8 Gen 1–3、8 Elite、8 Elite Gen 5/6 等已登记平台 | 可应用经本机文件与键名检查确认的属性和配置项 |
| MediaTek / Imagiq | Dimensity 6000、8000、9000、9200、9300 等已登记平台 | 提供识别、诊断、版本监控和受支持的运行时操作；不跨设备修改闭源 DWP tuning 数据 |
| Exynos | 平台识别与基础诊断 | 不套用 Qualcomm 或 MediaTek 专属 profile |
| 未知平台 | 保留未知结果 | 只使用安全默认路径，不猜测 SoC 或 sensor |

设备注册表覆盖多个 Xiaomi、Redmi 和 POCO 代号。机型登记不等于每个系统版本、相机版本和 sensor 组合都已实机验证。没有设备专属实测依据的机型按 SoC 世代运行；修改前先执行扫描，确认本机文件、属性和键名。

常用检查：

```sh
xcamctl status
xcamctl resolve
xcamctl scan report
xcamctl sig
xcamctl cams
xcamctl sensor list
```

## 安装与升级

1. 从仓库 Releases 下载完整模块 ZIP。
2. 在 KernelSU、APatch 或 Magisk 中刷入。
3. 重启设备。
4. 在管理器操作按钮或 root 终端查看状态。

更新时刷入完整 ZIP，不要只替换 `webroot`。升级安装会从旧模块目录迁移运行状态，并保留已有运行时配置、profile、日志和备份；只补充缺失的默认配置项，不覆盖用户已经保存的值。

## 常用命令

```sh
xcamctl status            # 模块、设备与相机状态
xcamctl profiles          # 列出可用 profile
xcamctl resolve           # 查看设备识别与 profile 解析结果
xcamctl auto              # 根据设备与平台自动选档
xcamctl apply <profile>   # 应用指定 profile
xcamctl enable            # 启用模块
xcamctl disable           # 停用模块并回滚
xcamctl rollback          # 回滚文件与属性修改
xcamctl check             # 检查相机状态与模块冲突
xcamctl scan report       # 生成相机配置扫描报告
xcamctl diag              # 导出诊断信息
xcamctl gcam              # 检查 Camera2 / RAW 能力
xcamctl night              # 检查夜景与多帧配置
xcamctl overlay list      # 查看配置叠加层
```

修改运行时开关：

```sh
xcamctl set DEBUG true
xcamctl set RISK_LEVEL safe
```

默认配置位于 `config/xcam.conf`，运行时覆盖值位于 `run/applied.conf`，当前 profile 记录在 `run/state`。建议使用 `xcamctl set` 修改，不要在模块运行时直接编辑配置文件。

## 风险等级与回滚

| 等级 | 行为 |
|---|---|
| `safe` | 默认等级；跳过厂商文件修改项 |
| `file` | 允许对受支持的相机配置文件执行备份、写入与校验 |
| `lib` | 库级操作开关，默认关闭 |

文件修改可能导致相机服务异常或画面问题。启用 `file` 前先确认设备、文件路径和键名；修改后检查相机功能。出现异常时执行：

```sh
xcamctl rollback
xcamctl disable
```

模块包含备份、回滚与健康检查，但不能替代设备实测和独立备份。

## 构建与测试

需要 JDK 21 和可用的 Gradle 依赖下载环境。Rust 测试另需 Rust stable 工具链。

```sh
sh test/run-tests.sh
sh test/config-persistence.sh
sh test/manager-bridge-check.sh
sh test/platform-adapter-check.sh
cargo test --manifest-path rust/xcamd/Cargo.toml
sh build.sh
```

构建产物位于 `dist/`。CI 检查 Shell 回归、配置持久性、管理器 Bridge、SoC 映射并构建完整 ZIP。

CI 通过只代表自动化测试与构建环境中的结果。KernelSU、APatch、Magisk 和不同系统 WebView 的兼容性仍需对应管理器与设备上的实机验证。
