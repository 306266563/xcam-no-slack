from PIL import Image
im = Image.open('promo/watermark/scene_v5.png')
im.crop((900, 1000, 2100, 1500)).save('promo/watermark/v5_crop_center.png')
im.crop((0, 1000, 1300, 1300)).save('promo/watermark/v5_crop_left.png')
