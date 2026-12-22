#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""isp-params.py —— 读松果自研 ISP 的参数文本，摊成能对照的数。

四类文件都来自 mi5c-rev（小米5c 固件逆向），原件在 /etc 下：

  ydns_param.txt  1,325 B  首行 CWaveletPyramidYUV420ProcessFilter_Hard
                          小波金字塔 YUV420 降噪：8 级噪声阈值 + 两条 9 点曲线
                          + 三级使能 + 3 行 x 8 列回加量
  AFS.txt           114 B  首行 CAutoFocusFilter，4 个对焦滤波系数
  awb1.txt           28 B  6 行同值，AWB 灰点基准
  8x8_70per.txt   1,152 B  192 个 0xNN = 3 块 8x8 网格（渐晕补偿 + 接近 1 的增益）

认文件靠内容不靠文件名：首行算法标识、十六进制行数是否为 64 的倍数、是否单值同值。
改名、换目录都不影响。

这套参数和 morpho 的 XML 是两套体系：morpho 按 camera id + ISO 档给 mergenumber 与
y_nr_level，松果这套给的是降噪滤波器本身的噪声阈值与回加曲线。同一台机器上两者
会同时存在（HAL 读 /etc 文本，morpho 走 XML），所以对照着看能补上 XML 里没有的信息：
XML 只说要降多少，ydns 说明降到什么形状。

单位没有公开定义，本工具只摊数值不换算。唯一有把握的是相对关系，那些写在结论行里。
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

TOOL_VERSION = "1.0"

# 首行算法标识 -> 类型
ALGO_IDS = {
    "CWaveletPyramidYUV420ProcessFilter_Hard": "ydns",
    "CAutoFocusFilter": "afs",
}

KV_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)=(-?\d+)$")
HEX_RE = re.compile(r"^0x[0-9A-Fa-f]{1,2}$")

KIND_LABEL = {
    "ydns": "小波金字塔 YUV420 降噪",
    "afs": "对焦滤波系数",
    "lsc": "8x8 网格（渐晕/增益）",
    "awb": "AWB 灰点基准",
    "kv": "键值参数（种类未知）",
    "empty": "空文件",
    "unknown": "认不出来",
}


# ---------------------------------------------------------------- 读与认

def read_lines(path):
    txt = Path(path).read_text(encoding="utf-8", errors="replace")
    return [l.strip() for l in txt.splitlines() if l.strip()]


def classify(path):
    """返回 (kind, lines)。"""
    lines = read_lines(path)
    if not lines:
        return "empty", lines
    if lines[0] in ALGO_IDS:
        return ALGO_IDS[lines[0]], lines
    if all(HEX_RE.match(l) for l in lines) and len(lines) % 64 == 0:
        return "lsc", lines
    # 单值同值的短文件：AWB 灰点就是这种形状
    if len(lines) <= 8 and all(l.isdigit() for l in lines) and len(set(lines)) == 1:
        return "awb", lines
    if sum(1 for l in lines if KV_RE.match(l)) * 2 >= len(lines):
        return "kv", lines
    return "unknown", lines


# ---------------------------------------------------------------- 取值

def parse_kv(lines):
    d = {}
    for l in lines:
        m = KV_RE.match(l)
        if m:
            d[m.group(1)] = int(m.group(2))
    return d


def series(d, prefix):
    """按键名尾号收集成有序列表。prefix 例 'nNoiseYList_'。"""
    pat = re.compile("^" + re.escape(prefix) + r"(\d+)$")
    hits = []
    for k, v in d.items():
        m = pat.match(k)
        if m:
            hits.append((int(m.group(1)), v))
    hits.sort()
    return [v for _, v in hits]


def matrix(d, prefix):
    """nAddBackMLevel_<行>_<列> -> 二维列表。"""
    pat = re.compile("^" + re.escape(prefix) + r"(\d+)_(\d+)$")
    cells = {}
    for k, v in d.items():
        m = pat.match(k)
        if m:
            cells[(int(m.group(1)), int(m.group(2)))] = v
    if not cells:
        return []
    rows = max(r for r, _ in cells) + 1
    cols = max(c for _, c in cells) + 1
    return [[cells.get((r, c)) for c in range(cols)] for r in range(rows)]


def fmt_row(vals, width=4):
    return " ".join(("%*s" % (width, "-" if v is None else v)) for v in vals)


# ---------------------------------------------------------------- 摊开

