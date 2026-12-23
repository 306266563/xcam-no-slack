# 验收报告：WebUI 视觉返工 v3 — HyperOS × Leica 影廊

- 日期：2026-12-23
- 对应 PRD：`project-docs/PRD-ui-hyperos-leica-v3.md`
- 验收对象：`webroot/index.html` 最终工作副本，SHA-256 `4c5eedf85bf19826a98cfdf76cd83409a09b9963de382b1793036a4ab9945e82`（165,886 字节）
- **工程状态：实现及自动验证完成。视觉状态：待人工目视与真机复测，不冒充已经签收美学。**

## 1. 结论与未签收部分

已完成独立的 HyperOS × Leica 主题覆盖：亮底、蓝→天青大圆角 Hero、蓝/橙/绿 squircle 读数块、暖金 Leica 影廊入口、带品牌身份的 M9 暖金卡和 M3 灰阶卡、白色磨砂胶囊底栏。最终代码的 17 项样式/标记审计、59 项交互、62 项文字对比度、10 项焦点对比度、20 项品牌表面对比度、142 项业务回归全部通过；两档宽度共 30 张最终截图的几何/文字裁切/触控尺寸审计通过。

**本轮无法给出“我看过并且好看”的结论。** 会话的视觉后端返回 `VISION_BACKEND_UNAVAILABLE_THIS_TURN`，因此没有做模型目视或人工目视；没有把像素直方图、CSS 计算值或自动对比度冒充审美验收。下面的截图是供人复核的最终图，不是声称已被目视认可的图。v3 的视觉签收应保留到打开总览/原尺寸截图并在真机确认之后。

## 2. 改动范围

**应用代码**

- `webroot/index.html`
  - `line 562–916` 的独立 `<style id="hyperos-leica-theme">` 覆盖层；原样式保留作回退。
  - 亮色主题令牌与浅/深两套显示规则；Hero、彩色读数块、Leica 影廊入口、LUT 弹层静态标记及内嵌 SVG 机身插画、磨砂底栏。
  - 入口、卡片与机身均为本地 HTML/CSS/SVG，无外链图片、在线字体、框架或新运行依赖。
- `test/webui-donate-check.py`：只维护两处被 v3 令牌替换的硬编码期望（`--accent` → `--primary`；暗色卡片 `rgb(28,28,30)` → `rgb(24,27,34)`），未删减交互步骤或断言。
- `tmp/` 下新增/维护夹具、CDP 审计、截图及结果。它们是可再生成的验证材料，不是运行时依赖。

**明确未做**

- 未改 `system/`、`native/`、`xcamctl`/执行桥、配置键、状态解析、超时或回滚；未改版本号、CHANGELOG 已发布条目或 STATE 发布历史；未提交 git、未推送、未发布。
- `system/bin/xcam_common.sh`、`test/test-lut.sh` 的 `M` 状态是开工前已有的工作树改动，本轮未触碰。
- 未重写旧 PRD 或旧 v2 验收报告；它们是历史记录。

## 3. 实现结果与计算样式证据

最终 `tmp/ui-v3-visual.txt` 在 390×844 的 `home-light`、`home-dark`、`sheet-lut`、`sheet-lut-dark` 上逐项执行，**SUMMARY 17/17 pass**。

### 3.1 令牌优先级修正

第一版把新令牌写在普通 `:root`，被旧的 `html[data-theme="light"]` 更高 specificity 覆盖，实测页面仍是旧白底/旧 tile 字色。最终在主题块内改为 `:root, html[data-theme="light"]`，使亮色令牌真正成为计算值根；没有删除旧主题或改动切换脚本。

亮色最终值：`bg #f3f5f9`、`fg #121318`、`sub #5e6472`、`accent #1477ff`、`accent_ink #0b5bd6`、`primary #0e6ce8`、`ok #0b7d4b`、`warn #a55a08`、`danger #c72f28`、`card #ffffff`、`card2 #eef1f6`、`surface2 #f1f3f8`、`sheet #f2f4f8`。实测根背景为 `rgb(243,245,249)`；卡片 `rgb(255,255,255)`；深色卡边/次要块保持可辨层次。暗色保留原先的暗底、亮字与彩色状态令牌。

### 3.2 首页 HyperOS 表面

