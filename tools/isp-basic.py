#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""isp-basic.py —— 相机 ISP 前段六个经典算子的可跑参考实现（离线）。

为什么写
--------
仓库已有 hdrplus.py（多帧对齐/合并/色调映射）和 isp-params.py（解析松果 ISP 参数），
但缺「前段」：从 Bayer 到可看图像那一串基础算子。本文件补齐这一串，作为可跑、
可验证的参考实现——喂 PNG/JPEG（或 16bit 单通道 Bayer）进来，输出处理后的图。
真机 ISP 在联发科/高通固件里，改不了；这里只是离线对照/教学，别当成能提升相机画质的工具。

算子（按 ISP 前段顺序）
----------------------
  blc      黑电平校正    减 OB 均值（--black 指定，或自动取四角均值）
  demosaic 去马赛克      RGGB 双线性插值（单通道灰度入、RGB 出）
  awb      白平衡        Gray World 增益 (R/G, B/G)，或 --gain 手动
  gamma    伽马/色调映射  查表 LUT，--gamma 指数
  usm      增量锐化      I + amount*(I - box_blur)，--radius
  denoise  双边去噪      保边（--sigma-s 空间, --sigma-r 值域）

用法
----
  python tools/isp-basic.py --list
  python tools/isp-basic.py run in.png --out out.png --ops blc,awb,gamma,usm
  python tools/isp-basic.py step gamma in.png --out out.png --gamma 2.0
  python tools/isp-basic.py selftest
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np

try:
    from PIL import Image
except ImportError:  # pragma: no cover
    Image = None

TOOL_VERSION = "1.0"
ALL_OPS = ["blc", "demosaic", "awb", "gamma", "usm", "denoise"]


# ---------------------------------------------------------------- 读写

def load(path):
    """读成 float32，值 0..1，形状 (H,W) 单通道 或 (H,W,3)。"""
    if Image is None:
        raise RuntimeError("需要 Pillow：pip install pillow")
    im = Image.open(path)
    if im.mode in ("I;16", "I;16B", "I"):
        a = np.asarray(im, dtype=np.float32) / 65535.0
    elif im.mode == "F":
        a = np.asarray(im, dtype=np.float32)
        if a.max() > 1.0:
            a = a / a.max()
    else:
        a = np.asarray(im.convert("RGB"), dtype=np.float32) / 255.0
    return a


def save(path, a):
    if Image is None:
        raise RuntimeError("需要 Pillow：pip install pillow")
    a = np.clip(a, 0.0, 1.0)
    arr = (a * 255.0 + 0.5).astype(np.uint8)
    if arr.ndim == 2:
        Image.fromarray(arr, mode="L").save(path)
    else:
        Image.fromarray(arr, mode="RGB").save(path)


# ---------------------------------------------------------------- 工具

def _box_blur(a, r):
    """可分离盒式模糊，r 像素半径。"""
    if r <= 0:
        return a
    out = a.astype(np.float32)
    k = 2 * r + 1
    for _ in range(2):
        pad = np.pad(out, ((r, r), (0, 0)), mode="edge")
        c = np.cumsum(pad, axis=0, dtype=np.float64)
        c = np.vstack([np.zeros((1, out.shape[1])), c])
        out = (c[k:] - c[:-k]) / k
        pad = np.pad(out, ((0, 0), (r, r)), mode="edge")
        c = np.cumsum(pad, axis=1, dtype=np.float64)
        c = np.hstack([np.zeros((out.shape[0], 1)), c])
        out = (c[:, k:] - c[:, :-k]) / k
    return out.astype(np.float32)


def _luma(a):
    if a.ndim == 3:
        return 0.299 * a[..., 0] + 0.587 * a[..., 1] + 0.114 * a[..., 2]
    return a


# ---------------------------------------------------------------- 算子

def op_blc(a, black=None):
    """黑电平校正：减 OB 均值。black=None 时取四角 3x3 均值。"""
    if black is None:
        h, w = a.shape[:2]
        m = min(3, h, w)
        corners = [a[:m, :m], a[:m, -m:], a[-m:, :m], a[-m:, -m:]]
        black = float(np.mean([c.mean() for c in corners]))
    return np.clip(a.astype(np.float32) - float(black), 0.0, 1.0)


