/*
 * wm_render.h —— xcam-lut 徕卡风格水印核心（v1.8.13）
 *
 * 由 xcam_lut.c 在公共类型定义之后包含；全部是 static 函数：
 *   - EXIF（TIFF/IFD）解析：Model / FocalLength / FNumber / ExposureTime / ISO / DateTimeOriginal /
 *     Orientation，以及 GPS IFD（Latitude / Longitude 十进制度）
 *   - Orientation 1..8 的像素正向变换，以及输出 EXIF Orientation=1 的原地改写
 *   - 红标蒙版（wm_mask.h，256x256 8-bit）双线性缩放 + alpha 混合
 *   - 20px 灰度点阵字（wm_font.h，比例字宽）最近邻放大、底栏/描边、四角排版
 *
 * 边界：所有 TIFF 偏移/长度先做范围校验；坏 EXIF 不报错，按缺字段处理（只画红标）。
 */
#ifndef XCAM_WM_RENDER_H
#define XCAM_WM_RENDER_H

#include "wm_mask.h"
#include "wm_font.h"
#include "wm_font_bold.h"
#include "wm_font_light.h"

typedef enum {
    WM_PRESET_CLASSIC = 0,
    WM_PRESET_LIGHT,
    WM_PRESET_OUTLINE,
    WM_PRESET_MINIMAL
} WmPreset;

typedef enum {
    WM_POS_BR = 0,
    WM_POS_BL,
    WM_POS_TR,
    WM_POS_TL
} WmPos;

#define WM_FIELD_MODEL  1
#define WM_FIELD_PARAMS 2
#define WM_FIELD_DATE   4
#define WM_FIELD_GPS    8

typedef struct {
    int enabled;   /* 1 = 带 --watermark */
    WmPreset preset;
    WmPos pos;
    int scale;     /* 红标直径 ÷ 图像短边 × 1000，5..200，默认 60 */
    int margin;    /* 边距 ÷ 图像短边 × 1000，0..200，默认 20 */
    int fields;    /* WM_FIELD_* 位掩码，0 = 不画文字 */
} WmOptions;

typedef struct {
    int orientation;       /* 1..8，默认 1 */
    char model[128]; int has_model;
    char lens[128];  int has_lens;
    double focal;    int has_focal;
    double fnum;     int has_fnum;
    double exposure; int has_exposure;
    int iso;         int has_iso;
    char date[32];   int has_date;   /* 已格式化 YYYY.MM.DD HH:MM */
    /* GPS IFD：度分秒先存原始值，解析完再按半球符号化。ref 缺失或越界视为无 GPS。 */
    char lat_ref, lon_ref;
    double lat_d, lon_d;
    int lat_ok, lon_ok;
    int has_gps;
    double gps_lat, gps_lon; /* 十进制度，南纬/西经为负 */
} WmExif;

static void wm_options_defaults(WmOptions *o)
{
    memset(o, 0, sizeof(*o));
    o->enabled = 0;
    o->preset = WM_PRESET_CLASSIC;
    o->pos = WM_POS_BR;
    o->scale = 60;
    o->margin = 20;
    o->fields = WM_FIELD_MODEL | WM_FIELD_PARAMS | WM_FIELD_DATE | WM_FIELD_GPS;
}

static int wm_parse_preset(const char *s, WmPreset *out)
{
    if (strcmp(s, "classic") == 0) *out = WM_PRESET_CLASSIC;
    else if (strcmp(s, "light") == 0) *out = WM_PRESET_LIGHT;
    else if (strcmp(s, "outline") == 0) *out = WM_PRESET_OUTLINE;
    else if (strcmp(s, "minimal") == 0) *out = WM_PRESET_MINIMAL;
    else return -1;
    return 0;
}

static int wm_parse_pos(const char *s, WmPos *out)
{
    if (strcmp(s, "br") == 0) *out = WM_POS_BR;
    else if (strcmp(s, "bl") == 0) *out = WM_POS_BL;
    else if (strcmp(s, "tr") == 0) *out = WM_POS_TR;
    else if (strcmp(s, "tl") == 0) *out = WM_POS_TL;
    else return -1;
    return 0;
}

static int wm_parse_fields(const char *s, int *out)
{
    int mask = 0;
    const char *p = s;
    if (!s || !s[0]) return -1;
    if (strcmp(s, "none") == 0) { *out = 0; return 0; }
    while (*p) {
        const char *q = p;
        size_t n;
        while (*q && *q != ',') q++;
        n = (size_t)(q - p);
        if (n == 5 && strncmp(p, "model", 5) == 0) mask |= WM_FIELD_MODEL;
        else if (n == 6 && strncmp(p, "params", 6) == 0) mask |= WM_FIELD_PARAMS;
        else if (n == 4 && strncmp(p, "date", 4) == 0) mask |= WM_FIELD_DATE;
        else if (n == 3 && strncmp(p, "gps", 3) == 0) mask |= WM_FIELD_GPS;
        else return -1;
        if (*q == ',') { p = q + 1; if (!*p) return -1; }
        else break;
    }
    *out = mask;
    return 0;
}

/* ---------------------------- TIFF / EXIF ---------------------------- */

typedef struct {
    const unsigned char *p;
    size_t len;
    int be; /* 1 = MM（大端） */
} WmTiff;

static int wm_tiff_in(const WmTiff *t, size_t off, size_t n)
{
    return off <= t->len && n <= t->len - off;
}

static unsigned wm_rd16(const WmTiff *t, size_t off)
{
    if (t->be)
        return (unsigned)(((unsigned)t->p[off] << 8) | t->p[off + 1]);
    return (unsigned)(t->p[off] | ((unsigned)t->p[off + 1] << 8));
}

static uint32_t wm_rd32(const WmTiff *t, size_t off)
{
    if (t->be)
        return ((uint32_t)t->p[off] << 24) | ((uint32_t)t->p[off + 1] << 16) |
               ((uint32_t)t->p[off + 2] << 8) | (uint32_t)t->p[off + 3];
    return (uint32_t)t->p[off] | ((uint32_t)t->p[off + 1] << 8) |
           ((uint32_t)t->p[off + 2] << 16) | ((uint32_t)t->p[off + 3] << 24);
}

