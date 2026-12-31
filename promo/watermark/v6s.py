from PIL import Image
im = Image.open('promo/watermark/scene_v6.png')
im.resize((1500,1000), Image.LANCZOS).save('promo/watermark/v6_small.jpg', quality=92)
