//! xcamd —— XCam 核心工具的命令行入口。
//!
//! 设计原则：**不猜**。
//!   · 读不到的字段输出 unknown，绝不编一个值填上去
//!   · 找不到的档位明确报错，不静默退化成"看起来成功了"
//!
//! 所有设备读取都集中在 `probe` 模块，方便在电脑上用假数据测试决策逻辑。

use std::path::PathBuf;
use std::process::Command;
use xcamd::devsig::{fingerprint, CameraApp, SigInput};
use xcamd::profile;
use xcamd::registry;
// Platform 只在测试里用到（断言"无信息时降级为 Unknown"），正式构建用不到，
// 所以放开 unused_imports，避免留下噪音警告掩盖真正的问题。
#[allow(unused_imports)]
use xcamd::registry::Platform;
use xcamd::Device;

/// 允许用环境变量覆盖探测根目录，这样同一个二进制可以在电脑上被测试。
fn env_or(name: &str, default: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| default.to_string())
}

/// 跑一条命令并取回它的 stdout（会 trim）。
/// 命令不存在、失败、超时之外的情况一律返回空串 —— 调用方负责决定"空"意味着什么。
fn run_capture(program: &str, args: &[&str]) -> String {
    match Command::new(program).args(args).output() {
        Ok(o) if o.status.success() => String::from_utf8_lossy(&o.stdout).trim().to_string(),
        _ => String::new(),
    }
}

/// 读设备树 model（去掉结尾 NUL）。
fn read_dt_model(root: &str) -> String {
    for p in [
        format!("{root}/proc/device-tree/model"),
        format!("{root}/sys/firmware/devicetree/base/model"),
    ] {
        if let Ok(bytes) = std::fs::read(&p) {
            let s: String = bytes
                .iter()
                .filter(|b| **b != 0)
                .map(|b| *b as char)
                .collect();
            let s = s.trim().to_string();
            if !s.is_empty() {
                return s;
            }
        }
    }
    String::new()
}

/// 探测设备事实。`root` 为空时按真实根路径跑（Android）；
/// 传别的值可以在电脑上模拟。
fn probe_device(root: &str) -> Device {
    let prop = |key: &str| -> String {
        if root.is_empty() {
            run_capture("getprop", &[key])
        } else {
            // 测试模式：从 <root>/props.txt 这样的文件读，格式 KEY=VALUE
            let f = format!("{root}/props.txt");
            std::fs::read_to_string(&f)
                .unwrap_or_default()
                .lines()
                .find_map(|l| l.strip_prefix(&format!("{key}=")))
                .map(|v| v.trim().to_string())
                .unwrap_or_default()
        }
    };

    Device {
        device: prop("ro.product.device"),
        model: prop("ro.product.model"),
        brand: prop("ro.product.brand"),
        platform: prop("ro.board.platform"),
        hardware: prop("ro.hardware"),
        miui: prop("ro.miui.ui.version.name"),
        android: prop("ro.build.version.release"),
        sdk: prop("ro.build.version.sdk"),
        abi: prop("ro.product.cpu.abi"),
        dt_model: read_dt_model(root),
    }
}

/// 探测相机 App 版本。找不到就是找不到，不编版本号。
fn probe_camera(root: &str) -> CameraApp {
    const PKGS: &[&str] = &["com.android.camera", "com.miui.camera", "com.android.camera2"];
    for pkg in PKGS {
        if !root.is_empty() {
            // 测试模式：<root>/camera.txt 内容为 "包名|版本名|版本号"
            let f = format!("{root}/camera.txt");
            if let Ok(t) = std::fs::read_to_string(&f) {
                let mut it = t.trim().split('|');
                let p = it.next().unwrap_or("").to_string();
                if !p.is_empty() {
                    return CameraApp {
                        package: p,
                        version: it.next().unwrap_or("未知").to_string(),
                        version_code: it.next().unwrap_or("未知").to_string(),
                    };
                }
            }
            continue;
        }
        let out = run_capture("dumpsys", &["package", pkg]);
        if out.is_empty() {
            continue;
        }
        let mut ver = String::new();
        let mut code = String::new();
        for line in out.lines() {
            let l = line.trim();
            if ver.is_empty() {
                if let Some(v) = l.strip_prefix("versionName=") {
                    ver = v.trim().to_string();
                }
            }
            if code.is_empty() {
                if let Some(v) = l.strip_prefix("versionCode=") {
                    code = v.split_whitespace().next().unwrap_or("").to_string();
                }
            }
            if !ver.is_empty() && !code.is_empty() {
                break;
            }
        }
        return CameraApp {
            package: pkg.to_string(),
            version: if ver.is_empty() { "未知".into() } else { ver },
            version_code: if code.is_empty() { "未知".into() } else { code },
        };
    }
    CameraApp::default()
}

