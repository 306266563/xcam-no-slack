# -*- coding: utf-8 -*-
"""用 native 的 LUT + 水印管线，产出 classic / m9 / m3 三张成片。"""
import subprocess, sys, shutil, os
from pathlib import Path
src = Path('promo/watermark/photo_src.jpg')
out = Path('promo/watermark')
# 看 native 目录下有什么可用
print([p.name for p in Path('native/xcam-lut').iterdir()][:20])
