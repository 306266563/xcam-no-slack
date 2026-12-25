# WebUI 打磨第三批 PRD（2026-12-25）

状态：方案已获用户认可（“你看着弄吧”），主机交互、逻辑与多尺寸几何验收完成；不升版、不打包、不提交。

## 1. 问题

1. **切档是盲选**：点一下档位名就后台 apply，用户看不到会新增/变更/撤销哪些条目、当前 `RISK_LEVEL` 够不够、需不需要重启、哪些条目会被门控跳过。档位越多，误切和“点了没反应”的困惑越重。
2. **夜景页把“调校请求值”当成了唯一数字**：`#nt-m/#nt-y` 是本次 apply 要写入的抬升值（`0 = 不改`），不是本机 XML 的当前值。用户想先看当前 `mergenumber / y_nr_level` 再决定抬多少，现在没有入口。
3. **数值语义分散**：这两项在 UI、README、后端注释里应统一口径——当前值只读展示，调校值只抬高不降低，0 表示不改、不恢复厂商原值。

## 2. 目标与成功标准

| 项 | 成功标准（可验证） |
|---|---|
| 夜景当前值（只读） | 夜景弹层新增当前 XML 区块；打开弹层及切换范围时请求 `xcamctl webui night-live <scope>`；`all` 合并全部 camera id 和同族配置，主摄/超广角/长焦/前置按 `xc_cam_id_of_role` 解析后只统计该 id；分别显示 `mergenumber`、`y_nr_level` 的最小–最大范围和出现次数；无文件、无本机型段、无标签、角色解析失败分别有空状态；旧请求晚到不得覆盖新范围结果；只读，不写任何文件、不改 apply 参数 |
| 切档前差异预览 | 点击档位不再直接切换，先打开预览弹层并请求 `xcamctl webui profile-preview <target>`；后端按当前 `RISK_LEVEL`、当前开关与已启用增强档计算当前有效条目和目标有效条目，输出新增/变更/不再应用/被跳过计数、当前与目标所需风险、重启提示和最多 40 条明细；前端显示当前→目标、风险是否足够、门控跳过数、三块计数、明细和固定语义说明；无差异、同档重应用、预览失败都有明确文案，且预览失败不阻断切换；点“确认切换”才调用原 `pickNow`，取消不发任何 apply；快速切换预览对象时旧响应不得覆盖新对象 |
| 数值口径整理 | 夜景弹层的标题/说明/README 写明“当前 XML 值”和“本次调校值（0 = 不改）”的区别；说明写清属性类不再需要的条目会自动撤销，文件/温控/XML 历史改动不会随切档回退，完整回退用 `xcamctl rollback`；风险等级不因切档自动提高 |
| 回归与多尺寸 | 新增后端与前端自动化断言；在 390×844、360×640、844×390、深色、紧凑/大字体下预览与夜景新区块无横向溢出、不截断关键文案；旧 polish 114 项与 progress/switch/action/donate 回归保持通过 |

## 3. 范围

### 做

1. `system/bin/xcamctl` 新增只读命令：
   - `webui night-live [all|主摄|超广角|长焦|前置]`：用 `RS="<"` 的 awk 解析全部 `morpho_lowlight*.xml`，按 `<device name>` 与 `<camera id>` 归属统计两个标签；输出 `@XKV` 状态、范围、id、min/max/count。
   - `webui profile-preview <档位名>`：解析当前档位与目标档位（含 `base` 递归和固定顺序的已启用增强档），按现有门控（属性/XML/LIB + RISK_LEVEL）折叠重复身份，区分新增、值变更、不再应用、当前门控跳过，并给出风险需求与重启提示。
2. `webroot/index.html`：
   - 夜景视图新增 `#nt-live` 区块与加载/空态样式；`ntLoadLive()` 带序号防过期，打开夜景与切范围时触发，apply 成功后刷新；
   - 新增 `profilepreview` 统一弹层视图；`pick()` 改为打开预览，新增 `openProfilePreview()` / `renderProfilePreview()` 与确认/取消/错误处理；全部动态文案用 `esc()`。
3. 扩展 `test/webui-polish-check.py`（或新增同风格测试脚本），覆盖两组新功能与旧行为；做多尺寸截图回归。
4. 同步 README、STATE、本 PRD 验收结果、skill LEDGER。

### 明确不做

