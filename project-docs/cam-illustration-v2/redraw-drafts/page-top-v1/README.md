# 页首图标重绘 · 对比稿 v1

状态：**待确认，未合入生产**。日期：2026-12-24。

## 范围

只重绘用户截图页首可见的两处图形：

1. `.top-kicker` 左侧的 Xiaomi HyperOS 花标（原为 12px、4 颗 CSS 圆点）。
2. `.card.hero` 右侧的 188px 相机镜头插画（原为纯 CSS 同心圆与向心星芒）。

截图下方的三个功能 tile 不在这次截图可见范围内，本稿不动。不改文案、布局、相机插画字体、Logo 或任何其他页面元素。

## 对比图

打开 [page-top-compare-v1.png](page-top-compare-v1.png)：上半部分是相同宽度（564px）与状态下的改前 / 改后整页顶部；下半部分是四张细节卡，依次为旧花标、新花标、旧镜头、新镜头。细节卡采用 DPR 2 截图的同一区域裁片放大。

- BEFORE 对应 `assets.images/Screenshot_2026-12-20_153010.png` 的版本：蓝色 Hero 卡片右侧是由 CSS 圆环和伪元素构出的镜头。
- AFTER 仅替换这两个图标：四瓣渐变花标 + 有明确镜圈、光圈叶片、玻璃瞳孔和镀膜高光的 SVG 镜头。

## 重绘内容与取舍

### HyperOS 花标

- 由 4 颗独立圆点改为 4 瓣相接的渐变花瓣，顺时针蓝 → 青 → 绿 → 橙，中心留极小空隙。
- `viewBox="0 0 24 24"`，页面显示 `14px`；比旧的 12px 略增，让 4 瓣轮廓在手机尺寸下能分辨。花瓣外轮廓已有意加宽，避免看起来像细十字。
- 使用普通 `linearGradient`，没有滤镜、外链字体或脚本。
- 代价：图标多占 2px 宽，标题右侧文字会随 flex 布局右移约 2px；kicker 行高及其它控件位置不变。

### Hero 镜头

- 单个内联 SVG，`viewBox="0 0 220 220"`，沿用 `.hero-art` 的 188×188 占位，不改变卡片高度、文字宽度或插画与标题的相对位置。
- 自下而上的层次：径向环境光 → 虚线轨道 → 银蓝金属外圈 → 蓝色搪瓷 / 深色玻璃 → 生成式十叶光圈 → 深蓝中心瞳孔 → 玻璃高光 → 左上暖金弧 → 右上星芒。
- 全部 id 使用 `hla-` / `hf-` 前缀，避免与页内已有 SVG id 冲突；不引用任何外部资源。
- 风格仍是冷蓝玻璃镜头，暖金和星芒只是少量镀膜反射，不去抢左侧标题与正文的层级。

## 验证

- XML 解析：两份 SVG 均通过。
- DOM（Edge / Puppeteer 局部 fixture）：
  - 改前：`.hyper-flower` 是 12×12 的 `SPAN`，4 个子节点；镜头是旧 CSS 图形。
  - 改后：`.hyper-flower` 是 14×14 的 `svg`；旧 `.hero-lens` / `.hero-orbit` 不再出现；`.hero-art` 为 188×188 的 `svg`。
  - Hero 卡片 `[24,143.1,516,236]`、文案块、标题、副标题与 H1 的 rect 改前后一致。
- 渲染：564×376 可见顶部；另用 564×820 的整页渲染后裁顶，避免固定 Tabbar 在矮视口里遮住页面。DPR 1 与 DPR 2 均生成截图用于对比板。
- 隔离预览保留了原来 mock 的本地图片加载 warning；它们与本次图标无关，不能据此认为新 SVG 外链失败，因为两份 SVG 全内联。
- 生产 `webroot/index.html` 的 SHA-256 仍为 `C5A496692373EFB33514A20AF11C8632CEC59FE23AB9E0A87EAB79496B3EBE96`（核对时未改生产文件）。

## 文件

- [page-top-compare-v1.png](page-top-compare-v1.png)：给用户看的对比板，1232×1024。
- [hyperlink-previews/after.html](hyperlink-previews/after.html)：隔离后的完整顶部预览（复制自测试 fixture，最后一段覆盖样式必须位于最后一个 `</style>` 之后）。
- [hyperlink-previews/before.html](hyperlink-previews/before.html)：同 fixture 的未改版本。
- [hyperlink-previews/hyperos-mark-draft.svg](hyperlink-previews/hyperos-mark-draft.svg)、[hyperlink-previews/hero-lens-draft.svg](hyperlink-previews/hero-lens-draft.svg)：两份独立 SVG 稿。
- `tmp/icon-redraw-preview/`：可再生的工作副本、渲染与合成脚本。

## 下一步

等用户看对比图确认是否采用、是否还要加大花标或降低镜头金蓝对比；接到确认后才合入生产，并重新跑页面验收。当前无需回滚，因为生产未动。