/* 读 ASCII 字段到 dst（NUL 结尾，去尾部空格；非 ASCII 字节原样保留，绘制前再清洗）。 */
static void wm_tiff_ascii(const WmTiff *t, size_t entry, char *dst, size_t cap)
{
    unsigned type = wm_rd16(t, entry + 2);
    uint32_t count = wm_rd32(t, entry + 4);
    size_t src_off;
    size_t i, m = 0;
    if (cap == 0) return;
    dst[0] = '\0';
    if (type != 2 || count == 0) return;
    if (count <= 4) src_off = entry + 8;
    else src_off = (size_t)wm_rd32(t, entry + 8);
    if (!wm_tiff_in(t, src_off, count)) return;
    for (i = 0; i < count && t->p[src_off + i] != 0 && m + 1 < cap; i++)
        dst[m++] = (char)t->p[src_off + i];
    dst[m] = '\0';
    while (m > 0 && dst[m - 1] == ' ')
        dst[--m] = '\0';
}

/* RATIONAL（type 5）：分母为 0 或越界视为缺失。 */
static int wm_tiff_rational(const WmTiff *t, size_t entry, double *out)
{
    unsigned type = wm_rd16(t, entry + 2);
    uint32_t count = wm_rd32(t, entry + 4);
    uint32_t off, num, den;
    if (type != 5 || count < 1) return 0;
    off = wm_rd32(t, entry + 8);
    if (!wm_tiff_in(t, off, 8)) return 0;
    num = wm_rd32(t, off);
    den = wm_rd32(t, off + 4);
    if (den == 0) return 0;
    *out = (double)num / (double)den;
    return 1;
}

/* SHORT/LONG 整数（ISO / Orientation）。 */
static int wm_tiff_int(const WmTiff *t, size_t entry, long *out)
{
    unsigned type = wm_rd16(t, entry + 2);
    uint32_t count = wm_rd32(t, entry + 4);
    if (count < 1) return 0;
    if (type == 3) { *out = (long)wm_rd16(t, entry + 8); return 1; }
    if (type == 4) { *out = (long)wm_rd32(t, entry + 8); return 1; }
    return 0;
}

/* 三个 RATIONAL 的数组（GPS 度分秒，type 5 count >= 3）：任一分母为 0 或越界视为缺失。 */
static int wm_tiff_rational3(const WmTiff *t, size_t entry, double out[3])
{
    unsigned type = wm_rd16(t, entry + 2);
    uint32_t count = wm_rd32(t, entry + 4);
    uint32_t off, i;
    if (type != 5 || count < 3) return 0;
    off = wm_rd32(t, entry + 8);
    if (!wm_tiff_in(t, off, 24)) return 0;
    for (i = 0; i < 3; i++) {
        uint32_t num = wm_rd32(t, off + i * 8);
        uint32_t den = wm_rd32(t, off + i * 8 + 4);
        if (den == 0) return 0;
        out[i] = (double)num / (double)den;
    }
    return 1;
}

static int wm_format_exif_date(const char *src, char *dst, size_t cap)
{
    char tmp[32];
    size_t i, n = 0;
    if (cap < 17) return 0;
    for (i = 0; i < 19 && src[i]; i++) {
        if (n + 1 < sizeof(tmp)) tmp[n++] = src[i];
    }
    tmp[n] = '\0';
    if (n < 16) return 0;
    if (tmp[4] != ':' || tmp[7] != ':' || tmp[10] != ' ' || tmp[13] != ':') return 0;
    for (i = 0; i < 16; i++) {
        if (i == 4 || i == 7 || i == 10 || i == 13) continue;
        if (tmp[i] < '0' || tmp[i] > '9') return 0;
    }
    snprintf(dst, cap, "%.4s.%.2s.%.2s %.2s:%.2s", tmp, tmp + 5, tmp + 8, tmp + 11, tmp + 14);
    return 1;
}

/* depth 0 = IFD0（Model / Orientation / ExifIFD 与 GPSIFD 指针），depth 1 = Exif IFD，
 * depth 2 = GPS IFD。最多三层，天然防环。 */
static void wm_exif_ifd(const WmTiff *t, size_t ifd, WmExif *e, int depth)
{
    unsigned count, i;
    size_t pos;
    if (depth > 2 || !wm_tiff_in(t, ifd, 2)) return;
    count = wm_rd16(t, ifd);
    if (count > 4096) return;
    pos = ifd + 2;
    if (!wm_tiff_in(t, pos, (size_t)count * 12)) return;
    for (i = 0; i < count; i++, pos += 12) {
        unsigned tag = wm_rd16(t, pos);
        if (depth == 0) {
            if (tag == 0x0112) {
                long v;
                if (wm_tiff_int(t, pos, &v) && v >= 1 && v <= 8)
                    e->orientation = (int)v;
            } else if (tag == 0x0110) {
                wm_tiff_ascii(t, pos, e->model, sizeof(e->model));
                e->has_model = e->model[0] != '\0';
            } else if (tag == 0x8769) {
                if (wm_rd16(t, pos + 2) == 4) {
                    uint32_t off = wm_rd32(t, pos + 8);
                    if ((size_t)off < t->len)
                        wm_exif_ifd(t, (size_t)off, e, 1);
                }
            } else if (tag == 0x8825) {
                if (wm_rd16(t, pos + 2) == 4) {
                    uint32_t off = wm_rd32(t, pos + 8);
                    if ((size_t)off < t->len)
                        wm_exif_ifd(t, (size_t)off, e, 2);
                }
            }
        } else if (depth == 1) {
            if (tag == 0x829A) {
                double v;
                if (wm_tiff_rational(t, pos, &v) && v > 0) { e->exposure = v; e->has_exposure = 1; }
            } else if (tag == 0x829D) {
                double v;
                if (wm_tiff_rational(t, pos, &v) && v > 0) { e->fnum = v; e->has_fnum = 1; }
            } else if (tag == 0x920A) {
                double v;
                if (wm_tiff_rational(t, pos, &v) && v > 0) { e->focal = v; e->has_focal = 1; }
            } else if (tag == 0x8827) {
                long v;
                if (wm_tiff_int(t, pos, &v) && v > 0) { e->iso = (int)v; e->has_iso = 1; }
            } else if (tag == 0x9003) {
                char tmp[64];
                wm_tiff_ascii(t, pos, tmp, sizeof(tmp));
                if (wm_format_exif_date(tmp, e->date, sizeof(e->date)))
                    e->has_date = 1;
            } else if (tag == 0xA434) {
                wm_tiff_ascii(t, pos, e->lens, sizeof(e->lens));
                e->has_lens = e->lens[0] != '\0';
            }
        } else {
            /* GPS IFD：0x0001/0x0003 为 N/S、E/W 半球，0x0002/0x0004 为度分秒三元组。 */
            if (tag == 0x0001 || tag == 0x0003) {
                char tmp[8];
                wm_tiff_ascii(t, pos, tmp, sizeof(tmp));
                if (tmp[0]) {
                    if (tag == 0x0001) e->lat_ref = tmp[0];
                    else e->lon_ref = tmp[0];
                }
            } else if (tag == 0x0002 || tag == 0x0004) {
                double v[3];
                if (wm_tiff_rational3(t, pos, v)) {
                    double lim = tag == 0x0002 ? 90.0 : 180.0;
                    if (v[0] >= 0 && v[0] <= lim && v[1] >= 0 && v[1] < 60 &&
                        v[2] >= 0 && v[2] < 60) {
                        double deg = v[0] + v[1] / 60.0 + v[2] / 3600.0;
                        if (tag == 0x0002) { e->lat_d = deg; e->lat_ok = 1; }
                        else { e->lon_d = deg; e->lon_ok = 1; }
                    }
                }
            }
        }
    }
}

