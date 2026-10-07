#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
把 soc-qcom-* 档位里逐字重复的模板块上移到父档 _base-qcom。

背景：10 个 soc-qcom-* 文件各有 4 个块，其中 3 个在 10 个文件里完全相同
（逐条验证区 / 候选验证项 / 调参验证），合计 330 行冗余。
这些内容属于「所有高通世代通用」，正确位置是父档 _base-qcom。

结果：每个 soc-qcom-* 只留自己的世代头，共享内容在父档出现一次。
"""
import os, glob, io

BASE = 'profiles'
PARENT = os.path.join(BASE, '_base-qcom', 'overrides.list')

SEP = '# ' + '=' * 76
SEP2 = '# ' + '=' * 74


def blocks(path):
    """按 # ==== 分隔线切块。返回 [(是否分隔线开头, 文本)] 的块列表。"""
    with open(path, encoding='utf-8') as f:
        text = f.read()
    lines = text.split('\n')
    out, cur = [], []
    for ln in lines:
        if ln.startswith('# ') and set(ln[2:].strip()) == {'='} and len(ln) > 40:
            if cur:
                out.append('\n'.join(cur))
                cur = []
            continue
        cur.append(ln)
    if cur:
        out.append('\n'.join(cur))
    return [b.strip('\n') for b in out if b.strip()]


dirs = sorted(d for d in glob.glob(os.path.join(BASE, 'soc-qcom-*')) if os.path.isdir(d))
print('处理 %d 个档位' % len(dirs))

# 以第一个文件为样板，取出第 2/3/4 块作为共享内容
sample = blocks(os.path.join(dirs[0], 'overrides.list'))
if len(sample) < 4:
    raise SystemExit('样板块数不足: %d' % len(sample))
shared = sample[1:]          # 后 3 块 = 共享模板
print('共享块 %d 个，共 %d 行' % (len(shared), sum(len(b.split('\n')) for b in shared)))

# ---- 1. 把共享块写进父档（若尚未存在）----
with open(PARENT, encoding='utf-8') as f:
    parent_text = f.read()

marker = '所有高通世代通用的候选验证项'
if marker in parent_text:
    print('父档已包含共享内容，跳过写入')
else:
    add = [
        '',
        SEP,
        '# 候选验证项（默认全部注释掉）',
        '#',
        '# 以下内容对所有高通世代通用，因此放在父档，各 soc-* 档位不再重复。',
        '# 默认关闭的原因：这些项会改变成像策略，效果与代价都因机型而异。',
        '#',
        '# 用法：一次只放开一条，用 xcam-iso 固定 ISO/快门做前后对比，',
        '#       有效再放开下一条。放开前先跑 xcamctl scan keys 确认键真实存在',
        '#       —— 写不存在的键不会报错，只会静默失效。',
        SEP,
        '',
    ]
    add += shared
    add.append('')
    add.append(SEP)
    add.append('')
    with open(PARENT, 'a', encoding='utf-8') as f:
        f.write('\n'.join(add))
    print('已写入父档 %s' % PARENT)

# ---- 2. 每个 soc-qcom-* 只保留世代头 ----
changed = 0
for d in dirs:
    p = os.path.join(d, 'overrides.list')
    bs = blocks(p)
    head = bs[0]
    # 在世代头末尾补一句指向父档的说明
    if '见父档 _base-qcom' not in head:
        head += ('\n#\n'
                 '# 本档自身不含生效条目：通用项由 _base-qcom 提供。\n'
                 '# 候选验证项（ZSL / EIS 边距 / AdvancedCameraUsecase 等）\n'
                 '# 与验证方法见父档 _base-qcom/overrides.list。')
    new = SEP2 + '\n' + head.rstrip() + '\n' + SEP2 + '\n'
    with open(p, 'w', encoding='utf-8', newline='\n') as f:
        f.write(new)
    changed += 1
    print('  %-24s %d 行' % (os.path.basename(d), new.count('\n')))

print('\n完成：%d 个文件已精简' % changed)
