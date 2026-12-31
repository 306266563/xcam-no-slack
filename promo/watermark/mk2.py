from PIL import Image
import sys
sys.path.insert(0, 'promo/watermark')
from exifwrite import build_exif_tiff

src = sys.argv[1] if len(sys.argv) > 1 else 'promo/watermark/scene_v2.png'
im = Image.open(src).convert('RGB')
ex = build_exif_tiff('Xiaomi 15 Ultra', exposure=(1, 1000), fnum=(28, 10), focal=(1200, 10), iso=3200,
                     date='2026:12:30 17:42:08', lat=30.2592, lon=120.1510)
im.save('promo/watermark/photo_src.jpg', 'JPEG', quality=95, subsampling=0, exif=ex)
r = Image.open('promo/watermark/photo_src.jpg').getexif()
print('model', r.get(272))
print('exif', dict(r.get_ifd(0x8769)))
print('gps', dict(r.get_ifd(0x8825)))
print('wrote photo_src.jpg', im.size)