static void wm_exif_parse(const unsigned char *tiff, size_t len, WmExif *e)
{
    WmTiff t;
    uint32_t ifd0;
    e->orientation = 1;
    if (len < 8) return;
    if (tiff[0] == 'I' && tiff[1] == 'I') t.be = 0;
    else if (tiff[0] == 'M' && tiff[1] == 'M') t.be = 1;
    else return;
    t.p = tiff;
    t.len = len;
    if (wm_rd16(&t, 2) != 42) return;
    ifd0 = wm_rd32(&t, 4);
    if ((size_t)ifd0 >= len) return;
    wm_exif_ifd(&t, (size_t)ifd0, e, 0);
    if (e->lat_ok && e->lon_ok) {
        char lr = e->lat_ref, lo = e->lon_ref;
        if (lr >= 'a' && lr <= 'z') lr = (char)(lr - 'a' + 'A');
        if (lo >= 'a' && lo <= 'z') lo = (char)(lo - 'a' + 'A');
        if ((lr == 'N' || lr == 'S') && (lo == 'E' || lo == 'W')) {
            e->gps_lat = lr == 'S' ? -e->lat_d : e->lat_d;
            e->gps_lon = lo == 'W' ? -e->lon_d : e->lon_d;
            e->has_gps = 1;
        }
    }
}

/* 从已收集的元数据段里找 APP1 Exif，返回 TIFF 头指针与长度。 */
static int wm_meta_exif(const SliceList *meta, const unsigned char **tiff, size_t *tiff_len)
{
    size_t i;
    for (i = 0; i < meta->count; i++) {
        const Slice *s = &meta->items[i];
        if (s->len >= 10 && s->data[0] == 0xFF && s->data[1] == 0xE1 &&
            memcmp(s->data + 4, "Exif\0\0", 6) == 0) {
            *tiff = s->data + 10;
            *tiff_len = s->len - 10;
            return 1;
        }
    }
    return 0;
}

/* 复制 APP1 Exif 段并把 IFD0 的 Orientation 值改为 1；找不到 EXIF/Orientation 返回 NULL。 */
static unsigned char *wm_exif_orientation_one(const Slice *s, size_t *out_len)
{
    const size_t tiff_off = 10;
    unsigned char *buf;
    WmTiff t;
    uint32_t ifd0;
    unsigned count, i;
    size_t pos, len;

    if (!s || s->len < tiff_off + 8) return NULL;
    if (s->data[0] != 0xFF || s->data[1] != 0xE1 || memcmp(s->data + 4, "Exif\0\0", 6) != 0)
        return NULL;
    len = s->len - tiff_off;
    buf = (unsigned char *)xmalloc(s->len);
    memcpy(buf, s->data, s->len);
    t.p = buf + tiff_off;
    t.len = len;
    if (t.p[0] == 'I' && t.p[1] == 'I') t.be = 0;
    else if (t.p[0] == 'M' && t.p[1] == 'M') t.be = 1;
    else { free(buf); return NULL; }
    if (wm_rd16(&t, 2) != 42) { free(buf); return NULL; }
    ifd0 = wm_rd32(&t, 4);
    if (!wm_tiff_in(&t, ifd0, 2)) { free(buf); return NULL; }
    count = wm_rd16(&t, (size_t)ifd0);
    if (count > 4096) { free(buf); return NULL; }
    pos = (size_t)ifd0 + 2;
    if (!wm_tiff_in(&t, pos, (size_t)count * 12)) { free(buf); return NULL; }
    for (i = 0; i < count; i++, pos += 12) {
        if (wm_rd16(&t, pos) == 0x0112) {
            unsigned type = wm_rd16(&t, pos + 2);
            if (type == 3 || type == 4) {
                unsigned char *vp = buf + tiff_off + pos + 8;
                if (type == 3) {
                    if (t.be) { vp[0] = 0; vp[1] = 1; vp[2] = 0; vp[3] = 0; }
                    else { vp[0] = 1; vp[1] = 0; vp[2] = 0; vp[3] = 0; }
                } else {
                    if (t.be) { vp[0] = 0; vp[1] = 0; vp[2] = 0; vp[3] = 1; }
                    else { vp[0] = 1; vp[1] = 0; vp[2] = 0; vp[3] = 0; }
                }
                *out_len = s->len;
                return buf;
            }
        }
    }
    free(buf);
    return NULL;
}

/* ------------------------- Orientation 像素变换 ------------------------- */

