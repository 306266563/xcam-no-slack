# PRD v1.8.13 —— 全机型通用徕卡水印合成（xcam-lut --watermark）

状态：已批准执行（v1.8.13 / 11813，未发版）。首轮真机 xaga 出片后按用户反馈放大红标（默认 scale 30→60）、升级 20px 灰度比例字库并新增 GPS 十进制度经纬度行（`model,params,date,gps`）；M1 主机测试与 M2 交叉编译已更新，待真机复连二次核验与全量门禁。
日期：2026-12-28
目标版本：v1.8.13 / 11813

## 一、问题

1. 目前模块的「徕卡」只有两条线：`ENABLE_LEICA_THEME` 写三条 theme 属性打开相机自带水印环境；两份 LUT 在 HAL 有 legend 通道的机型上直出 M9/M3 调色。
2. xaga 等无 legend 通道的机型只有主题属性生效，相机实际拍出来的照片不带徕卡水印；原厂相机也不会给非联名机出「红标 + 参数底栏」。
3. v1.8.12 的 v1.8.12 更新日志里没有水印条目：该需求只停在待办清单，没有写进任何代码（`native/xcam-lut/xcam_lut.c` 只有 LUT 三线性插值调色）。
4. 用户要的是一条全机型通用的离线水印能力：已拍好的 JPEG 用模块自己的原生命令合成徕卡风格红标与参数底栏，不依赖 HAL、机型或相机 APK。

## 二、成功标准

1. `xcam-lut` 新增 opt-in 的 `--watermark` 水印合成；不带该参数时行为与 v1.8.12 逐字节一致（现有 LUT 测试断言一条不改也能全过）。
2. 水印图形来自随包矢量红标 `webroot/assets/leica-mark.svg`（红色圆 `#e30613` + 白色 LEICA 字标 path，viewBox 0 0 100 100）。
   主机侧把 SVG path 用 4×4 超采样栅格化成 256×256 的 8-bit alpha 蒙版并内嵌成 C 数组（约 64 KB），
   运行时用双线性缩放取任意尺寸；生成脚本一并提交，可从 SVG 重现同一张蒙版。
3. 水印排版：四角可选（默认右下），红标 + 参数栏。
   参数栏最多四行：第一行相机型号（EXIF Model），第二行「焦距 f/光圈 快门 ISO」，
   第三行日期（DateTimeOriginal，`YYYY.MM.DD HH:MM`），第四行经纬度（EXIF GPS IFD，十进制度 `31.694783°N 120.727367°E`，无 GPS 时省略该行）。
   样式预设四选一：`classic`（默认，红标 + 黑半透明底栏白字）、`light`（白半透明底栏黑字）、
   `outline`（无底栏，描边字）、`minimal`（仅红标）；位置、红标大小、边距、显示字段
   均由用户自己设置和更改（见 4.3、4.8）。
4. EXIF 字段用纯 C 内置 TIFF/EXIF IFD 解析（无新依赖、无 libexif）：
   Model(0x0110)、LensModel(0xA434)、FocalLength(0x920A)、FNumber(0x829D)、
   ExposureTime(0x829A)、ISOSpeedRatings(0x8827)、Orientation(0x0112)、DateTimeOriginal(0x9003)
   以及 GPSInfo(0x8825) 子 IFD 的 LatitudeRef/Latitude/LongitudeRef/Longitude（0x0001..0x0004）。
   任一字段缺失时该字段以「—」占位或不显示（见 4.4），不报错、不中止。
5. 字体为内嵌 20px 灰度比例点阵（Pillow 内置 Aileron Regular size=20 离线栅格化为 25×19 8-bit 覆盖度，ASCII 0x20..0x7E + 度数符 `°` U+00B0），不依赖 freetype 或外部字体文件；
   EXIF 字符串按 ASCII 原样输出，遇到非 ASCII 字节替换为 `?`（机型中文名不渲染）。
6. 带 `--watermark` 合成时按 EXIF Orientation 把像素旋转/镜像到正向再合成水印，
   输出 JPEG 的 EXIF Orientation 改写为 1（否则看图软件会二次旋转）；不带 `--watermark` 时维持现状：不旋转像素、不动 Orientation。
7. 保护语义沿用现有 xcam-lut：不覆盖原图、同目录临时文件原子替换、同 inode 拒绝、失败不留临时文件、
   批次单项失败继续其余项并在末尾非零退出。
8. 输出命名：单张只加水印为 `原名_wm.jpg`；先 `--style m9|m3` 再加 `--watermark` 为 `原名_m9_wm.jpg`（`--out` 显式时不用这套）；
   目录批处理跳过 `_wm` 与 `_m9_wm` 这类已生成成片。
