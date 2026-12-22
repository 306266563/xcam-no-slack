# -*- coding: utf-8 -*-
import io
def rep(path, pairs):
    with io.open(path, 'r', encoding='utf-8', newline='') as f: s = f.read()
    for old, new in pairs:
        n = s.count(old)
        if n != 1:
            print('PROBLEM(%d) %s :: %s' % (n, path, old[:50])); continue
        s = s.replace(old, new); print('OK    %s :: %s' % (path, old[:40]))
    with io.open(path, 'w', encoding='utf-8', newline='') as f: f.write(s)

rep('config/evidence-tiers.list', [
 ('三个 theme 属性取自固件 build.prop 实读，相机 App 启动时缓存后决定',
  '三个 theme 属性取自固件的 build.prop，相机 App 启动时缓存后决定'),
])
rep('project-docs/PRD-v1.7.0-leica.md', [
 ('- **能**：切「徕卡主题」属性（safe 层）',
  '- 能：切「徕卡主题」属性（safe 层）'),
 ('；**不放进 `local/`**（build.ps1:62 规定 local/ 与 run/ 不入包）。',
  '；不放进 `local/`（build.ps1:62 规定 local/ 与 run/ 不入包）。'),
 ('- **为什么「属性 + 文件」两级而不是只做属性**：',
  '- 为什么采用「属性 + 文件」两级而不是只做属性：'),
 ('- **为什么放 `assets/leica/` 不放 `local/`**：',
  '- 为什么放 `assets/leica/` 不放 `local/`：'),
 ('- **为什么不用 persist 持久化属性**：',
  '- 为什么不用 persist 持久化属性：'),
])