static unsigned char *wm_orient_pixels(const unsigned char *src, int w, int h, int orientation,
                                       int *out_w, int *out_h)
{
    int nw, nh, x, y;
    unsigned char *dst;
    if (orientation < 2 || orientation > 8) {
        *out_w = w;
        *out_h = h;
        return NULL;
    }
    if (orientation >= 5) { nw = h; nh = w; }
    else { nw = w; nh = h; }
    dst = (unsigned char *)xmalloc((size_t)nw * (size_t)nh * 3);
    for (y = 0; y < nh; y++) {
        for (x = 0; x < nw; x++) {
            int sx, sy;
            switch (orientation) {
            case 2: sx = w - 1 - x; sy = y; break;
            case 3: sx = w - 1 - x; sy = h - 1 - y; break;
            case 4: sx = x; sy = h - 1 - y; break;
            case 5: sx = y; sy = x; break;
            case 6: sx = y; sy = h - 1 - x; break;
            case 7: sx = w - 1 - y; sy = h - 1 - x; break;
            case 8: sx = w - 1 - y; sy = x; break;
            default: sx = x; sy = y; break;
            }
            memcpy(dst + ((size_t)y * nw + x) * 3, src + ((size_t)sy * w + sx) * 3, 3);
        }
    }
    *out_w = nw;
    *out_h = nh;
    return dst;
}

/* ------------------------------ 绘制 ------------------------------ */

static void wm_blend(unsigned char *p, int r, int g, int b, int a)
{
    int inv = 255 - a;
    p[0] = (unsigned char)((p[0] * inv + r * a + 127) / 255);
    p[1] = (unsigned char)((p[1] * inv + g * a + 127) / 255);
    p[2] = (unsigned char)((p[2] * inv + b * a + 127) / 255);
}

static void wm_put_block(unsigned char *pixels, int w, int h, int x, int y, int k,
                         int r, int g, int b, int a)
{
    int i, j;
    for (j = 0; j < k; j++) {
        int py = y + j;
        if (py < 0 || py >= h) continue;
        for (i = 0; i < k; i++) {
            int px = x + i;
            if (px < 0 || px >= w) continue;
            wm_blend(pixels + ((size_t)py * w + px) * 3, r, g, b, a);
        }
    }
}

/* 蒙版 256x256 → D×D 双线性取样（像素中心对齐）。 */
static unsigned wm_mask_sample(const unsigned char *mask, int D, int x, int y)
{
    int u = (int)(((long long)(2 * x + 1) * XCAM_WM_MASK_SIDE * 128) / D - 128);
    int v = (int)(((long long)(2 * y + 1) * XCAM_WM_MASK_SIDE * 128) / D - 128);
    int x0, y0, x1, y1, fx, fy;
    int top, bot, val;
    if (u < 0) u = 0;
    if (v < 0) v = 0;
    if (u > (XCAM_WM_MASK_SIDE - 1) * 256) u = (XCAM_WM_MASK_SIDE - 1) * 256;
    if (v > (XCAM_WM_MASK_SIDE - 1) * 256) v = (XCAM_WM_MASK_SIDE - 1) * 256;
    x0 = u >> 8; fx = u & 255;
    y0 = v >> 8; fy = v & 255;
    x1 = x0 + 1 < XCAM_WM_MASK_SIDE ? x0 + 1 : x0;
    y1 = y0 + 1 < XCAM_WM_MASK_SIDE ? y0 + 1 : y0;
    top = mask[y0 * XCAM_WM_MASK_SIDE + x0] * (256 - fx) +
          mask[y0 * XCAM_WM_MASK_SIDE + x1] * fx;
    bot = mask[y1 * XCAM_WM_MASK_SIDE + x0] * (256 - fx) +
          mask[y1 * XCAM_WM_MASK_SIDE + x1] * fx;
    val = top * (256 - fy) + bot * fy;
    return (unsigned)((val + 32768) >> 16);
}

static void wm_draw_mark(unsigned char *pixels, int w, int h, int x0, int y0, int D)
{
    int x, y;
    for (y = 0; y < D; y++) {
        int py = y0 + y;
        if (py < 0 || py >= h) continue;
        for (x = 0; x < D; x++) {
            int px = x0 + x;
            unsigned char *p;
            unsigned a;
            if (px < 0 || px >= w) continue;
            p = pixels + ((size_t)py * w + px) * 3;
            a = wm_mask_sample(XCAM_WM_RED, D, x, y);
            if (a) wm_blend(p, 0xE3, 0x06, 0x13, (int)a);
            a = wm_mask_sample(XCAM_WM_WHITE, D, x, y);
            if (a) wm_blend(p, 255, 255, 255, (int)a);
        }
    }
}

static void wm_draw_panel(unsigned char *pixels, int w, int h, int x0, int y0, int pw, int ph,
                          int radius, int r, int g, int b, int alpha)
{
    int x, y;
    if (radius < 0) radius = 0;
    if (radius * 2 > pw) radius = pw / 2;
    if (radius * 2 > ph) radius = ph / 2;
    for (y = 0; y < ph; y++) {
        int py = y0 + y;
        if (py < 0 || py >= h) continue;
        for (x = 0; x < pw; x++) {
            int px = x0 + x;
            int dx = 0, dy = 0;
            if (px < 0 || px >= w) continue;
            if (x < radius) dx = radius - x;
            else if (x >= pw - radius) dx = x - (pw - radius - 1);
            if (y < radius) dy = radius - y;
            else if (y >= ph - radius) dy = y - (ph - radius - 1);
            if (dx > 0 && dy > 0 && dx * dx + dy * dy > radius * radius) continue;
            wm_blend(pixels + ((size_t)py * w + px) * 3, r, g, b, alpha);
        }
    }
}

/* 灰度点阵文字：字库 25 行 × 19 列 8-bit 覆盖度，按 advance 比例前进、最近邻放大 k 倍。
 * outline 时先整行画深色描边（宽 ow 像素），再画字，避免相邻笔画互相削掉描边。 */
static const unsigned char *wm_glyph_lookup(unsigned char ch, int *adv)
{
    if (ch < XCAM_WM_FONT_FIRST || ch > XCAM_WM_FONT_LAST) ch = '?';
    *adv = XCAM_WM_FONT_ADV[ch - XCAM_WM_FONT_FIRST];
    return &XCAM_WM_FONT[ch - XCAM_WM_FONT_FIRST][0][0];
}

/* 文字像素宽度：按 advance 累加（° 是 UTF-8 两字节 C2 B0，走单独一份字形）。 */
static int wm_text_width(const char *s, int k)
{
    size_t i, n = strlen(s);
    int pen = 0;
    for (i = 0; i < n; i++) {
        unsigned char ch = (unsigned char)s[i];
        if (ch == 0xC2 && i + 1 < n && (unsigned char)s[i + 1] == 0xB0) {
            pen += XCAM_WM_FONT_DEGREE_ADV;
            i++;
        } else {
            int adv;
            wm_glyph_lookup(ch, &adv);
            pen += adv;
        }
    }
    return pen * k;
}

