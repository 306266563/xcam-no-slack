# 项目状态

更新：2026-12-14  
目标版本：v1.5.0  
工作分支：`hardening/v1.5.0-compat`

## 项目概况

`xcam_no_slack` 是面向 Xiaomi、Redmi 和 POCO 设备的相机配置、性能档位与诊断模块。模块通过设备识别、profile、受限属性写入、厂商配置文件备份/补丁、运行健康检查和回滚管理相机栈，不替换 HAL，也不修改启动分区。

当前版本以 KernelSU、APatch 和 Magisk 的模块脚本运行方式为目标。图形 WebUI 需要管理器提供兼容的 Root Shell JavaScript Bridge；没有 Bridge 时仍可通过管理器操作按钮和 root 终端执行功能。

## v1.5.0 本轮变更

- 配置读取使用精确键匹配，避免前缀键冲突。
- 配置写入拒绝换行与回车，清理重复键，使用临时文件原子替换并回读校验。
- 配置更新使用目录锁串行化，避免多个管理器操作同时写坏配置。
- 新增 `xc_conf_seed`，安装时只补缺失默认值，不覆盖用户已有设置。
- 升级安装从旧模块目录迁移 `run/` 状态文件，保留运行配置、profile、日志和备份。
- 安装时优先恢复 `run/state` 或 `ACTIVE_PROFILE` 中仍然有效的 profile。
- SoC 平台属性统一大小写，并在主平台属性缺失时尝试读取硬件、MediaTek 平台和 SoC model 属性。
- APatch 使用 `enableInsets(true)`；KernelSU 使用 `enableEdgeToEdge(true)`。
- WASM 主界面和 HTML fallback 的版本标记统一为 v1.5.0。
- Linux 与 Windows 构建均从发布 WebUI 中剔除 source map。
- README、CHANGELOG、管理器兼容说明和 CI 工作流已更新。

## 设备与平台适配

设备注册表与 SoC profile 分别维护，机型别名和 SoC 映射有 Rust/Shell 回归检查。当前登记范围包括多代 Qualcomm Snapdragon、MediaTek Dimensity 平台，以及设备代号注册表中的 Xiaomi、Redmi、POCO 机型。

设备登记、SoC 归类与实机验证是不同状态：
- 已登记设备可以被识别，不代表每个系统版本、相机 App 版本和 sensor 组合都测试过。
- 没有设备专属 profile 的设备使用已知 SoC profile。
- 无法确认 SoC 或目标文件/键名时必须回退安全路径，不推测 sensor 或套用其他机型参数。
- MediaTek 的闭源 DWP tuning 数据不跨设备移植；当前侧重识别、诊断、版本监控和已验证的运行时能力。

完整条目见 `project-docs/SUPPORTED.md`、`system/bin/xcam_common.sh` 和 `rust/xcamd/src/registry.rs`。

## 管理器兼容性状态

| 管理器 | 模块脚本 | WebUI Bridge | 尚需验证 |
|---|---|---|---|
| KernelSU | 支持 | `window.ksu.exec`、`enableEdgeToEdge` | 不同 WebView 版本的 WASM、Insets、触摸和导航栏 |
| APatch | 支持 | `window.ksu.exec`、`enableInsets` | 实机顶部/底部 Insets、Root 回调和升级安装 |
| FPatch / FolkPatch | 取决于管理器模块脚本兼容性 | 仅在提供兼容 `window.ksu.exec` 时可用 | 对应版本的真实 WebView Bridge |
| Magisk | 支持安装脚本、服务、操作按钮和 root CLI | 当前无 Magisk 专属 WebUI Bridge | 模块操作按钮与安装/升级流程 |

源码静态检查不能替代各管理器的实际运行验证。

## 测试

自动化检查包括：
- Shell 语法、模块结构、profile 继承、备份/回滚、配置解析、SoC 映射和设备识别。
- 配置写入、重复键清理、特殊字符、默认值补齐和并发写入。
- KernelSU/APatch Bridge 调用、WASM fallback 入口及安全区域样式。
- Qualcomm、MediaTek、未知平台的世代映射与安全降级。
- WebAssembly 资源校验、完整模块 ZIP 打包和 ZIP 文件结构检查。
- Rust `xcamd` 单元测试。

最近一次可用 CI 日志中，Shell 回归与新增配置/Bridge/平台测试全部通过；WebUI 构建遇到 Maven Central HTTP 429 限流。随后增加了 Gradle 缓存与重试，并把 Rust 单元测试纳入工作流，需以最新 CI 结果为准。

## 发布前未完成事项

1. 在 KernelSU 真机验证 WASM 主界面、HTML fallback、Root Shell 回调、顶部 Insets、底部导航与触摸滚动。
2. 在 APatch 真机验证 `enableInsets`、安全区域和 Root Shell 回调。
3. 在 Magisk 验证刷入、覆盖升级、开机服务、操作按钮和 root CLI；不把它标成原生 WebUI 兼容。
4. 在 FPatch/FolkPatch 目标版本验证模块脚本和 WebUI Bridge。
5. 还原状态卡勾选标记与 LSPosed 原版的路径、描边、色彩和比例；Compose/SVG 应使用统一图形定义。
6. 对登记机型按 Android/HyperOS 版本、相机 App 版本、sensor 和 vendor 组合建立实测记录。
7. 对相机性能、夜景多帧、录像温控和 HAL 线程项进行 A/B 量化，不以 profile 名称或静态键名推断效果。
8. 完成更新安装、覆盖安装、模块目录迁移、重启和回滚的设备侧验证。

## 关键文件

- `customize.sh`：模块安装、升级状态迁移和默认值初始化。
- `service.sh`：开机识别、应用 profile、健康检查和熔断。
- `system/bin/xcam_common.sh`：设备识别、配置读写、备份与通用函数。
- `system/bin/xcam_apply.sh`：profile 解析与应用。
- `system/bin/xcamctl`：命令行控制、诊断与维护入口。
- `system/bin/xcamweb`：管理器 WebUI 的 JSON 接口和自检/日志导出。
- `webui/`：Kotlin Compose/WASM 界面及 HTML fallback。
- `profiles/` 与 `config/`：平台/设备策略和可验证配置清单。
- `test/`：Shell、配置、包结构、平台和设备识别回归。
- `rust/xcamd/`：设备注册、profile 解析和备份的 Rust 实现及单元测试。

