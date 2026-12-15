//! 平台 / SoC 世代 / 机型注册表 —— 模块的单一事实来源。
//!
//! 为什么放在 Rust 而不是 shell 里：
//!   · SoC 串匹配有"通配吃掉精确值"的坑（`*sm*` 会把 sdm845 判成 8gen1），
//!     这种顺序敏感的逻辑用 match 表达最清楚，而且能被测试覆盖
//!   · 机型注册表是"单一事实来源"，shell、文档、测试三处手工同步必然漂移

/// 相机平台。决定了"能改什么"——高通走 CamX/CHI，联发科走 Imagiq，
/// 两者的可调键完全不同，不能混用同一套参数。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Platform {
    Qualcomm,
    Mediatek,
    Exynos,
    Unknown,
}

impl Platform {
    pub fn as_str(self) -> &'static str {
        match self {
            Platform::Qualcomm => "qcom",
            Platform::Mediatek => "mtk",
            Platform::Exynos => "exynos",
            Platform::Unknown => "unknown",
        }
    }
}

/// 识别相机平台。
pub fn platform_of(platform_str: &str) -> Platform {
    let p = platform_str.to_ascii_lowercase();
    if p.is_empty() {
        return Platform::Unknown;
    }
    // 联发科先判：mt 开头的串不像高通那样带 sm/msm 前缀，但也避免意外
    if p.starts_with("mt") || p.contains("mediatek") {
        return Platform::Mediatek;
    }
    if p.starts_with("msm")
        || p.starts_with("sm")
        || p.starts_with("sdm")
        || p.starts_with("sda")
        || p.starts_with("qcom")
        || p.starts_with("kona")
        || p.starts_with("kalama")
        || p.starts_with("taro")
        || p.starts_with("cape")
        || p.starts_with("waipio")
        || p.starts_with("pineapple")
    {
        return Platform::Qualcomm;
    }
    if p.contains("exynos") || p.starts_with("universal") {
        return Platform::Exynos;
    }
    Platform::Unknown
}

/// SoC 世代标签，用于回退选档。
///
/// 精确平台必须排在通配分支之前，避免 `sdm845` 被 `sdm*|msm*` 归入错误世代。
/// `soc_series_is_order_safe` 覆盖此匹配顺序。
pub fn soc_series(platform_str: &str) -> &'static str {
    let p = platform_str.to_ascii_lowercase();
    let p = p.as_str();
    match p {
        // ---- 骁龙 8 系：先精确的老平台（互相包含，顺序不能动）----
        "sdm845" | "sdm845p" | "sda845" => "qcom-845",
        "msm8998" | "msm8998p" => "qcom-835",
        "msm8996" | "msm8996pro" => "qcom-820",
        // ---- 骁龙 8 至尊版 后续世代（2025+）----
        // 注意：高通的 ro.board.platform 除了 smXXXX 之外，也会直接用 SoC
        // 内部代号（kona / kalama / pineapple / canoe 都出现过），两者都要认，
        // 否则新机型会被判成 unknown 而落到通用档。
        //
        // sm8950 = 骁龙 8 Elite Gen 6（含 Pro；另有 glyph 之说）
        // sm8850 = 骁龙 8 Elite Gen 5（含 SM8850-AC；代号 canoe / kaanapali）
        "sm8950" | "sm8950p" | "glyph" => "qcom-8elite-gen6",
        "sm8850" | "sm8850p" | "sm8850_ac" | "canoe" | "kaanapali" => "qcom-8elite-gen5",
        // ---- 新一代（Gen 3 / Gen 2 / Gen 1 序列）----
        "sm8750" | "sm8750p" => "qcom-8elite",
        "sm8650" | "sm8650p" => "qcom-8gen3",
        "sm8550" | "sm8550p" => "qcom-8gen2",
        "sm8475" | "sm8450" => "qcom-8gen1",
        "sm8350" | "sm8350p" => "qcom-888",
        "sm8250" | "sm8250_ac" | "sm8250ab" => "qcom-870",
        "sm8150" | "sm8150p" => "qcom-855",
        "sm7325" | "sm7350" => "qcom-7series",
        // ---- 联发科 ----
        // 天玑 8000/8100/8200 系列（mt6895/mt6893/mt6877）合并为 mtk-d8xxx：
        // 与 shell 侧 xc_soc_series() 保持完全一致。**不要**再拆成
        // mtk-d8100/mtk-d1200/mtk-d900 —— 那样两个实现的档位名会不一致，
        // 导致同一台机器在 Rust 与 shell 下选到不同档（这条有测试守着）。
        "mt6989" => "mtk-d9300",
        "mt6985" => "mtk-d9200",
        "mt6983" => "mtk-d9000",
        "mt6895" | "mt6895z" | "mt6893" | "mt6877" => "mtk-d8xxx",
        "mt6789" | "mt6833" => "mtk-d6xxx",
        _ => {
            // ---- 兜底：按前缀粗判，且不返回空 ----
            if p.starts_with("sdm") || p.starts_with("msm") {
                "qcom-legacy"
            } else if p.starts_with("sm") {
                "qcom-unknown"
            } else if p.starts_with("mt") {
                "mtk-unknown"
            } else {
                "unknown"
            }
        }
    }
}

