# -*- coding: utf-8 -*-
"""v7：v6 的树冠是贴上去的绿椭圆，太假。改成：用"散点+多次小圆"叠出树叶团块，并加亮部/暗部层次；
同时把树往画面两端靠、压低高度，避免盖住屋顶；屋顶前移一点。"""
import math, random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops

W, H = 3000, 2000
rng = random.Random(20261231)

def lerp(c1, c2, t):
    return tuple(int(round(c1[i] + (c2[i] - c1[i]) * t)) for i in range(3))

# ---------- 0. 天空 ----------
horizon = int(H * 0.60)
stops = [
    (0.00, (24, 36, 74)), (0.16, (42, 50, 96)), (0.30, (84, 60, 104)), (0.44, (140, 72, 98)),
    (0.56, (204, 100, 84)), (0.68, (242, 138, 80)), (0.80, (255, 170, 96)),
    (0.90, (255, 196, 124)), (1.00, (255, 212, 154)),
]
ys = np.linspace(0, 1, horizon)
sky_cols = np.zeros((horizon, 3))
for i in range(len(stops) - 1):
    a, b = stops[i], stops[i + 1]
    m = (ys >= a[0]) & (ys <= b[0])
    u = (ys[m] - a[0]) / (b[0] - a[0])
    for c in range(3):
        sky_cols[m, c] = a[1][c] + (b[1][c] - a[1][c]) * u
arr = np.zeros((H, W, 3), dtype=np.float32)
arr[:horizon] = sky_cols[:, None, :]
wy = np.linspace(0, 1, H - horizon)
wc = np.zeros((H - horizon, 3))
for i, t in enumerate(wy):
    wc[i] = lerp((120, 76, 86), (18, 14, 20), t ** 0.7)
arr[horizon:] = wc[:, None, :]
img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), 'RGB').convert('RGBA')

# ---------- 1. 云 ----------
def cloud_band(cx, cy, cw, color, alpha, n=18, curve=0.10, blur=12, seed=0):
    r = random.Random(seed)
    layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    for i in range(n):
        x0 = cx - cw / 2 + r.uniform(0, cw * 0.7)
        x1 = x0 + r.uniform(cw * 0.15, cw * 0.45)
        y0 = cy + r.uniform(-12, 12) + (x0 - cx) * curve * 0.5
        y1 = cy + r.uniform(-12, 12) + (x1 - cx) * curve * 0.5
        h0 = r.uniform(4, 14)
        pts = [(x0, y0), ((x0 + x1) / 2, (y0 + y1) / 2 - h0), (x1, y1), ((x0 + x1) / 2, (y0 + y1) / 2 + h0 * 0.6)]
        ld.polygon(pts, fill=color + (alpha,))
    return layer.filter(ImageFilter.GaussianBlur(blur))

for cl in [
    cloud_band(W * 0.10, H * 0.115, 500, (30, 38, 76), 110, 22, 0.10, 12, 1),
    cloud_band(W * 0.34, H * 0.180, 560, (130, 66, 104), 95, 24, -0.08, 14, 2),
    cloud_band(W * 0.58, H * 0.235, 620, (255, 150, 110), 105, 26, 0.10, 15, 3),
    cloud_band(W * 0.84, H * 0.175, 460, (190, 96, 100), 80, 18, -0.10, 14, 4),
    cloud_band(W * 0.64, H * 0.305, 640, (255, 176, 120), 125, 28, 0.06, 12, 5),
    cloud_band(W * 0.22, H * 0.335, 500, (255, 188, 132), 105, 22, -0.06, 11, 6),
    cloud_band(W * 0.46, H * 0.425, 700, (255, 212, 162), 125, 30, 0.05, 14, 7),
    cloud_band(W * 0.88, H * 0.435, 460, (255, 202, 152), 105, 20, -0.05, 11, 8),
    cloud_band(W * 0.10, H * 0.470, 520, (255, 214, 170), 95, 20, 0.05, 10, 9),
]:
    img = Image.alpha_composite(img, cl)