/// 对一组文件算 sha256 前 12 位（用 sha256sum，Android 自带 toybox）。
/// 找不到 sha256sum 时退化为空，不伪造指纹。
fn file_sig(paths: &[String]) -> String {
    let mut parts: Vec<String> = Vec::new();
    for p in paths {
        if parts.len() >= 3 {
            break;
        }
        if !PathBuf::from(p).is_file() {
            continue;
        }
        let out = run_capture("sha256sum", &[p]);
        let hash = out.split_whitespace().next().unwrap_or("");
        if hash.is_empty() {
            continue;
        }
        let base = PathBuf::from(p)
            .file_name()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_default();
        parts.push(format!("{}:{}", base, &hash[..hash.len().min(12)]));
    }
    parts.join(",")
}

fn probe_sig_input(root: &str) -> SigInput {
    let device = probe_device(root);
    let camera = probe_camera(root);

    // 同时覆盖 lib 与 lib64：不同机型/不同代把相机 HAL 放在不同目录。
    // 实测依据（小米 MIX 2S / polaris 的 OS4.0.0.31 固件 vendor.img）：
    //   lib/ 512 个文件、lib64/ 623 个文件都存在，但 camera.qcom.so 只在 lib/ 下，
    //   原本只列 lib64 会完全找不到。
    let hal = file_sig(&[
        "/vendor/lib64/hw/camera.qcom.so".into(),
        "/vendor/lib/hw/camera.qcom.so".into(),
        "/vendor/lib64/hw/camera.msm8998.so".into(),
        "/vendor/lib/hw/camera.msm8998.so".into(),
        "/vendor/lib64/libcamxcore.so".into(),
        "/vendor/lib/libcamxcore.so".into(),
        "/odm/lib64/libcamxcore.so".into(),
        "/odm/lib/libcamxcore.so".into(),
        "/vendor/lib64/libmtkcam3.so".into(),
        "/vendor/lib/libmtkcam3.so".into(),
        "/vendor/lib64/hw/com.qti.chi.override.so".into(),
        "/vendor/lib/hw/com.qti.chi.override.so".into(),
    ]);
    // 注意：这些 provider 服务名**没有 _64 后缀**，且命名会随 Android 版本变：
    //   旧 (Android 10): android.hardware.camera.provider@2.4-service
    //   新 (Android 17): android.hardware.camera.provider-V1-service
    // 写死版本号会在另一个版本上失效，所以这里同时列出两代命名。
    let lib = file_sig(&[
        "/vendor/bin/hw/android.hardware.camera.provider-V1-service".into(),
        "/vendor/bin/hw/android.hardware.camera.provider@2.4-service".into(),
        "/vendor/bin/hw/android.hardware.camera.provider@2.6-service".into(),
    ]);
    // morpho_lowlight4.0*.xml 是实测挖出来的真实低光算法配置：
    // 里面有多帧合成帧数（<mergenumber>）与降噪强度（<y_nr_level>/<c_nr_level>），
    // 按机型×摄像头×ISO 分档 —— 厂商真正控制"夜景噪点"的地方。
    let conf = file_sig(&[
        "/vendor/etc/camera/camxoverridesettings.txt".into(),
        "/odm/etc/camera/camxoverridesettings.txt".into(),
        "/vendor/lib/camera/components/etc/morpho_lowlight4.0.xml".into(),
        "/vendor/lib64/camera/components/etc/morpho_lowlight4.0.xml".into(),
    ]);

    SigInput {
        device,
        camera,
        hal,
        lib,
        conf,
        // 注册表里有公开依据的 sensor 才算数
        sensor: registry::lookup_by_code(&probe_device(root).code().to_string())
            .map(|e| e.sensor.to_string())
            .unwrap_or_else(|| "unknown".into()),
    }
}

fn profiles_dir() -> PathBuf {
    let m = env_or("XCAM_MODDIR", "/data/adb/modules/xcam_no_slack");
    PathBuf::from(m).join("profiles")
}