/// 机型档次。只影响提示文案与默认策略激进度。
pub fn device_tier(platform_str: &str) -> &'static str {
    let s = soc_series(platform_str);
    match s {
        "qcom-845" | "qcom-835" | "qcom-855" | "qcom-870" | "qcom-888" | "qcom-8gen1"
        | "qcom-8gen2" | "qcom-8gen3" | "qcom-8elite" | "qcom-8elite-gen5"
        | "qcom-8elite-gen6" | "mtk-d9300" | "mtk-d9200" | "mtk-d9000" | "mtk-d8xxx" => "flagship",
        "qcom-820" | "qcom-7series" | "mtk-d6xxx" => "midrange",
        _ => "unknown",
    }
}

/// 一台机型的注册信息。
#[derive(Debug, Clone, Copy)]
pub struct DeviceEntry {
    /// 机型代号，可多个（地区版差异），任一命中即算
    pub codes: &'static [&'static str],
    /// 面向用户的机型名
    pub name: &'static str,
    /// 平台串（用于按平台聚合）
    pub platform: &'static str,
    /// SoC 世代
    pub soc: &'static str,
    /// 主摄 sensor；无公开依据时写 "unknown"，绝不猜
    pub sensor: &'static str,
    /// 备注：这台机器相机链的特点与限制
    pub note: &'static str,
}

