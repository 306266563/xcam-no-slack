/*
 * xcam-lut —— 随包 Leica 64³ LUT 的离线成片后处理（v1.8.0）
 *
 * 这是独立命令行工具，不改相机、不接 HAL、不覆盖输入。布局由数据探测得出：
 *   byte_offset = (((B * 64) + G) * 64 + R) * 3；表项三个字节为 R' G' B'。
 * 插值用整数三线性（权重分母 255），最后四舍五入；不依赖浮点，结果可复现。
 *
 * 第三方：vendor/stb_image.h v2.30、stb_image_write.h v1.16（固定提交，见 LICENSE.stb.txt）。
 */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#define _FILE_OFFSET_BITS 64
#endif

#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <direct.h>
#include <io.h>
#include <process.h>
#else
#include <dirent.h>
#include <unistd.h>
#endif

#define STB_IMAGE_IMPLEMENTATION
#define STBI_NO_STDIO
#define STBI_ONLY_JPEG
#define STBI_NO_HDR
#define STBI_NO_LINEAR
#include "vendor/stb_image.h"

#define STB_IMAGE_WRITE_IMPLEMENTATION
#define STBI_WRITE_NO_STDIO
#include "vendor/stb_image_write.h"

#define XCAM_LUT_VERSION "1.0.0"
#define XCAM_LUT_SIDE 64
#define XCAM_LUT_BYTES ((size_t)XCAM_LUT_SIDE * XCAM_LUT_SIDE * XCAM_LUT_SIDE * 3)
#define XCAM_LUT_MAX_PIXELS UINT64_C(67108864)
#define XCAM_LUT_MAX_INPUT_BYTES ((size_t)512 * 1024 * 1024)
#define XCAM_LUT_DEFAULT_QUALITY 95

typedef struct {
    const unsigned char *data;
    size_t len;
} Slice;

typedef struct {
    Slice *items;
    size_t count;
    size_t cap;
} SliceList;

typedef struct {
    char **items;
    size_t count;
    size_t cap;
} NameList;

typedef struct {
    unsigned char *data;
    size_t len;
    size_t cap;
    int failed;
} MemBuf;

typedef struct {
    unsigned char lo[256];
    unsigned char hi[256];
    unsigned char whi[256];
} LutWeights;

#ifdef _WIN32
typedef struct _stat64 XStat;
#define xstat _stat64
#define xgetpid() ((int)_getpid())
#else
typedef struct stat XStat;
#define xstat stat
#define xgetpid() ((int)getpid())
#endif

static void errmsg(const char *fmt, ...)
{
    va_list ap;
    fputs("xcam-lut: ", stderr);
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
}

static void *xmalloc(size_t n)
{
    void *p = malloc(n ? n : 1);
    if (!p) {
        errmsg("内存不足（申请 %lu 字节）", (unsigned long)n);
        exit(3);
    }
    return p;
}

static void *xrealloc(void *p, size_t n)
{
    void *q = realloc(p, n ? n : 1);
    if (!q) {
        errmsg("内存不足（申请 %lu 字节）", (unsigned long)n);
        exit(3);
    }
    return q;
}

static char *xstrdup(const char *s)
{
    size_t n = strlen(s) + 1;
    char *p = (char *)xmalloc(n);
    memcpy(p, s, n);
    return p;
}

static char *xasprintf(const char *fmt, ...)
{
    va_list ap;
    va_list ap2;
    int n;
    char *p;

    va_start(ap, fmt);
    va_copy(ap2, ap);
    n = vsnprintf(NULL, 0, fmt, ap);
    va_end(ap);
    if (n < 0) {
        va_end(ap2);
        errmsg("路径格式化失败");
        exit(3);
    }
    p = (char *)xmalloc((size_t)n + 1);
    vsnprintf(p, (size_t)n + 1, fmt, ap2);
    va_end(ap2);
    return p;
}

static char *join_path(const char *a, const char *b)
{
    size_t la = strlen(a);
    size_t lb = strlen(b);
    char *p;
    int slash = la > 0 && a[la - 1] != '/' && a[la - 1] != '\\';

    p = (char *)xmalloc(la + (size_t)slash + lb + 1);
    memcpy(p, a, la);
    if (slash)
        p[la++] = '/';
    memcpy(p + la, b, lb + 1);
    return p;
}

static int ends_with_ci(const char *s, const char *suffix)
{
    size_t n = strlen(s);
    size_t m = strlen(suffix);
    size_t i;
    if (n < m)
        return 0;
    for (i = 0; i < m; i++) {
        unsigned char a = (unsigned char)s[n - m + i];
        unsigned char b = (unsigned char)suffix[i];
        if (tolower(a) != tolower(b))
            return 0;
    }
    return 1;
}

static int is_jpeg_name(const char *name)
{
    return ends_with_ci(name, ".jpg") || ends_with_ci(name, ".jpeg");
}

