from PIL import Image
im = Image.open('promo/watermark/photo_wm_classic.jpg')
im.resize((900, 600)).save('promo/watermark/thumb_classic.jpg', quality=92)
im2 = Image.open('promo/watermark/photo_wm_m9.jpg')
im2.resize((900, 600)).save('promo/watermark/thumb_m9.jpg', quality=92)
im3 = Image.open('promo/watermark/photo_wm_m3.jpg')
im3.resize((900, 600)).save('promo/watermark/thumb_m3.jpg', quality=92)
