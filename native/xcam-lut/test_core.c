/*
 * 测试专用：把 xcam_lut.c 的 CLI main 改名后包含进来，直接调用静态 apply_lut()，
 * 对未经过 JPEG 编解码的原始 RGB 做逐字节核对。不进入发布二进制。
 */
#define main xcam_lut_cli_main
#include "xcam_lut.c"
#undef main

int main(int argc, char **argv)
{
    size_t lutlen = 0, inlen = 0;
    char *error = NULL;
    unsigned char *lut;
    unsigned char *raw;
    FILE *f;
    int rc = 0;

    if (argc != 4) {
        fprintf(stderr, "用法: test-core LUT.bin input.rgb output.rgb\n");
        return 2;
    }
    lut = read_file(argv[1], &lutlen, XCAM_LUT_BYTES, "LUT", &error);
    if (!lut || lutlen != XCAM_LUT_BYTES) {
        fprintf(stderr, "LUT 读取失败: %s\n", error ? error : "尺寸不符");
        free(error);
        free(lut);
        return 3;
    }
    raw = read_file(argv[2], &inlen, (size_t)64 * 1024 * 1024, "RGB 输入", &error);
    if (!raw || inlen % 3 != 0) {
        fprintf(stderr, "RGB 输入读取失败: %s\n", error ? error : "长度不是 3 的倍数");
        free(error);
        free(raw);
        free(lut);
        return 1;
    }
    apply_lut(raw, inlen / 3, lut);
    f = fopen(argv[3], "wb");
    if (!f || (inlen && fwrite(raw, 1, inlen, f) != inlen) || fclose(f) != 0) {
        fprintf(stderr, "RGB 输出写入失败: %s\n", argv[3]);
        rc = 1;
    }
    free(raw);
    free(lut);
    return rc;
}