- **Hero**：实测背景 `linear-gradient(110deg, rgb(6,73,196) 0%, rgb(10,94,221) 43%, rgb(15,112,233) 66%, rgb(26,144,246) 82%, rgb(72,195,255) 100%)`；圆角 `36px`；白色粗体页名 `rgb(255,255,255)`、`39px`、字重 `800`。旧左侧白洗已移除，深色首页另用较深的蓝渐变并保留白字和暖色入口对比。
- **光学玻璃**：右侧镜片为两层内嵌 radial-gradient，轴心高光到蓝玻璃边，`blur:none`；不使用旧黑色镜片或图片。
- **四色徽点**：实际 `rgb(22,119,255)`、`rgb(83,200,255)`、`rgb(255,139,31)`、`rgb(37,200,120)`。
- **读数块**：三枚均 `radius 24px`、梯度浅底；文字 `rgb(18,19,24)`、次文字 `rgb(94,100,114)`。蓝/橙/绿背景分别为 `rgb(237,245,255)→rgb(217,233,255)`、`rgb(255,244,224)→rgb(255,226,182)`、`rgb(233,249,240)→rgb(211,241,224)`；各自图标为蓝/橙/绿渐变 `radius 12px` squircle。它们不再是旧白色仪表条。
- **悬浮底栏**：`rgba(255,255,255,0.86)`、`backdrop-filter: blur(24px) saturate(1.5)`、圆角 `32px`；活动块蓝渐变 `rgb(49,152,255)→rgb(8,112,242)`。

### 3.3 Leica 暖金影廊入口

实测背景为 `radial-gradient(72% 136% at 4% 20%, rgb(255,249,239) 0%, rgba(255,249,239,0) 66%), linear-gradient(118deg, rgb(255,242,221) 0%, rgb(255,225,185) 45%, rgb(224,219,224) 78%, rgb(237,240,244) 100%)`，正文 `rgb(42,25,14)`。

入口是独立于 M9/M3 设备的暖奶金→银灰卡；内嵌红圆标 `.leica-dot` 为 `#e30613` 底、白色衬线斜体手写风 `Leica`。小标为 `LEICA GALLERY  徕卡影廊`，标题为“成片调色台”，摘要原文“M9 暖金 CCD · M3 银盐黑白 · 只调最近一张 JPEG”。装饰级 SVG 对辅助技术隐藏，入口的名称、说明和点击逻辑保留。

### 3.4 LUT 成片调色弹层

顶部品牌介绍保留红色 Leica 圆标，显示 `Leica` 字标、`LEICA GALLERY  影廊` 和“两种影调，一瞬成片”；外层的品牌图案 `aria-hidden`，真实说明与免责声明仍可读。两者是 M9/M3 各自的一张独立 poster，而不是同款白按钮。

| 项目 | M9 | M3 |
|---|---|---|
| 海报底色 | radial 暖奶金高光 + `linear-gradient(124deg, rgb(255,232,189) 0%, rgb(255,195,118) 51%, rgb(255,159,92) 100%)` | radial 白高光 + `linear-gradient(124deg, rgb(247,248,251) 0%, rgb(214,219,228) 48%, rgb(169,179,194) 100%)` |
| 标题/说明文字 | `rgb(58,27,11)` | `rgb(32,40,50)` |
| 身份文案 | “暖金 CCD”／“浓郁、温暖、厚重” | “银盐黑白”／“灰阶、克制、胶片颗粒感” |
| 实绘内饰 | `.m9-cam`，22 个形状，206px 宽，旁轴机身含银上板/深色机身/暖金、银与红标细节 | `.m3-cam`，23 个形状，206px 宽，银铬上下板/深色机身/双窗造型/冷灰镜头 |
| 装饰可达性 | `aria-hidden="true"`、`focusable="false"` | `aria-hidden="true"`、`focusable="false"` |
| 主按钮 | 原文“M9 调色最近一张照片”，Leica 红实底 `rgb(201,0,24)`、白字、可用 | 原文“M3 调色最近一张照片”，石墨实底 `rgb(35,41,50)`、白字、可用 |

**M3 灰阶审计**：`.m3-cam` 的全部十六进制色值均满足 `R=G=B`；M3 卡另带一个独立的 `#e30613` Leica 圆标作为唯一的红。`.m9-cam` 的插画/渐变保留暖金 `#f3b66a`、银、深机身与红色细节。两枚机身的红标、金属和高光都是手写 SVG/CSS，不声称是真机逐像素照片。

弹层在深色下外层表面为 `rgb(15,18,25)`，M9 的暖金 poster、M3 的银灰 poster 和两个按钮的计算背景与浅色模式相同；即深色只接管系统表面，不把两张品牌卡洗成普通深灰。

## 4. 截图、检查范围与量化结果

### 4.1 送审图（不是宣称已目视）

最终静态夹具由最终 `webroot/index.html` 生成。**15 个场景 × 2 个视口 = 30 张 PNG**：

- 390×844：`home-light`、`home-dark`、`config-light`、`config-dark`、`settings-light`、`settings-dark`、`sheet-device`、`sheet-lut`、`sheet-lut-dark`、`sheet-profile`、`sheet-profile-dark`、`sheet-night`、`sheet-appearance`、`sheet-diag`、`sheet-help`。
- 320×568：上述同 15 场景。
- 生成时间窗口：2026-12-23 09:08:45–09:09:10（本地）；Pillow 逐张打开，尺寸全部匹配。`tmp/ui-v3-screenshot-manifest.sha256` 记录这 30 张以及两张总览的 SHA-256（32 行），不是用旧图补数。

