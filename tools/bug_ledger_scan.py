#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""bug_ledger_scan.py —— 扫出「修过的 bug」候选条目，供 BUG-PROPERTY-LEDGER.md 对账。

来源：
  1. project-docs/CHANGELOG.md（主日志，52 个版本）
  2. changelog.md（根日志，14 个版本）
  3. changelogs/v*.md（单版本日志）
  4. git log（fix/修 类提交，仅作交叉引用）

输出：project-docs/BUG-PROPERTY-CANDIDATES.md（自动生成，勿手改）
用法：python tools/bug_ledger_scan.py [--json]

只读仓库；不改任何产品代码。
"""
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT_MD = ROOT / "project-docs" / "BUG-PROPERTY-CANDIDATES.md"
OUT_JSON = ROOT / "project-docs" / "bug-property-candidates.json"

VER_RE = re.compile(r"^##\s+\[?v?(\d[0-9A-Za-z.\-+]*)\]?")
SEC_RE = re.compile(r"^###\s+(.+?)\s*$")
BULLET_RE = re.compile(r"^[-*]\s+(.*)$")
FIX_SEC = re.compile(r"修|纠|补")
FIX_START = re.compile(r"^(修复|修|纠正|补|回退|回滚|避免|不再|防止|解决)")


def _join(acc, piece):
    """把续行拼进上一条：ASCII 词尾相接时补空格，中文直接连。"""
    if not acc:
        return piece
    if re.search(r"[0-9A-Za-z]$", acc) and re.match(r"^[0-9A-Za-z]", piece):
        return acc + " " + piece
    return acc + piece


def parse_changelog(path):
    lines = path.read_text(encoding="utf-8").splitlines()
    cur_ver = ""
    cur_sec = ""
    cur = None
    items = []
    for i, line in enumerate(lines, 1):
        m = VER_RE.match(line)
        if m:
            cur_ver = m.group(1)
            cur_sec = ""
            cur = None
            continue
        m = SEC_RE.match(line)
        if m:
            cur_sec = m.group(1).strip()
            cur = None
            continue
        m = BULLET_RE.match(line)
        if m:
            text = m.group(1).strip()
            take = bool(FIX_SEC.search(cur_sec)) or bool(FIX_START.match(text))
            if take:
                cur = {"version": cur_ver, "section": cur_sec, "line": i, "text": text}
                items.append(cur)
            else:
                cur = None
            continue
        if cur is not None and line.strip() and (line.startswith(" ") or line.startswith("\t")):
            cur["text"] = _join(cur["text"], line.strip())
        elif not line.strip():
            cur = None
        else:
            cur = None
    return items


def git_fix_commits():
    try:
        out = subprocess.run(
            ["git", "log", "--pretty=format:%h|%ad|%s", "--date=short"],
            cwd=str(ROOT), capture_output=True, text=True, encoding="utf-8", errors="replace",
        ).stdout
    except Exception as exc:  # pragma: no cover
        return [{"error": str(exc)}]
    rows = []
    for ln in out.splitlines():
        parts = ln.split("|", 2)
        if len(parts) != 3:
            continue
        h, d, s = parts
        low = s.lower()
        if low.startswith("docs:") or low.startswith("release:"):
            continue
        if "fix" in low or "修复" in s or "修" in s or "补齐" in s or "纠正" in s or "回归" in s or "补丁" in s:
            rows.append({"hash": h, "date": d, "subject": s})
    return rows


def main():
    sources = []
    p = ROOT / "project-docs" / "CHANGELOG.md"
    if p.exists():
        sources.append(("project-docs/CHANGELOG.md", p))
    p = ROOT / "changelog.md"
    if p.exists():
        sources.append(("changelog.md", p))
    cdir = ROOT / "changelogs"
    if cdir.is_dir():
        for f in sorted(cdir.glob("v*.md")):
            sources.append((f"changelogs/{f.name}", f))

    all_items = []
    per_source = []
    for label, path in sources:
        items = parse_changelog(path)
        for it in items:
            it["source"] = label
            it["id"] = "C-%03d" % (len(all_items) + 1)
            all_items.append(it)
        per_source.append((label, len(items)))

    commits = git_fix_commits()

    # ---- markdown ----
    md = []
    md.append("# 修复条目候选清单（自动生成，勿手改）\n")
    md.append("> 生成：`python tools/bug_ledger_scan.py`  ")
    md.append("> 用途：`project-docs/BUG-PROPERTY-LEDGER.md` 对账的候选池。编号 C-NNN 仅作引用，不是账本编号。\n")
    md.append("## 统计\n")
    md.append("| 来源 | 候选条数 |")
    md.append("|---|---|")
    for label, n in per_source:
        md.append(f"| {label} | {n} |")
    md.append(f"| **合计** | **{len(all_items)}** |")
    md.append(f"| git 修复类提交（交叉引用） | {len(commits)} |\n")
    md.append("## 候选条目\n")
    md.append("| 编号 | 版本 | 小节 | 位置 | 条目 |")
    md.append("|---|---|---|---|---|")
    for it in all_items:
        text = it["text"].replace("|", "\\|").replace("\n", " ")
        md.append(f"| {it['id']} | {it['version']} | {it['section']} | {it['source']}:{it['line']} | {text} |")
    md.append("\n## git 修复类提交（交叉引用，不计独立条目）\n")
    md.append("| hash | 日期 | 标题 |")
    md.append("|---|---|---|")
    for c in commits:
        if "error" in c:
            md.append(f"| - | - | git log 读取失败: {c['error']} |")
        else:
            md.append(f"| {c['hash']} | {c['date']} | {c['subject'].replace('|', '/')} |")
    md.append("")
    OUT_MD.write_text("\n".join(md), encoding="utf-8")

    payload = {
        "generated_by": "tools/bug_ledger_scan.py",
        "sources": [{"file": l, "candidates": n} for l, n in per_source],
        "total_candidates": len(all_items),
        "candidates": all_items,
        "git_fix_commits": commits,
    }
    OUT_JSON.write_text(json.dumps(payload, ensure_ascii=False, indent=1), encoding="utf-8")

    print("candidates:", len(all_items), "git fix commits:", len(commits))
    for label, n in per_source:
        print("  %-34s %d" % (label, n))
    print("wrote", OUT_MD.name, OUT_JSON.name)
    if "--json" in sys.argv:
        print(json.dumps(payload, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
