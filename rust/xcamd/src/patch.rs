//! 厂商配置文件补丁语义 —— 纯函数实现，可在电脑上完整测试。
//!
//! 这里是"改厂商配置"这条链路的核心一步：把厂商配置里的键值改掉。
//! 它同时也是**最容易把系统搞坏**的一步，所以语义必须严格：
//!
//!   1. **只改值，不动结构**。XML 里只替换 value 属性，绝不新增节点。
//!   2. **存在就替换，不存在才追加**（仅限 key=value 风格）。
//!   3. **绝不重复追加**。反复应用必须幂等 —— 唯一会真正搞坏配置的
//!      操作就是重复修改同一个文件，几轮开机下来文件会烂掉。
//!   4. **XML/JSON 不追加**。往里塞一行 `key=value` 会破坏结构，
//!      宁可这次不生效，也不能产出坏文件。
//!
//! 与 shell 侧的 `xc_patch_override` 是同一套语义；这里用 Rust 再实现一遍
//! 是为了让这些边界条件能被**测试覆盖**（shell 侧在打包机上没法执行）。

/// 补丁结果。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PatchOutcome {
    /// 替换了已存在的键
    Replaced,
    /// 键不存在，已追加（仅 key=value 风格）
    Appended,
    /// 文件里没有这个键，且格式不允许追加（XML/JSON）—— 无改动
    NotFoundRefusedAppend,
    /// 文件里没有这个键，但内容未变化（理论不会出现）
    Unchanged,
}

/// 判断内容风格的粗略方式（决定能否追加）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Syntax {
    /// `<Setting name="K" value="V"/>` 之类
    Markup,
    /// `key=value` 行
    KeyValue,
}

pub fn detect_syntax(content: &str, filename: &str) -> Syntax {
    let lower = filename.to_ascii_lowercase();
    if lower.ends_with(".xml") || lower.ends_with(".json") {
        return Syntax::Markup;
    }
    if content.trim_start().starts_with('<') || content.trim_start().starts_with('{') {
        return Syntax::Markup;
    }
    Syntax::KeyValue
}

/// 键名合法性：防止把奇怪的东西拼进 sed 式替换里。
/// 只允许字母数字、下划线、点、连字符 —— 真实的相机配置键都符合。
pub fn is_valid_key(key: &str) -> bool {
    !key.is_empty()
        && key.len() <= 128
        && key
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '.' || c == '-')
}

/// 值合法性：禁止换行与 NUL（会破坏文件结构或造成注入）。
pub fn is_valid_value(value: &str) -> bool {
    value.len() <= 512 && !value.contains('\n') && !value.contains('\r') && !value.contains('\0')
}

/// 对内容应用一条补丁。
///
/// 返回 (新内容, 结果)。若结果表示"无改动"，新内容与原内容一致。
pub fn apply_patch(content: &str, filename: &str, key: &str, value: &str) -> (String, PatchOutcome) {
    if !is_valid_key(key) || !is_valid_value(value) {
        return (content.to_string(), PatchOutcome::Unchanged);
    }

    match detect_syntax(content, filename) {
        Syntax::Markup => apply_markup_patch(content, key, value),
        Syntax::KeyValue => apply_kv_patch(content, key, value),
    }
}

/// XML/JSON：只替换已存在的值，绝不新增。
fn apply_markup_patch(content: &str, key: &str, value: &str) -> (String, PatchOutcome) {
    // 匹配 name="KEY" 后面同一标签内的 value="..."
    let needle = format!("name=\"{key}\"");
    if !content.contains(&needle) {
        return (content.to_string(), PatchOutcome::NotFoundRefusedAppend);
    }

    let mut out = String::with_capacity(content.len() + 8);
    let mut replaced = false;

    for line in content.split_inclusive('\n') {
        if !replaced && line.contains(&needle) {
            // 在该行内替换 value="..."
            if let Some(new_line) = replace_attr_value(line, "value", value) {
                out.push_str(&new_line);
                replaced = true;
                continue;
            }
        }
        out.push_str(line);
    }

    if replaced {
        (out, PatchOutcome::Replaced)
    } else {
        // 键在文件里，但不在能被安全替换的形态（例如跨行标签）——
        // 宁可不动，也不产出坏文件
        (content.to_string(), PatchOutcome::NotFoundRefusedAppend)
    }
}

/// 在单行内替换 `attr="..."` 的值。返回 None 表示这一行没有该属性。
fn replace_attr_value(line: &str, attr: &str, value: &str) -> Option<String> {
    let pat = format!("{attr}=\"");
    let start = line.find(&pat)?;
    let val_start = start + pat.len();
    let rest = &line[val_start..];
    let end_rel = rest.find('"')?;
    let mut out = String::with_capacity(line.len() + value.len());
    out.push_str(&line[..val_start]);
    out.push_str(value);
    out.push_str(&line[val_start + end_rel..]);
    Some(out)
}