static const char *base_name(const char *path)
{
    const char *a = strrchr(path, '/');
    const char *b = strrchr(path, '\\');
    const char *p = a > b ? a : b;
    return p ? p + 1 : path;
}

/* 模块输出与批处理跳过都保留 _m9/_m3/_wm 后缀；这是保留后缀，避免反复处理生成物。 */
static int is_generated_jpeg(const char *name)
{
    const char *dot = strrchr(name, '.');
    size_t stem_len;
    const char *suffix;
    if (!is_jpeg_name(name) || !dot || dot == name)
        return 0;
    stem_len = (size_t)(dot - name);
    if (stem_len >= 3) {
        suffix = name + stem_len - 3;
        if (suffix[0] == '_') {
            if (tolower((unsigned char)suffix[1]) == 'm' &&
                (suffix[2] == '9' || suffix[2] == '3'))
                return 1;
            if (tolower((unsigned char)suffix[1]) == 'w' &&
                tolower((unsigned char)suffix[2]) == 'm')
                return 1;
        }
    }
    if (stem_len >= 6) {
        suffix = name + stem_len - 6;
        if (suffix[0] == '_' && tolower((unsigned char)suffix[1]) == 'm' &&
            (suffix[2] == '9' || suffix[2] == '3') && suffix[3] == '_' &&
            tolower((unsigned char)suffix[4]) == 'w' && tolower((unsigned char)suffix[5]) == 'm')
            return 1;
    }
    return 0;
}

static char *derive_output_name(const char *name, const char *style, int watermark)
{
    const char *dot = strrchr(name, '.');
    size_t stem_len = dot && dot != name ? (size_t)(dot - name) : strlen(name);
    size_t slen = style ? strlen(style) : 0;
    size_t pos = stem_len;
    char *out = (char *)xmalloc(stem_len + slen + 10);
    memcpy(out, name, stem_len);
    if (slen > 0) {
        out[pos++] = '_';
        memcpy(out + pos, style, slen);
        pos += slen;
    }
    if (watermark) {
        memcpy(out + pos, "_wm", 3);
        pos += 3;
    }
    memcpy(out + pos, ".jpg", 5);
    return out;
}

static int path_is_dir(const char *path)
{
    XStat st;
    return xstat(path, &st) == 0 && S_ISDIR(st.st_mode);
}

static int path_is_regular(const char *path)
{
    XStat st;
    return xstat(path, &st) == 0 && S_ISREG(st.st_mode);
}

#ifdef _WIN32
/* 打开到真实对象（默认跟随符号链接），返回卷序列号与文件索引。
 * 仅比较 GetFullPathName 会漏掉硬链接和符号链接，而覆盖它们同样会毁掉原图。 */
