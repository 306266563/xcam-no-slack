from pathlib import Path
import re
import sys

sys.stdout.reconfigure(encoding="utf-8")
root = Path(__file__).resolve().parent
cam = root.parent.parent

# v6 — my own pick: "Shutter Sticker / 复古波普小相机".
# Warm ink-outlined pop-art instead of blue glass, enamel rings or a literal
# phone module.  Flat cream + persimmon + butter-yellow, with halftone dots,
# thick aubergine ink, and a chunky little shutter button.
CAMERA = '''<svg class="hero-art hero-lens-svg" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 220 220" width="188" height="188" aria-hidden="true" focusable="false">
  <defs>
    <clipPath id="rc6-body-clip"><rect x="30" y="60" width="160" height="116" rx="32"/></clipPath>
    <pattern id="rc6-dots" width="7.6" height="7.6" patternUnits="userSpaceOnUse" patternTransform="rotate(21)">
      <circle cx="2" cy="2" r="1.35" fill="#EF673D" opacity=".25"/>
    </pattern>
    <radialGradient id="rc6-optic" cx="36%" cy="30%" r="78%">
      <stop offset="0" stop-color="#51426E"/>
      <stop offset=".42" stop-color="#2B2342"/>
      <stop offset="1" stop-color="#171326"/>
    </radialGradient>
    <radialGradient id="rc6-core" cx="44%" cy="40%" r="68%">
      <stop offset="0" stop-color="#7356A2"/>
      <stop offset=".55" stop-color="#463663"/>
      <stop offset="1" stop-color="#231B36"/>
    </radialGradient>
  </defs>
  <!-- one bold sparkle, like a real flash catching the corner of the frame -->
  <path d="M184 31 C186.2 41.2 189.8 44.8 200 47 C189.8 49.2 186.2 52.8 184 63 C181.8 52.8 178.2 49.2 168 47 C178.2 44.8 181.8 41.2 184 31 Z" fill="#FFE691"/>
  <circle cx="201" cy="64" r="2.7" fill="#FFF3CD"/>
  <ellipse cx="110" cy="190" rx="65" ry="9" fill="#062970" opacity=".20"/>
  <g transform="rotate(-7 110 112)">
    <!-- shutter button and mode dial peek over the top deck -->
    <rect x="61" y="46" width="32" height="19" rx="9.5" fill="#FFD45C" stroke="#271D33" stroke-width="5.3"/>
    <rect x="149" y="51" width="20" height="14" rx="7" fill="#FFD45C" stroke="#271D33" stroke-width="5.3"/>
    <!-- ink shadow + warm cream body -->
    <rect x="34" y="69" width="160" height="114" rx="32" fill="#082568" opacity=".28"/>
    <rect x="30" y="60" width="160" height="116" rx="32" fill="#FFF0D2"/>
    <g clip-path="url(#rc6-body-clip)">
      <rect x="30" y="60" width="160" height="35" fill="#FF6B3D"/>
      <path d="M43 79 C64 70 96 69 128 71" fill="none" stroke="#FFAA88" stroke-width="3" stroke-linecap="round" opacity=".9"/>
      <path d="M29 95 H191" stroke="#271D33" stroke-width="4.2"/>
      <rect x="30" y="95" width="160" height="82" fill="url(#rc6-dots)"/>
      <!-- a little soft shade tucked into the lower right of the body -->
      <path d="M190 148 C183 163 169 176 148 176 H164 C177 176 186 167 190 158 Z" fill="#F7C992" opacity=".74"/>
    </g>
    <rect x="30" y="60" width="160" height="116" rx="32" fill="none" stroke="#271D33" stroke-width="5.6"/>
    <!-- little vertical grip accent on the left -->
    <rect x="44" y="116" width="11" height="40" rx="5.5" fill="#FF6B3D" stroke="#271D33" stroke-width="3.8"/>
    <!-- tiny warm flash window + sensor on the top deck -->
    <rect x="148" y="69.5" width="21" height="13" rx="5.4" fill="#FFF4D8" stroke="#271D33" stroke-width="3.8"/>
    <rect x="151.4" y="72.5" width="7.2" height="2.2" rx="1.1" fill="#FFD45C"/>
    <circle cx="177.5" cy="76.2" r="2.7" fill="#271D33"/>
    <!-- the lens: concentric flat rings, a friendly big catchlight -->
    <circle cx="106" cy="125" r="39.5" fill="#271D33"/>
    <circle cx="106" cy="125" r="34.2" fill="#FFE292"/>
    <circle cx="106" cy="125" r="31" fill="#271D33"/>
    <circle cx="106" cy="125" r="28.2" fill="url(#rc6-optic)"/>
    <circle cx="106" cy="125" r="19" fill="none" stroke="#79618F" stroke-opacity=".72" stroke-width="1.7"/>
    <circle cx="106" cy="125" r="13" fill="url(#rc6-core)" stroke="#A785D1" stroke-opacity=".62" stroke-width="1.15"/>
    <circle cx="113" cy="131.8" r="3.1" fill="#FF996B" opacity=".75"/>
    <path d="M87 117 C89 106 98 100 111 100 C104 106 99 114 98 124 C96 132 86 130 87 117 Z" fill="#FFF9EC"/>
    <circle cx="121" cy="110" r="2.55" fill="#FFF9EC" opacity=".94"/>
    <!-- embossed x on the lower-right deck -->
    <g stroke="#E65B37" stroke-width="4.2" stroke-linecap="round">
      <path d="M162 140 L173 151"/><path d="M173 140 L162 151"/>
    </g>
  </g>
</svg>'''