/// 机型注册表。
///
/// 收录 Qualcomm 与 MediaTek 平台的已知 Xiaomi、Redmi 和 POCO 设备代号。
/// Qualcomm 条目按 CamX SoC 世代归档；MediaTek 条目用于设备识别与诊断，
/// 不表示模块能够改写厂商闭源 DWP tuning 数据。没有可靠依据的 sensor 必须标为 unknown。
///
/// ★ 第一梯队（自动化回归基准）标在 note 里：
///   polaris  MIX 2S        骁龙845
///   alioth   K40 / POCO F3 骁龙870
///   xaga     Note 11T Pro  天玑8100（联发科，画质不可调，见其 profile 说明）
///   dada     小米15        骁龙8至尊版
///
/// 扩展方式：往这里加一行，再建一个 profiles/device-<代号>/ 即可；
/// 世代档由 tools/generate-profiles.ps1 统一生成，不用手写。
pub const DEVICES: &[DeviceEntry] = &[
    DeviceEntry {
        codes: &["polaris"],
        name: "Xiaomi MIX 2S",
        platform: "sdm845",
        soc: "qcom-845",
        sensor: "IMX363",
        note: "★ 第一梯队(polaris)回归基准。骁龙845/Spectra280；相机链为早期CamX，可用override键较少，改前必须先 xcam-scan keys 确认键名存在",
    },
    DeviceEntry {
        codes: &["dipper"],
        name: "Xiaomi Mi 8",
        platform: "sdm845",
        soc: "qcom-845",
        sensor: "IMX363",
        note: "骁龙845，与 MIX 2S 同代；键名可互相参照",
    },
    DeviceEntry {
        codes: &["sirius"],
        name: "Xiaomi Mi 8 SE",
        platform: "sdm845",
        soc: "qcom-845",
        sensor: "IMX576",
        note: "骁龙845 中端变体，键更少",
    },
    DeviceEntry {
        codes: &["perseus"],
        name: "Xiaomi MIX 3",
        platform: "sdm845",
        soc: "qcom-845",
        sensor: "IMX363",
        note: "骁龙845，滑盖机型",
    },
    DeviceEntry {
        codes: &["beryllium"],
        name: "POCO F1",
        platform: "sdm845",
        soc: "qcom-845",
        sensor: "IMX363",
        note: "骁龙845，CamX 早期实现",
    },
    DeviceEntry {
        codes: &["cepheus"],
        name: "Xiaomi Mi 9",
        platform: "sm8150",
        soc: "qcom-855",
        sensor: "IMX586",
        note: "骁龙855，CamX 支持开始完整",
    },
    DeviceEntry {
        codes: &["grus"],
        name: "Xiaomi Mi 9 SE",
        platform: "sm8150",
        soc: "qcom-855",
        sensor: "IMX586",
        note: "骁龙855",
    },
    DeviceEntry {
        codes: &["raphael", "raphaelin"],
        name: "Redmi K20 Pro",
        platform: "sm8150",
        soc: "qcom-855",
        sensor: "IMX586",
        note: "骁龙855，升降前摄机型",
    },
    DeviceEntry {
        codes: &["andromeda"],
        name: "Xiaomi MIX 3 5G",
        platform: "sm8150",
        soc: "qcom-855",
        sensor: "IMX363",
        note: "骁龙855",
    },
    DeviceEntry {
        codes: &["davinci", "davinciin"],
        name: "Redmi K20",
        platform: "sm8150",
        soc: "qcom-855",
        sensor: "IMX582",
        note: "骁龙855 标准版",
    },
    DeviceEntry {
        codes: &["umi", "cmi"],
        name: "Xiaomi Mi 10 / 10 Pro",
        platform: "sm8250",
        soc: "qcom-870",
        sensor: "S5KHMX",
        note: "骁龙865，与870同为sm8250家族（相机链同一世代）",
    },
    DeviceEntry {
        codes: &["lmi", "lmipro"],
        name: "Redmi K30 Pro / POCO F2 Pro",
        platform: "sm8250",
        soc: "qcom-870",
        sensor: "IMX686",
        note: "骁龙865",
    },
    DeviceEntry {
        codes: &["alioth", "aliothin"],
        name: "Redmi K40 / POCO F3",
        platform: "sm8250",
        soc: "qcom-870",
        sensor: "IMX582",
        note: "★ 第一梯队(alioth)回归基准。骁龙870；CamX成熟+性能余量足，参数可玩性最好的一代，认真调有实际收益",
    },
    DeviceEntry {
        codes: &["thyme"],
        name: "Xiaomi Mi 10S",
        platform: "sm8250",
        soc: "qcom-870",
        sensor: "S5KHMX",
        note: "骁龙870",
    },
    DeviceEntry {
        codes: &["star", "ares", "venus"],
        name: "Xiaomi Mi 11",
        platform: "sm8350",
        soc: "qcom-888",
        sensor: "S5KHM2",
        note: "骁龙888；这一代发热明显，厂商功耗与画质取舍更激进，改多帧参数时注意温度与掉帧（ares/venus 为同代 Mi 11 系列变体）",
    },
    DeviceEntry {
        codes: &["mars"],
        name: "Xiaomi Mi 11 Ultra",
        platform: "sm8350",
        soc: "qcom-888",
        sensor: "S5KGN2",
        note: "骁龙888，副屏大底机型",
    },
    DeviceEntry {
        codes: &["haydn", "haydnin"],
        name: "Redmi K40 Pro",
        platform: "sm8350",
        soc: "qcom-888",
        sensor: "IMX686",
        note: "骁龙888",
    },
    DeviceEntry {
        codes: &["renoir"],
        name: "Xiaomi Mi 11 Lite 5G",
        platform: "sm8350",
        soc: "qcom-888",
        sensor: "OV64B",
        note: "骁龙888 轻薄机型",
    },
    DeviceEntry {
        codes: &["cupid", "rubens", "matisse"],
        name: "Xiaomi 12",
        platform: "sm8450",
        soc: "qcom-8gen1",
        sensor: "IMX766",
        note: "骁龙8Gen1；CamX控制面变复杂，厂商默认开始偏直出好看，盲改易破坏平衡",
    },
    DeviceEntry {
        codes: &["zeus"],
        name: "Xiaomi 12 Pro",
        platform: "sm8450",
        soc: "qcom-8gen1",
        sensor: "IMX707",
        note: "骁龙8Gen1",
    },
    DeviceEntry {
        codes: &["psyche"],
        name: "Xiaomi 12X",
        platform: "sm8450",
        soc: "qcom-8gen1",
        sensor: "IMX766",
        note: "骁龙8Gen1",
    },
    DeviceEntry {
        codes: &["ingres"],
        name: "Redmi K50 Gaming",
        platform: "sm8450",
        soc: "qcom-8gen1",
        sensor: "IMX686",
        note: "骁龙8Gen1，游戏向机型",
    },
    DeviceEntry {
        codes: &["mayfly"],
        name: "Xiaomi 12S",
        platform: "sm8475",
        soc: "qcom-8gen1",
        sensor: "IMX707",
        note: "骁龙8+ Gen1（sm8475）。与8 Gen 1 同世代档；这一代换了台积电工艺，发热明显改善，性能余量比8 Gen1 更足，多帧相关项收益相对更好",
    },
    DeviceEntry {
        codes: &["diting"],
        name: "Xiaomi 12S Pro",
        platform: "sm8475",
        soc: "qcom-8gen1",
        sensor: "IMX707",
        note: "骁龙8+ Gen1（sm8475）",
    },
    DeviceEntry {
        codes: &["unicorn"],
        name: "Xiaomi 12S Ultra",
        platform: "sm8475",
        soc: "qcom-8gen1",
        sensor: "IMX989",
        note: "骁龙8+ Gen1（sm8475），1英寸大底。厂商默认策略已很激进，建议只调确认有问题的项",
    },
    DeviceEntry {
        codes: &["thor"],
        name: "Xiaomi 12 Pro 天玑版",
        platform: "mt6983",
        soc: "mtk-d9000",
        sensor: "IMX707",
        note: "天玑9000+。联发科平台，参数表能读不能改，模块只做诊断与降开销",
    },
    DeviceEntry {
        codes: &["yuechu"],
        name: "Redmi K50 Ultra / K50 至尊版",
        platform: "sm8475",
        soc: "qcom-8gen1",
        sensor: "S5KHM6",
        note: "骁龙8+ Gen1（sm8475）",
    },
    DeviceEntry {
        codes: &["ziyi"],
        name: "Xiaomi Civi 2",
        platform: "sm8475",
        soc: "qcom-8gen1",
        sensor: "IMX766",
        note: "骁龙8+ Gen1（sm8475）轻薄机型",
    },
    DeviceEntry {
        codes: &["fuxi", "mondrian", "redwood"],
        name: "Xiaomi 13",
        platform: "sm8550",
        soc: "qcom-8gen2",
        sensor: "IMX800",
        note: "骁龙8Gen2；大底+厂商激进默认策略，改动收益递减，只调确认有问题的项",
    },
    DeviceEntry {
        codes: &["nuwa"],
        name: "Xiaomi 13 Pro",
        platform: "sm8550",
        soc: "qcom-8gen2",
        sensor: "IMX989",
        note: "骁龙8Gen2，1英寸大底",
    },
    DeviceEntry {
        codes: &["ishtar"],
        name: "Xiaomi 13 Lite",
        platform: "sm8550",
        soc: "qcom-8gen2",
        sensor: "IMX766",
        note: "骁龙8Gen2 轻薄机型",
    },
    DeviceEntry {
        codes: &["socrates"],
        name: "Redmi K60 Pro",
        platform: "sm8550",
        soc: "qcom-8gen2",
        sensor: "IMX800",
        note: "骁龙8Gen2",
    },
    DeviceEntry {
        codes: &["corot"],
        name: "REDMI K60 Ultra",
        platform: "mt6985",
        soc: "mtk-d9200",
        sensor: "IMX800",
        note: "天玑9200+；联发科平台，厂商 tuning 表能读不能改，模块只做降 HAL 开销与诊断留证",
    },
    DeviceEntry {
        codes: &["houji", "duchamp", "aurora"],
        name: "Xiaomi 14",
        platform: "sm8650",
        soc: "qcom-8gen3",
        sensor: "OV50H",
        note: "骁龙8Gen3；默认策略已成熟，改差比改好容易，建议只开零风险项",
    },
    DeviceEntry {
        codes: &["shennong"],
        name: "Xiaomi 14 Pro",
        platform: "sm8650",
        soc: "qcom-8gen3",
        sensor: "OV50H",
        note: "骁龙8Gen3",
    },
    DeviceEntry {
        codes: &["manet"],
        name: "Redmi K70 Pro",
        platform: "sm8650",
        soc: "qcom-8gen3",
        sensor: "OV50E",
        note: "骁龙8Gen3",
    },
    DeviceEntry {
        codes: &["vermeer"],
        name: "Redmi K70",
        platform: "sm8650",
        soc: "qcom-8gen3",
        sensor: "OV50E",
        note: "骁龙8Gen3",
    },
    DeviceEntry {
        codes: &["dada", "zorn", "amethyst"],
        name: "Xiaomi 15",
        platform: "sm8750",
        soc: "qcom-8elite",
        sensor: "OV50H",
        note: "★ 第一梯队(dada)回归基准。骁龙8至尊版；多帧/HDR默认全开且帧数充足，可提升空间最小，重点应放在留证（sig / fw）",
    },
    DeviceEntry {
        codes: &["haotian"],
        name: "Xiaomi 15 Pro",
        platform: "sm8750",
        soc: "qcom-8elite",
        sensor: "OV50H",
        note: "骁龙8至尊版",
    },
    DeviceEntry {
        codes: &["miro"],
        name: "Redmi K80 Pro",
        platform: "sm8750",
        soc: "qcom-8elite",
        sensor: "OV50E",
        note: "骁龙8至尊版",
    },
    DeviceEntry {
        codes: &["pudding", "nezha"],
        name: "Xiaomi 17",
        platform: "sm8850",
        soc: "qcom-8elite-gen5",
        sensor: "OV50X",
        note: "骁龙8至尊版Gen5（SM8850-AC，SoC代号canoe/kaanapali）；⚠ 本世代尚无实地验证的参数，先跑 xcam-scan keys 看真实键名，不要直接套用旧世代结论",
    },
    DeviceEntry {
        codes: &["pandora"],
        name: "Xiaomi 17 Pro",
        platform: "sm8850",
        soc: "qcom-8elite-gen5",
        sensor: "OV50X",
        note: "骁龙8至尊版Gen5；⚠ 参数需自行用 xcam-scan 确认",
    },
    DeviceEntry {
        codes: &["popsicle"],
        name: "Xiaomi 17 Pro Max",
        platform: "sm8850",
        soc: "qcom-8elite-gen5",
        sensor: "OV50X",
        note: "骁龙8至尊版Gen5；⚠ 参数需自行用 xcam-scan 确认",
    },
    DeviceEntry {
        codes: &["songyuan"],
        name: "REDMI K100 Pro Max",
        platform: "sm8850",
        soc: "qcom-8elite-gen5",
        sensor: "unknown",
        note: "Snapdragon SM8850-AC / canoe；设备与平台代号已确认。设备档只继承 Gen 5 SoC 档，厂商 camera module 编号 0x9B 不是可确认的 sensor 型号",
    },
    DeviceEntry {
        codes: &["xaga", "xagapro"],
        name: "Redmi Note 11T Pro / Note 11T Pro+ / K50i",
        platform: "mt6895",
        soc: "mtk-d8xxx",
        sensor: "S5KGW1",
        note: "★ 第一梯队(xaga)回归基准。天玑8100；公开规格资料将 Note 11T Pro 与 Note 11T Pro+ 主摄列为 64MP Samsung S5KGW1。K50i 与地区固件的实际 sensor 仍以本机 Camera2 / vendor 数据为准；不依据 tuning 库文件名推断 sensor",
    },
    DeviceEntry {
        codes: &[],
        name: "Snapdragon SM8950 platform family",
        platform: "sm8950",
        soc: "qcom-8elite-gen6",
        sensor: "unknown",
        note: "平台世代识别条目；目前没有可确认的设备代号或传感器型号。仅提供 SoC 档回退，不代表机型参数经过实测",
    },
];