供人快速复核的总览图：

- [390×844 最终总览](../tmp/shots/png/v3-overview-390x844.png)：1553×2154，1,282,147 字节，5 列×3 行，15 张最终 390 截图缩略。
- [320×568 最终总览](../tmp/shots/png/v3-overview-320x568.png)：1588×1863，1,171,937 字节，5 列×3 行，15 张最终 320 截图缩略。

总览由 `tmp/make_v3_contact.py` 从上述 30 张按逻辑顺序排版，仅作送审索引；它不是原尺寸截图，也不作为视觉审美结论。**`tmp/shots/png` 中 `*-320x640.png`、`overview-*.png` 是 v2 历史遗留，不在本报告清单中，不用于 v3 签收。**

### 4.2 几何、溢出与触控目标

`tmp/ui-v3-audit.txt` 原始跑批 exit 0；`tmp/ui-v3-audit-summary.txt` 是它的简化读取：

- 30 张全部：页面横向溢出 `0`、文字越界 `0`、可点目标小于 44px `0`；滚动到底后的重叠 `0`。
- 10 张弹层：初始状态重叠 `0`；说明弹层内容没有盖住标题、关闭/拖拽把或主按钮。
- 初始状态的 8 个重叠记录只出现在 `home/config/settings` 的可滚动页面上，是悬浮底栏按设计覆盖在下方滚动内容区域（390：home light/dark、config light/dark 各 3 处；320：home light/dark 各 4 处、settings light/dark 各 2 处），不是文本盖文本或控件盖控件；滚到底后全部为 0。
- 320 宽度下保留分页按钮、英雄标题、大圆角以及 M9/M3 双卡纵向结构；未用隐藏文字/删控件换取不溢出。

### 4.3 对比度

`tmp/ui-v2-contrast-result.txt`（文件名沿用 v2 脚本，内容是最终 v3 令牌）按 WCAG 相对亮度计算，**92 PASS / 0 FAIL / 0 Traceback**：

- 文字：62 对（亮 31、暗 31），全部达到普通文字 ≥4.5:1（大标题阈值内更高）。代表性：主正文 `fg on bg` 亮 17.00 / 暗 18.33；次文字 `sub on card2` 5.24；主按钮白字 4.85 / 4.93。亮色原候选 `--ok` 字色 `#0c8a53` 在多个浅底上不足 4.5:1，已调为 `#0b7d4b`，没有为了过关放宽阈值。
- 非文本焦点：10 对（亮/暗各在 bg/card/card2/surface2/sheet），全部 ≥3:1；最紧的亮色焦点环在卡片上为 3.63。
- 品牌表面：20 对全部通过。白字在 M9 红按钮 6.01（活动 7.06）、M3 石墨按钮 14.64；白字在 Hero 蓝渐变起点/43%/66% 为 7.61/5.74/4.65，暗色 Hero 67% 为 4.79；Leica 暖金标题 13.95、副标 6.80、眉标 7.19；M9 标题 10.49、说明 5.43；M3 标题 14.71、说明 5.26；三枚 tile 深字 15.06/14.85/15.40，次字 4.81/4.75/4.92。

对比度对渐变取相关亮/暗端点估算，不能替代实际屏幕的观感或 gamma/色域评估。

### 4.4 截图像素佐证

直方图只作主色落地的辅助证据，不是审美评分：

- 390×844 `home-light` 最常见精确颜色为 51,439 像素的 `rgb(243,245,249)`（新亮底），41,884 像素白，5,410 像素 `rgb(18,19,24)`（新主文字）；说明截图不是旧 v2 深底。
- 390×844 `sheet-lut` 最常见为 `rgb(242,244,248)` 弹层表面，另有 15,090 像素 `rgb(201,0,24)`（M9 红按钮），以及暖金/银灰米字值。
- `sheet-lut-dark` 最常见为 `rgb(15,18,25)`；同位置仍有 15,090 像素 M9 红按钮；`home-dark` 保暗底与红标。
- 320×568 `home-light` 最常见也是 `rgb(243,245,249)`；总览只打包这些最终 PNG。

### 4.5 原业务与交互回归

