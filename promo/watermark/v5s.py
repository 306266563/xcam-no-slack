from PIL import Image
im = Image.open('promo/watermark/scene_v5.png')
im.resize((1500,1000), Image.LANCZOS).save('promo/watermark/v5_small.jpg', quality=92)
