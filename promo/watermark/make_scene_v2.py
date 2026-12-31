# -*- coding: utf-8 -*-
"""xcam 宣传片水印素材：程序化绘制江南水乡晚霞场景（3:2，3000x2000）。"""
import math, random
from PIL import Image, ImageDraw, ImageFilter, ImageChops

W, H = 3000, 2000
rng = random.Random(20261230)

def lerp(c1, c2, t):
    return tuple(int(round(c1[i] + (c2[i] - c1[i]) * t)) for i in range(3))

# ---------------- 1. 天空 ----------------
img = Image.new('RGB', (W, H))
px = img.load()
horizon = int(H * 0.615)
sky_lo = (252, 178, 96)
sky_mid = (216, 112, 78)
sky_hi = (92, 76, 124)
sky_top = (30, 44, 82)
for y in range(H):
    if y < horizon:
        t = y / horizon
        if t < 0.45:
            c = lerp(sky_top, sky_hi, t / 0.45)
        elif t < 0.75:
            c = lerp(sky_hi, sky_mid, (t - 0.45) / 0.30)
        else:
            c = lerp(sky_mid, sky_lo, (t - 0.75) / 0.25)
    else:
        t = (y - horizon) / (H - horizon)
        c = lerp((66, 44, 40), (22, 16, 18), t)
    for x in range(W):
        px[x, y] = c

d = ImageDraw.Draw(img, 'RGBA')

# ---------------- 2. 云层（横向拉伸的椭圆 + 模糊） ----------------
cloud = Image.new('RGBA', (W, H), (0, 0, 0, 0))
cd = ImageDraw.Draw(cloud)
def cloud_band(cx, cy, cw, ch, color, alpha, n=7, spread=0.7):
    for i in range(n):
        x = cx + rng.uniform(-cw * spread, cw * spread)
        y = cy + rng.uniform(-ch * 0.5, ch * 0.5)
        w = rng.uniform(cw * 0.35, cw)
        h = rng.uniform(ch * 0.35, ch * 0.8)
        cd.ellipse([x - w, y - h, x + w, y + h], fill=color + (alpha,))
cloud_band(W * 0.18, H * 0.16, 520, 46, (240, 150, 120), 52, 9)
cloud_band(W * 0.42, H * 0.25, 480, 40, (255, 170, 120), 60, 9)
cloud_band(W * 0.74, H * 0.20, 560, 50, (250, 160, 110), 46, 9)
cloud_band(W * 0.90, H * 0.32, 380, 36, (255, 190, 130), 64, 8)
cloud_band(W * 0.30, H * 0.40, 520, 34, (255, 200, 140), 70, 10)
cloud_band(W * 0.60, H * 0.44, 620, 30, (255, 205, 150), 56, 10)
cloud = cloud.filter(ImageFilter.GaussianBlur(34))
img = Image.alpha_composite(img.convert('RGBA'), cloud)
d = ImageDraw.Draw(img, 'RGBA')

# ---------------- 3. 太阳 + 光晕 ----------------
sun_x, sun_y, sun_r = int(W * 0.66), int(horizon * 0.93), 96
glow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
for r, a in [(sun_r * 11, 26), (sun_r * 7, 44), (sun_r * 4.2, 78), (sun_r * 2.4, 120)]:
    gd.ellipse([sun_x - r, sun_y - r, sun_x + r, sun_y + r], fill=(255, 196, 120, a))
glow = glow.filter(ImageFilter.GaussianBlur(64))
img = Image.alpha_composite(img, glow)
d = ImageDraw.Draw(img, 'RGBA')
d.ellipse([sun_x - sun_r, sun_y - sun_r, sun_x + sun_r, sun_y + sun_r], fill=(255, 240, 196, 255))

# ---------------- 4. 远山（多层） ----------------
def ridge(y_base, amp, seed, color, alpha=255, step=50):
    rnd = random.Random(seed)
    pts = [(0, y_base)]
    x = 0
    while x <= W:
        v = math.sin(x * 0.0031 + seed * 1.7) * 0.55 + math.sin(x * 0.0073 + seed) * 0.30 + rnd.uniform(-0.15, 0.15)
        pts.append((x, y_base - abs(v) * amp))
        x += step
    pts += [(W, H), (0, H)]
    d.polygon(pts, fill=color + (alpha,))

ridge(int(H * 0.555), 120, 3, (104, 86, 108), 170)
ridge(int(H * 0.585), 80, 11, (72, 60, 84), 205)

