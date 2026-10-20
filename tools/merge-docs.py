# -*- coding: utf-8 -*-
"""合并 project-docs 里的重复文档。

做的是机械拼接，不重写内容：源文件原文保留，标题降一级，
前面加一节说明来自哪个文件。所以不会丢信息，git 里也能 diff。

用法: python tools/merge-docs.py [--dry]

注意：跑完这个脚本要配 tools/_fix-doc-refs.py 收尾 —— 它只扫带扩展名的
文件，无后缀脚本（xcam-fw、overrides.list）里的旧文档名得另补一遍。
两个脚本都跑完再删 _fix-doc-refs.py。
"""
import io
import os
import sys

DOCS = 'project-docs'

# (目标文件, 目标标题, 目标说明, [(源文件, 小节名), ...])
MERGES = [
    ('KEYS.md', '相机键名总表',
     '相机 App 与 CamX 的键名实证记录。原 APK-KEYS.md / CAMX-KEYS.md 并入本文件。',
     [('APK-KEYS.md', '相机 App 实测键名'),
      ('CAMX-KEYS.md', 'CamX 配置键与对照')]),

    ('FIRMWARE.md', '固件取证记录',
     '从原厂固件里取到的证据与历代固件对照。原 FIRMWARE-EVIDENCE.md / FIRMWARE-HISTORY.md 并入本文件。',
     [('FIRMWARE-EVIDENCE.md', '固件证据'),
      ('FIRMWARE-HISTORY.md', '固件版本历史')]),

    ('LEICA.md', '徕卡影像技术拆解',
     '徕卡模式与小米影像技术的研究记录。原 LEICA-MOMENT.md / LEICA-TECH-DECONSTRUCT.md 并入本文件。',
     [('LEICA-MOMENT.md', '徕卡模式'),
      ('LEICA-TECH-DECONSTRUCT.md', '技术拆解')]),

    ('ANALYSIS.md', '二进制与竞品分析',
     '库文件与竞品相机的对照分析。原 BINARY-ANALYSIS.md / GCAM-ANALYSIS.md 并入本文件。',
     [('BINARY-ANALYSIS.md', '二进制分析'),
      ('GCAM-ANALYSIS.md', '谷歌相机对照')]),

    ('STATE.md', '项目状态与交接',
     '当前进度、已知问题、下次接手要看什么。原 PROJECT-STATE.md / NEXT-SESSION.md 并入本文件。',
     [('PROJECT-STATE.md', '项目状态'),
      ('NEXT-SESSION.md', '下次开工先看')]),

    ('TODO.md', '待办与调研清单',
     '还没做的事，以及明确不再做的事。原 TODO-v1.0.2.txt / TODO-CAMERA2-TAGS.md 并入本文件。',
     [('TODO-v1.0.2.txt', 'v1.0.2 待办'),
      ('TODO-CAMERA2-TAGS.md', 'Camera2 标签待补')]),
]

# CHANGELOG 特殊处理：本体保留，只把两份专项日志并进去
CHANGELOG_EXTRA = [
    ('CHANGELOG-v1.0.1-full.txt', 'v1.0.1 完整记录'),
    ('CHANGELOG-v1.0.1.1.txt', 'v1.0.1.1 记录'),
]

# 合并后要改的引用：旧名 -> 新名
REPLACE_REFS = {'CAMX-KEYS.md': 'KEYS.md'}


def demote(text):
    """标题降一级：# -> ##，注意跳过代码块里的 # 行"""
    out = []
    in_fence = False
    for line in text.splitlines():
        if line.lstrip().startswith('```'):
            in_fence = not in_fence
        if not in_fence and line.startswith('#'):
            out.append('#' + line)
        else:
            out.append(line)
    return '\n'.join(out)


def build(target, title, intro, parts, dry):
    tp = os.path.join(DOCS, target)
    exists = os.path.exists(tp)
    chunks = []
    if not exists:
        chunks.append('# %s\n' % title)
        chunks.append('%s\n' % intro)
    for src, sub in parts:
        sp = os.path.join(DOCS, src)
        if not os.path.exists(sp):
            print('  跳过（已不存在）: %s' % src)
            continue
        body = io.open(sp, encoding='utf-8').read().strip('\n')
        chunks.append('\n---\n')
        chunks.append('## %s\n' % sub)
        chunks.append('（原文件 %s，已并入本文件）\n' % src)
        chunks.append(demote(body))
        chunks.append('')
        if not dry:
            os.remove(sp)
        print('  %-38s -> %s' % (src, target))
    if not chunks:
        return
    if exists:
        old = io.open(tp, encoding='utf-8').read().rstrip('\n')
        content = old + '\n' + '\n'.join(chunks) + '\n'
    else:
        content = '\n'.join(chunks) + '\n'
    if not dry:
        io.open(tp, 'w', encoding='utf-8', newline='\n').write(content)
    print('  写入 %-32s %d 字节' % (target, len(content.encode('utf-8'))))


def fix_refs(dry):
    """把全仓库里对旧文件名的引用改掉（只碰带扩展名的文本文件）"""
    for root, dirs, files in os.walk('.'):
        dirs[:] = [d for d in dirs if d not in ('.git', 'dist', '.stage', 'rust', 'target')]
        for fn in files:
            if not fn.endswith(('.md', '.txt', '.sh', '.ps1', '.prop')):
                continue
            p = os.path.join(root, fn)
            try:
                c = io.open(p, encoding='utf-8').read()
            except Exception:
                continue
            orig = c
            for old, new in REPLACE_REFS.items():
                c = c.replace(old, new)
            if c != orig:
                if not dry:
                    io.open(p, 'w', encoding='utf-8', newline='\n').write(c)
                print('  改引用: %s' % p)


def main():
    dry = '--dry' in sys.argv
    print('%s\n' % ('（预览，不落盘）' if dry else ''))
    for target, title, intro, parts in MERGES:
        print('[%s]' % target)
        build(target, title, intro, parts, dry)
    print('[CHANGELOG.md]')
    build('CHANGELOG.md', '更新日志', '', CHANGELOG_EXTRA, dry)
    print('[引用修正]')
    fix_refs(dry)
    left = sorted(f for f in os.listdir(DOCS) if os.path.isfile(os.path.join(DOCS, f)))
    print('\n剩余 %d 个文件：' % len(left))
    for f in left:
        print('  %s' % f)


if __name__ == '__main__':
    main()
