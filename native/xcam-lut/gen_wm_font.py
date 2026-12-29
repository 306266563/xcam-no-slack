#!/usr/bin/env python3
"""生成 xcam-lut 内嵌的 20px 灰度 ASCII 字库（wm_font.h）。

源字形：Pillow 自带的 Aileron Regular（ImageFont.load_default(size=20)，Pillow >= 10.1 内置），
不依赖系统字体。v1.8.13 起从 1-bit 8x16 小点阵换成 25 行 × 20 列的 8-bit 灰度字：
每个字形按自己的 advance 前进（比例字体），`°` 单独存一份（UTF-8 0xC2 0xB0 两个字节）。
行 0..24 对应文字框 25 像素高，第 20 行上沿是基线。

用法:
  python native/xcam-lut/gen_wm_font.py             # 写 wm_font.h + build/wm-font-preview.png
  python native/xcam-lut/gen_wm_font.py --check     # 只核对 wm_font.h
"""
import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
OUT = HERE / "wm_font.h"
PREVIEW = HERE / "build" / "wm-font-preview.png"
FIRST, LAST = 0x20, 0x7E
FONT_SIZE = 20
DEG = 0xB0


def render_glyph(font, ch, cell_w, cell_h, baseline):
    """返回 (advance, rows)：rows 是 cell_h 行 × cell_w 列的 0..255 覆盖度。

    以 pen 为 x=0 绘制：字形包围盒伸到 pen 左侧的像素（例如 '/' 的 1 像素）会被裁掉。
    """
    if ch == 0x20:
        adv = max(1, int(round(font.getlength(" "))))
        return adv, [[0] * cell_w for _ in range(cell_h)]
    adv = int(round(font.getlength(chr(ch))))
    if adv < 1:
        adv = 1
    if adv > cell_w:
        raise SystemExit(f"字形 {chr(ch)!r} advance {adv} 超过格宽 {cell_w}")
    im = Image.new("L", (cell_w, cell_h + 8), 0)
    ImageDraw.Draw(im).text((0, baseline + 4), chr(ch), font=font, fill=255, anchor="ls")
    im = im.crop((0, 4, cell_w, 4 + cell_h))
    bbox = im.getbbox()
    if bbox and bbox[2] > cell_w:
        raise SystemExit(f"字形 {chr(ch)!r} 右缘 {bbox[2]} 超过格宽 {cell_w}")
    px = im.load()
    rows = [[px[x, y] for x in range(cell_w)] for y in range(cell_h)]
    return adv, rows


def build(font):
    ascent, descent = font.getmetrics()
    cell_h = ascent + descent
    cell_w = max(
        max(1, int(round(font.getlength(chr(c))))) for c in range(FIRST, LAST + 1)
    )
    if cell_w < 1 or cell_h < 1:
        raise SystemExit("字体度量异常")
    glyphs = {}
    for ch in range(FIRST, LAST + 1):
        glyphs[ch] = render_glyph(font, ch, cell_w, cell_h, ascent)
    deg_adv, deg_rows = render_glyph(font, DEG, cell_w, cell_h, ascent)
    return {
        "cell_w": cell_w,
        "cell_h": cell_h,
        "baseline": ascent,
        "glyphs": glyphs,
        "deg_adv": deg_adv,
        "deg_rows": deg_rows,
    }


def _rows_literal(rows):
    return "\n".join(
        "    {" + ",".join("0x%02X" % v for v in row) + "}," for row in rows
    )


def build_header(d):
    cell_w, cell_h = d["cell_w"], d["cell_h"]
    out = [
        "/* 自动生成，请勿手改：python native/xcam-lut/gen_wm_font.py",
        " * ASCII 0x20..0x7E + 度数符号，Pillow 内置 Aileron Regular size=%d；" % FONT_SIZE,
        " * 字框 %d 行 × %d 列（8-bit 覆盖度），第 %d 行上沿是基线；advance 比例字宽。" % (cell_h, cell_w, d["baseline"]),
        " * 每字节一个像素（0..255），行优先。 */",
        "#ifndef XCAM_WM_FONT_INCLUDED",
        "#define XCAM_WM_FONT_INCLUDED",
        "",
        "#define XCAM_WM_FONT_FIRST 0x%02X" % FIRST,
        "#define XCAM_WM_FONT_LAST 0x%02X" % LAST,
        "#define XCAM_WM_FONT_W %d" % cell_w,
        "#define XCAM_WM_FONT_H %d" % cell_h,
        "",
        "static const unsigned char XCAM_WM_FONT_ADV[XCAM_WM_FONT_LAST - XCAM_WM_FONT_FIRST + 1] = {",
    ]
    advs = [d["glyphs"][ch][0] for ch in range(FIRST, LAST + 1)]
    for i in range(0, len(advs), 16):
        out.append("    " + ",".join("%d" % v for v in advs[i : i + 16]) + ",")
    out.append("};")
    out.append("")
    out.append("static const unsigned char XCAM_WM_FONT[XCAM_WM_FONT_LAST - XCAM_WM_FONT_FIRST + 1][XCAM_WM_FONT_H][XCAM_WM_FONT_W] = {")
    for ch in range(FIRST, LAST + 1):
        label = "space" if ch == 0x20 else chr(ch)
        out.append("  { /* %s */" % label.replace("*/", "* /"))
        out.append(_rows_literal(d["glyphs"][ch][1]))
        out.append("  },")
    out.append("};")
    out.append("")
    out.append("/* 度数符号 U+00B0（UTF-8 C2 B0） */")
    out.append("#define XCAM_WM_FONT_DEGREE_ADV %d" % d["deg_adv"])
    out.append("static const unsigned char XCAM_WM_FONT_DEGREE_GLYPH[XCAM_WM_FONT_H][XCAM_WM_FONT_W] = {")
    out.append(_rows_literal(d["deg_rows"]))
    out.append("};")
    out.append("")
    out.append("#endif /* XCAM_WM_FONT_INCLUDED */")
    out.append("")
    return "\n".join(out)


