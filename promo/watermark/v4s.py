from PIL import Image
im = Image.open('promo/watermark/scene_v4.png')
im.resize((1500,1000), Image.LANCZOS).save('promo/watermark/v4_small.jpg', quality=92)
