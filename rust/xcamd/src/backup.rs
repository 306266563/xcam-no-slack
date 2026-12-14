//! 备份与回滚 —— 安全文件操作。
//!
//! 这是整个模块里**最危险的代码**：它会在 root 权限下往系统分区写文件。
//! 一旦路径校验有漏洞（典型是路径穿越 `../../`），一次 restore 就能把
//! 任意位置的文件覆盖掉。所以这里的原则是：
//!
//!   1. **白名单式校验**：只接受绝对路径、不含 `..`、不含 NUL、不是盘符路径。
//!      宁可拒绝一个合法路径（用户会看到报错），也不要放行一个可疑路径。
//!   2. **只还原 index 里登记过的文件**。不扫描目录树去"猜要还原什么" ——
//!      目录里可能混进任何东西。
//!   3. **先备份、后覆盖**：还原前把当前文件另存，保证 restore 本身可撤销。
//!   4. **dry-run 优先**：默认支持只报告不动手，让用户先看清楚要改什么。
//!
//! 目录结构（与 shell 侧一致，两边可互相读写）：
//!   run/backup/<stamp>/root/<原始绝对路径>      镜像树
//!   run/backup/<stamp>/index.txt               待还原清单
//!   run/backup/<stamp>/manifest.txt            元数据（来源备份目录路径）

use std::collections::BTreeSet;
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::path::{Path, PathBuf};

/// 镜像树的目录名。备份的真实内容在 `<stamp>/root/` 下。
pub const MIRROR_DIR: &str = "root";
pub const INDEX_NAME: &str = "index.txt";
pub const MANIFEST_NAME: &str = "manifest.txt";

/// 一条已登记的备份。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Entry {
    /// 原始绝对路径（要还原到哪里）
    pub path: String,
    /// 备份文件是否真的存在
    pub present: bool,
}

/// 一次备份的完整信息。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BackupSet {
    /// 备份目录（`run/backup/<stamp>`）
    pub dir: PathBuf,
    /// 时间戳目录名
    pub stamp: String,
    /// 登记的条目
    pub entries: Vec<Entry>,
}

impl BackupSet {
    /// 能真正还原的条目数（备份文件存在的）
    pub fn restorable(&self) -> usize {
        self.entries.iter().filter(|e| e.present).count()
    }

    /// 登记了但备份文件缺失的条目（必须报出来，不能静默跳过）
    pub fn missing(&self) -> Vec<&Entry> {
        self.entries.iter().filter(|e| !e.present).collect()
    }

    pub fn mirror_root(&self) -> PathBuf {
        self.dir.join(MIRROR_DIR)
    }

    /// 某条目的备份文件路径
    pub fn backup_path_of(&self, entry: &Entry) -> PathBuf {
        mirror_path(&self.mirror_root(), &entry.path)
    }
}

/// 把原始绝对路径映射到镜像树内的路径。
///
/// `/vendor/etc/camera/x.txt` -> `<mirror>/vendor/etc/camera/x.txt`
/// 保留前导分隔符以维持层次，并丢弃 `..`（调用方应已校验，这里再做一层防御）。
pub fn mirror_path(mirror_root: &Path, original: &str) -> PathBuf {
    let mut out = mirror_root.to_path_buf();
    for part in original.split(['/', '\\']) {
        if part.is_empty() || part == "." || part == ".." {
            continue;
        }
        out.push(part);
    }
    out
}

/// 路径安全校验。
///
/// 只接受真实的 Android 绝对路径形态（`/vendor/...`、`/odm/...` 等）。
///
/// ⚠ 刻意**不用 `std::path::Path::components()`** 做校验：
///   那个函数的行为随平台而变 —— 在 Windows 上 `/vendor/x` 会被解析成
///   "盘符相对路径"，于是合法的 Android 路径被误判为非法（避免不同平台解析器产生不同结果）。
///   这里按 `/` 手工切分，行为在任何平台上都一致。
///
/// 拒绝清单（宁可误拒，也不放过可疑路径）：
///   相对路径、`..`/`.` 组件、NUL、`\`、`//` 开头（UNC）、盘符形态 `/C:`、
///   首尾空白、换行、超过 4096 字节。
pub fn is_safe_restore_path(p: &str) -> bool {
    if p.is_empty() || p.len() > 4096 {
        return false;
    }
    if p.contains('\0') || p.contains('\n') || p.contains('\r') {
        return false;
    }
    if p.trim() != p {
        return false;
    }
    // 必须是 Unix 绝对路径
    if !p.starts_with('/') {
        return false;
    }
    // `//` 开头是 UNC 形态，Android 上不存在
    if p.starts_with("//") {
        return false;
    }
    // 反斜杠一律可疑：Android 路径不用它，出现了通常是有人想构造穿越
    if p.contains('\\') {
        return false;
    }
    // 盘符形态：/C:/...
    let bytes = p.as_bytes();
    if bytes.len() >= 3 && bytes[2] == b':' && bytes[1].is_ascii_alphabetic() {
        return false;
    }
    // 组件级检查：任何 `..` 或 `.` 都拒绝（挡住 a/../../b 这种）
    for comp in p.split('/') {
        if comp == ".." || comp == "." {
            return false;
        }
    }
    true
}

