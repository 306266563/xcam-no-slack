# -*- coding: utf-8 -*-
"""xcam 宣传片水印素材 v3：高度细化版程序化水乡晚霞场景。
思路：pc 图层整体先按 2x 画再缩，或直接大画布。这里直接 3000x2000，用大量小笔画堆细节。
"""
import math, random
from PIL import Image, ImageDraw, ImageFilter, ImageChops

W, H = 3000, 2000
rng = random.Random(7)

def lerp(c1, c2, t):
    return tuple(int(round(c1[i] + (c2[i] - c1[i]) * t)) for i in range(3))

# ---------- 0. 基础天空渐变（横向拉丝，晚霞感） ----------
img = Image.new('RGB', (W, H))
px = img.load()
horizon = int(H * 0.60)
stops = [
    (0.00, (26, 38, 78)),
    (0.18, (44, 52, 98)),
    (0.34, (92, 64, 104)),
    (0.48, (150, 74, 96)),
    (0.60, (214, 104, 82)),
    (0.70, (246, 140, 78)),
    (0.80, (255, 172, 96)),
    (0.90, (255, 198, 126)),
    (1.00, (255, 214, 156)),
]
def sky(t):
    for i in range(len(stops) - 1):
        a, b = stops[i], stops[i + 1]
        if a[0] <= t <= b[0]:
            u = (t - a[0]) / (b[0] - a[0])
            return lerp(a[1], b[1], u)
    return stops[-1][1]
for y in range(horizon):
    c = sky(y / horizon)
    for x in range(W):
        px[x, y] = c
for y in range(horizon, H):
    t = (y - horizon) / (H - horizon)
    c = lerp((62, 44, 44), (18, 14, 18), t)
    for x in range(W):
        px[x, y] = c

# ---------- 1. 云层：多层细长条带（有纹理） ----------
def cloud_layer(cx, cy, cw, ch, color, alpha, n, spread, blur):
    layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    for i in range(n):
        x = cx + rng.uniform(-cw * spread, cw * spread)
        y = cy + rng.uniform(-ch, ch)
        w = rng.uniform(cw * 0.20, cw * 0.55)
        h = rng.uniform(ch * 0.25, ch * 0.7)
        ld.ellipse([x - w, y - h, x + w, y + h], fill=color + (alpha,))
    return layer.filter(ImageFilter.GaussianBlur(blur))

img = img.convert('RGBA')
for cl in [
    cloud_layer(W * 0.12, H * 0.116, 380, 16, (26, 34, 70), 90, 30, 1.2, 14),
    cloud_layer(W * 0.30, H * 0.176, 460, 18, (120, 60, 100), 80, 30, 1.2, 16),
    cloud_layer(W * 0.55, H * 0.220, 520, 18, (255, 150, 110), 90, 34, 1.1, 18),
    cloud_layer(W * 0.80, H * 0.170, 420, 16, (180, 90, 100), 70, 26, 1.2, 16),
    cloud_layer(W * 0.66, H * 0.300, 560, 14, (255, 176, 120), 110, 34, 1.1, 14),
    cloud_layer(W * 0.24, H * 0.330, 460, 12, (255, 186, 130), 95, 28, 1.1, 12),
    cloud_layer(W * 0.44, H * 0.420, 620, 12, (255, 210, 160), 110, 36, 1.2, 16),
    cloud_layer(W * 0.86, H * 0.430, 420, 10, (255, 200, 150), 95, 24, 1.1, 12),
]:
    img = Image.alpha_composite(img, cl)
d = ImageDraw.Draw(img, 'RGBA')

# ---------- 2. 太阳 + 大气光晕 ----------
sun_x, sun_y, sun_r = int(W * 0.655), int(horizon * 0.905), 88
glow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
for r, a in [(sun_r * 16, 20), (sun_r * 10, 34), (sun_r * 6, 58), (sun_r * 3.4, 96), (sun_r * 1.8, 150)]:
    gd.ellipse([sun_x - r, sun_y - r * 0.92, sun_x + r, sun_y + r * 0.92], fill=(255, 190, 116, a))
glow = glow.filter(ImageFilter.GaussianBlur(72))
img = Image.alpha_composite(img, glow)
d = ImageDraw.Draw(img, 'RGBA')
d.ellipse([sun_x - sun_r, sun_y - sun_r, sun_x + sun_r, sun_y + sun_r], fill=(255, 236, 184, 255))
d.ellipse([sun_x - sun_r * 0.72, sun_y - sun_r * 0.72, sun_x + sun_r * 0.72, sun_y + sun_r * 0.72], fill=(255, 246, 214, 255))