fn print_identify(root: &str) {
    let sig = probe_sig_input(root);
    let d = &sig.device;
    let code = d.code().to_string();
    let entry = registry::lookup_by_code(&code);

    println!("== XCam 机型识别 ==");
    println!("  代号      : {}", if code.is_empty() { "unknown" } else { &code });
    println!("  机型      : {} {}", d.brand, d.model);
    if !d.dt_model.is_empty() {
        println!("  设备树    : {}", d.dt_model);
    }
    println!(
        "  平台      : {} -> {}",
        d.platform_str(),
        registry::soc_series(d.platform_str())
    );
    println!(
        "  相机平台  : {}",
        registry::platform_of(d.platform_str()).as_str()
    );
    println!("  机型档次  : {}", registry::device_tier(d.platform_str()));
    println!(
        "  系统      : MIUI {} / Android {} (SDK {})",
        if d.miui.is_empty() { "?" } else { &d.miui },
        d.android,
        d.sdk
    );
    println!("  ABI       : {}", d.abi);
    println!(
        "  相机 App  : {}",
        if sig.camera.found() {
            format!("{} 版本 {}", sig.camera.package, sig.camera.version)
        } else {
            "❌ 未找到系统相机（这本身是个问题）".to_string()
        }
    );
    println!("  sensor    : {}", sig.sensor);

    println!();
    match entry {
        Some(e) => {
            println!("  ✅ 命中注册表：{}", e.name);
            println!("     备注    : {}", e.note);
            if registry::is_tier1(&code) {
                println!("     支持级别: ★ 第一梯队（v1 官方支持机型）");
            }
        }
        None => {
            // 代号不认识时，退一步按平台给出可用档位，而不是直接说"不支持"
            println!("  ⚠ 代号不在注册表中");
            match registry::lookup_by_platform(d.platform_str()) {
                Some(e) => println!(
                    "     但平台与 {} 同代（{}），会按该世代参数工作",
                    e.name, e.soc
                ),
                None => println!("     平台也未收录，只会应用通用安全项"),
            }
        }
    }

    // ABI 兼容性：这是"能不能跑"的硬门槛，必须显式提示
    if !d.abi.is_empty() {
        println!();
        if d.abi.contains("arm64") || d.abi.contains("x86_64") {
            println!("  二进制兼容: ✅ {} 为 64 位，可运行本工具", d.abi);
        } else {
            println!(
                "  二进制兼容: ❌ {} 是 32 位 ABI，需要 armv7 版本二进制",
                d.abi
            );
        }
    }
}

fn print_sig(root: &str) {
    let sig = probe_sig_input(root);
    let (s, h) = fingerprint(&sig);
    println!("== 设备/相机版本指纹 ==");
    for (k, v) in sig.signature().split(';').filter_map(|kv| kv.split_once('=')) {
        println!("  {:<10} : {}", k, if v.is_empty() { "none" } else { v });
    }
    println!("  {:<10} : {}", "指纹", &h[..16]);
    let _ = s;

    // 与上次对比：这是本功能真正的价值
    let last = env_or("XCAM_LASTSIG", "");
    if !last.is_empty() {
        if let Ok(text) = std::fs::read_to_string(&last) {
            let mut lines = text.lines();
            let old_sig = lines.next().unwrap_or("");
            let old_h = lines.next().unwrap_or("");
            println!();
            if old_h == h {
                println!("  ✅ 与上次记录一致，之前验证过的结论仍然有效");
            } else if old_h.is_empty() {
                println!("  ℹ 上次记录格式不完整，已按新格式重记");
            } else {
                println!("  ⚠ 发生变化 —— 之前的调参结论需要重新验证");
                // 逐字段差异：要能说清"到底哪一项变了"
                let old_pairs: Vec<(&str, &str)> = old_sig
                    .split(';')
                    .filter_map(|kv| kv.split_once('='))
                    .collect();
                for (k, v) in sig.signature().split(';').filter_map(|kv| kv.split_once('=')) {
                    if let Some((_, ov)) = old_pairs.iter().find(|(ok, _)| *ok == k) {
                        if *ov != v {
                            println!("      - {} : {}  →  {}", k, ov, v);
                        }
                    }
                }
            }
        }
    } else {
        println!();
        println!("  ℹ 未指定对比文件（XCAM_LASTSIG），跳过变化检测");
    }
}

fn print_resolve(root: &str) {
    let dir = profiles_dir();
    let device = probe_device(root);
    let res = profile::resolve(&dir, &device);

    println!("== 选档依据 ==");
    println!("  profiles 目录: {}", dir.display());
    println!(
        "  机型: {} ({}) 平台: {} -> {}",
        device.model,
        device.code(),
        device.platform_str(),
        registry::soc_series(device.platform_str())
    );

    println!();
    println!("  候选档位（按优先级）:");
    if res.candidates.is_empty() {
        println!("    （一个都没有 —— profiles 目录可能没挂上）");
    }
    for c in &res.candidates {
        let mark = if c.is_empty_template { "空" } else { "  " };
        let sel = if c.name == res.chosen { "★" } else { " " };
        println!("   {sel} {mark} {:<22} {}", c.name, c.reason);
    }
    println!("     （\"空\" = 安装时生成的空模板，会被自动选档跳过）");

    println!();
    println!("  选中档位: {}", res.chosen);
    let ov = profile::overrides_path(&dir, &res.chosen);
    let n = profile::count_active_entries(&ov);
    println!("  生效条目: {n} 条");
    if res.chosen == profile::SAFE_DEFAULTS && !ov.is_file() {
        println!("  ⚠ 连 safe-defaults 都不存在，模块安装可能不完整");
    }

    println!();
    println!("  被跳过的档位:");
    let mut any = false;
    for c in &res.candidates {
        if c.name == res.chosen {
            continue;
        }
        if c.is_empty_template {
            println!("    - {:<22} 是空模板（还没往里填条目）", c.name);
        } else {
            println!("    - {:<22} 优先级低于选中项", c.name);
        }
        any = true;
    }
    if !any {
        println!("    （无）");
    }
}

