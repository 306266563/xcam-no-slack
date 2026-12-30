#!/usr/bin/env python3
"""xcam-lut 主机端到端与算法对照测试（Windows 主机二进制由同一份 C 源码编译）。

用法: python native/xcam-lut/test_xcam_lut.py [--bin 可执行文件]
依赖: Pillow、numpy。测试只写系统临时目录，不修改仓库内原图。
"""
import argparse
import hashlib
import os
from pathlib import Path
import random
import shutil
import struct
import subprocess
import sys
import tempfile
import time

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "assets" / "leica"
STYLES = ("m9", "m3")
EXPECTED_LUT_SHA = {
    "m9": "692b3dc4ff756d8b7a1348e13b0a7d34bf8bdeb53a262860bc74c05255c09a5e",
    "m3": "c4e2bb5fa01ed3a5ea6a4cb3fbc9e1f20c0a9e34cde3c467fa2c99d13f29e271",
}

passed = 0
failed = 0


def check(cond, name, detail=""):
    global passed, failed
    if cond:
        passed += 1
        print(f"  ok   {name}")
    else:
        failed += 1
        print(f"  FAIL {name}" + (f" :: {detail}" if detail else ""))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def run_tool(exe, args, env=None, cwd=None):
    e = os.environ.copy()
    e["XCAM_LUT_DIR"] = str(ASSETS)
    if env:
        for k, v in env.items():
            if v is None:
                e.pop(k, None)
            else:
                e[k] = str(v)
    p = subprocess.run([str(exe), *args], capture_output=True, env=e, cwd=cwd, timeout=120)
    return p.returncode, p.stdout.decode("utf-8", "replace"), p.stderr.decode("utf-8", "replace")


def make_pattern(path, w=64, h=64):
    """8x8 对齐的纯色块，便于独立核对 LUT 后的 RGB，不受块边缘振铃干扰。"""
    colors = [
        (0, 0, 0), (255, 255, 255), (1, 1, 1), (254, 254, 254),
        (32, 32, 32), (63, 63, 63), (64, 64, 64), (127, 127, 127),
        (128, 128, 128), (191, 191, 191), (255, 0, 0), (0, 255, 0),
        (0, 0, 255), (63, 0, 0), (0, 63, 0), (0, 0, 63),
        (255, 255, 0), (0, 255, 255), (255, 0, 255), (255, 128, 0),
        (128, 0, 255), (0, 128, 255), (16, 64, 200), (200, 64, 16),
        (250, 5, 120), (5, 250, 120), (70, 140, 210), (33, 77, 129),
        (127, 1, 254), (1, 127, 254), (254, 1, 127), (31, 96, 224),
        (224, 96, 31), (95, 160, 32), (32, 160, 95), (160, 32, 95),
        (96, 192, 240), (240, 96, 192), (192, 240, 96), (80, 80, 160),
        (160, 80, 80), (80, 160, 80), (48, 184, 96), (184, 48, 96),
        (96, 48, 184), (250, 200, 100), (100, 250, 200), (200, 100, 250),
        (10, 20, 30), (30, 10, 20), (20, 30, 10), (77, 77, 77),
        (150, 150, 150), (210, 210, 210), (128, 255, 128), (128, 128, 255),
        (255, 128, 128), (0, 128, 128), (128, 0, 128), (128, 128, 0),
        (190, 60, 170), (60, 170, 190), (42, 222, 111), (222, 111, 42),
    ]
    a = np.zeros((h, w, 3), np.uint8)
    i = 0
    for y in range(0, h, 8):
        for x in range(0, w, 8):
            a[y:y + 8, x:x + 8] = colors[i % len(colors)]
            i += 1
    Image.fromarray(a, "RGB").save(path, "JPEG", quality=100, subsampling=0)
    return a