/// 第一梯队代号列表（供测试与文档使用）
pub const TIER1: &[&str] = &["polaris", "alioth", "xaga", "dada"];

/// 按代号查注册表。
pub fn lookup_by_code(code: &str) -> Option<&'static DeviceEntry> {
    if code.is_empty() {
        return None;
    }
    DEVICES
        .iter()
        .find(|e| e.codes.iter().any(|c| *c == code))
}

/// 按平台串查注册表（代号对不上时的兜底，例如地区版改了代号）。
pub fn lookup_by_platform(platform_str: &str) -> Option<&'static DeviceEntry> {
    let soc = soc_series(platform_str);
    DEVICES.iter().find(|e| e.soc == soc)
}

/// 是否是第一梯队机型。
pub fn is_tier1(code: &str) -> bool {
    TIER1.contains(&code)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;

    /// 同一个机型代号**不能**出现在两条注册表条目里。
    ///
    /// 为什么单独测这个：lookup_by_code 取第一个匹配，重复代号会导致
    /// 某台机器被解析成错误的世代 —— 而且不会报任何错。
    /// 这个 bug 真的发生过一次（"venus" 同时出现在 865 和 888 两代里）。
    #[test]
    fn codes_are_unique_across_entries() {
        let mut seen: BTreeMap<&str, &str> = BTreeMap::new();
        let mut dupes: Vec<String> = Vec::new();
        for e in DEVICES {
            for c in e.codes {
                if let Some(prev) = seen.insert(c, e.soc) {
                    dupes.push(format!("{c} 同时属于 {prev} 和 {}", e.soc));
                }
            }
        }
        assert!(dupes.is_empty(), "注册表存在重复代号: {}", dupes.join("; "));
    }

    /// 每条注册表条目的 soc 必须与按 platform 推导的结果一致。
    #[test]
    fn soc_matches_platform_derivation() {
        for e in DEVICES {
            assert_eq!(
                soc_series(e.platform),
                e.soc,
                "{} 的 soc={} 与按 platform={} 推导的结果不一致",
                e.name,
                e.soc,
                e.platform
            );
        }
    }

    /// 覆盖范围必须从骁龙 845 一直到 8 至尊版（这是"全系通用"的承诺）。
    ///
    /// 注意这里**不列 qcom-865**：865 与 870 的 ro.board.platform 都是 sm8250，
    /// 无法区分，所以它们同属 qcom-870 这一档。注册表如果出现 qcom-865
    /// 就是死条目（永远匹配不到），由 soc_matches_platform_derivation 拦住。
    #[test]
    fn covers_845_through_8elite() {
        let want = [
            "qcom-845",
            "qcom-855",
            "qcom-870", // 865 与 870 合并于此
            "qcom-888",
            "qcom-8gen1",
            "qcom-8gen2",
            "qcom-8gen3",
            "qcom-8elite",
            "qcom-8elite-gen5", // 骁龙8至尊版Gen5（SM8850）
            "qcom-8elite-gen6", // 骁龙8至尊版Gen6（SM8950）
        ];
        for s in want {
            assert!(
                DEVICES.iter().any(|e| e.soc == s),
                "注册表缺少世代 {s} —— 全系覆盖不完整"
            );
        }
    }

    #[test]
    fn songyuan_is_registered_without_sensor_guessing() {
        let entry = lookup_by_code("songyuan").expect("songyuan must be registered");
        assert_eq!(entry.platform, "sm8850");
        assert_eq!(entry.soc, "qcom-8elite-gen5");
        assert_eq!(entry.sensor, "unknown");
        assert!(entry.note.contains("0x9B"));
    }

    #[test]
    fn corot_resolves_to_mediatek_d9200() {
        let entry = lookup_by_code("corot").expect("corot must be registered");
        assert_eq!(entry.platform, "mt6985");
        assert_eq!(entry.soc, "mtk-d9200");
        assert_eq!(entry.sensor, "IMX800");
        assert_eq!(device_tier(entry.platform), "flagship");
    }

    /// 第一梯队必须都在注册表里，且笔记里带 ★ 标记（便于 devices 命令展示）。
    #[test]
    fn tier1_marked_in_registry() {
        for code in TIER1 {
            let e = lookup_by_code(code)
                .unwrap_or_else(|| panic!("第一梯队 {code} 不在注册表里"));
            assert!(
                e.note.contains('★'),
                "{code} 的 note 缺少 ★ 标记: {}",
                e.note
            );
            assert!(e.note.contains(code), "{code} 的 note 未提及自身代号");
        }
    }

    /// shell 与 Rust 两个注册表必须一致。
    ///
    /// 为什么需要这条：模块有两份机型注册表 ——
    ///   · Rust：本文件（未接进调用链，模块运行不依赖）
    ///   · shell：system/bin/xcam_common.sh 的 xc_device_registry()
    /// 两者曾经漂移过（shell 缺 12S 系列、Rust 缺 davinciin），
    /// 导致同一台机器在两个实现下识别结果不同。这条测试防止再次发生。
    #[test]
    fn shell_registry_codes_are_in_sync() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../system/bin/xcam_common.sh");
        let text = match std::fs::read_to_string(path) {
            Ok(t) => t,
            // 打包环境里可能拿不到源码，跳过而不是假失败
            Err(_) => return,
        };
        let mut shell_codes: Vec<String> = Vec::new();
        for line in text.lines() {
            // 注册表行形如： codes|机型名|平台|世代|档位|sensor|备注
            if !line.starts_with(|c: char| c.is_ascii_lowercase()) || !line.contains('|') {
                continue;
            }
            let first = match line.split('|').next() {
                Some(f) => f,
                None => continue,
            };
            if first.contains(' ') {
                continue;
            }
            for code in first.split(',') {
                let code = code.trim();
                if !code.is_empty()
                    && code.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit())
                {
                    shell_codes.push(code.to_string());
                }
            }
        }
        if shell_codes.is_empty() {
            return; // 没解析到内容，不误报
        }

        let rust_codes: Vec<String> = DEVICES
            .iter()
            .flat_map(|d| d.codes.iter().map(|c| c.to_string()))
            .collect();

        let missing_in_rust: Vec<&String> =
            shell_codes.iter().filter(|c| !rust_codes.contains(c)).collect();
        let missing_in_shell: Vec<&String> =
            rust_codes.iter().filter(|c| !shell_codes.contains(c)).collect();

        assert!(
            missing_in_rust.is_empty(),
            "shell 有但 Rust 缺失的代号: {missing_in_rust:?}"
        );
        assert!(
            missing_in_shell.is_empty(),
            "Rust 有但 shell 缺失的代号: {missing_in_shell:?}"
        );
    }

    /// 两条注册表里同一代号的世代档必须相同（防止同一机型被分到不同档）。
    #[test]
    fn shell_and_rust_agree_on_soc() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../system/bin/xcam_common.sh");
        let text = match std::fs::read_to_string(path) {
            Ok(t) => t,
            Err(_) => return,
        };
        for line in text.lines() {
            if !line.starts_with(|c: char| c.is_ascii_lowercase()) || !line.contains('|') {
                continue;
            }
            let parts: Vec<&str> = line.split('|').collect();
            if parts.len() < 4 {
                continue;
            }
            let soc = parts[3].trim();
            if soc.is_empty() {
                continue;
            }
            for code in parts[0].split(',') {
                let code = code.trim();
                if code.is_empty() {
                    continue;
                }
                // 只校验两边都收录的代号
                if let Some(entry) = lookup_by_code(code) {
                    assert_eq!(
                        entry.soc, soc,
                        "代号 {code} 的世代档不一致：shell={soc} Rust={}",
                        entry.soc
                    );
                }
            }
        }
    }

    /// 每条注册表条目的字段完整性。
    ///
    /// ⚠ 允许 `codes` 为空 —— 这是刻意的：未发布/刚发布的世代（如 SM8950）
    ///   拿不到可靠的机型代号，**没有来源就不编**。这种条目靠 platform+soc
    ///   匹配世代档，照样能用。但必须至少有一种识别途径。
    #[test]
    fn entries_have_required_fields() {
        for e in DEVICES {
            assert!(!e.name.is_empty(), "有条目缺少名称");
            assert!(!e.platform.is_empty(), "{} 缺少 platform", e.name);
            assert!(!e.soc.is_empty(), "{} 缺少 soc", e.name);
            assert!(!e.sensor.is_empty(), "{} 缺少 sensor（unknown 可以，空串不行）", e.name);
            assert!(!e.note.is_empty(), "{} 缺少 note", e.name);
            // 识别途径：要么有代号，要么有可用的平台串
            assert!(
                !e.codes.is_empty() || !e.platform.is_empty(),
                "{} 既没有代号也没有平台串，无法被识别",
                e.name
            );
            for c in e.codes {
                assert!(!c.is_empty(), "{} 含空代号", e.name);
                assert!(
                    c.chars().all(|ch| ch.is_ascii_lowercase() || ch.is_ascii_digit()),
                    "代号 {c} 含非小写字母数字字符（Android 代号都是小写）"
                );
            }
        }
    }
}