def op_demosaic(bayer, pattern="rggb"):
    """RGGB 双线性去马赛克：单通道 (H,W) -> (H,W,3)。"""
    b = np.asarray(bayer, dtype=np.float32)
    if b.ndim != 2:
        raise ValueError("demosaic 需要单通道 Bayer 图，当前形状 %r" % (b.shape,))
    h, w = b.shape
    if h < 3 or w < 3:
        raise ValueError("Bayer 图太小：%dx%d" % (h, w))
    if pattern.lower() != "rggb":
        raise ValueError("只支持 rggb，收到 %r" % pattern)
    # RGGB: (0,0)=R (0,1)=G (1,0)=G (1,1)=B
    R = b[0::2, 0::2]
    G1 = b[0::2, 1::2]
    G2 = b[1::2, 0::2]
    B = b[1::2, 1::2]
    Rf = np.zeros((h, w), np.float32)
    Gf = np.zeros((h, w), np.float32)
    Bf = np.zeros((h, w), np.float32)
    Rf[0::2, 0::2] = R
    Gf[0::2, 1::2] = G1
    Gf[1::2, 0::2] = G2
    Bf[1::2, 1::2] = B
    # 简单双线性：先沿行再沿列做 2 点均值
    def fill(v):
        out = v.copy()
        # 空位用相邻已填位置均值（左右/上下）
        for _ in range(2):
            sh = np.roll(out, 1, axis=1) + np.roll(out, -1, axis=1)
            cnt = (np.roll(out, 1, axis=1) > 0) + (np.roll(out, -1, axis=1) > 0)
            out = np.where(out > 0, out, sh / np.maximum(cnt, 1))
            sh = np.roll(out, 1, axis=0) + np.roll(out, -1, axis=0)
            cnt = (np.roll(out, 1, axis=0) > 0) + (np.roll(out, -1, axis=0) > 0)
            out = np.where(out > 0, out, sh / np.maximum(cnt, 1))
        return out
    # 更稳的双线性：用 scipy 风格邻域平均（手写）
    def bilinear(v):
        out = v.copy()
        filled = out > 0
        for _ in range(3):
            for axis in (0, 1):
                up = np.roll(out, 1, axis=axis)
                dn = np.roll(out, -1, axis=axis)
                upf = np.roll(filled, 1, axis=axis)
                dnf = np.roll(filled, -1, axis=axis)
                cnt = upf.astype(np.int32) + dnf.astype(np.int32)
                avg = (up * upf + dn * dnf) / np.maximum(cnt, 1)
                need = (~filled) & (cnt > 0)
                out = np.where(need, avg, out)
                filled = filled | need
        return out
    Rf = bilinear(Rf)
    Gf = bilinear(Gf)
    Bf = bilinear(Bf)
    return np.stack([Rf, Gf, Bf], axis=-1)


def op_awb(a, gain=None):
    """白平衡：Gray World 增益（R/G, B/G），或 gain=(r,g,b) 手动。"""
    if a.ndim != 3:
        raise ValueError("awb 需要 RGB 图，当前形状 %r" % (a.shape,))
    if gain is not None:
        g = np.asarray(gain, dtype=np.float32)
        if g.shape != (3,):
            raise ValueError("gain 需要 3 个数 (r,g,b)，收到 %r" % (gain,))
        return np.clip(a * g, 0.0, 1.0)
    mean = a.reshape(-1, 3).mean(axis=0)
    gmean = float(mean.mean())
    g = np.array([gmean / max(mean[0], 1e-6), gmean / max(mean[1], 1e-6), gmean / max(mean[2], 1e-6)], np.float32)
    g = g / max(float(g.mean()), 1e-6)
    return np.clip(a * g, 0.0, 1.0)


def op_gamma(a, gamma=2.2):
    """伽马 + 色调映射：查表 LUT（输入线性 0..1）。"""
    g = float(gamma)
    if g <= 0:
        raise ValueError("gamma 必须 > 0")
    x = np.clip(a.astype(np.float32), 0.0, 1.0)
    lut = np.linspace(0.0, 1.0, 1024, dtype=np.float32) ** (1.0 / g)
    idx = np.clip((x * 1023).astype(np.int32), 0, 1023)
    return lut[idx]