def make_gradient(path, w=96, h=96):
    y, x = np.mgrid[0:h, 0:w]
    a = np.stack(((x * 255 // (w - 1)), (y * 255 // (h - 1)), ((x + 2 * y) % 256)), axis=-1).astype(np.uint8)
    Image.fromarray(a, "RGB").save(path, "JPEG", quality=100, subsampling=0)


def lut_ref(lut, rgb):
    """独立 Python 参考：布局 [B,G,R] -> RGB，整数四舍五入三线性。"""
    flat = np.asarray(lut).reshape(-1)
    vals = [int(v) * 63 for v in rgb]
    lo = [v // 255 for v in vals]
    w1 = [v % 255 for v in vals]
    hi = [min(l + 1, 63) for l in lo]
    w0 = [255 - w for w in w1]
    acc = [0, 0, 0]
    den = 255 ** 3
    for bb in (0, 1):
        for gg in (0, 1):
            for rr in (0, 1):
                wr = w0[0] if rr == 0 else w1[0]
                wg = w0[1] if gg == 0 else w1[1]
                wb = w0[2] if bb == 0 else w1[2]
                idx = (((hi[2] if bb else lo[2]) * 64 + (hi[1] if gg else lo[1])) * 64 + (hi[0] if rr else lo[0])) * 3
                for c in range(3):
                    acc[c] += int(flat[idx + c]) * wr * wg * wb
    return tuple((v + den // 2) // den for v in acc)


def in_segment(marker, payload):
    return b"\xff" + bytes([marker]) + struct.pack(">H", len(payload) + 2) + payload


def strip_app(jpeg):
    assert jpeg[:2] == b"\xff\xd8"
    pos = 2
    while pos + 4 <= len(jpeg) and jpeg[pos] == 0xFF and 0xE0 <= jpeg[pos + 1] <= 0xEF:
        ln = int.from_bytes(jpeg[pos + 2:pos + 4], "big")
        pos += 2 + ln
    return jpeg[pos:]


def leading_apps(jpeg):
    assert jpeg[:2] == b"\xff\xd8"
    pos = 2
    out = []
    while pos + 4 <= len(jpeg) and jpeg[pos] == 0xFF and 0xE0 <= jpeg[pos + 1] <= 0xEF:
        ln = int.from_bytes(jpeg[pos + 2:pos + 4], "big")
        out.append(jpeg[pos:pos + 2 + ln])
        pos += 2 + ln
    return out


def main():
    global ASSETS
    ap = argparse.ArgumentParser()
    ap.add_argument("--bin", default=str(ROOT / "native" / "xcam-lut" / "build" / "xcam-lut-host.exe"))
    ap.add_argument("--core-bin", default=str(ROOT / "native" / "xcam-lut" / "build" / "xcam-lut-test-core.exe"),
                    help="test_core.c 编译出的原始 RGB 插值测试程序")
    ap.add_argument("--tmp", default=None, help="测试临时目录的父目录（某些受限环境不能写 %%TEMP%%）")
    a = ap.parse_args()
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8")
        except (AttributeError, ValueError):
            pass
    exe = Path(a.bin).resolve()
    if not exe.is_file():
        print(f"找不到主机测试二进制: {exe}")
        return 2
    for s in STYLES:
        p = ASSETS / f"leica_{s}_64.bin"
        check(p.is_file() and digest(p.read_bytes()) == EXPECTED_LUT_SHA[s], f"内置 {s} LUT 固定 SHA256")
    luts = {s: np.frombuffer((ASSETS / f"leica_{s}_64.bin").read_bytes(), np.uint8).reshape(64, 64, 64, 3) for s in STYLES}

    if a.tmp:
        Path(a.tmp).mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="xcam-lut-test-", dir=a.tmp) as td:
        t = Path(td)
        print("== 一、CLI 与内置 LUT 自动发现 ==")
        core_exe = Path(a.core_bin).resolve()
        points = []
        points += [(v, v, v) for v in range(256)]
        edge = (0, 1, 2, 7, 15, 31, 32, 33, 62, 63, 64, 95, 96, 127, 128, 129, 190, 191, 192, 223, 224, 253, 254, 255)
        points += [(r, g, b) for r in edge for g in edge for b in edge]
        rng = random.Random(1800)
        points += [tuple(rng.randrange(256) for _ in range(3)) for _ in range(4000)]
        raw_in = bytes(c for p in points for c in p)
        rin = t / "core-input.rgb"
        rin.write_bytes(raw_in)
        check(core_exe.is_file(), "原始 RGB 插值测试程序存在", str(core_exe))
        for s in STYLES:
            rout = t / f"core-{s}-expected.rgb"
            rc = subprocess.run([str(core_exe), str(ASSETS / f"leica_{s}_64.bin"), str(rin), str(rout)], capture_output=True, timeout=120).returncode
            got = rout.read_bytes() if rout.is_file() else b""
            ref = np.array([lut_ref(luts[s], p) for p in points], np.uint8).tobytes()
            first_bad = next((i for i, (x, y) in enumerate(zip(got, ref)) if x != y), None)
            check(rc == 0 and got == ref, f"{s} 原始 RGB 整数三线性与独立参考逐字节一致（{len(points)} 点）",
                  f"rc={rc} bytes={len(got)}/{len(ref)} first_bad={first_bad}")

        rc, out, err = run_tool(exe, ["--version"])
        check(rc == 0 and "xcam-lut 1.0.0" in out, "--version 输出 1.0.0", out + err)
        rc, out, err = run_tool(exe, ["--help"])
        check(rc == 0 and "--style m9|m3" in out and "不覆盖输入" in out, "--help 说明用法与边界")
        for bad in ([], ["--style", "m6", "--in", "x"], ["--style", "m9"], ["--style", "m9", "--in", "x", "--quality", "0"],
                    ["--style", "m9", "--in", "x", "--quality", "101"], ["--style", "m9", "--in", "x", "--quality", "abc"]):
            rc, out, err = run_tool(exe, bad)
            check(rc == 2, f"非法参数退出码 2: {' '.join(bad) or '(空)'}", f"rc={rc} {err}")

        # 放到临时 module/system/bin，验证只靠 exe 相对路径也能找到 ../../assets/leica。
        mock = t / "module"
        (mock / "system" / "bin").mkdir(parents=True)
        (mock / "assets" / "leica").mkdir(parents=True)
        mexe = mock / "system" / "bin" / exe.name
        shutil.copy2(exe, mexe)
        for s in STYLES:
            shutil.copy2(ASSETS / f"leica_{s}_64.bin", mock / "assets" / "leica" / f"leica_{s}_64.bin")
        probe = t / "probe.jpg"
        make_pattern(probe)
        rc, out, err = run_tool(mexe, ["--style", "m9", "--in", str(probe)], env={"XCAM_LUT_DIR": None}, cwd=t)
        check(rc == 0 and (t / "probe_m9.jpg").is_file(), "无环境变量时按 exe/../../assets/leica 自动发现 LUT", out + err)

        badlut = t / "badlut"
        badlut.mkdir()
        (badlut / "leica_m9_64.bin").write_bytes(b"short")
        rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(probe), "--out", str(t / "badlut_out.jpg")], env={"XCAM_LUT_DIR": str(badlut)})
        check(rc == 3 and "786432" in err and not (t / "badlut_out.jpg").exists(), "LUT 尺寸不符退出 3 且不出图", err)
        rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(probe), "--out", str(t / "missinglut_out.jpg")], env={"XCAM_LUT_DIR": str(t / "no_such_dir")})
        check(rc == 3 and not (t / "missinglut_out.jpg").exists(), "LUT 缺失退出 3 且不出图", err)

        print("== 二、两种 LUT 的实际像素映射 ==")
        colors = make_pattern(t / "pattern.jpg")
        for s in STYLES:
            src = t / f"pattern_{s}.jpg"
            make_pattern(src)
            before = src.read_bytes()
            mtime = src.stat().st_mtime_ns
            rc, out, err = run_tool(exe, ["--style", s, "--in", str(src)])
            dst = t / f"pattern_{s}_{s}.jpg"
            check(rc == 0 and dst.is_file(), f"{s} 单张默认另存 _<style>.jpg", out + err)
            check(src.read_bytes() == before and src.stat().st_mtime_ns == mtime, f"{s} 原图字节与 mtime 不变")
            with Image.open(dst) as im:
                check(im.size == (64, 64) and im.format == "JPEG", f"{s} 输出为可解码 64x64 JPEG")
                got = np.asarray(im.convert("RGB")).astype(np.int16)
            exp = np.zeros((64, 64, 3), np.int16)
            for by in range(8):
                for bx in range(8):
                    exp[by * 8:(by + 1) * 8, bx * 8:(bx + 1) * 8] = lut_ref(luts[s], map(int, colors[by * 8, bx * 8]))
            diff = np.abs(got - exp)
            # JPEG 有损，每个块内给少量编码容差；映射/通道/轴顺序错会达到几十到数百。
            check(int(diff.max()) <= 4, f"{s} 输出块与独立整数 LUT 参考最大误差 <=4", f"max={int(diff.max())} mean={float(diff.mean()):.3f}")
            check(int(diff.mean()) < 2.0, f"{s} 输出与参考平均误差 <2", f"mean={float(diff.mean()):.3f}")
            check(int(np.abs(got - colors.astype(np.int16)).mean()) > 8, f"{s} 确实发生调色而不是复制原图")
            if s == "m3":
                spread = np.max(got, axis=2) - np.min(got, axis=2)
                check(float(spread.mean()) < 3.0, "M3 输出近似灰阶", f"spread={float(spread.mean()):.2f}")

        print("== 三、质量、显式输出与拒绝覆盖 ==")
        grad = t / "grad.jpg"
        make_gradient(grad)
        q30 = t / "q30.jpg"
        q95 = t / "q95.jpg"
        rc1, _, e1 = run_tool(exe, ["--style", "m9", "--in", str(grad), "--out", str(q30), "--quality", "30"])
        rc2, _, e2 = run_tool(exe, ["--style", "m9", "--in", str(grad), "--out", str(q95), "--quality", "95"])
        check(rc1 == 0 and rc2 == 0 and q30.stat().st_size < q95.stat().st_size, "--quality 30 文件小于 95", f"{e1}{e2}")
        q30.write_bytes(b"OLD")
        rc, _, _ = run_tool(exe, ["--style", "m3", "--in", str(grad), "--out", str(q30), "--quality", "80"])
        check(rc == 0 and q30.read_bytes()[:2] == b"\xff\xd8", "已存在的派生输出可被成功原子替换")
        same = t / "same.jpg"
        shutil.copy2(grad, same)
        shash = same.read_bytes()
        rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(same), "--out", str(same)])
        check(rc == 1 and "拒绝覆盖原图" in err and same.read_bytes() == shash, "显式输出等于输入被拒绝且原图不变", err)
        alias = t / "sub" / ".." / "same.jpg"
        (t / "sub").mkdir()
        rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(same), "--out", str(alias)])
        check(rc == 1 and "拒绝覆盖原图" in err and same.read_bytes() == shash, "规范化后同一路径（sub/../）也拒绝覆盖", err)
        hard = t / "hard_same.jpg"
        os.link(same, hard)
        hsh = hard.read_bytes()
        rc, out, err = run_tool(exe, ["--style", "m3", "--in", str(same), "--out", str(hard)])
        check(rc == 1 and "拒绝覆盖原图" in err and same.read_bytes() == shash and hard.read_bytes() == hsh,
              "输出是原图硬链接（不同路径、同 inode）也拒绝覆盖", err)
        # 符号链接在 Android 通过 stat 的同 inode 判定；Windows 无权限时可退而测试无需特权的目录联接。
        link_alias = t / "sym_same.jpg"
        link_made = False
        try:
            os.symlink(same, link_alias)
            link_made = True
        except OSError:
            pass
        if link_made:
            rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(same), "--out", str(link_alias)])
            check(rc == 1 and "拒绝覆盖原图" in err and same.read_bytes() == shash,
                  "输出是原图符号链接也拒绝覆盖", err)
        elif os.name == "nt":
            real_dir = t / "junction_real"
            real_dir.mkdir()
            jreal = real_dir / "photo.jpg"
            jreal.write_bytes(grad.read_bytes())
            jhash = jreal.read_bytes()
            jdir = t / "junction_alias"
            made = subprocess.run(["cmd", "/c", "mklink", "/J", str(jdir), str(real_dir)],
                                  capture_output=True, timeout=30)
            if made.returncode == 0:
                rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(jreal), "--out", str(jdir / "photo.jpg")])
                check(rc == 1 and "拒绝覆盖原图" in err and jreal.read_bytes() == jhash,
                      "Windows 目录联接别名指向同一文件也拒绝覆盖", err)
        else:
            check(False, "输出是原图符号链接也拒绝覆盖", "测试环境无法创建符号链接")

        print("== 四、元数据原样保留 / 未知段剔除 ==")
        ex = Image.Exif()
        ex[0x010F] = "XCamLUTTestMake"
        ex[0x0110] = "HostGradient"
        ex[0x0112] = 6
        jfif = in_segment(0xE0, b"JFIF\0\x01\x02\x01\x00\x48\x00\x48\x00\x00")
        app1_exif = in_segment(0xE1, b"Exif\0\0" + ex.tobytes() + b"embedded-thumb-bytes-\xff\xd8\xff\xd9")
        xmp = in_segment(0xE1, b"http://ns.adobe.com/xap/1.0/\0" + b"<x:xmpmeta xmlns:x='adobe:ns:meta/'><rdf:RDF xmlns:rdf='http://www.w3.org/1999/02/22-rdf-syntax-ns#'/></x:xmpmeta>")
        icc = in_segment(0xE2, b"ICC_PROFILE\0\x01\x01" + bytes(range(256)) + b"ICC-DATA")
        unknown_app1 = in_segment(0xE1, b"NotExif\0" + b"must-be-dropped")
        unknown_app13 = in_segment(0xED, b"Photoshop 3.0\0" + b"must-be-dropped")
        unknown_app2 = in_segment(0xE2, b"NOT_ICC_PROFILE\0" + b"must-be-dropped")
        meta_src_data = b"\xff\xd8" + jfif + app1_exif + xmp + icc + unknown_app1 + unknown_app13 + unknown_app2 + strip_app(grad.read_bytes())
        meta_src = t / "meta.jpg"
        meta_src.write_bytes(meta_src_data)
        with Image.open(meta_src) as im:
            check(im.size == (96, 96), "测试夹具原图可解码且未预先旋转")
        rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(meta_src)])
        meta_out = t / "meta_m9.jpg"
        check(rc == 0 and meta_out.is_file(), "含元数据源图处理成功", out + err)
        preserved = [jfif, app1_exif, xmp, icc]
        gotapps = leading_apps(meta_out.read_bytes())
        check(gotapps[:4] == preserved, "JFIF / EXIF(含内嵌缩略图字节) / XMP / ICC 完整逐字节保留且顺序不变")
        check(not any(s in gotapps for s in (unknown_app1, unknown_app13, unknown_app2)), "非白名单 APP1/APP2/APP13 不保留")
        with Image.open(meta_out) as im:
            check(im.size == (96, 96), "Orientation=6 仅保留标记，成片尺寸不被旋转")
            im.load()
        check(not list(t.glob("*.tmp")) and not list(t.glob("*.xcam-lut-*")), "成功后无临时文件残留")

        print("== 五、失败路径不破坏输入 / 既有输出 ==")
        junk = t / "junk.jpg"
        junk.write_bytes(b"this is not a jpeg")
        keep = t / "keep.jpg"
        keep.write_bytes(b"KEEP-FOR-FAILED-TEST")
        rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(junk), "--out", str(keep)])
        check(rc == 1 and keep.read_bytes() == b"KEEP-FOR-FAILED-TEST" and "不是有效的 JPEG 结构" in err, "坏输入失败不清空既有输出", err)
        check(not list(t.glob("*.xcam-lut-*.tmp")), "失败后无临时文件残留")
        png = t / "fake.jpg"
        Image.new("RGB", (8, 8), (1, 2, 3)).save(png, "PNG")
        rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(png), "--out", str(t / "fake_out.jpg")])
        check(rc == 1 and not (t / "fake_out.jpg").exists(), "PNG 改后缀不会被当 JPEG 处理", err)

        # 只改 SOF 的宽高为 8193x8193；stbi_info 在解码前给出尺寸，触发 64 MiP 上限而不分配大内存。
        raw = bytearray(grad.read_bytes())
        sof = raw.find(b"\xff\xc0\x00\x11\x08")
        check(sof > 0, "找到测试 JPEG 的 SOF0 头")
        if sof > 0:
            raw[sof + 5:sof + 7] = (8193).to_bytes(2, "big")
            raw[sof + 7:sof + 9] = (8193).to_bytes(2, "big")
            huge = t / "huge-header.jpg"
            huge.write_bytes(raw)
            rc, out, err = run_tool(exe, ["--style", "m3", "--in", str(huge), "--out", str(t / "huge_out.jpg")])
            check(rc == 1 and "像素超限" in err and not (t / "huge_out.jpg").exists(), "超过 67,108,864 像素被拒绝且不生成输出", err)

        print("== 六、目录批处理、派生跳过、继续汇总 ==")
        binp = t / "batch_in"
        binp.mkdir()
        for name, col in (("a.jpg", (220, 40, 70)), ("b.JPEG", (30, 180, 90)), ("orphan_m9.jpg", (12, 34, 56))):
            Image.new("RGB", (32, 32), col).save(binp / name, "JPEG", quality=100)
        (binp / "notes.txt").write_bytes(b"not an image")
        before_a = (binp / "a.jpg").read_bytes()
        before_b = (binp / "b.JPEG").read_bytes()
        before_orphan = (binp / "orphan_m9.jpg").read_bytes()
        outdir = t / "batch_out_new"
        rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(binp), "--out", str(outdir)])
        check(rc == 0 and outdir.is_dir(), "显式输出目录可创建一层", out + err)
        check((outdir / "a_m9.jpg").is_file() and (outdir / "b_m9.jpg").is_file(), "目录批处理生成 a_m9.jpg 与 b_m9.jpg（含大写扩展名）")
        check(not (outdir / "orphan_m9_m9.jpg").exists() and not (outdir / "orphan_m9.jpg").exists(), "已有派生图 orphan_m9.jpg 被跳过")
        check(not (outdir / "notes_m9.jpg").exists(), "非 JPEG 被跳过")
        check((binp / "a.jpg").read_bytes() == before_a and (binp / "b.JPEG").read_bytes() == before_b and (binp / "orphan_m9.jpg").read_bytes() == before_orphan,
              "批处理后输入目录所有文件字节不变")
        rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(binp), "--out", str(outdir)])
        check(rc == 0 and "成功 2" in out and "失败 0" in out and "跳过 2" in out, "重复批处理仍成功 2 / 失败 0 / 跳过 2", out + err)
        check(not (outdir / "a_m9_m9.jpg").exists() and not (outdir / "b_m9_m9.jpg").exists(), "不生成派生图的派生图")
        (binp / "bad.jpg").write_bytes(b"broken jpeg data")
        rc, out, err = run_tool(exe, ["--style", "m9", "--in", str(binp), "--out", str(outdir)])
        check(rc == 1 and "成功 2" in out and "失败 1" in out and "跳过 2" in out, "坏图存在时其余项继续并汇总返回 1", out + err)
        check(not (outdir / "bad_m9.jpg").exists(), "坏图不生成输出")

        indir = t / "batch_same_in"
        indir.mkdir()
        for name, col in (("one.jpg", (90, 180, 240)), ("two.jpeg", (240, 90, 180)), ("keep_m3.jpg", (7, 8, 9))):
            Image.new("RGB", (24, 24), col).save(indir / name, "JPEG", quality=100)
        one_before = (indir / "one.jpg").read_bytes()
        keep_before = (indir / "keep_m3.jpg").read_bytes()
        rc, out, err = run_tool(exe, ["--style", "m3", "--in", str(indir)])
        check(rc == 0 and (indir / "one_m3.jpg").is_file() and (indir / "two_m3.jpg").is_file(), "目录无 --out 时原地另存 _m3，不移动原图", out + err)
        check((indir / "one.jpg").read_bytes() == one_before and (indir / "keep_m3.jpg").read_bytes() == keep_before, "原地批处理不覆盖源文件或被跳过的派生图")
        check(not (indir / "keep_m3_m3.jpg").exists(), "原地批处理跳过 keep_m3.jpg")

        print("== 七、水印（v1.8.13） ==")

        def build_exif_tiff(model="Xiaomi 15 Ultra", orientation=1, date="2026:12:28 18:30:05",
                            exposure=(1, 100), fnum=(190, 100), focal=(2300, 100), iso=100, gps=None):
            """标准大端 TIFF：IFD0(Model/Orientation/ExifIFD[/GPSIFD]) + Exif SubIFD [+ GPS IFD]；
            rational 按规范写 type 5 + 偏移（Pillow 直接赋值会把 tuple 写成 SHORT[2]，不算数）。
            gps = {"lat": ("N", (31, 41, 41.22)), "lon": ("E", (120, 43, 38.52))}。"""
            ifd0_n = 4 if gps else 3
            sub_n = 5
            gps_n = 4
            ifd0_off = 8
            sub_off = ifd0_off + 2 + 12 * ifd0_n + 4
            gps_off = sub_off + 2 + 12 * sub_n + 4
            data_off = gps_off + (2 + 12 * gps_n + 4 if gps else 0)
            data = bytearray()

            def put(blob):
                off = data_off + len(data)
                data.extend(blob)
                return off

            model_b = model.encode() + b"\0"
            date_b = date.encode() + b"\0"
            model_off = put(model_b)
            date_off = put(date_b)
            exp_off = put(struct.pack(">II", *exposure))
            fnum_off = put(struct.pack(">II", *fnum))
            focal_off = put(struct.pack(">II", *focal))

            def ent(tag, typ, count, value):
                return struct.pack(">HHI", tag, typ, count) + value

            gps_extra = b""
            if gps:
                lat_ref, lat = gps["lat"]
                lon_ref, lon = gps["lon"]
                lat_ref_b = lat_ref.encode() + b"\0"
                lon_ref_b = lon_ref.encode() + b"\0"
                lat_off = put(b"".join(struct.pack(">II", int(round(v * 10000)), 10000) for v in lat))
                lon_off = put(b"".join(struct.pack(">II", int(round(v * 10000)), 10000) for v in lon))
                gps_extra = (struct.pack(">H", gps_n)
                             + ent(0x0001, 2, len(lat_ref_b), lat_ref_b.ljust(4, b"\0"))
                             + ent(0x0002, 5, 3, struct.pack(">I", lat_off))
                             + ent(0x0003, 2, len(lon_ref_b), lon_ref_b.ljust(4, b"\0"))
                             + ent(0x0004, 5, 3, struct.pack(">I", lon_off))
                             + struct.pack(">I", 0))

            ifd0 = struct.pack(">H", ifd0_n)
            ifd0 += ent(0x0110, 2, len(model_b), struct.pack(">I", model_off))
            ifd0 += ent(0x0112, 3, 1, struct.pack(">HH", orientation, 0))
            ifd0 += ent(0x8769, 4, 1, struct.pack(">I", sub_off))
            if gps:
                ifd0 += ent(0x8825, 4, 1, struct.pack(">I", gps_off))
            ifd0 += struct.pack(">I", 0)
            sub = struct.pack(">H", sub_n)
            sub += ent(0x829A, 5, 1, struct.pack(">I", exp_off))
            sub += ent(0x829D, 5, 1, struct.pack(">I", fnum_off))
            sub += ent(0x8827, 3, 1, struct.pack(">HH", iso, 0))
            sub += ent(0x9003, 2, len(date_b), struct.pack(">I", date_off))
            sub += ent(0x920A, 5, 1, struct.pack(">I", focal_off))
            sub += struct.pack(">I", 0)
            return b"MM\x00\x2a" + struct.pack(">I", ifd0_off) + ifd0 + sub + gps_extra + bytes(data)

        def wm_photo(path, w=640, h=480, color=(60, 120, 180), with_exif=True, orientation=1, gps=None):
            Image.new("RGB", (w, h), color).save(path, "JPEG", quality=95)
            if with_exif:
                raw = path.read_bytes()
                tiff = build_exif_tiff(orientation=orientation, gps=gps)
                path.write_bytes(raw[:2] + in_segment(0xE1, b"Exif\0\0" + tiff) + raw[2:])

        def wm_rgb(path):
            with Image.open(path) as im:
                return np.asarray(im.convert("RGB"), dtype=np.int16)

        def red_mask(arr):
            return (arr[:, :, 0] > 140) & (arr[:, :, 0] - arr[:, :, 1] > 60)

        wm_base = t / "wm_base.jpg"
        wm_photo(wm_base)
        base_bytes = wm_base.read_bytes()

        # 7.1 参数校验
        bads = [
            (["--style", "m9", "--wm-preset", "light"], "--wm-preset"),
            (["--watermark", "--wm-preset", "bogus"], "preset"),
            (["--watermark", "--wm-pos", "xx"], "pos"),
            (["--watermark", "--wm-scale", "4"], "scale4"),
            (["--watermark", "--wm-scale", "201"], "scale201"),
            (["--watermark", "--wm-margin", "-1"], "margin-1"),
            (["--watermark", "--wm-margin", "201"], "margin201"),
            (["--watermark", "--wm-fields", "model,bogus"], "fields"),
            (["--watermark", "--wm-fields", "model,"], "fields-trail"),
            (["--watermark", "--wm-fields", "nonex"], "fields-nonex"),
        ]
        allok = True
        bad_detail = ""
        for i, (extra, tag) in enumerate(bads):
            bo = t / f"wm_bad_{i}.jpg"
            rc, out, err = run_tool(exe, [*extra, "--in", str(wm_base), "--out", str(bo)])
            if rc != 2 or bo.exists():
                allok = False
                bad_detail += f" [{tag}] rc={rc} exists={bo.exists()} {err.strip()[:120]}"
        check(allok, "水印非法参数（缺 --watermark / 越界 / 未知枚举）全部退出码 2 且不出图", bad_detail)

        # 7.2 输出命名与不覆盖原图
        ndir = t / "wm_name"
        ndir.mkdir()
        na = ndir / "a.jpg"
        na.write_bytes(base_bytes)
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(na)])
        check(rc == 0 and (ndir / "a_wm.jpg").is_file() and na.read_bytes() == base_bytes,
              "仅水印原地另存 a_wm.jpg，原图字节不变", out + err)
        rc, out, err = run_tool(exe, ["--style", "m9", "--watermark", "--in", str(na)])
        check(rc == 0 and (ndir / "a_m9_wm.jpg").is_file() and na.read_bytes() == base_bytes,
              "m9+水印原地另存 a_m9_wm.jpg", out + err)
        custom = ndir / "custom.jpg"
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(na), "--out", str(custom)])
        check(rc == 0 and custom.is_file() and not (ndir / "custom_wm.jpg").exists(),
              "显式 --out 使用指定文件名，不额外派生", out + err)
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(na)])
        check(rc == 0 and (ndir / "a_wm.jpg").is_file(), "重复仅水印处理（覆盖已有派生输出）仍成功", out + err)

        # 7.3 仅红标：fields none 走 classic 条（红标居中底部）；minimal 走 outline 块（红标右下角）。
        ref_none = t / "wm_ref_none.jpg"
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(wm_base), "--out", str(ref_none), "--wm-fields", "none"])
        check(rc == 0 and ref_none.is_file(), "仅红标（--wm-fields none）处理成功", out + err)
        arr = wm_rgb(ref_none)
        rm = red_mask(arr)
        ys, xs = np.nonzero(rm)
        if xs.size:
            ccx = (xs.min() + xs.max()) / 2.0; ccy = (ys.min() + ys.max()) / 2.0
            check(abs(ccx - 387) <= 6 and 420 <= ccy <= 470, "fields none 红标位于条内 x≈373（370/635）",
                  f"center=({ccx:.1f},{ccy:.1f}) n={xs.size}")
        else:
            check(False, "找到红标像素", "none")
        min_out = t / "wm_minimal.jpg"
        rc, out, err = run_tool(exe, ["--watermark", "--wm-preset", "minimal", "--in", str(wm_base), "--out", str(min_out)])
        check(rc == 0 and min_out.is_file(), "minimal 预设处理成功", out + err)
        if min_out.is_file():
            arr2 = wm_rgb(min_out); src_rgb2 = wm_rgb(wm_base)
            rm2 = red_mask(arr2)
            ys, xs = np.nonzero(rm2)
            if xs.size:
                ccx = (xs.min() + xs.max()) / 2.0; ccy = (ys.min() + ys.max()) / 2.0
                check(xs.size > 20 and abs(ccx - 615.5) < 5 and abs(ccy - 455.5) < 5,
                      "minimal 红标位于右下角 (615.5,455.5)（旧块布局）", f"center=({ccx:.1f},{ccy:.1f})")
                outside = rm2.copy(); outside[436:480, 596:640] = False
                check(not outside.any(), "minimal 红标 ROI 之外没有红色像素", f"outside={int(outside.sum())}")
            else:
                check(False, "找到红标像素", "none")
            roi = np.zeros(arr2.shape[:2], bool); roi[436:480, 596:640] = True
            d = np.abs(arr2 - src_rgb2).max(axis=2)
            check(int(d[~roi].max()) <= 24, "minimal 除红标 ROI 外像素与原图解码一致（差 ≤ 24）", f"max={int(d[~roi].max())}")

        # 7.4 预设差异：相对原图，classic 白底、light 黑底、outline 无底栏。
        outs = {}
        for pname in ("classic", "light", "outline"):
            po = t / f"wm_{pname}.jpg"
            rc, out, err = run_tool(exe, ["--watermark", "--wm-preset", pname, "--in", str(wm_base), "--out", str(po)])
            check(rc == 0 and po.is_file(), f"--wm-preset {pname} 处理成功", out + err)
            outs[pname] = po
        if all(p.is_file() for p in [outs.get("classic"), outs.get("light"), outs.get("outline")]):
            base = wm_rgb(wm_base)
            cl = wm_rgb(outs["classic"])
            li = wm_rgb(outs["light"])
            ol = wm_rgb(outs["outline"])
            bot = np.zeros(base.shape[:2], bool); bot[405:480, :] = True
            # classic bar is white (248) over base (60,120,180)
            check(abs(float(cl[bot].mean()) - 180) < 90 and float(cl[bot].mean()) > float(base[bot].mean()),
                  "classic 底部条整体变亮（白底）", f"{float(base[bot].mean()):.1f}->{float(cl[bot].mean()):.1f}")
            check(float(li[bot].mean()) < float(base[bot].mean()),
                  "light 底部条整体变暗（黑底）", f"{float(base[bot].mean()):.1f}->{float(li[bot].mean()):.1f}")
            # outline has no bar: bottom row area mostly still base color except text pixels
            od = int(np.any(np.abs(ol - base) > 12, axis=2)[bot].sum())
            cd = int(np.any(np.abs(cl - base) > 12, axis=2)[bot].sum())
            check(od > 100 and od < cd, "outline 只画文字描边，无底栏（改动像素远少于 classic）", f"outline={od} classic={cd}")

        # 7.4a 小米机型行整行粗体：机型行首 "xiaomi" 段是粗体字形，有墨迹。
        xm_out = t / "wm_xiaomi_style.jpg"
        rc, out, err = run_tool(exe, ["--watermark", "--wm-fields", "model", "--in", str(wm_base), "--out", str(xm_out)])
        check(rc == 0 and xm_out.is_file(), "小米机型段渲染成功", out + err)
        if xm_out.is_file():
            xa = wm_rgb(xm_out)
            band = xa[424:470, 23:83].astype(np.int32)
            dark = int((band.max(axis=2) < 120).sum())
            nonwhite = int((band.max(axis=2) < 230).sum())
            check(dark > 0 and nonwhite > dark, "机型行 xiaomi 段有字形笔画", f"dark={dark} nonwhite={nonwhite}")