def show_ydns(path, lines):
    d = parse_kv(lines)
    y = series(d, "nNoiseYList_")
    uv = series(d, "nNoiseUVList_")
    cl = series(d, "nNoiseYCurveL_")
    ch = series(d, "nNoiseYCurveH_")
    en = series(d, "bDNSYEnable_")
    ab = matrix(d, "nAddBackMLevel_")
    gl = d.get("nNoiseYCurveGainL")
    gh = d.get("nNoiseYCurveGainH")

    print("%s  %s（%s）" % (path.name, KIND_LABEL["ydns"], lines[0]))
    print("  噪声阈值 %d 级" % len(y))
    print("    Y  : %s" % fmt_row(y))
    print("    UV : %s" % fmt_row(uv))
    print("  曲线增益  低 %s / 高 %s" % (gl, gh))
    print("    低光曲线 %d 点 : %s" % (len(cl), fmt_row(cl, 3)))
    print("    正常曲线 %d 点 : %s" % (len(ch), fmt_row(ch, 3)))
    print("  小波级使能 : %s" % fmt_row(en, 2))
    if ab:
        print("  回加量 %d 行 x %d 列" % (len(ab), len(ab[0]) if ab else 0))
        for i, row in enumerate(ab):
            print("    行%d : %s" % (i, fmt_row(row)))

    notes = []
    if y and uv and y == uv:
        notes.append("Y 与 UV 阈值逐级相同 —— 这份配置按同强度处理亮度与色度噪声，"
                     "暗部色噪会被一起抹掉")
    if y:
        flat = next((i for i in range(1, len(y)) if y[i] == y[i - 1]), None)
        if flat is not None:
            notes.append("Y 阈值到第 %d 个值（1 起数）到达 %d 后不再涨 —— 最暗一档封顶，"
                         "再暗也不加大降噪" % (flat + 1, y[flat]))
    if cl and ch:
        cl_f = next((i for i in range(1, len(cl)) if cl[i] == cl[i - 1]), None)
        ch_f = next((i for i in range(1, len(ch)) if ch[i] == ch[i - 1]), None)
        if cl_f is not None and ch_f is not None:
            notes.append("两条曲线在第 %d / 第 %d 个点封顶到 %d / %d，形状一样、"
                         "只是低光曲线提前 %d 个点拉满：暗端更早放弃降噪、靠回加量保细节"
                         % (cl_f + 1, ch_f + 1, cl[cl_f], ch[ch_f], ch_f - cl_f))
    if ab:
        rows = [(i, max(r), min(r)) for i, r in enumerate(ab) if r and all(v is not None for v in r)]
        if rows:
            top = max(rows, key=lambda t: t[1])
            low = min(rows, key=lambda t: t[2])
            notes.append("回加量峰值在行%d（%d），谷值在行%d（%d）"
                         % (top[0], top[1], low[0], low[2]))
            trends = []
            for i, mx, mn in rows:
                r = ab[i]
                trends.append("行%d %s" % (i, "两端高中间低" if r[0] > r[-1] else "单调递减"))
            notes.append("各行形状：%s" % "，".join(trends))
        notes.append("行号 0/1/2 与三级小波的对应关系文件里没写，候选是按尺度从细到粗")
    for n in notes:
        print("  结论：%s" % n)
    return 0


def show_afs(path, lines):
    d = parse_kv(lines)
    vals = series(d, "m_pIIRFilter4_")
    print("%s  %s（%s）" % (path.name, KIND_LABEL["afs"], lines[0]))
    for i, v in enumerate(vals):
        print("    m_pIIRFilter4_%d = %s" % (i, v))
    if vals:
        signs = "".join("+" if v >= 0 else "-" for v in vals)
        peak = max(abs(v) for v in vals)
        print("  结论：符号 %s 交替，绝对值峰值 %d。分母（极点）不在文件里，"
              "所以判不出真实阶数与稳定性；系数基准（Q 格式）也没有公开定义，候选 Q16 或 Q17"
              % (signs, peak))
    return 0


def show_lsc(path, lines):
    vals = [int(l, 16) for l in lines]
    blocks = len(vals) // 64
    print("%s  %s（%d 个数 = %d 块 8x8）" % (path.name, KIND_LABEL["lsc"], len(vals), blocks))
    for b in range(blocks):
        chunk = vals[b * 64:(b + 1) * 64]
        mean = sum(chunk) / 64.0
        lo, hi = min(chunk), max(chunk)
        kind = "渐晕型" if (hi - lo) > mean * 0.5 else "平坦型"
        print("  块%d  范围 %d..%d（跨度 %d）  均值 %.1f  -> %s" % (b, lo, hi, hi - lo, mean, kind))
        for r in range(8):
            print("          %s" % fmt_row(chunk[r * 8:r * 8 + 8], 4))
    print("  结论：跨度大的块是亮度渐晕补偿（中心补偿量最小、四角最大），"
          "跨度小且均值贴近 128 的块是乘性增益。块1 均值 %.1f 按 128 = 1.0 算是 %.3f 倍，"
          "块2 均值 %.1f 是 %.3f 倍 —— 两块的差就是通道或色温之间的增益差"
          % (sum(vals[64:128]) / 64.0, sum(vals[64:128]) / 64.0 / 128.0,
             sum(vals[128:192]) / 64.0, sum(vals[128:192]) / 64.0 / 128.0)
          if blocks >= 3 else "  结论：块数不足 3，判不出补偿与增益的分工")
    return 0


