#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Android boot/init_boot 镜像解析 —— 为「boot 里有没有影像算法」找实证

为什么要自己写：boot.img 不是文件系统，是 Android 自定义的容器
（magic "ANDROID!" + 头部 + kernel + ramdisk），7-Zip 只当成未知二进制。

支持 header version 0~4，ramdisk 压缩支持 gzip / lz4 / lzma / 未压缩。

用法:
  bootinfo.py <img> info            打印头部与各段信息
  bootinfo.py <img> list            列出 ramdisk 内容
  bootinfo.py <img> grep <关键字>   在 kernel 与 ramdisk 里搜关键字
  bootinfo.py <img> extract <dir>   导出 kernel 与 ramdisk
"""
import sys, os, struct, gzip, lzma, io


def parse_header(d):
    magic = d[:8]
    if magic != b'ANDROID!':
        raise SystemExit('不是 Android boot 镜像 (magic=%r)' % magic)

    # v0~v2 布局
    (kernel_size, kernel_addr, ramdisk_size, ramdisk_addr,
     second_size, second_addr, tags_addr, page_size,
     field9, os_version) = struct.unpack('<10I', d[8:48])
    name = d[48:64]
    cmdline = d[64:576]
    header_version = struct.unpack('<I', d[40:44])[0] if False else field9

    # header v3/v4 是另一套布局：header_version 在偏移 40
    # 用 header_version 字段判断（v0 的这一格是 page_size 之外的东西，
    # 实际上 v0 没有 header_version，靠 magic 之后的 page_size 合理性区分）
    ver = field9
    if ver not in (0, 1, 2, 3, 4):
        ver = 0
    return {
        'kernel_size': kernel_size, 'kernel_addr': kernel_addr,
        'ramdisk_size': ramdisk_size, 'ramdisk_addr': ramdisk_addr,
        'second_size': second_size, 'page_size': page_size,
        'os_version': os_version, 'name': name.rstrip(b'\x00'),
        'cmdline': cmdline.rstrip(b'\x00'), 'header_version': ver,
    }


def parse_header_v3(d):
    """header v3/v4：固定 4096 页，字段更少。"""
    (kernel_size, ramdisk_size, os_version, header_size) = struct.unpack('<4I', d[8:24])
    header_version = struct.unpack('<I', d[40:44])[0]
    cmdline = d[44:44 + 1536]
    return {
        'kernel_size': kernel_size, 'kernel_addr': 0,
        'ramdisk_size': ramdisk_size, 'ramdisk_addr': 0,
        'second_size': 0, 'page_size': 4096,
        'os_version': os_version, 'name': b'',
        'cmdline': cmdline.rstrip(b'\x00'), 'header_version': header_version,
    }


def decompress_ramdisk(raw):
    """识别并解开 ramdisk 压缩。返回 (数据, 算法名)。"""
    if raw[:2] == b'\x1f\x8b':
        return gzip.decompress(raw), 'gzip'
    if raw[:4] == b'\x04\x22\x4d\x18':
        try:
            import lz4.block
            # lz4 legacy frame：magic + 原始大小(4) + 压缩块
            size = struct.unpack('<I', raw[4:8])[0]
            return lz4.block.decompress(raw[8:], uncompressed_size=size), 'lz4-legacy'
        except Exception:
            pass
    if raw[:4] == b'\x02\x21\x4c\x18':
        return lz4.block.decompress(raw[4:]), 'lz4'
    if raw[:1] == b'\x5d' or raw[:6] == b'\xfd7zXZ\x00':
        return lzma.decompress(raw), 'lzma'
    if raw[:6] == b'070701':
        return raw, 'none(cpio)'
    return raw, 'unknown'


def cpio_list(data):
    """列出 cpio(newc) 归档里的文件名。"""
    out = []
    off = 0
    while off + 110 <= len(data):
        if data[off:off + 6] != b'070701':
            break
        def h(i):
            return int(data[off + 6 + i * 8: off + 6 + (i + 1) * 8], 16)
        namesize = h(11)
        filesize = h(6)
        name = data[off + 110: off + 110 + namesize - 1].decode('utf-8', 'replace')
        out.append((name, filesize))
        if name == 'TRAILER!!!':
            break
        off += 110 + namesize
        off = (off + 3) & ~3
        off += (filesize + 3) & ~3
    return out


def printable_runs(data, minlen=6):
    out, cur = [], bytearray()
    for b in data:
        if 32 <= b < 127:
            cur.append(b)
        else:
            if len(cur) >= minlen:
                out.append(bytes(cur))
            cur = bytearray()
    if len(cur) >= minlen:
        out.append(bytes(cur))
    return out


def load(path):
    with open(path, 'rb') as f:
        d = f.read()
    # 用 header_version 的合理性选布局
    v9 = struct.unpack('<I', d[40:44])[0]
    h = parse_header_v3(d) if v9 in (3, 4) else parse_header(d)
    ps = h['page_size'] or 4096
    off = ps                                   # 头部占 1 页
    def take(n):
        nonlocal off
        if n <= 0:
            return b''
        s = d[off:off + n]
        off += (n + ps - 1) // ps * ps
        return s
    kernel = take(h['kernel_size'])
    ramdisk = take(h['ramdisk_size'])
    second = take(h['second_size'])
    return h, kernel, ramdisk, second


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return
    img, cmd = sys.argv[1], sys.argv[2]
    h, kernel, ramdisk, second = load(img)

    if cmd == 'info':
        print('=== %s ===' % os.path.basename(img))
        print('  文件大小      : %.2f MB' % (os.path.getsize(img) / 1024 / 1024))
        print('  header 版本   : %d' % h['header_version'])
        print('  page size     : %d' % h['page_size'])
        print('  kernel        : %.2f MB' % (len(kernel) / 1024 / 1024))
        print('  ramdisk(压缩) : %.2f MB' % (len(ramdisk) / 1024 / 1024))
        print('  second        : %.2f MB' % (len(second) / 1024 / 1024))
        if h['name']:
            print('  产品名        : %s' % h['name'].decode('utf-8', 'replace'))
        print('  cmdline       : %s' % h['cmdline'].decode('utf-8', 'replace')[:300])
        rd, algo = decompress_ramdisk(ramdisk)
        print('  ramdisk 解压   : %s -> %.2f MB' % (algo, len(rd) / 1024 / 1024))
        # kernel 压缩识别
        for m, n in ((b'\x1f\x8b', 'gzip'), (b'\xfd7zXZ\x00', 'xz'),
                     (b'\x5d\x00\x00', 'lzma'), (b'\x04\x22\x4d\x18', 'lz4'),
                     (b'BZh', 'bzip2')):
            if kernel[:len(m)] == m:
                print('  kernel 压缩    : %s' % n)
                break
        else:
            print('  kernel 压缩    : 无（裸 Image）')
        return

    if cmd == 'list':
        rd, algo = decompress_ramdisk(ramdisk)
        files = cpio_list(rd)
        print('=== ramdisk 内容（%s，共 %d 项）===' % (algo, len(files)))
        for n, sz in files:
            print('  %9d  %s' % (sz, n))
        return

    if cmd == 'grep':
        key = sys.argv[3].lower().encode()
        rd, _ = decompress_ramdisk(ramdisk)
        # kernel 通常是 gzip/xz 压缩的，必须先解开再搜，
        # 否则字符串全在压缩流里，搜什么都是"无匹配"（会得出假结论）。
        kdata = kernel
        if kernel[:2] == b'\x1f\x8b':
            # ⚠ 不能用 gzip.decompress：kernel 后面有页对齐填充（0x00），
            #   gzip.decompress 会把填充当成"第二个 gzip 成员"，读到就抛异常，
            #   而且**抛异常时已解出的内容全丢** —— 结果是"解压失败 + 搜不到任何串"，
            #   很容易误判成"kernel 里没有算法"。
            #   正确做法：分块喂给 decompressobj，到 eof 就停，保留已解出的部分。
            import zlib
            _d = zlib.decompressobj(31)
            _out = bytearray()
            _CH = 1 << 20
            for _i in range(0, len(kernel), _CH):
                try:
                    _out += _d.decompress(kernel[_i:_i + _CH])
                except Exception:
                    break
                if _d.eof:
                    break
            if _out:
                kdata = bytes(_out)
                print('（kernel 已解压: %.1f MB -> %.1f MB%s）' %
                      (len(kernel) / 1048576, len(kdata) / 1048576,
                       '' if _d.eof else '，流未完整但可用'))
            else:
                print('（kernel 解压失败，结果不可信）')
        elif kernel[:6] == b'\xfd7zXZ\x00':
            try:
                kdata = lzma.decompress(kernel)
            except Exception:
                pass
        print('=== 在 kernel 里搜 %r ===' % key.decode())
        n = 0
        for s in printable_runs(kdata, 6):
            if key in s.lower():
                print('  %s' % s.decode('utf-8', 'replace')[:120]); n += 1
                if n >= 40:
                    print('  ...（截断）'); break
        if n == 0:
            print('  （无匹配）')
        print()
        print('=== 在 ramdisk 里搜 %r ===' % key.decode())
        n = 0
        for s in printable_runs(rd, 6):
            if key in s.lower():
                print('  %s' % s.decode('utf-8', 'replace')[:120]); n += 1
                if n >= 40:
                    print('  ...（截断）'); break
        if n == 0:
            print('  （无匹配）')
        return

    if cmd == 'extract':
        outdir = sys.argv[3]
        os.makedirs(outdir, exist_ok=True)
        with open(os.path.join(outdir, 'kernel'), 'wb') as f:
            f.write(kernel)
        rd, algo = decompress_ramdisk(ramdisk)
        with open(os.path.join(outdir, 'ramdisk.cpio'), 'wb') as f:
            f.write(rd)
        print('  已导出 kernel (%d 字节) 与 ramdisk.cpio (%d 字节, %s)'
              % (len(kernel), len(rd), algo))
        return

    print(__doc__)


if __name__ == '__main__':
    main()