static void wm_draw_text(unsigned char *pixels, int w, int h, int x0, int y0,
                         const char *s, int k, int r, int g, int b, int outline)
{
    size_t n = strlen(s), i;
    int pass, passes = outline ? 2 : 1;
    int ow = k > 2 ? 2 : 1;
    for (pass = 0; pass < passes; pass++) {
        int edge_pass = outline && pass == 0;
        int pen = 0;
        for (i = 0; i < n; i++) {
            unsigned char ch = (unsigned char)s[i];
            const unsigned char *glyph;
            int adv = 0, row, col;
            if (ch == 0xC2 && i + 1 < n && (unsigned char)s[i + 1] == 0xB0) {
                glyph = &XCAM_WM_FONT_DEGREE_GLYPH[0][0];
                adv = XCAM_WM_FONT_DEGREE_ADV;
                i++;
            } else {
                glyph = wm_glyph_lookup(ch, &adv);
            }
            for (row = 0; row < XCAM_WM_FONT_H; row++) {
                for (col = 0; col < XCAM_WM_FONT_W; col++) {
                    unsigned cov = glyph[row * XCAM_WM_FONT_W + col];
                    int px, py;
                    if (!cov) continue;
                    px = x0 + (pen + col) * k;
                    py = y0 + row * k;
                    if (edge_pass) {
                        int dx, dy;
                        if (cov < 96) continue;
                        for (dy = -ow; dy < k + ow; dy++)
                            for (dx = -ow; dx < k + ow; dx++)
                                wm_put_block(pixels, w, h, px + dx, py + dy, 1, 16, 16, 16, 210);
                    } else {
                        wm_put_block(pixels, w, h, px, py, k, r, g, b, (int)cov);
                    }
                }
            }
            pen += adv;
        }
    }
}


/* 粗体字库（Arial Bold 20px，wm_font_bold.h）统一封装：bold=0 用细体 wm_font.h，bold=1 用粗体。 */
static const unsigned char *wm_glyph_lookup_ex(unsigned char ch, int *adv, int bold)
{
    if (bold == 2) {
        if (ch < XCAM_WM_FONT_LIGHT_FIRST || ch > XCAM_WM_FONT_LIGHT_LAST) ch = '?';
        *adv = XCAM_WM_FONT_LIGHT_ADV[ch - XCAM_WM_FONT_LIGHT_FIRST];
        return &XCAM_WM_FONT_LIGHT[ch - XCAM_WM_FONT_LIGHT_FIRST][0][0];
    }
    if (bold) {
        if (ch < XCAM_WM_FONT_BOLD_FIRST || ch > XCAM_WM_FONT_BOLD_LAST) ch = '?';
        *adv = XCAM_WM_FONT_BOLD_ADV[ch - XCAM_WM_FONT_BOLD_FIRST];
        return &XCAM_WM_FONT_BOLD[ch - XCAM_WM_FONT_BOLD_FIRST][0][0];
    }
    return wm_glyph_lookup(ch, adv);
}

static int wm_text_width_ex(const char *s, int k, int bold)
{
    size_t i, n = strlen(s);
    int pen = 0;
    for (i = 0; i < n; i++) {
        unsigned char ch = (unsigned char)s[i];
        if (ch == 0xC2 && i + 1 < n && (unsigned char)s[i + 1] == 0xB0) {
            pen += bold == 2 ? XCAM_WM_FONT_LIGHT_DEGREE_ADV : (bold ? XCAM_WM_FONT_BOLD_DEGREE_ADV : XCAM_WM_FONT_DEGREE_ADV);
            i++;
        } else {
            int adv;
            wm_glyph_lookup_ex(ch, &adv, bold);
            pen += adv;
        }
    }
    return pen * k;
}

static void wm_draw_text_ex(unsigned char *pixels, int w, int h, int x0, int y0,
                            const char *s, int k, int r, int g, int b, int outline, int bold)
{
    size_t n = strlen(s), i;
    int pass, passes = outline ? 2 : 1;
    int ow = k > 2 ? 2 : 1;
    int fh = bold == 2 ? XCAM_WM_FONT_LIGHT_H : (bold ? XCAM_WM_FONT_BOLD_H : XCAM_WM_FONT_H);
    int fw = bold == 2 ? XCAM_WM_FONT_LIGHT_W : (bold ? XCAM_WM_FONT_BOLD_W : XCAM_WM_FONT_W);
    for (pass = 0; pass < passes; pass++) {
        int edge_pass = outline && pass == 0;
        int pen = 0;
        for (i = 0; i < n; i++) {
            unsigned char ch = (unsigned char)s[i];
            const unsigned char *glyph;
            int adv = 0, row, col;
            if (ch == 0xC2 && i + 1 < n && (unsigned char)s[i + 1] == 0xB0) {
                if (bold == 2) {
                    glyph = &XCAM_WM_FONT_LIGHT_DEGREE_GLYPH[0][0];
                    adv = XCAM_WM_FONT_LIGHT_DEGREE_ADV;
                } else if (bold) {
                    glyph = &XCAM_WM_FONT_BOLD_DEGREE_GLYPH[0][0];
                    adv = XCAM_WM_FONT_BOLD_DEGREE_ADV;
                } else {
                    glyph = &XCAM_WM_FONT_DEGREE_GLYPH[0][0];
                    adv = XCAM_WM_FONT_DEGREE_ADV;
                }
                i++;
            } else {
                glyph = wm_glyph_lookup_ex(ch, &adv, bold);
            }
            for (row = 0; row < fh; row++) {
                for (col = 0; col < fw; col++) {
                    unsigned cov = glyph[row * fw + col];
                    int px, py;
                    if (!cov) continue;
                    px = x0 + (pen + col) * k;
                    py = y0 + row * k;
                    if (edge_pass) {
                        int dx, dy;
                        if (cov < 96) continue;
                        for (dy = -ow; dy < k + ow; dy++)
                            for (dx = -ow; dx < k + ow; dx++)
                                wm_put_block(pixels, w, h, px + dx, py + dy, 1, 16, 16, 16, 210);
                    } else {
                        wm_put_block(pixels, w, h, px, py, k, r, g, b, (int)cov);
                    }
                }
            }
            pen += adv;
        }
    }
}

