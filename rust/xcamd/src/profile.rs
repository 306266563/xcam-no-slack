//! 选档（profile resolution）。
//!
//! 优先级链：device-<代号> → soc-<世代> → platform-<平台> → safe-defaults
//!
//! 两个容易出错的点，都在这里被显式处理：
//!   1. 安装时自动生成的 `device-*` 是**空模板**，不能因为它存在就把
//!      已经验证过的 soc-*/platform-* 档顶掉
//!   2. 必须能解释"为什么选它、为什么没选别的" —— 否则自动选档选错了，
//!      用户只能看到结果看不到原因，无从排查

use crate::Device;
use std::fs;
use std::path::{Path, PathBuf};

/// 空模板标记。安装脚本会把它写在自动生成的档位首行。
pub const EMPTY_TEMPLATE_MARKER: &str = "XCAM_EMPTY_TEMPLATE";

/// 选档的兜底项，必须永远存在。
pub const SAFE_DEFAULTS: &str = "safe-defaults";

/// 一个候选档位。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Candidate {
    /// 档位名（目录名），如 device-alioth
    pub name: String,
    /// 优先级，数字越小越优先
    pub priority: u8,
    /// 命中规则的人话解释
    pub reason: String,
    /// 是否是安装时生成的空模板
    pub is_empty_template: bool,
}

/// 选档结果。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Resolution {
    /// 最终选中的档位名
    pub chosen: String,
    /// 全部候选（已按优先级排序，含被跳过的）
    pub candidates: Vec<Candidate>,
}

impl Resolution {
    /// 选中项
    pub fn chosen_candidate(&self) -> Option<&Candidate> {
        self.candidates.iter().find(|c| c.name == self.chosen)
    }
}

/// 用设备信息构造优先级链（不管文件是否存在）。
/// 返回 (档位名, 优先级, 理由)。
pub fn priority_chain(device: &Device) -> Vec<(String, u8, String)> {
    let code = device.code();
    let soc = crate::registry::soc_series(device.platform_str());
    let plat = crate::registry::platform_of(device.platform_str()).as_str();

    let mut chain = Vec::with_capacity(4);
    if !code.is_empty() {
        chain.push((
            format!("device-{code}"),
            0,
            format!("本机专属档（按设备代号 {code} 匹配）"),
        ));
    }
    chain.push((
        format!("soc-{soc}"),
        1,
        format!("按 SoC 世代匹配（{soc}：相机链随世代整体换代，可用键会变）"),
    ));
    chain.push((
        format!("platform-{plat}"),
        2,
        format!("按相机平台匹配（{plat}：高通走 CamX/CHI，联发科走 Imagiq，可调项不同）"),
    ));
    chain.push((
        SAFE_DEFAULTS.to_string(),
        3,
        "保守兜底档（零风险项）".to_string(),
    ));
    chain
}

/// 判断某档位是否为"安装时生成的空模板"。
///
/// 只看前 3 行：标记就在首行，没必要读完整个文件（老机型 IO 慢）。
pub fn is_empty_template(overrides_path: &Path) -> bool {
    let Ok(text) = read_head(overrides_path, 3) else {
        return false;
    };
    text.lines().any(|l| l.contains(EMPTY_TEMPLATE_MARKER))
}

/// 只读文件开头若干行，避免把大文件整个读进来。
fn read_head(path: &Path, max_lines: usize) -> Result<String, std::io::Error> {
    use std::io::{BufRead, BufReader};
    let f = fs::File::open(path)?;
    let reader = BufReader::new(f);
    let mut out = String::new();
    for (i, line) in reader.lines().enumerate() {
        if i >= max_lines {
            break;
        }
        let line = line?;
        out.push_str(&line);
        out.push('\n');
    }
    Ok(out)
}

/// 统计 overrides.list 里"生效条目"数（跳过空行与注释）。
pub fn count_active_entries(overrides_path: &Path) -> usize {
    let Ok(text) = fs::read_to_string(overrides_path) else {
        return 0;
    };
    text.lines()
        .map(str::trim)
        .filter(|l| !l.is_empty() && !l.starts_with('#'))
        .count()
}

