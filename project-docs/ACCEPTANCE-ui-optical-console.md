# 验收记录：WebUI v2「HyperOS 4 · 光学调校台」

日期：2026-12-23 · 对应 [PRD](PRD-ui-optical-console.md) · 状态：**实现完成，主机夹具自动化验收通过；真机流畅度待实机验收。**

## 1. 交付范围

- 生产代码：`webroot/index.html`（内联样式与脚本同文件交付；保留原后端协议、接口和重要业务属性）。
- 测试维护：`test/webui-donate-check.py` 的入口色断言由 `--accent` 更新为可读的 `--primary`，未放宽行为断言。
- 未触碰工作区已有无关改动：`system/bin/xcam_common.sh`、`test/test-lut.sh`。未创建提交。
- 自测与证据位于 `tmp/`：`ui-v2-interactions-result.txt`、`shots/audit-cdp.json`、`shots/png/`、`ui-v2-contrast-result.txt`、`ui-v2-perf.json`。

## 2. 实现结果

| PRD 验收项 | 交付与依据 |
|---|---|
| 层级与信息归属 | 首页是镜片主视觉、仪表带与整行入口；配置页只放常用控制和功能开关；设置页只放外观、诊断、帮助、关于/捐赠；成片调色在首页进入；档位/风险、多帧/降噪、外观、诊断、帮助、设备与成片均为统一 bottom sheet；无孤岛控件。 |
| 组件观感 | 深浅两套表面、文字、描边、阴影、圆角与动效令牌；玻璃感仅在底栏、弹层和浮层，浅色主题禁用玻璃时有实色回退。12 组夹具、2 个视口共 24 张真实浏览器截图，截图在入场动画结束后拍摄。 |
| 弹层动效 | 共用 `openSheet/closeSheet/finishSheetClose`；入场 420ms 且期间遮罩不吃指针；普通关闭先播缩短反向动画约 200ms，拖拽关闭约 230ms，结束后才 hidden。Esc、关闭键、遮罩一致关闭并原路归还焦点。 |
| 拖拽 | 仅 `.sheet-grip` 44px 把手启动；向下有效、向上不回弹位移；32px 慢拖回弹 360ms；快速轻甩或慢拖超过 96px 收起；回弹与收起不冲突；reduced-motion 不启用位移。 |
| 滚动与焦点 | 打开锁根页面滚动并保留原位置；遮罩滚轮不穿透，sheet body 独立滚动；背景 inert，Tab/Shift+Tab 圈定回环；关闭解锁并恢复触发元素与原滚动位置。 |
| 触控目标 | 首页/设置/配置/捐赠层及 7 个 sheet 内按钮、输入、步进器、分段、开关逐个测量 `offsetWidth/offsetHeight`，全部 ≥44px；步进器按钮为 44×44。 |
| 键盘焦点 | 步进器数字输入保留 2px `--accent` 的 `:focus-visible` 外轮廓、2px 外偏移及浅强调底；新增真实计算样式断言，不再被 `.num:focus` 的 `outline:none` 覆盖。Tab/Shift+Tab 圈定和原路归还焦点由交互回归验证。 |
| 小屏与长内容 | 320×640、390×844 全部场景 `small=0`、`textOverflow=0`，文档 `scrollWidth == viewport`，弹层无内容横向溢出；矮视口可上下滚动到全部内容。 |
| 减弱动效 | `prefers-reduced-motion` 下无 entering/leaving 位移淡出，开关同步，不启用拖拽，不丢焦点。 |
| 业务不回归 | 动作、开关并发/回滚、数值步进、主题/紧凑/底栏持久化、LUT、捐赠、诊断均通过真实无头 Edge 回归；业务状态协议未改。 |

### 验收中发现并修复的真实缺陷

1. `.sheet-grip` pointerdown 写入 inline `--drag-y` 后，回弹 360ms 清理 `.settling` 会使基类 `sheetUp` 动画重播，面板回落到入场下方，下一次指针操作命中底层页面。补丁：增加 `.sheet-panel.settled{animation:none!important}`，在拖拽/回弹期间保持 `settled`，打开、关闭与收尾统一清理。
2. 分段滑片在入场缩放入场期间使用 `getBoundingClientRect()`，可能量到缩放中的宽度。补丁：`paintInk(seg)` 改用布局盒 `seg.clientWidth`、`btn.offsetLeft/offsetWidth`；测量不随 transform 漂移。
3. 多帧/降噪步进按钮宽 42px，不满足 44px。补丁：`.stepper .num` 固定 44×44。
4. 验收焦点环时发现 `.stepper .num:focus{outline:none}` 的选择器优先级高于通用的 `.num:focus-visible`，数字输入聚焦时只有很淡的背景色。补丁：增加同权且靠后的 `.stepper .num:focus-visible{outline:2px solid var(--accent);outline-offset:2px}`；测试先建夹具、启用焦点仿真，再读取活动输入的真实 `:focus-visible`、outline 样式/宽度/偏移/颜色及背景。连续两次全量交互复跑均通过。

## 3. 自动化结果

### 3.1 真机级 CDP 交互（`tmp/cdp-v2-interactions.mjs`）