/* 机型代号 → 商品名（与 system/bin/xcam_common.sh 的 xc_device_registry 对应子集）。
 * EXIF Model 常见是数字代号（22041216C、24129PN74C），用户要显示商品名不是代号。 */
static const char *wm_model_lookup(const char *raw, char *buf, size_t cap)
{
    size_t n = strlen(raw);
    char up[96];
    size_t i;
    if (n >= sizeof(up)) n = sizeof(up) - 1;
    for (i = 0; i < n; i++) {
        unsigned char c = (unsigned char)raw[i];
        up[i] = (char)((c >= 'a' && c <= 'z') ? c - 32 : c);
    }
    up[n] = '\0';
    /* 先查已知代号表（小写对拷，键大写） */
    if (strcmp(up, "22041216C") == 0 || strcmp(up, "22041216UC") == 0 ||
        strcmp(up, "22041216G") == 0 || strcmp(up, "XAGA") == 0) {
        snprintf(buf, cap, "Redmi Note 11T Pro");
        return buf;
    }
    if (strcmp(up, "2210132C") == 0 || strcmp(up, "2210132G") == 0) {
        snprintf(buf, cap, "Xiaomi 13 Pro");
        return buf;
    }
    if (strcmp(up, "22127RK46C") == 0 || strcmp(up, "2211133C") == 0) {
        snprintf(buf, cap, "Xiaomi 13");
        return buf;
    }
    if (strcmp(up, "2304FPN6DC") == 0) {
        snprintf(buf, cap, "Xiaomi 13 Ultra");
        return buf;
    }
    if (strcmp(up, "23127PN0CC") == 0 || strcmp(up, "23116PN5BC") == 0) {
        snprintf(buf, cap, "Xiaomi 14");
        return buf;
    }
    snprintf(buf, cap, "%s", raw);
    return buf;
}

/* 水印机型行：小米小写 xiaomi，红米大写 REDMI；末尾固定 " by Leica"（不再改大小写）。
 * 已含 "by Leica" 不重复；纯代号查表换商品名，查不到原样保留。 */
static void wm_clean_ascii(char *s)
{
    for (; *s; s++) {
        unsigned char c = (unsigned char)*s;
        if (c < 0x20 || c > 0x7E) *s = '?';
    }
}
static int wm_has_byleica(const char *s)
{
    size_t i, n = strlen(s);
    for (i = 0; i + 8 <= n; i++) {
        if (s[i] == ' ' && (s[i + 1] == 'b' || s[i + 1] == 'B') &&
            strncasecmp(s + i + 1, "by leica", 8) == 0)
            return 1;
    }
    return 0;
}

static void wm_format_model(const WmExif *e, char *out, size_t cap)
{
    char raw[96], name[128];
    size_t i;
    snprintf(raw, sizeof(raw), "%s", e->model);
    wm_clean_ascii(raw);
    /* 去掉首尾空白 */
    {
        char *p = raw;
        size_t n;
        while (*p == ' ') p++;
        n = strlen(p);
        while (n > 0 && p[n - 1] == ' ') p[--n] = '\0';
        if (p != raw) memmove(raw, p, n + 1);
    }
    if (raw[0]) wm_model_lookup(raw, name, sizeof(name));
    else name[0] = '\0';
    if (name[0] == '\0') { out[0] = '\0'; return; }
    if (wm_has_byleica(name)) {
        snprintf(out, cap, "%s", name);
        return;
    }
    if ((name[0] == 'R' || name[0] == 'r') &&
        strncasecmp(name, "redmi", 5) == 0) {
        for (i = 0; name[i]; i++) {
            unsigned char c = (unsigned char)name[i];
            if (c >= 'a' && c <= 'z') name[i] = (char)(c - 32);
        }
        snprintf(out, cap, "%s by Leica", name);
    } else if ((name[0] == 'X' || name[0] == 'x') &&
               strncasecmp(name, "xiaomi", 6) == 0) {
        /* 小米：品牌名全小写，其后型号保持原样（用户要 xiaomi 15） */
        for (i = 0; i < 6 && name[i]; i++) {
            unsigned char c = (unsigned char)name[i];
            if (c >= 'A' && c <= 'Z') name[i] = (char)(c + 32);
        }
        snprintf(out, cap, "%s by Leica", name);
    } else {
        snprintf(out, cap, "%s by Leica", name);
    }
}




/* 参数主行（焦距mm 光圈 快门，不含 ISO）与 ISO 分开：参考模板里参数粗体、
 * ISO 细体且贴右对齐。 */
static void wm_format_params_split(const WmExif *e, char *main_out, size_t cap,
                                   char *iso_out, size_t iso_cap)
{
    char focal[24], fnum[24], shut[24];
    if (e->has_focal) {
        long v = (long)(e->focal + 0.5);
        if (v <= 0) snprintf(focal, sizeof(focal), "--");
        else snprintf(focal, sizeof(focal), "%ldmm", v);
    } else snprintf(focal, sizeof(focal), "--");
    if (e->has_fnum) snprintf(fnum, sizeof(fnum), "f/%.2f", e->fnum);
    else snprintf(fnum, sizeof(fnum), "--");
    if (e->has_exposure) {
        if (e->exposure >= 1.0) snprintf(shut, sizeof(shut), "%.1fs", e->exposure);
        else {
            long d = (long)(1.0 / e->exposure + 0.5);
            if (d < 1) d = 1;
            snprintf(shut, sizeof(shut), "1/%lds", d);
        }
    } else snprintf(shut, sizeof(shut), "--");
    if (e->has_iso) snprintf(iso_out, iso_cap, "ISO%d", e->iso);
    else snprintf(iso_out, iso_cap, "ISO--");
    snprintf(main_out, cap, "%s %s %s", focal, fnum, shut);
}

static void wm_format_params(const WmExif *e, char *out, size_t cap)
{
    char mainp[96], iso[24];
    wm_format_params_split(e, mainp, sizeof(mainp), iso, sizeof(iso));
    snprintf(out, cap, "%s %s", mainp, iso);
}

