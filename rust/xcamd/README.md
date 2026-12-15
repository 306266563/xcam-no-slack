# xcamd（Rust）

`xcamd` 是设备识别、平台映射、profile 解析、设备指纹与备份/回滚逻辑的 Rust 参考实现。

**当前刷入模块的运行时仍由 Shell 脚本执行。** `service.sh`、`system/bin/xcamctl`、`system/bin/xcam_apply.sh` 和 `system/bin/xcamweb` 是模块实际调用链；`xcamd` 测试用于校验决策逻辑和注册表数据，目前没有将 Rust 可执行文件接入刷入模块。

## 责任边界

| 组件 | 当前职责 |
|---|---|
| Shell 运行时 | 安装、开机应用、属性与文件操作、备份/回滚、诊断、管理器 JSON 接口 |
| Rust `xcamd` | 独立的设备识别与 profile 决策实现；单元测试校验边界和数据一致性 |
| CI | 执行 Shell 回归、Rust 单元测试、注册表同步测试，并构建完整模块 ZIP |

Rust 与 Shell 两侧都保留设备识别数据。CI 对两侧的设备代号和 SoC 标签执行一致性检查，防止同一设备在不同实现中被映射到不同世代。

## 设计约束

1. 不能确认的字段输出 `unknown`，不根据相似机型推测 sensor。
2. SoC 精确匹配优先于前缀兜底，避免旧平台落入新世代。
3. profile 解析需要说明候选档、命中理由和空模板跳过情况。
4. 备份路径必须为安全的绝对路径；还原前重新校验，拒绝路径穿越和不受支持的路径格式。
5. 设备型号、SoC、sensor、profile 存在和实机验证分别记录。

## 测试

需要 Rust stable 工具链：

```sh
cargo test --manifest-path rust/xcamd/Cargo.toml
```

测试覆盖：
- Qualcomm / MediaTek 平台与 SoC 世代映射。
- 设备代号唯一性、字段完整性及 Shell 注册表同步。
- 空模板跳过和设备档继承行为。
- 备份索引解析、路径安全、备份镜像及还原回滚。
- 配置补丁的键匹配、幂等性和错误输入处理。

## Android 交叉编译

交叉编译脚本位于 `rust/build-android.ps1`，需要 Android NDK 与 Rust Android target：

```powershell
pwsh -File rust/build-android.ps1
pwsh -File rust/build-android.ps1 -Abi all
pwsh -File rust/build-android.ps1 -Api 29
```

构建成功不表示二进制已经接入模块。要接入运行时，仍需实现调用边界、参数与输出协议、Android 文件权限、SELinux 约束、故障回退，并为每个 ABI 建立设备侧测试；在这些条件满足前，正式模块继续使用已测试的 Shell 实现。
