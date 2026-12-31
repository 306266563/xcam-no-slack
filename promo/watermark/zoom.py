from PIL import Image
im = Image.open('promo/watermark/photo_wm_classic.jpg')
w,h = im.size
bar = im.crop((0, int(h*0.82), w, h))
bar.save('promo/watermark/bar_zoom.png')
print(bar.size)