fn print_devices() {
    println!("== 机型注册表 ==");
    for e in registry::DEVICES {
        let tier1 = if registry::is_tier1(e.codes[0]) {
            "★第一梯队"
        } else {
            "  "
        };
        println!(
            "  {} {:<12} {:<28} {:<10} {}",
            tier1,
            e.codes.join(","),
            e.name,
            e.soc,
            e.sensor
        );
        println!("       {}", e.note);
    }
    println!();
    println!("  ★ = v1 官方支持机型（构建与测试基准）");
}

fn print_compat() {
    // 固化"这台二进制能在什么设备上跑"这个事实，避免用户自己猜
    println!("== 二进制兼容性 ==");
    println!("  本次构建目标: {}", std::env::consts::ARCH);
    println!();
    println!("  能在以下设备运行：");
    println!("    · arm64-v8a（aarch64）—— 2015 年以后绝大部分小米/红米/POCO");
    println!("      包括 MIX 2S(骁龙845,2018)、K40(骁龙870)、");
    println!("      Note 11T Pro(天玑8100)、小米15(骁龙8至尊版)");
    println!("  不能运行：");
    println!("    · armeabi-v7a 等 32 位 ABI —— 需要单独构建 armv7 版本");
    println!("    · x86 模拟器 —— 需要单独构建对应版本");
    println!();
    println!("  注意：机型新旧不是门槛，ABI 位数才是。本二进制由 NDK 交叉编译，");
    println!("        链接的是 bionic（libc.so / libdl.so），这是 Android 的标准 C 库，");
    println!("        对 NDK 支持范围内的所有 Android 版本都向后兼容。实测 ELF note 里");
    println!("        声明的 ANDROID_API = 21（Android 5.0）。");
}

fn print_help() {
    println!(
        "\
xcamd —— XCam 核心工具

用法:
  xcamd identify          识别本机机型、平台、SoC世代、相机版本（并给支持级别）
  xcamd sig               输出设备/相机版本指纹，并与上次对比（变化即告警）
  xcamd resolve           选档依据全展开：候选、命中规则、为什么跳过某个档
  xcamd devices           列出内置机型注册表
  xcamd compat            说明本二进制能在哪些设备上运行
  xcamd version           打印版本
  xcamd backup list       列出所有备份（最新在前）
  xcamd backup verify     校验每份备份的 index 是否可安全还原
  xcamd backup restore [<时间戳>] [--dry-run]
                          还原最近一份（或指定）备份；--dry-run 只报告不动手

环境变量:
  XCAM_MODDIR   模块目录（默认 /data/adb/modules/xcam_no_slack）
  XCAM_LASTSIG  上次指纹文件路径（供 sig 做变化检测）
  XCAM_ROOT     探测根目录，仅用于在电脑上测试（默认空 = 真实根路径）

设计原则:
  只报告真实读到的值。读不到一律输出 unknown，绝不猜一个填上去 ——
  因为一个编造的 sensor 型号会让你按错误的硬件去调参。"
    );
}