**59 / 59 PASS**，最终日志 `tmp/ui-v2-interactions-result.txt`。覆盖：桥数据首屏、三页真实指针拖切、所有入口及摘要、统一 sheet 初始状态、Tab 回环与还原焦点、主题/紧凑/贴底持久化、多帧与降噪夹紧/坏输入恢复/提交收敛、只读设备字段、帮助默认展开、全部触控目标、入场防误触、反向关闭动画、步进器真实键盘焦点环、慢拖回弹/向上/远距/快甩、背景滚动锁与遮罩滚轮、Esc 解锁、reduced-motion。普通关闭测试以 `requestAnimationFrame` 轮询到实际出现半透明进度，再采样焦点与背景锁定，避免固定 90ms 采样在慢宿主上误判。

### 3.2 旧业务回归（无头 Edge）

| 套件 | 通过数 |
|---|---:|
| `test/webui-action-check.py` | 22 / 22 |
| `test/webui-switch-check.py` | 30 / 30 |
| `test/webui-progress-check.py`（390×844） | 65 / 65 |
| `test/webui-donate-check.py` | 25 / 25 |
| 合计 | **142 / 142** |

连同新增交互，共 **201 / 201** 条具名断言通过。

### 3.3 截图与布局审计（`tmp/cdp-ui.mjs`）

- 12 场景：home-light/home-dark、config-light、settings-light、sheet-device、sheet-lut、sheet-profile/sheet-profile-dark、sheet-night、sheet-appearance、sheet-diag、sheet-help。每场景 320×640 与 390×844，共 24 PNG；尺寸逐一核对且非空；总览 `tmp/shots/png/overview-390x844.png`、`overview-320x640.png`。
- 390×844：所有场景 `overlaps=0`、`textOverflow=0`、`small=0`，文档无横向溢出。
- 320×640：全部 sheet `overlaps=0`。三张主页面初始视口因悬浮底栏浮在正文之上，有 1–2 处正文与底栏重叠；三页均可滚动，滚到底 `overlaps=0`，说明正文与底部操作可通过滚动完整避让，不是被永久遮挡。24 个场景滚到底均 `overlaps=0`。
- 自动审计列出的 `.hero`、`.lut-visual`、`.profile-hero` 内部 `scrollWidth>clientWidth` 仅来自 `overflow:hidden` 裁切的装饰光晕，不是可读文本或控件；所有叶级文本均未被裁切，文档宽度始终等于视口。

### 3.4 对比度（`tmp/ui-v2-contrast.py`）

对两套主题的实色文字/表面令牌组合共 **62 对全部 ≥4.5:1**。最低值：浅色 `--accent-ink` on `--card2` **4.69**；浅色 `--sub` on `--card2` **4.97**；浅底白字 on `--primary` **5.43**；深底白字 on `--primary` **4.80**。正文在浅底最低 15.87、深底最低 12.82。半透明底、渐变主视觉和纯装饰图形不在数值矩阵内，由截图与交互验收覆盖，不把本表当作半透明层的实测结果。

焦点环由键盘焦点落位、Tab/Shift+Tab 回环及关闭后原路归还的交互回归覆盖；样式为 `:focus-visible` 的 2px `--accent` outline、offset 2px。与五种实色表面组合共 **10 对全部 ≥3.0:1**（非文本对比度）：浅色最低 **3.21**，深色最低 **4.36**。步进器输入另外实测匹配 `:focus-visible`，计算样式为 `solid 2px rgb(52, 130, 255)`、offset 2px。

### 3.5 主机性能趋势（`tmp/cdp-perf.mjs` → `tmp/ui-v2-perf.json`）

环境：390×844、隔离无头 Edge、`--disable-gpu`、夹具 `home-dark.html`。**仅是主机软件渲染趋势，不是真机帧率或流畅度实测。**

| 区间 | Layout | UpdateLayoutTree/RecalcStyle | Paint | RasterTask |
|---|---:|---:|---:|---:|
| 首屏入场完成后静置约 2s | **0** | **0** | **0** | **0**（该区间未录制到重栅格化事件） |
| 切设置 → 开外观 → 切深 → 切浅 → 开紧凑 → 关弹层，约 3.2s | 10 次，总 141.85ms，最大 70.68ms | 11 次，总 17.57ms，最大 5.14ms | 10 次，总 4.90ms，最大 1.00ms | 76 次，总 226.11ms，最大 10.14ms |

静置期 `LayoutCount=0`、`RecalcStyleCount=0`、`ScriptDuration≈0`，未出现持续布局、重绘或脚本轮询；交互结束 `theme=light, compact=on, sheet=null`，无遗留遮罩。玻璃只用于静态浮层，动画走 transform/opacity；仍须在目标机 Android WebView 实机观察滚轮、拖拽和开关动画帧率后再签真机流畅度。

## 4. 复跑入口

在 `xcam-camera/` 下执行（`node` 用本机可用的 Node 18+ 或 DSH bundled node）：

```powershell
node tmp/cdp-v2-interactions.mjs
node tmp/cdp-ui.mjs --sizes 320x640,390x844 --screenshots
python -X utf8 tmp/ui-v2-contrast.py
node tmp/cdp-perf.mjs
python -X utf8 test/webui-action-check.py
python -X utf8 test/webui-switch-check.py
python -X utf8 test/webui-progress-check.py
python -X utf8 test/webui-donate-check.py
```

## 5. 待实机确认

- 真机 Android WebView 下玻璃层滚轮/拖拽的帧节奏与 GPU 占用；本记录不将主机软件渲染数据冒充实机结果。
- 视觉气质以现有 24 张夹具截图为验收基线；当前会话视觉转述后端不可用，未用模型观感替代像素审计、真实交互与布局/对比度测量。