# ---------- 3. 远山（三层，越远越淡） ----------
def ridge(y_base, amp, seed, color, alpha=255, step=40, freq=0.0026):
    rnd = random.Random(seed)
    pts = [(0, H)]
    x = 0
    while x <= W + step:
        v = (math.sin(x * freq + seed * 1.9) * 0.55 + math.sin(x * freq * 2.3 + seed * 0.7) * 0.30
             + rnd.uniform(-0.12, 0.12))
        pts.append((x, y_base - abs(v) * amp))
        x += step
    pts.append((W, H))
    d.polygon(pts, fill=color + (alpha,))

ridge(int(H * 0.545), 110, 5, (150, 104, 112), 150, freq=0.0019)
ridge(int(H * 0.565), 130, 9, (104, 80, 102), 190, freq=0.0026)
ridge(int(H * 0.585), 90, 17, (70, 58, 80), 225, freq=0.0034)

# ---------- 4. 水面：底色 + 光柱 + 波纹 + 房屋倒影 ----------
water_top = int(H * 0.60)
d.rectangle([0, water_top, W, H], fill=(40, 30, 32, 255))
# 天空色在水里的渐变
for y in range(water_top, H):
    t = (y - water_top) / (H - water_top)
    c = lerp((58, 42, 42), (16, 13, 16), t ** 0.8)
    d.line([(0, y), (W, y)], fill=c + (255,))
# 太阳倒影（由宽到窄的横条）
for i in range(120):
    yy = water_top + 12 + i * 8.4
    if yy > H:
        break
    frac = i / 120
    ww = (300 - frac * 220) + rng.uniform(-40, 40)
    a = int(max(16, 190 - frac * 180))
    for k in range(3):
        ox = sun_x + rng.uniform(-ww * 0.35, ww * 0.35)
        wl = ww * rng.uniform(0.25, 0.75)
        d.line([(ox - wl / 2, yy + rng.uniform(-2, 2)), (ox + wl / 2, yy)], fill=(255, 204, 132, a), width=rng.choice([2, 3, 4]))
# 水面整体细波纹
for i in range(900):
    yy = water_top + rng.random() * (H - water_top)
    xx = rng.random() * W
    ln = rng.uniform(24, 260)
    a = int(rng.uniform(12, 56))
    col = (255, 196, 130, a) if rng.random() < 0.7 else (190, 150, 150, a)
    d.line([(xx, yy), (xx + ln, yy)], fill=col, width=rng.choice([1, 1, 2]))

# ---------- 5. 石拱桥（半圆拱 + 桥栏 + 桥墩，带高光） ----------
bridge_y = int(H * 0.598)
bx0, bx1 = int(W * 0.22), int(W * 0.84)
d.rectangle([bx0, bridge_y - 46, bx1, bridge_y + 10], fill=(30, 24, 26, 255))
d.rectangle([bx0, bridge_y - 58, bx1, bridge_y - 46], fill=(56, 44, 42, 255))
# 栏杆柱
nb = 28
for i in range(nb):
    px0 = bx0 + 14 + i * (bx1 - bx0 - 28) // (nb - 1)
    d.rectangle([px0, bridge_y - 86, px0 + 10, bridge_y - 46], fill=(46, 36, 36, 255))
    d.rectangle([px0, bridge_y - 92, px0 + 14, bridge_y - 86], fill=(70, 56, 50, 255))