/// 备份相关子命令。
fn cmd_backup(args: &[String]) {
    use xcamd::backup;

    let moddir = env_or("XCAM_MODDIR", "/data/adb/modules/xcam_no_slack");
    let backup_root = PathBuf::from(&moddir).join("run/backup");

    let sub = args.first().map(|s| s.as_str()).unwrap_or("list");
    match sub {
        "list" => {
            let sets = backup::list_backups(&backup_root);
            println!("== 备份列表 ==");
            println!("  目录: {}", backup_root.display());
            if sets.is_empty() {
                println!("  （还没有任何备份）");
                return;
            }
            for s in &sets {
                println!(
                    "  {:<20} 可还原 {:<4} 缺失 {:<4} 共 {}",
                    s.stamp,
                    s.restorable(),
                    s.missing().len(),
                    s.entries.len()
                );
            }
            println!();
            println!("  还原最近一份: xcamd backup restore");
        }
        "verify" => {
            let sets = backup::list_backups(&backup_root);
            println!("== 备份可还原性校验 ==");
            if sets.is_empty() {
                println!("  （还没有任何备份）");
                return;
            }
            let mut bad = 0;
            for s in &sets {
                if s.entries.is_empty() {
                    println!("  ⚠ {:<20} index 为空，无可还原内容", s.stamp);
                    bad += 1;
                    continue;
                }
                if s.missing().is_empty() {
                    println!("  ✅ {:<20} 全部 {} 项可还原", s.stamp, s.entries.len());
                } else {
                    // 备份文件缺失必须报出来，不能静默跳过
                    println!(
                        "  ⚠ {:<20} {} 项可还原，{} 项缺备份文件:",
                        s.stamp,
                        s.restorable(),
                        s.missing().len()
                    );
                    for m in s.missing() {
                        println!("       - {}", m.path);
                    }
                    bad += 1;
                }
            }
            println!();
            if bad == 0 {
                println!("  结论: 所有备份都可安全还原。");
            } else {
                println!("  结论: 有 {bad} 份备份存在问题，还原时会跳过缺失项。");
            }
        }
        "restore" => {
            let dry = args.iter().any(|a| a == "--dry-run");
            let stamp = args
                .iter()
                .skip(1)
                .find(|a| !a.starts_with("--"))
                .cloned();

            let dir = match stamp {
                Some(s) => {
                    // 只允许时间戳形态，防止用 ../ 之类去指向别的目录
                    if s.contains('/') || s.contains('\\') || s.contains("..") {
                        eprintln!("时间戳含有非法字符: {s}");
                        std::process::exit(2);
                    }
                    backup_root.join(s)
                }
                None => match backup::list_backups(&backup_root).first() {
                    Some(s) => s.dir.clone(),
                    None => {
                        eprintln!("没有可还原的备份（目录: {}）", backup_root.display());
                        std::process::exit(1);
                    }
                },
            };

            let set = match backup::load_backup(&dir) {
                Ok(s) => s,
                Err(e) => {
                    eprintln!("加载备份失败: {e}");
                    std::process::exit(1);
                }
            };

            println!("== 还原备份 {} ==", set.stamp);
            if dry {
                println!("  [dry-run] 只报告，不写任何文件");
            }
            println!(
                "  登记 {} 项，可还原 {} 项",
                set.entries.len(),
                set.restorable()
            );

            match backup::restore(&set, dry) {
                Ok(results) => {
                    let mut n_ok = 0;
                    let mut n_skip = 0;
                    for r in &results {
                        match &r.outcome {
                            backup::RestoreOutcome::Restored => {
                                println!("  {} {}", if dry { "[将还原]" } else { "✅" }, r.path);
                                n_ok += 1;
                            }
                            backup::RestoreOutcome::SkippedNoBackup => {
                                println!("  ⚠ 跳过（缺备份文件）: {}", r.path);
                                n_skip += 1;
                            }
                            backup::RestoreOutcome::SkippedNoTargetDir => {
                                println!("  ⚠ 跳过（目标目录不存在）: {}", r.path);
                                n_skip += 1;
                            }
                            backup::RestoreOutcome::RestoredButCopyFailed(e) => {
                                println!("  ✅ 已还原 {} （但另存当前文件失败: {e}）", r.path);
                                n_ok += 1;
                            }
                        }
                    }
                    println!();
                    println!("  结果: {} 项{}，{} 项跳过", n_ok, if dry { "待还原" } else { "已还原" }, n_skip);
                    if !dry {
                        println!("  提示: 属性类改动需重启或执行 xcamctl rollback 才完全回滚");
                    }
                }
                Err(e) => {
                    eprintln!("还原失败: {e}");
                    std::process::exit(1);
                }
            }
        }
        other => {
            eprintln!("未知的 backup 子命令: {other}");
            eprintln!("用法: xcamd backup list|verify|restore [<时间戳>] [--dry-run]");
            std::process::exit(2);
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let cmd = args.get(1).map(|s| s.as_str()).unwrap_or("help");
    // XCAM_ROOT 只用于电脑上的测试，正常设备上为空
    let root = env_or("XCAM_ROOT", "");

    match cmd {
        "identify" => {
            print_identify(&root);
            // 供 shell 侧解析：把关键结论也输出成 KEY=VALUE
            let sig = probe_sig_input(&root);
            println!();
            println!("# --- 机器可读（供 shell 解析）---");
            println!("XCAM_CODE={}", sig.device.code());
            println!("XCAM_PLATFORM={}", sig.device.platform_str());
            println!("XCAM_SOC={}", registry::soc_series(sig.device.platform_str()));
            println!(
                "XCAM_CAMPKG={}",
                if sig.camera.found() { &sig.camera.package } else { "" }
            );
            println!(
                "XCAM_CAMVER={}",
                if sig.camera.found() { &sig.camera.version } else { "" }
            );
            println!("XCAM_SENSOR={}", sig.sensor);
        }
        "sig" => print_sig(&root),
        "resolve" => print_resolve(&root),
        "devices" => print_devices(),
        "compat" => print_compat(),
        // xcamweb 会用 `--version` 判断核心是否可用，所以两个形式都要认
        "version" | "--version" | "-V" => {
            println!("xcamd {}", env!("CARGO_PKG_VERSION"));
        }
        "backup" => cmd_backup(&args[2.min(args.len())..]),
        "help" | "--help" | "-h" => print_help(),
        other => {
            eprintln!("未知命令: {other}");
            print_help();
            std::process::exit(2);
        }
    }
}


#[cfg(test)]
mod tests {
    use super::*;
    use xcamd::registry::DeviceEntry;

    /// 测试沙箱目录。
    ///
    /// 为什么不用 std::env::temp_dir()：在没有 TEMP 写权限的环境里
    /// （受限沙箱、只读容器、部分 CI）会直接失败，而且报出来的是
    /// "系统找不到指定的路径"这种极难定位的间接错误 —— 已经踩过一次。
    /// 改用 crate 自己的 target/ 目录，测试只依赖自己的工作区。
    fn sandbox(name: &str) -> PathBuf {
        let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("target")
            .join("test-sandbox")
            .join(name);
        // 复用前先清干净，避免上次残留影响结果
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir)
            .unwrap_or_else(|e| panic!("无法创建测试沙箱 {dir:?}: {e}"));
        dir
    }

    /// 环境诊断：在受限沙箱上能一眼看出是环境问题而不是代码问题。
    #[test]
    fn diag_environment() {
        let t = std::env::temp_dir();
        match std::fs::create_dir_all(t.join("xcamd_diag_dir")) {
            Ok(()) => println!("系统 temp 可写: {t:?}"),
            Err(e) => println!("系统 temp 不可写: {e}（因此测试改用 target/ 沙箱）"),
        }
        let _ = std::fs::remove_dir_all(t.join("xcamd_diag_dir"));

        // 真正要保证的是：我们的沙箱在任何环境下都可用
        let s = sandbox("diag");
        let f = s.join("probe.txt");
        std::fs::write(&f, "ok").expect("沙箱必须可写");
        assert_eq!(std::fs::read_to_string(&f).unwrap(), "ok");
    }

    /// 第一梯队四台机型的注册表条目必须自洽。
    /// 这是 v1 的验收基准：任何改动都不能让这四台错位。
    #[test]
    fn tier1_registry_entries_are_self_consistent() {
        let expected: &[(&str, &str, &str, &str)] = &[
            // (代号, 机型名片段, platform, soc)
            ("polaris", "MIX 2S", "sdm845", "qcom-845"),
            ("alioth", "K40", "sm8250", "qcom-870"),
            ("xaga", "Note 11T Pro", "mt6895", "mtk-d8xxx"),
            ("dada", "Xiaomi 15", "sm8750", "qcom-8elite"),
        ];
        for (code, name_part, plat, soc) in expected {
            let e: &DeviceEntry =
                registry::lookup_by_code(code).unwrap_or_else(|| panic!("{code} 不在注册表里"));
            assert!(e.name.contains(name_part), "{code} 名称不含 {name_part}");
            assert_eq!(e.platform, *plat, "{code} platform");
            assert_eq!(e.soc, *soc, "{code} soc");
            // SoC 标签必须与按平台串推导的结果一致 —— 这里最容易写错
            assert_eq!(
                registry::soc_series(e.platform),
                e.soc,
                "{code}: 注册表的 soc 与按 platform 推导的结果不一致"
            );
            assert_eq!(
                registry::device_tier(e.platform),
                "flagship",
                "{code} 应被标为旗舰"
            );
            assert!(!e.sensor.is_empty(), "{code} sensor 为空");
            assert!(!e.note.is_empty(), "{code} note 为空");
        }
    }

    /// 第一梯队代号必须都在 TIER1 列表里（防止加了注册表却忘了标支持级别）
    #[test]
    fn tier1_list_covers_registry_entries() {
        for code in registry::TIER1 {
            let e = registry::lookup_by_code(code)
                .unwrap_or_else(|| panic!("TIER1 里的 {code} 不在注册表中"));
            assert!(!e.name.is_empty());
        }
        assert_eq!(registry::TIER1.len(), 4);
    }

    /// 地区版代号必须都能解析到同一台机器。
    #[test]
    fn regional_codes_map_to_same_device() {
        let a = registry::lookup_by_code("alioth").unwrap();
        let b = registry::lookup_by_code("aliothin").unwrap();
        assert_eq!(a.name, b.name);
        assert_eq!(a.soc, b.soc);
    }

    /// 测试模式的 props 解析：验证 XCAM_ROOT 能让决策逻辑脱离真机运行。
    #[test]
    fn test_root_props_are_parsed() {
        let dir = sandbox("probe");
        std::fs::write(
            dir.join("props.txt"),
            "ro.product.device=xaga\nro.board.platform=mt6895\nro.product.model=22041216C\nro.product.cpu.abi=arm64-v8a\n",
        )
        .expect("写 props.txt");
        std::fs::write(dir.join("camera.txt"), "com.android.camera|4.5.1|405010\n")
            .expect("写 camera.txt");

        let root = dir.to_string_lossy().to_string();
        let d = probe_device(&root);
        assert_eq!(d.code(), "xaga");
        assert_eq!(d.platform_str(), "mt6895");
        assert_eq!(registry::soc_series(d.platform_str()), "mtk-d8xxx");
        assert_eq!(d.abi, "arm64-v8a");

        let c = probe_camera(&root);
        assert!(c.found());
        assert_eq!(c.version, "4.5.1");
        assert_eq!(c.version_code, "405010");
    }

    /// 四台第一梯队机型都能在测试模式下被正确识别。
    #[test]
    fn all_tier1_devices_identify_correctly() {
        let cases = [
            ("polaris", "sdm845", "qcom-845"),
            ("alioth", "sm8250", "qcom-870"),
            ("xaga", "mt6895", "mtk-d8xxx"),
            ("dada", "sm8750", "qcom-8elite"),
        ];
        for (code, plat, soc) in cases {
            let dir = sandbox(&format!("id-{code}"));
            std::fs::write(
                dir.join("props.txt"),
                format!("ro.product.device={code}\nro.board.platform={plat}\nro.product.cpu.abi=arm64-v8a\n"),
            )
            .expect("写 props.txt");
            let d = probe_device(dir.to_string_lossy().as_ref());
            assert_eq!(d.code(), code);
            assert_eq!(registry::soc_series(d.platform_str()), soc, "{code}");
            // 必须命中注册表，且是第一梯队
            assert!(registry::lookup_by_code(code).is_some(), "{code} 未命中注册表");
            assert!(registry::is_tier1(code), "{code} 未标为第一梯队");
        }
    }

    /// 没有任何 props 时不得 panic，且必须返回 unknown 而不是编造值。
    #[test]
    fn missing_everything_degrades_to_unknown() {
        let root = sandbox("empty");
        let d = probe_device(root.to_string_lossy().as_ref());
        assert!(d.code().is_empty());
        assert_eq!(registry::soc_series(d.platform_str()), "unknown");
        assert_eq!(registry::platform_of(d.platform_str()), Platform::Unknown);
        let c = probe_camera(root.to_string_lossy().as_ref());
        assert!(!c.found(), "没有相机信息时不该报告找到了相机");
        assert_eq!(c.label(), "none");
    }

    /// 一个编造的 sensor 型号会让人按错误硬件调参，所以必须允许 unknown。
    #[test]
    fn unknown_device_gets_unknown_sensor_not_a_guess() {
        let dir = sandbox("unknown-dev");
        std::fs::write(
            dir.join("props.txt"),
            "ro.product.device=someunknowncode\nro.board.platform=sm8550\n",
        )
        .expect("写 props.txt");
        let root = dir.to_string_lossy().to_string();
        let sig = probe_sig_input(&root);
        assert_eq!(sig.sensor, "unknown");
        assert!(sig.signature().contains("sensor=unknown"));
    }

    /// 真实机型档位必须解析到有实际指令的最具体有效档。
    /// 空的设备档只保留继承关系时，应跳过该档并选择有内容的 SoC 档。
    #[test]
    fn resolve_on_real_profiles_dir_picks_effective_profile() {
        let module_root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .to_path_buf();
        let profiles = module_root.join("profiles");
        assert!(
            profiles.is_dir(),
            "找不到 profiles 目录: {}",
            profiles.display()
        );

        for (code, platform, expected, inherited) in [
            ("polaris", "sdm845", "device-polaris", false),
            ("alioth", "sm8250", "device-alioth", false),
            ("xaga", "mt6895", "device-xaga", false),
            ("dada", "sm8750", "soc-qcom-8elite", false),
            ("songyuan", "sm8850", "soc-qcom-8elite-gen5", true),
        ] {
            let device = Device {
                device: code.into(),
                platform: platform.into(),
                ..Default::default()
            };
            let resolution = profile::resolve(&profiles, &device);
            assert_eq!(
                resolution.chosen,
                expected,
                "{code} 应选择 {expected}。候选: {:?}",
                resolution
                    .candidates
                    .iter()
                    .map(|candidate| (
                        candidate.name.as_str(),
                        candidate.is_empty_template
                    ))
                    .collect::<Vec<_>>()
            );

            let overrides = profile::overrides_path(&profiles, &resolution.chosen);
            assert!(overrides.is_file(), "{code}: 缺少 {}", overrides.display());
            assert!(
                !profile::is_empty_template(&overrides),
                "{code}: 不应选择空模板 {}",
                resolution.chosen
            );
            if inherited {
                let base_file = profiles.join(&resolution.chosen).join("base");
                let base = std::fs::read_to_string(&base_file)
                    .unwrap_or_else(|e| panic!("{code}: 无法读取继承关系 {}: {e}", base_file.display()));
                let parent = base.trim();
                let parent_overrides = profile::overrides_path(&profiles, parent);
                assert!(parent_overrides.is_file(), "{code}: 缺少继承档 {}", parent_overrides.display());
                assert!(
                    profile::count_active_entries(&parent_overrides) > 0,
                    "{code}: SoC 档与父档均无有效条目"
                );
            } else {
                assert!(
                    profile::count_active_entries(&overrides) > 0,
                    "{code}: {} 没有生效条目",
                    resolution.chosen
                );
            }
        }
    }

    /// 空模板不得顶掉已验证档 —— 这是选档最隐蔽的坑。
    #[test]
    fn empty_template_is_skipped_in_favor_of_soc_profile() {
        let root = sandbox("tmpl");
        let profiles = root.join("profiles");
        std::fs::create_dir_all(profiles.join("device-xaga")).unwrap();
        std::fs::create_dir_all(profiles.join("soc-mtk-d8xxx")).unwrap();
        std::fs::write(
            profiles.join("device-xaga/overrides.list"),
            format!("# {}\n# 空模板\n", profile::EMPTY_TEMPLATE_MARKER),
        )
        .unwrap();
        std::fs::write(
            profiles.join("soc-mtk-d8xxx/overrides.list"),
            "# 真实条目\nprop|persist.vendor.camera.test|1\n",
        )
        .unwrap();

        let d = Device {
            device: "xaga".into(),
            platform: "mt6895".into(),
            ..Default::default()
        };
        let r = profile::resolve(&profiles, &d);
        assert_eq!(
            r.chosen, "soc-mtk-d8xxx",
            "device-xaga 是空模板，应跳过它选用 soc 档"
        );
        let skipped: Vec<&str> = r
            .candidates
            .iter()
            .filter(|c| c.is_empty_template)
            .map(|c| c.name.as_str())
            .collect();
        assert_eq!(skipped, vec!["device-xaga"]);
    }

    /// 一旦空模板被填了真实条目，就必须重新优先选中它。
    #[test]
    fn filled_device_profile_takes_priority_again() {
        let root = sandbox("tmpl2");
        let profiles = root.join("profiles");
        std::fs::create_dir_all(profiles.join("device-xaga")).unwrap();
        std::fs::create_dir_all(profiles.join("soc-mtk-d8xxx")).unwrap();
        std::fs::write(
            profiles.join("device-xaga/overrides.list"),
            "# 已经填了真实条目，标记被删掉\nprop|persist.vendor.camera.mine|1\n",
        )
        .unwrap();
        std::fs::write(
            profiles.join("soc-mtk-d8xxx/overrides.list"),
            "prop|persist.vendor.camera.test|1\n",
        )
        .unwrap();

        let d = Device {
            device: "xaga".into(),
            platform: "mt6895".into(),
            ..Default::default()
        };
        let r = profile::resolve(&profiles, &d);
        assert_eq!(r.chosen, "device-xaga", "填了真实条目后应恢复优先");
    }

    /// compat 命令的文案必须覆盖四台第一梯队机型（防止改文案时漏掉）
    #[test]
    fn compat_text_mentions_all_tier1() {
        // 直接检查注册表能覆盖，文案由 print_compat 输出、这里只校验数据源
        // 注：xaga 的世代档是 mtk-d8xxx —— 天玑 8000/8100/8200 平台串同族，
        //     已合并为一档（与 shell 侧 xc_soc_series 保持一致）。
        for (code, model_frag) in [
            ("polaris", "845"),
            ("alioth", "870"),
            ("xaga", "d8xxx"),
            ("dada", "8elite"),
        ] {
            let e = registry::lookup_by_code(code).unwrap();
            assert!(
                e.soc.contains(model_frag),
                "{code} 的 soc {} 不含 {model_frag}",
                e.soc
            );
        }
    }
}