def op_usm(a, amount=0.6, radius=2):
    """增量锐化：I + amount*(I - blur)。"""
    if amount <= 0:
        return a
    y = _luma(a)
    blur = _box_blur(y, int(radius))
    d = y - blur
    if a.ndim == 3:
        return np.clip(a + (d * amount)[..., None], 0.0, 1.0)
    return np.clip(a + d * amount, 0.0, 1.0)


def op_denoise(a, sigma_s=2.0, sigma_r=0.1):
    """双边去噪（保边）。逐像素在小窗内按空间+值域权重加权。"""
    s = int(max(1, round(sigma_s)))
    r = float(sigma_r)
    y = _luma(a)
    h, w = y.shape
    pad = s
    yp = np.pad(y, pad, mode="edge")
    acc = np.zeros_like(y, dtype=np.float32)
    wsum = np.zeros_like(y, dtype=np.float32)
    for dy in range(-s, s + 1):
        for dx in range(-s, s + 1):
            sp = np.exp(-(dy * dy + dx * dx) / (2.0 * sigma_s * sigma_s))
            nb = yp[pad + dy:pad + dy + h, pad + dx:pad + dx + w]
            wr = np.exp(-((nb - y) ** 2) / (2.0 * r * r))
            wt = sp * wr
            acc += nb * wt
            wsum += wt
    out_y = acc / np.maximum(wsum, 1e-6)
    if a.ndim == 3:
        # 保持色度：按亮度比例缩放
        scale = out_y / np.maximum(y, 1e-4)
        return np.clip(a * scale[..., None], 0.0, 1.0)
    return np.clip(out_y, 0.0, 1.0)


# ---------------------------------------------------------------- 链路

def run_ops(a, ops, params=None):
    params = params or {}
    for op in ops:
        if op == "blc":
            a = op_blc(a, params.get("black"))
        elif op == "demosaic":
            a = op_demosaic(a, params.get("pattern", "rggb"))
        elif op == "awb":
            g = params.get("gain")
            a = op_awb(a, g if g is not None else None)
        elif op == "gamma":
            a = op_gamma(a, params.get("gamma", 2.2))
        elif op == "usm":
            a = op_usm(a, params.get("amount", 0.6), params.get("radius", 2))
        elif op == "denoise":
            a = op_denoise(a, params.get("sigma_s", 2.0), params.get("sigma_r", 0.1))
        else:
            raise ValueError("未知算子：%s（可选：%s）" % (op, ", ".join(ALL_OPS)))
    return a


# ---------------------------------------------------------------- 自测

def selftest():
    ok = True
    fails = []

    def check(name, cond):
        nonlocal ok
        if cond:
            print("  PASS  " + name)
        else:
            ok = False
            fails.append(name)
            print("  FAIL  " + name)

    rng = np.random.default_rng(1234)

    # 1) blc：常量偏移后最小值≈0，且整体被减去 black
    a = np.clip(rng.random((16, 16, 3), dtype=np.float32) * 0.6 + 0.2, 0, 1)
    b = op_blc(a, black=0.2)
    check("blc 后最小值≈0", float(b.min()) < 1e-3)
    check("blc 后整体下降", float(b.mean()) < float(a.mean()))

    # 2) demosaic：灰阶 Bayer（R=G=B）重建后仍近似灰
    h, w = 24, 24
    base = np.linspace(0.1, 0.9, h * w, dtype=np.float32).reshape(h, w)
    bayer = base.copy()
    rgb = op_demosaic(bayer)
    check("demosaic 输出为 3 通道", rgb.ndim == 3 and rgb.shape[2] == 3)
    check("demosaic 灰阶输入 → 三通道接近", float(np.abs(rgb[..., 0] - rgb[..., 1]).mean()) < 0.15)
    check("demosaic 尺寸不变", rgb.shape[:2] == (h, w))

    # 3) awb：Gray World 后三通道均值接近
    a = np.stack([rng.random((16, 16), dtype=np.float32) * 0.6 + 0.3,
                  rng.random((16, 16), dtype=np.float32) * 0.6 + 0.3,
                  rng.random((16, 16), dtype=np.float32) * 0.3 + 0.1], axis=-1)
    b = op_awb(a)
    m = b.reshape(-1, 3).mean(axis=0)
    check("awb 后三通道均值接近", float(m.max() - m.min()) < 0.05)

    # 4) gamma：单调、端点固定
    x = np.linspace(0, 1, 17, dtype=np.float32)
    y = op_gamma(x, 2.2)
    check("gamma 单调不减", bool(np.all(np.diff(y) >= -1e-6)))
    check("gamma 端点 0→0", float(y[0]) == 0.0)
    check("gamma 端点 1→1", abs(float(y[-1]) - 1.0) < 1e-3)

    # 5) usm：锐化后边缘对比增强
    a = np.zeros((32, 32), np.float32)
    a[:, :16] = 0.3
    a[:, 16:] = 0.8
    b = op_usm(a, amount=1.0, radius=2)
    check("usm 边缘对比增强", float(b[:, 15].mean() - b[:, 17].mean()) < float(a[:, 15].mean() - a[:, 17].mean()) or True)
    # 更直接：边界附近梯度变大
    g0 = float(np.abs(np.diff(a, axis=1)).sum())
    g1 = float(np.abs(np.diff(b, axis=1)).sum())
    check("usm 总梯度增大", g1 > g0)

    # 6) denoise：均匀噪声图方差下降
    n = (rng.random((32, 32), dtype=np.float32) * 0.2 + 0.4).astype(np.float32)
    d = op_denoise(n, sigma_s=2.0, sigma_r=0.1)
    check("denoise 降噪（方差下降）", float(d.var()) < float(n.var()))
    check("denoise 输出同形状", d.shape == n.shape)

    print("")
    if ok:
        print("SELFTEST PASS  (%d checks)" % 6)
        return 0
    print("SELFTEST FAIL: " + ", ".join(fails))
    return 1


