#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""hdrplus.py —— HDR+ 结构的可跑重实现：多帧对齐 → 噪声模型加权合并 → 局部色调映射。

为什么是「重实现」而不是「搬源码」
--------------------------------
Google 没有公开 HDR+ / Night Sight 的源码，公开的是三篇论文（见下）。算法本体在
GCam APK 的 .so 里，已 strip，只能读导出符号和字符串常量。所以这里做的是：
按论文描述的**结构**（不是逆向出来的常数）写一份能跑的实现，喂你自己的 RAW/PNG 序列，
用实拍结果说话。要参数值，用 tools/gcam-re.py 从 APK 里读，再喂给这里的 --frames 之类的开关。

依据的论文
----------
  · Burst photography for HDR and low-light imaging on mobile cameras（SIGGRAPH 2016）
    —— 核心：光子噪声按泊松分布，多帧按 1/σ² 加权平均，噪声降 1/√N；先对齐再合并。
  · Handheld Mobile Photography in Very Low Light（Night Sight, 2019）
    —— 极低光下靠长曝光合帧 + 局部色调映射压住暗部噪声，不做全局提亮。
  · HDR+ with Bracketing（2021）
    —— 不同曝光帧的合并权重按 SNR 决定，避免把过曝帧当有效信息。

三个阶段的实现要点与对应论文段落
--------------------------------
1) 对齐：相位相关（FFT 互相关取峰）+ 抛物线插值求亚像素位移 + 双线性移位。
   论文用的是金字塔粗到细 + 局部块对齐；这里是全局刚体近似，手抖小的时候够用，
   场景有近物时会有视差残留，那时合并权重里的残差项会自动把它降权。
2) 合并：权重 = 1/σ²(I) × 对齐可信度。σ² = k·I + b（k 是光子转换增益，b 是读出噪声），
   这正是论文里「噪声标准差随亮度增大」的模型。合并后噪声理论下降 √N，实测自己看。
3) 色调映射：亮度/色度分离，只对亮度做局部对比度（大半径高斯引导的 base/detail 分解），
   色度不放大 —— Night Sight 就是这么做的，全局提亮会把噪声一起抬上来。

不做的事
--------
不做坏点校正、不做镜头阴影校正、不做去马赛克。这些要用 RAW 才有意义，且各家 sensor
标定不同。喂进来的应该是已经 demosaic 过的线性或 sRGB 图像序列。

用法
----
  # 合成一组连拍
  python tools/hdrplus.py merge --out merged.png shot_*.tif
  python tools/hdrplus.py merge --out merged.png --frames 5 --no-align *.png

  # 只做色调映射 / 只对齐看看位移
  python tools/hdrplus.py tonemap --strength 0.6 --out tm.png in.png
  python tools/hdrplus.py align a.png b.png

  # 自检（造合成噪声帧，验证 1/√N 与对齐精度）
  python tools/hdrplus.py selftest
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np
from PIL import Image

TOOL_VERSION = "1.0"

# 噪声模型默认值（sRGB 0..1 尺度）。k 是「亮度每涨 1，方差涨多少」，b 是读出噪声方差。
# 这两个数字是猜的默认值，真机上要用固定场景拍两张不同曝光拟合出来，别当常数用。
NOISE_K = 0.0040
NOISE_B = 0.00008


# ---------------------------------------------------------------- 读图

def load(path, as_linear=False):
    """读成 float32，形状 (H,W) 或 (H,W,3)，值域 0..1。"""
    im = Image.open(path)
    if im.mode in ("I;16", "I;16B", "I"):
        a = np.asarray(im, dtype=np.float32) / 65535.0
    elif im.mode == "F":
        a = np.asarray(im, dtype=np.float32)
        a = a / a.max() if a.max() > 1.0 else a
    elif im.mode in ("L", "RGB"):
        a = np.asarray(im, dtype=np.float32) / 255.0
    else:
        a = np.asarray(im.convert("RGB"), dtype=np.float32) / 255.0
    if as_linear:
        # sRGB -> 线性。合并要在线性域做，否则平均值会偏亮。
        a = a ** 2.2
    return a


def save(path, a, srgb=True):
    a = np.clip(a, 0.0, 1.0)
    if a.ndim == 3 and a.shape[2] == 3:
        if srgb:
            a = a ** (1 / 2.2)
        Image.fromarray((a * 255.0 + 0.5).astype(np.uint8)).save(path)
    else:
        Image.fromarray((a * 255.0 + 0.5).astype(np.uint8)).save(path)