/// key=value：存在就改值（保留原行的缩进与行尾），不存在才追加。
///
/// 幂等性来自"存在就改"这条规则本身 —— 反复调用只会覆盖同一个值。
fn apply_kv_patch(content: &str, key: &str, value: &str) -> (String, PatchOutcome) {
    let mut found = false;
    let mut out = String::with_capacity(content.len() + key.len() + value.len() + 4);

    for line in content.split_inclusive('\n') {
        let trimmed = line.trim_start();
        // 跳过注释行，避免把 "# key=..." 当成键
        if trimmed.starts_with('#') {
            out.push_str(line);
            continue;
        }
        if let Some(rest) = trimmed.strip_prefix(key) {
            if let Some(after_eq) = rest.strip_prefix('=') {
                let _ = after_eq;
                // 保留前导空白与行尾换行
                let indent_len = line.len() - trimmed.len();
                let eol = if line.ends_with('\n') { "\n" } else { "" };
                out.push_str(&line[..indent_len]);
                out.push_str(key);
                out.push('=');
                out.push_str(value);
                out.push_str(eol);
                found = true;
                continue;
            }
        }
        out.push_str(line);
    }

    if found {
        return (out, PatchOutcome::Replaced);
    }

    // 追加：确保前面有换行分隔，且不产生连续空行堆积
    let mut appended = content.to_string();
    if !appended.is_empty() && !appended.ends_with('\n') {
        appended.push('\n');
    }
    appended.push_str(key);
    appended.push('=');
    appended.push_str(value);
    appended.push('\n');
    (appended, PatchOutcome::Appended)
}

/// 统计某键在内容里出现的次数（用于自检是否产生了重复）。
pub fn count_key(content: &str, key: &str) -> usize {
    content
        .lines()
        .filter(|l| {
            let t = l.trim();
            !t.starts_with('#') && t.starts_with(&format!("{key}="))
        })
        .count()
}

#[cfg(test)]
mod tests {
    use super::*;

    const VENDOR_TXT: &str = "# camx overrides\nnumPCRsBeforeStreamOn=0\noverrideEnableMFNR=0\n";

    #[test]
    fn replaces_existing_key_preserving_comments() {
        let (out, r) = apply_patch(VENDOR_TXT, "camxoverridesettings.txt", "numPCRsBeforeStreamOn", "1");
        assert_eq!(r, PatchOutcome::Replaced);
        assert!(out.contains("numPCRsBeforeStreamOn=1"));
        assert!(!out.contains("numPCRsBeforeStreamOn=0"));
        // 注释与其他键必须原样保留
        assert!(out.contains("# camx overrides"));
        assert!(out.contains("overrideEnableMFNR=0"));
    }

    #[test]
    fn appends_missing_key_for_kv_style() {
        let (out, r) = apply_patch(VENDOR_TXT, "camxoverridesettings.txt", "statsProcessingSkipFactor", "1");
        assert_eq!(r, PatchOutcome::Appended);
        assert!(out.contains("statsProcessingSkipFactor=1"));
        // 原有内容不能丢
        assert!(out.contains("numPCRsBeforeStreamOn=0"));
        assert!(out.contains("overrideEnableMFNR=0"));
    }

    /// 这是最关键的一条：反复应用必须幂等。
    /// 唯一能真正搞坏系统配置的操作就是重复修改同一文件。
    #[test]
    fn repeated_apply_is_idempotent() {
        let mut content = VENDOR_TXT.to_string();
        for _ in 0..10 {
            let (c, _) = apply_patch(&content, "camxoverridesettings.txt", "statsProcessingSkipFactor", "1");
            content = c;
        }
        assert_eq!(
            count_key(&content, "statsProcessingSkipFactor"),
            1,
            "重复应用产生了重复键，配置会随时间烂掉"
        );
        // 改值的键也不能增多
        let mut c2 = VENDOR_TXT.to_string();
        for _ in 0..10 {
            let (c, _) = apply_patch(&c2, "camxoverridesettings.txt", "numPCRsBeforeStreamOn", "1");
            c2 = c;
        }
        assert_eq!(count_key(&c2, "numPCRsBeforeStreamOn"), 1);
    }

    /// 反复应用后行数不能持续增长。
    #[test]
    fn line_count_stable_after_first_apply() {
        let (once, _) = apply_patch(VENDOR_TXT, "camxoverridesettings.txt", "statsProcessingSkipFactor", "1");
        let (twice, _) = apply_patch(&once, "camxoverridesettings.txt", "statsProcessingSkipFactor", "1");
        assert_eq!(once.lines().count(), twice.lines().count());
    }

    #[test]
    fn xml_only_replaces_never_appends() {
        let xml = "<?xml version=\"1.0\"?>\n<Settings>\n  <Setting name=\"numPCRsBeforeStreamOn\" value=\"0\"/>\n  <Setting name=\"Keep\" value=\"x\"/>\n</Settings>\n";
        let (out, r) = apply_patch(xml, "camera_config.xml", "numPCRsBeforeStreamOn", "1");
        assert_eq!(r, PatchOutcome::Replaced);
        assert!(out.contains("value=\"1\""));
        // 其他节点不能被碰
        assert!(out.contains("<Setting name=\"Keep\" value=\"x\"/>"));
        // 节点数必须不变
        assert_eq!(out.matches("<Setting").count(), xml.matches("<Setting").count());
    }

