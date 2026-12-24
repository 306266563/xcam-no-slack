"""把已确认的 v6 页首方案合入生产页 webroot/index.html。

改动仅限两处图标：顶栏徽记（A 镜头章）与 Hero 小相机（复古波普 SVG）。
原文件先备份到同目录 index.before-v6.html，便于一键回滚。
"""
from pathlib import Path
import hashlib
import shutil
import sys

sys.stdout.reconfigure(encoding="utf-8")
root = Path(__file__).resolve().parent
cam = root.parent.parent
prod = cam / "webroot" / "index.html"
backup = root / "index.before-v6.html"

BEFORE_SHA = "C5A496692373EFB33514A20AF11C8632CEC59FE23AB9E0A87EAB79496B3EBE96"


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest().upper()


def one(text, old, new):
    n = text.count(old)
    assert n == 1, f"expected exactly 1 match, got {n}: {old[:70]!r}"
    return text.replace(old, new)


html = prod.read_text(encoding="utf-8")
assert sha(prod) == BEFORE_SHA, "生产页哈希与预期不符，停止合并"
if not backup.exists():
    shutil.copy2(prod, backup)
assert sha(backup) == BEFORE_SHA

# 1) 顶栏徽记：花瓣四点 → A 镜头章 SVG
old_badge_css = """.top-kicker .hyper-flower{flex:none;display:grid;grid-template-columns:5px 5px;grid-template-rows:5px 5px;gap:2px;width:12px;height:12px}
.hyper-flower i{display:block;border-radius:50%}
.hyper-flower i:nth-child(1){background:#1677ff}
.hyper-flower i:nth-child(2){background:#53c8ff}
.hyper-flower i:nth-child(3){background:#ff8b1f}
.hyper-flower i:nth-child(4){background:#25c878}"""
html = one(html, old_badge_css,
           ".top-kicker .hyper-flower{flex:none;display:block;width:14px;height:14px;overflow:visible}")

badge = " ".join(l.strip() for l in (root / "stamp-lens.svg").read_text(encoding="utf-8").splitlines())
badge = badge.replace('class="top-retro-stamp stamp-lens"', 'class="hyper-flower"')
assert 'class="hyper-flower"' in badge
html = one(html, '<span class="hyper-flower" aria-hidden="true"><i></i><i></i><i></i><i></i></span>', badge)

# 2) Hero 图标：星环玻璃镜头 → 复古波普小相机
html = one(html, "/* 首页 Hero：Xiaomi 蓝渐变大卡 + 玻璃星环镜头图标 */",
           "/* 首页 Hero：Xiaomi 蓝渐变大卡 + 复古波普小相机（v6） */")

old_art_css_start = "\n.hero-orbit{position:absolute;border-radius:50%;pointer-events:none}"
old_art_css_end = "\n.hero-star.s2{left:13px;bottom:12px;width:11px;height:11px;opacity:.66}"
i = html.index(old_art_css_start)
j = html.index(old_art_css_end) + len(old_art_css_end)
html = html[:i] + "\n/* v6：小相机为内联 SVG；旧的星环、玻璃镜头样式已移除 */" + html[j:]
html = one(html,
           ".hero-art{position:absolute;z-index:1;right:0;top:50%;width:188px;height:188px;display:grid;place-items:center;transform:translateY(-46%);pointer-events:none}",
           ".hero-art{position:absolute;z-index:1;right:0;top:50%;width:188px;height:188px;display:grid;place-items:center;transform:translateY(-46%);pointer-events:none}\n.hero-art.hero-lens-svg{display:block;overflow:visible}")

html = one(html, "  .hero-art{right:0;width:164px;height:164px}\n  .hero-lens{width:126px;height:126px}\n  .hero-lens b{width:47px;height:47px}",
           "  .hero-art{right:0;width:164px;height:164px}")

old_art_html = """      <div class="hero-art" aria-hidden="true">
        <span class="hero-orbit o1"></span><span class="hero-orbit o2"></span>
        <span class="hero-lens"><i class="hero-glass"></i><i class="hero-shine"></i><b></b></span>
        <span class="hero-star s1"></span><span class="hero-star s2"></span>
      </div>"""
camera = (root / "retro-camera.svg").read_text(encoding="utf-8").strip()
html = one(html, old_art_html, "      " + camera.replace("\n", "\n      "))

assert "hero-orbit" not in html and "hero-star" not in html and "hero-glass" not in html
prod.write_text(html, encoding="utf-8")
print("merged ->", prod)
print("before", BEFORE_SHA)
print("after ", sha(prod))
print("backup", backup, backup.stat().st_size)
