#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
EROFS 镜像读取器（Windows 上 7-Zip 不支持 EROFS，所以自己写）

用途：从小米固件的 super.img 拆出的 vendor/odm 分区里读相机配置。
这些分区是 EROFS（Enhanced Read-Only File System），可能带 LZ4 压缩。

实测踩过的坑（都写在这里，省得再摸一遍）：
  1. 指纹识别：super.img 是 sparse，LP 元数据在展开后的偏移处，不能按文件偏移读
     -> 见 lpunpack.py
  2. LP 元数据头位置：标准公式给出 73728，实测在 12288 -> 用扫描定位
  3. LpMetadataExtent.target_data 单位是 **512 字节扇区**，不是字节
  4. EROFS inode 里的 xattr 头是 12 + 4*(count-1) 字节，inline 数据在它**之后**，
     漏算这 16 字节会把目录数据读错位（表现为 nameoff=0、目录项数=0）
"""
import struct, sys, os
sys.setrecursionlimit(10000)

EROFS_MAGIC = 0xE0F5E1E2
S_IFMT, S_IFDIR, S_IFREG, S_IFLNK = 0o170000, 0o040000, 0o100000, 0o120000

LAYOUT = {0: 'FLAT_PLAIN', 1: 'COMPRESSED_FULL', 2: 'FLAT_INLINE',
          3: 'COMPRESSED_COMPACT', 4: 'CHUNK_BASED'}


class Erofs:
    def __init__(self, path):
        self.f = open(path, 'rb')
        self.f.seek(1024)
        sb = self.f.read(128)
        magic = struct.unpack('<I', sb[:4])[0]
        if magic != EROFS_MAGIC:
            raise SystemExit('不是 EROFS 镜像: 0x%08X' % magic)
        # 严格按 Linux v5.15 fs/erofs/erofs_fs.h 的 erofs_super_block 布局解析：
        #   0:magic(4) 4:checksum(4) 8:feature_compat(4) 12:blkszbits(1) 13:sb_extslots(1)
        #   14:root_nid(2) 16:inos(8) 24:build_time(8) 32:build_nsec(4)
        #   36:blocks(4) 40:meta_blkaddr(4) 44:xattr_blkaddr(4) 48:uuid(16) 64:volume_name(16)
        #   80:feature_incompat(4)
        self.blkszbits = sb[12]
        self.blk = 1 << self.blkszbits
        self.root_nid = struct.unpack('<H', sb[14:16])[0]
        self.blocks = struct.unpack('<I', sb[36:40])[0]
        self.meta_blkaddr = struct.unpack('<I', sb[40:44])[0]
        self.xattr_blkaddr = struct.unpack('<I', sb[44:48])[0]
        vol = sb[64:80].rstrip(b'\x00').decode('utf-8', 'replace')
        if vol:
            self.volume_name = vol
        self.feat_incompat = struct.unpack('<I', sb[80:84])[0]
        self.lz4 = bool(self.feat_incompat & 0x1)   # bit0 = LZ4_0PADDING
        # 被跳过的目录记在这里。宁可最后报一句「跳过 N 个」，
        # 也不要静默给出一份看着完整、其实缺项的列表 —— 那比报错更误事。
        self.errors = []

    # ---- 基础 ----
    def inode_off(self, nid):
        return self.meta_blkaddr * self.blk + nid * 32

    def read_at(self, off, n):
        self.f.seek(off)
        return self.f.read(n)

    @staticmethod
    def xattr_ibody_size(count):
        if not count:
            return 0
        return 12 + 4 * (count - 1)

    def inode(self, nid):
        """返回 (mode, size, layout, i_u, data_off, tail_size)"""
        off = self.inode_off(nid)
        raw = self.read_at(off, 64)
        # ⚠ 镜像被截断时（实测：文件 144MB 但声明 1.45GB），
        #   inode 偏移会越界。这里给出明确异常，由调用方跳过 ——
        #   而不是让 struct.unpack 抛一个看不出原因的错。
        if len(raw) < 32:
            total = os.fstat(self.f.fileno()).st_size
            want = self.blocks * self.blk
            raise ValueError(
                'inode 越界: nid=%d 要读到第 %d 字节，镜像只有 %d 字节'
                '（超块声明 %d 字节，缺 %.1f%%）'
                % (nid, off + 32, total, want,
                   100.0 - total * 100.0 / want if want else 0.0))
        fmt, xattr, mode, nlink = struct.unpack('<HHHH', raw[:8])
        version = fmt & 1
        # v1（32 字节 inode）: i_size 是 __le32 @8
        # v2（64 字节 inode）: i_size 是 __le64 @8；只读低 32 位会把大文件截断
        size = (struct.unpack('<Q', raw[8:16])[0] if version
                else struct.unpack('<I', raw[8:12])[0])
        i_u = struct.unpack('<I', raw[16:20])[0]
        layout = (fmt >> 1) & 7
        isize = 32 if version == 0 else 64
        xcnt = xattr & 0xff
        xsz = self.xattr_ibody_size(xcnt)
        data_off = off + isize + xsz
        return mode, size, layout, i_u, data_off, isize + xsz, off, isize, xsz

    # ---- 目录 ----
    def listdir(self, nid):
        try:
            mode, size, layout, i_u, data_off, tail, _io, _is, _xs = self.inode(nid)
        except Exception as e:
            # 读不到就当空目录继续走，但**必须记下来** —— 静默丢项会让人
            # 拿一份缺项的列表当完整结果用（/vendor/etc 只出 86 项就是这么来的）。
            self.errors.append((nid, str(e)))
            return []
        if (mode & S_IFMT) != S_IFDIR:
            return []
        # ⚠ 不能直接 read_at(data_off, size)：
        #   layout 2（FLAT_INLINE）的内联部分只到 inode 所在块的末尾为止，
        #   超出部分在 i_u 指向的块里。大目录（/vendor/etc、/odm/etc 这类）必然
        #   超出一个块，直读会把相邻 inode 的原始字节当成目录数据，
        #   表现为「名字整段丢失、目录项算少」——这正是之前 /vendor/etc 只
        #   列出 41 项的原因。统一交给 read_file 走「内联 + 剩余块」两段拼接。
        data = self.read_file(nid, size)
        if len(data) < 12:
            return []
        # ⚠ 目录数据跨块时，**每一块都有自己的一套 dirent 数组**：
        #   块首那个 dirent 的 nameoff = 本块内 dirent 数组的总字节数，
        #   名字从它之后开始，noff 也是**相对本块块首**的偏移。
        #   只按开头那一块算，就只列得出第一块里的项 ——
        #   实测 /vendor/etc（vili）只出 86 项，实际 273 项。
        out = []
        for boff in range(0, len(data), self.blk):
            chunk = data[boff:boff + self.blk]
            if len(chunk) < 12:
                break
            nameoff0 = struct.unpack('<H', chunk[8:10])[0]
            cnt = nameoff0 // 12
            if cnt <= 0:
                continue
            ents = []
            for i in range(cnt):
                o = i * 12
                if o + 12 > len(chunk):
                    break
                enid, noff, ftype, _ = struct.unpack('<QHBB', chunk[o:o + 12])
                ents.append((noff, enid, ftype))
            # ⚠ EROFS 的 dirent 数组是按**名字字典序**排的，nameoff 并不是
            #   升序，所以不能拿"下一个 dirent 的 nameoff"当本项名字的结尾
            #   （那样会切出 `-pnscr.conflib`、`_audio.xmlmedia_codecs_goo`
            #   这种前一项尾巴粘后一项开头的名字）。先按偏移排序，
            #   每一项的结尾才是排序后紧邻的下一个偏移。
            ents.sort()
            for j, (noff, enid, ftype) in enumerate(ents):
                nxt = ents[j + 1][0] if (j + 1) < len(ents) else len(chunk)
                # ⚠ noff 是**本块内的绝对偏移**，不要再加 nameoff0。
                #   实测：/odm 根目录 89 字节，dirent 的 nameoff 依次是
                #   72,73,75,78,81,84，正好对应名字 ".", "..", "bin", "etc",
                #   "lib", "lib64" 在块数据里的起始位置。多加一次 nameoff0
                #   会读到越界 → 名字变空 → 递归进自己 → 无限循环。
                if noff < nameoff0 or noff >= nxt:
                    continue
                nm = chunk[noff:nxt].decode('utf-8', 'replace')
                # 切进 dirent 数组或填充区时会切出带 NUL / 控制字符的"名字"，
                # 那不是文件名：宁可少几项，也不要往结果里掺脏数据。
                if not nm or any(c < ' ' or c == '\x7f' for c in nm):
                    continue
                out.append((nm, enid, ftype))
        return out

    # ---- 文件数据 ----
    def read_file(self, nid, size):
        mode, fsize, layout, i_u, data_off, tail, ioff, isize, xsz = self.inode(nid)
        if size is None:
            size = fsize
        if layout == 2:
            # ⚠ FLAT_INLINE 不是"全部内联"，而是"**开头内联 + 其余在数据块**"。
            #   实测：/vendor/lib64 是 FLAT_INLINE 但 size=38392（远超一个块），
            #   当全内联读会把后面 34KB 的无关元数据当成目录数据，
            #   表现是 nameoff 乱掉、目录项数算不出来。
            #   正确做法：内联部分读到 inode 所在块的末尾为止，其余从 i_u 块开始。
            blk_end = ((data_off // self.blk) + 1) * self.blk
            inline_len = min(size, blk_end - data_off)
            out = bytearray(self.read_at(data_off, inline_len))
            rest = size - inline_len
            if rest > 0:
                out.extend(self.read_at(i_u * self.blk, rest))
            return bytes(out)
        if layout == 0:                       # FLAT_PLAIN
            return self.read_at(i_u * self.blk, size)
        if layout in (1, 3):                  # 压缩
            return self._read_compressed(ioff, isize, xsz, size)
        return b''

    def _read_compressed(self, ioff, isize, xsz, size):
        """LZ4 压缩数据。

        实测踩坑（这是第二遍才对的）：
          · 压缩 inode 的 i_u 存的是 z_advise 位域，**不是块地址**
          · 索引前面还有一个 8 字节的 z_erofs_map_header
              struct z_erofs_map_header {
                  __le32 h_reserved1;   // COMPACT 时是 tailextent_headlcn
                  __le16 h_advise;
                  __u8   h_algorithmtype;
                  __u8   h_clusterbits;
              };
            漏掉这 8 字节会把索引整体错位，读出来的是别的文件的 ELF 数据。
          · 位置都要 8 字节对齐
        """
        try:
            import lz4.block as lz4b
        except Exception:
            return b''

        map_pos = (ioff + isize + xsz + 7) & ~7
        hdr = self.read_at(map_pos, 8)
        if len(hdr) < 8:
            return b''
        _resv, _adv, _alg, cbits = struct.unpack('<IHBB', hdr)
        lclusterbits = self.blkszbits + (cbits & 7)
        lsize = 1 << lclusterbits
        nclusters = (size + lsize - 1) // lsize
        idx_pos = (map_pos + 8 + 7) & ~7
        idx = self.read_at(idx_pos, nclusters * 8)

        out = bytearray()
        i = 0
        while i < nclusters and len(out) < size:
            o = i * 8
            if o + 8 > len(idx):
                break
            advise, clusofs, val = struct.unpack('<HHI', idx[o:o + 8])
            t = advise & 3
            if t == 0:                        # PLAIN：该簇未压缩，原样存放
                # ⚠ 必须夹到非负：截断镜像或元数据异常时 min() 可能算出负数，
                #   而 read() 收到负长度会抛 ValueError（看不出原因）。
                want = min(lsize - clusofs, size - len(out))
                if want <= 0:
                    i += 1
                    continue
                out.extend(self.read_at(val * self.blk + clusofs, want))
                i += 1
                continue
            if t == 2:                        # NONHEAD：不应作为起点
                i += 1
                continue
            # HEAD：压缩段起点，往后扫 NONHEAD 找段尾
            j = i + 1
            while j < nclusters and j * 8 + 8 <= len(idx):
                a2 = struct.unpack('<H', idx[j * 8:j * 8 + 2])[0]
                if (a2 & 3) != 2:
                    break
                j += 1
            src = val * self.blk + clusofs
            if j < nclusters and j * 8 + 8 <= len(idx):
                nxt = struct.unpack('<I', idx[j * 8 + 4:j * 8 + 8])[0] * self.blk
                clen = nxt - src
            else:
                clen = 0
            raw = None
            # 段长未知时给一个宽松上界，LZ4 流自身会正常结束
            for trylen in ([clen] if clen > 0 else []) + [lsize, lsize + lsize // 2, lsize * 2]:
                if trylen <= 0:
                    continue
                try:
                    raw = lz4b.decompress(self.read_at(src, trylen),
                                          uncompressed_size=lsize)
                    break
                except Exception:
                    continue
            if raw is None:
                break
            out.extend(raw)
            i = j
        return bytes(out[:size])
    # ---- 遍历 ----
    def walk(self, nid=None, prefix='', _seen=None):
        if nid is None:
            nid = self.root_nid
        if _seen is None:
            _seen = set()
        if nid in _seen:          # 防环（硬链接/异常镜像都可能造成环）
            return
        _seen.add(nid)
        # listdir 自己已经兜底并把原因记进 self.errors，
        # 这里不再包一层 try —— 免得异常在这儿被吃掉、errors 里却什么都没有。
        entries = self.listdir(nid)
        for nm, enid, ftype in entries:
            if nm in ('.', '..'):
                continue
            p = prefix + '/' + nm
            if ftype == 2:
                yield ('d', p, enid)
                yield from self.walk(enid, p, _seen)
            else:
                yield ('f', p, enid)


def report_skips(fs):
    """把被迫跳过的目录报出来。

    没有就一声不吭；有就必须说清楚 —— 静默丢项是这个工具之前最大的问题：
    它给出的是**缺项的列表**，而调用方会拿它当完整结果用。
    """
    if not fs.errors:
        return
    print('\n⚠ 有 %d 个目录被跳过，结果可能不完整:' % len(fs.errors))
    for nid, why in fs.errors[:20]:
        print('   nid=%d  %s' % (nid, why))
    if len(fs.errors) > 20:
        print('   ... 还有 %d 个' % (len(fs.errors) - 20))


def main():
    if len(sys.argv) < 3:
        print('用法:')
        print('  erofs.py <img> list [路径过滤]')
        print('  erofs.py <img> cat <路径>')
        print('  erofs.py <img> find <关键字>')
        return
    img, cmd = sys.argv[1], sys.argv[2]
    fs = Erofs(img)
    print('EROFS blk=%d root_nid=%d blocks=%d 压缩=%s'
          % (fs.blk, fs.root_nid, fs.blocks, 'LZ4' if fs.lz4 else '无'))

    if cmd == 'list':
        flt = sys.argv[3] if len(sys.argv) > 3 else ''
        for kind, p, nid in fs.walk():
            if flt and flt.lower() not in p.lower():
                continue
            print('%s %s' % ('[D]' if kind == 'd' else '   ', p))
        report_skips(fs)
    elif cmd == 'find':
        key = sys.argv[3].lower()
        for kind, p, nid in fs.walk():
            if key in p.lower():
                print('%s %s' % ('[D]' if kind == 'd' else '   ', p))
        report_skips(fs)
    elif cmd == 'cat':
        target = sys.argv[3]
        for kind, p, nid in fs.walk():
            if p == target and kind == 'f':
                try:
                    mode, size, layout, i_u, doff, tail, ioff, isize, xsz = fs.inode(nid)
                    data = fs.read_file(nid, size)
                except Exception as e:
                    print('读取失败: %s' % e)
                    report_skips(fs)
                    return
                sys.stdout.write(data.decode('utf-8', 'replace'))
                report_skips(fs)
                return
        report_skips(fs)
        print('找不到: %s' % target)


if __name__ == '__main__':
    main()