9. 性能：4000×3000 JPEG 的纯水印合成（不计 LUT 查表）在 xaga 真机上 < 400 ms，主机 < 200 ms；
   内存峰值 < 200 MB。
10. 验证：主机 Windows 测试程序、`test_xcam_lut.py`、`test-lut.sh`、`lut-native-gate.ps1` 扩展水印用例全过；
    Android arm64 交叉编译产物无动态非系统依赖；40 道门禁全过，LUT 两道门（LUT集成 / LUT原生）扩充后仍全过。
11. 用户可设可改：`xcamctl watermark show|set|reset` 管理 `run/watermark.conf` 的
    `WM_PRESET/WM_POS/WM_SCALE/WM_MARGIN/WM_FIELDS`；`xcamctl lut ... --watermark` 自动带用户设置，
    命令行显式 `--wm-*` 优先；WebUI 的 LUT 页提供同等样式设置区并读写同一份配置。

## 三、范围

### 做
- `native/xcam-lut/xcam_lut.c`：`--watermark` 等选项、EXIF 解析、Orientation 变换、蒙版缩放与 alpha 混合、
  点阵文字绘制、参数栏排版、四预设样式、输出命名与原子写。
- `native/xcam-lut/`：SVG→蒙版的生成脚本与生成后的 C 数组文件；点阵字库（自产，ASCII 0x20..0x7E）。
- `test_xcam_lut.py` / `test-lut.sh` / `lut-native-gate.ps1`：水印像素级断言（角点、alpha 混合、参数栏边界、Orientation、命名、跳过规则、旧行为回归）。
- `system/bin/xcamctl lut ...` 透传新选项（`xcamctl lut m9 latest --watermark` 等）；
  新增 `xcamctl watermark show|set|reset` 子命令，`lut ... --watermark` 读 `run/watermark.conf` 转成 xcam-lut 参数。
- `webroot/index.html`：LUT 页新增「水印样式」设置区（预设单选 / 位置 / 大小 / 边距 / 字段开关 / 保存 / 恢复默认），
  读写同一份 `run/watermark.conf`；LUT 页加「给最近一张加水印」按钮，沿用两张 LUT 按钮的忙碌/结果提示模式。
- 文档：README 的 LUT 章节与命令表、`xcam-lut --help`、changelog 1.8.13、module.prop、update.json、STATE、本 PRD。

### 不做（明确边界）
- 不改相机 HAL、不注入/替换相机 APK、不声称原厂相机直出带水印。
- 不支持 RAW/DNG、HEIF/HEIC、PNG、视频；输入仍是 stb 能解码的 8-bit JPEG。
- 不下载字体、不引入 libexif/freetype，不依赖网络。
- 不渲染中文点阵字；不重生成 EXIF 缩略图（沿用现状）。
- 不自动批量重写相册、不常驻监听、不上传照片。
- 不在本轮顺带发布 v1.8.13：实现与验收通过后另行确认是否发版。

## 四、设计与取舍

### 4.1 为什么放进 xcam-lut 而不是 WebUI 里用 canvas 画
- xcam-lut 已有 JPEG 解码、原子写、元数据段保留、批处理、inode 保护，全部现成。
- 端上是原生命令，不依赖 WebView 版本与 JS 内存；同一份算法在 Windows 主机可精确重复测试。
- 与 `--style m9|m3` 可以在同一次解码里串起来：只解码一次、只重编码一次，照片只损失一代 JPEG 质量。

### 4.2 为什么内嵌点阵字而不上 freetype
- freetype + 一套中文字体 = 十几 MB 的依赖，超过模块自身体量；我们只需要 ASCII 数字/字母/标点。
- 初版 8×16 1-bit 小点阵在 16MP 成片上过小且锯齿明显；按用户真机反馈升级为 Pillow 内置 Aileron Regular `size=20` 预渲染的 25×19 8-bit 灰度比例字库（加 `°` 符号，头文件约 248 KB，编译后 arm64 ELF 约 251 KB），边缘自带灰度抗锯齿，放大倍数 `k = round(D / 58)`（≥1）。

### 4.3 样式预设（`--wm-preset`；用户已定默认 classic）

| 预设 | 红标 | 参数栏 |
|---|---|---|
| `classic`（默认） | 有 | 黑色半透明底栏，白字，最多四行 |
| `light` | 有 | 白色半透明底栏，黑字，最多四行 |
| `outline` | 有 | 无底栏，白字带深色描边，最多四行 |
| `minimal` | 有 | 无底栏，不画文字 |