d = ImageDraw.Draw(img, 'RGBA')

# ---------- 2. 太阳 ----------
sun_x, sun_y, sun_r = int(W * 0.655), int(horizon * 0.90), 86
glow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
for r, a in [(sun_r * 18, 18), (sun_r * 11, 32), (sun_r * 6.5, 56), (sun_r * 3.6, 94), (sun_r * 1.9, 150)]:
    gd.ellipse([sun_x - r, sun_y - r * 0.9, sun_x + r, sun_y + r * 0.9], fill=(255, 190, 116, a))
glow = glow.filter(ImageFilter.GaussianBlur(80))
img = Image.alpha_composite(img, glow)
d = ImageDraw.Draw(img, 'RGBA')
d.ellipse([sun_x - sun_r, sun_y - sun_r, sun_x + sun_r, sun_y + sun_r], fill=(255, 238, 190, 255))
d.ellipse([sun_x - sun_r * 0.7, sun_y - sun_r * 0.7, sun_x + sun_r * 0.7, sun_y + sun_r * 0.7], fill=(255, 248, 218, 255))

# ---------- 3. 远山 ----------
def ridge(y_base, amp, seed, color, alpha=255, step=36, freq=0.0024):
    rnd = random.Random(seed)
    pts = [(0, H)]
    x = 0
    while x <= W + step:
        v = (math.sin(x * freq + seed * 1.9) * 0.55 + math.sin(x * freq * 2.3 + seed * 0.7) * 0.30 + rnd.uniform(-0.12, 0.12))
        pts.append((x, y_base - abs(v) * amp))
        x += step
    pts.append((W, H))
    d.polygon(pts, fill=color + (alpha,))

ridge(int(H * 0.545), 110, 5, (150, 106, 114), 150, freq=0.0018)
ridge(int(H * 0.562), 125, 9, (100, 78, 100), 185, freq=0.0025)
ridge(int(H * 0.582), 90, 17, (66, 56, 78), 220, freq=0.0034)
mist = Image.new('RGBA', (W, H), (0, 0, 0, 0))
md = ImageDraw.Draw(mist)
md.rectangle([0, int(H * 0.555), W, int(H * 0.615)], fill=(255, 190, 150, 40))
mist = mist.filter(ImageFilter.GaussianBlur(40))
img = Image.alpha_composite(img, mist)
d = ImageDraw.Draw(img, 'RGBA')

# ---------- 4. 水面 ----------
water_top = int(H * 0.60)
for i in range(130):
    yy = water_top + 10 + i * 7.8
    if yy > H:
        break
    frac = i / 130
    ww = (320 - frac * 240) + rng.uniform(-40, 40)
    a = int(max(14, 200 - frac * 190))
    for k in range(3):
        ox = sun_x + rng.uniform(-ww * 0.35, ww * 0.35)
        wl = ww * rng.uniform(0.25, 0.75)
        d.line([(ox - wl / 2, yy + rng.uniform(-2, 2)), (ox + wl / 2, yy)], fill=(255, 206, 134, a), width=rng.choice([2, 3, 4]))
skyrefl = Image.new('RGBA', (W, H), (0, 0, 0, 0))
sd = ImageDraw.Draw(skyrefl)
for i in range(60):
    yy = water_top + 6 + i * 9
    sd.line([(0, yy), (W, yy)], fill=(255, 150, 110, 18), width=4)
skyrefl = skyrefl.filter(ImageFilter.GaussianBlur(6))
img = Image.alpha_composite(img, skyrefl)
d = ImageDraw.Draw(img, 'RGBA')
for i in range(1100):
    yy = water_top + rng.random() * (H - water_top)
    xx = rng.random() * W
    ln = rng.uniform(24, 280)
    a = int(rng.uniform(10, 52))
    col = (255, 196, 130, a) if rng.random() < 0.7 else (190, 150, 150, a)
    d.line([(xx, yy), (xx + ln, yy)], fill=col, width=rng.choice([1, 1, 2]))

