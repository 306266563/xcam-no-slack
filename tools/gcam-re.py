#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""gcam-re.py —— 对 Google Camera（GCam / 移植版 APK）做静态逆向，把读得出来的东西落成文件。

为什么要有这个工具
------------------
模块的 night-multiframe 只能动 morpho_lowlight*.xml 里那 6 个标签，那些标签是**厂商起的名字**。
想从 Google 那边搬东西过来，第一道坎不是「能不能改」，而是「Google 把参数叫什么、放在哪」。
这个工具只做静态提取：解开 APK、拆 ELF 动态符号表、扫字符串、抠 assets 里的配置，
再按关键字把 GCam 的参数名映射回 morpho 的标签，输出一份能拿去实拍 A/B 的候选清单。

它不做什么
----------
不改 APK、不重打包、不注入、不联网、不下载、不执行。只读文件 + 写报告。
（想拿 .so 做动态分析请自己上 Frida/Ghidra，那是另一条线，不在这个脚本里。）

与 apk-info.py 的分工
---------------------
  `tools/apk-info.py`  —— 通用 APK 拆解：DEX 里的 `persist.vendor.camera.*` 属性字面量、
                          assets 导出。找「设备侧真实键名」用它。
  本脚本 `gcam-re.py`   —— 只管两件 apk-info 不做的事：① ELF `.dynsym` 导出符号的
                          逐库提取（含架构判定）；② 把挖到的参数名按语义映射回
                          morpho 那 6 个标签，直接产出候选 `overrides.list` 条目。
两者对同一个 APK 可以连着跑，互不覆盖。

用法
----
  python tools/gcam-re.py <apk 或解包后的目录> [--out DIR] [--min-len N]
  python tools/gcam-re.py --selftest

输出目录结构
------------
  <out>/REPORT.md          人读的报告（含接缝结论，换台机器跑也自带上下文）
  <out>/symbols.txt        全部 ELF 动态符号（带来源库名与架构）
  <out>/strings.txt        关键字过滤后的候选字符串
  <out>/configs/           从 APK 里抠出来的配置原文
  <out>/candidates.list    映射到 morpho 标签的候选条目（取值留空待实拍填）

已知事实（写死在结论里，不在运行时探测）
----------------------------------------
Google 没有公开 HDR+ 的源码，公开的是论文：
  · Burst photography for HDR and low-light imaging on mobile cameras（SIGGRAPH 2016）
  · Handheld Mobile Photography in Very Low Light（Night Sight，2019）
  · HDR+ with Bracketing（2021）