| 检查 | 结果 | 输出 |
|---|---:|---|
| `tmp/cdp-v2-interactions.mjs` 焦点、键盘、主题、底栏、步进器、弹层等 | 59/59 | `tmp/ui-v3-interactions-result.txt` |
| `test/webui-action-check.py` 耗时动作/忙碌/恢复/文案 | 22/22 | `tmp/ui-v3-action.txt` |
| `test/webui-switch-check.py` 开关乱序/竞态/状态 | 30/30 | `tmp/ui-v3-switch.txt` |
| `test/webui-progress-check.py` 真实页面交互（390×844） | 65/65 | `tmp/ui-v3-progress.txt` |
| `test/webui-donate-check.py` 捐赠弹层 | 25/25 | `tmp/ui-v3-donate.txt` |
| `test/check-functions.py` 函数/结构检查 | 12 通过、0 失败 | 命令行退出 0 |

合计交互 59 + 业务 142 = **201 项通过**；加上视觉审计、对比度、函数/静态结构检查。交互脚本只更新被 v3 令牌/字体范围影响的期望值（Hero 35–40px、primary `#nt-apply`、步进器焦点环新 accent `rgb(20,119,255)`），保留了旧行为断言；`git diff --check` 通过。没有发现未处理 Traceback；曾因脚本与 shell 重定向写同一报告文件触发 Windows `PermissionError`，已改用独立控制台捕获后覆盖，最终结果文件干净。

### 4.6 性能采样

`tmp/ui-v3-perf.txt` / `.json` 是最终代码在本机 Windows 无头 Edge 的软件侧趋势，不是真机 FPS 或流畅度认证：

- 空载 trace 2,008ms：`LayoutCount 0`、`RecalcStyleCount 0`、`ScriptDuration 0`、`TaskDuration 0.0011s`；5 次 RasterTask 合计 1.47ms（最大 0.56ms）。
- 混合交互 trace 3,189ms：Layout 10 次合计 97.08ms、UpdateLayoutTree 11 次 21.85ms、Paint 9 次 5.28ms、Layerize 5 次 2.07ms、RasterTask 73 次 103.02ms；这是含无头截图/混合负载的观测，不应拿单次长任务当帧耗。
- 单次切换/主题/弹层：切到设置 Layout 2 次 40.4ms；打开外观弹层 4 次 45.7ms；切暗 Layout 0；切亮 2 次；紧凑模式 1 次；关闭弹层 1 次。终态 `{"theme":"light","compact":"on","sheet":null}`。

## 5. 保留风险与待人工/真机项目

1. **整体美感未由本轮目视签收**：颜色/布局/标记与 PRD 的客观项通过，不代表色调浓度、留白、品牌气质已经得到用户认可。请先看两张总览，再看原尺寸 `home-light`、`home-dark`、`sheet-lut`、`sheet-lut-dark`。
2. **字体字形**：截图来自本机 Windows 无头 Edge；红色 Leica 字标使用 `Georgia/Times New Roman/Noto Serif` 回退序列，正文用系统栈。真机 HyperOS WebView 的字体回退、字重与字宽可能略变，影响红标圆内间距和中文断行，必须在 320 真机宽度复核。
3. **触控与拖拽手感**：自动审计确认了盒尺寸、键盘焦点、点击/拖动路径和防误触逻辑；真实手指的底栏半透明可读性、弹层拖拽惯性与触觉仍待真机。
4. **色彩观感**：无头截图与 CSS sRGB 计算不能代替真机 OLED 的暖金/灰阶层级、亮暗色色偏与户外亮度；尤其 M9 的暖金与 M3 的冷银并排效果应目视确认。
5. **性能**：只有主机无头软件采样；真机低端芯片、滚动悬浮底栏 blur 的 GPU 成本、深色切换流畅度须真机验收。未测实际相机/刷写，因为本任务只改 WebUI。

## 6. 复现入口

在 `C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-camera` 下，且 PATH 中有 Node/Pillow/Python 对应环境：

```powershell
python tmp/make_ui_fixtures.py
node tmp/cdp-ui.mjs --sizes 390x844,320x568 --screenshots
python -X utf8 tmp/cdp-v3-visual.mjs
node tmp/cdp-v2-interactions.mjs
python -X utf8 tmp/ui-v2-contrast.py       # 自行写 tmp/ui-v2-contrast-result.txt，勿把 stdout 重定向到同文件
python test/webui-action-check.py
python test/webui-switch-check.py
python test/webui-progress-check.py
python test/webui-donate-check.py
python test/check-functions.py
node tmp/cdp-perf.mjs
python -X utf8 tmp/make_v3_contact.py
```

查看原始证据请优先读 `tmp/ui-v3-visual.txt`（17）、`tmp/ui-v3-audit-summary.txt` + 原始 `tmp/ui-v3-audit.txt`（30 行）、`tmp/ui-v3-interactions-result.txt`、`tmp/ui-v2-contrast-result.txt`、四个 `tmp/ui-v3-*.txt` 业务结果、`tmp/ui-v3-perf.json` 与 `tmp/ui-v3-screenshot-manifest.sha256`。