# 7.4b GPS 经纬度行：有 GPS 时多一行；无 GPS 时 --wm-fields gps 等同 none
        gps_photo = t / "wm_gps.jpg"
        wm_photo(gps_photo, gps={"lat": ("N", (31, 41, 41.22)), "lon": ("E", (120, 43, 38.52))})
        gps_none = t / "wm_gps_none.jpg"
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(gps_photo), "--out", str(gps_none), "--wm-fields", "none"])
        gps_only = t / "wm_gps_only.jpg"
        rc2, out2, err2 = run_tool(exe, ["--watermark", "--in", str(gps_photo), "--out", str(gps_only), "--wm-fields", "gps"])
        if rc == 0 and rc2 == 0 and gps_none.is_file() and gps_only.is_file():
            ga = wm_rgb(gps_only)
            gn = wm_rgb(gps_none)
            gd = int(np.any(np.abs(ga - gn) > 12, axis=2).sum())
            check(gd > 500, "GPS 字段画出经纬度行（--wm-fields gps 与 none 有差异）", f"diff={gd}")
        else:
            check(False, "GPS 字段画出经纬度行", out + err + out2 + err2)
        nogps_only = t / "wm_nogps_only.jpg"
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(wm_base), "--out", str(nogps_only), "--wm-fields", "gps"])
        check(rc == 0 and nogps_only.is_file() and nogps_only.read_bytes() == ref_none.read_bytes(),
              "无 GPS 数据时 --wm-fields gps 等同 none（不画空行）", out + err)

        # 7.5 Orientation=6：先旋转像素再画，输出尺寸互换、Orientation 归 1、EXIF 保留
        rot_in = t / "wm_rot6.jpg"
        wm_photo(rot_in, 640, 480, orientation=6)
        rot_out = t / "wm_rot6_wm.jpg"
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(rot_in), "--out", str(rot_out)])
        check(rc == 0 and rot_out.is_file(), "Orientation=6 水印处理成功", out + err)
        if rot_out.is_file():
            with Image.open(rot_out) as im:
                check(im.size == (480, 640), "Orientation=6 水印成片旋转为 480x640", str(im.size))
                exif = im.getexif()
                check(int(exif.get(0x0112, 0)) == 1, "水印成片 EXIF Orientation 归 1", str(exif.get(0x0112)))
                check(exif.get(0x0110) == "Xiaomi 15 Ultra", "水印成片 EXIF Model 保留", str(exif.get(0x0110)))
                sub = exif.get_ifd(0x8769)
                check(sub.get(0x8827) == 100 and sub.get(0x9003) == "2026:12:28 18:30:05",
                      "水印成片 Exif SubIFD 参数保留", str(dict(sub)))
                im.load()
            ra = wm_rgb(rot_out)
            rm = red_mask(ra)
            ys, xs = np.nonzero(rm)
            if xs.size:
                rcx = (xs.min() + xs.max()) / 2.0
                rcy = (ys.min() + ys.max()) / 2.0
                check(xs.size > 100 and abs(rcx - 290.0) < 8 and 600 <= rcy <= 626
                      and (xs.max() - xs.min()) >= 15 and (ys.max() - ys.min()) >= 15,
                      "旋转后红标位于成片底部条内 x≈290（370/635）",
                      f"center=({rcx:.1f},{rcy:.1f}) bbox=({xs.min()},{ys.min()})-({xs.max()},{ys.max()})")
                check(not rm[:560, :].any(), "旋转后上方区域没有红色水印", "")
            else:
                check(False, "旋转后找到红标", "none")

        # 7.5b 长焦高 ISO：参数行 120mm f/2.8 1/1000s 加 ISO3200 在 3472 宽下
        # 原字号放不下，必须降字号把 ISO 也画出来（不能整段跳过 ISO）。
        lf_in = t / "wm_longfocal_in.jpg"
        lf_out = t / "wm_longfocal_out.jpg"
        Image.new("RGB", (3472, 4640), (120, 140, 160)).save(lf_in, "JPEG", quality=85)
        lf_raw = lf_in.read_bytes()
        lf_tiff = build_exif_tiff(model="22041216C", exposure=(1, 1000),
                                  fnum=(28, 10), focal=(120, 1), iso=3200)
        lf_in.write_bytes(lf_raw[:2] + in_segment(0xE1, b"Exif\0\0" + lf_tiff) + lf_raw[2:])
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(lf_in), "--out", str(lf_out)])
        check(rc == 0 and lf_out.is_file(), "长焦高 ISO 样片加水印成功", out + err)
        if lf_out.is_file():
            with Image.open(lf_out) as im:
                w, h = im.size
            la = wm_rgb(lf_out)
            bar_y0 = h - int(w * 70.0 / 635.0 + 0.5)
            rx = int(w * 420.0 / 635.0 + 0.5)
            right = w - int(w * 23.0 / 635.0 + 0.5)
            top1 = bar_y0 + int(w * 20.0 / 635.0 + 0.5)
            top2 = bar_y0 + int(w * 41.0 / 635.0 + 0.5)
            reg = la[top1:top2, rx:right].mean(axis=2)
            cols = np.nonzero((reg < 120).any(axis=0))[0]
            check(cols.size > 0 and int(cols.max()) > 760,
                  "长焦高 ISO 参数区延伸到 ISO 段（x>760）", f"cols.max={int(cols.max()) if cols.size else None}")

        # 7.6 无 EXIF 输入：正常出图，只画红标
        plain = t / "wm_plain.jpg"
        Image.new("RGB", (320, 240), (60, 120, 180)).save(plain, "JPEG", quality=95)
        plain_out = t / "wm_plain_out.jpg"
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(plain), "--out", str(plain_out)])
        check(rc == 0 and plain_out.is_file(), "无 EXIF 的 JPEG 仍能加水印", out + err)
        if plain_out.is_file():
            with Image.open(plain_out) as im:
                check(im.size == (320, 240), "无 EXIF 输入输出尺寸 320x240", str(im.size))
                check(len(im.getexif()) == 0, "无 EXIF 输入不凭空添加 EXIF", str(dict(im.getexif())))
            pa = wm_rgb(plain_out)
            pm = red_mask(pa)
            ys, xs = np.nonzero(pm)
            if xs.size:
                pcx = (xs.min() + xs.max()) / 2.0
                pcy = (ys.min() + ys.max()) / 2.0
                check(abs(pcx - 192.0) < 6 and abs(pcy - 222.0) < 6, "无 EXIF 红标位于底部条内 (192,222)，不画文字", f"center=({pcx:.1f},{pcy:.1f}) n={xs.size}")
            else:
                check(False, "无 EXIF 输出仍画红标", "none")

        # 7.7 畸形 EXIF 不崩溃
        small_raw = plain.read_bytes()
        bad_tiffs = {
            "ifd_oob": b"MM\x00\x2a" + struct.pack(">I", 0x7FFFFFF0),
            "count_huge": b"MM\x00\x2a" + struct.pack(">I", 8) + struct.pack(">H", 0xFFFF) + b"\x00" * 8,
            "self_loop": b"II\x2a\x00" + struct.pack("<I", 8) + struct.pack("<H", 1) + struct.pack("<HHI", 0x8769, 4, 1) + struct.pack("<I", 8) + struct.pack("<I", 0),
        }
        for cname, tiff in bad_tiffs.items():
            bad = t / f"wm_mal_{cname}.jpg"
            bad.write_bytes(b"\xff\xd8" + in_segment(0xE1, b"Exif\0\0" + tiff) + small_raw[2:])
            bout = t / f"wm_mal_out_{cname}.jpg"
            rc, out, err = run_tool(exe, ["--watermark", "--in", str(bad), "--out", str(bout)])
            check(rc == 0 and bout.is_file(), f"畸形 EXIF（{cname}）不崩溃并正常出图", f"rc={rc} {err.strip()[:160]}")

        # 7.8 批处理跳过 _wm / _m9_wm 派生图
        wb = t / "wm_batch_in"
        wb.mkdir()
        wm_photo(wb / "a.jpg")
        shutil.copyfile(wb / "a.jpg", wb / "a_wm.jpg")
        wm_photo(wb / "b.JPEG")
        shutil.copyfile(wb / "b.JPEG", wb / "b_m9_wm.jpg")
        (wb / "note.txt").write_bytes(b"x")
        wout = t / "wm_batch_out"
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(wb), "--out", str(wout)])
        check(rc == 0 and "成功 2" in out and "跳过 3" in out and "失败 0" in out,
              "仅水印批处理：成功 2 / 跳过 3（_wm、_m9_wm、非 JPEG）", out + err)
        check((wout / "a_wm.jpg").is_file() and (wout / "b_wm.jpg").is_file()
              and not (wout / "a_wm_wm.jpg").exists() and not (wout / "b_m9_wm_wm.jpg").exists(),
              "仅水印批处理输出 a_wm.jpg / b_wm.jpg，不生成派生图的派生图")
        rc, out, err = run_tool(exe, ["--style", "m9", "--watermark", "--in", str(wb), "--out", str(wout / "m9")])
        check(rc == 0 and (wout / "m9" / "a_m9_wm.jpg").is_file() and (wout / "m9" / "b_m9_wm.jpg").is_file(),
              "m9+水印批处理输出 a_m9_wm.jpg / b_m9_wm.jpg", out + err)

        # 7.9 风格+水印同次处理 & 大图主进程耗时
        both = t / "wm_both.jpg"
        rc, out, err = run_tool(exe, ["--style", "m9", "--watermark", "--in", str(wm_base), "--out", str(both)])
        check(rc == 0 and both.is_file() and wm_rgb(both).shape == (480, 640, 3), "m9 LUT + 水印同一次处理成功", out + err)
        big = t / "wm_big.jpg"
        Image.new("RGB", (4000, 3000), (90, 110, 130)).save(big, "JPEG", quality=92)
        big_out = t / "wm_big_wm.jpg"
        t0 = time.time()
        rc, out, err = run_tool(exe, ["--watermark", "--in", str(big), "--out", str(big_out)])
        dt_ms = (time.time() - t0) * 1000.0
        print(f"  info 4000x3000 加水印主机耗时 {dt_ms:.0f} ms")
        check(rc == 0 and big_out.is_file(), "4000x3000 大图加水印成功", out + err)

    print(f"\n通过: {passed}\n失败: {failed}")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
