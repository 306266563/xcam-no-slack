# PRD：WebUI 打磨四件套 —— 操作记录 / 开关搜索 / 诊断摘要复制 / 检查更新

日期：2026-12-25
状态：用户已批准（「那你做吧」「继续」），执行记录见文末。
基线：v1.8.10 本地构建（未提交、未发布）

## 一、问题与现状

WebUI 三页 + 统一底部弹层已经完整，这次是用户问「还有什么可以增加、优化、打磨的」，由本鱼提出候选清单后用户批准。挑出来的是纯前端、零运行风险的一组：

1. **没有操作历史**：`webroot/index.html` 的 `render()` 只写一行 `#lastlog`（`state.last`），任务失败原因只在 toast 里出现 2.6 秒就消失；`#tasks` 里的胶囊也只显示进行中的任务。用户想知道「刚才那下点成了没有 / 报什么错」得凭记忆。
2. **18 个开关只能滚动找**：`#switches` 按「立即生效 / 重启后生效」两组渲染，没有搜索框，也没有匹配计数。
3. **诊断摘要不好拿**：`#diagnote` 成功后只显示诊断包路径，要给群友或作者贴环境信息，只能自己手抄。
4. **页面不提示有没有新版**：`#aboutkv` 只显示当前 `state.version`，`update.json` 已经在仓库根目录里维护，但 WebUI 不读它。

## 二、目标与成功标准

1. **操作记录**
   - 每次用户动作（切档、风险等级、夜景应用、开关/推荐、启用模块、生成诊断包、M9/M3 调色）完成后记一条：时间（HH:MM）、名称、成功/失败、耗时（秒）；失败带错误原文（截断 300 字）。
   - 只存在本机浏览器 localStorage（键 `xcam.history`），最多 30 条，刷新页面后仍在；首页卡片显示最近 8 条。
   - 「清空」必须点两次（3 秒内）才生效，防止误触。
2. **开关搜索**
   - 输入即过滤，按名称、键名、生效时机三处字段做不区分大小写的子串匹配。
   - 有匹配时隐藏不含匹配的组；无匹配时显示「没有匹配的开关」，并显示「匹配 N / M 项」计数。
   - 清空输入后恢复全部显示；静默刷新重建开关 DOM 后过滤条件不丢。
3. **诊断摘要复制**
   - 诊断弹层新增「复制诊断摘要」按钮：把版本、机型/代号、平台/芯片、Android/HyperOS、相机包名与版本、HAL 指纹、档位/风险/运行状态、最近一次诊断包路径拼成多行文本复制到剪贴板。
   - 优先 `navigator.clipboard.writeText`，失败回退 `textarea + execCommand("copy")`，再失败给可读提示。
4. **检查更新**
   - 设置页「关于」卡片新增「检查更新」按钮与状态行；点击后 GET 仓库根目录 `update.json`，把远端 `version` 与当前 `state.version` 按 `主.次.修订` 比较。
   - 三种结果：发现新版本（提示到 GitHub Releases 下载）/ 已是最新版本 / 检查失败（网络不可用或访问不了 GitHub）。
   - 8 秒超时，按钮防连点；失败只更新状态行，不弹错误弹窗。

## 三、范围

**做**：以上四项，全部在 `webroot/index.html` 内完成（CSS、HTML、JS），加一份新的真实浏览器测试 `test/webui-polish-check.py`。

**不做**：
- 「切档/方案前显示改动清单」——需要后端给出每个 profile 与当前开关的差异数据，`xcamctl webui state` 目前只有 `profile_item` 的名字/描述/风险，没有逐开关差异；做不了就不做，留待后端补齐后另开 PRD。
- 不碰 `system/bin/*`、不碰成像参数、不动 `XCamWebUI` 壳。
- 不升版本号、不打包、不提交、不推送、不发 Release——v1.8.10 等真机确认秒数后再正式发，这一批改动等发版后再决定进哪个版本。

## 四、限制条件

- 单文件 `webroot/index.html`，不引外部 JS/CSS。
- 现有 `test/webui-action-check.py`、`webui-switch-check.py`、`webui-progress-check.py`、`webui-donate-check.py` 必须全绿；改动不能改变现有元素 id、文案或任务胶囊行为。
- 历史记录与诊断摘要只包含页面已经展示的 `state` 字段，不读取任何新的系统文件；localStorage 读写全程 try/catch（file:// 或 WebView 禁用本地存储时静默降级）。
- 检查更新只发一个 GET 请求；不自动下载、不自动跳转。
- 所有用户输入（搜索词）只用于本地字符串匹配，回显前经 `esc()`。

## 五、开发计划

