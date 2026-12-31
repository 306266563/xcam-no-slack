from PIL import Image
im = Image.open('promo/watermark/photo_wm_classic.jpg')
w, h = im.size
im.resize((1500, 1000), Image.LANCZOS).save('promo/watermark/view_full.jpg', quality=90)
im.crop((int(w*0.40), int(h*0.55), w, int(h*0.86))).save('promo/watermark/view_bridge.jpg', quality=92)
