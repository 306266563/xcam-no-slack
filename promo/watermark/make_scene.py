import math, random
from PIL import Image, ImageDraw, ImageFilter

W, H = 2000, 1333
rng = random.Random(7)

def lerp(c1, c2, t):
    return tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))

# ---------- 1. 天空：晚霞渐变 ----------
img = Image.new('RGB', (W, H))
px = img.load()
sky_top = (38, 58, 96)
sky_mid = (186, 108, 74)
sky_low = (248, 186, 110)
horizon = int(H * 0.52)
for y in range(H):
    if y < horizon * 0.55:
        t = y / (horizon * 0.55)
        c = lerp(sky_top, sky_mid, t)
    elif y < horizon:
        t = (y - horizon * 0.55) / (horizon * 0.45)
        c = lerp(sky_mid, sky_low, t)
    else:
        t = min(1.0, (y - horizon) / (H - horizon))
        c = lerp((70, 52, 48), (26, 20, 22), t)
    for x in range(W):
        px[x, y] = c

d = ImageDraw.Draw(img, 'RGBA')

# ---------- 2. 太阳 + 光晕 ----------
sun_x, sun_y, sun_r = int(W * 0.68), int(horizon * 0.88), 78
glow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
for r, a in [(sun_r * 9, 26), (sun_r * 6, 44), (sun_r * 3.6, 80), (sun_r * 2.1, 130)]:
    gd.ellipse([sun_x - r, sun_y - r, sun_x + r, sun_y + r], fill=(255, 196, 120, a))
glow = glow.filter(ImageFilter.GaussianBlur(46))
img = Image.alpha_composite(img.convert('RGBA'), glow)
d = ImageDraw.Draw(img, 'RGBA')
d.ellipse([sun_x - sun_r, sun_y - sun_r, sun_x + sun_r, sun_y + sun_r], fill=(255, 236, 186, 255))

# ---------- 3. 远山剪影 ----------
def ridge(y_base, amp, seed, color, alpha=255):
    rnd = random.Random(seed)
    pts = [(0, y_base)]
    x = 0
    while x <= W:
        pts.append((x, y_base - abs(math.sin(x * 0.004 + seed)) * amp - rnd.random() * amp * 0.4))
        x += 40
    pts.append((W, H))
    pts.append((0, H))
    d.polygon(pts, fill=color + (alpha,))

ridge(int(H * 0.47), 90, 3, (86, 74, 96), 200)
ridge(int(H * 0.50), 60, 11, (58, 50, 66), 230)

# ---------- 4. 水面 ----------
water_top = int(H * 0.545)
d.rectangle([0, water_top, W, H], fill=(44, 34, 34, 255))
for i in range(140):
    yy = water_top + rng.random() * (H - water_top)
    xx = rng.random() * W
    ln = 40 + rng.random() * 260
    a = int(30 + rng.random() * 90)
    d.line([(xx, yy), (xx + ln, yy)], fill=(255, 190, 120, a), width=2)
# 太阳倒影
for i in range(60):
    yy = water_top + i * 12 + rng.random() * 8
    ww = 60 + rng.random() * 180
    d.line([(sun_x - ww / 2, yy), (sun_x + ww / 2, yy)], fill=(255, 210, 140, 90), width=3)

# ---------- 5. 石拱桥 ----------
bridge_y = int(H * 0.52)
bx0, bx1 = int(W * 0.30), int(W * 0.86)
d.rectangle([bx0, bridge_y - 34, bx1, bridge_y + 10], fill=(34, 28, 30, 255))
d.rectangle([bx0, bridge_y - 44, bx1, bridge_y - 34], fill=(52, 42, 42, 255))
# 桥洞
arch_w, arch_h = 300, 150
ax = (bx0 + bx1) // 2 - arch_w // 2
d.rectangle([ax, bridge_y + 8, ax + arch_w, bridge_y + arch_h], fill=(22, 18, 20, 255))
d.pieslice([ax, bridge_y - arch_h + 8, ax + arch_w, bridge_y + arch_h + 8], 180, 360, fill=(22, 18, 20, 255))
# 桥栏杆
for i in range(18):
    px0 = bx0 + 14 + i * (bx1 - bx0 - 28) // 17
    d.rectangle([px0, bridge_y - 66, px0 + 8, bridge_y - 34], fill=(44, 36, 36, 255))