d.rectangle([bx0, bridge_y - 96, bx1, bridge_y - 88], fill=(46, 36, 36, 255))
# 两个桥墩/桥洞
for cx in (int(W * 0.33), int(W * 0.72)):
    aw, ah = 200, 150
    d.pieslice([cx - aw // 2, bridge_y - ah + 8, cx + aw // 2, bridge_y + ah + 8], 180, 360, fill=(14, 11, 13, 255))
    d.rectangle([cx - aw // 2, bridge_y + 8, cx + aw // 2, bridge_y + ah + 10], fill=(14, 11, 13, 255))
    # 桥墩石
    for sx in (cx - aw // 2 - 26, cx + aw // 2 - 2):
        d.rectangle([sx, bridge_y, sx + 26, bridge_y + 74], fill=(24, 18, 20, 255))
    # 桥洞里的水面反光
    for k in range(6):
        yy = bridge_y + 20 + k * 18
        d.line([(cx - aw // 4 + k * 6, yy), (cx + aw // 4 - k * 6, yy)], fill=(120, 84, 70, 90), width=3)
# 桥面车辙高光
d.line([(bx0, bridge_y - 30), (bx1, bridge_y - 30)], fill=(84, 62, 54, 120), width=3)

# ---------- 6. 老屋 ----------
def house(x, y, w, h, wall=(226, 214, 196), roof=(34, 30, 36), seed=0, lit=0.75):
    r = random.Random(seed)
    # 墙体渐变
    for i in range(h):
        t = i / h
        c = lerp(wall, (wall[0] - 40, wall[1] - 42, wall[2] - 40), t * 0.5)
        d.line([(x, y + i), (x + w, y + i)], fill=c + (255,))
    # 屋顶
    rh = int(w * 0.20) + 26
    d.polygon([(x - 20, y + 6), (x + w + 20, y + 6), (x + w - 12, y - rh), (x + 14, y - rh)], fill=roof + (255,))
    d.line([(x - 20, y + 6), (x + w + 20, y + 6)], fill=(18, 14, 16, 255), width=7)
    # 瓦垄
    for k in range(18):
        wx = x + 20 + k * (w - 40) / 18
        d.line([(wx, y + 4), (wx + 10, y - rh + 4)], fill=(56, 48, 52, 90), width=2)
    # 翘角
    d.polygon([(x - 20, y + 6), (x - 6, y - 18), (x + 6, y - 26), (x + 10, y - 2)], fill=roof + (255,))
    d.polygon([(x + w + 20, y + 6), (x + w + 6, y - 18), (x + w - 6, y - 26), (x + w - 10, y - 2)], fill=roof + (255,))
    # 墙根
    d.rectangle([x, y + h - 18, x + w, y + h], fill=(28, 24, 26, 255))
    # 门
    dw = max(26, int(w * 0.16))
    dx = x + w * 0.42
    d.rectangle([dx, y + h - dw * 1.75, dx + dw, y + h], fill=(40, 32, 32, 255))
    d.line([(dx + dw / 2, y + h - dw * 1.75), (dx + dw / 2, y + h)], fill=(60, 50, 48, 255), width=2)
    # 灯笼/暖光点
    if lit and r.random() < 0.9:
        lx = dx + dw / 2
        ly = y + h - dw * 1.95
        g = Image.new('RGBA', (W, H), (0, 0, 0, 0))
        gd2 = ImageDraw.Draw(g)
        gd2.ellipse([lx - 34, ly - 34, lx + 34, ly + 34], fill=(255, 160, 80, 120))
        g = g.filter(ImageFilter.GaussianBlur(18))
        img.paste(Image.alpha_composite(img.crop((int(lx - 60), int(ly - 60), int(lx + 60), int(ly + 60))), g.crop((int(lx - 60), int(ly - 60), int(lx + 60), int(ly + 60)))), (int(lx - 60), int(ly - 60)))
        d.ellipse([lx - 9, ly - 12, lx + 9, ly + 10], fill=(255, 190, 110, 245))
    # 窗
    for k in range(2):
        wx = x + w * (0.10 + k * 0.54)
        wy = y + h * 0.24
        ww, wh = w * 0.22, h * 0.18
        d.rectangle([wx, wy, wx + ww, wy + wh], fill=(44, 36, 38, 255))
        if r.random() < lit:
            d.rectangle([wx + 4, wy + 4, wx + ww - 4, wy + wh - 4], fill=(255, 186, 98, 238))
            d.line([(wx + ww / 2, wy + 4), (wx + ww / 2, wy + wh - 4)], fill=(44, 36, 38, 255), width=3)
            d.line([(wx + 4, wy + wh / 2), (wx + ww - 4, wy + wh / 2)], fill=(44, 36, 38, 255), width=3)

houses_left = [(-70, 0.560, 340, 440), (200, 0.530, 360, 470), (500, 0.552, 300, 420), (720, 0.528, 300, 450), (950, 0.560, 250, 380)]
houses_right = [(1780, 0.545, 300, 440), (2020, 0.560, 280, 410), (2240, 0.530, 360, 470), (2540, 0.548, 330, 430), (2820, 0.560, 300, 420)]
for i, (hx, hy, hw, hh) in enumerate(houses_left):
    house(hx, int(H * hy), hw, hh, seed=100 + i)
for i, (hx, hy, hw, hh) in enumerate(houses_right):
    house(hx, int(H * hy), hw, hh, seed=200 + i)

# ---------- 7. 垂柳（分层细丝 + 叶片） ----------
def willow(x, top, length, seed, color=(64, 86, 48), n=70):
    rnd = random.Random(seed)
    # 树干
    d.line([(x, top + length * 0.55), (x + rnd.uniform(-8, 8), top)], fill=(34, 28, 26, 255), width=16)
    for i in range(n):
        a = rnd.uniform(-1.25, 1.25)
        ln = length * rnd.uniform(0.35, 1.0)
        x0 = x + rnd.uniform(-14, 14)
        y0 = top + rnd.uniform(0, 30)
        ex = x0 + math.sin(a) * ln * 0.62
        ey = y0 + math.cos(a) * ln
        mx = x0 + math.sin(a) * ln * 0.28
        my = y0 + math.cos(a) * ln * 0.52
        c = lerp(color, (110, 140, 70), rnd.random() * 0.5)
        d.line([(x0, y0), (mx, my), (ex, ey)], fill=c + (int(rnd.uniform(120, 220)),), width=rnd.choice([1, 2, 2, 3]))
        # 叶点
        for k in range(5):
            t = rnd.uniform(0.45, 1.0)
            lx = x0 + (ex - x0) * t
            ly = y0 + (ey - y0) * t
            rr = rnd.uniform(1.4, 3.2)
            d.ellipse([lx - rr, ly - rr * 0.6, lx + rr, ly + rr * 0.6], fill=(96, 122, 62, int(rnd.uniform(140, 230))))

for i in range(4):
    willow(90 + i * 110, int(H * 0.29) - i * 12, 320 + i * 26, 20 + i)
for i in range(3):
    willow(2900 - i * 100, int(H * 0.30) - i * 10, 290 + i * 20, 40 + i)

# ---------- 8. 乌篷船 + 船夫 ----------
bx, by = int(W * 0.46), int(H * 0.655)
d.polygon([(bx - 210, by), (bx + 210, by), (bx + 150, by + 40), (bx - 150, by + 40)], fill=(22, 18, 20, 255))
d.line([(bx - 210, by), (bx + 210, by)], fill=(70, 56, 52, 255), width=5)
# 乌篷（半圆 + 竖纹）
d.pieslice([bx - 120, by - 78, bx + 120, by + 62], 180, 360, fill=(26, 22, 26, 255))
for k in range(-4, 5):
    xx = bx + k * 26
    d.line([(xx, by - math.sqrt(max(0, 120 ** 2 - (k * 26) ** 2)) + 2), (xx, by)], fill=(52, 44, 44, 160), width=3)
d.arc([bx - 120, by - 78, bx + 120, by + 62], 180, 360, fill=(84, 68, 60, 220), width=6)
# 船头翘起
d.polygon([(bx - 210, by), (bx - 260, by - 26), (bx - 244, by + 2)], fill=(22, 18, 20, 255))
d.polygon([(bx + 210, by), (bx + 250, by - 22), (bx + 236, by + 2)], fill=(22, 18, 20, 255))
# 船夫剪影
d.ellipse([bx + 128, by - 56, bx + 160, by - 22], fill=(18, 14, 16, 255))
d.polygon([(bx + 126, by - 22), (bx + 162, by - 22), (bx + 170, by + 2), (bx + 118, by + 2)], fill=(18, 14, 16, 255))
d.line([(bx + 156, by - 34), (bx + 226, by - 140)], fill=(18, 14, 16, 255), width=6)
d.line([(bx + 226, by - 140), (bx + 240, by - 30)], fill=(18, 14, 16, 255), width=4)
# 船身倒影
for k in range(7):
    yy = by + 48 + k * 12
    ww = 200 - k * 20
    d.line([(bx - ww + rng.uniform(-10, 10), yy), (bx + ww + rng.uniform(-10, 10), yy)], fill=(14, 11, 12, 110), width=5)

# ---------- 9. 前景：左石阶、右栏杆、水草 ----------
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

# ---------- 11. 暮色氛围 ----------
img = img.convert('RGB')
# 暖色叠加
warm = Image.new('RGB', (W, H), (255, 170, 90))
img = Image.blend(img, ImageChops.multiply(img, warm), 0.16)
# 暗角
vig = Image.new('L', (W, H), 0)
vd = ImageDraw.Draw(vig)
vd.ellipse([-int(W * 0.25), -int(H * 0.25), int(W * 1.25), int(H * 1.25)], fill=255)
vig = vig.filter(ImageFilter.GaussianBlur(180))
vig = Image.eval(vig, lambda v: 255 - int((255 - v) * 0.66))
img = Image.composite(img, Image.new('RGB', (W, H), (8, 6, 8)), vig)
# 颗粒
noise = Image.effect_noise((W, H), 9).convert('L')
grain = noise.point(lambda v: int((v - 128) * 0.32 + 128))
img = ImageChops.add(img, Image.merge('RGB', (grain, grain, grain)), scale=1, offset=-128)

img.save('promo/watermark/scene_v3.png')
print('saved v3', img.size)