def luma(a):
    if a.ndim == 3:
        return 0.299 * a[..., 0] + 0.587 * a[..., 1] + 0.114 * a[..., 2]
    return a


# ---------------------------------------------------------------- 对齐

def phase_shift(ref_gray, mov_gray):
    """相位相关求 (dy, dx) 亚像素位移。返回有小数的位移。"""
    h, w = ref_gray.shape
    win = np.outer(np.hanning(h), np.hanning(w))  # 汉宁窗压住边界，否则 FFT 会把边缘当成特征
    F = np.fft.rfft2(ref_gray * win)
    G = np.fft.rfft2(mov_gray * win)
    R = F * np.conj(G)
    R /= np.maximum(np.abs(R), 1e-9)
    cc = np.fft.irfft2(R, s=(h, w))
    idx = int(np.argmax(cc))
    py, px = divmod(idx, w)

    # 符号约定推导：若 mov(x) = ref(x - δ)，则 G(k) = F(k)·e^(-i2πkδ/N)，
    # 归一化互功率谱 R = F·conj(G) / |F·conj(G)| = e^(+i2πkδ/N)，
    # 其逆变换峰值落在 n = -δ。所以峰位置 = -δ，正是「把 mov 移到 ref 上要移的位移」。
    # 直接返回峰位置即可，不要再取负。
    #
    # 亚像素用三点抛物线插值：峰值相对整数点的小数偏移
    #   frac = 0.5·(cc[-1] - cc[+1]) / (cc[-1] - 2·cc[0] + cc[+1])
    def frac(a, b, c):
        den = a - 2.0 * b + c
        if den == 0.0:
            return 0.0
        return float(np.clip(0.5 * (a - c) / den, -1.0, 1.0))

    fy = frac(float(cc[(py - 1) % h, px]), float(cc[py, px]), float(cc[(py + 1) % h, px]))
    fx = frac(float(cc[py, (px - 1) % w]), float(cc[py, px]), float(cc[py, (px + 1) % w]))
    return _wrap(py, h) + fy, _wrap(px, w) + fx


def _wrap(i, n):
    return i if i <= n // 2 else i - n


def shift_image(a, dy, dx):
    """整数 + 亚像素双线性移位。把 a 移动到 (dy, dx) 方向。"""
    iy, fy = int(np.floor(dy)), dy - int(np.floor(dy))
    ix, fx = int(np.floor(dx)), dx - int(np.floor(dx))
    out = np.roll(a, (iy, ix), axis=(0, 1))
    if abs(fx) > 1e-6:
        out = (1 - fx) * out + fx * np.roll(out, 1, axis=1)
    if abs(fy) > 1e-6:
        out = (1 - fy) * out + fy * np.roll(out, 1, axis=0)
    return out


def residual_score(ref, mov_aligned):
    """对齐可信度：用高频残差的局部能量做先验。差的地方权重低。"""
    g = np.gradient(luma(mov_aligned))[0] ** 2 + np.gradient(luma(mov_aligned))[1] ** 2
    r = (luma(ref) - luma(mov_aligned)) ** 2
    box = _box_blur(g + 1e-4, 3)
    rr = _box_blur(r, 3)
    return 1.0 / (1.0 + rr / (box * 4.0))


def _box_blur(a, r):
    """积分图实现的方框模糊，够快且不用 scipy。"""
    k = 2 * r + 1
    pad = np.pad(a, r, mode="edge")
    c = np.cumsum(np.cumsum(pad, axis=0), axis=1)
    c = np.pad(c, ((1, 0), (1, 0)), mode="constant")
    out = (c[k:, k:] - c[:-k, k:] - c[k:, :-k] + c[:-k, :-k]) / float(k * k)
    return out


# ---------------------------------------------------------------- 合并（HDR+ 的核心）

