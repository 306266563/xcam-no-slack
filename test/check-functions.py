#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
功能验证门 —— 查「函数被删/被吞/门控丢失」这类 bug

为什么需要它（都是真实踩过的坑）：
    · `RISK_LEVEL` 门控在重写分支时被删掉 —— sh -n 查不出（语法合法）
    · `xc_sensor_desc` 在替换代码块时被删掉两次 —— sh -n 也查不出
    · `xc_dt_model` 尾部被拼接进别的函数的代码 —— 语法合法，但行为是错的
    · `night_morpho_find` 被吞进上层函数，只在子 shell 里定义 —— 语法合法

   **共同点：`sh -n` 全通过。** 语法正确 ≠ 功能完整。

本门做三件事：
  ① 调用但未定义 —— 找所有对自家函数的调用，检查每个都有定义
     （这条能抓住"函数被删但调用点还在"）
  ② 关键不变量 —— 例如"改文件的分支必须带 RISK_LEVEL 门控"
  ③ 数据文件完整性 —— 例如 sensor 库存在且有内容

用法: python check-functions.py <仓库根目录>
退出码: 0 = 通过, 1 = 有问题
"""
import os
import re
import sys

SHELL_FILES = [
    "customize.sh", "service.sh", "uninstall.sh", "action.sh", "diagnose.sh",
    "system/bin/xcam_common.sh", "system/bin/xcam_apply.sh",
    "system/bin/xcamctl", "system/bin/xcamweb", "system/bin/xcam-scan",
    "system/bin/xcam-overlay", "system/bin/xcam-iso", "system/bin/xcam-night",
    "system/bin/xcam-libs", "system/bin/xcam-fw",
    "system/etc/profile.d/xcam.sh",
]

# 自家函数前缀 —— 只检查这些，避免把外部命令误判成未定义函数
OWN_PREFIX = ("xc_", "night_", "xf_", "xc")

DEF_RE = re.compile(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*\(\)\s*\{")
CALL_RE = re.compile(r"\b(xc_[a-z0-9_]+|night_[a-z0-9_]+|xf_[a-z0-9_]+|cmd_[a-z0-9_]+)\b")


def read(root, rel):
    try:
        with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return None


def scan(root):
    defined = {}          # name -> rel
    calls = []            # (name, rel, lineno)
    for rel in SHELL_FILES:
        text = read(root, rel)
        if text is None:
            continue
        for ln, raw in enumerate(text.split("\n"), 1):
            stripped = raw.lstrip()
            if stripped.startswith("#"):
                continue
            m = DEF_RE.match(raw)
            if m:
                defined[m.group(1)] = rel
                # 定义行本身不算调用
                continue
            # here-doc 里的内容不参与检查（多是文档/配置）
            if raw.strip() in ("EOF", "XCEOF"):
                continue
            for cm in CALL_RE.finditer(raw):
                calls.append((cm.group(1), rel, ln))
    return defined, calls


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    problems = []
    ok = []

    defined, calls = scan(root)

    # ---- ① 调用但未定义 ----
    undefined = {}
    for name, rel, ln in calls:
        if name not in defined:
            undefined.setdefault(name, []).append("%s:%d" % (rel, ln))
    if undefined:
        for name, locs in sorted(undefined.items()):
            problems.append("调用了未定义的函数 `%s` —— 出现在 %s"
                            % (name, ", ".join(locs[:3])))
    else:
        ok.append("所有自家函数调用都有定义（检查了 %d 个调用点）" % len(calls))

    # ---- ② 关键不变量 ----
    ctl = read(root, "system/bin/xcamctl") or ""
    # 找 night-tune 的 apply) 分支，确认带 RISK_LEVEL 门控
    m = re.search(r"^\s*apply\)(.*?)^\s*revert\)", ctl, re.S | re.M)
    if m:
        # ⚠ 必须找**实际调用**而不是字符串 "RISK_LEVEL" ——
        #   注释里也有这个词，只匹配字符串的话，
        #   门控代码删掉、注释还在，检查照样通过（实测踩过）。
        branch = "\n".join(l for l in m.group(1).split("\n")
                           if not l.lstrip().startswith("#"))
        if "RISK_LEVEL" in branch:
            ok.append("night-tune apply 分支带 RISK_LEVEL 门控")
        else:
            problems.append("night-tune apply 分支**缺少 RISK_LEVEL 门控** "
                            "—— 会绕过「默认不改系统文件」的保证")
    else:
        problems.append("找不到 night-tune 的 apply) 分支（结构变了？）")

    # xcam_apply.sh 里必须也有门控
    ap = read(root, "system/bin/xcam_apply.sh") or ""
    ap_code = "\n".join(l for l in ap.split("\n")
                        if not l.lstrip().startswith("#"))
    if "RISK_LEVEL" in ap_code:
        ok.append("xcam_apply.sh 带 RISK_LEVEL 门控")
    else:
        problems.append("xcam_apply.sh **缺少 RISK_LEVEL 门控**")

    # ---- ③ 数据文件完整性 ----
    for rel, want_min in (("config/sensors.list", 20),
                          ("config/apk-keys.list", 20),
                          ("config/night-floors.list", 5)):
        t = read(root, rel)
        if t is None:
            problems.append("数据文件缺失: %s" % rel)
            continue
        n = len([l for l in t.split("\n")
                 if l.strip() and not l.lstrip().startswith("#")])
        if n < want_min:
            problems.append("数据文件 %s 生效行过少（%d < %d）—— 可能被误删"
                            % (rel, n, want_min))
        else:
            ok.append("数据文件 %s 有 %d 条" % (rel, n))

    # ---- ④ 关键字面量不变量（这些是我踩过坑的地方）----
    common = read(root, "system/bin/xcam_common.sh") or ""
    for fn in ("xc_sensor_desc", "xc_sensor_role", "xc_morpho_find_all",
               "xc_night_floor", "xc_patch_xml_floor", "xc_lofic_probe"):
        if fn + "()" in common:
            ok.append("%s 定义在公共库" % fn)
        else:
            problems.append("%s **不在公共库** —— 它应放在公共库，"
                            "否则会被局部代码替换误删" % fn)

    # ---- 输出 ----
    for o in ok:
        print("  [ok]   %s" % o)
    for p in problems:
        print("  [FAIL] %s" % p)
    print("")
    print("  通过: %d   失败: %d" % (len(ok), len(problems)))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