static int win_file_identity(const char *path, DWORD *volume, ULONGLONG *index)
{
    HANDLE h = CreateFileA(path, 0,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    BY_HANDLE_FILE_INFORMATION info;
    int ok = 0;
    if (h == INVALID_HANDLE_VALUE)
        return 0;
    if (GetFileInformationByHandle(h, &info)) {
        *volume = info.dwVolumeSerialNumber;
        *index = ((ULONGLONG)info.nFileIndexHigh << 32) | info.nFileIndexLow;
        ok = 1;
    }
    CloseHandle(h);
    return ok;
}
#endif

static int same_file(const char *a, const char *b)
{
#ifdef _WIN32
    char fa[4096];
    char fb[4096];
    DWORD na = GetFullPathNameA(a, (DWORD)sizeof(fa), fa, NULL);
    DWORD nb = GetFullPathNameA(b, (DWORD)sizeof(fb), fb, NULL);
    if (na > 0 && na < sizeof(fa) && nb > 0 && nb < sizeof(fb) && _stricmp(fa, fb) == 0)
        return 1;
    {
        DWORD va, vb;
        ULONGLONG ia, ib;
        if (win_file_identity(a, &va, &ia) && win_file_identity(b, &vb, &ib))
            return va == vb && ia == ib;
    }
    return 0;
#else
    {
        XStat sa;
        XStat sb;
        if (xstat(a, &sa) != 0 || xstat(b, &sb) != 0)
            return 0;
        return sa.st_dev == sb.st_dev && sa.st_ino == sb.st_ino;
    }
#endif
}

static unsigned char *read_file(const char *path, size_t *out_len, size_t limit,
                                const char *what, char **error)
{
    FILE *f;
    long esz;
    size_t n;
    unsigned char *buf;

    f = fopen(path, "rb");
    if (!f) {
        *error = xasprintf("无法打开%s %s: %s", what, path, strerror(errno));
        return NULL;
    }
    if (fseek(f, 0, SEEK_END) != 0 || (esz = ftell(f)) < 0 || fseek(f, 0, SEEK_SET) != 0) {
        *error = xasprintf("无法读取%s %s 的大小", what, path);
        fclose(f);
        return NULL;
    }
    n = (size_t)esz;
    if ((uint64_t)n > (uint64_t)limit) {
        *error = xasprintf("%s过大: %lu 字节（上限 %lu）", what, (unsigned long)n,
                           (unsigned long)limit);
        fclose(f);
        return NULL;
    }
    buf = (unsigned char *)xmalloc(n ? n : 1);
    if (n > 0 && fread(buf, 1, n, f) != n) {
        *error = xasprintf("读取%s失败: %s", what, path);
        free(buf);
        fclose(f);
        return NULL;
    }
    fclose(f);
    *out_len = n;
    return buf;
}

static void list_push(SliceList *list, Slice s)
{
    if (list->count == list->cap) {
        size_t nc = list->cap ? list->cap * 2 : 8;
        list->items = (Slice *)xrealloc(list->items, nc * sizeof(*list->items));
        list->cap = nc;
    }
    list->items[list->count++] = s;
}

static void names_push(NameList *list, const char *name)
{
    if (list->count == list->cap) {
        size_t nc = list->cap ? list->cap * 2 : 16;
        list->items = (char **)xrealloc(list->items, nc * sizeof(*list->items));
        list->cap = nc;
    }
    list->items[list->count++] = xstrdup(name);
}

static void names_free(NameList *list)
{
    size_t i;
    for (i = 0; i < list->count; i++)
        free(list->items[i]);
    free(list->items);
    memset(list, 0, sizeof(*list));
}

static int starts_with(const unsigned char *p, size_t n, const char *prefix, size_t plen)
{
    return n >= plen && memcmp(p, prefix, plen) == 0;
}

#include "wm_render.h"

/*
 * 只扫描 SOS 之前的结构化段。保留：源 JFIF APP0、EXIF/XMP APP1、ICC_PROFILE APP2。
 * 返回 -1 表示 JPEG 标记结构损坏（调用方在解码前就报错）。
 */
static int collect_metadata(const unsigned char *src, size_t size, SliceList *list)
{
    static const char icc_prefix[] = "ICC_PROFILE";
    static const char xmp_prefix[] = "http://ns.adobe.com/xap/1.0/";
    size_t pos = 2;

    if (size < 4 || src[0] != 0xFF || src[1] != 0xD8 || src[2] != 0xFF)
        return -1;
    while (pos < size) {
        size_t start = pos;
        unsigned marker;
        unsigned len;
        const unsigned char *payload;
        size_t plen;
        int keep = 0;

        if (src[pos] != 0xFF)
            return -1;
        while (pos < size && src[pos] == 0xFF)
            pos++;
        if (pos >= size)
            return -1;
        marker = src[pos++];
        if (marker == 0xDA || marker == 0xD9)
            break;
        if (marker == 0x01 || marker == 0x00 || (marker >= 0xD0 && marker <= 0xD7))
            continue;
        if (pos + 2 > size)
            return -1;
        len = ((unsigned)src[pos] << 8) | src[pos + 1];
        if (len < 2 || pos + len > size)
            return -1;
        payload = src + pos + 2;
        plen = (size_t)len - 2;
        if (marker == 0xE0 && starts_with(payload, plen, "JFIF\0", 5))
            keep = 1;
        else if (marker == 0xE1 &&
                 (starts_with(payload, plen, "Exif\0\0", 6) ||
                  starts_with(payload, plen, xmp_prefix, sizeof(xmp_prefix) - 1)))
            keep = 1;
        else if (marker == 0xE2 &&
                 starts_with(payload, plen, icc_prefix, sizeof(icc_prefix)))
            keep = 1;
        if (keep) {
            Slice s;
            s.data = src + start;
            s.len = pos + len - start;
            list_push(list, s);
        }
        pos += len;
    }
    return 0;
}

static void weight_init(LutWeights *w)
{
    unsigned v;
    for (v = 0; v <= 255; v++) {
        unsigned scaled = v * (XCAM_LUT_SIDE - 1);
        unsigned lo = scaled / 255;
        w->lo[v] = (unsigned char)lo;
        w->hi[v] = (unsigned char)(lo + 1 < XCAM_LUT_SIDE ? lo + 1 : lo);
        w->whi[v] = (unsigned char)(scaled % 255);
    }
}

/* 整数三线性：先沿 R（最快轴）、再 G、最后 B；每一步权重都在 0..255。 */
static void apply_lut(unsigned char *pixels, size_t count, const unsigned char *lut)
{
    LutWeights w;
    size_t i;

    weight_init(&w);
    for (i = 0; i < count; i++) {
        unsigned char *px = pixels + i * 3;
        unsigned rv = px[0], gv = px[1], bv = px[2];
        unsigned r0 = w.lo[rv], r1 = w.hi[rv], wr1 = w.whi[rv], wr0 = 255 - wr1;
        unsigned g0 = w.lo[gv], g1 = w.hi[gv], wg1 = w.whi[gv], wg0 = 255 - wg1;
        unsigned b0 = w.lo[bv], b1 = w.hi[bv], wb1 = w.whi[bv], wb0 = 255 - wb1;
        size_t base0 = (((size_t)b0 * 64 + g0) * 64 + r0) * 3;
        size_t baseR = ((size_t)(r1 - r0)) * 3;
        size_t baseG = ((size_t)(g1 - g0) * 64) * 3;
        size_t baseB = ((size_t)(b1 - b0) * 64 * 64) * 3;
        uint32_t vr[2][2][3];
        uint32_t vg[2][3];
        unsigned g, b, c;

        for (g = 0; g < 2; g++) {
            for (b = 0; b < 2; b++) {
                size_t o = base0 + (size_t)g * baseG + (size_t)b * baseB;
                for (c = 0; c < 3; c++) {
                    vr[g][b][c] = (uint32_t)lut[o + c] * wr0 +
                                  (uint32_t)lut[o + baseR + c] * wr1;
                }
            }
        }
        for (b = 0; b < 2; b++) {
            for (c = 0; c < 3; c++) {
                vg[b][c] = vr[0][b][c] * wg0 + vr[1][b][c] * wg1;
            }
        }
        for (c = 0; c < 3; c++) {
            uint64_t num = (uint64_t)vg[0][c] * wb0 + (uint64_t)vg[1][c] * wb1;
            uint64_t den = UINT64_C(255) * 255 * 255;
            px[c] = (unsigned char)((num + den / 2) / den);
        }
    }
}

static void write_jpg_callback(void *context, void *data, int size)
{
    MemBuf *mb = (MemBuf *)context;
    size_t add;
    size_t need;
    size_t nc;

    if (mb->failed || size <= 0 || !data)
        return;
    add = (size_t)size;
    if (add > SIZE_MAX - mb->len) {
        mb->failed = 1;
        return;
    }
    need = mb->len + add;
    if (need > mb->cap) {
        nc = mb->cap ? mb->cap : 65536;
        while (nc < need) {
            if (nc > SIZE_MAX / 2) {
                nc = need;
                break;
            }
            nc *= 2;
        }
        mb->data = (unsigned char *)xrealloc(mb->data, nc);
        mb->cap = nc;
    }
    memcpy(mb->data + mb->len, data, add);
    mb->len += add;
}

static unsigned char *replace_metadata(const unsigned char *encoded, size_t encoded_len,
                                       const SliceList *meta, size_t *out_len)
{
    size_t pos = 2;
    size_t meta_bytes = 0;
    size_t total;
    size_t i;
    unsigned char *out;

    if (encoded_len < 4 || encoded[0] != 0xFF || encoded[1] != 0xD8)
        return NULL;
    /* 去掉 stb 新写的 APP0..APP15，源文件应有的标记已在 meta 里。 */
    while (pos + 4 <= encoded_len && encoded[pos] == 0xFF &&
           encoded[pos + 1] >= 0xE0 && encoded[pos + 1] <= 0xEF) {
        unsigned len = ((unsigned)encoded[pos + 2] << 8) | encoded[pos + 3];
        if (len < 2 || pos + 2 + len > encoded_len)
            return NULL;
        pos += 2 + len;
    }
    if (pos >= encoded_len)
        return NULL;
    for (i = 0; i < meta->count; i++)
        meta_bytes += meta->items[i].len;
    total = 2 + meta_bytes + (encoded_len - pos);
    out = (unsigned char *)xmalloc(total);
    out[0] = 0xFF;
    out[1] = 0xD8;
    total = 2;
    for (i = 0; i < meta->count; i++) {
        memcpy(out + total, meta->items[i].data, meta->items[i].len);
        total += meta->items[i].len;
    }
    memcpy(out + total, encoded + pos, encoded_len - pos);
    total += encoded_len - pos;
    *out_len = total;
    return out;
}

static int write_atomic(const char *out_path, const unsigned char *data, size_t len)
{
    char *tmp = xasprintf("%s.xcam-lut-%d.tmp", out_path, xgetpid());
    FILE *f = fopen(tmp, "wb");
    int ok = 1;

    if (!f) {
        errmsg("无法创建临时输出 %s: %s", tmp, strerror(errno));
        free(tmp);
        return -1;
    }
    if (len && fwrite(data, 1, len, f) != len)
        ok = 0;
    if (ok && fflush(f) != 0)
        ok = 0;
    if (fclose(f) != 0)
        ok = 0;
    if (!ok) {
        errmsg("写入输出失败: %s", tmp);
        remove(tmp);
        free(tmp);
        return -1;
    }
#ifdef _WIN32
    if (!MoveFileExA(tmp, out_path, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
        errmsg("替换输出失败: %s（系统错误 %lu）", out_path, (unsigned long)GetLastError());
        remove(tmp);
        free(tmp);
        return -1;
    }
#else
    if (rename(tmp, out_path) != 0) {
        errmsg("替换输出失败: %s: %s", out_path, strerror(errno));
        remove(tmp);
        free(tmp);
        return -1;
    }
#endif
    free(tmp);
    return 0;
}

/*
 * 处理一张：返回 0 成功，-1 失败。失败原因已经打印。
 * 不修改输入缓冲；先完成编码，再原子替换输出。
 */
static int process_one(const unsigned char *lut, const char *style, const char *in_path,
                       const char *out_path, int quality, const WmOptions *wm)
{
    unsigned char *src = NULL;
    unsigned char *pixels = NULL;
    unsigned char *encoded = NULL;
    unsigned char *final_data = NULL;
    unsigned char *patched_meta = NULL;
    size_t src_len = 0, final_len = 0;
    int w = 0, h = 0, ch = 0;
    uint64_t pixels_count;
    SliceList meta;
    MemBuf mb;
    char *error = NULL;
    int rc = -1;

    memset(&meta, 0, sizeof(meta));
    memset(&mb, 0, sizeof(mb));

    if (same_file(in_path, out_path)) {
        errmsg("拒绝覆盖原图（输入与输出是同一文件）: %s", in_path);
        return -1;
    }
    if (path_is_dir(out_path)) {
        errmsg("输出是目录，需要文件路径: %s", out_path);
        return -1;
    }
    src = read_file(in_path, &src_len, XCAM_LUT_MAX_INPUT_BYTES, "输入图片", &error);
    if (!src) {
        errmsg("%s", error);
        free(error);
        return -1;
    }
    if (src_len > INT_MAX || collect_metadata(src, src_len, &meta) != 0) {
        errmsg("输入不是有效的 JPEG 结构: %s", in_path);
        goto done;
    }
    if (!stbi_info_from_memory(src, (int)src_len, &w, &h, &ch) || w <= 0 || h <= 0) {
        errmsg("无法识别 JPEG（仅支持 8 位 JPEG）: %s（%s）", in_path, stbi_failure_reason());
        goto done;
    }
    pixels_count = (uint64_t)w * (uint64_t)h;
    if (pixels_count > XCAM_LUT_MAX_PIXELS) {
        errmsg("图片像素超限: %d×%d=%llu，上限 %llu（64 MiP）：%s", w, h,
               (unsigned long long)pixels_count, (unsigned long long)XCAM_LUT_MAX_PIXELS,
               in_path);
        goto done;
    }
    pixels = stbi_load_from_memory(src, (int)src_len, &w, &h, &ch, 3);
    if (!pixels) {
        errmsg("JPEG 解码失败: %s（%s）", in_path, stbi_failure_reason());
        goto done;
    }
    if (lut)
        apply_lut(pixels, (size_t)pixels_count, lut);
    if (wm && wm->enabled) {
        WmExif exif;
        const unsigned char *tiff = NULL;
        size_t tiff_len = 0;
        memset(&exif, 0, sizeof(exif));
        exif.orientation = 1;
        if (wm_meta_exif(&meta, &tiff, &tiff_len))
            wm_exif_parse(tiff, tiff_len, &exif);
        if (exif.orientation >= 2 && exif.orientation <= 8) {
            int nw = 0, nh = 0;
            unsigned char *rot = wm_orient_pixels(pixels, w, h, exif.orientation, &nw, &nh);
            if (rot) {
                stbi_image_free(pixels);
                pixels = rot;
                w = nw;
                h = nh;
            }
        }
        wm_draw(pixels, w, h, wm, &exif);
    }
    if (!stbi_write_jpg_to_func(write_jpg_callback, &mb, w, h, 3, pixels, quality) || mb.failed) {
        errmsg("JPEG 编码失败（内存不足或输出过大）: %s", in_path);
        goto done;
    }
    encoded = mb.data;
    mb.data = NULL;
    if (wm && wm->enabled) {
        size_t mi;
        for (mi = 0; mi < meta.count; mi++) {
            size_t nlen = 0;
            unsigned char *np = wm_exif_orientation_one(&meta.items[mi], &nlen);
            if (np) {
                patched_meta = np;
                meta.items[mi].data = np;
                meta.items[mi].len = nlen;
                break;
            }
        }
    }
    final_data = replace_metadata(encoded, mb.len, &meta, &final_len);
    if (!final_data) {
        errmsg("组装输出 JPEG 元数据失败: %s", in_path);
        goto done;
    }
    if (write_atomic(out_path, final_data, final_len) != 0)
        goto done;
    {
        char label[96];
        int ll = 0;
        if (style)
            ll = snprintf(label, sizeof(label), "%s", style[1] == '9' ? "M9" : "M3");
        if (wm && wm->enabled)
            snprintf(label + ll, sizeof(label) - (size_t)ll, "%s%s", ll ? " + " : "", "水印");
        printf("已处理: %s -> %s（%s，%dx%d，质量 %d）\n", in_path, out_path, label, w, h, quality);
    }
    rc = 0;

done:
    free(error);
    free(meta.items);
    free(patched_meta);
    free(src);
    stbi_image_free(pixels);
    free(encoded);
    free(mb.data);
    free(final_data);
    return rc;
}

static int list_directory(const char *dir, NameList *out)
{
#ifdef _WIN32
    char *pattern = join_path(dir, "*");
    WIN32_FIND_DATAA fd;
    HANDLE h = FindFirstFileA(pattern, &fd);
    free(pattern);
    if (h == INVALID_HANDLE_VALUE)
        return -1;
    do {
        if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY))
            names_push(out, fd.cFileName);
    } while (FindNextFileA(h, &fd));
    FindClose(h);
    return 0;
#else
    DIR *d = opendir(dir);
    struct dirent *de;
    if (!d)
        return -1;
    while ((de = readdir(d)) != NULL) {
        if (strcmp(de->d_name, ".") == 0 || strcmp(de->d_name, "..") == 0)
            continue;
        names_push(out, de->d_name);
    }
    closedir(d);
    return 0;
#endif
}

