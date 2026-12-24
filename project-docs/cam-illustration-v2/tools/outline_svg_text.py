"""Convert the camera SVG lettering to static paths.

Small labels stay crisp at any scale, and the illustration no longer depends on
Arial / Georgia / Segoe Script being installed on the viewing device.

Usage: python tmp/outline_svg_text.py tmp/m9-v3.svg tmp/m9-v4.svg
"""
from __future__ import annotations

import math
import os
import re
import sys
import xml.etree.ElementTree as ET
from functools import lru_cache
from pathlib import Path

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

FONT_DIR = Path("C:/Windows/Fonts")
ATTR_KEYS = {
    "x", "y", "text-anchor", "font-family", "font-style", "font-weight",
    "font-size", "letter-spacing", "fill", "opacity", "transform",
}

# Segoe Script has no separate italic face. Chromium synthesizes an oblique
# from the bold face; this angle is calibrated against the pre-outline raster.
SEGOE_SYNTHETIC_OBLIQUE_DEG = float(os.environ.get("SEGOE_OBLIQUE_DEG", "16.0"))

# Optional hairline reinforcement in the same colour as the fill. Chromium's
# hinted live text rasterises very slightly heavier than unhinted outlines at
# 8 px per SVG unit; a width of zero keeps the pure outline.
OUTLINE_STROKE_ARC = float(os.environ.get("OUTLINE_STROKE_ARC", "0"))
OUTLINE_STROKE_TEXT = float(os.environ.get("OUTLINE_STROKE_TEXT", "0"))


@lru_cache(maxsize=None)
def load_font(filename: str):
    f = TTFont(FONT_DIR / filename)
    return f, f.getGlyphSet(), f.getBestCmap(), f["head"].unitsPerEm


def choose_font(family: str, style: str, weight: str) -> str:
    fam = family.lower()
    w = int(float(weight or "400"))
    italic = "italic" in (style or "")
    if "segoe script" in fam:
        return "segoescb.ttf" if w >= 600 else "segoesc.ttf"
    if "georgia" in fam:
        if w >= 600:
            return "georgiaz.ttf" if italic else "georgiab.ttf"
        return "georgiai.ttf" if italic else "georgia.ttf"
    # Arial Narrow is not present on this Windows installation, so the live
    # browser uses Arial (weight 600/700 -> Arial Bold).
    if "arial" in fam or "sans-serif" in fam:
        if w >= 600:
            return "arialbd.ttf"
        return "ariali.ttf" if italic else "arial.ttf"
    raise ValueError(f"Unhandled font stack: {family}")


def effective_attrs(root: ET.Element) -> list[dict[str, str]]:
    rows: list[dict[str, str]] = []

    def walk(node: ET.Element, inherited: dict[str, str]):
        here = inherited.copy()
        here.update({k: v for k, v in node.attrib.items() if k in ATTR_KEYS})
        if node.tag.endswith("text"):
            rows.append(here)
        for child in node:
            walk(child, here)

    walk(root, {})
    return rows


def get_advance(gs, cmap, upm: int, text: str, size: float, spacing: float):
    advances = []
    for ch in text:
        name = cmap.get(ord(ch))
        if name is None:
            raise ValueError(f"Missing glyph for {ch!r}")
        # A space has a real advance width even though it draws no outline.
        advances.append(gs[name].width / upm * size)
    total = sum(advances) + spacing * max(0, len(text) - 1)
    return advances, total


def draw_run(text, font_file, size, spacing, anchor, place_glyph, extra_ts=None):
    """Return combined path d, with place_glyph(cursor, advance, char) -> transform tuple."""
    f, gs, cmap, upm = load_font(font_file)
    advances, total = get_advance(gs, cmap, upm, text, size, spacing)
    cursor = 0.0
    if anchor == "middle":
        cursor = -total / 2.0
    elif anchor == "end":
        cursor = -total
    parts = []
    scale = size / upm
    for ch, adv in zip(text, advances):
        if ch != " ":
            name = cmap[ord(ch)]
            pen = SVGPathPen(gs)
            t = place_glyph(cursor, adv)
            if extra_ts is not None:
                t = extra_ts(t, cursor, ch)
            gs[name].draw(TransformPen(pen, t))
            d = compact_path(pen.getCommands())
            if d:
                parts.append(d)
        cursor += adv + spacing
    return " ".join(parts), total