- 不改 `xc_apply_profile`、`xc_apply_enhancements`、`xc_webui_bg_apply`、属性 reconcile、备份/rollback 任何写入逻辑；预览不调用 apply。
- 不改变夜景 apply 的参数范围、上限（0–4 / 0–5）和“只抬不降”逻辑；当前值只读，不写回输入框。
- 切档时不自动调整 `RISK_LEVEL`、不自动开启 `ENABLE_XML/ENABLE_LIB/ENABLE_PROPS`、不自动重启。
- 不做“文件类不再应用条目”的自动回退（那是新的回滚策略，单独评估）；预览明确告知需 `xcamctl rollback`。
- 不做逐键“实际缺键/缺文件”探针（预览为声明级 + 当前门控级估算，实际以 apply 日志为准）。
- 不升版、不打包、不 commit/push、不加第三方依赖；仍为单文件 WebUI。

## 4. 限制条件

- Android 端只保证 POSIX sh 与 busybox/mksh awk 可用；不引入 Python/jq/bash 数组。
- 预览输出走现有 `@XKV` 协议（TAB 分列）；所有标签/键值走 `xc_webui_kv` 清洗，前端必须 `esc()`。
- 现有 `state.profile` 语义保留：`$XC_MODSTATE` 为空时回退 `xc_best_profile`。
- 预览只读，不能影响 `xc_webui_state` 缓存；两个新命令在 `xc_cmd_webui` 的 case 内白名单分发。
- 预览最多输出 40 条明细，超出用 `pd_more` 计数；单条 label 截断 180 字节内。
- 测试用 Python 标准库 + 真实 Edge headless；页面注入测试副本，不改交付文件；测试前备份原始文件到 `tmp/`。

## 5. 开发计划

1. 备份 `webroot/index.html`、`system/bin/xcamctl`、`test/webui-polish-check.py` 到 `tmp/`。
2. 先写 `night-live` 解析函数，用样例 XML 在 awk 下验证：单/多文件、多摄像头、specific scope、角色缺失、无标签、块内注释不误判。
3. 写 `profile-preview` 清单/折叠/差异 awk；用真实 `profiles/` 验证 representative 切换（safe-defaults→night-multiframe、→fast-camera、→perf-camera、→leica-m9、同档、不存在档位、safe 下被跳过项），核对计数与明细。
4. 改前端：夜景当前值区块与防竞态；预览弹层与流程；确保 `run` 完成回调可刷新夜景；保留统一弹层的关闭/Esc/焦点/滚动锁行为。
5. 扩展断言并跑旧回归；修失败。
6. 多尺寸/深色截图检查，修溢出与文案截断；生成预览图。
7. 更新 README、STATE、PRD 验收结果与 skill LEDGER；`git diff --check`。

## 6. 验收结果

2026-12-25，隔离工作区实测：

| 成功标准 | 结果与证据 |
|---|---|
| 夜景当前值（只读） | `test/webui-batch3-backend.py` 61 项：覆盖单/多文件、camera id 归属、角色范围、缺失/坏范围/无标签、块内注释不误判、只读无残留；`test/webui-batch3-check.py` 50 项：打开加载、成功双指标、切范围、旧回包不覆盖、空/错态、apply 后刷新与输入框保持 0。 |
| 切档前差异预览 | 后端同套 61 项覆盖 base 递归、固定增强顺序、门控/重复折叠、计数与 40 条上限、非法/不存在档位、零写副作用；前端 50 项覆盖加载、富数据、同档、确认调用原流程、取消零 apply、失败仍可切、超时、关闭后迟到回包、快速切目标竞态。 |
| 数值口径整理 | 弹层标题为「当前 XML 值 / 本机实际配置 · 只读」；下方明确「本次调校值 · 0 = 不改，不是当前值」与只抬不降、成功刷新；预览固定说明属性自动撤销、文件/温控/XML 不回退、完整回退 `xcamctl rollback`、切档不自动提风险/开开关/重启。README 7.5 同步。 |
| 回归与多尺寸 | `webui-batch3-backend.py` **61**、`webui-batch3-check.py` **50** 全过；`webui-polish-check.py` 原 114 项保留并补 2 项共 **116**、`webui-action-check.py` 适应预览确认后 **25**、progress **67** / switch **30** / donate **25** 全过。`tmp/batch3-metrics.json` 10 场景 0 失败、横向溢出 0、每轮预览 48 / 夜景 25 个节点无越界或裁剪；15 张 @2x PNG 与六联预览 `project-docs/shots/webui-polish-batch3/preview-webui-polish-batch3.png`。 |

**范围与限制**：改动限于两个只读命令、WebUI、测试与文档；没有改 apply / reconcile / 回滚 / 夜景写入，没有升版、打包或提交。未做真机相机验收；本机视觉后端不可用，多尺寸结论来自真实 Edge 的交互、计算样式与几何，不是模型目视判断。按本 PRD 未跑全量发布门禁与打包。
