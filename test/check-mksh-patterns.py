#!/usr/bin/env python3
"""拒绝在 ${...} 参数展开的模式里留下未转义、未加引号的 |。

真机 MIRBSD KSH R59（Android shell）把 ${x%%|*} 里的裸 | 当作模式分支，
导致去前缀/后缀静默返回空串。POSIX 解析器不一定复现，所以用静态门禁盯住：
  · 出错：${x%%|*}、${x#*|}、${x//a|b/c}、嵌套 ${a:-${b%%|*}}
  · 合法：${x%%\\|*}、${x%%"|"*}、${x:-'a|b'}，以及注释与普通 shell 管道
"""
from __future__ import annotations

import sys
from pathlib import Path

TARGETS = [
    "customize.sh",
    "post-fs-data.sh",
    "action.sh",
    "uninstall.sh",
    "system/etc/profile.d/xcam.sh",
    "diagnose.sh",
    "service.sh",
    "system/bin/xcam_common.sh",
    "system/bin/xcam_apply.sh",
    "system/bin/xcamctl",
    "system/bin/xcam-iso",
    "system/bin/xcam-night",
    "system/bin/xcam-libs",
    "system/bin/xcam-fw",
    "system/bin/xcamweb",
    "system/bin/xcam-scan",
    "system/bin/xcam-overlay",
    "build.sh",
    "test/run-tests.sh",
]


def scan_text(text: str) -> list[tuple[int, str]]:
    """返回 (行号, 含裸 | 的参数展开) 列表。"""
    hits: list[tuple[int, str]] = []
    for lineno, line in enumerate(text.splitlines(), 1):
        if line.lstrip().startswith("#"):
            continue
        i = 0
        while True:
            start = line.find("${", i)
            if start < 0:
                break
            k = start + 2
            depth = 1
            quote: str | None = None
            bare_pipe = False
            while k < len(line) and depth:
                c = line[k]
                if quote == "'":
                    if c == "'":
                        quote = None
                elif quote == '"':
                    if c == "\\":
                        k += 1
                    elif c == '"':
                        quote = None
                elif c == "\\":
                    k += 1
                elif c in "'\"":
                    quote = c
                elif c == "$" and k + 1 < len(line) and line[k + 1] == "{":
                    depth += 1
                    k += 1
                elif c == "}":
                    depth -= 1
                    if depth == 0:
                        break
                elif c == "|":
                    bare_pipe = True
                k += 1
            if bare_pipe:
                hits.append((lineno, line[start : k + 1]))
            i = start + 2
    return hits


def self_test() -> None:
    bad = [
        "x=${x%%|*}",
        "x=${x##*|}",
        'x=${x#*|}',
        "x=${x%|*}",
        "x=${x//a|b/c}",
        "x=${a:-${b%%|*}}",
    ]
    good = [
        r"x=${x%%\|*}",
        'x=${x%%"|"*}',
        "x=${x:-'a|b'}",
        "x=${#x}",
        "# x=${x%%|*}",
        "printf '%s' \"$x\" | sed 's/a|b/c/'",
    ]
    for case in bad:
        assert scan_text(case), f"应拦截: {case}"
    for case in good:
        assert not scan_text(case), f"不应误报: {case}"


def main() -> int:
    root = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent)
    self_test()
    bad = 0
    checked = 0
    for rel in TARGETS:
        p = root / rel
        if not p.exists():
            continue
        checked += 1
        for lineno, expr in scan_text(p.read_text(encoding="utf-8")):
            print(f"{rel}:{lineno}: {expr} 含裸 |，请写 \\| 或加引号（mksh 会当作模式分支）")
            bad += 1
    if bad:
        print(f"FAIL: {bad} 处危险参数展开")
        return 1
    print(f"OK: {checked} 个生产脚本无裸 | 参数模式（自检 12 例）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
