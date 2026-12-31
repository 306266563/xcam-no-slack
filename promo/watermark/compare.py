from PIL import Image
# 拼 2x2 对比图：classic / m9 / m3 三张整图 + 一张水印条特写
ims = [Image.open(f'promo/watermark/photo_wm_{k}.jpg').resize((900, 600)) for k in ['classic', 'm9', 'm3']]
bar = Image.open('promo/watermark/photo_wm_classic_bar.png')
bar = bar.resize((900, 120))
canvas = Image.new('RGB', (1800, 1320), (20, 20, 20))
canvas.paste(ims[0], (0, 0)); canvas.paste(ims[1], (900, 0)); canvas.paste(ims[2], (0, 600)); canvas.paste(bar, (900, 600 + 240))
canvas.save('promo/watermark/compare.jpg', quality=92)
print('ok')