def write_preview(d, path):
    cell_w, cell_h = d["cell_w"], d["cell_h"]
    samples = [
        "0123456789 ABC xyz",
        "22041216C",
        "23mm f/1.88 1/20s ISO1222",
        "2026.12.28 19:48",
        "31.694783\u00b0N 120.727367\u00b0E",
        "LEICA CAMERA GERMANY @MWm",
    ]

    def glyph_for(ch):
        if ord(ch) == DEG:
            return d["deg_adv"], d["deg_rows"]
        return d["glyphs"].get(ord(ch), d["glyphs"][ord("?")])

    rows_n = len(samples)
    W = 24 + 12 * 30
    H = 12 + rows_n * (cell_h + 8)
    im = Image.new("L", (W, H), 0)
    px = im.load()
    for r, line in enumerate(samples):
        pen = 12
        top = 8 + r * (cell_h + 8)
        for ch in line:
            adv, rows = glyph_for(ch)
            for y in range(cell_h):
                for x in range(min(cell_w, adv + 2)):
                    v = rows[y][x]
                    if v:
                        px[pen + x, top + y] = v
            pen += adv
    im.save(path)


def load_builtin_font():
    try:
        return ImageFont.load_default(size=FONT_SIZE)
    except Exception as e:  # noqa: BLE001
        raise SystemExit("当前 Pillow 不支持 load_default(size=)（需要 >= 10.1）: %s" % e)


def load_system_bold():
    """体系粗体（Arial Bold），仅用于水印粗行；找不到就明确报错。"""
    cands = [
        r"C:\Windows\Fonts\arialbd.ttf",
        "/usr/share/fonts/truetype/msttcorefonts/Arial_Bold.ttf",
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    ]
    for c in cands:
        if Path(c).is_file():
            return ImageFont.truetype(c, FONT_SIZE)
    raise SystemExit("找不到 Arial Bold 字体文件（arialbd.ttf）")


def load_system_light():
    """体系轻体（Arial Nova Light），用于小米机型品牌名段；找不到就明确报错。"""
    cands = [
        r"C:\Windows\Fonts\ArialNova-Light.ttf",
        "/usr/share/fonts/truetype/ArialNova-Light.ttf",
    ]
    for c in cands:
        if Path(c).is_file():
            return ImageFont.truetype(c, FONT_SIZE)
    raise SystemExit("找不到 Arial Nova Light 字体文件（ArialNova-Light.ttf）")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--bold", action="store_true", help="生成 wm_font_bold.h（Arial Bold，用于粗体行）")
    ap.add_argument("--light", action="store_true", help="生成 wm_font_light.h（Arial Nova Light，用于小米品牌名）")
    a = ap.parse_args()
    if a.bold and a.light:
        ap.error("--bold 与 --light 不能同时给")
    if a.light:
        out = HERE / "wm_font_light.h"
        preview = HERE / "build" / "wm-font-light-preview.png"
        font = load_system_light()
    else:
        out = OUT if not a.bold else HERE / "wm_font_bold.h"
        preview = PREVIEW if not a.bold else HERE / "build" / "wm-font-bold-preview.png"
        font = load_builtin_font() if not a.bold else load_system_bold()
    d = build(font)
    header = build_header(d)
    if a.bold:
        header = header.replace("gen_wm_font.py", "gen_wm_font.py --bold").replace(
            "Pillow 内置 Aileron Regular", "Arial Bold (系统字体 arialbd.ttf)"
        ).replace("XCAM_WM_FONT", "XCAM_WM_FONT_BOLD")
    elif a.light:
        header = header.replace("gen_wm_font.py", "gen_wm_font.py --light").replace(
            "Pillow 内置 Aileron Regular", "Arial Nova Light (系统字体 ArialNova-Light.ttf)"
        ).replace("XCAM_WM_FONT", "XCAM_WM_FONT_LIGHT")
    if a.check:
        cur = out.read_text(encoding="utf-8") if out.is_file() else ""
        if cur == header:
            print("%s 一致" % out.name)
            return 0
        print("%s 已过期" % out.name)
        return 1
    out.write_text(header, encoding="utf-8", newline="\n")
    preview.parent.mkdir(parents=True, exist_ok=True)
    write_preview(d, preview)
    glyphs = d["glyphs"]
    nonempty = sum(1 for c in range(FIRST, LAST + 1) if any(any(r) for r in glyphs[c][1]))
    print(
        "已写 %s: %d 字形，非空 %d；格 %dx%d，基线 %d；预览 %s"
        % (out.name, LAST - FIRST + 1, nonempty, d["cell_w"], d["cell_h"], d["baseline"], preview)
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
