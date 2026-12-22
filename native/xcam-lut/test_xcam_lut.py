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

    print(f"\n通过: {passed}\n失败: {failed}")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
