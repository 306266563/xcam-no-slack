# xcamd —— XCam 核心工具（Rust）

模块的机型识别、相机版本指纹、选档决策的**单一事实来源**。
用 Rust 写而不是 shell，是为了这几个具体理由（不是为了用 Rust 而用）：

| 问题 | shell 里的表现 | Rust 里的处理 |
|---|---|---|
| SoC 串互相包含 | `sdm845` 被通配 `sm*` 吃掉，误判成 8gen1（真的写错过） | `match` 顺序显式，且有回归测试锁住 |
| 机型注册表分散 | shell、文档、测试三处手工同步必然漂移 | 单一 `DEVICES` 常量，测试直接校验 |
| 字符串指纹 | 依赖 `sha256sum`，缺失时行为不一致 | 自带 FNV-1a，零依赖、两侧可复现 |
| 幂等与错误处理 | `set -e` 下 `case` 无匹配分支会静默退出（真的踩过） | 类型系统 + `Result`，不靠约定 |

## 设计约束

1. **零第三方依赖**。不引 crate = 没有供应链风险、没有版本漂移、离线可构建。
   需要哈希就自己写 FNV-1a（用途是变化检测，不是密码学）。
2. **纯函数 + 数据快照**。所有"读设备"集中在 `probe_*`，决策逻辑（`registry` /
   `devsig` / `profile`）只吃 `Device` / `SigInput` 结构体。
   于是**决策部分能在电脑上 100% 覆盖测试**，不必非上真机。
3. **不猜**。读不到的字段输出 `unknown`，绝不编一个值填上去 ——
   一个编造的 sensor 型号会让你按错误硬件去调参。

## 命令

```sh
xcamd identify    # 识别机型/平台/SoC世代/相机版本，给出支持级别与 ABI 兼容性
xcamd sig         # 设备/相机版本指纹，并与上次对比（变化即告警，逐字段列差异）
xcamd resolve     # 选档依据全展开：候选、命中规则、为什么跳过某个档
xcamd devices     # 列出内置机型注册表
xcamd compat      # 说明本二进制能在哪些设备上运行
```

环境变量：
- `XCAM_MODDIR` 模块目录（默认 `/data/adb/modules/xcam_no_slack`）
- `XCAM_LASTSIG` 上次指纹文件路径（供 `sig` 做变化检测）
- `XCAM_ROOT` 探测根目录，**仅用于在电脑上测试**（默认空 = 真实根路径）

## 本机开发与测试

```powershell
# 本机跑测试（Windows 上 msvc 缺 link.exe，用 gnu 工具链）
cargo +stable-x86_64-pc-windows-gnu test

# 本机跑一遍（用假设备数据，不需要真机）
$env:XCAM_ROOT = "target/test-sandbox/live-alioth"
$env:XCAM_MODDIR = "..\.."
.\target\debug\xcamd.exe identify
.\target\debug\xcamd.exe resolve
```

测试里有一组 `sandbox()` 辅助：**刻意不用 `std::env::temp_dir()`**——
在没有 TEMP 写权限的环境里（受限沙箱/只读容器）它会失败，而且报出来的是
"系统找不到指定的路径"这种极难定位的间接错误。改用 crate 自己的
`target/test-sandbox/`，测试只依赖自己的工作区。

## 交叉编译到 Android

```powershell
pwsh -File ../build-android.ps1              # arm64, API 21
pwsh -File ../build-android.ps1 -Abi all     # 三种 ABI
pwsh -File ../build-android.ps1 -Api 29      # Android 10 起
```

**必须有 Android NDK**：Rust 能生成目标代码，但链接可执行文件需要 NDK 的
clang 与 bionic crt 启动文件。没有 NDK 时脚本会明确报错并给出获取方式。

兼容性：**ABI 位数才是硬门槛，机型新旧不是。** arm64 覆盖 2015 年后绝大多数
小米/红米/POCO（含 2018 年的 MIX 2S）。armv7 需单独构建。

## 与 shell 侧的关系

当前状态（v1）：
- **设备运行时用 shell 实现**（`system/bin/xcamctl` 等），已在设备上可跑
- **Rust 是权威实现**，机型注册表与选档逻辑以它为准
- 尚未把 arm64 二进制打进 zip —— 因为构建机上没有 NDK，
  我不会交付一个没编译验证过的二进制

拿到 NDK 后，把 `rust/out/xcamd-aarch64-linux-android` 放进
模块的 `system/bin/xcamd`，shell 侧即可改为调用它（注册表与选档随之统一）。
