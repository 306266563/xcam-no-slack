//! 设备 / 相机版本指纹。
//!
//! 目的有两个，第二个更重要：
//!   1. 让"选哪套参数"有据可依
//!   2. **版本一变，之前的验证结论就作废** —— 必须能自动发现这件事，
//!      否则用户会在失效的结论上继续调参
//!
//! 指纹必须满足两条：同样的输入永远得到同样的输出；任一维度变化必定改变结果。

use crate::registry::{device_tier, soc_series};
use crate::Device;
use std::fmt::Write as _;

/// 相机 App 信息。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct CameraApp {
    /// 包名；未找到为空
    pub package: String,
    /// versionName；dumpsys 不可用时为 "未知"
    pub version: String,
    /// versionCode
    pub version_code: String,
}

impl CameraApp {
    pub fn found(&self) -> bool {
        !self.package.is_empty()
    }
    /// "包名@版本名"，未找到时输出 none
    pub fn label(&self) -> String {
        if self.found() {
            format!("{}@{}", self.package, self.version)
        } else {
            "none".to_string()
        }
    }
}

/// 用于指纹的一份完整快照。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SigInput {
    pub device: Device,
    pub camera: CameraApp,
    /// 相机 HAL 库指纹，如 "camera.qcom.so:a1b2c3d4e5f6"
    pub hal: String,
    /// 相机核心库指纹
    pub lib: String,
    /// 厂商相机配置指纹
    pub conf: String,
    /// sensor 型号识别结果
    pub sensor: String,
}

impl SigInput {
    /// 单行、稳定顺序、便于 diff 的签名串。
    ///
    /// 用固定字段顺序而不是 HashMap：HashMap 的遍历顺序不确定，
    /// 会让"同样的设备算出不同指纹"，这种 bug 极难发现。
    pub fn signature(&self) -> String {
        let mut s = String::with_capacity(320);
        let _ = write!(
            s,
            "model={}({});dt={};platform={};soc={};tier={};miui={};android={};sdk={};abi={};cam={};hal={};lib={};conf={};sensor={}",
            nz(&self.device.model),
            nz(self.device.code()),
            nz(&self.device.dt_model),
            nz(self.device.platform_str()),
            soc_series(self.device.platform_str()),
            device_tier(self.device.platform_str()),
            nz(&self.device.miui),
            nz(&self.device.android),
            nz(&self.device.sdk),
            nz(&self.device.abi),
            self.camera.label(),
            nz(&self.hal),
            nz(&self.lib),
            nz(&self.conf),
            nz(&self.sensor),
        );
        s
    }

    /// 逐字段差异，用于告警时告诉用户"到底哪一项变了"。
    /// 返回 (字段名, 旧值, 新值)。
    pub fn diff(&self, old: &SigInput) -> Vec<(String, String, String)> {
        let mut out = Vec::new();
        let a = self.fields();
        let b = old.fields();
        for ((k1, v1), (k2, v2)) in a.iter().zip(b.iter()) {
            debug_assert_eq!(k1, k2, "字段顺序必须一致，否则 diff 会错位");
            if v1 != v2 {
                out.push((k1.to_string(), v2.clone(), v1.clone()));
            }
        }
        out
    }

    fn fields(&self) -> Vec<(&'static str, String)> {
        vec![
            ("机型", nz(&self.device.model).to_string()),
            ("代号", nz(self.device.code()).to_string()),
            ("设备树", nz(&self.device.dt_model).to_string()),
            ("平台", nz(self.device.platform_str()).to_string()),
            ("SoC世代", soc_series(self.device.platform_str()).to_string()),
            ("档次", device_tier(self.device.platform_str()).to_string()),
            ("MIUI", nz(&self.device.miui).to_string()),
            ("Android", nz(&self.device.android).to_string()),
            ("SDK", nz(&self.device.sdk).to_string()),
            ("ABI", nz(&self.device.abi).to_string()),
            ("相机", self.camera.label()),
            ("相机HAL", nz(&self.hal).to_string()),
            ("相机库", nz(&self.lib).to_string()),
            ("厂商配置", nz(&self.conf).to_string()),
            ("sensor", nz(&self.sensor).to_string()),
        ]
    }
}