/* GPS 行：十进制度六位小数 + 半球，如 31.694783°N 120.727367°E；负值取绝对值配 S/W。 */
static void wm_format_gps(const WmExif *e, char *out, size_t cap)
{
    double lat = e->gps_lat, lon = e->gps_lon;
    char ns = lat < 0 ? 'S' : 'N';
    char ew = lon < 0 ? 'W' : 'E';
    if (lat < 0) lat = -lat;
    if (lon < 0) lon = -lon;
    snprintf(out, cap, "%.6f" "\xC2\xB0" "%c %.6f" "\xC2\xB0" "%c", lat, ns, lon, ew);
}

/* GPS 行（度分秒，参考模板格式）：31°41'4"N 120°41'2"E；秒取整。 */
static void wm_format_gps_dms(const WmExif *e, char *out, size_t cap)
{
    double lat = e->gps_lat, lon = e->gps_lon;
    char ns = lat < 0 ? 'S' : 'N';
    char ew = lon < 0 ? 'W' : 'E';
    int d, m, s;
    if (lat < 0) lat = -lat;
    if (lon < 0) lon = -lon;
    d = (int)lat; m = (int)((lat - d) * 60); s = (int)((lat - d - m / 60.0) * 3600 + 0.5);
    if (s >= 60) { s -= 60; m++; }
    if (m >= 60) { m -= 60; d++; }
    snprintf(out, cap, "%d\xC2\xB0%d'%d\"%c ", d, m, s, ns);
    {
        size_t l = strlen(out);
        d = (int)lon; m = (int)((lon - d) * 60); s = (int)((lon - d - m / 60.0) * 3600 + 0.5);
        if (s >= 60) { s -= 60; m++; }
        if (m >= 60) { m -= 60; d++; }
        snprintf(out + l, cap - l, "%d\xC2\xB0%d'%d\"%c", d, m, s, ew);
    }
}

/* 新 classic/light 版式（v1.8.13 参考模板）：整幅宽底部通栏条，两行——
 *   上行左：机型（粗体，小米小写/红米大写 + " by Leica"）；
 *   上行右：焦距/光圈/快门（粗体）+ ISO（细体贴右）；
 *   中央：红标；下行左：日期；下行右：GPS 度分秒。
 * 条高 = 图宽 × 70/635（与参考条 635x70 同比例）；忽略 pos（通栏条固定底部）。 */
static void wm_draw_bar(unsigned char *pixels, int w, int h, const WmOptions *opt, const WmExif *exif)
{
    int short_side = w < h ? w : h;
    int D = (short_side * opt->scale + 500) / 1000;
    int k;
    int bar_h, y0, d, mark_x, mark_y;
    int left, right, top1, top2;
    char model[160], mainp[96], iso[24], date[40], gps[96];
    int ink[3], sub[3], outline = 0;
    int r, g, b;
    if (short_side <= 0) return;
    if (D < 1) D = 1;
    k = (D + 29) / 58;
    if (k < 1) k = 1;
    bar_h = (int)((double)w * 70.0 / 635.0 + 0.5);
    if (bar_h < 1) bar_h = 1;
    y0 = h - bar_h;
    left = (int)((double)w * 23.0 / 635.0 + 0.5);
    right = w - left;
    top1 = y0 + (int)((double)w * 20.0 / 635.0 + 0.5);
    top2 = y0 + (int)((double)w * 41.0 / 635.0 + 0.5);

    if (opt->preset == WM_PRESET_CLASSIC) { r = 248; g = 248; b = 248; ink[0]=ink[1]=ink[2]=28; sub[0]=sub[1]=sub[2]=52; }
    else { r = 22; g = 22; b = 24; ink[0]=ink[1]=ink[2]=250; sub[0]=sub[1]=sub[2]=225; }

    /* 底栏（整宽，半透明遮住原图底部） */
    {
        int y, x;
        int alpha = opt->preset == WM_PRESET_CLASSIC ? 250 : 225;
        for (y = y0; y < h; y++) {
            if (y < 0) continue;
            for (x = 0; x < w; x++)
                wm_blend(pixels + ((size_t)y * w + x) * 3, r, g, b, alpha);
        }
    }

    /* 红标按参考条放在 x370..397（占宽 28/635），y 居中；右侧另有一条 1px 竖分隔线 x408 y22..48。 */
    d = (int)((double)w * 28.0 / 635.0 + 0.5);
    if (d < 1) d = 1;
    if (d > D) d = D;
    mark_x = (int)((double)w * 370.0 / 635.0 + 0.5);
    mark_y = y0 + (bar_h - d) / 2;
    wm_draw_mark(pixels, w, h, mark_x, mark_y, d);
    {
        int lx = (int)((double)w * 408.0 / 635.0 + 0.5);
        int ly0 = y0 + (int)((double)w * 22.0 / 635.0 + 0.5);
        int ly1 = y0 + (int)((double)w * 48.0 / 635.0 + 0.5);
        int ly;
        for (ly = ly0; ly <= ly1; ly++) {
            if (ly < 0 || ly >= h) continue;
            if (lx < 0 || lx >= w) continue;
            pixels[((size_t)ly * w + lx) * 3 + 0] = 193;
            pixels[((size_t)ly * w + lx) * 3 + 1] = 193;
            pixels[((size_t)ly * w + lx) * 3 + 2] = 193;
        }
    }

    model[0] = mainp[0] = iso[0] = date[0] = gps[0] = '\0';
    if (opt->fields & WM_FIELD_MODEL) wm_format_model(exif, model, sizeof(model));
    if (opt->fields & WM_FIELD_PARAMS)
        wm_format_params_split(exif, mainp, sizeof(mainp), iso, sizeof(iso));
    if (opt->fields & WM_FIELD_DATE) snprintf(date, sizeof(date), "%s", exif->date);
    if ((opt->fields & WM_FIELD_GPS) && exif->has_gps) wm_format_gps_dms(exif, gps, sizeof(gps));

    /* 右侧两行统一起点：竖线右侧一小段距离（参考条 420/635），上下两行左缘对齐。 */
    {
        int rx = (int)((double)w * 420.0 / 635.0 + 0.5);
        int gap = (int)((double)w * 6.0 / 635.0 + 0.5);

        /* 上行左：机型（整行粗体，含 xiaomi 品牌段）；过长则截断（简单截）。 */
        if (model[0]) {
            int maxw = mark_x - left - (int)((double)w * 6.0 / 635.0);
            char m2[160];
            snprintf(m2, sizeof(m2), "%s", model);
            while (m2[0] && wm_text_width_ex(m2, k, 1) > maxw) {
                size_t len = strlen(m2);
                if (len <= 1) { m2[0] = '\0'; break; }
                m2[len - 1] = '\0';
                while (len > 1 && m2[strlen(m2) - 1] == ' ') m2[strlen(m2) - 1] = '\0';
            }
            if (m2[0]) wm_draw_text_ex(pixels, w, h, left, top1, m2, k, ink[0], ink[1], ink[2], 0, 1);
        }
        /* 上行右：参数块与 GPS 同起点 rx：焦距/光圈/快门粗体 + 空格 + ISO 细体 */
        if (mainp[0] || iso[0]) {
            int x = rx;
            int maxx = right;
            int pk = k;
            if (mainp[0]) {
                int pw = wm_text_width_ex(mainp, pk, 1);
                /* 长焦/高 ISO 时参数行会超出右侧空间：逐级缩小字号，保证焦距/光圈/快门不丢。 */
                while (pw > maxx - x && pk > 1) {
                    pk--;
                    pw = wm_text_width_ex(mainp, pk, 1);
                }
                if (x + pw <= maxx)
                    wm_draw_text_ex(pixels, w, h, x, top1, mainp, pk, ink[0], ink[1], ink[2], 0, 1);
                x += pw;
            }
            if (iso[0]) {
                int iw = wm_text_width_ex(iso, pk, 0);
                /* ISO 用与主行同一字号；仍放不下就再降一级，直到能放下（最小 k=1）。 */
                int ik = pk;
                while (ik > 1 && x + gap + iw > maxx) {
                    ik--;
                    iw = wm_text_width_ex(iso, ik, 0);
                }
                if (x + gap + iw <= maxx)
                    wm_draw_text_ex(pixels, w, h, x + gap, top1, iso, ik, sub[0], sub[1], sub[2], 0, 0);
            }
        }
        /* 下行左：日期（细体） */
        if (date[0]) wm_draw_text_ex(pixels, w, h, left, top2, date, k, sub[0], sub[1], sub[2], 0, 0);
        /* 下行右：GPS（细体），与上行同起点 rx，左对齐 */
        if (gps[0]) {
            int gw = wm_text_width_ex(gps, k, 0);
            if (rx + gw > right) {
                int gx = right - gw;
                if (gx < left) gx = left;
                wm_draw_text_ex(pixels, w, h, gx, top2, gps, k, sub[0], sub[1], sub[2], 0, 0);
            } else {
                wm_draw_text_ex(pixels, w, h, rx, top2, gps, k, sub[0], sub[1], sub[2], 0, 0);
            }
        }
    }
    (void)outline;
}

