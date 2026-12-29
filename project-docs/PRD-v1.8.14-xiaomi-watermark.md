# PRD v1.8.14 —— 小米风格水印模板（leica-xiaomi）

状态：待用户确认（未批准，未开工）
日期：2026-12-29
目标版本：v1.8.14 / 11814（在 v1.8.13 工作区上递进）

## 一、问题

v1.8.13 的徕卡水印为「红标 + 四行参数」的横向卡片，用户看完后问能否做成小米 / 谷歌相机那种风格；在给出的两个方向里用户选择了 **1 = 小米风**。

## 二、方案（小米风版式）

新增预设 `xiaomi`，与现有 classic / light / outline / minimal 并列，不改现有四个的版式：

1. 整体为一块大底栏（默认黑底 62% 不透明，可选浅色底），宽度按内容自适应，接近原图宽 28%～42%。
2. 顶部一行：红色徕卡圆标（缩小，约底栏高度的 1/5）+ 机型全名（EXIF Model，大写加粗感）。
3. 机型下方一条贯穿底栏的细分隔线。
4. 分隔线下 2×2 参数格：
   - 左上：`焦距` 大字 + `mm` 小字（例如 `5mm`）
   - 右上：`光圈` 大字（例如 `f/1.89`）
   - 左下：`快门` 大字（例如 `1/25s`）
   - 右下：`ISO` 大字（例如 `1222`）
5. 底部两行小字：日期时间（`YYYY.MM.DD HH:MM`）与 GPS 经纬度（十进制度），缺失时该行省略。
6. 保留 `--wm-pos`（默认 br，可 bl/tr/tl）、`--wm-margin`、`--wm-fields`（关闭对应字段时该项占位 `--` 或格线收缩）、`--wm-scale`（控制底栏整体缩放，默认 60）。
7. 不带 `--watermark` 或未选 `xiaomi` 时，现有输出逐字节不变。

## 三、范围

### 做
- `native/xcam-lut/wm_render.h`：新增 `WM_PRESET_XIAOMI`，实现 `wm_draw_xiaomi()`；新增底栏绘制（复用 `wm_draw_panel`）、分隔线、2×2 参数格、机型全名（新增 `wm_format_model_full`，完整 EXIF Model 而不是截断型号）、浅色/深色各一套。
- `native/xcam-lut/xcam_lut.c`：`--wm-preset` 接受 `xiaomi`，帮助文本同步。
- `native/xcam-lut/test_xcam_lut.py`、`test/lut-native-gate.ps1`：xiaomi 预设的像素级断言（底栏、红标、分隔线、4 个参数字、日期/GPS 行、无 EXIF 退化、`--wm-fields` 缺省、旧预设回归）。
- `system/bin/xcamctl`：`xc_wm_norm_preset` 接受 `xiaomi`，帮助/校验文案更新。
- `webroot/index.html`：`#wm-preset` 分段控件新增「小米」按钮，JS 无需改动（按 data-wm-preset 解析）。
- 文档：README.md（7.6 水印节）、changelogs/v1.8.14.md、changelog.md、module.prop、update.json、project-docs/STATE.md、本 PRD。
- 交叉编译 `system/bin/xcam-lut`。

### 不做（明确边界）
- 不做谷歌 Pixel 模板（用户没有选方向 2，留到以后）。
- 不替换徕卡红标为小米 Logo；仍是徕卡红标 + 机型文字。
- 不渲染中文；机型中文名仍按 ASCII 字符替换 `?`。
- 不改默认预设（仍为 classic），用户需显式选 `xiaomi`。
- 本轮不 commit、不 push、不发版，完成后等用户确认。

## 四、验收标准

1. `xcam-lut --watermark --wm-preset xiaomi` 单张输出：顶部红标 + 机型、细分隔线、2×2 参数格、日期、GPS。
2. 无 EXIF 时只画底栏 + 红标，不报错。
3. 不带 `--watermark` 与现有四预设输出逐字节不变（旧断言不改也能通过）。
4. 主机门：`test/lut-native-gate.ps1` 与 `test/test-lut.sh` 扩充后全过；交叉编译产物更新；全量门禁 40 队全过。
5. 视觉验证：用真机带 GPS 成片叠 xiaomi 预设，特写可读、无遮挡异常。

## 五、开发计划

M1：wm_render.h 新增 xiaomi 渲染 + xcam_lut.c/web 解析
M2：测试 + 主机门禁
M3：xcamctl / WebUI / 文档 / 交叉编译 / 全量门禁
M4：视觉预览与汇报