def merge(frames, align=True, k=NOISE_K, b=NOISE_B, verbose=True):
    """frames: 线性域图像列表。返回 (合并结果, 每帧位移)。"""
    ref = frames[0]
    ref_g = luma(ref)
    acc = np.zeros_like(ref, dtype=np.float64)
    wsum = np.zeros(luma(ref).shape, dtype=np.float64)
    shifts = []

    for i, f in enumerate(frames):
        if align and i > 0:
            dy, dx = phase_shift(ref_g, luma(f))
            m = shift_image(f, dy, dx)
            rel = residual_score(ref, m)
            if verbose:
                print("  帧 %d: 位移 dy=%+.2f dx=%+.2f" % (i, dy, dx))
        else:
            m = np.asarray(f, dtype=np.float32)
            rel = np.ones_like(ref_g, dtype=np.float32)
            dy = dx = 0.0
        shifts.append((dy, dx))

        # 噪声模型 σ² = k·I + b，权重取倒数；再把对齐残差当乘性惩罚
        lum = luma(m)
        var = np.maximum(k * lum + b, 1e-8)
        w = (1.0 / var) * rel

        if m.ndim == 3:
            acc += m.astype(np.float64) * w[..., None]
            wsum += w
        else:
            acc += m.astype(np.float64) * w
            wsum += w

    out = acc / (wsum[..., None] if ref.ndim == 3 else wsum)
    if verbose:
        print("  合并 %d 帧，理论噪声下降 %.2f×" % (len(frames), np.sqrt(len(frames))))
    return out.astype(np.float32), shifts


# ---------------------------------------------------------------- 色调映射

def tonemap(a, strength=0.5, gamma=2.2, keep_chroma=True):
    """亮度 base/detail 分解，只放大 detail；色度不参与。"""
    y = luma(a)
    base = _box_blur(_box_blur(y, 8), 8)
    detail = y - base
    y2 = base + detail * (1.0 + strength)

    # 保持色相：按亮度比例缩放，避免在暗部把色噪放大
    if a.ndim == 3 and keep_chroma:
        scale = y2 / np.maximum(y, 1e-4)
        out = a * scale[..., None]
    elif a.ndim == 3:
        out = a + (y2 - y)[..., None]
    else:
        out = y2
    return np.clip(out, 0.0, 1.0)


def unsharp(a, amount=0.6, radius=2):
    if amount <= 0:
        return a
    blur = _box_blur(_box_blur(luma(a), radius), radius)
    d = luma(a) - blur
    if a.ndim == 3:
        return np.clip(a + (d * amount)[..., None], 0.0, 1.0)
    return np.clip(a + d * amount, 0.0, 1.0)


# ---------------------------------------------------------------- 命令

def cmd_merge(args):
    paths = [Path(p) for p in args.inputs]
    for p in paths:
        if not p.exists():
            print("找不到：%s" % p, file=sys.stderr)
            return 2
    if len(paths) < 2:
        print("至少两帧才有意义（单帧走 tonemap 子命令）", file=sys.stderr)
        return 2
    if args.frames and len(paths) > args.frames:
        paths = paths[: args.frames]
        print("只用前 %d 帧" % len(paths))

    print("读入 %d 帧（线性域）" % len(paths))
    frames = [load(p, as_linear=True) for p in paths]
    shapes = {f.shape for f in frames}
    if len(shapes) > 1:
        print("尺寸/通道不一致：%s" % shapes, file=sys.stderr)
        return 2

    merged, shifts = merge(frames, align=not args.no_align, verbose=True)
    merged = tonemap(merged, strength=args.strength)
    merged = unsharp(merged, amount=args.sharpen)
    save(args.out, merged, srgb=True)
    print("输出：%s" % args.out)
    if args.dump_shifts:
        with open(args.dump_shifts, "w", encoding="utf-8") as f:
            for i, (dy, dx) in enumerate(shifts):
                f.write("%d\t%.3f\t%.3f\n" % (i, dy, dx))
        print("位移已写入 %s" % args.dump_shifts)
    return 0


def cmd_tonemap(args):
    a = load(args.input, as_linear=True)
    a = tonemap(a, strength=args.strength)
    a = unsharp(a, amount=args.sharpen)
    save(args.out, a, srgb=True)
    print("输出：%s" % args.out)
    return 0


def cmd_align(args):
    a = luma(load(args.a))
    b = luma(load(args.b))
    if a.shape != b.shape:
        print("尺寸不一致：%s vs %s" % (a.shape, b.shape), file=sys.stderr)
        return 2
    dy, dx = phase_shift(a, b)
    print("把 %s 移动到 %s 需要：dy=%+.3f dx=%+.3f 像素" % (Path(args.b).name, Path(args.a).name, dy, dx))
    return 0


# ---------------------------------------------------------------- 自检