/// 解析 index.txt 内容。
///
/// 同时兼容两种格式：
///   v2（带显式清单，推荐）：`VERSION=2` 开头，随后每行 `<sha256>  <path>`
///   v1（旧格式）：每行一个绝对路径
/// 返回 (条目列表, 遇到的非法行)。
pub fn parse_index(text: &str) -> (Vec<Entry>, Vec<String>) {
    let mut entries: Vec<Entry> = Vec::new();
    let mut unsafe_lines: Vec<String> = Vec::new();
    let mut seen: BTreeSet<String> = BTreeSet::new();

    let mut lines = text.lines().peekable();
    let mut is_v2 = false;
    if let Some(first) = lines.peek() {
        if first.trim() == "VERSION=2" {
            is_v2 = true;
            lines.next();
        }
    }

    for line in lines {
        let t = line.trim();
        if t.is_empty() || t.starts_with('#') {
            continue;
        }
        let path = if is_v2 {
            // `<hash>  <path>`：取第二个空白分隔段之后的所有内容（路径可能含空格）
            match t.split_once(char::is_whitespace) {
                Some((_hash, rest)) => rest.trim().to_string(),
                None => t.to_string(),
            }
        } else {
            t.to_string()
        };

        if !is_safe_restore_path(&path) {
            unsafe_lines.push(path);
            continue;
        }
        // 去重：同一路径重复登记只还原一次（后出现的不覆盖先出现的）
        if seen.insert(path.clone()) {
            entries.push(Entry {
                path,
                present: false,
            });
        }
    }

    (entries, unsafe_lines)
}

/// 加载一份备份目录。
pub fn load_backup(dir: &Path) -> Result<BackupSet, String> {
    if !dir.is_dir() {
        return Err(format!("备份目录不存在: {}", dir.display()));
    }
    let index = dir.join(INDEX_NAME);
    if !index.is_file() {
        return Err(format!(
            "备份缺少 {} —— 无法安全还原（拒绝靠猜目录内容来还原）",
            INDEX_NAME
        ));
    }
    let text = fs::read_to_string(&index).map_err(|e| format!("读取 index.txt 失败: {e}"))?;
    let (mut entries, unsafe_lines) = parse_index(&text);

    if !unsafe_lines.is_empty() {
        return Err(format!(
            "index.txt 含 {} 个不安全路径，拒绝继续（这是防路径穿越的关键检查）: {}",
            unsafe_lines.len(),
            unsafe_lines.join(", ")
        ));
    }

    let set = BackupSet {
        dir: dir.to_path_buf(),
        stamp: dir
            .file_name()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_default(),
        entries: Vec::new(),
    };

    // 标记哪些备份文件真实存在
    for e in entries.iter_mut() {
        let bp = mirror_path(&set.mirror_root(), &e.path);
        e.present = bp.is_file();
    }

    Ok(BackupSet { entries, ..set })
}

/// 列出所有备份（按时间戳名字倒序 = 最新在前）。
pub fn list_backups(backup_root: &Path) -> Vec<BackupSet> {
    let Ok(rd) = fs::read_dir(backup_root) else {
        return Vec::new();
    };
    let mut dirs: Vec<PathBuf> = rd
        .filter_map(|e| e.ok())
        .filter(|e| e.path().is_dir())
        .map(|e| e.path())
        .collect();
    // 时间戳目录名是 YYYYMMDD-HHMMSS，字典序即时间序
    dirs.sort();
    dirs.reverse();
    dirs.iter()
        .filter_map(|d| load_backup(d).ok())
        .collect()
}