# ---------------- 5. 水面 ----------------
water_top = int(H * 0.615)
d.rectangle([0, water_top, W, H], fill=(46, 34, 34, 255))
# 太阳倒影光柱
for i in range(90):
    yy = water_top + i * 11 + rng.uniform(-4, 4)
    ww = 40 + i * 2.2 + rng.uniform(0, 60)
    a = max(20, 150 - i * 1.4)
    d.line([(sun_x - ww / 2, yy), (sun_x + ww / 2, yy)], fill=(255, 206, 140, int(a)), width=4)
# 横向波纹
for i in range(260):
    yy = water_top + rng.random() * (H - water_top)
    xx = rng.random() * W
    ln = 40 + rng.random() * 320
    a = int(18 + rng.random() * 70)
    d.line([(xx, yy), (xx + ln, yy)], fill=(255, 196, 130, a), width=2)

# ---------------- 6. 石拱桥 ----------------
bridge_y = int(H * 0.605)
bx0, bx1 = int(W * 0.27), int(W * 0.82)
d.rectangle([bx0, bridge_y - 44, bx1, bridge_y + 12], fill=(32, 26, 28, 255))
d.rectangle([bx0, bridge_y - 56, bx1, bridge_y - 44], fill=(52, 42, 42, 255))
# 桥洞（水面上的倒影也用深色）
arch_w, arch_h = 420, 190
ax = (bx0 + bx1) // 2 - arch_w // 2
d.pieslice([ax, bridge_y - arch_h + 10, ax + arch_w, bridge_y + arch_h + 10], 180, 360, fill=(18, 14, 16, 255))
d.rectangle([ax, bridge_y + 10, ax + arch_w, bridge_y + arch_h], fill=(18, 14, 16, 255))
# 桥栏
for i in range(22):
    px0 = bx0 + 16 + i * (bx1 - bx0 - 32) // 21
    d.rectangle([px0, bridge_y - 84, px0 + 10, bridge_y - 44], fill=(44, 36, 36, 255))
d.rectangle([bx0, bridge_y - 90, bx1, bridge_y - 82], fill=(44, 36, 36, 255))
# 桥墩
for px0 in (bx0 + 30, bx1 - 70):
    d.rectangle([px0, bridge_y, px0 + 40, bridge_y + 60], fill=(26, 20, 22, 255))

# ---------------- 7. 白墙黛瓦老屋 ----------------
def house(x, y, w, h, wall=(222, 212, 196), roof=(36, 32, 38), warm=True, seed=0):
    r = random.Random(seed)
    # 墙体（带一点明暗渐变）
    for i in range(h):
        t = i / h
        c = lerp(wall, (wall[0] - 34, wall[1] - 36, wall[2] - 34), t * 0.55)
        d.line([(x, y + i), (x + w, y + i)], fill=c + (255,))
    # 屋顶梯形
    d.polygon([(x - 16, y), (x + w + 16, y), (x + w - 8, y - 54), (x + 8, y - 54)], fill=roof + (255,))
    d.line([(x - 16, y), (x + w + 16, y)], fill=(20, 16, 18, 255), width=6)
    # 马头墙小翘角
    for sx in (x - 16, x + w + 16):
        d.polygon([(sx, y), (sx + (18 if sx < x + w else -18), y - 18), (sx, y - 12)], fill=roof + (255,))
    # 门
    dw = w * 0.16
    d.rectangle([x + w * 0.42, y + h - dw * 1.9, x + w * 0.42 + dw, y + h], fill=(42, 34, 34, 255))
    # 窗 + 暖光
    for k in range(2):
        wx = x + w * (0.14 + k * 0.52)
        wy = y + h * 0.30
        ww, wh = w * 0.20, h * 0.20
        d.rectangle([wx, wy, wx + ww, wy + wh], fill=(48, 40, 42, 255))
        if warm and r.random() < 0.8:
            d.rectangle([wx + 4, wy + 4, wx + ww - 4, wy + wh - 4], fill=(255, 190, 104, 235))
            # 窗棂
            d.line([(wx + ww / 2, wy + 4), (wx + ww / 2, wy + wh - 4)], fill=(48, 40, 42, 255), width=3)
            d.line([(wx + 4, wy + wh / 2), (wx + ww - 4, wy + wh / 2)], fill=(48, 40, 42, 255), width=3)
    # 墙根
    d.rectangle([x, y + h - 14, x + w, y + h], fill=(30, 26, 28, 255))

for i, (hx, hy, hw, hh) in enumerate([
    (-60, int(H * 0.58), 300, 420), (190, int(H * 0.545), 330, 470), (450, int(H * 0.575), 250, 400),
    (660, int(H * 0.55), 280, 450)]):
    house(hx, hy, hw, hh, seed=100 + i)
