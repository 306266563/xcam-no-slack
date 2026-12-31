from PIL import Image
im = Image.open('promo/watermark/photo_wm_classic.jpg')
w,h = im.size
# 顶部天空、左下、右侧细节
im.crop((0,0,w,int(h*0.62))).resize((1200,int(1200*h*0.62/w))).save('promo/watermark/look_top.jpg', quality=92)
im.crop((int(w*0.30),int(h*0.42),w,int(h*0.78))).save('promo/watermark/look_mid.jpg', quality=92)
print(h)