- 红标在参数栏左侧；`--wm-pos` 决定整个水印块落在四角之一（`br` 默认、`bl`、`tr`、`tl`）。
- 逐项微调覆盖预设：`--wm-pos` / `--wm-scale` / `--wm-margin` / `--wm-fields model,params,date,gps|none`。
- 用户设置入口见 4.8：`xcamctl watermark set ...` 与 WebUI 的「水印样式」设置区。

### 4.4 EXIF 缺失时的显示
- 整张没有 EXIF：只画红标，不画参数栏（预设里的文字部分自动省略）也不报错。
- 缺某个字段：该字段显示 `—`（em dash 不在 ASCII 点阵里，实际显示 `--`）；
  一行全缺则该行不画。
- 光圈/快门格式化：`f/1.90`、`1/100s`（曝光 ≥1s 显示 `1.5s`）、ISO 整数、焦距 `23mm`。

### 4.5 与旧行为的兼容
- 只有出现 `--watermark` 才进入水印路径；`--wm-preset/--wm-pos/--wm-scale/--wm-margin/--wm-fields`
  离开 `--watermark` 单独出现直接报参数错误（避免误解）。
- `is_generated_jpeg` 的跳过规则从 `_m9`/`_m3` 扩到 `_wm`/`_m9_wm`/`_m3_wm`；扩规则只影响目录批处理。
- 既有测试全部保留；新增断言放新文件或新 section，不改旧断言。

### 4.6 Orientation 为什么只在带水印时旋转
- 状态 quo：xcam-lut 不旋转像素、Orientation 原样保留，靠看图端旋转，输出正确。
- 加水印时若仍不旋转，水印会按未旋转坐标画、在图里歪 90°；所以先把像素转到正向、画水印、写 Orientation=1。
- 两者只在带 `--watermark` 时不同，文档、帮助、测试都各锁一遍。

### 4.7 命令行接口（新增）
```
xcam-lut --style m9|m3 --in 输入.jpg [--watermark]
         [--wm-preset classic|light|outline|minimal]
         [--wm-pos br|bl|tr|tl] [--wm-scale 千分比] [--wm-margin 千分比]
         [--wm-fields model,params,date,gps|none]
         [--out 输出.jpg] [--quality 1..100]
xcam-lut --in 输入.jpg --watermark ...        （不带 --style = 只加水印）
```
- `--wm-scale`：红标直径 ÷ 图像短边 × 1000，默认 60（6%），范围 5..200。
- `--wm-margin`：水印离画面边距 ÷ 图像短边 × 1000，默认 20（2%），范围 0..200。
- `--wm-preset` 默认 `classic`；`--wm-pos` 默认 `br`；`--wm-fields` 默认 `model,params,date,gps`（无 GPS 数据不画经纬度行）。
- 显式 `--wm-*` 覆盖预设对应项；参数错误统一返回 2，处理失败 1，LUT 加载失败 3（沿用现状）。

### 4.8 用户设置（持久配置，`xcamctl watermark`）
```
xcamctl watermark show                                   # 看当前设置
xcamctl watermark set preset classic|light|outline|minimal
xcamctl watermark set pos br|bl|tr|tl
xcamctl watermark set scale 5..200
xcamctl watermark set margin 0..200
xcamctl watermark set fields model,params,date,gps       # 可少写；none 不画文字
xcamctl watermark reset                                  # 回到默认 classic/br/60/20/model,params,date,gps
```
- 存在 `${MODDIR}/run/watermark.conf`（`WM_PRESET`、`WM_POS`、`WM_SCALE`、`WM_MARGIN`、`WM_FIELDS`），
  缺键回默认；非法值报错返回 1 且不写。
- `xcamctl lut ... --watermark` 读该文件并转成 xcam-lut 参数；命令行显式 `--wm-*` 优先。
- WebUI 的 LUT 页有同等设置区（预设单选 / 位置四选一 / 红标大小与边距 / 四字段开关 / 保存 / 恢复默认），
  保存后立即反映到 `show` 与下次 `lut --watermark`。
- 配置只在用户主动改时写，安装、升级不动它。

## 五、验收方式

1. 主机编译：`native/xcam-lut/build-android.ps1` 的 Windows 分支 / 现有 host 构建命令重编 `xcam-lut-host.exe`。
2. 主机回归：`python native/xcam-lut/test_xcam_lut.py`、`pwsh test/lut-native-gate.ps1`、`bash test/test-lut.sh`。
3. 像素断言：同一输入不加水印 → 与旧版输出逐字节一致（回归）；加水印 → 红标圆心像素为 Leica 红混合值、
   外围保持原像素；参数栏边界外像素不变；Orientation=6 输入 → 输出尺寸互换、Orientation=1。