static int process_batch(const unsigned char *lut, const char *style, const char *in_dir,
                         const char *out_dir, int quality, int out_explicit, const WmOptions *wm)
{
    NameList names;
    size_t i;
    int ok = 0, failed = 0, skipped = 0;

    memset(&names, 0, sizeof(names));
    if (out_explicit && !path_is_dir(out_dir)) {
#ifdef _WIN32
        if (_mkdir(out_dir) != 0 && !path_is_dir(out_dir)) {
#else
        if (mkdir(out_dir, 0755) != 0 && !path_is_dir(out_dir)) {
#endif
            errmsg("无法创建输出目录 %s: %s", out_dir, strerror(errno));
            return -1;
        }
    }
    if (!path_is_dir(out_dir)) {
        errmsg("输出路径不是目录: %s", out_dir);
        return -1;
    }
    if (list_directory(in_dir, &names) != 0) {
        errmsg("无法列出输入目录 %s: %s", in_dir, strerror(errno));
        return -1;
    }
    for (i = 0; i < names.count; i++) {
        const char *name = names.items[i];
        char *in_path;
        char *out_name;
        char *out_path;
        if (!is_jpeg_name(name)) {
            skipped++;
            continue;
        }
        if (is_generated_jpeg(name)) {
            printf("跳过派生图: %s\n", name);
            skipped++;
            continue;
        }
        in_path = join_path(in_dir, name);
        if (!path_is_regular(in_path)) {
            free(in_path);
            skipped++;
            continue;
        }
        out_name = derive_output_name(name, style, wm && wm->enabled);
        out_path = join_path(out_dir, out_name);
        if (process_one(lut, style, in_path, out_path, quality, wm) == 0)
            ok++;
        else
            failed++;
        free(out_path);
        free(out_name);
        free(in_path);
    }
    printf("批处理完成: 成功 %d，失败 %d，跳过 %d（非 JPEG 或派生图）\n", ok, failed, skipped);
    names_free(&names);
    return failed == 0 ? 0 : -1;
}

static char *exe_dir_for_path(const char *argv0)
{
    char buf[4096];
    char *slash;
    size_t n;
#ifdef _WIN32
    DWORD got = GetModuleFileNameA(NULL, buf, (DWORD)sizeof(buf));
    n = (got > 0 && got < sizeof(buf)) ? (size_t)got : 0;
#else
    ssize_t got = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
    n = got > 0 ? (size_t)got : 0;
#endif
    if (n == 0 || n >= sizeof(buf)) {
        n = strlen(argv0);
        if (n >= sizeof(buf))
            n = sizeof(buf) - 1;
        memcpy(buf, argv0, n);
    }
    buf[n] = '\0';
    slash = strrchr(buf, '/');
#ifdef _WIN32
    {
        char *bs = strrchr(buf, '\\');
        if (!slash || (bs && bs > slash))
            slash = bs;
    }
#endif
    if (!slash)
        return xstrdup(".");
    if (slash == buf)
        slash[1] = '\0';
    else
        *slash = '\0';
    return xstrdup(buf);
}

static char *find_lut_path(const char *style, const char *argv0)
{
    const char *env = getenv("XCAM_LUT_DIR");
    char *file = xasprintf("leica_%s_64.bin", style);
    char *cand = NULL;
    char *exe_dir;
    char *base;
    size_t i;

    if (env && env[0]) {
        cand = join_path(env, file);
        free(file);
        return cand;
    }
    exe_dir = exe_dir_for_path(argv0);
    base = xasprintf("%s/../../assets/leica", exe_dir);
    cand = join_path(base, file);
    free(base);
    free(exe_dir);
    if (path_is_regular(cand)) {
        free(file);
        return cand;
    }
    free(cand);
    {
        const char *tries[2];
        tries[0] = "assets/leica";
        tries[1] = ".";
        for (i = 0; i < 2; i++) {
            char *d = join_path(tries[i], file);
            if (path_is_regular(d)) {
                free(file);
                return d;
            }
            free(d);
        }
    }
    /* 返回缺省候选，由 load_lut 打不开时给出可读错误。 */
    cand = xasprintf("assets/leica/%s", file);
    free(file);
    return cand;
}

static unsigned char *load_lut(const char *style, const char *argv0, char **used_path)
{
    char *path = find_lut_path(style, argv0);
    char *error = NULL;
    size_t n = 0;
    unsigned char *lut;

    if (!path_is_regular(path)) {
        errmsg("找不到内置 LUT: %s（可用 XCAM_LUT_DIR 指向 assets/leica）", path);
        free(path);
        return NULL;
    }
    lut = read_file(path, &n, XCAM_LUT_BYTES, "LUT", &error);
    if (!lut) {
        errmsg("%s", error);
        free(error);
        free(path);
        return NULL;
    }
    if (n != XCAM_LUT_BYTES) {
        errmsg("LUT 大小不符: %s 为 %lu 字节，应为 %lu 字节（64×64×64×3）", path,
               (unsigned long)n, (unsigned long)XCAM_LUT_BYTES);
        free(lut);
        free(path);
        return NULL;
    }
    *used_path = path;
    return lut;
}

static void usage(FILE *f)
{
    fputs(
        "xcam-lut " XCAM_LUT_VERSION " — 随包 Leica 64³ LUT 成片后处理（arm64）\n"
        "\n"
        "用法:\n"
        "  xcam-lut --style m9|m3 --in 输入.jpg [--watermark 水印选项] [--out 输出.jpg] [--quality 1..100]\n"
        "  xcam-lut --style m9|m3 --in 目录 [--watermark 水印选项] [--out 输出目录] [--quality 1..100]\n"
        "  xcam-lut --watermark --in 输入.jpg [水印选项] [--out 输出.jpg]\n"
        "  xcam-lut --help | --version\n"
        "\n"
        "说明:\n"
        "  --style   可选（带 --watermark 时）；m9 或 m3，使用随包 leica_<style>_64.bin。\n"
        "  --in      单张 JPEG 或目录。目录只处理顶层 .jpg/.jpeg，跳过 *_m9/*_m3/*_wm 派生图。\n"
        "  --out     单张省略则同目录另存 原名_<style>.jpg（带水印再加 _wm）；目录省略则写在原目录。\n"
        "            单张显式输出是文件路径；目录显式输出是输出目录（可创建一层）。\n"
        "  --quality 输出 JPEG 质量，默认 95；>90 时 stb 编码为 4:4:4。\n"
        "\n"
        "水印（v1.8.13，必须带 --watermark）:\n"
        "  --watermark             给成片叠加徕卡风格红标与参数栏（默认 classic 预设）。\n"
        "  --wm-preset classic|light|outline|minimal\n"
        "                          classic（默认，底部通栏白底黑字，红标居中）| light（底部通栏黑底白字）|\n"
        "                          outline（无底栏白字 1px 深色描边）| minimal（仅红标）。\n"
        "  --wm-pos br|bl|tr|tl    四角位置，默认 br。\n"
        "  --wm-scale 5..200       红标直径 ÷ 图像短边 × 1000，默认 60。\n"
        "  --wm-margin 0..200      边距 ÷ 图像短边 × 1000，默认 20。\n"
        "  --wm-fields 列表        model,params,date,gps 的逗号组合或 none，默认全显示；\n"
        "                          gps 行显示十进制度经纬度（EXIF GPS IFD，无数据则不画）。\n"
        "  --wm-* 不能离开 --watermark 单独出现。\n"
        "  带水印时按 EXIF Orientation 把像素旋转/镜像到正向，并把输出 EXIF Orientation 改写为 1。\n"
        "\n"
        "边界:\n"
        "  只处理 8 位 JPEG，最多 67,108,864 像素；不是 RAW/HEIF/PNG/视频转换器。\n"
        "  只保留 JFIF/EXIF/XMP/ICC 标记，不改 EXIF 缩略图；带水印时才旋转像素。有损重编码。\n"
        "  绝不覆盖输入文件。输出先写同目录临时文件，成功后原子替换；失败清理临时文件。\n"
        "  这是成片后处理，不是原厂相机 HAL 直出，也不保证与厂商插值逐像素一致。\n"
        "\n"
        "退出码: 0 全部成功；1 处理失败（批处理有失败项也返回 1）；2 用法错误；3 环境/LUT/OOM。\n",
        f);
}

static int parse_quality(const char *s, int *out)
{
    char *end = NULL;
    long v;
    errno = 0;
    v = strtol(s, &end, 10);
    if (errno != 0 || !s[0] || !end || *end != '\0' || v < 1 || v > 100)
        return -1;
    *out = (int)v;
    return 0;
}

static int parse_int_range(const char *s, int lo, int hi, int *out)
{
    char *end = NULL;
    long v;
    errno = 0;
    v = strtol(s, &end, 10);
    if (errno != 0 || !s[0] || !end || *end != '\0' || v < lo || v > hi)
        return -1;
    *out = (int)v;
    return 0;
}

int main(int argc, char **argv)
{
    const char *style = NULL;
    const char *in_path = NULL;
    const char *out_arg = NULL;
    int quality = XCAM_LUT_DEFAULT_QUALITY;
    int i;
    char *lut_path = NULL;
    unsigned char *lut = NULL;
    int rc = 0;
    WmOptions wm;
    int wm_opt_seen = 0;

    wm_options_defaults(&wm);
    for (i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (strcmp(a, "--help") == 0 || strcmp(a, "-h") == 0) {
            usage(stdout);
            return 0;
        }
        if (strcmp(a, "--version") == 0) {
            printf("xcam-lut %s\n", XCAM_LUT_VERSION);
            return 0;
        }
        if (strcmp(a, "--style") == 0) {
            if (++i >= argc) {
                errmsg("--style 缺少参数");
                return 2;
            }
            style = argv[i];
        } else if (strcmp(a, "--in") == 0) {
            if (++i >= argc) {
                errmsg("--in 缺少参数");
                return 2;
            }
            in_path = argv[i];
        } else if (strcmp(a, "--out") == 0) {
            if (++i >= argc) {
                errmsg("--out 缺少参数");
                return 2;
            }
            out_arg = argv[i];
        } else if (strcmp(a, "--quality") == 0) {
            if (++i >= argc || parse_quality(argv[i], &quality) != 0) {
                errmsg("--quality 必须是 1..100 的整数");
                return 2;
            }
        } else if (strcmp(a, "--watermark") == 0) {
            wm.enabled = 1;
        } else if (strcmp(a, "--wm-preset") == 0) {
            wm_opt_seen = 1;
            if (++i >= argc || wm_parse_preset(argv[i], &wm.preset) != 0) {
                errmsg("--wm-preset 必须是 classic|light|outline|minimal");
                return 2;
            }
        } else if (strcmp(a, "--wm-pos") == 0) {
            wm_opt_seen = 1;
            if (++i >= argc || wm_parse_pos(argv[i], &wm.pos) != 0) {
                errmsg("--wm-pos 必须是 br|bl|tr|tl");
                return 2;
            }
        } else if (strcmp(a, "--wm-scale") == 0) {
            wm_opt_seen = 1;
            if (++i >= argc || parse_int_range(argv[i], 5, 200, &wm.scale) != 0) {
                errmsg("--wm-scale 必须是 5..200 的整数");
                return 2;
            }
        } else if (strcmp(a, "--wm-margin") == 0) {
            wm_opt_seen = 1;
            if (++i >= argc || parse_int_range(argv[i], 0, 200, &wm.margin) != 0) {
                errmsg("--wm-margin 必须是 0..200 的整数");
                return 2;
            }
        } else if (strcmp(a, "--wm-fields") == 0) {
            wm_opt_seen = 1;
            if (++i >= argc || wm_parse_fields(argv[i], &wm.fields) != 0) {
                errmsg("--wm-fields 只能是 model,params,date,gps 的组合或 none");
                return 2;
            }
        } else {
            errmsg("未知参数: %s（用 --help 看用法）", a);
            return 2;
        }
    }
    if (wm_opt_seen && !wm.enabled) {
        errmsg("--wm-* 选项必须与 --watermark 一起使用");
        return 2;
    }
    if (style && strcmp(style, "m9") != 0 && strcmp(style, "m3") != 0) {
        errmsg("--style 必须是 m9 或 m3");
        return 2;
    }
    if (!style && !wm.enabled) {
        errmsg("--style 必须是 m9 或 m3");
        return 2;
    }
    if (!in_path || !in_path[0]) {
        errmsg("缺少 --in 输入路径");
        return 2;
    }
    if (style) {
        lut = load_lut(style, argv[0], &lut_path);
        if (!lut)
            return 3;
    }

    if (path_is_dir(in_path)) {
        const char *out_dir = out_arg ? out_arg : in_path;
        if (process_batch(lut, style, in_path, out_dir, quality, out_arg != NULL, &wm) != 0)
            rc = 1;
    } else if (path_is_regular(in_path)) {
        char *derived = NULL;
        const char *out_path;
        if (out_arg)
            out_path = out_arg;
        else {
            char *name = derive_output_name(base_name(in_path), style, wm.enabled);
            const char *slash = strrchr(in_path, '/');
            const char *bslash = strrchr(in_path, '\\');
            const char *sep = slash > bslash ? slash : bslash;
            if (sep) {
                size_t dl = (size_t)(sep - in_path + 1);
                derived = (char *)xmalloc(dl + strlen(name) + 1);
                memcpy(derived, in_path, dl);
                strcpy(derived + dl, name);
            } else {
                derived = xstrdup(name);
            }
            free(name);
            out_path = derived;
        }
        if (process_one(lut, style, in_path, out_path, quality, &wm) != 0)
            rc = 1;
        free(derived);
    } else {
        errmsg("输入不存在或不是普通文件/目录: %s", in_path);
        rc = 1;
    }
    free(lut_path);
    free(lut);
    return rc;
}
