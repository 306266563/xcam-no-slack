//! XCam 核心逻辑库。
//!
//! 设计约束（刻意的，见 Cargo.toml 注释）：
//!   · 零第三方依赖，纯 std
//!   · 核心是「纯函数 + 数据」：解析文本 → 结构体 → 决策
//!   · 所有"读取设备"的动作都通过 `Device` 这个数据快照完成，
//!     不从函数内部直接读文件 —— 这样才能在电脑上完整测试
//!
//! 这样设计的直接好处：设备指纹、选档、回滚判定这些最容易出错的地方，
//! 都能用构造出来的输入测，而不是非得上真机。

pub mod backup;
pub mod devsig;
pub mod patch;
pub mod profile;
pub mod registry;

/// 一个设备能报告出来的全部原始事实（快照）。
///
/// 为什么不直接读文件：真机上这些值来自 getprop / dumpsys / sysfs，
/// 在电脑上测不了。把"取数据"和"算结论"分开，结论部分就能 100% 覆盖测试。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Device {
    /// ro.product.device（机型代号，如 polaris / alioth / xaga / dada）
    pub device: String,
    /// ro.product.model（如 M2101K9C）
    pub model: String,
    /// ro.product.brand
    pub brand: String,
    /// ro.board.platform（如 sdm845 / sm8250 / mt6895 / sm8750）
    pub platform: String,
    /// ro.hardware：platform 缺失时的兜底来源
    pub hardware: String,
    /// ro.miui.ui.version.name
    pub miui: String,
    /// ro.build.version.release
    pub android: String,
    /// ro.build.version.sdk
    pub sdk: String,
    /// ro.product.cpu.abi（决定二进制能不能跑）
    pub abi: String,
    /// 设备树 model（比 getprop 更接近真实）
    pub dt_model: String,
}

impl Device {
    /// 平台串：优先 ro.board.platform，空则退回 ro.hardware。
    /// 很多机型两者只有一个有值，只读一个会漏判。
    pub fn platform_str(&self) -> &str {
        if !self.platform.is_empty() {
            self.platform.as_str()
        } else {
            self.hardware.as_str()
        }
    }

    /// 本机代号：ro.product.device 优先，空则用 dt_model 兜底。
    pub fn code(&self) -> &str {
        if !self.device.is_empty() {
            self.device.as_str()
        } else {
            self.dt_model.as_str()
        }
    }
}