def selftest():
    """造合成场景：已知真值 + 泊松噪声 + 已知位移，验证对齐精度与 1/√N 降噪。"""
    ok = True
    rng = np.random.default_rng(7)
    h, w = 192, 256
    yy, xx = np.mgrid[0:h, 0:w]
    truth = 0.35 + 0.30 * np.sin(xx / 11.0) * np.cos(yy / 13.0)
    truth += 0.18 * (((xx - 96) ** 2 + (yy - 96) ** 2) < 900)  # 一个圆，给对齐当特征
    truth = np.clip(truth, 0.02, 0.98).astype(np.float32)

    n = 8
    shifts_true = [(-3.4, 2.7), (1.8, -4.2), (0.6, 0.9), (-2.1, -1.5), (3.3, 3.1), (-0.7, 2.2), (2.5, -0.8)]
    frames, truth_moved = [], []
    for i in range(n):
        dy, dx = shifts_true[(i - 1) % len(shifts_true)] if i else (0.0, 0.0)
        t = shift_image(truth, dy, dx)
        var = NOISE_K * t + NOISE_B
        f = t + rng.normal(0.0, np.sqrt(var)).astype(np.float32)
        frames.append(np.clip(f, 0, 1))
        truth_moved.append(t)

    print("— 对齐 —")
    for i in range(1, 4):
        dy, dx = phase_shift(truth_moved[0], frames[i])
        ty, tx = shifts_true[i - 1]
        # phase_shift 返回「把 mov 移回 ref 所需」的位移，正好是真值位移取反
        ey, ex = abs(dy + ty), abs(dx + tx)
        status = "ok" if (ey < 0.35 and ex < 0.35) else "OFF"
        print("  帧%d 估计(%+.2f,%+.2f) 应移(%+.2f,%+.2f) 误差(%.2f,%.2f) %s"
              % (i, dy, dx, -ty, -tx, ey, ex, status))
        if status != "ok":
            ok = False

    print("— 降噪 —")
    def noise_level(img):
        # 用高频残差估噪声：真值平滑，减掉 3x3 均值后的 std 即噪声近似
        return float(np.std(img - _box_blur(img, 1)))

    single = noise_level(frames[0])
    merged, _ = merge(frames, align=True, verbose=False)
    combined = noise_level(merged)
    ratio = single / max(combined, 1e-9)
    expect = np.sqrt(n)
    print("  单帧噪声 %.5f → 合并 %.5f，实测降 %.2f×（理论 √%d = %.2f×）"
          % (single, combined, ratio, n, expect))
    if ratio < expect * 0.55:
        print("  FAIL: 降噪幅度远低于理论值，检查权重或对齐")
        ok = False

    print("— 色调映射 —")
    tm = tonemap(merged, strength=0.5)
    if not (np.isfinite(tm).all() and 0.0 <= float(tm.min()) and float(tm.max()) <= 1.0):
        print("  FAIL: 色调映射输出越界或出现 NaN")
        ok = False
    sharpen_diff = float(np.abs(unsharp(tm, 0.6) - tm).mean())
    print("  锐化平均改动量 %.5f" % sharpen_diff)
    if sharpen_diff <= 0.0:
        print("  FAIL: 锐化未生效")
        ok = False

    print("selftest:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


# ---------------------------------------------------------------- main

def main(argv):
    ap = argparse.ArgumentParser(
        description="HDR+ 结构的多帧合成：对齐 → 噪声加权合并 → 局部色调映射",
    )
    ap.add_argument("--version", action="version", version="hdrplus.py " + TOOL_VERSION)
    sub = ap.add_subparsers(dest="cmd")

    m = sub.add_parser("merge", help="多帧合成")
    m.add_argument("inputs", nargs="+", help="输入帧（同一场景的连拍）")
    m.add_argument("--out", required=True)
    m.add_argument("--frames", type=int, default=0, help="只用前 N 帧（默认全用）")
    m.add_argument("--no-align", action="store_true", help="跳过对齐（三脚架拍摄时）")
    m.add_argument("--strength", type=float, default=0.5, help="局部对比度，默认 0.5")
    m.add_argument("--sharpen", type=float, default=0.6, help="USM 强度，默认 0.6，0 为关")
    m.add_argument("--dump-shifts", default=None, help="把每帧位移写成 tsv")
    m.set_defaults(func=cmd_merge)

    t = sub.add_parser("tonemap", help="单张走调色")
    t.add_argument("input")
    t.add_argument("--out", required=True)
    t.add_argument("--strength", type=float, default=0.5)
    t.add_argument("--sharpen", type=float, default=0.0)
    t.set_defaults(func=cmd_tonemap)

    a = sub.add_parser("align", help="两帧之间估位移")
    a.add_argument("a")
    a.add_argument("b")
    a.set_defaults(func=cmd_align)

    s = sub.add_parser("selftest", help="内置自检")
    s.set_defaults(func=lambda _a: selftest())

    args = ap.parse_args(argv)
    if not getattr(args, "func", None):
        ap.print_help()
        return 2
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))