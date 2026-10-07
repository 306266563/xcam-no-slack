#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
解 Android sparse 镜像 + 解析 liblp (super.img) 元数据，列出逻辑分区。

为什么要自己做：super.img 是 sparse 格式，LP 元数据在**展开后**的偏移 4096，
不能直接按文件偏移读。需要先把 sparse chunk 索引建好，再按逻辑偏移读。
"""
import struct, sys, os

SPARSE_MAGIC = 0xED26FF3A
CHUNK_RAW, CHUNK_FILL, CHUNK_DONT_CARE, CHUNK_CRC32 = 0xCAC1, 0xCAC2, 0xCAC3, 0xCAC4


class SparseImage:
    """把 sparse 镜像抽象成"可按逻辑偏移读"的对象。"""

    def __init__(self, path):
        self.path = path
        self.f = open(path, 'rb')
        hdr = self.f.read(28)
        (magic, major, minor, fhsz, chsz, blk, total_blks,
         total_chunks, csum) = struct.unpack('<IHHHHIIII', hdr)
        if magic != SPARSE_MAGIC:
            raise SystemExit('不是 sparse 镜像: 0x%08X' % magic)
        self.blk_size = blk
        self.total_blks = total_blks
        self.total_chunks = total_chunks
        self.logical_size = total_blks * blk

        # 建 chunk 索引：(逻辑块号, 类型, 文件偏移, 块数)
        self.chunks = []
        off = fhsz
        for _ in range(total_chunks):
            self.f.seek(off)
            c = self.f.read(12)
            ctype, _res, csz, tsz = struct.unpack('<HHII', c)
            self.chunks.append((ctype, off, csz))
            off += tsz

    def read_logical(self, logical_off, length):
        """读逻辑范围内的字节（跨越多个 chunk 也行）。"""
        out = bytearray()
        remaining = length
        pos = logical_off
        while remaining > 0:
            blk_idx = pos // self.blk_size
            in_blk = pos % self.blk_size
            # 线性找 chunk（183 个，够快；不做二分也 OK）
            cur = 0
            found = None
            for ctype, coff, csz in self.chunks:
                if blk_idx < cur + csz:
                    found = (ctype, coff, cur, csz)
                    break
                cur += csz
            if not found:
                out.extend(b'\x00' * remaining)
                break
            ctype, coff, cstart, csz = found
            blk_in_chunk = blk_idx - cstart
            if ctype == CHUNK_DONT_CARE:
                take = min(remaining, self.blk_size - in_blk)
                out.extend(b'\x00' * take)
                pos += take
                remaining -= take
                continue
            if ctype == CHUNK_FILL:
                self.f.seek(coff + 12)
                fill = self.f.read(4)
                take = min(remaining, self.blk_size - in_blk)
                out.extend(fill[:1] * take)
                pos += take
                remaining -= take
                continue
            # RAW
            data_start = coff + 12 + blk_in_chunk * self.blk_size + in_blk
            take = min(remaining, self.blk_size - in_blk)
            self.f.seek(data_start)
            out.extend(self.f.read(take))
            pos += take
            remaining -= take
        return bytes(out)


# ---- LP 元数据结构 ----
LP_GEOM_MAGIC = 0x616C4467
LP_HDR_MAGIC = 0x414C5030
LP_RESERVED = 4096
LP_GEOM_SIZE = 4096

# LpMetadataPartition: name[36] + attributes u32 + first_extent_index u32
#                     + num_extents u32 + group_index u32 = 52
PART_SIZE = 52
# LpMetadataExtent: num_sectors u64 + target_type u32 + target_data u64
#                   + target_source u32 = 24
EXT_SIZE = 24


def extract(img, parts, exts, name, outpath):
    """把指定逻辑分区按 extent 拷成独立镜像文件。"""
    for pname, fei, ne, gi in parts:
        if pname != name:
            continue
        with open(outpath, 'wb') as out:
            for k in range(ne):
                ns, tt, td, ts = exts[fei + k]
                nbytes = ns * 512
                if tt != 0:          # 非 LINEAR 直接补零
                    out.write(b'\x00' * nbytes)
                    continue
                # ⚠ target_data 的单位是 **512 字节扇区**，不是字节！
                #   这是实测确定的关键点：三个分区独立验证
                #     odm_a       2048     *512 = 1,048,576   -> 扫到 EROFS ✓
                #     odm_dlkm_a  38912    *512 = 19,922,944  -> 扫到 EROFS ✓
                #     product_a   40960    *512 = 20,971,520  -> 扫到 EROFS ✓
                #   按字节理解会得到一个落在 super 元数据区里的荒谬偏移。
                base = td * 512
                CH = 8 * 1024 * 1024
                done = 0
                while done < nbytes:
                    take = min(CH, nbytes - done)
                    out.write(img.read_logical(base + done, take))
                    done += take
        return True
    return False


def main():
    if len(sys.argv) < 2:
        raise SystemExit('用法: python lpunpack.py <super.img> [--extract 分区名 输出文件]')
    img = SparseImage(sys.argv[1])
    print('=== sparse 信息 ===')
    print('  块大小     : %d' % img.blk_size)
    print('  总块数     : %d' % img.total_blks)
    print('  展开后大小 : %.2f GB' % (img.logical_size / 1024 ** 3))
    print('  chunk 数   : %d' % img.total_chunks)

    # 先读前 32 MB 逻辑数据，元数据肯定在里面
    head = img.read_logical(0, 32 * 1024 * 1024)

    print('\n=== LP geometry (偏移 4096) ===')
    g = head[LP_RESERVED:LP_RESERVED + 64]
    magic, ssize = struct.unpack('<II', g[:8])
    if magic != LP_GEOM_MAGIC:
        raise SystemExit('  geometry magic 不匹配: 0x%08X' % magic)
    meta_max, slot_cnt, lb_size = struct.unpack('<III', g[40:52])
    print('  magic=0x%08X struct_size=%d' % (magic, ssize))
    print('  metadata_max_size=%d  slot_count=%d  logical_block_size=%d'
          % (meta_max, slot_cnt, lb_size))

    # 元数据头位置：**扫描定位**而不是套公式。
    #
    # 为什么不用标准公式：liblp 的通用算法是
    #   LP_RESERVED + (LP_GEOM_SIZE + metadata_max_size) * (1 + slot)
    # 但实测这个 MTK 的 super.img 布局不一样 —— 公式算出来是 73728，
    # 那里全是 0；真正的头在 12288。扫描发现头部魔数出现在：
    #   12288, 77824, 143360（主元数据 3 个 slot，间隔 65536）
    #   208896, 274432, 339968（备份那 3 个）
    # 所以直接扫第一个 0x414C5030 更可靠，也不会被不同厂商的布局差异坑到。
    hdr_magic = b'\x30\x50\x4c\x41'
    meta_off = head.find(hdr_magic)
    if meta_off < 0:
        raise SystemExit('  扫描不到 LP 元数据头（0x414C5030）')
    h = head[meta_off:meta_off + 128]
    hm, hmaj, hmin, hsz = struct.unpack('<IHHI', h[:12])
    if hm != LP_HDR_MAGIC:
        raise SystemExit('  头部 magic 不匹配: 0x%08X' % hm)
    tsize = struct.unpack('<I', h[44:48])[0]
    print('\n=== LP 元数据头 (偏移 %d) ===' % meta_off)
    print('  magic=0x%08X 版本=%d.%d header_size=%d tables_size=%d'
          % (hm, hmaj, hmin, hsz, tsize))

    # 四个表描述符，偏移 80/92/104/116
    def desc(o):
        return struct.unpack('<III', h[o:o + 12])
    d_parts, d_exts, d_groups, d_bdevs = desc(80), desc(92), desc(104), desc(116)
    print('  partitions   : off=%d num=%d esz=%d' % d_parts)
    print('  extents      : off=%d num=%d esz=%d' % d_exts)
    print('  groups       : off=%d num=%d esz=%d' % d_groups)
    print('  block_devices: off=%d num=%d esz=%d' % d_bdevs)

    tables = head[meta_off + hsz: meta_off + hsz + tsize]

    # 解析分区表
    print('\n=== 逻辑分区 ===')
    parts = []
    for i in range(d_parts[1]):
        o = d_parts[0] + i * d_parts[2]
        e = tables[o:o + PART_SIZE]
        name = e[:36].split(b'\x00')[0].decode('utf-8', 'replace')
        attrs, fei, ne, gi = struct.unpack('<IIII', e[36:52])
        parts.append((name, fei, ne, gi))

    # 解析 extent 表
    exts = []
    for i in range(d_exts[1]):
        o = d_exts[0] + i * d_exts[2]
        e = tables[o:o + EXT_SIZE]
        ns, tt, td, ts = struct.unpack('<QIQI', e)
        exts.append((ns, tt, td, ts))

    tgt = {'LINEAR': 0, 'ZERO': 1, 'ANDROID_VERITY': 2, 'ANDROID_MERGE': 3}
    for name, fei, ne, gi in parts:
        total = 0
        for k in range(ne):
            total += exts[fei + k][0] * 512
        flag = ''
        if attrs & 1:
            flag += ' READONLY'
        if attrs & 2:
            flag += ' (slot-suffixed)'
        print('  %-24s %10.1f MB   extents=%d  group=%d%s'
              % (name, total / 1024 ** 2, ne, gi, flag))

    # 提取模式
    if len(sys.argv) >= 5 and sys.argv[2] == '--extract':
        tname, tout = sys.argv[3], sys.argv[4]
        print('\n=== 提取 %s -> %s ===' % (tname, tout))
        ok = extract(img, parts, exts, tname, tout)
        if ok:
            print('  ✅ 完成，大小 %.1f MB' % (os.path.getsize(tout) / 1024 ** 2))
        else:
            print('  ❌ 找不到分区 %s' % tname)
        return

    # 重点分区在哪个 block device
    print('\n=== 关注分区的 extent 明细 ===')
    for name, fei, ne, gi in parts:
        if not any(name.startswith(p2) for p2 in ('vendor', 'odm', 'product', 'system')):
            continue
        print('  --- %s ---' % name)
        for k in range(min(ne, 8)):
            ns, tt, td, ts = exts[fei + k]
            tname = [k2 for k2, v in tgt.items() if v == tt]
            print('    extent%d: sectors=%d type=%s target_data=%d -> 实际偏移 %.2f MB'
                  % (k, ns, tname[0] if tname else tt, td, td * 512 / 1024 ** 2))
        if ne > 8:
            print('    ... 共 %d 个 extent' % ne)


if __name__ == '__main__':
    main()
