from PIL import Image
im = Image.open('promo/watermark/scene_v7.png')
im.resize((1500,1000), Image.LANCZOS).save('promo/watermark/v7_small.jpg', quality=92)