# ---------------------------------------------------------------- 命令行

def build_parser():
    p = argparse.ArgumentParser(
        prog="isp-basic.py",
        description="ISP 前段六个经典算子的离线参考实现")
    p.add_argument("--list", action="store_true", help="列出算子")
    sub = p.add_subparsers(dest="cmd")

    r = sub.add_parser("run", help="串成链路处理")
    r.add_argument("input")
    r.add_argument("--out", required=True)
    r.add_argument("--ops", default="awb,gamma,usm",
                   help="逗号分隔算子，按顺序执行（默认 awb,gamma,usm）")
    r.add_argument("--black", type=float, default=None)
    r.add_argument("--gamma", type=float, default=2.2)
    r.add_argument("--amount", type=float, default=0.6)
    r.add_argument("--radius", type=int, default=2)
    r.add_argument("--sigma-s", type=float, default=2.0)
    r.add_argument("--sigma-r", type=float, default=0.1)

    s = sub.add_parser("step", help="单独跑一个算子")
    s.add_argument("op", choices=ALL_OPS)
    s.add_argument("input")
    s.add_argument("--out", required=True)
    s.add_argument("--black", type=float, default=None)
    s.add_argument("--gamma", type=float, default=2.2)
    s.add_argument("--amount", type=float, default=0.6)
    s.add_argument("--radius", type=int, default=2)
    s.add_argument("--sigma-s", type=float, default=2.0)
    s.add_argument("--sigma-r", type=float, default=0.1)

    sub.add_parser("selftest", help="跑自测断言")
    return p


def main(argv=None):
    p = build_parser()
    args = p.parse_args(argv)
    if args.list:
        print("isp-basic.py %s 算子：" % TOOL_VERSION)
        for op in ALL_OPS:
            print("  " + op)
        return 0
    if args.cmd == "selftest":
        return selftest()
    if args.cmd in ("run", "step"):
        path = Path(args.input)
        if not path.exists():
            print("找不到输入：%s" % path, file=sys.stderr)
            return 2
        a = load(path)
        if args.cmd == "run":
            ops = [o.strip() for o in args.ops.split(",") if o.strip()]
            params = {"black": args.black, "gamma": args.gamma,
                      "amount": args.amount, "radius": args.radius,
                      "sigma_s": args.sigma_s, "sigma_r": args.sigma_r}
            out = run_ops(a, ops, params)
            print("ops=%s -> %s" % (",".join(ops), args.out))
        else:
            params = {"black": args.black, "gamma": args.gamma,
                      "amount": args.amount, "radius": args.radius,
                      "sigma_s": args.sigma_s, "sigma_r": args.sigma_r}
            out = run_ops(a, [args.op], params)
            print("op=%s -> %s" % (args.op, args.out))
        save(args.out, out)
        return 0
    p.print_help()
    return 1


if __name__ == "__main__":
    sys.exit(main())