STAMP = '''<svg class="hyper-flower top-retro-stamp" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="14" height="14" aria-hidden="true" focusable="false">
  <rect x="1.2" y="1.2" width="21.6" height="21.6" rx="7.2" fill="#271D33"/>
  <rect x="2.9" y="2.9" width="18.2" height="18.2" rx="5.6" fill="#FF6B3D"/>
  <path d="M7.5 7.7 L16.5 16.3 M16.5 7.7 L7.5 16.3" fill="none" stroke="#FFF0D2" stroke-width="3.05" stroke-linecap="round"/>
</svg>'''


def fixture():
    before = (cam / "tmp" / "icon-redraw-preview" / "before.html").read_text(encoding="utf-8")
    m = re.search(r'<span class="hyper-flower" aria-hidden="true"><i></i><i></i><i></i><i></i></span>', before)
    assert m, "old flower markup not found"
    after = before[:m.start()] + STAMP + before[m.end():]
    m2 = re.search(r'<div class="hero-art" aria-hidden="true">.*?</div>', after, re.S)
    assert m2 and '<span class="hero-lens">' in m2.group(0), "old lens block not found"
    after = after[:m2.start()] + CAMERA + after[m2.end():]
    override = '''
/* 页首图标重绘 v6：复古波普小相机 + x 印章（隔离稿） */
.top-kicker .hyper-flower{display:block;flex:none;width:14px;height:14px;overflow:visible}
.hero-art.hero-lens-svg{display:block;overflow:visible}
'''
    pos = after.rfind("</style>")
    assert pos > 0
    return after[:pos] + override + after[pos:]


def detail():
    return f'''<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><style>
*{{box-sizing:border-box}} html,body{{margin:0;width:760px;height:760px;overflow:hidden}}
body{{background:radial-gradient(circle at 24% 18%,#5BC6FF 0%,#2D9BF2 36%,#0B5CD9 74%,#0647BF 100%);display:flex;align-items:center;justify-content:center;position:relative;font-family:"Microsoft YaHei",sans-serif}}
.art{{width:570px;height:570px;filter:drop-shadow(0 18px 20px rgba(4,29,93,.17))}}
.art svg{{display:block;width:570px;height:570px;overflow:visible}}
.tag{{position:absolute;left:34px;top:30px;color:#fff;font-size:18px;font-weight:700;letter-spacing:.06em;background:rgba(3,37,116,.28);border:1px solid rgba(255,255,255,.3);padding:8px 16px;border-radius:20px}}
.note{{position:absolute;right:36px;top:32px;color:rgba(255,255,255,.82);font-size:14px;letter-spacing:.05em}}
.swatches{{position:absolute;bottom:31px;left:0;right:0;display:flex;justify-content:center;align-items:center;gap:12px;color:#fff;font-size:14px;font-weight:600}}
.swatches i{{display:inline-block;width:20px;height:20px;border-radius:50%;border:1px solid rgba(255,255,255,.38);box-shadow:0 2px 6px rgba(0,30,90,.16)}}
</style></head><body><div class="tag">v6 · 本鱼自己的方向</div><div class="note">复古波普小相机 / Shutter Sticker</div><div class="art">{CAMERA.replace('class="hero-art hero-lens-svg"','')}</div><div class="swatches"><i style="background:#FFF0D2"></i><i style="background:#FF6B3D"></i><i style="background:#FFD45C"></i><i style="background:#271D33"></i><i style="background:#8062AA"></i><span>奶油纸 × 柿子橙 × 黄铜镜圈 × 茄紫墨线</span></div></body></html>'''


if __name__ == "__main__":
    root.mkdir(parents=True, exist_ok=True)
    (root / "retro-camera.svg").write_text(CAMERA, encoding="utf-8")
    (root / "x-stamp.svg").write_text(STAMP, encoding="utf-8")
    (root / "after-retro.html").write_text(fixture(), encoding="utf-8")
    (root / "detail.html").write_text(detail(), encoding="utf-8")
    print("wrote v6 in", root, "camera chars", len(CAMERA), "stamp chars", len(STAMP))
