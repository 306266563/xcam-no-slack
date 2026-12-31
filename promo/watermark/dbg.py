from PIL import Image
im = Image.open('promo/watermark/photo_src.jpg')
ex = im.getexif()
print('IFD0:', dict(ex))
print('ExifIFD:', dict(ex.get_ifd(0x8769)))
print('GPS:', dict(ex.get_ifd(0x8825)))
print('size', im.size)