for i, (hx, hy, hw, hh) in enumerate([
    (2180, int(H * 0.575), 260, 410), (2400, int(H * 0.545), 330, 470), (2700, int(H * 0.565), 320, 440)]):
    house(hx, hy, hw, hh, seed=200 + i)

# ---------------- 8. 垂柳 ----------------
def willow(x, top, length, seed, color=(58, 80, 44)):
    rnd = random.Random(seed)
    d.line([(x, top), (x + rnd.uniform(-6, 6), top + length * 0.35)], fill=(40, 34, 30, 255), width=10)
    for i in range(46):
        a = rnd.uniform(-1.15, 1.15)
        ln = length * rnd.uniform(0.45, 1.0)
        ex = x + math.sin(a) * ln * 0.6
        ey = top + math.cos(a) * ln
        mx = x + math.sin(a) * ln * 0.3
        my = top + math.cos(a) * ln * 0.55
        d.line([(x, top + length * 0.3), (mx, my), (ex, ey)], fill=color + (int(rnd.uniform(150, 230)),), width=rnd.choice([2, 2, 3]))
        # 小叶子
        for k in range(3):
            t = rnd.uniform(0.5, 1.0)
            lx = x + (ex - x) * t
            ly = top + (ey - top) * t
            d.ellipse([lx - 3, ly - 2, lx + 3, ly + 2], fill=(88, 112, 56, 200))

for i in range(5):
    willow(130 + i * 96, int(H * 0.30) - i * 10, 300 + i * 24, 20 + i)
for i in range(3):
    willow(2820 - i * 90, int(H * 0.32) - i * 8, 280 + i * 20, 40 + i)

# ---------------- 9. 乌篷船 ----------------
bx, by = int(W * 0.50), int(H * 0.665)
d.polygon([(bx - 190, by), (bx + 190, by), (bx + 140, by + 38), (bx - 140, by + 38)], fill=(24, 20, 22, 255))
d.pieslice([bx - 110, by - 66, bx + 110, by + 56], 180, 360, fill=(28, 24, 28, 255))
d.line([(bx - 110, by - 6), (bx + 110, by - 6)], fill=(46, 40, 40, 255), width=5)
# 船夫剪影
d.ellipse([bx + 120, by - 48, bx + 150, by - 16], fill=(20, 16, 18, 255))
d.polygon([(bx + 118, by - 16), (bx + 152, by - 16), (bx + 158, by), (bx + 112, by)], fill=(20, 16, 18, 255))
d.line([(bx + 148, by - 30), (bx + 210, by - 120)], fill=(20, 16, 18, 255), width=5)

# ---------------- 10. 前景岸边 + 石阶 ----------------
for i in range(12):
    yy = int(H * 0.775) + i * 30
    xw = int(W * 0.30) + i * 16
    d.polygon([(0, yy), (xw, yy), (xw, yy + 28), (0, yy + 28)], fill=(28, 24, 26, 255))
    d.line([(0, yy), (xw, yy)], fill=(62, 52, 50, 255), width=3)
# 右侧前景栏杆
for i in range(7):
    px0 = int(W * 0.80) + i * 70
    d.rectangle([px0, int(H * 0.70) + i * 16, px0 + 16, int(H * 0.80) + i * 16], fill=(26, 20, 20, 255))
d.line([(int(W * 0.80), int(H * 0.70)), (W, int(H * 0.80))], fill=(26, 20, 20, 255), width=14)

# ---------------- 11. 暮色氛围：暗角 + 暖调 + 颗粒 ----------------
img = img.convert('RGB')
# 暖调叠加（只加在亮部）
warm = Image.new('RGB', (W, H), (255, 176, 96))
img = Image.blend(img, ImageChops.multiply(img, warm), 0.18)
# 暗角
vig = Image.new('L', (W, H), 0)
vd = ImageDraw.Draw(vig)
vd.ellipse([-int(W * 0.22), -int(H * 0.22), int(W * 1.22), int(H * 1.22)], fill=255)
vig = vig.filter(ImageFilter.GaussianBlur(160))
vig = Image.eval(vig, lambda v: 255 - int((255 - v) * 0.62))
img = Image.composite(img, Image.new('RGB', (W, H), (8, 6, 8)), vig)

# 颗粒（细，用噪声图做软叠加）
noise = Image.effect_noise((W, H), 10).convert('L')
grain = noise.point(lambda v: int((v - 128) * 0.35 + 128))
img = ImageChops.add(img, Image.merge('RGB', (grain, grain, grain)), scale=1, offset=-128)

img.save('promo/watermark/scene_v2.png')
print('saved', img.size)