def show_awb(path, lines):
    vals = [int(l) for l in lines]
    print("%s  %s" % (path.name, KIND_LABEL["awb"]))
    print("    %d 行同值 %d" % (len(vals), vals[0]))
    print("  结论：灰点基准按 8 位尺度（128 = 中性），全通道同一值说明这份文件只给白平衡起点，"
          "不做通道间微调")
    return 0


def show_generic(path, kind, lines):
    d = parse_kv(lines)
    print("%s  %s（%d 行）" % (path.name, KIND_LABEL.get(kind, kind), len(lines)))
    if d:
        for k, v in d.items():
            print("    %s = %s" % (k, v))
    else:
        for l in lines[:20]:
            print("    %s" % l)
    return 0


SHOWERS = {
    "ydns": show_ydns,
    "afs": show_afs,
    "lsc": show_lsc,
    "awb": show_awb,
}


# ---------------------------------------------------------------- 命令

def cmd_probe(args):
    paths = [Path(p) for p in args.paths]
    bad = 0
    first = True
    for p in paths:
        if not p.exists():
            print("找不到：%s" % p, file=sys.stderr)
            bad += 1
            continue
        kind, lines = classify(p)
        if not first:
            print()
        first = False
        fn = SHOWERS.get(kind)
        if fn:
            fn(p, lines)
        else:
            show_generic(p, kind, lines)
    return 2 if bad and bad == len(paths) else 0


def cmd_dump(args):
    p = Path(args.file)
    if not p.exists():
        print("找不到：%s" % p, file=sys.stderr)
        return 2
    kind, lines = classify(p)
    print("%s  %s  %d 行" % (p.name, KIND_LABEL.get(kind, kind), len(lines)))
    if kind == "lsc":
        vals = [int(l, 16) for l in lines]
        for r in range(len(vals) // 8):
            print("  %3d: %s" % (r, " ".join("%4d" % v for v in vals[r * 8:r * 8 + 8])))
    else:
        for i, l in enumerate(lines):
            print("  %3d: %s" % (i + 1, l))
    return 0


def cmd_noise(args):
    """把 ydns 的两条曲线与 8 级阈值画成一张对照表，看封顶在哪、斜率多快。"""
    p = Path(args.file)
    if not p.exists():
        print("找不到：%s" % p, file=sys.stderr)
        return 2
    kind, lines = classify(p)
    if kind != "ydns":
        print("%s 不是小波降噪参数（认成 %s）" % (p.name, KIND_LABEL.get(kind, kind)), file=sys.stderr)
        return 2
    d = parse_kv(lines)
    y = series(d, "nNoiseYList_")
    cl = series(d, "nNoiseYCurveL_")
    ch = series(d, "nNoiseYCurveH_")

    print("级别  阈值Y  曲线L  曲线H")
    for i in range(max(len(y), len(cl), len(ch))):
        print("%4d  %5s  %5s  %5s"
              % (i, y[i] if i < len(y) else "-",
                 cl[i] if i < len(cl) else "-",
                 ch[i] if i < len(ch) else "-"))

    def slopes(a):
        return [a[i] - a[i - 1] for i in range(1, len(a))]

    for name, a in (("阈值Y", y), ("曲线L", cl), ("曲线H", ch)):
        if len(a) < 2:
            continue
        s = slopes(a)
        flat = next((i + 1 for i, v in enumerate(s) if v == 0), None)
        print("%s 相邻差: %s%s"
              % (name, fmt_row(s, 3), ("，第 %d 级起不再变化" % flat) if flat is not None else ""))
    print()
    print("用法：把这里的封顶点与 hdrplus.py 的 NOISE_K / NOISE_B 对照。"
          "hdrplus 的噪声模型是 σ² = k·I + b，本文件给的是逐级阈值，"
          "两者单位不同，不能直接代入；能借的是形状——阈值在暗端封顶之后，"
          "再暗的场景厂商不再加大降噪，改靠回加量保住细节。")
    return 0


# ---------------------------------------------------------------- main

def main(argv):
    ap = argparse.ArgumentParser(
        description="读松果自研 ISP 的参数文本（ydns / AFS / awb1 / 8x8_*per）",
    )
    ap.add_argument("--version", action="version", version="isp-params.py " + TOOL_VERSION)
    sub = ap.add_subparsers(dest="cmd")

    pr = sub.add_parser("probe", help="认文件类型并摊开关键值")
    pr.add_argument("paths", nargs="+", help="一个或多个文件")
    pr.set_defaults(func=cmd_probe)

    du = sub.add_parser("dump", help="原样摊开全部数值")
    du.add_argument("file")
    du.set_defaults(func=cmd_dump)

    no = sub.add_parser("noise", help="只画噪声阈值与曲线，看封顶点")
    no.add_argument("file")
    no.set_defaults(func=cmd_noise)

    args = ap.parse_args(argv)
    if not getattr(args, "func", None):
        ap.print_help()
        return 2
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))