# -*- coding: utf-8 -*-
"""生成式底图 + 模块特点卡：把 xcam 水印宣传图配上一排特点。"""
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import pathlib

root = pathlib.Path("promo/watermark")
out = pathlib.Path("preview")
F = "C:/Windows/Fonts/msyhbd.ttc"
FR = "C:/Windows/Fonts/msyh.ttc"

def main(src, dst, title, cards, accent=(255, 196, 120)):
    im = Image.open(src).convert("RGB")
    W, H = im.size
    # 顶部压暗带，放标题
    overlay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)
    d.rectangle([0, 0, W, 420], fill=(10, 12, 18, 150))
    d.rectangle([0, H - 120, W, H], fill=(10, 12, 18, 120))
    im = Image.alpha_composite(im.convert("RGBA"), overlay).convert("RGB")
    d = ImageDraw.Draw(im)
    f_big = ImageFont.truetype(F, 96)
    f_sub = ImageFont.truetype(FR, 44)
    d.text((90, 70), title, font=f_big, fill=(255, 255, 255))
    d.text((96, 200), "xcam-no-slack · 相机不摆烂 · v1.8.10", font=f_sub, fill=accent)
    d.text((96, 250), "核心四项特点（核心特性，非全量）", font=f_sub, fill=(150, 158, 170))
    # 特点卡一排
    cw, ch = 620, 170
    gap = 40
    x0 = 90
    y0 = H - 250
    for i, (name, desc) in enumerate(cards):
        x = x0 + i * (cw + gap)
        d.rounded_rectangle([x, y0, x + cw, y0 + ch], 22, fill=(16, 18, 24), outline=(255, 196, 120), width=3)
        d.text((x + 30, y0 + 26), name, font=ImageFont.truetype(F, 46), fill=(255, 255, 255))
        d.text((x + 30, y0 + 96), desc, font=ImageFont.truetype(FR, 34), fill=(210, 214, 222))
    im.save(dst, quality=95)
    print("saved", dst, im.size)

if __name__ == "__main__":
    cards = [
        ("多帧合成", "1 帧 → 4~8 帧 · 噪声 1/√N"),
        ("M9 / M3 调色", "暖金 CCD · 银盐黑白"),
        ("徕卡水印", "型号 · 参数 · GPS · 四预设"),
        ("全程离线", "内存属性 · 断电即消失 · 可回滚"),
    ]
    main(root / "photo_gen_classic.jpg", out / "promo-watermark-gen-poster.jpg", "相机不摆烂", cards)
