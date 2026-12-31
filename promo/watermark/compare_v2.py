# -*- coding: utf-8 -*-
"""合成一张「小图看全貌」的对比图：三张缩略并排 + 水印条带放大。"""
from PIL import Image
imgs = [('经典', 'photo_wm_classic.jpg'), ('M9 暖金', 'photo_wm_m9.jpg'), ('M3 银盐', 'photo_wm_m3.jpg')]
tw, th = 600, 400
gap = 24
W = tw * 3 + gap * 2
canvas = Image.new('RGB', (W, th * 2 + gap), (18, 18, 20))
for i, (name, fn) in enumerate(imgs):
    im = Image.open('promo/watermark/' + fn).convert('RGB').resize((tw, th), Image.LANCZOS)
    canvas.paste(im, (i * (tw + gap), 0))
canvas.save('promo/watermark/compare_v2.jpg', quality=92)
print(canvas.size)