4. 交叉编译：`build-android.ps1` 出 aarch64 ELF；`strings`/`readelf -d` 无动态非系统依赖；可执行位保留。
5. 真机（xaga）：推新 ELF 到 `/data/adb/tmp/`（不覆盖模块本体），对一张相册 JPEG 跑 4 种组合（无/红标/深栏/浅栏），
   拉回主机看图；同目录原图 sha256 不变。
6. 全量门禁：`pwsh test/run-gates.ps1` 40 道全过。
7. 用户设置：`xcamctl watermark set preset light` → `show` 显示 light → `lut ... --watermark` 输出浅色底栏；
   命令行 `--wm-preset minimal` 覆盖持久设置为仅红标；非法值被拒；`reset` 回 classic；WebUI 设置区保存后同效。

## 六、里程碑

1. M1 主机实现：蒙版生成脚本 + 点阵字库 + C 水印核心 + EXIF 解析 + CLI 选项；主机测试全过。
2. M2 Android 交叉编译 + 真机验证（xaga）。
3. M3 文档/changelog 更新，门禁 40 道全过；是否发 v1.8.13 再确认。

## 七、风险

- EXIF 解析是全新攻击面（别家相机写坏的 TIFF 偏移可能越界）：所有偏移/长度读取前先做范围校验，并加畸形样本用例（偏移越界、长度超文件、循环 IFD）。
- 成功标准 9 的性能数字要在 xaga 真机上量，测量前不写死「已达成」。
- 无 legend 通道的机型依然只有主题属性 + 离线水印，不能宣称「相机直出带徕卡水印」。

## 八、待用户拍板

1. 默认形态已定：红标 + 黑半透明底栏（classic）。四个预设（classic / light / outline / minimal）够不够？
   要不要加第五个「白边相框」预设（照片四周加白边、红标与参数印在底边白边上，要扩画布，工作量更大）？
2. 三行字段默认全显示（型号 / 参数 / 日期），可用 `fields` 开关去掉任意一行。确认？
3. WebUI 的「水印样式设置区 + 给最近一张加水印按钮」进本版（P0）还是后置？
4. 版本号 v1.8.13 / 11813。

## 九、执行记录（2026-12-29）

- M1 主机实现：`native/xcam-lut/xcam_lut.c` 加 EXIF 解析、按 Orientation 旋正像素与输出改写
  Orientation=1、`--watermark` / `--wm-preset` / `--wm-pos` / `--wm-scale` / `--wm-margin` /
  `--wm-fields`；渲染核心与红标/字库点阵在 `native/xcam-lut/wm_render.h`、`wm_font.h`、`wm_mask.h`
  （后两者由 `gen_wm_font.py`、`gen_wm_mask.py` 生成）；目录批处理跳过规则扩到 `_wm` / `_m9_wm` / `_m3_wm`。
  `pwsh test/lut-native-gate.ps1` 95 通过 0 失败。
- CLI 与协议：`system/bin/xcamctl` 新增 `watermark show|set|reset`、`lut --watermark` 读
  `run/watermark.conf` 转 `--wm-*` 透传（显式选项优先）、`webui watermark show|save|reset`、
  `webui lut wm` 仅水印；`webroot/index.html` 加设置区与「给最近一张加水印」按钮，共用 LUT 忙碌门闩。
  `bash test/test-lut.sh` 65 通过 0 失败。
- M2 交叉编译：`native/xcam-lut/build-android.ps1`（NDK r27d，API 21）→ `system/bin/xcam-lut`
  206320 字节，NEEDED 仅 `libdl.so`、`libc.so`。真机：`adb devices` 无在线设备，xaga 实测未做，
  成片观感、媒体库显示与性能数字（<400ms、<200MB）均未验。
- M3 文档：README §7.6 / §7.6.1、命令表、目录树与配置表；`changelogs/v1.8.13.md`（每行 ≤68 列）；
  `changelog.md` 顶部；`module.prop` / `update.json` → v1.8.13 / 11813。
- 门禁：首轮 `pwsh test/run-gates.ps1` 39/40，仅「更新链路」失败（changelog 超宽行 + 新文件未入库）；
  折行到 ≤68 列并 `git add -N changelogs/v1.8.13.md` 后单跑 `test/check-update-json.ps1` 25 项通过；
  完整重跑 `pwsh test/run-gates.ps1` **40/40、721.0 秒**全过（日志已清理，数字记在 STATE.md）。