/* 旧四角文字块布局：只给 outline（无底栏描边字）与 minimal 用。 */
static void wm_draw_block(unsigned char *pixels, int w, int h, const WmOptions *opt, const WmExif *exif)
{
    int short_side = w < h ? w : h;
    int D, M, k, gap, pad, line_count = 0, i;
    int line_h, line_gap, text_h = 0, text_w = 0, content_h, content_w, block_w, block_h;
    int bx, by, cx, cy;
    char lines[4][96];
    int fields = opt->fields;

    if (short_side <= 0) return;
    D = (short_side * opt->scale + 500) / 1000;
    if (D < 1) D = 1;
    M = (short_side * opt->margin + 500) / 1000;
    k = (D + 29) / 58;
    if (k < 1) k = 1;

    if (opt->preset != WM_PRESET_MINIMAL && fields != 0) {
        if ((fields & WM_FIELD_MODEL) && exif->has_model) {
            wm_format_model(exif, lines[line_count], sizeof(lines[line_count]));
            if (lines[line_count][0]) line_count++;
        }
        if ((fields & WM_FIELD_PARAMS) &&
            (exif->has_focal || exif->has_fnum || exif->has_exposure || exif->has_iso)) {
            wm_format_params(exif, lines[line_count], sizeof(lines[line_count]));
            line_count++;
        }
        if ((fields & WM_FIELD_DATE) && exif->has_date) {
            snprintf(lines[line_count], sizeof(lines[line_count]), "%s", exif->date);
            line_count++;
        }
        if ((fields & WM_FIELD_GPS) && exif->has_gps) {
            wm_format_gps(exif, lines[line_count], sizeof(lines[line_count]));
            line_count++;
        }
    }
    line_h = XCAM_WM_FONT_H * k;
    line_gap = 4 * k;
    if (line_count > 0) {
        text_h = line_count * line_h + (line_count - 1) * line_gap;
        for (i = 0; i < line_count; i++) {
            int lw = wm_text_width(lines[i], k);
            if (lw > text_w) text_w = lw;
        }
    }
    gap = D / 5;
    if (gap < 6) gap = 6;
    content_h = D > text_h ? D : text_h;
    content_w = D + (line_count > 0 ? gap + text_w : 0);
    pad = 0;
    block_w = content_w;
    block_h = content_h;
    switch (opt->pos) {
    case WM_POS_BL: bx = M; by = h - M - block_h; break;
    case WM_POS_TR: bx = w - M - block_w; by = M; break;
    case WM_POS_TL: bx = M; by = M; break;
    case WM_POS_BR:
    default: bx = w - M - block_w; by = h - M - block_h; break;
    }
    if (bx < 0) bx = 0;
    if (by < 0) by = 0;
    cx = bx + pad;
    cy = by + pad + (content_h - D) / 2;
    wm_draw_mark(pixels, w, h, cx, cy, D);
    if (line_count > 0 && opt->preset != WM_PRESET_MINIMAL) {
        int tx = bx + pad + D + gap;
        int ty = by + pad + (content_h - text_h) / 2;
        int outline = opt->preset == WM_PRESET_OUTLINE ? 1 : 0;
        for (i = 0; i < line_count; i++)
            wm_draw_text(pixels, w, h, tx, ty + i * (line_h + line_gap), lines[i], k, 255, 255, 255, outline);
    }
}

static void wm_draw(unsigned char *pixels, int w, int h, const WmOptions *opt, const WmExif *exif)
{
    if (opt->preset == WM_PRESET_CLASSIC || opt->preset == WM_PRESET_LIGHT) {
        wm_draw_bar(pixels, w, h, opt, exif);
    } else {
        wm_draw_block(pixels, w, h, opt, exif);
    }
}

#endif /* XCAM_WM_RENDER_H */
