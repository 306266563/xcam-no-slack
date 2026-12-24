# xcam 页首图标 v6 定稿：复古波普小相机 + A 镜头章

日期：2026-12-24

## 结果

- 主插画：`retro-camera.svg`，复古波普小相机。奶油机身 `#FFF0D2`、柿子橙顶盖 `#FF6B3D`、黄油黄 `#FFD45C` 快门与镜圈、茄紫墨线 `#271D33`、半调圆点与暖闪窗，右下角小 `x`。
- 顶栏徽记：`stamp-lens.svg`（四选一里的 A 镜头章）。外框茄紫，内底柿子橙，中间奶油与茄紫同心圆镜头。14px 显示。
- 已合入生产页 `webroot/index.html`。旧的星环/玻璃镜头 CSS 与 HTML 已移除；`.hyper-flower` 类名保留，现为 14px 镜头章 SVG。

## 文件

| 文件 | 内容 |
|---|---|
| `retro-camera.svg` | 主插画源文件，viewBox 0 0 220 220 |
| `stamp-lens.svg` | 顶栏镜头章源文件，viewBox 0 0 24 24 |
| `detail.png` / `detail.html` | 760×760 大图与页面 |
| `prod-hero-2x.png` | 合入后生产页实拍，1128×752（564×376 DPR2） |
| `after-retro.html` | 隔离夹具（顶栏仍为 x 印章版本，仅作过程存档） |
| `build_v6.py` / `stamp_options.py` | 生成脚本 |
| `merge_v6.py` | 生产页合并脚本，带哈希断言与备份 |
| `check_prod_v6.cjs` / `check_prod.log` | 564/375/360/320 四宽度布局验证结果 |

## 验证

- 四宽度均为 `artTag=svg`、`artInsideHero=true`、`oldLens=false`、`oldFlowerI=false`、`errors=[]`。
- 564 宽：art 188×188 @ (352,174.6)，badge 14×14 @ (29,27.1)，hero 516×236，hero-copy 与 art 无重叠。
- 375/360/320 宽：art 仍完全在 hero 内，尺寸依次 188、164、164；旧 `.hero-lens` 与花瓣 `<i>` 均不存在。
- 生产页实拍与已确认的 v6 夹具逐像素比较：整图差异（阈值 24）仅 0.4%，集中在顶栏徽记与文字抗锯齿。
- 生产页在 file:// 下无 console error、无 pageerror。

## 合入信息

- 合入前 `webroot/index.html` SHA256：`C5A496692373EFB33514A20AF11C8632CEC59FE23AB9E0A87EAB79496B3EBE96`
- 合入后 SHA256：`70C8B77BA1F24DA5A2A2981492B2B685463DC917DF2263017F8B363E7C3A601A`
- 合入前备份：`tmp/icon-redraw-v6/index.before-v6.html`
- 回滚：把备份复制回 `webroot/index.html` 即可；或 `git checkout -- webroot/index.html`（会连同其它未提交的 UI 改动一起丢弃，慎用）。

## 桌面交付

- `C:\Users\1\Desktop\xcam-ui-drafts\xcam-页首图标-v6-定稿-镜头章.png`（生产页实拍）
- `C:\Users\1\Desktop\xcam-ui-drafts\xcam-页首图标-v6-复古波普-大图.png`（760 大图）
- `C:\Users\1\Desktop\xcam-ui-drafts\xcam-v6-stamp-options.png`（四选一对比板）