- 状态：未 commit、未 push、未发版；发 v1.8.13 待用户确认。
- 二轮迭代（真机首测反馈后）：真机 xaga 首轮拉回 3472×4640 成片（含 EXIF GPS `31°41'41.22"N 120°43'38.52"E`），用户反馈默认 `scale=30` 水印与 8×16 点阵字过小看不清，并要求加入经纬度显示。按反馈完成：
  1. `gen_wm_font.py` 重写为 Aileron Regular `size=20` 的 25×19 8-bit 灰度比例字库（含 `°` U+00B0），`wm_font.h` 247615 字节；
  2. `wm_render.h` 新增 `WM_FIELD_GPS`、TIFF depth=2 GPS IFD 度分秒解析与半球符号化（格式化为 `31.694783°N 120.727367°E`）、灰度比例字绘制 `wm_draw_text` / `wm_text_width`、四行排版与 `k = (D + 29) / 58`、默认 `scale=60` / `fields=model,params,date,gps`；
  3. `xcam_lut.c`、`system/bin/xcamctl`、`webroot/index.html`、`test_xcam_lut.py`（97/0，新增 GPS 渲染与缺 GPS 回退断言）、`test/test-lut.sh`（65/0）同步更新；
  4. 重新交叉编译 `system/bin/xcam-lut` 为 250736 字节（SHA256 `acbb33e8ea58b296574fbd1d5f3ec9334554011a780a3cc163f912afb07d851e`，NEEDED 仍仅 `libdl.so`、`libc.so`）；主机侧对 xaga 3472×4640 实拍图合成并经视觉核验四行清晰可读；重编译时 xaga 已离线（`adb devices` 为空），待真机重连后补端上二次实测。

### 执行记录补充（2026-12-29，按用户参考条模板二次改造）

- 新模板（用户提供的徕卡样片）：底部通栏；左机型（小米全小写 xiaomi / 红米全大写 REDMI，后接 `by Leica`）、
  右参数粗体 23mm/f/快门 + 细体 ISO；下行左日期细体、右 GPS 度分秒细体。红标在 x=370/635 处居中（D=28/635），
  右侧 x=408/635 一条 1px 灰竖线（193）从 y22/635 到 y48/635。
- `wm_render.h`：新增 `wm_draw_bar()`（classic 白底 248/250 黑字、light 黑底 22/225 白字）、
  `wm_format_model()`（代号→商品名表 + 大小写规则）、`wm_format_params_split()`、`wm_format_gps_dms()`、加粗字库 `wm_font_bold.h`；
  `wm_draw()` 在 classic/light 走通栏条，outline/minimal 保留原四角块。
- 门禁：`lut-native-gate.ps1` 96/0（7.3–7.6 旧断言同步为新版式）、`test-lut.sh` 65/0；
  交叉编译 `system/bin/xcam-lut` 302496 字节（SHA256 e2271b2505a7d50e0191e2f769c3e3e671f03539d84134b1922b177bcbabe331）。
- 真机原图 `tmp/xaga_clean_src.jpg` 渲染验证：`tmp/xaga_v3_classic.jpg`（3472×4640），底栏 `tmp/xaga_v3_bar_preview.jpg` 已给用户预览，红标右移与竖线已确认像素级。

## 十、参考图版式二次修正（V4，2026-12-29）

- 按用户给的参考图（右侧参数两行左对齐、左侧 xiaomi 品牌段轻体）重排 `wm_draw_bar`：
  classic/light 走通栏底条；红标 x=370/635、宽 28/635；竖线 x=408/635（y22..48/635 灰 193）；
  右上「焦距/光圈/快门（粗）+ ISO（细）」与右下「经纬度（度分秒）」统一从 x=420/635 起左对齐；
  左侧机型行整行粗体 `wm_font_bold.h`（曾试过 xiaomi 段用 `wm_font_light.h` 轻体，用户反馈
  「xiaomi 是不是没加粗」后改回整行粗体；light 字库保留但不参与绘制）。
  outline/minimal 仍走旧四角块布局；参数、ISO、日期与 GPS 全部读 EXIF，随照片变化。
- 同步：`test_xcam_lut.py` 增至 98 项（加 7.4a 小米段渲染断言）、`test/test-lut.sh` 65/0、
  `lut-native-gate.ps1` 98/0；交叉编译 `system/bin/xcam-lut` 302160 字节
  （SHA256 d04e6384aab0862969caf86435e6df2e00f10aede60ff3c5682115af9e4415a3）；
  样张 `tmp/wmstyle/{xiaomi,redmi}_full.jpg` 底栏裁剪 `preview/xaga_v4_*.png`。

