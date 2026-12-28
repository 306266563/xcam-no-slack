#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""bug_ledger_build.py —— 生成 project-docs/BUG-PROPERTY-LEDGER.md（属性测试账本）。

输入：project-docs/bug-property-candidates.json（tools/bug_ledger_scan.py 产出）
人工维护：ALIASES（语义重复的候选归并）、COVERED（哪些规范条目已被属性测试锁定）、BUGS（属性详情）。
用法：python tools/bug_ledger_build.py
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CAND = ROOT / "project-docs" / "bug-property-candidates.json"
OUT = ROOT / "project-docs" / "BUG-PROPERTY-LEDGER.md"

# 语义重复：root changelog 的提炼行（1.8.2/1.8.1/1.7.1）与 project-docs/CHANGELOG.md 的详细条目说的是同一批 bug
ALIASES = {
    "C-090": "C-011", "C-091": "C-011", "C-092": "C-011",
    "C-093": "C-012", "C-094": "C-012", "C-097": "C-012",
    "C-095": "C-013", "C-096": "C-013",
    "C-098": "C-014", "C-099": "C-014",
    "C-100": "C-015", "C-101": "C-017", "C-102": "C-018",
}

# 规范条目 → 已锁定的属性 ID（test/property/prop-parsing.sh 的 prop_begin 标签）
COVERED = {
    "C-011": ["BUG-004", "BUG-006"],
    "C-021": ["BUG-005"],
    "C-036": ["BUG-005"],
    "C-043": ["BUG-006"],
    "C-003": ["BUG-007"],
    "C-024": ["BUG-008"],
    "C-059": ["BUG-001"],
    "C-060": ["BUG-003"],
}

SRC_PRIORITY = {"project-docs/CHANGELOG.md": 0, "changelog.md": 1}