1. 第二个 `<style>` 末尾追加：操作记录卡、搜索框、更新按钮行的样式。
2. 首页「运行状态」卡之后新增「最近操作」卡：`#histcard` / `#histlist` / `#hist-clear`（位置后经用户反馈调整到「工具与档案」之后，见七、执行记录「位置调整」）。
3. 配置页「选项开关」卡：`<h2>` 后插入 `#sw-search`、`#sw-count`、`#sw-empty`；渲染每行时写入 `data-search`；新增 `swFilterApply()`，在 `render()` 重建开关后调用。
4. 诊断弹层：`#diag` 按钮下方新增 `#diagcopy` 按钮。
5. 设置页「关于」卡：说明文字后新增 `#updcheck` 与 `#updnote`。
6. JS：`histLoad/histAdd/histRender/histLabelOf`、`swFilterApply`、`diagSummaryText/copyText`、更新检查逻辑；在 `ensureEnabled`、`run`、`swDispatch`、`diag`、`runLut` 五个 finish 点写入 `histAdd`；诊断成功时记 `lastDiagPath`。
7. 新测试 `test/webui-polish-check.py`（沿用 progress-check 的 Edge headless + mock 桥模式），覆盖四项功能的成功/失败/边界；跑现有四个 webui 测试回归。

## 六、验收

- 新测试断言全部 PASS。
- 现有四个 webui-*-check.py 全部 PASS。
- 390 宽与 360 宽下无横向溢出（测试中断言 `document.documentElement.scrollWidth <= innerWidth`）。

## 七、执行记录

（2026-12-25 完成）

- **范围**：四项全部落地——操作记录、开关搜索过滤、诊断摘要一键复制、检查更新。第五项「切档前改动预览」**不做**：`xcamctl webui state` 只给 `profile_item` 的 name/desc/risk，没有逐开关差异数据，前端无从计算；要做需先扩展 state 协议，超出纯前端范围。
- **未做**：不升版本、不打包、不提交、不发布；仅改工作区。
- **改动文件**：
  - `webroot/index.html`：332579 → 345520 字符，一次性补丁脚本 `tmp/patch_polish.py`（每个锚点先断言唯一命中再替换）。
  - `test/webui-polish-check.py`：新增，Edge headless + mock 桥，58 项断言。
  - `test/run-gates.ps1`：登记新门禁「WebUI打磨」（第 36 道门，`NewGate` 与 `checkPaths` 两处）；脚本 PowerShell AST 解析 0 错误。
- **验收结果**：
  - `webui-polish-check.py`：**PASS ALL 58 assertions**（390x844）。
  - 旧回归：`webui-progress-check.py` 67 项、`webui-switch-check.py` 30 项、`webui-action-check.py` 22 项、`webui-donate-check.py` 25 项，全部通过。
  - 全量 `run-gates.ps1` 未跑（留给发布流程统一跑）。
- **实现要点**：
  - 操作记录存 `localStorage["xcam.history"]`，最多 30 条、首页显示 8 条，时间 HH:MM + 耗时，成功/失败徽标，失败记错误原文；清空需二次点击确认（3 秒窗口）。写入点：`ensureEnabled`、`run`、`swDispatch`、`diag`、`runLut`。
  - 开关搜索对 `data-search = desc + key + when` 做不区分大小写子串匹配；分组 `.count` 在过滤时显示「命中 / 组内总数」，`#sw-count` 显示「匹配 N / M 项」，无结果显示空态；`render()` 重建开关后重新应用过滤。
  - 诊断摘要只拼接页面已展示的 state 字段 + 最近一次诊断包路径，不读新文件；复制优先 Clipboard API，失败回退 textarea + execCommand。
  - 检查更新：单个 GET `update.json`（`cache:"no-store"`, `credentials:"omit"`, 8 秒超时），按 `major*1e6+minor*1000+patch` 比较版本；有新版本只提示去 Releases 下载，不下载不跳转。
- **测试踩坑**：
  - mock 桥必须**早于页面主脚本**安装（`BOOT_JS` 插在第一个 `<script>` 之前），否则页面初始化同步发 `state` 时 `APatch` 未挂载，pending 永远为空；原 progress 测试没暴露这一点是因为它在 mock 装好后才点按钮。
  - mock 数据里开关的 `when` 必须精确等于「重启后生效」，否则分组只建 1 个 `.sw-group`。
  - 分组内行顺序按分组归类（now 组在前），不按 STATE 文本顺序；断言用 `some` 查而不是按下标取行。
