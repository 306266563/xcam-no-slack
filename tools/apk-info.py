#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
APK 信息提取 —— 为相机模块找「真实键名」和「配置文件」

用途与边界（先读这段，避免期待错位）：
  能做的：拆包、列结构、从 DEX 与 .so 里提取字符串、导出 assets/res 里的文本
  不能做的：把"算法"抽出来。APK 里的算法要么是 DEX 字节码（反编译只能得到近似
            Java），要么是 ARM 机器码（只能得到汇编），要么是模型权重（依赖它
            自己的推理框架）。**没有源码就等于没有算法，搬不走。**

本工具真正的价值：**挖出相机 App 实际读取的属性名/键名**。
  模块目前的键名大多是按公开文档推断的，如果 App 里能找到
  persist.vendor.camera.* 这类字面量，那就是最可靠的依据。

用法：
  apk-info.py <apk> list                    列包内结构
  apk-info.py <apk> strings [关键字]        提取 DEX/SO 字符串（可过滤）
  apk-info.py <apk> props                   专门找相机属性名
  apk-info.py <apk> assets                  导出 assets/ 与 res/raw/ 的文本文件
"""
import sys, os, re, zipfile, collections

# 相机属性/键名的形态
PROP_PATTERNS = [
    re.compile(rb'persist\.vendor\.camera[\w.]*'),
    re.compile(rb'persist\.vendor\.mtk\.camera[\w.]*'),
    re.compile(rb'vendor\.camera[\w.]*'),
    re.compile(rb'ro\.camera[\w.]*'),
    re.compile(rb'camera\.hal[\w.]*'),
    re.compile(rb'override[A-Z][A-Za-z0-9_]{3,40}'),
    re.compile(rb'(?:enable|disable|use|force)[A-Z][A-Za-z0-9_]{3,40}'),
]


def printable_runs(data, minlen=6):
    """从二进制里抽可打印 ASCII 串（连续的可见字符）。"""
    out = []
    cur = bytearray()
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


def dex_strings(data):
    """从 DEX 的字符串表里取字符串。

    DEX 头 112 字节，偏移 0x38 处是 string_ids_size、0x3C 处是 string_ids_off。
    每个 string_id 是 4 字节偏移，指向 string_data_item：
      uleb128 的 utf16_size，然后是 MUTF-8 结尾带 \\0 的字符串。
    这里为求稳，直接用「可打印串扫描」代替完整 MUTF-8 解析 —— 对找键名足够，
    而且不会因为畸形 DEX 崩掉。
    """
    return printable_runs(data, minlen=5)


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return
    apk, cmd = sys.argv[1], sys.argv[2]
    if not os.path.isfile(apk):
        raise SystemExit('找不到文件: %s' % apk)

    z = zipfile.ZipFile(apk)
    names = z.namelist()

    if cmd == 'list':
        print('=== %s ===' % os.path.basename(apk))
        print('  条目数: %d' % len(names))
        # 按顶层分类统计
        top = collections.Counter()
        for n in names:
            top[n.split('/')[0] if '/' in n else '(根目录)'] += 1
        for k, v in top.most_common():
            print('    %-24s %d 个文件' % (k, v))
        print()
        print('  最大的 15 个文件:')
        infos = sorted(z.infolist(), key=lambda i: -i.file_size)[:15]
        for i in infos:
            print('    %10.2f MB  %s' % (i.file_size / 1024 / 1024, i.filename))
        print()
        print('  原生库 (lib/):')
        for n in names:
            if n.startswith('lib/') and n.endswith('.so'):
                print('    %-58s %8.2f MB' % (n, z.getinfo(n).file_size / 1024 / 1024))
        print()
        print('  assets/ 与 res/raw/ 里的可疑配置文件:')
        for n in names:
            if (n.startswith('assets/') or n.startswith('res/raw/')):
                low = n.lower()
                if any(low.endswith(e) for e in
                       ('.json', '.xml', '.txt', '.cfg', '.conf', '.bin', '.param',
                        '.tflite', '.lut', '.csv', '.dat', '.ini')):
                    print('    %-58s %8.2f KB' % (n, z.getinfo(n).file_size / 1024))
        z.close()
        return

    if cmd in ('strings', 'props'):
        kw = sys.argv[3].lower().encode() if len(sys.argv) > 3 and cmd == 'strings' else None
        hits = collections.Counter()

        for n in names:
            if not (n.endswith('.dex') or n.endswith('.so')):
                continue
            try:
                data = z.read(n)
            except Exception:
                continue
            for s in printable_runs(data, minlen=5):
                if kw and kw not in s.lower():
                    continue
                # props 模式：只留像属性/键名的
                if cmd == 'props':
                    if not any(p.search(s) for p in PROP_PATTERNS):
                        continue
                hits[s] += 1

        print('=== %s（%s）===' % (os.path.basename(apk),
                                  '相机属性名' if cmd == 'props' else '字符串'))
        print('  命中 %d 条唯一串' % len(hits))
        print()
        for s, c in sorted(hits.items(), key=lambda kv: (-kv[1], kv[0])):
            try:
                t = s.decode('utf-8')
            except Exception:
                t = repr(s)
            print('  %-64s x%d' % (t[:64], c))
        z.close()
        return

    if cmd == 'assets':
        outdir = os.path.splitext(os.path.basename(apk))[0] + '-assets'
        os.makedirs(outdir, exist_ok=True)
        n_ok = 0
        for n in names:
            if not (n.startswith('assets/') or n.startswith('res/raw/')):
                continue
            try:
                data = z.read(n)
            except Exception:
                continue
            # 只导出看起来是文本的，避免倒出一堆图片/模型
            sample = data[:4096]
            if not sample:
                continue
            printable = sum(1 for b in sample if 9 <= b < 127)
            if printable / len(sample) < 0.9:
                continue
            dst = os.path.join(outdir, n.replace('/', '_'))
            with open(dst, 'wb') as f:
                f.write(data)
            n_ok += 1
            print('  %-58s %8d 字节' % (n, len(data)))
        print('\n  已导出 %d 个文本文件到 %s' % (n_ok, outdir))
        z.close()
        return

    print(__doc__)


if __name__ == '__main__':
    main()
