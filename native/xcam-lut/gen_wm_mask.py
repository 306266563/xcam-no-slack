#!/usr/bin/env python3
"""把 webroot/assets/leica-mark.svg 栅格化成 C 头文件 wm_mask.h（xcam-lut 水印用）。

不需要 Pillow / numpy / 任何第三方库：只用标准库，所以 Android 主机以外的机器也能重现。

算法:
  * 读 SVG：红圆 <circle>（fill #e30613）与白色 LEICA 字标 <path>（fill #fff, fill-rule=evenodd）。
  * 画布 viewBox 归一化到 256x256 像素，每像素再分 4x4=16 个子采样点（point-in-polygon / point-in-circle）。
  * 覆盖比例 = 子采样命中数 / 16，量化到 8-bit: round(n * 255 / 16)。
  * 输出两张 256x256 的 8-bit 蒙版：
      XCAM_WM_RED   —— 红色圆盘覆盖率
      XCAM_WM_WHITE —— 白色 LEICA 字标覆盖率（运行期叠在红层上）
    运行时对蒙版做双线性缩放，实现任意直径的红标并带抗锯齿边缘。

用法:
  python native/xcam-lut/gen_wm_mask.py                 # 写 native/xcam-lut/wm_mask.h
  python native/xcam-lut/gen_wm_mask.py --check         # 只核对现有 wm_mask.h 是否与 SVG 一致
"""
import argparse
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SVG = ROOT / "webroot" / "assets" / "leica-mark.svg"
OUT = HERE / "wm_mask.h"
SIDE = 256
SUPERSAMPLE = 4
VIEWBOX = 100.0


def parse_svg(text):
    """返回 (circle=(cx, cy, r) 或 None, polygons=[[(x, y), ...], ...])。"""
    circle = None
    for m in re.finditer(r"<circle\b([^>]*)>", text):
        attrs = dict(re.findall(r'([\w:-]+)\s*=\s*"([^"]*)"', m.group(1)))
        fill = attrs.get("fill", "").strip().lower()
        if fill in ("#e30613", "rgb(227,6,19)"):
            circle = (float(attrs["cx"]), float(attrs["cy"]), float(attrs["r"]))
            break
    if circle is None:
        raise SystemExit("SVG 里找不到 fill=#e30613 的红圆")

    polygons = []
    for m in re.finditer(r"<path\b([^>]*)>", text):
        raw = m.group(1)
        attrs = dict(re.findall(r'([\w:-]+)\s*=\s*"([^"]*)"', raw))
        fill = attrs.get("fill", "").strip().lower()
        rule = attrs.get("fill-rule", "nonzero").strip().lower()
        if fill not in ("#fff", "#ffffff", "white") or "d" not in attrs:
            continue
        if rule != "evenodd":
            raise SystemExit("白色字标 path 不是 fill-rule=evenodd，本脚本只实现偶奇规则")
        polygons.extend(parse_path_d(attrs["d"]))
    if not polygons:
        raise SystemExit("SVG 里找不到 fill=#fff 的字标 path")
    return circle, polygons


def parse_path_d(d):
    """解析 SVG path 的 M/m L/l H/h V/v Z/z，返回绝对坐标顶点列表。"""
    tokens = re.findall(r"[MmLlHhVvZz]|[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?", d)
    subpaths = []
    cur = None
    x = y = 0.0
    sx = sy = 0.0
    i = 0
    cmd = None
    while i < len(tokens):
        t = tokens[i]
        if t.isalpha():
            cmd = t
            i += 1
            if cmd in "Zz":
                if cur is not None and len(cur) > 1:
                    if cur[-1] == cur[0]:
                        cur.pop()
                    subpaths.append(cur)
                cur = None
                x, y = sx, sy
                continue
        elif cmd is None:
            raise SystemExit("path d 以数字开头，缺少命令")
        elif cmd in "Mm":
            cmd = "L" if cmd == "M" else "l"
        if cmd in "MmLl":
            if i + 1 >= len(tokens):
                raise SystemExit("path d 坐标不完整")
            nx, ny = float(tokens[i]), float(tokens[i + 1])
            i += 2
            if cmd in "ml":
                nx, ny = x + nx, y + ny
            x, y = nx, ny
            if cur is None:
                cur = [(x, y)]
                sx, sy = x, y
            else:
                cur.append((x, y))
            if cmd in "Mm":
                cmd = "L" if cmd == "M" else "l"
        elif cmd in "Hh":
            nx = float(tokens[i])
            i += 1
            x = nx if cmd == "H" else x + nx
            cur.append((x, y))
        elif cmd in "Vv":
            ny = float(tokens[i])
            i += 1
            y = ny if cmd == "V" else y + ny
            cur.append((x, y))
        else:
            raise SystemExit("不支持的 path 命令: " + cmd)
    if cur is not None and len(cur) > 1:
        subpaths.append(cur)
    return subpaths


def in_circle(cx, cy, r, px, py):
    dx = px - cx
    dy = py - cy
    return dx * dx + dy * dy <= r * r


def in_polygons(polygons, px, py):
    """偶奇规则：跨所有子路径统计射线交叉次数（逐点参考实现，脚本主流程改用扫描线）。"""
    crossings = 0
    for pts in polygons:
        n = len(pts)
        for k in range(n):
            x1, y1 = pts[k]
            x2, y2 = pts[(k + 1) % n]
            if (y1 > py) != (y2 > py):
                xx = x1 + (py - y1) * (x2 - x1) / (y2 - y1)
                if xx > px:
                    crossings += 1
    return (crossings & 1) == 1