/// 还原动作的类型。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RestoreOutcome {
    /// 已还原
    Restored,
    /// 跳过：备份文件缺失
    SkippedNoBackup,
    /// 跳过：目标目录不存在（例如该机型没有这个目录）
    SkippedNoTargetDir,
    /// 已还原，但覆盖前另存的副本写失败了（还原本身成功）
    RestoredButCopyFailed(String),
}

#[derive(Debug, Clone)]
pub struct RestoreResult {
    pub path: String,
    pub outcome: RestoreOutcome,
}

/// 在还原前，把目标文件当前内容另存一份，保证 restore 自身可回滚。
/// 存到 `<backup>/pre-restore/` 下。
fn save_pre_restore(set: &BackupSet, target: &Path) -> Result<(), String> {
    let pre = set.dir.join("pre-restore");
    let dst = mirror_path(&pre, &target.to_string_lossy());
    if let Some(parent) = dst.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("创建 pre-restore 目录失败: {e}"))?;
    }
    fs::copy(target, &dst).map_err(|e| format!("另存当前文件失败: {e}"))?;
    Ok(())
}

/// 执行还原。
///
/// `dry_run = true` 时只报告将要做什么，不写任何文件。
pub fn restore(set: &BackupSet, dry_run: bool) -> Result<Vec<RestoreResult>, String> {
    let mut out = Vec::with_capacity(set.entries.len());

    for e in &set.entries {
        if !is_safe_restore_path(&e.path) {
            return Err(format!("拒绝还原不安全路径: {}", e.path));
        }

        let target = PathBuf::from(&e.path);
        let src = set.backup_path_of(e);

        if !src.is_file() {
            out.push(RestoreResult {
                path: e.path.clone(),
                outcome: RestoreOutcome::SkippedNoBackup,
            });
            continue;
        }
        let Some(target_dir) = target.parent() else {
            out.push(RestoreResult {
                path: e.path.clone(),
                outcome: RestoreOutcome::SkippedNoTargetDir,
            });
            continue;
        };
        if !target_dir.is_dir() {
            out.push(RestoreResult {
                path: e.path.clone(),
                outcome: RestoreOutcome::SkippedNoTargetDir,
            });
            continue;
        }

        if dry_run {
            out.push(RestoreResult {
                path: e.path.clone(),
                outcome: RestoreOutcome::Restored,
            });
            continue;
        }

        // 还原前先另存：这样"回滚"本身也是可回滚的
        let copy_err = if target.is_file() {
            save_pre_restore(set, &target).err()
        } else {
            None
        };

        match fs::copy(&src, &target) {
            Ok(_) => {
                out.push(RestoreResult {
                    path: e.path.clone(),
                    outcome: match copy_err {
                        Some(err) => RestoreOutcome::RestoredButCopyFailed(err),
                        None => RestoreOutcome::Restored,
                    },
                });
            }
            Err(io_err) => {
                // 注意变量名不能用 e —— 会遮蔽上面的 backup 条目 e
                return Err(format!("还原 {} 失败: {io_err}", e.path));
            }
        }
    }

    Ok(out)
}

/// 追加登记一条备份（供 apply 侧调用）。
pub fn record_entry(set_dir: &Path, original_path: &str) -> Result<(), String> {
    if !is_safe_restore_path(original_path) {
        return Err(format!("拒绝登记不安全路径: {original_path}"));
    }
    fs::create_dir_all(set_dir).map_err(|e| format!("创建备份目录失败: {e}"))?;
    let index = set_dir.join(INDEX_NAME);
    let mut need_header = !index.is_file();
    if need_header {
        // 若已存在 v1 格式则不改成 v2，避免破坏 shell 侧写入的旧文件
        let mut f = fs::File::create(&index).map_err(|e| format!("创建 index.txt 失败: {e}"))?;
        writeln!(f, "VERSION=2").map_err(|e| format!("写 index.txt 失败: {e}"))?;
        need_header = false;
    }
    let _ = need_header;

    // 去重
    if let Ok(text) = fs::read_to_string(&index) {
        let (entries, _) = parse_index(&text);
        if entries.iter().any(|e| e.path == original_path) {
            return Ok(());
        }
    }

    let mut f = fs::OpenOptions::new()
        .append(true)
        .open(&index)
        .map_err(|e| format!("打开 index.txt 失败: {e}"))?;
    writeln!(f, "{}  {}", "-", original_path).map_err(|e| format!("写 index.txt 失败: {e}"))?;
    Ok(())
}