# 属性详情（手写）：一句话 bug / 根因 / 修复点 / 测试 / 红绿证据
BUGS = [
    {
        "id": "BUG-001", "cand": "C-059", "ver": "1.0.1",
        "bug": "平台判定漏掉全部 sdm* 平台：匹配只写了 *sm*，sdm845 里没有 sm 子串，骁龙 845/710/660 被判 unknown",
        "cause": "xc_platform 的 case 模式缺 *sdm*（及 canoe/kaanapali）",
        "fix": "system/bin/xcam_common.sh:281（xc_platform 补 *sm*|*sdm*|*msm*|…|*kaanapali*）",
        "prop": "prop-parsing.sh prop_begin BUG-001：24 case —— 已知 sdm/sm/msm/mt/exynos 平台串、ro.hardware 兜底、ro.soc.model=Dimensity、ro.soc.manufacturer、随机 sdm/sm/msm/mt 串",
        "red": "变异：去掉 *sdm* 分支 → PROP-FAIL BUG-001 platform=[sdm845] expected=[qcom] actual=[unknown]",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-002", "cand": "（无候选：源码注释声明的历史坑，守卫性质）", "ver": "—",
        "bug": "xc_soc_series 世代标签映射顺序敏感：平台串互相包含，sdm845 会被 *sm* 吃成 8gen1",
        "cause": "case 按顺序匹配：更具体的老平台必须排在 sm* 兜底前",
        "fix": "system/bin/xcam_common.sh:289–323（295 sdm845|sdm845p|sda845 → qcom-845；319–321 兜底）",
        "prop": "prop-parsing.sh prop_begin BUG-002：52 case —— 31 个已知平台（sdm845→qcom-845 … mt6989→mtk-d9300）+ 18 个随机 sdm/sm/mt 未知兜底非空",
        "red": "变异：删掉 sdm845 精确分支 → PROP-FAIL BUG-002（sdm845 落 qcom-legacy ≠ qcom-845）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-003", "cand": "C-060", "ver": "1.0.1",
        "bug": "sensor 型号识别漏掉字母数字混合型号：正则只认纯数字后缀，S5KHM2 / S5KHM6 / OV50H / S5K3M3 / GC02M1 / SC201 匹配不上",
        "cause": "xc_sensor_pattern 的每组后缀写成 [0-9]{n} 而非 [A-Z0-9]{…}",
        "fix": "system/bin/xcam_common.sh:754（xc_sensor_pattern 六组后缀放宽为字母数字）",
        "prop": "prop-parsing.sh prop_begin BUG-003：50 case —— 36 个随机生成型号（S5K/IMX/OV/GC/SC/HI 六族）+ 8 个真实混合型号（S5KHM2…IMX766）+ 6 个无关串不得命中",
        "red": "变异：回退为纯数字后缀 → PROP-FAIL BUG-003（S5KHM2 抽不出）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-004", "cand": "C-011（+别名 C-090/C-091/C-092）", "ver": "1.8.2",
        "bug": "相机版本仍显示未知：版本字段解析不兼容 `=`/`:` 与分隔符后空白、前导空白",
        "cause": "xc_cam_field_value 只按单一分隔符切且不剥空白",
        "fix": "system/bin/xcam_common.sh:1170–1190（1177 剥前导空白；1179 剥第一个 [=:]；1182–1187 剥分隔符后空白；1188 取首 token）",
        "prop": "prop-parsing.sh prop_begin BUG-004：112 case —— versionName/versionCode × 11 种分隔符（=/:/带空白/tab）× 7 种前导（空/缩进/tab/干扰字段）× 随机版本串，另带尾部 minSdk=29 两轮",
        "red": "变异：删掉剥空白的 while 循环 → PROP-FAIL BUG-004（'versionName= v' 取到前导空格）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-005", "cand": "C-021、C-036", "ver": "1.5.3 / 1.5.2",
        "bug": "相机版本缓存把脏值当合法版本读回：含「未知」、非法字符、或与包名相同的占位版本（camver 把包名再念一遍）",
        "cause": "xc_cam_tuple_parse 早期只数两根竖线，不校验版本串",
        "fix": "system/bin/xcam_common.sh:1315–1328（1325 版本白名单 ''|未知|包名|[!0-9A-Za-z._-] 一律拒绝）",
        "prop": "prop-parsing.sh prop_begin BUG-005：83 case —— 20 个随机合法三元组必须通过并回填；11 个畸形/占位/包名冒充/缺竖线必须拒绝且 XC_CAM_VER 保持空",
        "red": "变异：版本名校验整条删掉 → PROP-FAIL BUG-005（com.miui.camera||290000 被接受；未知/非法字符/包名冒充同样被放行）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-006", "cand": "C-043（+C-011 同族）", "ver": "1.5.1 / 1.8.2",
        "bug": "版本名/版本号拼进状态行前未清洗：dumpsys 异常时可能抓到整段文本（展开进 printf 会 Argument list too long），null/Unknown/包名占位会进缓存",
        "cause": "直接展开 dumpsys 抓到的原始值",
        "fix": "system/bin/xcam_common.sh:1251–1256（取首行 → tr -cd '0-9A-Za-z._-' → cut -c1-64 → 占位表清空 → 等于包名清空）",
        "prop": "prop-parsing.sh prop_begin BUG-006：40 case —— 10 个随机含脏字符/超长版本名必须字符集合法且 ≤64；9 个占位值→空；70 位截到 64；versionCode=290000 取对",
        "red": "变异：去掉 tr 白名单 → PROP-FAIL BUG-006（脏字符进 _xcpf_vn）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-007", "cand": "C-003", "ver": "1.8.7",
        "bug": "相机版本缓存过期后可能重复探测；实时探测失败时不回退旧值（把可用版本变成「未知」）",
        "cause": "缓存过期路径没有 old 兜底；10 分钟内合法缓存才复用",
        "fix": "system/bin/xcam_common.sh:1335–1377（行 1355 age<600 复用；行 1371–1374 探测失败回退 _xccpc_old）",
        "prop": "prop-parsing.sh prop_begin BUG-007：8 case —— 3 轮随机旧三元组 + 过期 2h + 探测失败必须 rc=0 且原样返回旧值；探测成功必须返回新元组并写回缓存",
        "red": "变异：删掉回退 old 分支 → PROP-FAIL BUG-007（probe-fail 返回空/rc=1）",
        "kind": "A 解析型",
    },
    {
        "id": "BUG-008", "cand": "C-024", "ver": "1.5.2",
        "bug": "xc_stock_camera_pkgs 兜底正则把 xiaomi 拼成 xioami：ROM 改包名时按关键字找相机包漏掉 com.xiaomi.camera",
        "cause": "正则拼写错误",
        "fix": "system/bin/xcam_common.sh:350（grep -E 正则 xiaomi 拼写）",
        "prop": "prop-parsing.sh prop_begin BUG-008：9 case —— pm 列出 com.xiaomi.camera 的 6 种后缀（空/.cn/.global/.pad/.camera/.cn.rc）必须收进候选；com.miui.camera.gp 必须收；GoogleCamera 不得混入；固定列表始终含 com.xiaomi.camera",
        "red": "变异：xioami 拼回 → PROP-FAIL BUG-008（com.xiaomi.camera.cn 漏掉）",
        "kind": "A 解析型",
    },
]