    #[test]
    fn xml_refuses_to_append_missing_key() {
        let xml = "<Settings>\n  <Setting name=\"Other\" value=\"x\"/>\n</Settings>\n";
        let (out, r) = apply_patch(xml, "camera_config.xml", "brandNewKey", "1");
        assert_eq!(r, PatchOutcome::NotFoundRefusedAppend);
        assert_eq!(out, xml, "XML 不能因为键不存在就被改动");
        assert!(!out.contains("brandNewKey"), "绝不能往 XML 里塞 key=value 行");
    }

    #[test]
    fn json_is_treated_as_markup() {
        let json = "{\n  \"SomeKey\": 0\n}\n";
        let (out, r) = apply_patch(json, "config.json", "SomeKey", "1");
        // key=value 追加会破坏 JSON，所以必须是"拒绝追加"
        assert_eq!(r, PatchOutcome::NotFoundRefusedAppend);
        assert_eq!(out, json);
    }

    #[test]
    fn ignores_commented_out_key() {
        let content = "# numPCRsBeforeStreamOn=9\n";
        let (out, r) = apply_patch(content, "x.txt", "numPCRsBeforeStreamOn", "1");
        // 注释行不算已存在 —— 应该追加真键，而不是去改注释
        assert_eq!(r, PatchOutcome::Appended);
        assert!(out.contains("# numPCRsBeforeStreamOn=9"), "注释必须保留原样");
        assert!(out.contains("\nnumPCRsBeforeStreamOn=1"));
    }

    #[test]
    fn preserves_indentation_and_crlf_free_output() {
        let content = "a=1\n    numPCRsBeforeStreamOn=0\nb=2\n";
        let (out, _) = apply_patch(content, "x.txt", "numPCRsBeforeStreamOn", "1");
        assert!(out.contains("    numPCRsBeforeStreamOn=1"), "缩进应保留: {out:?}");
    }

    #[test]
    fn rejects_unsafe_key_and_value() {
        let (out, r) = apply_patch(VENDOR_TXT, "x.txt", "bad key with spaces", "1");
        assert_eq!(r, PatchOutcome::Unchanged);
        assert_eq!(out, VENDOR_TXT);

        let (out2, r2) = apply_patch(VENDOR_TXT, "x.txt", "okKey", "1\ninjected=1");
        assert_eq!(r2, PatchOutcome::Unchanged, "值里含换行会造成注入，必须拒绝");
        assert_eq!(out2, VENDOR_TXT);

        let (out3, r3) = apply_patch(VENDOR_TXT, "x.txt", "okKey", "a=b#c;d");
        assert_eq!(r3, PatchOutcome::Appended, "普通符号值应允许");
        assert!(out3.contains("okKey=a=b#c;d"));
    }

    #[test]
    fn does_not_match_key_prefix_of_other_key() {
        // numPCRsBeforeStreamOnExtra 不应被 numPCRsBeforeStreamOn 的补丁影响
        let content = "numPCRsBeforeStreamOnExtra=7\n";
        let (out, r) = apply_patch(content, "x.txt", "numPCRsBeforeStreamOn", "1");
        assert_eq!(r, PatchOutcome::Appended);
        assert!(out.contains("numPCRsBeforeStreamOnExtra=7"), "前缀相同的键不能被误改");
    }

    #[test]
    fn handles_empty_file() {
        let (out, r) = apply_patch("", "x.txt", "k", "v");
        assert_eq!(r, PatchOutcome::Appended);
        assert_eq!(out, "k=v\n");
    }

    #[test]
    fn applies_realistic_profile_sequence() {
        // 模拟真实档位里的多条 file| 依次作用在同一文件上
        let mut content = VENDOR_TXT.to_string();
        let ops = [
            ("numPCRsBeforeStreamOn", "1"),
            ("statsProcessingSkipFactor", "1"),
            ("overrideEnableMFNR", "1"),
        ];
        for (k, v) in ops {
            let (c, _) = apply_patch(&content, "camxoverridesettings.txt", k, v);
            content = c;
        }
        assert_eq!(count_key(&content, "numPCRsBeforeStreamOn"), 1);
        assert_eq!(count_key(&content, "statsProcessingSkipFactor"), 1);
        assert_eq!(count_key(&content, "overrideEnableMFNR"), 1);
        assert!(content.contains("numPCRsBeforeStreamOn=1"));
        assert!(content.contains("overrideEnableMFNR=1"));
        assert!(content.contains("# camx overrides"));

        // 再整体跑一遍，行数必须不变（幂等）
        let lines_before = content.lines().count();
        for (k, v) in ops {
            let (c, _) = apply_patch(&content, "camxoverridesettings.txt", k, v);
            content = c;
        }
        assert_eq!(content.lines().count(), lines_before, "二次应用不应增加行数");
    }
}