def scanline_edges(polygons):
    edges = []
    for pts in polygons:
        n = len(pts)
        for k in range(n):
            x1, y1 = pts[k]
            x2, y2 = pts[(k + 1) % n]
            if y1 != y2:
                edges.append((x1, y1, x2, y2))
    return edges


def rasterize_white(polygons):
    """偶奇扫描线：在 256*4 = 1024 的采样网格上逐行填充，再 4x4 盒式缩到 256。"""
    grid = SIDE * SUPERSAMPLE
    step = VIEWBOX / grid
    edges = scanline_edges(polygons)
    bits = bytearray(grid * grid)
    ymin = min(min(p[1] for p in pts) for pts in polygons)
    ymax = max(max(p[1] for p in pts) for pts in polygons)
    r0 = max(0, int(ymin / step))
    r1 = min(grid, int(ymax / step) + 1)
    for row in range(r0, r1):
        y = (row + 0.5) * step
        xs = []
        for (x1, y1, x2, y2) in edges:
            if (y1 > y) != (y2 > y):
                xs.append(x1 + (y - y1) * (x2 - x1) / (y2 - y1))
        xs.sort()
        base = row * grid
        for k in range(0, len(xs) - 1, 2):
            # 采样列 col 的中心 (col+0.5)*step 落在 [xs[k], xs[k+1]) 内
            c0 = int(xs[k] / step - 0.5) + 1
            if c0 < 0:
                c0 = 0
            # 起点修正：如果 ceil 装得下就再退一格（浮点稳妥起见核对一次）
            while c0 > 0 and (c0 - 1 + 0.5) * step >= xs[k]:
                c0 -= 1
            while c0 < grid and (c0 + 0.5) * step < xs[k]:
                c0 += 1
            c1 = c0
            # 结束时用 ceil(xb/step - 0.5) 的近似：向后推进直到中心越过 xs[k+1]
            est = int(xs[k + 1] / step - 0.5) + 1
            if est < c1:
                est = c1
            if est > grid:
                est = grid
            while est > c1 and (est - 1 + 0.5) * step >= xs[k + 1]:
                est -= 1
            while est < grid and (est + 0.5) * step < xs[k + 1]:
                est += 1
            if est > c1:
                bits[base + c0:base + est] = b"\x01" * (est - c0)
    white = bytearray(SIDE * SIDE)
    sub = SUPERSAMPLE
    total = sub * sub
    for py in range(SIDE):
        for px in range(SIDE):
            n = 0
            for dy in range(sub):
                off = (py * sub + dy) * grid + px * sub
                n += sum(bits[off:off + sub])
            white[py * SIDE + px] = (n * 255 + total // 2) // total
    return white


def rasterize_red(circle):
    cx, cy, r = circle
    sub = SUPERSAMPLE
    total = sub * sub
    red = bytearray(SIDE * SIDE)
    step = VIEWBOX / SIDE
    offsets = [(i + 0.5) / sub for i in range(sub)]
    for py in range(SIDE):
        oy = py * step
        for px in range(SIDE):
            ox = px * step
            n = 0
            for oy_i in offsets:
                vy = oy + oy_i * step
                for ox_i in offsets:
                    if in_circle(cx, cy, r, ox + ox_i * step, vy):
                        n += 1
            red[py * SIDE + px] = (n * 255 + total // 2) // total
    return red


def rasterize(circle, polygons):
    return rasterize_red(circle), rasterize_white(polygons)


def format_array(name, data):
    lines = ["static const unsigned char %s[XCAM_WM_MASK_SIDE * XCAM_WM_MASK_SIDE] = {" % name]
    per = 24
    for i in range(0, len(data), per):
        chunk = data[i:i + per]
        lines.append("    " + ",".join(str(v) for v in chunk) + ",")
    lines.append("};")
    return "\n".join(lines)


def build_header(red, white):
    parts = [
        "/* 自动生成，请勿手改：python native/xcam-lut/gen_wm_mask.py",
        " * 源: webroot/assets/leica-mark.svg（viewBox 0 0 100 100，红圆 #e30613 + 白色 evenodd 字标 path）",
        " * 256x256、4x4 超采样、8-bit 覆盖率；运行期双线性缩放。 */",
        "#ifndef XCAM_WM_MASK_H",
        "#define XCAM_WM_MASK_H",
        "",
        "#define XCAM_WM_MASK_SIDE 256",
        "",
        format_array("XCAM_WM_RED", red),
        "",
        format_array("XCAM_WM_WHITE", white),
        "",
        "#endif /* XCAM_WM_MASK_H */",
        "",
    ]
    return "\n".join(parts)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="只核对现有 wm_mask.h 是否与 SVG 一致")
    a = ap.parse_args()
    circle, polygons = parse_svg(SVG.read_text(encoding="utf-8"))
    red, white = rasterize(circle, polygons)
    header = build_header(red, white)
    if a.check:
        cur = OUT.read_text(encoding="utf-8") if OUT.is_file() else ""
        if cur == header:
            print("wm_mask.h 与 SVG 一致")
            return 0
        print("wm_mask.h 已过期：请重新运行 gen_wm_mask.py")
        return 1
    OUT.write_text(header, encoding="utf-8", newline="\n")
    nz_red = sum(1 for v in red if v)
    nz_white = sum(1 for v in white if v)
    print(f"已写 {OUT.name}: red 非零 {nz_red} 像素, white 非零 {nz_white} 像素")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