fn nz(s: &str) -> &str {
    if s.is_empty() {
        "none"
    } else {
        s
    }
}

/// FNV-1a 64 位。用途是**变化检测**，不是密码学。
///
/// 为什么不用加密哈希：这里只需要"变了没有"，不需要抗碰撞；
/// 自带 FNV 可以零依赖、且在 shell 和 Rust 两侧都能算出一致结果。
/// 如果将来需要抗篡改，再换 SHA-256。
pub fn fnv1a64(s: &str) -> u64 {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for b in s.as_bytes() {
        h ^= *b as u64;
        h = h.wrapping_mul(0x0000_0100_0000_01b3);
    }
    h
}

/// 签名 + 短哈希，可直接写进 lastsig 文件。
pub fn fingerprint(input: &SigInput) -> (String, String) {
    let sig = input.signature();
    let h = format!("{:016x}", fnv1a64(&sig));
    (sig, h)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample() -> SigInput {
        SigInput {
            device: Device {
                device: "alioth".into(),
                model: "M2012K11AC".into(),
                brand: "Redmi".into(),
                platform: "sm8250".into(),
                hardware: "qcom".into(),
                miui: "V13.0.3.0".into(),
                android: "12".into(),
                sdk: "31".into(),
                abi: "arm64-v8a".into(),
                dt_model: "Redmi K40".into(),
            },
            camera: CameraApp {
                package: "com.android.camera".into(),
                version: "4.3.000120".into(),
                version_code: "400300120".into(),
            },
            hal: "camera.qcom.so:deadbeef1234".into(),
            lib: "libcamxcore.so:001122334455".into(),
            conf: "camxoverridesettings.txt:aabbccddeeff".into(),
            sensor: "IMX582".into(),
        }
    }

    #[test]
    fn signature_is_deterministic() {
        let a = sample();
        let b = sample();
        assert_eq!(a.signature(), b.signature());
        assert_eq!(fingerprint(&a).1, fingerprint(&b).1);
    }

    #[test]
    fn camera_version_change_changes_fingerprint() {
        // 这是本功能存在的理由：相机 App 更新必须被检出
        let a = sample();
        let mut b = sample();
        b.camera.version = "4.4.000210".into();
        assert_ne!(fingerprint(&a).1, fingerprint(&b).1);

        let d = b.diff(&a);
        assert_eq!(d.len(), 1, "应该只有相机版本一项变化，实际: {d:?}");
        assert_eq!(d[0].0, "相机");
        assert_eq!(d[0].1, "com.android.camera@4.3.000120"); // 旧
        assert_eq!(d[0].2, "com.android.camera@4.4.000210"); // 新
    }

    #[test]
    fn hal_change_changes_fingerprint() {
        let a = sample();
        let mut b = sample();
        b.hal = "camera.qcom.so:999999999999".into();
        assert_ne!(a.signature(), b.signature());
    }

    #[test]
    fn field_count_matches() {
        // diff 依赖两侧字段顺序一致，字段数变化时必须立刻发现
        assert_eq!(sample().fields().len(), 15);
    }

    #[test]
    fn missing_camera_is_reported_not_faked() {
        let mut a = sample();
        a.camera = CameraApp::default();
        assert!(a.signature().contains("cam=none"));
        assert!(!a.camera.found());
    }

    #[test]
    fn empty_fields_become_none_not_empty() {
        let mut a = sample();
        a.device.miui = String::new();
        assert!(a.signature().contains("miui=none"));
    }

    #[test]
    fn fnv_is_stable_across_runs() {
        // 固定值断言：一旦有人改了 FNV 实现，这里会立刻失败
        assert_eq!(fnv1a64(""), 0xcbf2_9ce4_8422_2325);
        assert_eq!(fnv1a64("a"), 0xaf63_dc4c_8601_ec8c);
    }
}