d.rectangle([bx0, bridge_y - 70, bx1, bridge_y - 64], fill=(44, 36, 36, 255))

# ---------- 6. 白墙黛瓦老屋（左岸） ----------
def house(x, y, w, h, wall=(214, 204, 190), roof=(38, 34, 40)):
    d.rectangle([x, y, x + w, y + h], fill=wall + (255,))
    d.polygon([(x - 10, y), (x + w + 10, y), (x + w - 6, y - 46), (x + 6, y - 46)], fill=roof + (255,))
    d.rectangle([x + w * 0.2, y + h * 0.35, x + w * 0.42, y + h * 0.72], fill=(48, 42, 44, 255))
    d.rectangle([x + w * 0.6, y + h * 0.30, x + w * 0.82, y + h * 0.62], fill=(60, 52, 50, 255))
    # 暖窗
    d.rectangle([x + w * 0.63, y + h * 0.34, x + w * 0.79, y + h * 0.58], fill=(255, 196, 110, 190))

house(-30, int(H * 0.50), 220, 300)
house(150, int(H * 0.47), 250, 340)
house(370, int(H * 0.52), 190, 270)
house(520, int(H * 0.49), 210, 300)
# 右岸
house(1500, int(H * 0.50), 230, 300)
house(1700, int(H * 0.47), 260, 340)
house(1930, int(H * 0.52), 200, 280)

# ---------- 7. 垂柳 ----------
def willow(x, top, length, seed):
    rnd = random.Random(seed)
    d.line([(x, top), (x, top + length)], fill=(36, 40, 30, 255), width=7)
    for i in range(26):
        a = rnd.uniform(-1.1, 1.1)
        ln = length * rnd.uniform(0.5, 1.0)
        ex = x + math.sin(a) * ln * 0.55
        ey = top + math.cos(a) * ln
        d.line([(x, top), (ex, ey)], fill=(58, 78, 44, 220), width=2)

for i in range(4):
    willow(120 + i * 90, int(H * 0.30) - i * 12, 260 + i * 20, 20 + i)

# ---------- 8. 乌篷船 ----------
bx, by = int(W * 0.52), int(H * 0.63)
d.polygon([(bx - 130, by), (bx + 130, by), (bx + 96, by + 26), (bx - 96, by + 26)], fill=(26, 22, 24, 255))
d.pieslice([bx - 80, by - 46, bx + 80, by + 40], 180, 360, fill=(30, 26, 30, 255))
d.line([(bx - 100, by - 6), (bx + 100, by - 6)], fill=(44, 38, 38, 255), width=4)

# ---------- 9. 前景石阶（左下） ----------
for i in range(9):
    yy = int(H * 0.72) + i * 26
    d.polygon([(0, yy), (int(W * 0.34) + i * 14, yy), (int(W * 0.34) + i * 14, yy + 24), (0, yy + 24)], fill=(30, 26, 28, 255))
    d.line([(0, yy), (int(W * 0.34) + i * 14, yy)], fill=(58, 50, 50, 255), width=2)

# ---------- 10. 暗角 + 轻微颗粒 ----------
img = img.convert('RGB')
vig = Image.new('L', (W, H), 0)
vd = ImageDraw.Draw(vig)
vd.ellipse([-int(W * 0.3), -int(H * 0.3), int(W * 1.3), int(H * 1.3)], fill=255)
vig = vig.filter(ImageFilter.GaussianBlur(120))
vig = Image.eval(vig, lambda v: 255 - int((255 - v) * 0.55))
img = Image.composite(img, Image.new('RGB', (W, H), (10, 8, 10)), vig)

# 颗粒
noise = Image.effect_noise((W, H), 12).convert('L')
img = Image.composite(img, img.point(lambda v: min(255, v + 12)), noise.point(lambda v: 40 if v > 160 else 0))

img.save('promo/watermark/scene.png')
print('saved', img.size)
