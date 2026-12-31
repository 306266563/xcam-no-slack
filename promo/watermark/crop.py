from PIL import Image
for n in ['photo_wm_classic','photo_wm_m9','photo_wm_m3']:
    im = Image.open(f'promo/watermark/{n}.jpg')
    w,h = im.size
    im.crop((0, int(h*0.80), w, h)).save(f'promo/watermark/{n}_bar.png')
    print(n, im.size)