# ---------- 5. 石拱桥 ----------
bridge_y = int(H * 0.598)
bx0, bx1 = int(W * 0.20), int(W * 0.86)
span = bx1 - bx0
def deck_y(x):
    t = (x - bx0) / span
    return bridge_y - 70 - math.sin(t * math.pi) * 26
pts_deck = [(x, deck_y(x)) for x in range(bx0, bx1 + 1, 20)]
d.polygon(pts_deck + [(bx1, bridge_y + 8), (bx0, bridge_y + 8)], fill=(30, 24, 26, 255))
d.line(pts_deck, fill=(70, 56, 50, 255), width=10)
rail = [(x, deck_y(x) - 34) for x in range(bx0, bx1 + 1, 20)]
d.line(rail, fill=(48, 38, 38, 255), width=8)
for i in range(30):
    px0 = bx0 + 12 + i * (span - 24) // 29
    d.line([(px0, deck_y(px0) - 34), (px0, deck_y(px0) + 2)], fill=(44, 34, 34, 255), width=7)
    d.ellipse([px0 - 5, deck_y(px0) - 44, px0 + 5, deck_y(px0) - 32], fill=(76, 60, 52, 255))
def arch(cx, aw, ah):
    fill = (74, 56, 66, 255)
    d.pieslice([cx - aw // 2, bridge_y - ah + 6, cx + aw // 2, bridge_y + ah + 6], 180, 360, fill=fill)
    d.rectangle([cx - aw // 2, bridge_y + 6, cx + aw // 2, bridge_y + ah + 6], fill=fill)
    d.rectangle([cx - aw // 2, bridge_y + ah + 2, cx + aw // 2, bridge_y + ah + 6], fill=(120, 78, 84, 255))
    d.arc([cx - aw // 2 - 8, bridge_y - ah - 2, cx + aw // 2 + 8, bridge_y + ah + 14], 180, 360, fill=(64, 50, 46, 200), width=6)
arch(int(W * 0.42), 300, 190)
arch(int(W * 0.33), 120, 110)
arch(int(W * 0.70), 220, 150)
arch(int(W * 0.79), 100, 96)
for cx in (int(W * 0.27), int(W * 0.52), int(W * 0.66), int(W * 0.86)):
    d.rectangle([cx - 20, bridge_y, cx + 20, bridge_y + 60], fill=(24, 18, 20, 255))
    d.rectangle([cx - 26, bridge_y + 54, cx + 26, bridge_y + 70], fill=(20, 15, 17, 255))

# ---------- 6. 房屋 + 驳岸 ----------
window_lights = []
def quay(x0, x1, y_top, y_bot, seed=0):
    r = random.Random(seed)
    d.rectangle([x0, y_top, x1, y_bot], fill=(40, 34, 34, 255))
    rows = max(2, (y_bot - y_top) // 14)
    for i in range(rows):
        yy = y_top + i * (y_bot - y_top) / rows
        off = 0 if i % 2 == 0 else 16
        xx = x0 - off
        while xx < x1:
            bw = r.uniform(26, 44)
            col = lerp((52, 44, 42), (26, 22, 22), r.random())
            d.rectangle([xx, yy, min(xx + bw, x1), yy + (y_bot - y_top) / rows - 2], fill=col + (255,))
            xx += bw
    d.line([(x0, y_top + 1), (x1, y_top + 1)], fill=(92, 74, 66, 255), width=4)
    d.rectangle([x0, y_bot, x1, y_bot + 10], fill=(10, 8, 10, 160))

def house(x, y, w, h, wall=(150, 128, 128), roof=(30, 26, 32), seed=0, lit=0.8, side=True):
    r = random.Random(seed)
    sw = 22
    if side:
        d.polygon([(x + w, y), (x + w + sw, y + 8), (x + w + sw, y + h - 10), (x + w, y + h)], fill=(112, 96, 100, 255))
    for i in range(h):
        t = i / h
        c = lerp(wall, (wall[0] - 34, wall[1] - 34, wall[2] - 34), t * 0.5)
        d.line([(x, y + i), (x + w, y + i)], fill=c + (255,))
    for i in range(min(30, h)):
        t = i / max(1, min(30, h))
        d.line([(x, y + i), (x + w, y + i)], fill=(255, 150, 110, int(34 * (1 - t))), width=1)
    rh = int(w * 0.20) + 26
    d.polygon([(x - 20, y + 6), (x + w + 20, y + 6), (x + w - 12, y - rh), (x + 14, y - rh)], fill=roof + (255,))
    d.line([(x - 20, y + 6), (x + w + 20, y + 6)], fill=(18, 14, 16, 255), width=7)
    for k in range(20):
        wx = x + 18 + k * (w - 36) / 20
        d.line([(wx, y + 4), (wx + 10, y - rh + 4)], fill=(58, 50, 54, 80), width=2)
    d.polygon([(x - 20, y + 6), (x - 6, y - 18), (x + 6, y - 26), (x + 10, y - 2)], fill=roof + (255,))
    d.polygon([(x + w + 20, y + 6), (x + w + 6, y - 18), (x + w - 6, y - 26), (x + w - 10, y - 2)], fill=roof + (255,))
    for k in range(6):
        a = int(90 - k * 14)
        d.line([(x, y + h - 1 - k), (x + w, y + h - 1 - k)], fill=(10, 8, 10, a), width=1)
    dw = max(26, int(w * 0.16))
    dx = x + w * 0.42
    d.rectangle([dx, y + h - dw * 1.75, dx + dw, y + h], fill=(40, 32, 32, 255))
    d.line([(dx + dw / 2, y + h - dw * 1.75), (dx + dw / 2, y + h)], fill=(62, 52, 50, 255), width=2)
    for k in range(2):
        wx = x + w * (0.10 + k * 0.54)
        wy = y + h * 0.24
        ww, wh = w * 0.22, h * 0.18
        d.rectangle([wx, wy, wx + ww, wy + wh], fill=(44, 36, 38, 255))
        if r.random() < lit:
            d.rectangle([wx + 4, wy + 4, wx + ww - 4, wy + wh - 4], fill=(255, 186, 98, 238))
            d.line([(wx + ww / 2, wy + 4), (wx + ww / 2, wy + wh - 4)], fill=(44, 36, 38, 255), width=3)
            d.line([(wx + 4, wy + wh / 2), (wx + ww - 4, wy + wh / 2)], fill=(44, 36, 38, 255), width=3)
            window_lights.append((wx + 4, wy + 4, ww - 8, wh - 8))

quay(-80, 1210, int(H * 0.572), int(H * 0.600), 11)
for i, (hx, hy, hw, hh) in enumerate([(-70, 0.560, 340, 440), (200, 0.530, 360, 470), (500, 0.552, 300, 420),
                                      (720, 0.528, 300, 450), (950, 0.560, 250, 380)]):
    house(hx, int(H * hy), hw, hh, seed=100 + i)
quay(1770, 3010, int(H * 0.572), int(H * 0.600), 22)
for i, (hx, hy, hw, hh) in enumerate([(1780, 0.545, 300, 440), (2020, 0.560, 280, 410), (2240, 0.530, 360, 470),
                                      (2540, 0.548, 330, 430), (2820, 0.560, 300, 420)]):
    house(hx, int(H * hy), hw, hh, seed=200 + i)

refl = Image.new('RGBA', (W, H), (0, 0, 0, 0))
rd = ImageDraw.Draw(refl)
for (lx, ly, lw, lh) in window_lights:
    if ly < water_top - 20:
        base_y = water_top + (water_top - ly) + 40
        for k in range(10):
            yy = base_y + k * 14
            if yy > H:
                break
            ww = lw * (1.0 + k * 0.08)
            xx = lx + rng.uniform(-8, 8)
            rd.line([(xx, yy), (xx + ww, yy)], fill=(255, 170, 90, int(60 - k * 5)), width=5)
refl = refl.filter(ImageFilter.GaussianBlur(3))
img = Image.alpha_composite(img, refl)
d = ImageDraw.Draw(img, 'RGBA')

# ---------- 7. 树：散点叶团（不是大椭圆） ----------
def foliage(x, base, top, seed, scale=1.0):
    rnd = random.Random(seed)
    # 树干 + 主枝
    trunk_top = top + 30
    d.line([(x, base), (x + rnd.uniform(-4, 4), trunk_top)], fill=(30, 24, 22, 255), width=int(15 * scale))
    for k in range(4):
        ang = rnd.uniform(-0.9, 0.9)
        ln = rnd.uniform(70, 130) * scale
        d.line([(x, trunk_top + rnd.uniform(-10, 20)), (x + math.sin(ang) * ln, trunk_top - math.cos(ang) * ln * 0.7)],
               fill=(30, 24, 22, 255), width=max(4, int(7 * scale)))
    # 叶团：以若干中心撒小圆，形成蓬松边缘
    centers = [(x + rnd.uniform(-70, 70), top + rnd.uniform(-14, 40)) for _ in range(6)]
    for (cx, cy) in centers:
        for _ in range(220):
            rr = rnd.uniform(2.2, 6.0) * scale
            dx = rnd.gauss(0, 42 * scale)
            dy = rnd.gauss(0, 30 * scale)
            px, py = cx + dx, cy + dy
            if py > base - 6:
                continue
            # 朝上的叶受霞光，朝下偏暗
            up = max(0.0, min(1.0, (cy - py) / (70 * scale) + 0.5))
            c = lerp((30, 42, 28), (96, 108, 62), up * 0.9)
            c = lerp(c, (150, 128, 70), up * up * 0.25)
            d.ellipse([px - rr, py - rr * 0.8, px + rr, py + rr * 0.8], fill=c + (255,))

for i in range(3):
    foliage(70 + i * 120, int(H * 0.600), int(H * 0.40) - i * 8, 20 + i, 1.0)
for i in range(3):
    foliage(2930 - i * 110, int(H * 0.600), int(H * 0.40) - i * 8, 40 + i, 1.0)

# ---------- 8. 乌篷船 ----------
bx, by = int(W * 0.46), int(H * 0.655)
for k in range(5):
    d.line([(bx - 230 + k * 10, by + 44 + k * 6), (bx + 230 - k * 10, by + 44 + k * 6)], fill=(8, 6, 8, int(120 - k * 20)), width=6)
d.polygon([(bx - 210, by), (bx + 210, by), (bx + 150, by + 40), (bx - 150, by + 40)], fill=(22, 18, 20, 255))
d.line([(bx - 210, by), (bx + 210, by)], fill=(70, 56, 52, 255), width=5)
canopy = [(bx - 96, by), (bx - 84, by - 34), (bx - 40, by - 54), (bx + 40, by - 54), (bx + 84, by - 34), (bx + 96, by)]
d.polygon(canopy, fill=(58, 44, 36, 255))
d.line([(bx - 84, by - 34), (bx - 40, by - 54), (bx + 40, by - 54), (bx + 84, by - 34)], fill=(104, 82, 62, 255), width=5)
for k in range(-3, 4):
    xx = bx + k * 24
    d.line([(xx, by - 52 + abs(k) * 4), (xx, by)], fill=(40, 30, 26, 190), width=3)
d.polygon([(bx - 210, by), (bx - 260, by - 26), (bx - 244, by + 2)], fill=(22, 18, 20, 255))
d.polygon([(bx + 210, by), (bx + 250, by - 22), (bx + 236, by + 2)], fill=(22, 18, 20, 255))
d.ellipse([bx + 128, by - 56, bx + 160, by - 22], fill=(18, 14, 16, 255))
d.polygon([(bx + 126, by - 22), (bx + 162, by - 22), (bx + 170, by + 2), (bx + 118, by + 2)], fill=(18, 14, 16, 255))
d.line([(bx + 156, by - 34), (bx + 226, by - 140)], fill=(18, 14, 16, 255), width=6)
d.line([(bx + 226, by - 140), (bx + 240, by - 30)], fill=(18, 14, 16, 255), width=4)
for k in range(7):
    yy = by + 48 + k * 12
    ww = 200 - k * 20
    d.line([(bx - ww + rng.uniform(-10, 10), yy), (bx + ww + rng.uniform(-10, 10), yy)], fill=(14, 11, 12, 110), width=5)

# ---------- 9. 前景石阶 + 栏杆 ----------
for i in range(10):
    yy = int(H * 0.775) + i * 24
    xw = int(W * 0.245) + i * 14
    d.polygon([(0, yy), (xw, yy), (xw - 10, yy + 24), (0, yy + 24)], fill=(26, 22, 24, 255))
    d.line([(0, yy), (xw, yy)], fill=(72, 58, 54, 255), width=4)
    d.line([(0, yy + 24), (xw - 10, yy + 24)], fill=(12, 10, 12, 255), width=3)
for i in range(8):
    px0 = int(W * 0.80) + i * 72
    py0 = int(H * 0.69) + i * 15
    d.rectangle([px0, py0, px0 + 16, int(H * 0.83)], fill=(24, 18, 18, 255))
    d.rectangle([px0, py0, px0 + 16, py0 + 12], fill=(60, 44, 40, 255))
d.line([(int(W * 0.80), int(H * 0.69)), (W, int(H * 0.775))], fill=(24, 18, 18, 255), width=14)
d.line([(int(W * 0.80), int(H * 0.69) + 30), (W, int(H * 0.775) + 30)], fill=(24, 18, 18, 255), width=8)

# ---------- 10. 飞鸟 ----------
def bird(x, y, s, col=(30, 26, 34, 220)):
    d.line([(x - s, y - s * 0.4), (x, y), (x + s, y - s * 0.4)], fill=col, width=max(2, int(s * 0.18)))
    d.line([(x, y), (x + s * 0.25, y - s * 0.5)], fill=col, width=max(2, int(s * 0.16)))
for i in range(9):
    bird(int(W * (0.16 + rng.random() * 0.62)), int(H * (0.12 + rng.random() * 0.22)), rng.uniform(10, 26))

# ---------- 11. 暮色 ----------
img = img.convert('RGB')
warm = Image.new('RGB', (W, H), (255, 170, 90))
img = Image.blend(img, ImageChops.multiply(img, warm), 0.16)
vig = Image.new('L', (W, H), 0)
vd = ImageDraw.Draw(vig)
vd.ellipse([-int(W * 0.25), -int(H * 0.25), int(W * 1.25), int(H * 1.25)], fill=255)
vig = vig.filter(ImageFilter.GaussianBlur(180))
vig = Image.eval(vig, lambda v: 255 - int((255 - v) * 0.66))
img = Image.composite(img, Image.new('RGB', (W, H), (8, 6, 8)), vig)
noise = Image.effect_noise((W, H), 9).convert('L')
grain = noise.point(lambda v: int((v - 128) * 0.32 + 128))
img = ImageChops.add(img, Image.merge('RGB', (grain, grain, grain)), scale=1, offset=-128)

img.save('promo/watermark/scene_v7.png')
print('saved v7', img.size)