NEW_GAPS = [
    ("NEW-001", "open（未修，另开 PRD）",
     "ro.soc.manufacturer=MediaTek（驼峰 T）→ xc_platform 返回 unknown；xc_platform 的 *[Mm]ediatek* 只认小写「mediatek」，现实取值多为 MediaTek",
     "system/bin/xcam_common.sh:275/282（xc_platform 的 mediatek 匹配）",
     "PROP-KNOWN-GAP NEW-001 seed=20261227 input=soc.manufacturer=MediaTek => unknown (want mtk)"),
    ("NEW-002", "open（未修，另开 PRD）",
     "versionName=N/A → 先过 tr 白名单删掉 '/' 变成 NA，占位表 [Nn][Uu][Ll][Ll]|…|N/A 不再命中 → 脏值 NA 进缓存/状态行",
     "system/bin/xcam_common.sh:1251–1255（xc_cam_pkg_fields：先清洗后判占位）",
     "PROP-KNOWN-GAP NEW-002 seed=20261227 input=versionName=N/A => _xcpf_vn=[NA] (want empty)"),
]


def norm(t):
    return re.sub(r"\s+", "", t.replace("**", ""))


def src_prio(c):
    return SRC_PRIORITY.get(c["source"], 2)


def main():
    if not CAND.exists():
        print("先跑 python tools/bug_ledger_scan.py", file=sys.stderr)
        return 2
    data = json.loads(CAND.read_text(encoding="utf-8"))
    cands = data["candidates"]
    by_id = {c["id"]: c for c in cands}

    # exact 去重
    groups = {}
    for c in cands:
        groups.setdefault(norm(c["text"]), []).append(c)

    canon = {}  # candidate id -> canonical candidate id
    for key, items in groups.items():
        main_c = min(items, key=lambda c: (src_prio(c), int(c["id"].split("-")[1])))
        cid = main_c["id"]
        cid = ALIASES.get(cid, cid)
        for it in items:
            canon[it["id"]] = cid

    # 规范条目
    entries = {}
    for c in cands:
        cid = canon[c["id"]]
        e = entries.setdefault(cid, {"cid": cid, "members": [], "text": "", "version": "", "source": ""})
        e["members"].append(c["id"])
    for e in entries.values():
        # 主条目：优先 project-docs/CHANGELOG.md 的详细条目
        mains = [by_id[m] for m in e["members"]]
        m0 = min(mains, key=lambda c: (src_prio(c), int(c["id"].split("-")[1])))
        e["text"] = m0["text"]
        e["version"] = m0["version"]
        e["source"] = m0["source"]
        e["line"] = m0["line"]

    # 排序：版本倒序（按数值），同版本按 canonical 编号
    def vkey(v):
        parts = []
        for p in str(v).split("."):
            try:
                parts.append(int(p))
            except ValueError:
                parts.append(0)
        return parts

    ordered = sorted(entries.values(), key=lambda e: (-vkey(e["version"])[0],) if False else (vkey(e["version"]), int(e["cid"].split("-")[1])), reverse=True)
    # 账本编号 B-001… 从最新版本起
    for i, e in enumerate(ordered, 1):
        e["lid"] = "B-%03d" % i

    covered_entries = [e for e in ordered if e["cid"] in COVERED]
    pending_entries = [e for e in ordered if e["cid"] not in COVERED]

    md = []
    md.append("# BUG → 属性测试账本\n")
    md.append("> 任务：PRD `project-docs/PRD-bug-property-tests-20261227.md` ——「把修过的每一个 bug 变成一个属性测试」。  ")
    md.append("> 自动生成：`python tools/bug_ledger_build.py`（`ALIASES`/`COVERED`/`BUGS` 在脚本里人工维护）。  ")
    md.append("> 候选池：`project-docs/BUG-PROPERTY-CANDIDATES.md`（`python tools/bug_ledger_scan.py` 自动扫出）。\n")
    md.append("## 覆盖率（截至 2026-12-27）\n")
    md.append("| 指标 | 数值 |")
    md.append("|---|---|")
    md.append(f"| 原始候选条目（changelog 修复类 bullet） | {len(cands)} |")
    md.append(f"| 精确重复归并后（normalized 文本相同） | {len(groups)} |")
    md.append(f"| 语义别名再归并后（规范条目，账本 B-001…B-{len(ordered):03d}） | {len(ordered)} |")
    md.append(f"| **已 covered-new（新增属性测试锁定）** | **{len(covered_entries)}** |")
    md.append(f"| pending（待补属性 / 待分类） | {len(pending_entries)} |")
    md.append(f"| 新增守卫（无候选，源码注释声明的历史坑） | 1（BUG-002） |")
    md.append(f"| 属性测试挖出的新缺口（未修） | {len(NEW_GAPS)}（NEW-001/NEW-002） |")
    md.append("")
    md.append("状态图例：`covered-new` = 本次新增属性测试锁定；`covered-existing` = 既有手写门禁已锁；`manual-only` = 只能人工/真机验；`obsolete` = 代码已删；`pending` = 未做（按 Phase 1 解析型 → Phase 2 状态机型 → Phase 3 数值/渲染型 补）。\n")

    md.append("## 已覆盖（covered-new，8 条规范条目 / 8 条属性 + 1 条守卫）\n")
    md.append("全部在 `test/property/prop-parsing.sh`（A 类解析型）；变异验证见 `project-docs/bug-property-red-evidence.txt`。\n")
    md.append("| 属性 ID | 账本 | 首修 | 一句话 bug | 根因 | 修复点（file:line） | 属性（固定种子生成器） | 红-绿（定向变异必红） |")
    md.append("|---|---|---|---|---|---|---|---|")
    lid_of = {e["cid"]: e["lid"] for e in ordered}
    for b in BUGS:
        c = b["cand"].split("（")[0].strip()
        cids = [x.strip() for x in re.split("[、,，/]", c) if x.strip().startswith("C-")]
        lid = " / ".join(lid_of.get(x, "?") for x in cids) if cids else "—（守卫，不占候选）"
        md.append("| **%s** | %s | %s | %s | %s | %s | %s | %s |" % (
            b["id"], lid, b["ver"], b["bug"], b["cause"], b["fix"], b["prop"], b["red"]))
    md.append("")

    md.append("## 新发现缺口（属性测试挖出，未修；按 PRD 只记账、另开 PRD）\n")
    md.append("| 缺口 | 状态 | 现象 | 位置 | 证据 |")
    md.append("|---|---|---|---|---|")
    for gid, st, sym, loc, ev in NEW_GAPS:
        md.append(f"| {gid} | {st} | {sym} | {loc} | `{ev}` |")
    md.append("")
    md.append("性质测试对这两条用 `PROP-KNOWN-GAP <缺口ID>` 单独打印、不计失败（门禁不红但每次都会提示），修好后应删除对应 known-gap 分支并改成正常断言。\n")

    md.append("## 规范条目表（B-001 起，全量）\n")
    md.append("| 账本 | 首修版本 | 状态 | 属性 | 一句话 bug（changelog 原文） | 归并进来的候选 |")
    md.append("|---|---|---|---|---|---|")
    for e in ordered:
        if e["cid"] in COVERED:
            st = "covered-new"
            bug_ids = ", ".join(COVERED[e["cid"]])
        else:
            st = "pending"
            bug_ids = ""
        text = e["text"].replace("|", "\\|").replace("\n", " ")
        if len(text) > 130:
            text = text[:130] + "…"
        members = ", ".join(e["members"])
        md.append(f"| {e['lid']} | {e['version']} | {st} | {bug_ids} | {text} | {members} |")
    md.append("")
    md.append("## 复核方式\n")
    md.append("```")
    md.append("python tools/bug_ledger_scan.py        # 重扫 changelog → candidates.json / .md")
    md.append("python tools/bug_ledger_build.py        # 重建本账本")
    md.append("bash test/property/run-property.sh      # 属性测试门（默认 seed=20261227）")
    md.append("python test/property/red-check.py       # 定向变异红验证（约 6 分钟，产出 red-evidence）")
    md.append("XCAM_PROP_SEED=12345 bash test/property/run-property.sh   # 换种子复跑")
    md.append("```")
    md.append("")

    OUT.write_text("\n".join(md), encoding="utf-8")
    print("ledger entries:", len(ordered), "covered:", len(covered_entries), "pending:", len(pending_entries))
    print("wrote", OUT)
    return 0


if __name__ == "__main__":
    sys.exit(main())