/// 在给定目录下解析出选中的档位。
///
/// `profiles_dir` 是模块的 profiles 目录。
pub fn resolve(profiles_dir: &Path, device: &Device) -> Resolution {
    let mut candidates: Vec<Candidate> = Vec::new();

    for (name, priority, reason) in priority_chain(device) {
        let overrides = overrides_path(profiles_dir, &name);
        if !overrides.is_file() {
            continue;
        }
        let empty = is_empty_template(&overrides);
        candidates.push(Candidate {
            name,
            priority,
            reason,
            is_empty_template: empty,
        });
    }

    // 选中第一个"非空模板"的候选；如果没有非空的，退回第一个候选；
    // 再没有候选（连 safe-defaults 都没有）就返回 safe-defaults 作为名字，
    // 由调用方去报"档位缺失"，而不是 panic。
    let chosen = candidates
        .iter()
        .find(|c| !c.is_empty_template)
        .or_else(|| candidates.first())
        .map(|c| c.name.clone())
        .unwrap_or_else(|| SAFE_DEFAULTS.to_string());

    Resolution {
        chosen,
        candidates,
    }
}

pub fn overrides_path(profiles_dir: &Path, profile: &str) -> PathBuf {
    profiles_dir.join(profile).join("overrides.list")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Device;

    fn dev(code: &str, platform: &str) -> Device {
        Device {
            device: code.to_string(),
            platform: platform.to_string(),
            ..Default::default()
        }
    }

    #[test]
    fn chain_order_is_device_then_soc_then_platform_then_safe() {
        let c = priority_chain(&dev("alioth", "sm8250"));
        let names: Vec<&str> = c.iter().map(|x| x.0.as_str()).collect();
        assert_eq!(
            names,
            vec!["device-alioth", "soc-qcom-870", "platform-qcom", "safe-defaults"]
        );
        // 优先级必须严格递增
        for w in c.windows(2) {
            assert!(w[0].1 < w[1].1, "优先级必须递增: {:?}", c);
        }
    }

    #[test]
    fn tier1_devices_resolve_to_their_expected_chain() {
        // 第一梯队四台：这是 v1 的验收基准，任何改动都不能让它们错位
        let cases = [
            ("polaris", "sdm845", "soc-qcom-845"),
            ("alioth", "sm8250", "soc-qcom-870"),
            ("xaga", "mt6895", "soc-mtk-d8xxx"),
            ("dada", "sm8750", "soc-qcom-8elite"),
        ];
        for (code, plat, expect_soc) in cases {
            let c = priority_chain(&dev(code, plat));
            assert_eq!(c[0].0, format!("device-{code}"), "{code} 应首位是专属档");
            assert_eq!(c[1].0, expect_soc, "{code} 的 SoC 档位不对");
            // 理由文案里应当出现世代编号（取 "qcom-845" -> "845"），
            // 这样既验证了文案含世代信息，又不会因为标点/措辞改动而误报
            let num = expect_soc.split('-').nth(1).unwrap();
            assert!(
                c[1].2.contains(num),
                "{code}: SoC 档位的理由文案里应含世代编号 {num}，实际: {}",
                c[1].2
            );
        }
    }

    #[test]
    fn unknown_device_still_gets_soc_and_platform_chain() {
        // 非第一梯队机型也必须能用（给泛化档），不能只剩 safe-defaults
        let c = priority_chain(&dev("someunknowncode", "sm8550"));
        let names: Vec<&str> = c.iter().map(|x| x.0.as_str()).collect();
        assert_eq!(
            names,
            vec![
                "device-someunknowncode",
                "soc-qcom-8gen2",
                "platform-qcom",
                "safe-defaults"
            ]
        );
    }

    #[test]
    fn empty_device_code_omits_device_entry() {
        let c = priority_chain(&dev("", "mt6895"));
        let names: Vec<&str> = c.iter().map(|x| x.0.as_str()).collect();
        // 没有代号就不该生成 "device-" 这种空档位
        assert!(!names.iter().any(|n| *n == "device-"), "{names:?}");
        assert_eq!(names[0], "soc-mtk-d8xxx");
    }

    #[test]
    fn platform_detection_matches_expected() {
        for (p, expect) in [
            ("sdm845", "qcom"),
            ("sm8250", "qcom"),
            ("sm8750", "qcom"),
            ("mt6895", "mtk"),
            ("mt6985", "mtk"),
        ] {
            assert_eq!(crate::registry::platform_of(p).as_str(), expect, "{p}");
        }
    }
}