/// 从备份目录里读回待还原清单（供 shell 侧展示）。
pub fn read_index_lines(set_dir: &Path) -> Result<Vec<String>, String> {
    let index = set_dir.join(INDEX_NAME);
    let f = fs::File::open(&index).map_err(|e| format!("打开 index.txt 失败: {e}"))?;
    Ok(BufReader::new(f)
        .lines()
        .map_while(Result::ok)
        .collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    // ---------------------------------------------------------------------
    // 路径安全：这是本模块最关键的一组测试。
    // 断言的是"宁可拒绝，也不放行可疑路径"。
    // ---------------------------------------------------------------------
    #[test]
    fn accepts_normal_android_paths() {
        for p in [
            "/vendor/etc/camera/camxoverridesettings.txt",
            "/odm/etc/camera/camera_config.xml",
            "/system/etc/camera/x.xml",
            "/data/adb/modules/xcam_no_slack/run/state",
            "/vendor/lib64/libcamxcore.so",
        ] {
            assert!(is_safe_restore_path(p), "应接受: {p}");
        }
    }

    #[test]
    fn rejects_path_traversal() {
        // 这是本模块最需要防的攻击面：篡改 index 后覆盖任意文件
        for p in [
            "/vendor/etc/../../../etc/passwd",
            "/vendor/../..//data/local/tmp/x",
            "/..",
            "/./../../etc/shadow",
            "/vendor/etc/camera/../../../../data/x",
        ] {
            assert!(!is_safe_restore_path(p), "必须拒绝路径穿越: {p}");
        }
    }

    #[test]
    fn rejects_non_absolute_and_odd_paths() {
        for p in [
            "",
            "vendor/etc/camera/x.txt",
            "./x",
            "../x",
            "C:\\Windows\\x",
            "/C:/Windows/x",
            "//server/share/x",
            "/vendor/etc/camera/x\\..\\y",
            "/vendor/etc/camera/x\0.txt",
        ] {
            assert!(!is_safe_restore_path(p), "必须拒绝: {p:?}");
        }
    }

    #[test]
    fn rejects_whitespace_edges_and_newlines() {
        for p in ["/vendor/x ", " /vendor/x", "/vendor/x\n", "/vendor/x\r\n"] {
            assert!(!is_safe_restore_path(p), "必须拒绝: {p:?}");
        }
    }

    // ---------------------------------------------------------------------
    // index 解析
    // ---------------------------------------------------------------------
    #[test]
    fn parses_v2_format_with_hash_prefix() {
        let text = "VERSION=2\nabc123  /vendor/etc/camera/a.txt\ndef456  /odm/etc/camera/b.txt\n";
        let (entries, bad) = parse_index(text);
        assert!(bad.is_empty());
        assert_eq!(entries.len(), 2);
        assert_eq!(entries[0].path, "/vendor/etc/camera/a.txt");
        assert_eq!(entries[1].path, "/odm/etc/camera/b.txt");
    }

    #[test]
    fn parses_v1_legacy_format() {
        // shell 侧旧格式：每行一个绝对路径，没有 VERSION 头
        let text = "/vendor/etc/camera/a.txt\n/odm/etc/camera/b.txt\n";
        let (entries, bad) = parse_index(text);
        assert!(bad.is_empty());
        assert_eq!(entries.len(), 2);
        assert_eq!(entries[0].path, "/vendor/etc/camera/a.txt");
    }

    #[test]
    fn skips_comments_and_blank_lines() {
        let text = "VERSION=2\n# 注释\n\n   \nabc  /vendor/a.txt\n";
        let (entries, bad) = parse_index(text);
        assert_eq!(entries.len(), 1);
        assert!(bad.is_empty());
    }

    #[test]
    fn reports_unsafe_lines_instead_of_silently_dropping() {
        let text = "VERSION=2\nh  /vendor/ok.txt\nh  ../../../etc/passwd\n";
        let (entries, bad) = parse_index(text);
        assert_eq!(entries.len(), 1, "合法条目应保留");
        assert_eq!(bad.len(), 1, "非法条目必须被报出来");
        assert!(bad[0].contains("passwd"));
    }

    #[test]
    fn deduplicates_repeated_paths() {
        let text = "VERSION=2\nh  /vendor/a.txt\nh  /vendor/a.txt\n";
        let (entries, _) = parse_index(text);
        assert_eq!(entries.len(), 1, "同一路径只应还原一次");
    }

    #[test]
    fn handles_paths_containing_spaces() {
        // 路径含空格时，v2 的 `<hash>  <path>` 解析必须保留完整路径
        let text = "VERSION=2\nabc  /vendor/my dir/a b.txt\n";
        let (entries, bad) = parse_index(text);
        assert!(bad.is_empty());
        assert_eq!(entries[0].path, "/vendor/my dir/a b.txt");
    }

    // ---------------------------------------------------------------------
    // 镜像路径映射
    // ---------------------------------------------------------------------
    #[test]
    fn mirror_path_maps_absolute_into_tree() {
        let m = Path::new("/backup/root");
        // 用 to_string_lossy 比较而不是 PathBuf 相等：
        // Windows 上 join 会用 '\' 作分隔符，PathBuf 直接比会不等。
        // 这里要验证的是"层次结构正确"，不是平台分隔符。
        let got = mirror_path(m, "/vendor/etc/camera/x.txt")
            .to_string_lossy()
            .replace('\\', "/");
        assert_eq!(got, "/backup/root/vendor/etc/camera/x.txt");
    }

    #[test]
    fn mirror_path_cannot_escape_root() {
        // 即便调用方漏了校验，mirror_path 也不能把文件映射到树外
        let m = Path::new("/backup/root");
        let p = mirror_path(m, "/../../etc/passwd")
            .to_string_lossy()
            .replace('\\', "/");
        assert!(p.starts_with("/backup/root/"), "不该逃出镜像根: {p}");
        assert!(!p.contains(".."), "不该残留 ..: {p}");
        assert!(p.ends_with("etc/passwd"), "应保留层次: {p}");
    }

    // ---------------------------------------------------------------------
    // 端到端：构造一个真备份目录，走完 load -> restore
    // ---------------------------------------------------------------------
    fn sandbox(name: &str) -> PathBuf {
        // 刻意不用 std::env::temp_dir()：受限沙箱里没有 TEMP 写权限，
        // 而且报错是"系统找不到指定的路径"这种极难定位的间接错误
        let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("target")
            .join("test-sandbox")
            .join(name);
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).expect("创建沙箱");
        dir
    }

    #[test]
    fn load_backup_rejects_windows_drive_paths() {
        let root = sandbox("backup-windows-path");
        let set_dir = root.join("run/backup/windows-path");
        fs::create_dir_all(set_dir.join(MIRROR_DIR)).unwrap();
        fs::write(
            set_dir.join(INDEX_NAME),
            "VERSION=2\nh  C:/Windows/System32/drivers/etc/hosts\n",
        )
        .unwrap();

        let error = load_backup(&set_dir).unwrap_err();
        assert!(
            error.contains("不安全路径"),
            "Windows 盘符路径必须被拒绝: {error}"
        );
    }

    #[cfg(unix)]
    #[test]
    fn load_then_restore_roundtrip() {
        let root = sandbox("backup-roundtrip");
        let target_dir = root.join("vendor/etc/camera");
        fs::create_dir_all(&target_dir).unwrap();
        let target = target_dir.join("camxoverridesettings.txt");
        fs::write(&target, "MODIFIED_BY_MODULE=1\n").unwrap();

        let set_dir = root.join("run/backup/20260101-120000");
        let mirror_root = set_dir.join(MIRROR_DIR);
        let original_path = target.to_string_lossy().into_owned();
        let backup_file = mirror_path(&mirror_root, &original_path);
        fs::create_dir_all(backup_file.parent().unwrap()).unwrap();
        fs::write(&backup_file, "ORIGINAL=1\n").unwrap();
        fs::write(
            set_dir.join(INDEX_NAME),
            format!("VERSION=2\nh  {original_path}\n"),
        )
        .unwrap();

        let loaded = load_backup(&set_dir).expect("load backup");
        assert_eq!(loaded.restorable(), 1);
        assert!(loaded.entries[0].present);

        let results = restore(&loaded, false).expect("restore backup");
        assert_eq!(results.len(), 1);
        assert_eq!(results[0].outcome, RestoreOutcome::Restored);
        assert_eq!(fs::read_to_string(&target).unwrap(), "ORIGINAL=1\n");

        let before_restore = mirror_path(
            &set_dir.join("pre-restore"),
            &original_path,
        );
        assert_eq!(
            fs::read_to_string(before_restore).unwrap(),
            "MODIFIED_BY_MODULE=1\n",
            "restore 前的目标内容必须另存，保持二次回滚能力"
        );
    }

    #[test]
    fn restore_rejects_unsafe_entry_even_if_constructed_directly() {
        let root = sandbox("backup-direct-unsafe");
        let set_dir = root.join("run/backup/direct-unsafe");
        fs::create_dir_all(set_dir.join(MIRROR_DIR)).unwrap();

        let entry = Entry {
            path: "C:/Windows/System32/drivers/etc/hosts".to_string(),
            present: true,
        };
        let set = BackupSet {
            dir: set_dir,
            stamp: "direct-unsafe".to_string(),
            entries: vec![entry],
        };
        let error = restore(&set, false).unwrap_err();
        assert!(error.contains("不安全路径"), "必须拒绝不安全条目: {error}");
    }

    #[test]
    fn restore_refuses_backup_without_index() {
        let root = sandbox("backup-noindex");
        let set_dir = root.join("run/backup/x");
        fs::create_dir_all(set_dir.join(MIRROR_DIR)).unwrap();
        let e = load_backup(&set_dir).unwrap_err();
        assert!(e.contains("index.txt"), "错误信息应指出缺 index: {e}");
    }

    #[test]
    fn restore_refuses_index_with_traversal() {
        let root = sandbox("backup-evil");
        let set_dir = root.join("run/backup/x");
        fs::create_dir_all(set_dir.join(MIRROR_DIR)).unwrap();
        fs::write(
            set_dir.join(INDEX_NAME),
            "VERSION=2\nh  /vendor/../../../etc/passwd\n",
        )
        .unwrap();
        let e = load_backup(&set_dir).unwrap_err();
        assert!(e.contains("不安全路径"), "应因路径穿越而拒绝: {e}");
    }

    #[test]
    fn record_entry_rejects_unsafe_and_dedupes() {
        let root = sandbox("backup-record");
        let set_dir = root.join("set");

        assert!(record_entry(&set_dir, "/../evil").is_err());
        assert!(record_entry(&set_dir, "relative/path").is_err());

        record_entry(&set_dir, "/vendor/etc/camera/a.txt").unwrap();
        record_entry(&set_dir, "/vendor/etc/camera/a.txt").unwrap(); // 重复

        let (entries, bad) = parse_index(&fs::read_to_string(set_dir.join(INDEX_NAME)).unwrap());
        assert!(bad.is_empty());
        assert_eq!(entries.len(), 1, "重复登记应被去重");
    }

    #[test]
    fn list_backups_returns_newest_first() {
        let root = sandbox("backup-list");
        for stamp in ["20260101-000000", "20260301-000000", "20260201-000000"] {
            let d = root.join(stamp);
            fs::create_dir_all(d.join(MIRROR_DIR)).unwrap();
            fs::write(d.join(INDEX_NAME), "VERSION=2\n").unwrap();
        }
        let list = list_backups(&root);
        let stamps: Vec<&str> = list.iter().map(|b| b.stamp.as_str()).collect();
        assert_eq!(
            stamps,
            vec!["20260301-000000", "20260201-000000", "20260101-000000"],
            "应按时间倒序（最新在前）"
        );
    }

    #[test]
    fn dry_run_reports_without_touching_files() {
        let root = sandbox("backup-dryrun");
        let set_dir = root.join("set");
        let mirror = set_dir.join(MIRROR_DIR);
        fs::create_dir_all(mirror.join("fake")).unwrap();
        fs::write(mirror.join("fake/x.txt"), "orig").unwrap();
        // 用一个真实存在的绝对路径做目标不现实，这里只验证 dry_run 下
        // 不存在备份文件的条目会被报告为 SkippedNoBackup
        fs::write(
            set_dir.join(INDEX_NAME),
            "VERSION=2\nh  /vendor/etc/camera/nonexistent.txt\n",
        )
        .unwrap();
        let set = load_backup(&set_dir).unwrap();
        let res = restore(&set, true).unwrap();
        assert_eq!(res.len(), 1);
        assert_eq!(res[0].outcome, RestoreOutcome::SkippedNoBackup);
        assert_eq!(set.restorable(), 0);
        assert_eq!(set.missing().len(), 1);
    }
}