def horizontal(text, font_file, attrs, offsets):
    size = float(attrs.get("font-size", "4"))
    spacing = float(attrs.get("letter-spacing", "0") or 0)
    f, gs, cmap, upm = load_font(font_file)
    scale = size / upm
    x = float(attrs.get("x", "0")) + offsets[0]
    y = float(attrs.get("y", "0")) + offsets[1]
    # Synthetic oblique about the baseline (x' = x + y*slope), applied in
    # font coordinates before scaling to SVG user units.
    shear = 0.0
    if font_file == "segoescb.ttf":
        shear = math.tan(math.radians(SEGOE_SYNTHETIC_OBLIQUE_DEG))

    def place(cursor, adv):
        # x_svg = x + cursor + scale*(gx + shear*gy); y_svg = y - scale*gy
        return (scale, 0, scale * shear, -scale, x + cursor, y)

    d, total = draw_run(text, font_file, size, spacing, attrs.get("text-anchor", "start"), place)
    return d, total


def parse_arc(d: str):
    # Only the two simple circular arcs authored in these SVGs need support.
    m = re.fullmatch(
        r"M\s*([\d.]+)\s+([\d.]+)\s+A\s*([\d.]+)\s+([\d.]+)\s+0\s+0\s+0\s+([\d.]+)\s+([\d.]+)", d.strip())
    if not m:
        raise ValueError("Unsupported text arc: " + d)
    x1, y1, rx, ry, x2, y2 = map(float, m.groups())
    if abs(rx - ry) > 1e-9:
        raise ValueError("Only circular arcs supported")
    # Authored arcs are symmetric lower arcs: solve centre from chord.
    mx, my = (x1 + x2) / 2, (y1 + y2) / 2
    half = math.hypot(x2 - x1, y2 - y1) / 2
    h = math.sqrt(max(0, rx * rx - half * half))
    # lower sweep=0 arc centre sits above the chord
    cy = my - h
    cx = mx
    a1 = math.atan2(y1 - cy, x1 - cx)
    a2 = math.atan2(y2 - cy, x2 - cx)
    # decreasing angle from left-bottom to right-bottom (screen coordinates)
    while a2 > a1:
        a2 -= 2 * math.pi
    return cx, cy, rx, a1, a2


def along_arc(text, font_file, attrs, arc):
    size = float(attrs.get("font-size", "4"))
    spacing = float(attrs.get("letter-spacing", "0") or 0)
    anchor = attrs.get("text-anchor", "start")
    offset = attrs.get("startOffset", "0%").strip()
    if not offset.endswith("%"):
        raise ValueError("Only percentage startOffset supported")
    frac = float(offset[:-1]) / 100
    cx, cy, r, a1, a2 = arc
    span_len = abs(a2 - a1) * r
    start_dist = span_len * frac
    f, gs, cmap, upm = load_font(font_file)
    _, total = get_advance(gs, cmap, upm, text, size, spacing)
    if anchor == "middle":
        start_dist -= total / 2
    elif anchor == "end":
        start_dist -= total
    # Manually place each glyph: advance along circle, tangent is local x, inward radial is local y up.
    scale = size / upm
    parts = []
    cursor = 0.0
    advances, _ = get_advance(gs, cmap, upm, text, size, spacing)
    for ch, adv in zip(text, advances):
        if ch != " ":
            s = start_dist + cursor + adv / 2.0
            theta = a1 + (s / r) * ((a2 - a1) / abs(a2 - a1))  # angle decreases along path
            px = cx + r * math.cos(theta)
            py = cy + r * math.sin(theta)
            tx, ty = math.sin(theta), -math.cos(theta)
            # inward radial = toward centre
            ux, uy = -math.cos(theta), -math.sin(theta)
            name = cmap[ord(ch)]
            pen = SVGPathPen(gs)
            # glyph origin shifted left by half advance: draw with origin transform at -adv/2
            xx, xy = scale * tx, scale * ty
            yx, yy = scale * ux, scale * uy
            dx = px - (adv / 2.0) * tx
            dy = py - (adv / 2.0) * ty
            gs[name].draw(TransformPen(pen, (xx, xy, yx, yy, dx, dy)))
            d = compact_path(pen.getCommands())
            if d:
                parts.append(d)
        cursor += adv + spacing
    return " ".join(parts), total


