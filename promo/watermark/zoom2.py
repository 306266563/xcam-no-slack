from PIL import Image
im = Image.open('promo/watermark/photo_wm_classic.jpg')
w, h = im.size
# 找到水印条带（底部白色通栏）：从底往上扫，找第一行非白
px = im.convert('RGB').load()
ys = []
for y in range(h - 1, int(h * 0.7), -1):
    r, g, b = px[w // 2, y]
    if r > 200 and g > 200 and b > 200:
        ys.append(y)
top = min(ys) if ys else int(h * 0.84)
print('bar top', top, 'height', h - top)
bar = im.crop((0, max(0, top - 30), w, h))
bar.save('promo/watermark/bar_zoom.png')
# 左右两半放大
half = (w - 0) // 2
bar.crop((0, 0, half + 80, bar.size[1])).save('promo/watermark/bar_left2.png')
bar.crop((half - 80, 0, w, bar.size[1])).save('promo/watermark/bar_right2.png')
print(bar.size)
