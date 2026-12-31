import struct
from PIL import Image

def _ifd(entries, base):
    """entries: list of (tag, typ, count, payload_bytes)"""
    n = len(entries)
    out = struct.pack('<H', n)
    data = b''
    cur = base + 2 + n * 12 + 4
    for tag, typ, count, payload in entries:
        if len(payload) <= 4:
            out += struct.pack('<HHI', tag, typ, count) + payload.ljust(4, b'\x00')
        else:
            out += struct.pack('<HHI', tag, typ, count) + struct.pack('<I', cur)
            data += payload
            cur += len(payload)
    out += struct.pack('<I', 0)
    return out + data

def build_exif_tiff(model, exposure=(1, 1000), fnum=(28, 10), focal=(1200, 10), iso=3200,
                    date='2026:12:30 17:42:08', lat=30.2592, lon=120.1510):
    def ascii_e(tag, s):
        b = s.encode('ascii') + b'\x00'
        return (tag, 2, len(b), b)

    def rat_e(tag, num, den):
        return (tag, 5, 1, struct.pack('<II', num, den))

    def dms(v):
        v = abs(v)
        d = int(v); m = int((v - d) * 60); s = (v - d - m / 60) * 3600
        return struct.pack('<IIIIII', d, 1, m, 1, int(round(s * 10000)), 10000)

    exif_entries = [
        rat_e(0x829A, exposure[0], exposure[1]),
        rat_e(0x829D, fnum[0], fnum[1]),
        (0x8827, 3, 1, struct.pack('<H', iso) + b'\x00\x00'),
        rat_e(0x920A, focal[0], focal[1]),
        ascii_e(0x9003, date),
    ]
    gps_entries = [
        ascii_e(0x0001, 'N' if lat >= 0 else 'S'),
        (0x0002, 5, 3, dms(lat)),
        ascii_e(0x0003, 'E' if lon >= 0 else 'W'),
        (0x0004, 5, 3, dms(lon)),
    ]
    model_b = model.encode('ascii') + b'\x00'
    entries0 = [
        ascii_e(0x0110, model),
        (0x0112, 3, 1, struct.pack('<H', 1) + b'\x00\x00'),
        (0x8769, 4, 1, b'\x00\x00\x00\x00'),
        (0x8825, 4, 1, b'\x00\x00\x00\x00'),
    ]
    base = 8
    ifd0_size = len(_ifd(entries0, base))
    exif_off = base + ifd0_size
    gps_off = exif_off + len(_ifd(exif_entries, exif_off))
    entries0[2] = (0x8769, 4, 1, struct.pack('<I', exif_off))
    entries0[3] = (0x8825, 4, 1, struct.pack('<I', gps_off))
    tiff = b'II*\x00' + struct.pack('<I', base) + _ifd(entries0, base) + _ifd(exif_entries, exif_off) + _ifd(gps_entries, gps_off)
    return b'Exif\x00\x00' + tiff

if __name__ == '__main__':
    im = Image.new('RGB', (64, 64), (80, 90, 110))
    ex = build_exif_tiff('Xiaomi 15 Ultra')
    im.save('promo/watermark/_t.jpg', exif=ex)
    r = Image.open('promo/watermark/_t.jpg').getexif()
    print('IFD0', dict(r))
    print('Exif', dict(r.get_ifd(0x8769)))
    print('GPS', dict(r.get_ifd(0x8825)))