def translate_offset(transform: str | None):
    if not transform:
        return (0.0, 0.0)
    m = re.fullmatch(r"translate\(\s*([-\d.]+)(?:[\s,]+([-\d.]+))?\s*\)", transform.strip())
    if not m:
        raise ValueError("Unsupported text transform: " + transform)
    return (float(m.group(1)), float(m.group(2) or 0))


def compact_path(d: str) -> str:
    """Trim sub-millipixel coordinate noise from fontTools output.

    At an eight-pixel display scale, 0.001 SVG unit is less than 0.008 screen
    pixels, so three decimals are visually indistinguishable and cut the SVG
    payload substantially.
    """
    def fmt(match):
        value = f"{float(match.group(0)):.3f}".rstrip("0").rstrip(".")
        return "0" if value in ("", "-0") else value

    return re.sub(r"-?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?", fmt, d)


def outline_file(src_path: Path, dst_path: Path):
    src = src_path.read_text(encoding="utf-8")
    root = ET.fromstring(src)
    eff = effective_attrs(root)
    arcs = {}
    for node in root.iter():
        if node.tag.endswith("path") and "id" in node.attrib and node.attrib["id"].endswith("textarc"):
            arcs[node.attrib["id"]] = parse_arc(node.attrib["d"])
    text_re = re.compile(r"<text\b([^>]*)>(.*?)</text>", re.S)
    matches = list(text_re.finditer(src))
    if len(matches) != len(eff):
        raise RuntimeError(f"Text count mismatch {len(matches)} vs {len(eff)}")
    out, pos = [], 0
    report = []
    for m, attrs in zip(matches, eff):
        outer_tag = "<text" + m.group(1) + ">"
        inner = m.group(2)
        tp = re.search(r"<textPath\b([^>]*)>(.*?)</textPath>", inner, re.S)
        if tp:
            path_attrs = ET.fromstring("<textPath" + tp.group(1) + "></textPath>").attrib
            text = tp.group(2).strip()
            href = path_attrs.get("href") or path_attrs.get("xlink:href")
            if href is None or not href.startswith("#"):
                raise ValueError("Unexpected textPath href")
            local = attrs.copy()
            if "text-anchor" in path_attrs:
                local["text-anchor"] = path_attrs["text-anchor"]
            local["startOffset"] = path_attrs.get("startOffset", "0%")
            font_file = choose_font(local.get("font-family", ""), local.get("font-style", ""), local.get("font-weight", "400"))
            d, total = along_arc(text, font_file, local, arcs[href[1:]])
            kind = "arc"
        else:
            text = inner.strip()
            font_file = choose_font(attrs.get("font-family", ""), attrs.get("font-style", ""), attrs.get("font-weight", "400"))
            # Only bare text content appears here.
            if "<" in text or "&" in text:
                text = "".join(ET.fromstring("<text>" + inner + "</text>").itertext())
            d, total = horizontal(text, font_file, attrs, translate_offset(attrs.get("transform")))
            kind = "text"
        fill = attrs.get("fill", "#000")
        opacity = attrs.get("opacity")
        extra = f' data-label="{text}"' if '"' not in text else ""
        if opacity:
            extra += f' opacity="{opacity}"'
        stroke_width = OUTLINE_STROKE_ARC if kind == "arc" else OUTLINE_STROKE_TEXT
        if stroke_width > 0:
            extra += (
                f' stroke="{fill}" stroke-width="{stroke_width:g}"'
                ' stroke-linejoin="round" stroke-linecap="round"'
            )
        replacement = f'<path{extra} fill="{fill}" d="{d}"/>'
        report.append((text, kind, font_file, round(total, 4)))
        out.append(src[pos:m.start()])
        out.append(replacement)
        pos = m.end()
    out.append(src[pos:])
    result = "".join(out)
    # Typography attributes left on the former <text> wrapper groups can no
    # longer affect anything. Remove them so no font lookup is implied.
    result = re.sub(
        r'\s+(?:font-family|font-style|font-weight|font-size|letter-spacing|text-anchor)="[^"]*"',
        "",
        result,
    )
    # Verify no font-dependent text remains and XML is still valid.
    ET.fromstring(result)
    if re.search(r"<text\b|<textPath\b", result):
        raise RuntimeError("Text nodes survived")
    dst_path.write_text(result, encoding="utf-8")
    print(src_path.name, "->", dst_path.name, len(src), "->", len(result), "bytes")
    for row in report:
        print("  ", row)


if __name__ == "__main__":
    outline_file(Path(sys.argv[1]), Path(sys.argv[2]))