- **位置调整（2026-12-25，用户反馈「放在这块有点突兀」）**：
  - 原首页顺序 hero → 运行状态 → **最近操作** → 工具与档案；日志卡夹在状态与工具入口中间，打断了「状态 → 工具」的连续流。
  - 改为 hero → 运行状态 → 工具与档案 → **最近操作**（`#page-home` 末尾）。只动 DOM 顺序，CSS/JS 未改；备份 `tmp/index.before-hist-move.html`。
  - 测试：`webui-polish-check.py` 增一条「最近操作卡排在首页末尾（工具与档案之后）」，**59 项全过**；旧回归 progress 67 / switch 30 / action 22 / donate 25 全过。滚到底几何：运行状态 80–186、工具与档案 198–424、最近操作 436–704、tabbar 764–830，卡片完整可见不挡。
  - 预览：`tmp/polish-shots.mjs`（CDP 驱动真实 Edge）重截四场景 → `project-docs/shots/webui-polish/01-home-recent.png` ~ `04-settings-about.png`（780×1688），Pillow 拼成 `preview-panel.png`（1724×1084）。

- **夜景默认值与刻度修正（2026-12-25，用户反馈）**：
  - 问题：① 夜景多帧 / 降噪步进器初始显示 2 / 3，用户要求默认 0，「后面有需要再自己开吧」；② 降噪轨道画了 6 格却只有 1~5 能点亮（`paintNightSteps` 按 `i < v` 逐格点亮，值 5 时第 6 格永远不亮），用户反馈「箭头所指之处多了一个，只能开五档，却出现了6个标」。
  - 成功标准：state 缺省或 `nm`/`nr` 为 0 时两值都显示 0；0 表示不改（保持厂商原值）；多帧轨道 4 格对应 1~4 帧，降噪轨道 5 格对应 1~5 级；v=0 全灭、v=max 全亮且不越界；0/0 提交发 `tune 0 0 all` 并成功提示。
  - 范围：只改 `webroot/index.html` 夜景弹层的文案、初值与 JS 兜底（`paintNightSteps` / `syncNightMeta` / `render` / 步进 / apply）和 `test/webui-polish-check.py`；后端不改：`xcamctl webui state` 原本就默认 `NIGHT_MERGENUMBER=0` / `NIGHT_NR_LEVEL=0` / `NIGHT_SCOPE=all`，`tune` 接受 0，`xc_patch_xml_floor` 对 0 是 no-op。不做：不撤销已写入 XML 的非零下限（回滚由 `xcamctl rollback` 负责）；不改其他面板。
  - 限制：0 只表示本次不再抬高；之前已应用到厂商 XML 的非零帧数/降噪不会被 0 降回来（只抬高不降低是后端既有语义）。
  - 实现：`#nt-m` `min 1→0`、`value 2→0`；`#nt-y` `value 3→0`；两条 `.step-track` 静态 class 去掉 `lit`/`current`；`#nt-y` 轨道 `<i>` 6→5；文案「0 = 不改（保持厂商原值）；1 ~ 4 帧…」「…；1 ~ 5 级…」，降噪左标 `1 · 保留细节`，`#nt-note` 补「0 表示不改」，`#nightSummary` 初值 `多帧 0 帧 · 降噪 0 · 全部`。JS 兜底 2/3 全改 0；apply 的 `m` 下限 1→0；`nightDisplayValue($("nt-m"), parseInt(state.nm,10) || 2)` 改为 `nightDisplayValue($("nt-m"), 0)`（否则 `state.nm=0` 被 `|| 2` 吃掉）。
  - 验证：`webui-polish-check.py` **69 项全过**（原 59 + 夜景 10 条：默认 0/0、轨道全灭、多帧 4 格/降噪 5 格、+ 从 0→1 只亮第 1 格、− 从 1→0 全灭、降噪 5 级 5 格全亮且 current=4、改回 0 恢复、0/0 发 `tune 0 0 all` 并成功）；旧回归 progress 67 / action 22 / switch 30 / donate 25 全过。
  - 备份与补丁：`tmp/index.before-night-defaults.html`、`tmp/webui-polish-check.before-night-defaults.py`；`tmp/patch-night-defaults.py`、`tmp/patch-night-test.py`；`webroot/index.html` 现 348811 字符（CRLF 3441 行）。
  - 预览：`tmp/night-shots.mjs`（真实 Edge headless CDP + mock 桥）→ `project-docs/shots/webui-night-defaults/01-night-default.png`、`02-night-default-lower.png`、`03-night-max-lower.png`、`04-night-max-top.png`（780×1688@2x，390×844），Pillow 拼 `preview-panel.png`（904×1150，2 联：默认 0/0 全灭、拉满 4/5 全亮）。几何：默认 scrollTop 0 时 nt-m 294–338、nt-y 447–491、作用范围 644–694、按钮 727–775；滚到底 45 后备注 740–813 完整可见；DOM 记录默认 `nt-m pips=4 lit=0 current=0`、`nt-y pips=5 lit=0 current=0`，拉满 `4/4/1` 与 `5/5/1`。