算法本体的机器码在 GCam APK 的 libgcam.so / liblightcycle.so 一类库里，按 ABI 分目录，
已 strip，只能从 .dynsym 导出符号 + 字符串常量去还原参数名与调用顺序。
"""

from __future__ import annotations

import argparse
import re
import struct
import sys
import zipfile
from pathlib import Path

TOOL_VERSION = "1.0"

# ---------------------------------------------------------------- ELF

EM_MACHINE = {
    3: "x86", 8: "mips", 20: "ppc", 40: "arm", 62: "x86_64",
    183: "aarch64", 243: "riscv", 164: "mips64",
}

SHT_STRTAB = 3
SHT_DYNSYM = 11


def elf_dynsym(data: bytes):
    """从 ELF 里抽动态符号表。返回 (arch, names)；不是 ELF 或没有 dynsym 时返回 (None|arch, [])。"""
    if len(data) < 52 or data[:4] != b"\x7fELF":
        return None, []
    ei_class, ei_data = data[4], data[5]
    if ei_class not in (1, 2) or ei_data not in (1, 2):
        return None, []
    e = "<" if ei_data == 1 else ">"
    try:
        if ei_class == 2:
            e_shoff = struct.unpack_from(e + "Q", data, 0x28)[0]
            e_shentsize = struct.unpack_from(e + "H", data, 0x3A)[0]
            e_shnum = struct.unpack_from(e + "H", data, 0x3C)[0]
            sh_fmt = e + "IIQQQQIIQQ"
        else:
            e_shoff = struct.unpack_from(e + "I", data, 0x20)[0]
            e_shentsize = struct.unpack_from(e + "H", data, 0x2E)[0]
            e_shnum = struct.unpack_from(e + "H", data, 0x30)[0]
            sh_fmt = e + "IIIIIIIIII"
        e_machine = struct.unpack_from(e + "H", data, 0x12)[0]
    except struct.error:
        return None, []
    arch = EM_MACHINE.get(e_machine, "em%d" % e_machine)

    sh_size = struct.calcsize(sh_fmt)
    if not e_shoff or not e_shnum or e_shentsize < sh_size:
        return arch, []
    if e_shoff + e_shnum * e_shentsize > len(data):
        return arch, []

    secs = []
    for i in range(e_shnum):
        try:
            f = struct.unpack_from(sh_fmt, data, e_shoff + i * e_shentsize)
        except struct.error:
            break
        secs.append({"type": f[1], "offset": f[4], "size": f[5], "link": f[6], "entsize": f[9]})

    sym_size = 24 if ei_class == 2 else 16
    names = []
    for s in secs:
        if s["type"] != SHT_DYNSYM or not s["size"]:
            continue
        if s["link"] >= len(secs):
            continue
        st = secs[s["link"]]
        if st["type"] != SHT_STRTAB:
            continue
        strtab = data[st["offset"]: st["offset"] + st["size"]]
        if not strtab:
            continue
        count = s["size"] // sym_size
        for j in range(count):
            off = s["offset"] + j * sym_size
            try:
                st_name = struct.unpack_from(e + "I", data, off)[0]
            except struct.error:
                break
            if not st_name or st_name >= len(strtab):
                continue
            end = strtab.find(b"\0", st_name)
            if end < 0:
                end = len(strtab)
            nm = strtab[st_name:end].decode("utf-8", "replace")
            if nm and nm not in names:
                names.append(nm)
    return arch, names


# ---------------------------------------------------------------- strings

PRINTABLE = re.compile(rb"[\x20-\x7e]{6,}")


def extract_strings(data: bytes, min_len: int = 6):
    out = []
    seen = set()
    for m in PRINTABLE.finditer(data):
        if len(m.group()) < min_len:
            continue
        s = m.group().decode("ascii", "replace")
        if s in seen:
            continue
        seen.add(s)
        out.append(s)
    return out


RELEVANT = re.compile(
    r"(hdr|gcam|hdrplus|night|noise|denoise|merge|reprocess|tone|awb|sharpen|sharp|"
    r"burst|shutter|exposure|gain|black_?level|pdaf|lightcycle|barhopper|"
    r"libgcam|ipu|ipa_)",
    re.I,
)


# ---------------------------------------------------------------- 二进制 AndroidManifest

def axml_strings(data: bytes):
    """从编译后的 AndroidManifest.xml（AXML）里把字符串池抠出来。抠不出就返回 []。"""
    if len(data) < 8 or struct.unpack_from("<H", data, 0)[0] != 0x0001:
        return []
    try:
        header_size = struct.unpack_from("<H", data, 2)[0]
        count = struct.unpack_from("<I", data, 8)[0]
        flags = struct.unpack_from("<I", data, 16)[0]
        strings_start = struct.unpack_from("<I", data, 20)[0]
    except struct.error:
        return []
    if not count or count > 200000 or strings_start >= len(data):
        return []
    utf8 = bool(flags & (1 << 8))
    out = []
    for i in range(count):
        try:
            off = struct.unpack_from("<I", data, header_size + i * 4)[0]
        except struct.error:
            break
        p = strings_start + off
        if p >= len(data):
            continue
        try:
            if utf8:
                # 两个 varint 长度（utf16 与 utf8），然后是 utf8 字节
                if data[p] & 0x80:
                    p += 2
                else:
                    p += 1
                n = data[p]
                if n & 0x80:
                    n = ((n & 0x7F) << 8) | data[p + 1]
                    p += 2
                else:
                    p += 1
                out.append(data[p: p + n].decode("utf-8", "replace"))
            else:
                n = struct.unpack_from("<H", data, p)[0]
                p += 2
                if n & 0x8000:
                    n = ((n & 0x7FFF) << 16) | struct.unpack_from("<H", data, p)[0]
                    p += 2
                out.append(data[p: p + n * 2].decode("utf-16-le", "replace"))
        except (struct.error, IndexError):
            continue
    return out


PKG_RE = re.compile(r"^[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+){2,}$")


def guess_package(manifest: bytes):
    cands = [s for s in axml_strings(manifest) if PKG_RE.match(s)]
    if not cands:
        return None
    ranked = sorted(
        cands,
        key=lambda s: (
            0 if re.search(r"gcam|google|pixel|camera", s, re.I) else 1,
            -s.count("."),
            len(s),
        ),
    )
    return ranked[0]


# ---------------------------------------------------------------- 配置发现与解析

CONFIG_HINT = re.compile(r"(gcam|hdr|tuning|config|profile|\.cfg$|\.gc$|\.xml$|\.json$)", re.I)
MAX_CONFIG = 4 * 1024 * 1024


def kv_from_xml(text: str):
    """不依赖 parser 的宽松 key=value 抽取（AXML 之外的普通 XML 配置都适用）。"""
    rows = []
    for m in re.finditer(r"<([A-Za-z_][\w.:-]*)([^>]*?)/?>", text):
        tag = m.group(1)
        attrs = dict(re.findall(r'([A-Za-z_][\w.:-]*)\s*=\s*"([^"]*)"', m.group(2)))
        if attrs:
            rows.append((tag, attrs))
    return rows


# ---------------------------------------------------------------- 映射表

# morpho 标签 ← GCam/HDR+ 侧可能对应的参数名片段。
# 这张表是「按语义猜」，不是官方对应关系：命中只代表值得拿去 A/B，不代表等价。
MORPHO_MAP = {
    "mergenumber": (
        "merge", "num_frames", "framecount", "frame_count", "burst", "shot",
        "reprocess", "hdrplus_merge", "mf_frames", "zsl",
    ),
    "y_nr_level": (
        "y_nr", "luma", "luminance", "noise_reduction", "denoise", "nr_",
        "bnb", "ee_nr", "jawdenoise",
    ),
    "c_nr_level": (
        "c_nr", "chroma", "color_denoise", "cnr", "chroma_denoise",
    ),
    "spike_noise_level": (
        "spike", "bright_noise", "impulse", "salt",
    ),
    "sharpness": (
        "sharpen", "sharpness", "unsharp", "usm", "edge_enhance",
    ),
    "sharpness_thres": (
        "sharp_thres", "edge_thres", "sharpen_threshold",
    ),
}


def map_params(params):
    """params: 可迭代的参数名。返回 {morpho标签: [(参数名, 命中关键字), ...]}"""
    hit = {k: [] for k in MORPHO_MAP}
    for p in params:
        low = p.lower()
        for tag, keys in MORPHO_MAP.items():
            for k in keys:
                if k in low:
                    hit[tag].append((p, k))
                    break
    return hit


# ---------------------------------------------------------------- 采集

class Collector:
    def __init__(self, out: Path, min_len: int):
        self.out = out
        self.min_len = min_len
        self.symbols = []      # (source, arch, symbol)
        self.strings = []      # (source, string)
        self.configs = []      # (source, bytes)
        self.libs = []         # (source, arch, size, n_syms)
        self.package = None
        self.all_params = []   # 参与映射的参数候选名

    # -- 输入 ------------------------------------------------------
    def from_zip(self, apk: Path):
        with zipfile.ZipFile(apk) as zf:
            for info in zf.infolist():
                if info.is_dir():
                    continue
                name = info.filename
                if name.endswith("AndroidManifest.xml") and self.package is None:
                    self.package = guess_package(zf.read(name))
                    continue
                if info.file_size > (1 << 31):
                    continue
                low = name.lower()
                if low.startswith("lib/") and low.endswith(".so"):
                    self._feed_lib(name, zf.read(name))
                elif self._wants_config(name):
                    if info.file_size <= MAX_CONFIG:
                        self._feed_config(name, zf.read(name))

    def from_dir(self, root: Path):
        for p in sorted(root.rglob("*")):
            if not p.is_file():
                continue
            rel = p.relative_to(root).as_posix()
            low = rel.lower()
            if rel.endswith("AndroidManifest.xml") and self.package is None:
                try:
                    self.package = guess_package(p.read_bytes())
                except OSError:
                    pass
                continue
            if low.startswith("lib/") and low.endswith(".so"):
                self._feed_lib(rel, p.read_bytes())
            elif self._wants_config(rel) and p.stat().st_size <= MAX_CONFIG:
                self._feed_config(rel, p.read_bytes())

    # -- 处理 ------------------------------------------------------
    @staticmethod
    def _wants_config(name: str) -> bool:
        low = name.lower()
        if not (low.startswith("assets/") or low.startswith("res/raw/") or "/raw/" in low):
            return False
        return bool(CONFIG_HINT.search(low))

    def _feed_lib(self, name: str, data: bytes):
        arch, names = elf_dynsym(data)
        self.libs.append((name, arch or "?", len(data), len(names)))
        for n in names:
            self.symbols.append((name, arch or "?", n))
            if RELEVANT.search(n):
                self.all_params.append(n)
        for s in extract_strings(data, self.min_len):
            if RELEVANT.search(s):
                self.strings.append((name, s))
                if re.match(r"^[A-Za-z_][\w.]*$", s):
                    self.all_params.append(s)

    def _feed_config(self, name: str, data: bytes):
        self.configs.append((name, data))
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            return
        for _tag, attrs in kv_from_xml(text):
            for k, v in attrs.items():
                self.all_params.append(k)
                if re.match(r"^[A-Za-z_][\w.]*$", v):
                    self.all_params.append(v)
        for m in re.finditer(r'"([A-Za-z_][\w.]*)"\s*:\s*"?([^",}\n]*)"?', text):
            self.all_params.append(m.group(1))
            if re.match(r"^[A-Za-z_][\w.]*$", m.group(2)):
                self.all_params.append(m.group(2))

    # -- 输出 ------------------------------------------------------
    def write(self):
        self.out.mkdir(parents=True, exist_ok=True)
        (self.out / "configs").mkdir(exist_ok=True)

        with open(self.out / "symbols.txt", "w", encoding="utf-8") as f:
            f.write("# source\tarch\tsymbol\n")
            for src, arch, sym in self.symbols:
                f.write("%s\t%s\t%s\n" % (src, arch, sym))

        with open(self.out / "strings.txt", "w", encoding="utf-8") as f:
            f.write("# source\tstring\n")
            for src, s in self.strings:
                f.write("%s\t%s\n" % (src, s))

        for i, (name, data) in enumerate(self.configs):
            safe = re.sub(r"[^\w.-]+", "_", name.split("/")[-1]) or "config"
            (self.out / "configs" / ("%02d_%s" % (i, safe))).write_bytes(data)

        hits = map_params(self.all_params)
        with open(self.out / "candidates.list", "w", encoding="utf-8") as f:
            f.write("# gcam-re 生成的候选映射 —— 取值不知道，必须实拍 A/B 后手填。\n")
            f.write("# 命中只代表「语义上可能对应」，不是官方等价关系。\n")
            f.write("# 格式同 profiles/*/overrides.list，取消注释前先填数字。\n")
            for tag in MORPHO_MAP:
                f.write("#\n# ---- %s ----\n" % tag)
                if not hits[tag]:
                    f.write("#   （无命中）\n")
                    continue
                for param, key in hits[tag]:
                    f.write('# xml-floor-auto|%s|?|主摄    ← GCam 侧: %s（命中 %r）\n' % (tag, param, key))

        (self.out / "REPORT.md").write_text(self._report(hits), encoding="utf-8")
        return hits

    def _report(self, hits):
        L = []
        L.append("# GCam 静态逆向报告\n")
        L.append("> 由 `tools/gcam-re.py` v%s 生成。只做静态提取，未执行任何 APK 内代码。\n" % TOOL_VERSION)
        L.append("## 样本\n")
        L.append("- 包名（自 AndroidManifest 字符串池推测）：`%s`" % (self.package or "未识别"))
        L.append("- 原生库 %d 个，动态符号 %d 条，关键字命中字符串 %d 条，配置文件 %d 份\n"
                 % (len(self.libs), len(self.symbols), len(self.strings), len(self.configs)))

        L.append("## 原生库清单\n")
        L.append("| 库 | 架构 | 大小 | 导出符号 |")
        L.append("|---|---|---|---|")
        for name, arch, size, n in self.libs:
            L.append("| `%s` | %s | %s | %d |" % (name, arch, _human(size), n))
        L.append("")

        L.append("## 映射到 morpho 标签的候选\n")
        L.append("`morpho_lowlight*.xml` 那 6 个标签是厂商自己的命名，和 HDR+ 的内部参数没有官方对应。")
        L.append("下表只给「值得拿去 A/B」的线索：\n")
        L.append("| morpho 标签 | GCam 侧命中 | 依据 |")
        L.append("|---|---|---|")
        for tag in MORPHO_MAP:
            if not hits[tag]:
                L.append("| `%s` | — | 无命中 |" % tag)
                continue
            shown = ", ".join("`%s`" % p for p, _k in hits[tag][:6])
            if len(hits[tag]) > 6:
                shown += " 等 %d 条" % len(hits[tag])
            L.append("| `%s` | %s | 关键字 %r |" % (tag, shown, hits[tag][0][1]))
        L.append("")

        L.append("## 接缝结论（为什么搬不进小米相机链）\n")
        L.append("1. **算法本体在 `.so` 里，闭源且已 strip。** 能读的是 `.dynsym` 导出名与字符串常量，")
        L.append("   拿不到源码，也拿不到能编译回同版本 HAL 的 ABI 契约。")
        L.append("2. **HDR+ 吃的是 RAW/YUV 帧序列，不是成品 JPEG。** 小米相机链里那个位置由")
        L.append("   ArcSoft（`libarcsoft_supernight.so` / `com.arcsoft.node.capturefusion.so`）占着，")
        L.append("   两者是并列的整条管线，不是可插拔的滤镜。想换等于同时改 App 与 HAL。")
        L.append("3. **GCam 自己那条链上是另一套 App。** 它经标准 Camera2 把数据接走，小米的 tuning")
        L.append("   一概不参与；反过来本模块的属性/XML 也影响不到它。两者不叠加、不冲突。")
        L.append("4. **唯一真实的交集是 config。** 移植版 GCam 靠外部 config 决定 ISO/曝光/降噪策略，")
        L.append("   那份 config 是纯文本，可以读、可以改、可以备份回滚 —— 这是本工具 `configs/` 的意义。\n")

        L.append("## 下一步（按代价从低到高）\n")
        L.append("1. 用 `configs/` 里抠出的配置做基线，GCam 侧手动改一组再实拍对比。")
        L.append("2. 用 `candidates.list` 的线索去 `morpho_lowlight*.xml` 抬标签，跑 `xcam-iso` 前后对比。")
        L.append("3. 若要真改 .so：Ghidra headless 反编译 → 找 `hdrplus_*` 导出 → 二进制 patch；")
        L.append("   或拿与 CamX 版本精确匹配的 CAF `chi-cdk` 重编译 —— 版本不匹配相机直接起不来。\n")

        L.append("## Google 公开了什么\n")
        L.append("源码：没有。论文：有，且写清了算法结构 ——")
        L.append("Burst photography for HDR and low-light imaging on mobile cameras（SIGGRAPH 2016）、")
        L.append("Handheld Mobile Photography in Very Low Light（Night Sight，2019）、")
        L.append("HDR+ with Bracketing（2021）。论文给结构不给参数表，参数只能从二进制里读。")
        return "\n".join(L)


def _human(n):
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024 or unit == "GB":
            return "%d%s" % (n, unit) if unit == "B" else "%.1f%s" % (n, unit)
        n /= 1024.0
    return str(n)


# ---------------------------------------------------------------- selftest

def _build_fake_elf64(symbols, arch_machine=183):
    """造一个只含 .dynstr + .dynsym 的 ELF64 LE，用来验证符号表解析。"""
    strtab = b"\0"
    offs = []
    for s in symbols:
        offs.append(len(strtab))
        strtab += s.encode() + b"\0"
    syms = b"\0" * 24
    for o in offs:
        syms += struct.pack("<IBBHQQ", o, 0x12, 0, 0, 0, 0)

    dynstr_off = 64
    dynsym_off = (dynstr_off + len(strtab) + 7) & ~7
    sh_off = (dynsym_off + len(syms) + 7) & ~7
    nsec = 3
    buf = bytearray(sh_off + nsec * 64)
    buf[0:4] = b"\x7fELF"
    buf[4] = 2
    buf[5] = 1
    buf[6] = 1
    struct.pack_into("<HHIQQQIHHHHHH", buf, 0x10,
                     3, arch_machine, 1, 0, 0, sh_off, 0,
                     64, 0, 0, 64, nsec, 0)
    buf[dynstr_off: dynstr_off + len(strtab)] = strtab
    buf[dynsym_off: dynsym_off + len(syms)] = syms

    def sec(i, name, typ, off, size, link=0, ent=0, align=1):
        struct.pack_into("<IIQQQQIIQQ", buf, sh_off + i * 64,
                         0, typ, 0, 0, off, size, link, 0, align, ent)

    sec(1, 0, SHT_STRTAB, dynstr_off, len(strtab))
    sec(2, 0, SHT_DYNSYM, dynsym_off, len(syms), link=1, ent=24, align=8)
    return bytes(buf)


def _build_axml(strings):
    """造一个只含字符串池的 AXML 块。"""
    data = b""
    offsets = []
    for s in strings:
        offsets.append(len(data))
        raw = s.encode("utf-8")
        n16 = len(s)  # 近似：ASCII 情况下 utf16 长度等于字符数
        head = bytes([n16]) if n16 < 0x80 else bytes([(n16 >> 8) | 0x80, n16 & 0xFF])
        head += bytes([len(raw)]) if len(raw) < 0x80 else bytes([(len(raw) >> 8) | 0x80, len(raw) & 0xFF])
        data += head + raw + b"\0"
    header_size = 28
    strings_start = header_size + 4 * len(strings)
    size = strings_start + len(data)
    out = bytearray()
    out += struct.pack("<HHI", 0x0001, header_size, size)
    out += struct.pack("<IIIII", len(strings), 0, 1 << 8, strings_start, 0)
    for o in offsets:
        out += struct.pack("<I", o)
    out += data
    return bytes(out)


def selftest():
    import tempfile

    ok = True
    elf = _build_fake_elf64(["hdrplus_merge_frames", "denoise_luma_strength", "Java_x_y"])
    arch, names = elf_dynsym(elf)
    print("ELF arch =", arch, " symbols =", names)
    if arch != "aarch64" or "hdrplus_merge_frames" not in names or "denoise_luma_strength" not in names:
        print("FAIL: 动态符号表解析不对")
        ok = False

    ax = _build_axml(["com.google.android.apps.cameralite", "com.example.other", "hello"])
    pkg = guess_package(ax)
    print("AXML 包名 =", pkg)
    if pkg != "com.google.android.apps.cameralite":
        print("FAIL: 包名推测不对")
        ok = False

    with tempfile.TemporaryDirectory() as td:
        td = Path(td)
        apk = td / "fake.apk"
        with zipfile.ZipFile(apk, "w") as zf:
            zf.writestr("AndroidManifest.xml", ax)
            zf.writestr("lib/arm64-v8a/libgcam.so", elf)
            zf.writestr("assets/hdrplus/config.xml",
                        '<cfg><Parameter name="merge_frames" value="3"/>'
                        '<Parameter name="denoise_luma" value="2"/></cfg>')
        out = td / "out"
        c = Collector(out, 6)
        c.from_zip(apk)
        hits = c.write()
        rep = (out / "REPORT.md").read_text(encoding="utf-8")
        for need in ("com.google.android.apps.cameralite", "libgcam.so", "接缝结论"):
            if need not in rep:
                print("FAIL: 报告缺少 %r" % need)
                ok = False
        if not hits["mergenumber"] or not hits["y_nr_level"]:
            print("FAIL: 映射没有命中 merge/denoise")
            ok = False
        if not (out / "candidates.list").exists():
            print("FAIL: candidates.list 没生成")
            ok = False
        print("产物：", sorted(p.name for p in out.rglob("*")))
    print("selftest:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


# ---------------------------------------------------------------- main

def main(argv):
    ap = argparse.ArgumentParser(
        description="GCam 静态逆向：符号表 / 字符串 / 配置提取，并映射回 morpho 标签。",
    )
    ap.add_argument("target", nargs="?", help="APK 文件，或已经解包的目录")
    ap.add_argument("--out", default=None, help="输出目录（默认 local/gcam-re/<包名或目录名>）")
    ap.add_argument("--min-len", type=int, default=6, help="字符串最短长度，默认 6")
    ap.add_argument("--selftest", action="store_true", help="跑内置自检，不读外部文件")
    a = ap.parse_args(argv)

    if a.selftest:
        return selftest()
    if not a.target:
        ap.print_help()
        return 2

    src = Path(a.target)
    if not src.exists():
        print("找不到：%s" % src, file=sys.stderr)
        return 2

    out = Path(a.out) if a.out else Path("local/gcam-re") / (
        src.stem if src.is_file() else src.name
    )
    c = Collector(out, max(4, a.min_len))
    if src.is_file():
        c.from_zip(src)
    else:
        c.from_dir(src)

    if not c.libs and not c.configs:
        print("没抽到东西：样本里既没有 lib/*.so 也没有可识别的配置。", file=sys.stderr)
        print("确认一下是不是 APK（不是 split / 不是纯 dex 的壳）。", file=sys.stderr)
        return 1

    hits = c.write()
    n_hit = sum(len(v) for v in hits.values())
    print("包名      : %s" % (c.package or "未识别"))
    print("原生库    : %d 个（%d 条动态符号）" % (len(c.libs), len(c.symbols)))
    print("配置      : %d 份" % len(c.configs))
    print("映射命中  : %d 条" % n_hit)
    print("输出      : %s" % out)
    print("先读      : %s" % (out / "REPORT.md"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))