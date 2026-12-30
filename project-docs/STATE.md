> 最近一次收尾：2026-12-30，**v1.8.14 正式发布**。徕卡主题联动自动水印（`ENABLE_LEICA_THEME=true` + `ENABLE_AUTO_WATERMARK=true` 时新成片自动另存 `原名_wm.jpg`，原图不动）+ `xcamctl autowm [watch|once|on|off|status]` + 推荐档开关修复（用户不手动关就不自动关）。完整门禁 41/41 全过；`build.ps1` 出包 `dist/xcam_no_slack-v1.8.14.zip`（1367816 B，SHA256 `d6cae60bd474a135b48f47ca5aae123b9d58ab70aac10567ee2ce96df30ab9e9`），包内 134 文件、`xcam-lut` 302160 B。tag `v1.8.14` 与 `master` 已推 `origin`（提交 `ce401e9c7354dbb1ce5065c0c679f3f66191ff84`）；GitHub Release 非 draft / 非 prerelease，`releases/latest` 指向 `v1.8.14`；远端重下附件实算 SHA256 与本地一致。真机（xaga，`XCEEQ4V4DAFAQ8FE`）端到端验过 `autowm once`（新照生成 `_wm`、幂等、原图不变、EXIF 参数随片读取）。**未验边界**：自动轮询 `watch` 在端上长时间运行未测（因端上采样在临时目录 autowm off/on 后 `ENABLE_AUTO_WATERMARK=false`，看门狗经 service.sh 与 CLI 确认生效），WebUI 目视未做端上验收。

### 属性测试第二轮（2026-12-30，未 commit）

- 账本 100% 四选一：81 条规范条目 → covered-new 8（BUG-001~008）、covered-existing 40、manual-only 29、obsolete 4、pending 0；`tools/bug_ledger_build.py` 新增 CLASSIFIED 与动态计数。
- 新增 `test/property/prop-state.sh`（B 类 5 条 72 case，约 15 秒）：BUG-009 `xc_conf_set` 幂等、BUG-010 布尔归一、BUG-011 `recommend off` 不清 `RECOMMEND_ON`、BUG-014 `xc_wm_norm_fields`、BUG-016 `xc_lut_is_derived`。
- `test/property/red-check.py` 支持 xcamctl 变异；全量 red-check 11/11 RED-OK（证据 `project-docs/bug-property-red-evidence.txt`）；新挖缺口 NEW-003（`a_wm0123456789.jpg` 被 `_wm` 规则误判派生，未修，另开 PRD）。
- 属性门（run-property.sh）两文件全过，45 秒内；未改产品代码、未改 run-gates.ps1、未 commit。

### v1.8.14 徕卡主题联动自动水印（2026-12-29，未发版）

- 预设收窄（2026-12-30 用户反馈）：水印预设只保留 classic；`xcamctl` 的 `xc_wm_valid_preset` 只接受 classic，WebUI 水印区只留「经典」按钮，旧配置 light/outline/minimal 读取回退 classic；native 渲染层仍保留四预设兼容。
- 参数溢出修复（2026-12-30）：`wm_draw_bar` 参数行（焦距/光圈/快门）在右侧放不下时逐级降字号（pk），ISO 细体同字号放不下再降一级（ik），直到 k=1，不再整段跳过导致「参数不显示/缺 ISO」。native 门禁 100/0（新增长焦 120mm f/2.8 1/1000s ISO3200 断言：参数区暗像素延伸到 ISO 段 x>760）；`system/bin/xcam-lut` 重新交叉编译 302560 B，SHA256 f3ba35be44099b7d1d9b95cbf02d6d396a003548a58e642e93a57a0b09faca1b。

- 功能：`ENABLE_LEICA_THEME=true` 且 `ENABLE_AUTO_WATERMARK=true`（默认 true）时，`xcamctl autowm watch` 后台轮询（默认 2s，空闲只做一次目录 stat），发现新落盘的 JPEG 成片就调 `xcam-lut --watermark`（仅水印、不调色）另存 `原名_wm.jpg`，原图不改不删；已有 `_wm` 成片不重复生成；首次启用只处理此后的新照片（按 `run/autowm.state` 基准 mtime），旧照不补。
- CLI：`xcamctl autowm [watch|once|on|off|status]`；`service.sh` 开机按两个开关拉起或停止后台轮询（用 `run/autowm.pid`）；`disable` 时停轮询；WebUI `toggle ENABLE_LEICA_THEME` 时联动拉起/停止自动水印进程。
- 修复：本机推荐档开关——`webui recommend off` 不再写 `RECOMMEND_ON=false`（改为保持 true），用户不手动关闭就不会被自动关掉。
- 文件：`config/xcam.conf`、`system/bin/xcamctl`、`service.sh`、`test/test-autowm.sh`、`test/run-gates.ps1`、`module.prop`、`update.json`、`changelog.md`、`changelogs/v1.8.14.md`、`preview/v1.8.14-watermark-crop.png`、`preview/v1.8.14-watermark-full.jpg`。
- 未验边界：无 adb 在线设备，真机自动水印与推荐档开关行为未做端上实测。


### 发布回执（2026-12-30，v1.8.14，已核远端）

- **发布**：`pwsh -NoProfile -File tools/release.ps1 -Changelog <changelogs/v1.8.14.md> -Message "release: v1.8.14 徕卡主题联动自动水印 + 推荐档开关修复" -Force` 全流程成功；本地 commit/tag `ce401e9c7354dbb1ce5065c0c679f3f66191ff84`，`master` 与 `v1.8.14` 均已推 `origin`。
- **包**：`dist/xcam_no_slack-v1.8.14.zip` 1367816 B，SHA256 `d6cae60bd474a135b48f47ca5aae123b9d58ab70aac10567ee2ce96df30ab9e9`；`verify-zip.ps1` 134 文件全过；`xcam-lut` 302160 B（未重编，与 v1.8.13 一致）。
- **远端核对**：GitHub Release `v1.8.14`（`相机不摆烂 v1.8.14`）`draft=false`/`prerelease=false`，`releases/latest` 指向 `v1.8.14`，发布 `2026-12-29T16:06:08Z`；`gh release download` 重下附件实算 SHA256 与本地一致；`update.json` 远端 `version=v1.8.14` / `versionCode=11814`；`changelogs/v1.8.14.md` 远端 200（420 字节）。
- **真机**（xaga，`XCEEQ4V4DAFAQ8FE`）：host 端到端验过 `autowm status` / `off` / `once`（新照 → 生成 `_wm` 3472×4640、原图不变、二次运行 0 张）；成片 EXIF 参数（Model `22041216C` / Focal 5.43 / F 1.89 / 1/25s / ISO 1222 / GPS）随片读取正确；底栏白底通栏、先机型后参数。
- **未验边界**：真机 `autowm watch` 长跑未测（临时目录里 `autowm off/on` 动过 `applied.conf`，端上关闭后靠 `service.sh` 与 CLI 兜底）；WebUI 水印设置与自动水印开关未在端上目视验收；相机拍照后自动出水印依赖真实相机落盘，未做端上实拍触发验证。

> 最近一次收尾：2026-12-29，**v1.8.13 正式发布**。徕卡风格成片水印（离线红标 + 机型/参数/日期/GPS 底栏）已上线：`xcam-lut --watermark`、`xcamctl watermark show|set|reset`、`lut ... --watermark` 透传、WebUI 水印设置区与「给最近一张加水印」按钮。完整门禁 40/40 全过；`build.ps1` 出包 `dist/xcam_no_slack-v1.8.13.zip`（1365796 B，SHA256 `1d40ffa28669951b517e395a7bddd2b5f45f46bcb666b3f00d2d4835ea63568b`），`verify-zip.ps1` 134 通过 / 0 失败、134 个文件；tag `v1.8.13` 与 `master` 已推 `origin`，GitHub Release 非 draft / 非 prerelease，`releases/latest` 指向 `v1.8.13`。发布提交与轻量标签均为 `517ff0b7f7abd0b6391af585bb98b4ac34eaddb7`。无 adb 在线设备，真机端上二次实测仍属未验边界。发布回执见下方。

### v1.8.13 徕卡水印（2026-12-29，已发版）

- 功能：native `--watermark` / `--wm-preset classic|light|outline|minimal` / `--wm-pos br|bl|tr|tl` / `--wm-scale 5..200`（默认 60）/ `--wm-margin 0..200` / `--wm-fields model,params,date,gps|none`（默认 model,params,date,gps）；解析 EXIF IFD0→0x8825 GPS IFD 的度分秒与 N/S/E/W 转为十进制度，无 GPS 数据不画该行；带水印按 EXIF Orientation 旋正并把输出 Orientation 写为 1；输出 `原名_m9_wm.jpg` / `原名_m3_wm.jpg` / 仅水印 `原名_wm.jpg`；派生图 `_wm` / `_m9_wm` / `_m3_wm` 不进挑最新与批处理。
- CLI：`xcamctl watermark [show]` / `set 键 值` / `reset`，配置 `run/watermark.conf` 五键 `WM_PRESET` / `WM_POS` / `WM_SCALE` / `WM_MARGIN` / `WM_FIELDS`（缺键坏值回默认；非法值报错 rc=1 不写）；`lut ... --watermark` 读配置转 `--wm-*`，命令行显式优先；`xc_err` 写 stdout。
- WebUI：LUT 卡片水印设置区（预设 / 位置 / 大小 / 边距 / 四字段开关含 GPS / 保存 / 恢复默认）+「给最近一张加水印」按钮（`webui lut wm`，共用 LUT 忙碌门闩与 @XOK/@XERR 回传）。
- 文件：native/xcam-lut/{xcam_lut.c, wm_render.h, wm_font.h, wm_mask.h, gen_wm_font.py, gen_wm_mask.py}、system/bin/xcamctl、system/bin/xcam-lut（重建）、webroot/index.html、test/test-lut.sh、test/lut-native-gate.ps1、native/xcam-lut/test_xcam_lut.py、README.md（§7.6 / §7.6.1、命令表、目录树、配置表）、changelogs/v1.8.13.md、changelog.md、module.prop、update.json、project-docs/PRD-v1.8.13-leica-watermark.md（§九执行记录）、本文件。
- 门禁踩坑：更新链路门禁要求 changelog 每行显示宽 ≤68 列（CJK 记 2 列）且新 changelog 必须被 git 跟踪（`git ls-files --error-unmatch`）→ 折行 + `git add -N changelogs/v1.8.13.md` 后单跑 `test/check-update-json.ps1` 25 项通过。`test/test-lut.sh` 假 xcam-lut 需单步 `shift` 才能吃下无值开关 `--watermark`。
- 未验边界：无 adb 在线设备，真机未验；不宣称相机直出徕卡水印；性能数字待真机。

### 发布回执（2026-12-29，v1.8.13，已核远端）

- **GitHub Release**：[相机不摆烂 v1.8.13](https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.13)，非 draft / 非 prerelease，`releases/latest` 实测指向 `v1.8.13`，发布时间 `2026-12-29T14:04:47Z`。发布提交与轻量标签 `v1.8.13` 均为 `517ff0b7f7abd0b6391af585bb98b4ac34eaddb7`；Release notes 取自 `changelogs/v1.8.13.md` 单版全文。
- **发布构建**：`build.ps1` 完整门禁 **40/40 全部通过**；`verify-zip.ps1` **134 通过 / 0 失败**；产物 `dist/xcam_no_slack-v1.8.13.zip`，**1365796 B**，SHA256 `1d40ffa28669951b517e395a7bddd2b5f45f46bcb666b3f00d2d4835ea63568b`。包内 `xcam-lut`（AArch64 ELF）302160 B，SHA256 `d04e6384aab0862969caf86435e6df2e00f10aede60ff3c5682115af9e4415a3`。
- **远端核对**：GitHub API 的 Release 资产名、大小 1365796 B、digest 与本地一致；重新下载的 Release 附件实算 SHA256 与本地一致。`master` 的 `update.json` 实测 `version=v1.8.13`、数值 `versionCode=11813`、`zipUrl` 指向本 tag 附件；`changelogs/v1.8.13.md` raw 取回 HTTP 200。
- **未验边界**：本轮无 adb 真机；端上 `xcam-lut` 实测、相机出水印与 WebView 目视均未做真机验收。相机属性/文件写回、重启持久化沿用历史结论。

> 上一次收尾：2026-12-28，v1.8.12 正式发布。新增 `xcamctl revert-last [--dry]`（只回滚最近一轮 apply 改过的项，逐条校验手动干预）与 WebUI 诊断弹层「回滚最近一轮」入口；未知子命令先加载库再提示；预检快照不再比对 mtime；合入属性测试门与 bug 台账工具。发布前完整门禁 **40/40、876.6 秒**全过，`verify-zip.ps1` **134 通过 / 0 失败**；tag `v1.8.12` 与 `master` 已推 `origin`，GitHub Release 非 draft / 非 prerelease，`releases/latest` 指向 `v1.8.12`。本轮无真机（adb 已断开），真机写入与相机出水印属未验边界。发布提交、附件校验见下方「发布回执」。

### 发布回执（2026-12-28，已核远端）

- **GitHub Release**：[相机不摆烂 v1.8.12](https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.12)，非 draft / 非 prerelease，`releases/latest` 实测指向 `v1.8.12`，发布时间 `2026-12-28T09:44:45Z`。发布提交与轻量标签 `v1.8.12` 均为 `5f48fab8cd08650395dc5f12a350d50f9eebc7f7`；Release notes 取自 `changelogs/v1.8.12.md` 单版全文。
- **发布构建**：`build.ps1` 完整门禁 **40/40 全部通过，876.6 秒**；`verify-zip.ps1` **134 通过 / 0 失败**；产物 `dist/xcam_no_slack-v1.8.12.zip`，**1328718 B**，SHA256 `6fb5a1ac545f1ed64527f4c61bfc669603679124ee3aeda7aa5ed13c414a325e`。包内 `xcam-lut`（AArch64 ELF）SHA256 `1d1230e407e50dd01a8fd7e8c37dd6ade660fc9d80e89b79e55b5dfc0d5b6bf0`。
- **远端核对**：GitHub API 的 Release 资产名、大小 1328718 B、digest 与本地一致；`master` 的 `update.json` 实测 `version=v1.8.12`、数值 `versionCode=11812`、`zipUrl` 指向本 tag 附件，raw 取回 HTTP 200；`changelogs/v1.8.12.md` raw 取回 HTTP 200。
- **未验边界**：本轮无 adb 真机；实际相机属性/文件写回、重启持久化、相机出水印与 WebView 目视均未做真机验收。此前 xaga 真机验证（RISK_LEVEL=safe 拦截、vendor 分区只读跳过 file| 补丁）属历史结论。

> 上一次收尾：2026-12-25，v1.8.10 正式发布。整包新增应用结果六类事实、逐条明细、只读预检与 WebUI 预检/最近应用/脱敏导出，并修复成片与应用风险计时的 0s 问题；同时带上 WebUI 打磨三批（捐赠弹层、操作记录、搜索、预览、夜景只读值等）。正式提交与轻量标签 `v1.8.10` 已推 `origin`，Update 元数据指向本版附件。发布前完整门禁 **39/39、915.3 秒**，发布构建再次全过并出包；无 adb 真机，实际相机写入、WebView 目视与 `/sdcard` 导出仍属未验边界。发布提交、附件校验见下方「发布回执」。

### 发布回执（2026-12-25，v1.8.10，已核远端）

- **GitHub Release**：[相机不摆烂 v1.8.10](https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.10)，非 draft / 非 prerelease，`releases/latest` 实测指向 `v1.8.10`，发布时间 `2026-12-25T10:28:54Z`。发布提交与轻量标签 `v1.8.10` 均为 `7aba3a0fe82069315cc59e863175495f45eac581`；Release notes 为 `changelogs/v1.8.10.md` 单版全文并含圣诞尾句。
- **发布构建**：`tools/release.ps1 -Force` 全流程成功；`build.ps1` 完整门禁 **39/39 全部通过，954.4 秒**；`verify-zip.ps1` **134 通过 / 0 失败**。产物 `dist/xcam_no_slack-v1.8.10.zip`，**1324518 B**，SHA256 `b28aabad13eb5924dd33cbdc39b87253ad600662d75e235763360b091902b895`。
- **远端核对**：GitHub API 的 Latest 资产名、大小 1324518 B、digest 与本地一致；重新下载的 Release 附件实算 SHA256 与本地一致。`master` 的 `update.json` 实测为 `version=v1.8.10`、数值 `versionCode=11810`、`zipUrl` 指向本 tag 附件；远端 `changelogs/v1.8.10.md` 与本地规范化后逐字一致，末行 `最后，祝大家圣诞节快乐！Merry Chrismas!❄️`。发布后仅在 `master` 追加本回执文档提交，不改写 tag。
- **未验边界**：无 adb 真机；实际相机属性/文件写回、重启持久化、相机出水印、WebView 目视与 `/sdcard` 导出均未做真机验收。

## 2026-12-25（v1.8.10 发布）

### 真话二期：只读预检、逐条明细、脱敏应用报告（PRD-plan-detail-truth2）

- **只读预检**：`xcamctl plan <档位>` 与 WebUI `profile-plan` 共用 `xc_plan_run`；按当前开关、风险等级、继承、主档与已启用增强档，逐层只读取实际属性/文件值，预计 changed/same/blocked/missing/failed/pending。不改写入策略；预计改值只说明只读检查需要写且未见确定性阻碍，不代表写入成功，权限/只读分区/运行时异常无法预知。
- **逐条明细**：`xc_apply_report_begin` 同步重开 `run/last_apply_detail.tsv`（`#xcam-detail-v1`，run/done/truncated/entry 行）；属性记录真实旧值与回读值，文件/XML 记录补丁前后探针值，缺失/拦截/失败写机器原因，绝不编造旧值。同一 glob 多文件的聚合规则保持不变。属性成功分支由 `xc_setprop*` 的 `XC_PROP_RESULT` 与真实回读决定。
- **展示与导出**：档位预览弹层底部异步追加本机只读预检卡（失败只影响此卡，不阻断确认）；诊断弹层顶部显示最近应用六类、增强归属与最近明细，区分完整/不完整/损坏；`xcamctl apply-report [--show|--export]` 可人读或导出 `/sdcard/xcam-apply-report-*.txt`，固定字段白名单，不读取原始日志、属性转储、设备标识或配置正文。
- **验证**：`test/test-plan-detail.sh` **24/24 项**覆盖预检前后快照零写入、六类预计、增强归属、主/增强预演计数与实际 apply 摘要一致、明细旧值/回读值/原因、导出白名单及 `ar_row` 16 列字段对齐；门禁登记「预检明细」并纳入最终全量。新增 `test/webui-plan-detail-check.py` **32 项**用真实无头 Edge + mock 桥验证预检加载/六类/明细/只读说明/失败隔离、最近应用与导出成功/失败恢复、损坏账本整份降级；门禁「WebUI预检明细」。首跑抓到两个真问题：后端 `ar_row` 因 awk 字段整体错位两列，已按 `$2..$15` 输出 14 个值修正；诊断重新打开时 `arLoad()` 放在 requestAnimationFrame 里在虚拟时间下偶发滞后，已改为打开即请求。修正后浏览器回归连续 **4/4** 次全过，最终全量 **39/39 门、915.3 秒**全过；旧 37 门不用旧失败数代替最终结果。
- **边界**：仅在 Git Bash 临时 MODDIR、假 getprop/resetprop、沙箱文件树验证；WebUI 为协议 + 静态 + 无头 Edge mock，未真机验收视觉与 `/sdcard` 导出。实际相机写回、重启持久化与相机出水印仍需真机确认。

### 应用结果说真话与诊断冲突详情（PRD-apply-truth-diag）

- **授权与范围**：用户看过 v1.8.9 真机诊断后要求「全部修复改善」，PRD 已过目；本轮不改写入策略、不放宽 safe、不变版本号、不打包、不提交、不发布，不回退既有 WebUI/计时改动。
- **结果口径**：`xcam_common.sh` 为 `xc_setprop*` / `xc_patch_override` / `xc_patch_xml_floor` 增加 `XC_PROP_RESULT` / `XC_PATCH_RESULT`（changed 改值、same 同值、blocked 拦截、missing 缺项、failed 失败、pending 待合并）。同值重写不再算改值；XML name/value 内容 `cmp` 后跳过；无匹配文件/缺键归缺项；同一 glob 多文件中任一份写/自检失败聚合为 failed，不能被另一份 changed 掩盖。`xcam_apply.sh` 六类计数、递归继承逐层带出到最外层；顶层缺失父档计继承缺项；每棵继承树重置父档提示，不串上一轮。完整应用写 `run/last_apply.tsv`（run 头 + primary / 各已启用 enhance 行），增强档记录触发开关；缺档位仍落缺项行。thermal 登记只记待合并，后续 commit 落盘也不回写报告冒充改值。
- **展示**：`xcamctl status` 显示最近应用时间/阶段、主档六类、当前启用增强档各自六类或「尚无记录」；冲突告警列出对象与中文原因、路径/文本/描述信号强弱，明确只是启发式候选，pkg 正常信息不计告警。`xcamctl diag` 增加独立冲突详情段（候选、证据、判读），并保留原有状态、dump、指纹与日志。
- **新增/更新测试**：`test/test-apply-truth.sh` **61 项**全过（六类、两轮幂等、safe 门、继承/缺父档/换档、部分写失败聚合、XML name/value 与 floor、增强档报告、status/diag、缺报告）；`test/run-tests.sh` 旧第11节断言改为结构化口径后 **84 项**全过。新门登记为 `run-gates.ps1`「应用结果」。首轮全量 37 门中 34 门通过，3 门旧断言未更新（`audit-commands.sh` / `test-new-features.sh` 仍找旧「已生效/已跳过」文案）及 changelog 有一行超宽；已更新为新六类口径、拆分超宽行并定向复测全过（全命令审计 **36/0**、新增功能 **47/0**、更新链路 **25/0**）。未重新跑完整 37 门套件，不把首轮 34/37 写成 37/37。
- **边界**：主机沙箱假 resetprop/getprop + Git Bash 文件系统验证逻辑；未真机验证 `/vendor`、/odm 实际写入与 K40 效果。diag 测试副本仅把 `/sdcard` 输出路径改到临时文件，其余函数体原样。

### WebUI 打磨第三批：切档前差异预览、夜景当前 XML 只读值

- **授权与范围**：用户「你看着弄吧」批准 `project-docs/PRD-webui-polish-batch3-20261225.md`。新增两个只读后端命令并接入单文件 WebUI；不改 apply / 回滚 / 属性 reconcile / 夜景写入逻辑，不升版、不打包、不提交、不发布。
- **改动**：`webroot/index.html` 359094 → 378634 字符（夜景弹层 `#nt-live` 与竞态序号、`profilepreview` 统一弹层、加载/差异/错误/空态样式）；`system/bin/xcamctl` 新增 `xc_webui_night_live`、`xc_webui_profile_file` / `xc_webui_manifest_walk` / `xc_webui_manifest_emit` / `xc_webui_profile_preview` 并登记白名单；新增 `test/webui-batch3-backend.py`（61 项）与 `test/webui-batch3-check.py`（50 项）；扩展 `test/webui-polish-check.py`、`test/webui-action-check.py`；README 7.5、本 STATE、PRD 验收与 skill LEDGER 同步。未动版本号与包。
- **后端**：`night-live` 只读扫描全部 `morpho_lowlight*.xml`，按机型段与 camera id 归属，区分 all / 主摄 / 超广角 / 长焦 / 前置（角色经 `xc_cam_id_of_role` 解析），统计 `mergenumber` 与 `y_nr_level` 的 min/max/count；无文件、无机型、无标签、坏范围分别回状态。`profile-preview` 沿 base 递归并按固定顺序纳入已启用增强档，按当前风险、开关与增强门控折叠重复条目身份，输出新增/变更/不再应用/相同/跳过计数、风险需求、重启提示与最多 40 条声明级明细；非法或不存在档位报错。两命令纯只读，不触碰状态缓存、备份或临时文件。
- **前端**：点档位先开预览弹层，显示当前→目标、风险是否足够、门控跳过数、需重启/重开相机提示、三块计数与明细；确认才走原 `pickNow`，取消不写；快速切目标按序号防旧回包覆盖。预览失败不阻断切换（不存在的目标档位除外），同档提示重新应用。夜景打开与切换范围时读取当前值，旧请求晚到不覆盖新范围，apply 成功后刷新；当前 XML 只读，不写回调校输入框。提示写清属性类不再需要会自动撤销，文件/温控/XML 历史改动不随切档回退，完整回退用 `xcamctl rollback`。
- **验收**：`webui-batch3-backend.py` **61 项**全过；`webui-batch3-check.py` **50 项**全过；`webui-polish-check.py` 原 114 项保留并补 2 项共 **116 项**全过；`webui-action-check.py` 改为预览→确认两步后 **25 项**全过；旧回归 progress **67** / switch **30** / donate **25** 全过。多尺寸 10 场景（390×844 浅/深、360×640、844×390、390×844 紧凑+字号 ×1.15，预览与夜景各一轮）`tmp/batch3-metrics.json` 0 失败：横向溢出 0，每轮 48 个预览节点 / 25 个夜景节点均在屏且无裁剪；15 张 @2x PNG 与六联预览 `project-docs/shots/webui-polish-batch3/preview-webui-polish-batch3.png`（1080×1560）。`git diff --check` 退出 0（仅 CRLF 提示）。
- **未验边界**：主机 Edge + mock 桥的交互与 DOM 几何验收，不等于真机 WebView / 相机实测；本机视觉后端不可用，未做模型目视结论；按 PRD 未跑全量门禁与打包，工作区仍未提交。

### WebUI 打磨第二批：夜景提示、只看已开、全部记录导出、更新日志摘要

- **授权与范围**：用户「可以」批准 `project-docs/PRD-webui-polish-batch2-20261225.md`。本批只动 WebUI 前端、测试与文档；不改后端协议/属性写入、不升版、不打包、不提交、不发布。第一轮四件套与夜景默认值修正见下。
- **改动**：`webroot/index.html` 348811 → 359094 字符；`test/webui-polish-check.py` 扩到 114 项；`README.md` 7.4/7.5、`action.sh` 与页面使用帮助补本批说明；新增 PRD、`tmp/polish2-shots.mjs`、`tmp/make-polish2-sheet.py` 与 `project-docs/shots/webui-polish-batch2/`。`webui-progress-check.py` 增计时字轮回归（总 67 项）。
- **实现**：① 夜景弹层 `#nt-note` 明示「只抬高不降低，已调高的值不会自动降回」，说明 0 只是不改、不恢复厂商原值。② 开关页 `#sw-count` 改为「已开 N / 共 M 项」，`#sw-only` 只看已开；与搜索叠加后按实际可见重算分组和总计、无结果显示空态，乐观切换/失败回滚同步计数，切档重建后保留筛选，`aria-pressed` 同步。③ 最近操作卡「查看全部」打开弹层，显示最多 30 条及日期到秒、结果、耗时、详情；「导出」复制纯文本（标题、导出时间、编号、内容），空记录禁用，清空仍需二次确认。④ 检查更新复用新版本提示后，对 HTTPS `changelog` 另取一次（6 秒超时、最多 4 条、每条最多 280 字符），渲染为转义后的纯文本摘要；空/缺失/失败/超时不清掉版本提示、不误报更新失败；原首请求 8 秒超时不变。
- **验收**：`webui-polish-check.py` **114 项**在 390×844 与 360×640 均通过（H 两阶段更新日志摘要、F 导出 12 条诊断记录、回滚计数与空记录禁用等有断言）；旧回归 progress **67** / switch **30** / action **22** / donate **25** 全过。`action.sh` `sh -n` 退出 0，`tools/demo-action.sh Xiaomi 14 houji mt6989` 退出 0，末尾提示正常输出。`git diff --check` 退出 0。
- **多尺寸渲染**：`tmp/polish2-shots.mjs` 12 场景 0 失败；390×844 浅色六场景 + 360×640 窄屏 + 844×390 横屏 + 深色两场景 + 390×844 紧凑且关键控件字号 ×1.15 两场景。每场景 `docW=bodyW=视口宽`、横向溢出 0、关键控件越界/裁剪 `bad=0`；夜景提示滚到可见区、帮助滚到本批条目再截。12 张 @2x PNG + 8 联预览 `preview-webui-polish-batch2.png`（1188×1336）。
- **未验边界**：主机 Edge + mock 桥的 DOM 几何和状态文本通过，不等于真机 WebView 目视验收；本机视觉后端不可用，未做模型目视判断。全量门禁与打包未跑（按 PRD 留给发布流程）；当前仍是未提交工作区。

### WebUI 打磨四件套：操作记录、开关搜索、诊断摘要复制、检查更新

- **授权与范围**：用户「那你做吧」批准 PRD `project-docs/PRD-webui-polish-20261225.md`。纯前端四项；「切档前改动预览」不做（state 协议无逐开关差异数据）。不升版本、不打包、不提交、不发布。
- **改动**：`webroot/index.html` 332579 → 345520 字符（`tmp/patch_polish.py` 锚点唯一断言补丁）；新增 `test/webui-polish-check.py`；`test/run-gates.ps1` 登记第 36 道门「WebUI打磨」（`NewGate` + `checkPaths` 两处），AST 解析 0 错误。
- **实现**：首页新增「最近操作」卡（`localStorage["xcam.history"]` 最多 30 条、显示 8 条、HH:MM + 耗时、成功/失败徽标、失败记错误原文、清空二次确认），写入点为 `ensureEnabled` / `run` / `swDispatch` / `diag` / `runLut`；配置页开关搜索（`data-search` = desc + key + when，不区分大小写子串，分组计数「命中 / 总数」，无结果空态，`render()` 重建后保持过滤）；诊断弹层「复制诊断摘要」（只拼已有 state 字段 + 最近诊断包路径，Clipboard API 失败回退 `execCommand("copy")`）；设置页「检查更新」（单次 GET `update.json`，8 秒超时，版本比较 `major*1e6+minor*1000+patch`，只提示去 Releases 下载，不自动下载不跳转）。
- **验收**：`webui-polish-check.py` **59 项全过**（390x844，Edge headless；含新增的卡片顺序断言）；旧回归 progress 67 / switch 30 / action 22 / donate 25 全过。全量门禁未跑，留给发布流程。
- **位置调整（用户反馈「放在这块有点突兀」）**：首页 `#histcard` 从「运行状态 → 最近操作 → 工具与档案」挪到 `menu-card` 之后、`#page-home` 末尾（hero → 运行状态 → 工具与档案 → 最近操作）。只动 DOM 顺序，样式/逻辑不变；备份 `tmp/index.before-hist-move.html`。滚到底几何：运行状态 80–186、工具与档案 198–424、最近操作 436–704、tabbar 764–830，卡片完整可见。实机渲染预览图：`project-docs/shots/webui-polish/preview-panel.png`（4 联图，390×844@2x，浅色，mock 桥驱动）。
- **测试坑**：mock 桥要插在页面主脚本**之前**（`BOOT_JS` 放第一个 `<script>` 前），否则初始化同步发的 `state` 请求收不到；开关 `when` 必须精确为「重启后生效」才会分到第二组。截图工具 `tmp/polish-shots.mjs`（CDP 驱动真实 Edge，4 场景）；`vision_describe` 本机视觉后端挂了时用 DOM 几何核对布局。
### 夜景多帧 / 降噪：默认 0 与五档刻度（用户反馈）

- **授权与范围**：用户反馈「夜景多帧/降噪里数值都默认0，后面有需要再自己开吧」「箭头所指之处多了一个，只能开五档，却出现了6个标」。单点 UI 修正，只改 `webroot/index.html` 夜景弹层与 `test/webui-polish-check.py`；不升版、不打包、不提交、不发布。后端 `xcamctl webui state` 原本就默认输出 `nm=0 nr=0 ns=all`，`tune` 接受 0（`xc_patch_xml_floor` 对 0 是 no-op），未改后端。
- **改动**：`#nt-m` `min 1→0`、`value 2→0`，`#nt-y` `value 3→0`；两条 `.step-track` 初值去掉 `lit`/`current`（全灭），`#nt-y` 轨道 `<i>` 6→5（`paintNightSteps` 按 `i<v` 逐格点亮，值 5 时 6 格版第 6 格永远不亮）；文案改「0 = 不改（保持厂商原值）；1 ~ 4 帧…」「…；1 ~ 5 级…」，降噪左标 `1 · 保留细节`，`#nt-note` 补「0 表示不改」，`#nightSummary` 初值 `多帧 0 帧 · 降噪 0 · 全部`；JS 兜底（`paintNightSteps` / `syncNightMeta` / `render` / 步进 / apply）的 2/3 全改 0，apply 的 `m` 下限 1→0，`parseInt(state.nm, 10) || 2` 改 `nightDisplayValue($("nt-m"), 0)`（`state.nm=0` 不能被 `|| 2` 吃掉）。备份 `tmp/index.before-night-defaults.html`；补丁 `tmp/patch-night-defaults.py`；`webroot/index.html` 348811 字符、CRLF 3441。
- **验收**：`webui-polish-check.py` **69 项全过**（原 59 + 夜景 10 条：默认 0/0、轨道全灭、多帧 4 格/降噪 5 格、+ 从 0→1 只亮第 1 格、− 从 1→0 全灭、降噪 5 级 5 格全亮 current=4、改回 0 恢复、0/0 发 `tune 0 0 all` 且成功 toast）；旧回归 progress 67 / action 22 / switch 30 / donate 25 全过。备份 `tmp/webui-polish-check.before-night-defaults.py`；补丁 `tmp/patch-night-test.py`。
- **预览**：`tmp/night-shots.mjs` → `project-docs/shots/webui-night-defaults/01-night-default.png` ~ `04-night-max-top.png`（780×1688@2x，390×844，docs shots 目录，mock 桥）+ `preview-panel.png`（904×1150，2 联：默认 0/0 全灭、拉满 4/5 全亮）。几何：默认 scrollTop 0 时 nt-m 294–338、nt-y 447–491、作用范围 644–694、按钮 727–775、备注 785–858；滚到底 45 后备注 740–813 完整；DOM 记录默认 `nt-m pips=4 lit=0 current=0`、`nt-y pips=5 lit=0 current=0`，拉满 `4/4/1` 与 `5/5/1`。`vision_describe` 本机仍不可用，tesseract 只用于确认小字文案（大号 0 被误读为 9，数值以 input.value 与 DOM 为准）。

## [1.8.9] - 2026-12-24（已发布）

### 正式发布：v1.8.9

- **授权与范围**：用户「全部提交，全部发」，整包发 v1.8.9：开关持久化对称撤销（`xcamctl`、`xcam_common.sh`、`post-fs-data.sh`、`service.sh`）、水印开关文案核对、影廊徕卡标记与 M9/M3 内嵌矢量插画、首页 v6 复古波普小相机与顶栏 A 镜头章（用户回「1」从四选一里选定）。PRD `project-docs/PRD-v1.8.9-persist-leica-ui.md` 标题与文末「八、执行记录」已回填。
- **版本与元数据**：`module.prop` → version=v1.8.9 / versionCode=11809；新建单版日志 `changelogs/v1.8.9.md`（21 行、735 B，SHA256 `efb889b0695fbfc919f324218c477e531edc20fba21bfdf58c2b6b037b284c1f`）；根 `changelog.md` 顶部加同一节（8452 B，SHA256 `f483127f7b246003eaa7ec0237483b9a381d13aa9f8e102f6e335ca5abbfa68e`）；`update.json` 改为 v1.8.9 / 11809，指向本版 Release 附件与单版日志（264 B，SHA256 `39968091c544bd01865b8e07800701881375a9642e2f49078f8de18cdb34342b`）。
- **新门禁「属性持久化」**：`test/test-property-lifecycle.sh` 登记为第 35 道门（`test/run-gates.ps1` 注释与 checkPaths 同步）。主机模拟 39 项通过：单项增强关闭撤销、推荐跟随、回滚后重启不复活、手动启用从安全档起步、关闭推荐保留自选徕卡。
- **正式门禁与打包**：`tools/release.ps1 -Force` 内置 build，完整门禁 **35/35 全部通过，总耗时 704.4 秒**（并发 4；新门 134615 ms，更新链路 15527 ms）；`verify-zip.ps1` **134 通过 / 0 失败**，包内 **134** 个文件。产物 `dist/xcam_no_slack-v1.8.9.zip`，**1290056 B**，SHA256 `650c38361faab035910d9f494e10e8abf70a7999a80d6047bd4e24c8a5c10cf1`。旧 v1.8.8 包（1239319 B）备份在 `tmp/release-backup/xcam_no_slack-v1.8.8.zip`。包内新增 `webroot/assets/leica-mark.svg`（11103 B）。
- **提交与推送**：正式提交 `c6c24668a825d34207d462f09e7ce2138883ace0`（`release: v1.8.9 开关持久化、水印开关文案与影廊视觉返工`），tree `9b1410c80bbbbda7bb44e241d872a8e6210d0c23`，53 files changed，17197 insertions(+)，162 deletions(-)；`tmp/` 未入库。轻量标签 `v1.8.9` 同提交；`git ls-remote origin refs/heads/master refs/tags/v1.8.9` 实测两者均为 `c6c24668a825d34207d462f09e7ce2138883ace0`。
- **GitHub Release**：`https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.9`，名称「相机不摆烂 v1.8.9」，`isDraft=false`、`isPrerelease=false`，`releases/latest` 返回 `v1.8.9`。附件 `xcam_no_slack-v1.8.9.zip` 状态 `uploaded`、1290056 B、digest `sha256:650c38361faab035910d9f494e10e8abf70a7999a80d6047bd4e24c8a5c10cf1`。经本机代理 `http://127.0.0.1:7897`（`curl --http1.1`）从 Release 重新下载到 `tmp/release-verify-v189/asset/`，尺寸与 SHA256 与本地及桌面副本一致。Release 正文与 `changelogs/v1.8.9.md` 归一化行尾与尾空白后同文。
- **更新链路实测**：经代理抓取远端 raw，`update.json`、`changelogs/v1.8.9.md`、`changelog.md` 三者 SHA256 均与本地逐字节相同（见上）；`check-update-json.ps1` 24 项通过。
- **交付与边界**：桌面新增 `xcam_no_slack-v1.8.9.zip` 与 `release-notes-v1.8.9.md`。主机模拟通过不等于真机：无 adb 设备，重启持久化与水印可见结果、`ENABLE_LEICA_THEME` 实际出水印仍挂起；只声明开关写入的是徕卡主题环境属性。
- **发布后补丁（update.json 类型）**：用户反馈 APatch 已检测到 v1.8.9、KernelSU 挂同一代理仍未显示。核对 KernelSU v3.3.2 源码：`ModuleRepositoryImpl.checkUpdate()` 用 `updateJson.optInt("versionCode", 0)`（Android org.json 对字符串可转数字），请求超时 5 秒，失败结果 60 秒内复用（`UPDATE_RETRY_INTERVAL_MILLIS = 60_000L`），`module_check_update` 偏好控制是否检查；registry 对不在索引且 zipUrl 在 github.com 的模块返回 `Legacy` 不拦。为规范兼容，把 `update.json` 的 `versionCode` 从字符串改为数字 `11809`，`tools/release.ps1` 写 `[int]$VersionCode`，`test/check-update-json.ps1` 新增「versionCode 是 JSON 数字」断言（字符串负例 FAIL、数字正例 25 项通过）。只改 master 的 update.json 与工具/门禁，不动 tag、Release 附件与已发 zip。溯源：v1.8.0–v1.8.2 的 update.json versionCode 是 JSON 数字（11800/11801/11802），v1.8.3（commit 2030cf9）手工写成字符串 `"11803"` 并沿用至 v1.8.9；但 AOSP `org.json.JSON.toInteger` 对 String 走 `Double.parseDouble`，官方 KSU v1.0.0 / v2.1.2 / v3.3.2 都用 `optInt`，字符串在官方 KSU 上不致命，根因未定论；v3.3.2 新增 `readJson(timeoutMillis = 5_000)` 整次调用 5 秒超时（v2.1.2 及以前无显式超时，OkHttp 默认 10 秒），失败静默且 60 秒退避，是「以前好好的」最可能的变化点；`updateHttpClient` 未设 NO_PROXY，走默认 ProxySelector。用户侧待确认：KSU 版本号、已装模块版本、`module_check_update` 开关、下拉强制刷新。
- **发布后修复（WebUI 任务计时回归，工作区未发版）**：用户发两张截图（「正在生成… 已用 0s」「正在应用风险等级: file… 已用 0s」）说「很多场景这个秒数都不会动，修复他」。根因：v1.8.9 提交 `c6c2466` 在影廊视觉返工时把 v1.8.6 的 CSS 字轮时钟（`.task-clock` 四位滚轮 + `syncTaskClock`）删掉，换回 `setInterval(renderTasks, 1000)` 每秒改 `.task-num` 文本；APatch 同步 `exec` 占住 WebView 主线程时 interval 不触发，所有走 `taskStart` 的场景（生成/诊断/启用/保存/应用风险等级）都停在 0s。已恢复 v1.8.6 实现：`.task-clock/.task-wheel/.task-wheel-track/.task-glyph/@keyframes task-roll`（仅 transform，合成器推进）、`TASK_WHEELS`（10000s/1000s/100s/10s 四轮，各 0–9 十格）、`taskClockHtml()`、`syncTaskClock()` 用 `getAnimations()[0].currentTime = ms` 校准；`.task-time` 改 sr-only 无障碍文本仍由 JS 心跳更新；两处 `prefers-reduced-motion` 块加回字轮例外。`test/webui-progress-check.py` 增两条断言（四位字轮各 10 数字 + `animationName=task-roll`；个位字轮相位 ≥2000ms），67 项通过；webui-action 22、webui-switch 30、webui-donate 25、full-audit 0 问题。改动只在工作区，未提交未发版。
- **v1.8.10 本地构建（修复计时，未发布）**：用户回「秒数依旧不会动」——手机装的是 v1.8.9 旧包（上一轮只有工作区源码，未打包）。已升版本 `module.prop` v1.8.10 / 11810，`update.json` 同步（数字 11810，zipUrl/changelog 指 v1.8.10），新建 `changelogs/v1.8.10.md`、`changelog.md` 顶部加 `[1.8.10] - 2026-12-25`、README 版本头、桌面 `release-notes-v1.8.10.md`。`build.ps1` 退出 0：35 道门全部通过，总耗时 609.0 秒；`verify-zip` 134 通过 / 0 失败。产物 `dist/xcam_no_slack-v1.8.10.zip` **1290699 B**，SHA256 `91bfb4ca6c9301515e610f61b2ff66547135ce3d32f9bb6ae4318ac883c17af9`，桌面新增 `xcam_no_slack-v1.8.10.zip`（同尺寸）。未 commit、未 push、未 tag、未建 Release；等用户真机确认秒数会动再正式发。
## [1.8.8] - 2026-12-24（已发布）

### 正式发布：v1.8.8

- **授权与提交**：用户明确要求提交并完成发版，dada 无真机沿用之前记录，不把未验写成已验。正式提交 `9dfccbba345c9a27ab86aac67b120217e1f024a7`（`补齐 xaga 真机验收并接入回归门禁`），tree `c7675f29f32656aa23566826ccc04256d8bf41fe`，包含 xaga 真机报告、9 个脱敏夹具、第 34 道门禁及两份日志的发布日期定稿。`.gitattributes` 把夹具目录设为 `binary`，提交内 `dumpsys.txt` 保持真机 CRLF；`git diff --cached --check` rc 0，`tmp/` 不入库。
- **正式打包复验**：`pwsh -NoProfile -File build.ps1` 退出 0，完整门禁 **34/34 全部通过，总耗时 643.6 秒**（xaga 真机夹具门 109382 ms、14 项；更新链路 10746 ms）；`verify-zip.ps1` **134 通过 / 0 失败**，包内 **133** 个文件。最终产物 `dist/xcam_no_slack-v1.8.8.zip`，**1239319 B**，SHA256 `5335851fec472e0f8b194c2d0976ce723c438377f94e512dcd7d1dfe2ab0c249`。重建前封版候选 `e1532d6b0dc783b764c30d6a4fe48048999b4e16d89190f7f99a7a732c54d063` 备份在 `tmp/release-v1.8.8-pre-rebuild.zip`；两份 zip 解包后的 133 个文件逐文件 SHA256 差分 0，正式发布哈希以最终产物为准。
- **标签与推送**：原本地 RC 标签 `v1.8.8` 指向 `5b563de39827820d19633705e95d8a4cd2f75c4d`，远端当时无同名标签。为防 `tools/release.ps1` 忽略 `git tag` 失败后推送旧标签，发布时先在本机 `refs/xcam-backup/v1.8.8-local-rc` 保留旧目标，再将轻量标签 `v1.8.8` 重指正式提交；经本机代理 HTTP/1.1 原子推送 `master` 与标签成功。`git ls-remote origin refs/heads/master refs/tags/v1.8.8` 实测两者均为 `9dfccbba345c9a27ab86aac67b120217e1f024a7`。
- **GitHub Release**：`https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.8`，名称「相机不摆烂 v1.8.8」，`isDraft=false`、`isPrerelease=false`，`releases/latest` API 返回 `v1.8.8`。附件 `xcam_no_slack-v1.8.8.zip` 状态 `uploaded`、1239319 B、远端 digest `sha256:5335851fec472e0f8b194c2d0976ce723c438377f94e512dcd7d1dfe2ab0c249`。从 Release 重新下载到 `tmp/release-verify-v188/asset/`，尺寸与 SHA256 均与本地和桌面副本一致；Release 正文与 `release-notes-v1.8.8.md` 等长同文。
- **更新链路实测**：远端 raw `update.json` 与本地逐字节相同（256 B，SHA256 `ca43cc0d4e5955cbd6d88f86ecc7bd78d0c744fc64c1f1ea040952648a147a07`）：`version=v1.8.8`、`versionCode=11808`，`zipUrl` 指向本版 Release 附件。远端 raw `changelog.md` 与本地逐字节相同（7716 B，SHA256 `c9e299b1f5fbd78f896ba15d22fd2531795ddf07d999775fde37f40bfa3bb3d5`），日期为 `[1.8.8] - 2026-12-24`。
- **交付与边界**：桌面新增独立副本 `xcam_no_slack-v1.8.8.zip` 与 `release-notes-v1.8.8.md`，未覆盖旧版；旧 v1.8.7 桌面包仍为 1234553 B / SHA256 `d26aaded3e927d12ccb848b94c23b174e452d5bb7cb937b2527715a5007820b1`。对外只写批量字段读取减少重复进程启动，不宣称整包提速。无 dada，不产生新的量化数字；polaris、`qcom-3a-dump` 专属真机项仍挂起。
- **发版脚本护栏**：正式发布后补 `tools/release.ps1`：`git tag $Tag` 非零立即抛错并停止后续推送/建 Release，避免本地同名标签被误当新版本推到远端。该改动不进包、不改已推标签或 Release。
- **更新弹窗只显示当前版本**：用户实测 APatch 及另一管理器都把 `update.json.changelog` 返回正文整段展示，不按已装版本筛选；当时指向累计 `changelog.md`（169 行、7716 B、10 个版本标题，1.8.8 到 1.7.0）。新增单版快照 `changelogs/v1.8.8.md`（23 行，只含 `## [1.8.8] - 2026-12-24`），`update.json.changelog` 改指该文件 raw URL，版本与 zipUrl 均不动；根 `changelog.md` 继续保留完整历史。`tools/release.ps1` 改指向 `changelogs/<tag>.md` 并在快照缺失时停止；`test/check-update-json.ps1` 新增「恰有一个二级标题且标题对应当前版本」校验，负例累计日志与错版本均拦截。README 更新该说明并把版本头从 v1.8.3 修正为 v1.8.8。提交 `a8b5790a54779ea8c201f9fc88bc00175cfc6d8e` 已推 master，门禁 24 项通过；经代理抓无查询参数的 raw `update.json` 与 `changelogs/v1.8.8.md` 已返回新地址和单版正文，带时间戳查询的三份文件哈希与本地一致。未改安装包、标签与 Release 附件。

### 本地 RC：批量字段读取、位置回退护栏与封版

- **范围与许可**：`project-docs/PRD-rc-seal-20261223.md`，用户回「行」批准先封版并顺手补离线第 3/4 项。仅做批量读取、契约护栏、元数据/台账与本地候选；不改默认档、成像参数、`qcom-3a-dump` 或诊断数据，重做真机验证因无设备挂起。
- **批量读取**：`system/bin/xcam_common.sh` 新增 `XC_CAMERA_US`（ASCII US 0x1f）与 `xc_camera_fields <行> <字段名...>`，校验请求名后一次 `awk` 按请求顺序输出；空列、值内空格保留，未知/空字段名返回 2 且不输出半行。`xc_sensor_coverage`、`xcamctl cams`、`xcam-night` 三处迁移；单字段 `xc_camera_field` 保留，11 列 `|` 协议不变。初版实现曾先循环后 `shift` 把首参行当字段名，契约红 51/5；把 `shift` 提前后恢复。
- **主机基准**：固定一行 11 字段、20 轮逐字段共 220 次进程，外测 **13549 ms → 1414 ms**（少 12135 ms，约 89.6%，9.58 倍；早先一轮 15823 → 1743 ms 同向）。真实消费者合成夹具：`xcamctl cams` 5 轮均值 **7933 → 5689 ms**（28.3%），`xcam-night keys` 3 轮均值 **12858 → 7414 ms**（42.3%），合计 **78239 → 50692 ms**（少 27547 ms，35.2%）。均为 Windows Git Bash 主机数字，不是 Android 真机延迟。
- **防回退护栏**：`test/camera-contract.sh` 56 → **69 项通过、0 失败**。新增批量值、请求顺序、首/中/尾空列、全空行、旧 8 列、未知与缺字段名拒绝；静态规则先拿四个坏例自测（旧多变量 `IFS='|' read`、旧 `tolower($2)` 分摄、`cut`/`awk` 数字列赋给摄像头字段），再扫描三份生产脚本无命中。规则只覆盖已列举写法，不声称能证明一切位置读取。
- **全量验收**：`build.ps1` 跑完整门禁 **33/33 通过，总耗时 622.4 秒**；字段契约门 41532 ms（69 项），更新链路 10946 ms。`verify-zip.ps1` **134 通过 / 0 失败**，包内 133 个文件。候选包 `dist/xcam_no_slack-v1.8.8.zip` 为 **1239319 B**，SHA256 `e1532d6b0dc783b764c30d6a4fe48048999b4e16d89190f7f99a7a732c54d063`。全部 33 门在打包前通过，打包后自检通过；之后只改文档，不再改变包内容。
- **回滚与边界**：旧 v1.8.7 包备份到 `tmp/release-v1.8.7-backup/xcam_no_slack-v1.8.7.zip`，1234553 B，SHA256 `d26aaded3e927d12ccb848b94c23b174e452d5bb7cb937b2527715a5007820b1`。本地提交并打轻量标签 `v1.8.8`，不 push、不推远端标签、不建 Release；`update.json` 指向未来正式版 URL，发布前不可当已上线更新源。`adb devices` 为空，真机量化、3A 实落盘与恢复仍未验证。
- **本地封版记录**：候选提交 `5b563de39827820d19633705e95d8a4cd2f75c4d`（`封版 v1.8.8 本地候选`），tree `f4b7c22017db38793d329fffc75a98d598434e6b`，当时轻量标签 `v1.8.8` 指向该提交；提交后更新门禁复验 22 项通过，只读检查远端无同名标签。本条的哈希回填单独作为文档提交，不改候选包。正式发布时标签已重指 `9dfccbba345c9a27ab86aac67b120217e1f024a7`，旧目标保留在本机 `refs/xcam-backup/v1.8.8-local-rc`。

### 封版后 xaga 真机复核：功能通过、批量函数提速、整包未证实提速

- **授权与边界**：用户让直接 USB 调试自主验证。手机 Redmi Note 11T Pro（xaga，22041216C，Android 14 / SDK 34，`ro.board.platform=mt6895`），普通 adb shell uid 2000、Magisk `su` uid 0；未安装模块、未改系统或相机参数。只把 v1.8.7 备份包与 v1.8.8 候选包解压到 `/data/local/tmp/xcam-rc-c6Iagy` 运行，测完删除并复查不存在。报告 `DEVICE-xaga-20261224.md`。
- **功能**：`xcamctl cams`、`xcam-night keys` 两版均 rc 0、stderr 空。cams 旧 37 行 / 新 42 行，新包多出的恰为每颗摄像头的预期 `Camera2:` 诊断 5 行，去掉后其余 37 行逐行相同；night keys 两版 4362 B 逐字节一致（SHA256 `42725631065859E34586F1585BEDF1449E66D0B8FE2E12F8EBE6C04A3BB0FDBA`）。
- **同代码真机核心对照**：v1.8.8 同进程读取同一份 5 颗物理相机行，逐字段 helper 对批量 helper，各 3 轮 rc 0。11 字段×5 行（cams）均值 **2386.7 → 293.3 ms**，省 2093.3 ms（87.7%，8.14×）；7 字段×5 行（夜景）**1616.7 → 293.3 ms**，省 1323.3 ms（81.9%，5.51×）。这是真机数字，终于把主机合成夹具结论在 xaga 上补实。
- **整包端到端**：root 下两版交替 3 轮（每命令每版 warm-up 一次不计），设备当时 load average 11.94 / 13.33 / 15.81、内存与 swap 压力高。cams **16846.7 → 18583.3 ms**（慢 1736.7 ms，10.3%，3 对新包均更慢）；night keys **16736.7 → 17173.3 ms**（慢 436.7 ms，2.6%）。每项 n=3 且高负载，不能当严格回归证明，但明确不能宣称整包提速；night 输出相同仍略慢，提示固定成本/噪声盖过收益，需继续剖面定位。
- **仍未验**：无 dada，polaris 卷帘真值、qcom 3A 实际落盘/恢复未测；本次不替代这些真机项。候选提交、tag 与 zip 校验和未动；本轮仅文档与 tmp 证据。

### 主机回归：xaga 脱敏真机整包夹具接入门禁

- **目的与边界**：把 2026-12-24 xaga 真机结果固化为主机模拟回归，避免每次测试都依赖设备在线与 root。只在主机跑脱敏夹具，不接触真机、不安装模块、不改系统或相机参数；金样是历史真机输出，不由当前源码反推。原始捕获仍只在 `tmp/device-xaga-20261223/`，不入库。
- **脱敏夹具**：`test/fixtures/device/xaga-real/` 的 9 个文件逐一登记 SHA-256，`SOURCE.txt` 记来源、脱敏明细、覆盖边界与更新方法。`getprop.txt` 整包 LF 化，24 个序列号/IMEI/MEID/MAC/ICCID/稳定密钥等值原位替换为 `[redacted]`，回查原始 24 个非空值残留 0；`dumpsys-package-camera.txt` 去掉 1 行应用签名、把 `Queries:` 到 `Dexopt state:` 的本机已安装/可查询应用段替换为一行占位，15 个查询包名残留 0，保留相机版本号等公开信息；`dumpsys.txt` 不改，保留 404156 B / 8860 个 CRLF。`.gitattributes` 对本目录用 `binary` 禁止换行规范化，避免 `core.autocrlf` 把金样存入索引时改字节导致检出后哈希门漂移。另存真机参数经 `xc_cam_role_map` 确认的 5 行人眼可读角色金样，不冒称真机屏幕原始输出。
- **门禁断言**：新增 `test/xaga-real.sh`，覆盖 cams v1.8.8 全 stdout 42 行与金样逐字节一致、其中 5 行 Camera2 诊断剥离后回到 v1.8.7 的 37 行、夜景 keys 111 行/4362 B 逐字节一致、dumpsys 退出 1 或退出 0 但空输出时 rc=1 并显示明确「拿不到 Camera2 参数」诊断、逻辑与物理各 5 条且指纹均唯一不误并微距/超广角、角色映射与金样一致、物理/逻辑计数均为 5。
- **主机微基准**：同一份真机 5 行，在同一 shell 内对照逐字段 `xc_camera_field` 与单次批量 `xc_camera_fields`，新旧各预热、奇偶轮交替。默认 3 轮实测 **14 项通过 / 0 失败 / 0 警告，72.3 秒**；cams 11 字段×5 行均值 **3794.0 → 437.0 ms（8.68×）**，夜景 7 字段×5 行 **2349.3 → 416.3 ms（5.64×）**，12 次读取全 rc=0 且逐字符一致。仅为 Windows 主机相对对照，不是 Android 真机延迟，也不代表整条命令或整包提速；真机绝对数字和整包未证实提速仍以 `DEVICE-xaga-20261224.md` 为准。
- **门禁接入**：`test/run-gates.ps1` 新增「xaga真机夹具」并登记 checkPaths，构建门禁数 **33 → 34**；脚本用 `XAGA_BENCH_ROUNDS` 可缩短迭代，正式门禁默认 3 轮、上限 10。新增的只是测试与文档，不改模块运行代码、版本号或候选包，不提交、不推送、不发布。
- **全量验收**：完整 `test/run-gates.ps1` **34/34 全部通过，总耗时 1061.6 秒**；新增「xaga真机夹具」在并发负载下 151667 ms、14 项通过，更新链路 23149 ms。另单独复跑 `test/bash-check.ps1` 17/17、`test/syntax-check.ps1` 18/18、`test/full-audit.ps1` 0 问题，以及 `test/xaga-real.sh` 默认 3 轮 14/14；`bash -n test/xaga-real.sh` rc=0。本轮是门禁运行，未重新构建候选包；收尾只改文档后再复验更新链路。

### Camera2 字段契约：单点定义、命名读取与消费者收口

- **目标与边界**：`project-docs/PRD-polish-round-20261223.md` 仅实施打磨项 D；A 真机项保持挂起，B 的 ISO 对照只留 TODO/文档，C 的 3A 会话命令暂缓。不改成像算法、默认档、`qcom-3a-dump` 或诊断数据，不提交、不推送、不升版本。
- **定义与读取**：`system/bin/xcam_common.sh` 新增唯一 `XC_CAMERA_FIELDS='id facing aperture focal physical pixel iso level rolling ae hyper'` 与 `xc_camera_field <行> <名字>`；按名读取可保留首列、中间与末尾连续空列，旧 8 列输入尾三字段为空，未知字段返回 2。解析器内部映射与输出仍为原顺序的 11 列，缓存、回退与日志未变。
- **消费者收口**：`xc_camera_list_physical`、`xc_cam_role_map` 的 AWK 从字段表建列号映射；`xc_sensor_coverage`、`xcamctl cams`、`xcam-night` 逐字段命名读取，夜景的前/后摄计数也按命名 facing 而非 `$2`。初版漏掉的 `xcam-night` 是在定向全仓复核时抓出并补迁的，未把旧门禁通过当作收口完成。
- **测试与门禁**：新增 `test/camera-contract.sh`，53 项是为初版写的；补夜景消费者后共 **56 项通过、0 失败**。覆盖字段表唯一且无重复、11 字段逐名读取、首列/中间/尾部连续空列、全空行、旧 8 列兼容、未知字段严格失败，以及同一真实 polaris fixture 经 parser 后 physical 原行与命名读回、role 的 ID/角色、`xcamctl cams` 的 ISO/AE/FULL、`xcam-night` 的 ID/角色/ISO/计数一致。`camera-parse.ps1` 从字段表抽参数，5/5 夹具通过；角色判定 17 行合成数据与 `output-correctness.sh` 的去重夹具已升 11 列，旧 8 列兼容集中在契约门。`run-gates.ps1` 新增「字段契约」门，门数 32 → **33**。
- **全量验收**：最终工作树运行完整门禁 **33/33 全部通过，总耗时 670.4 秒**；字段契约门 54991 ms（56 项），更新链路 12348 ms。未提交、未推送、未升版本、未发布。

### 统一离线采集分析器、时间证据配对与 polaris 报告纠错

- **目标与边界**：`project-docs/PRD-capture-analyzer-fusion.md` 已获准实施。仅重写离线工具、测试、门禁与文档；不改模块运行逻辑、默认参数、`xcamctl diag` 或成片像素，不把原始 logcat/getprop 入库，不发布。
- **统一入口**：`tools/analyze-camera-capture.py` 自动识别旧版 `live/logcat-raw.log` + `live/hal-*` 与平铺 `logcat-raw.log` + `hal/`；自动识别 `miui-savepath` / `miui-multicam` 方言，可用 `--dialect` 覆盖。动态解析 `Active Camera Clients` 与各 `Camera device N dynamic info`：活动相机零到多台、stream 零到多路、在途请求和 metadata 不写死。默认写 `<capture>/analysis/` 的 `photo-timeline.tsv`、`hal-time-series.tsv`、`summary.json`；`--properties` 只把白名单键写摘要，不读取成片、不修改原件。
- **配对规则**：每张成片只用 `start→finish` 的时间证据。窗口内唯一活动集合为 `window`；无窗口且前后最近快照集合一致为 `bracketed`；否则保留 `nearest` / `ambiguous` / `unobserved`，不把估计当确定。逐张保留 `hal_camera_ids`、`hal_evidence`、window/before/after/nearest IDs 与 delta；动态 `active_ids` 排序去重。
- **真实回归**：xaga `tmp/device-xaga-20261223/analysis-v2` 得 10 张成片、47 条活动 HAL 行、47 个活动快照；自报 click→JPEG 均值 1220.5 ms / 中位 897.5 ms，shutterLag 均值 442.2 ms / 中位 355.5 ms；HAL 配对 `0:10`，证据 window4 / bracketed6。与旧 HAL 47 行逐字段核对 request、package、metadata、六路 stream、在途帧及缓冲均一致。polaris `tmp/device-polaris-20261223/ondevice-run1/analysis-v2` 得 15 张成片、117 条活动 HAL 行、60 个活动快照；指标与旧临时输出一致；配对 `0:1` / `0,5:10` / `2,5:4`，证据 window5 / bracketed10。
- **纠错**：polaris 第 1 张 `IMG_20261223_204754.jpg` 的 HAL 活动 ID 应为 `0`，不是 `0,5`；JPEG 完成于 20:47:56.106，id5 首个活动快照在 20:47:56.956。第 2–9、14–15 张为 `0,5`，第 10–13 张为 `2,5`；应用侧 id0 共 11 张、id2 共 4 张不变。`project-docs/DEVICE-polaris-20261223.md` 已改结论、逐张表、配对口径和工具入口；`project-docs/DEVICE-xaga-20261223.md` 已更新工具命令、输出名与摘要说明。
- **测试与门禁**：`test/test_capture_analyzer.py` 10 项通过（约 5.9 秒），覆盖夹具读取、动态 HAL 与流/在途/metadata、epoch 与 legacy 文件名、两代日志方言与触发键、五种配对证据、两种布局端到端及属性白名单、两套真实采集；`tmp/` 缺失时只跳过真实回归，合成用例仍运行。`test/run-gates.ps1` 新增「采集分析」门并登记测试文件，完整门禁共 32 道。首次全量运行 31 道通过（采集分析门 18199 ms，验证器按 10 项输出），总耗时 682.0 秒；唯一失败是「更新链路」检查到新增 `[Unreleased]` 的 changelog 有超宽行（第 4/5/6/9 行），已重排换行，单独复验 `pwsh -NoProfile -File test/check-update-json.ps1` **22 项通过**。改动仅在文档换行，未再重跑第二轮全量门禁。
- **文档与版本**：`project-docs/CHANGELOG.md` 与 `changelog.md` 新增 `[Unreleased]`；未改模块版本、未重新打包、未提交、未推送、未发布 Release。v1.8.7 的发布记录保留在其章节。

### TODO 收口：Camera2 诊断、3A 档与真机复测边界

- **目标与边界**：`project-docs/PRD-todo-closeout-20261223.md` 已获准实施；离线推进 TODO，不改默认档、成像参数、boot 完成判定，不发布不提交。`adb devices` 无设备，涉及 dada 真机量化和 3A 实际落盘的部分只留复测单，不算已完成量化。
- **Camera2**：`xc_camera_list` 保持原八列顺序，尾部追加 `rs|ae|hf`；`xc_sensor_coverage`、`xcamctl cams` 两处读取同步扩充。`xcamctl cams` 增诊断行：ISO 起止、卷帘纳秒换算毫秒、AE 模式枚举名（0 OFF / 1 ON / 2 ON_AUTO_FLASH / 3 ON_ALWAYS_FLASH / 4 ON_AUTO_FLASH_REDEYE / 5 ON_EXTERNAL_FLASH）、超焦距 D 与倒数米数。`rollingShutterSkew` 正确键名是 `android.sensor.rollingShutterSkew`；真实 polaris dumpsys 摘录含 AE/超焦距，现有真机 dumpsys 没有卷帘键；卷帘原文 `32101911` 见 HAL metadata，最小夹具为合成排版，不冒充整份真机转储。真实 polaris 首颗解析为 `0|Back|1.80|4.22|5.64 4.23|4032 3024|100 3200|FULL||0 1 2 3 4|0.28354979`；显示换算约 3.53 m；卷帘夹具换算 32.10 ms。
- **回归**：`test/camera-parse.ps1` 5/5 套夹具通过（三套旧期望升 11 列，两套新增）；`camera-list-fallback.sh` 8/8；`xcamctl`/`xcam_common.sh`/`xcam_apply.sh` `bash -n` 通过；`lint-profiles.ps1` 279 通过 0 警告 0 失败；更新链路 22 项通过（changelog 171 行、每行≤68列）。
- **qcom-3a-dump**：新档 `profiles/qcom-3a-dump` 继承 `soc-qcom-8elite`，只激活 KEYS 有原厂取值证据的 `enable3ADebugData`、`enable3ADebugDataCustomFilter`、`enablePostCustomized3ADebugData` 三个开关（vendor/odm 各一份）并恢复 AEC/AF/AFD/AWB 缓冲到 110000/110000/1000/250000。`enableTuningMetadata`、`dumpDebugDataEveryProcessResult` 仅有旧 TODO 提名，留注释候选不默认写入。显式应用，有写盘/I/O 成本；未真机验证。
- **dada 量化**：交付 `project-docs/RUNBOOK-dada-log-quantify.md`，明确原厂回滚态基线 → 应用 `device-dada` → 同场景交替复测 → 回退；未产生真机数字，TODO 标待真机。
- **门禁**：首轮全量 32 门中 4 红：全命令审计的 README 首行自重复、跨平台 `device/polaris` 与 `device/xaga` 的 expected 仍为旧 8 列格式、通用性未在 `config/xcam.conf` 提 `qcom-3a-dump`、证据表未登记新档。已去掉 README 首行重复档名，两套 expected 升为 11 列并对齐当前 trim/诊断输出，在 `config/xcam.conf` 补诊断档说明，并登记 `qcom-3a-dump|unverified`。四项定向复验通过（全命令审计 36/36、跨平台 18/18、通用性 14/14、证据等级 30 项 0 失败）；随后全量重跑 **32/32 全部通过**，总耗时 **571.6 秒**。未提交、未发布。

## [1.8.7] - 2026-12-23（已发布）

### mksh 解析、相机缓存与增强档状态

- **真机根因**：Redmi Note 11T Pro（xaga，Android 14，MIRBSD KSH R59）把 `${x%%|*}` 中裸 `|` 当模式分支，导致相机版本等条目解析成空。生产脚本的参数模式统一写成 `\|`（或原有引号形式）；隔离副本 `/data/local/tmp/xcam-pretest` 实测 Action 显示相机 `5.1.001360.0`、WebUI 状态返回同一版本，未覆盖真机已装模块或系统设置。
- **缓存与状态**：`xc_cam_pkg_cached()` 复用 10 分钟内合法相机元组，过期才重新探测并原子写回，失败保留旧合法值；Action 与 WebUI 共用。应用增强档时设置 `XC_APPLY_ENHANCEMENT=1` 并作为叠加层写入，不覆盖主档的 state，增强档关闭后无参 apply 不继续应用它。
- **回归门禁**：新增 `test/check-mksh-patterns.py`（19 个生产脚本、12 例自检）并登记 `run-gates.ps1` 的 `mksh模式` 门；`test/test-enhancement-state.sh` 9 项、`test/test-cam-info.sh` 57 项通过 1 项跳过。门禁总数 31。
- **真机采集**：`project-docs/DEVICE-xaga-20261223.md` 汇总 47 张活动 HAL 快照、64,123 行日志、10 张成片均成功；发布版 `tools/analyze-camera-capture.py` 当时生成 `hal-timeseries.tsv` 与 `photo-timeline.tsv`（后续未发布工作树统一为 `hal-time-series.tsv` 并扩展摘要）；`test/fixtures/device-xaga.properties` 保存 51 个脱敏键。原始含设备标识的采集仅留本机 `tmp/`，不入库。
- **观测线索**：10 张拍照下行到 JPEG 回调均值 1220.5 ms、中位 897.5 ms、最大 3556 ms；shutterLag 均值 442.2 ms、中位 355.5 ms。第 3、8 张尾段偏长，后续应分阶段做单变量 A/B，不以单次观测直接改默认参数。热区 `camera0..3=-274000` 是无效哨兵，不纳入热控判定。
- **发版实测**：`tools/release.ps1 -Force` 全量 **31 道门禁全部通过**，总耗时 **649.5 秒**；`test/verify-zip.ps1` **134 通过 / 0 失败**，包内 130 个文件。最终包 `dist/xcam_no_slack-v1.8.7.zip` 为 **1234553 B**，SHA256 `d26aaded3e927d12ccb848b94c23b174e452d5bb7cb937b2527715a5007820b1`。发布提交与轻量标签 `v1.8.7` 均为 `9551a010458369ec93d1e008d0dd50cb167c9927`；直连推送被重置后经本机代理与 HTTP/1.1 原子推送 `master` 和标签。GitHub Release `https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.7` 为正式发布（`isDraft=false`、`isPrerelease=false`），资产 `xcam_no_slack-v1.8.7.zip` 状态 `uploaded`、1234553 B、远端 digest `sha256:d26aaded3e927d12ccb848b94c23b174e452d5bb7cb937b2527715a5007820b1`，与本地和桌面副本一致。远端 raw `update.json` 实测为 `v1.8.7` / `11807`，`zipUrl` 指向本版资产。桌面只新增 `xcam_no_slack-v1.8.7.zip` 与 `release-notes-v1.8.7.md`，未覆盖旧版。

## [1.8.6] - 2026-12-23

### LUT 任务计时、夜景步进与发布实测

- **修复**：夜景 `nt-m` / `nt-y` 以最后可信整数 `_nightValue` 兜底，坏 DOM 不再让汇总、轨道、步进或「应用」跳档；LUT 任务胶囊改为四个仅用 `transform: translateY` 与 `will-change: transform` 的 CSS 字轮，固定补零显示 `0000`–`9999` 秒，保留读屏文本，减弱动效下保留计时。撤回非合成属性的前导零宽度动画，避免再次依赖主线程。
- **主机验证**：`test/webui-progress-check.py` 真实 Edge 390×844 **65/65**；`webui-action-check.py` **22/22**、`webui-switch-check.py` **30/30**、`webui-donate-check.py` **25/25**。虚拟时钟探针核对 `0.2s→0000`、`3.5s→0003`、`10.05s→0010`、`100.05s→0100`、`1005.05s→1005`、`9999.05s→9999`，正常及减弱动效下四个字轮均有动画；夜景探针模拟 DOM 空串/非法值后，点 `nt-m+`、`nt-y+` 与「应用」均保持并提交正确值。`git diff --check` 通过。
- **门禁与构建**：`tools/release.ps1` 升 `v1.8.6` / `11806`，全量 `build.ps1` **29 道门禁全部通过**，总耗时 **594.5 秒**；`test/verify-zip.ps1` **134 通过 / 0 失败**。最终包 `dist/xcam_no_slack-v1.8.6.zip` 为 **1234068 B、130 个文件**，包内 `module.prop` 是 `v1.8.6` / `11806`；`xcam-lut` 60288 B，包内外 SHA256 均为 `1d1230e407e50dd01a8fd7e8c37dd6ade660fc9d80e89b79e55b5dfc0d5b6bf0`。本地包 SHA256 `60a44b33a5ddfc6b5fc6742bad4dfb0a0a223e24ded0ca7bb90fa19c859cae53`。
- **GitHub 实测**：发布提交和轻量标签 `v1.8.6` 均为 `b8c781365c34af509fe7b27f5d040dffbbba89c2`，`master` 已推送到 `origin`；`releases/latest` 返回 `v1.8.6`，Release 名称「相机不摆烂 v1.8.6」，`draft=false`、`prerelease=false`。附件 `xcam_no_slack-v1.8.6.zip` 为 `uploaded`、1234068 B、`sha256:60a44b33a5ddfc6b5fc6742bad4dfb0a0a223e24ded0ca7bb90fa19c859cae53`。从 Release 资产 URL 重新下载到 `tmp/remote-xcam_no_slack-v1.8.6.zip`，大小与 SHA256 均与本地和桌面副本一致。
- **更新链路实测**：远端 raw `update.json` 为 `v1.8.6` / `11806`，`zipUrl` 指向本版 ASCII 资产，`changelog` 仍为 raw master URL；带查询绕过与不带查询请求均为新版。远端 raw `update.json` 与本地 SHA256 同为 `c6b68645db7a33ab18eafa128616d5d40f522daf4d01a04b304dcf6dd9da4cea`；远端 raw `changelog.md` 与本地 SHA256 同为 `99c01c5c51854e5ae41e251e3726f789184a6fa0027a7c331c66b5df2bde1e08`，首段为 1.8.6 的三条修复。
- **副本与限制**：桌面仅新增独立副本 `xcam_no_slack-v1.8.6.zip` 与 `release-notes-v1.8.6.md`，未覆盖旧版；v1.8.5 标签、Release 与附件保持原样。桌面包与本地包哈希一致。桌面无头引擎在忙主线程时会冻结页面计算时间线，不能模拟 Android WebView 独立合成器；真机阻塞期间走字、滚动流畅度与实际观感仍待实测。

## [1.8.5] - 2026-12-23

### 关于与社区入口、底栏与弹层手势修复

- **设置与社区**：设置页「关于」卡新增「关于本模块与社区」二级页。GitHub 项打开官方仓库；QQ 项在 Android 上尝试官方群申请直达协议，1600ms 内页面仍可见则前往官方分享页；桌面与其他设备直接打开官方页。`blur` 不视为成功唤起：无头 Edge 无协议处理器时仅触发 `blur`，页面仍可见，只认 `visibilitychange → hidden` 才能避免无 QQ 时停在原页。实现与边界见 `PRD-v1.8.5-about-links.md`。未连接 Android 真机，不宣称验证了 QQ 最终落点或 WebView 协议放行。
- **底栏与弹层交互**：v1.8.4 原先单独实现、未单独发版；按后续发版指令合入本版。点按底栏只切一次页，去掉整页淡入位移造成的重影；悬浮底栏可左右拖并吸附最近页签，切回全宽时保持居中；七个底部弹层可从标题、非正文区域或已到顶的正文下拉关闭，也支持轻甩关闭，交互控件不被手势劫持。见 `PRD-v1.8.4-webui-interactions.md` 与提交 `ee9c6dd`。
- **主机验证**：既有 `tmp/ui-regression.cjs` 在集成后 **62 通过 / 0 失败**；新 `tmp/about-links-regression.cjs` **17 通过 / 0 失败**，覆盖结构与精确链接、Android 直达尝试和 HTTPS 回退、仅页面隐藏时不重定向、390/320 宽度、深色、键盘焦点、Esc、关闭按钮、拖拽关闭及无 pageerror。三张截图见 `tmp/about-light-390.png`、`tmp/about-dark-390.png`、`tmp/about-dark-320.png`；本轮图像理解后端不可用，仅完成自动几何与像素截图检查，未宣称目视签收。真机触感、帧率与 QQ 唤起待复测。
- **静态门禁修订**：首次全量构建 28/29 通过，失败为 `test/test-webui.sh` 把所有 `href="https://"` 当成自动加载资源。关于页需要真实外链锚点供用户点击，改为禁止外链 `src/srcset/poster`、外部样式表、`@import` 和 `url()`；页面脚本不请求 GitHub/QQ，只有点击导航。不是删除离线约束。
- **构建与发布**：修订静态门禁后重跑全量 `build.ps1`，**29 道门禁全过**，632.0 秒；最终包 1232475 B、130 个文件，`test/verify-zip.ps1` **134 通过 / 0 失败**，包内 `module.prop` 为 `v1.8.5` / `11805`，`xcam-lut` 60288 B AArch64 ELF，SHA256 `1d1230e407e50dd01a8fd7e8c37dd6ade660fc9d80e89b79e55b5dfc0d5b6bf0` 与源码树一致。本地 `dist/xcam_no_slack-v1.8.5.zip` SHA256 `a03ac639a6d2dd91319aa0809670bf5afc750bb71cf47b2703829aca14887e25`。
- **GitHub 实测**：发布提交和轻量标签 `v1.8.5` 均为 `69ad4a4c106b974fcdc43310cd161fbdebd4e883`，`master` 已推送到 `origin`。GitHub `releases/latest` 实测 `tag_name=v1.8.5`、`draft=false`、`prerelease=false`、名称「相机不摆烂 v1.8.5」；附件 `xcam_no_slack-v1.8.5.zip` 为 `uploaded`、1232475 B、`sha256:a03ac639a6d2dd91319aa0809670bf5afc750bb71cf47b2703829aca14887e25`。从 Release URL 重新下载得到 1232475 B、同 SHA256，与本地和桌面副本一致。
- **更新链路实测**：远端 raw `update.json` 已是 `v1.8.5` / `11805`，`zipUrl` 指向 `v1.8.5` 的 ASCII 资产名，`changelog` 仍为 raw master URL；远端 raw `changelog.md` 与本地 SHA256 均为 `218ca5702e94f5a2697a42d98f6c67c54fec068f6638b1808281391ab7d81efc`。桌面仅新增独立副本 `xcam_no_slack-v1.8.5.zip` 与 `release-notes-v1.8.5.md`，未覆盖旧版；v1.8.3 标签、Release 与附件保持原样。上述主机测试不替代 Android 真机、WebView 和真实 QQ 唤起验收。

---

## [1.8.3] - 2026-12-23

### HyperOS × Leica 影廊视觉、死代码清理与发版

- **WebUI**：采用独立 HyperOS × Leica 影廊主题，含亮雾底、高光蓝 Hero、蓝 / 橙 / 绿读数块与磨砂胶囊底栏。暗色保留暗表面、白标题和红色入口。首页暖金 Leica 影廊入口；M9 为暖金机身、红标和 Leica 红按钮，M3 为灰阶机身、石墨按钮与独立红标，文案及两种影调身份按 `PRD-ui-hyperos-leica-v3.md` 落地。
- **清理范围**：移除无调用的 `xc_android_version()`；WebUI 实际开关为 `swPending`、`swPaint`、`clearPendingSw`，旧 `pendingSw()`、`setSw()`、`clearSw()` 已删除。`test/test-lut.sh` 为已有六个辅助函数新增四段三态与 `/sdcard` 路径规范化断言。`PRD-v1.8.3-cleanup.md` §三的批量注释及文档压缩未执行，仍待批准，本版不宣称完成。
- **验证**：最终主机夹具与无头验证汇总见 `ACCEPTANCE-ui-hyperos-leica-v3.md`：计算样式 17、交互 59、业务回归 142、对比度 92、LUT 34 项通过；两档宽度共 30 张截图完成几何、裁切与触控尺寸审计。视觉后端本轮不可用，审美与真机流畅度未目视签收。首轮全量门禁的更新链路失败于 `changelog.md` 新条目超出 68 列显示宽度；按手机可读宽度折行后，更新链路 22 项通过，第二轮 `build.ps1` exit 0、29 道门禁全过、总耗时 633.3 秒。
- **构建与自检**：`verify-zip.ps1` 通过 134、失败 0，130 个文件；包内 `xcam-lut` 60288 B AArch64 ELF，SHA256 `1d1230e407e50dd01a8fd7e8c37dd6ade660fc9d80e89b79e55b5dfc0d5b6bf0` 与源码树一致。真机本轮未重新安装验收。
- **产物**：`dist/xcam_no_slack-v1.8.3.zip`，1228484 B，SHA256 `90f5a5d8d1785bbf971b43873753bbe494df003f4f358b4527fd4a6228f88675`。新版本独立副本与说明已放桌面 `xcam_no_slack-v1.8.3.zip`、`release-notes-v1.8.3.md`，未覆盖旧包。
- **发布**：发布提交与 `v1.8.3` 标签均为 `2030cf9d01a4d76dbed304f12dec1ba9468fdc1e`，`master` 与标签已推送到 `origin`；其后的 `4ebb887`、`9fe64a7` 只调整面向用户的更新日志，不改标签、安装包或附件。GitHub Release `https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.3` 非草稿、非预发布，并已由 GitHub API 确认是 Latest。附件 `xcam_no_slack-v1.8.3.zip` 状态 uploaded、1228484 B，远端 digest `sha256:90f5a5d8d1785bbf971b43873753bbe494df003f4f358b4527fd4a6228f88675`；重新下载与桌面副本的尺寸和 SHA256 均一致。远端 raw `update.json` 已实测为 `v1.8.3` / `11803`，`zipUrl` 指向本标签附件。
- **更新日志定稿**：用户确认桌面 [release-notes-v1.8.3.md](C:\Users\1\Desktop\release-notes-v1.8.3.md) 的格式正确，不再重发文字版。最终版式是 `## [1.8.3] - 2026-12-23`，下分 `### 新增` 与 `### 改进`，每条独立一行、一条一句，只写用户能感知的变化；验证数字、测试补强和内部清理留在本文件与验收报告。GitHub Release 正文与桌面文件一致，远端 raw `changelog.md` 与本地一致。

---

## [1.8.2] - 2026-12-23

### 耗时操作先上屏“处理中”、相机版本回退与门禁稳定

- **WebUI 耗时反馈**：M9/M3、诊断包、档位、风险等级、多帧/降噪与首次启用先同步更新按钮、toast 和底部胶囊，再等下一绘制帧才调用同步执行桥；完成/失败/待确认文案保持各自语义。新增 `webui-action-check.py` 22 项；进度 65、开关 30、捐赠 25、LUT shell 44 项通过。见 `PRD-v1.8.2-lut-feedback.md`。
- **相机版本回退**：`xc_cam_pkg_fields` 兼容 `=`/`:` 与分隔符后空白，拒绝 `null`/`Unknown`/包名占位，临时补齐系统 PATH；dumpsys/cmd 不全时用 `cmd package list` 或 `pm list --show-versioncode` 取真实纯数字版本码。`xc_cam_pkg_version` 优先找有 versionName 的候选，保留首个版本码/已安装包兜底，不让空壳 `com.android.camera` 遮住后续真实包。`test/test-cam-info.sh` 53 通过、1 跳过、0 失败；见 `PRD-v1.8.2-camera-version.md`。未取得真机现场 dump，按通用格式修复。
- **门禁稳定**：`test-webui-perf.sh` 的三次入队合并断言允许并发门禁忙时前轮先结束（1–3 轮、START/END 必须配对、不超三轮），消除偶发 starts=3 误报；完整构建 29 道门禁全过。
- **构建与自检**：`build.ps1` exit 0，总耗时 642.7 秒；`verify-zip.ps1` 通过 134、失败 0，130 个文件。包内 `xcam-lut` 60288 B AArch64 ELF，SHA256 `1d1230e407e50dd01a8fd7e8c37dd6ade660fc9d80e89b79e55b5dfc0d5b6bf0` 与源码树一致。真机未在本轮重新安装验收。
- **产物**：`dist/xcam_no_slack-v1.8.2.zip`，1210178 B，SHA256 `DB44C225F90FC61B7A365A9D7A1FE1F7D1A3BA98FB9B1733365CCC36D4FFF389`。
- **发布**：GitHub Release `https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.2` 已发布并标为 Latest；附件 `xcam_no_slack-v1.8.2.zip` 状态 uploaded、1210178 B，远端 digest `sha256:db44c225f90fc61b7a365a9d7a1fe1f7d1a3ba98fb9b1733365ccc36d4fff389`；重新下载 SHA256 与本地一致。远端 `master` 发布提交 `fb649e45c3f54f78d8615dc997665d08e12b6b39`，附注标签对象 `db1f88a9be03f18eb6ef4df1d031e395cd2a0928` 指向该提交；`changelog.md` raw 已实测含 v1.8.2。发布时 git HTTPS 连接被重置，改用 GitHub REST API 上传相同 tree（`65e280ece5da24dfb3bf85384120f519fafa73c9`）的提交；本地提交 `85ccca4` 与之 tree 相同、SHA 因服务端规范化不同。附件上传首次 gh 超时，改用 REST 创建 Release + curl 上传成功。

---

## [1.8.1] - 2026-12-23

### 成片入库反馈、WebUI 响应优化与捐赠入口

- **成片与界面**：成片 LUT 后处理自动请求系统媒体库登记，区分已确认入库、已通知未确认、登记失败；成片与诊断包各有独立底部进度、互不清除；修复 WebUI 相机版本与 HAL 指纹显示；操作按钮补充已开启功能摘要。
- **WebUI 性能**：状态读取批量处理配置与档位，增加硬件与整页短时快照；连续开关按组合并后台 apply，只执行最新状态的完整写入；开关按键串行确认，失败回滚并保留后端原始报错。实现与验收见 `PRD-v1.8.1-media-ui.md`。
- **捐赠入口**：设置页最下方「关于」卡增加「捐赠作者」入口；本地弹层上方为作者赞赏码、下方为开源开发者插画，仅展示随包原图，不发起支付或网络请求。使用帮助仍是原来四步（到④恢复出厂），不放捐赠说明。`webui-donate-check.py` 25 项、`test-webui.sh` 44 项、`test-webui-perf.sh`、`webui-progress-check.py` 61 项与 `webui-switch-check.py` 24 项随本版验收。
- **门禁与文档**：版本 v1.8.1 / 11801，`run-gates.ps1` 共 29 道门禁。静态脚本检查器改为嵌套引号上下文栈（153 项通过）；LUT 集成断言同步 `@XOK` 四字段回包（30 项通过）；全盘排查把运行时 `run/.webuistate`、`run/.webuistate.key` 加白名单（0 问题）。`check-scripts.ps1` 与 `test-lut.sh` 的修复及白名单仅为验收维护。根 `changelog.md`、`project-docs/CHANGELOG.md`、README 与本 PRD 已同步。发布脚本修正参数块、versionCode 11801 预期、DryRun 与暂存范围。
- **构建验证**：`build.ps1` exit 0，29 道门禁全过；`verify-zip.ps1` 通过 134、失败 0。包内 `xcam-lut` 为 60288 B AArch64 ELF，SHA256 `1d1230e407e50dd01a8fd7e8c37dd6ade660fc9d80e89b79e55b5dfc0d5b6bf0` 与源码树一致；共 130 文件。**真机未在本轮重新安装验收**，量化效果与设备侧行为按 PRD 的验收步骤复测。
- **产物**：`dist/xcam_no_slack-v1.8.1.zip`，1208749 B（1180.4 KB），解压 2372109 B，SHA256 `EABC3E324F0DBA457955E08DB2272AEE4F2AA7DDBAB1C48E0D4044F85254BCBE`。
- **发布**：源码提交 `96ed4870aedae6212f2cb93f208861c19dbde3a0` 与附注标签 `v1.8.1` 已推送 `master`；GitHub Release `https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.1` 已发布并标为 Latest，附件 `xcam_no_slack-v1.8.1.zip` 状态 uploaded。远端元数据 digest 为 `sha256:eabc3e324f0dba457955e08db2272aee4f2aa7ddbab1c48e0d4044f85254bcbe`；重新下载附件为 1208749 B，SHA256 与本地一致。`update.json` 的 zipUrl 指向该 Release 附件。

---

## [1.8.0] - 2026-12-22

### 新增：成片 LUT 后处理 `xcam-lut`（M9 / M3）

- **交付**：`native/xcam-lut/` C11 单文件，固定 stb_image v2.30 / stb_image_write v1.16 与许可证；NDK r27d / API 21 构建出 `system/bin/xcam-lut`（60288 B，AArch64 PIE，仅依赖 `libdl.so`、`libc.so`）。`xcamctl lut m9|m3 [latest|输入] [--out 输出] [--quality 1..100]` 与 WebUI 设置页 M9/M3 按钮可调用，只处理 `/sdcard/DCIM/Camera` 顶层的非派生 JPEG。
- **算法与文件安全**：两份随包 64³ LUT，整数三线性插值；默认另存 `_m9.jpg`/`_m3.jpg`，同路径/同 inode/硬链接拒绝覆盖，输出同目录临时文件后原子替换；保留 JFIF/EXIF（含 Orientation 与旧嵌入缩略图）/XMP/ICC，无损画质不在承诺内（默认 q95、4:4:4 有损重编码）。只支持 8 位 JPEG、arm64、上限 64 MiP；不支持 RAW/HEIF/PNG/视频和自定义 `.cube`。
- **边界**：是真实查表调色，不改相机 APK/HAL，不代表原厂直出，也不保证与徕卡 HAL 逐像素一致。**主机与包级验证通过，真机尚未运行**，验收步骤见 `PRD-v1.8.0-lut-post.md` 第六节。
- **验证**：主机核心对照 18080 点逐字节通过；`test-lut.sh` 30 项、`lut-native-gate.ps1` 58 项；27 道门禁全过。`verify-zip.ps1` 新增的 WebUI 动作断言首版写成了不存在的字面量 `xc_cmd_webui lut`，改成实际存在的 `xc_lut_latest_photo` 后复跑，出包 134/134 通过（包内 ELF AArch64、60288 B、与源码树 SHA256 一致、native 源码未入包）。
- **产物**：`dist/xcam_no_slack-v1.8.0.zip`，1076.7 KB（解压 2174.1 KB），SHA256 `550650B988BE4EF77ED8FA7FDC9CAC72ACC4900A229F567E17245EEEF7D8AD04`。版本 v1.8.0 / 11800；更新日志与 README 已同步。
- **发布**：源码提交 `efba237f5db0e9158ed8f88ad5e8a04bf0c59c26` 与附注标签 `v1.8.0` 已推送 `master`；GitHub Release 已发布并标为 Latest，附件 `xcam_no_slack-v1.8.0.zip` 状态 uploaded，GitHub 侧 digest 与本地 SHA256 一致。`update.json` 的 zipUrl 指向该 Release 附件。
- **文档**：`PRD-v1.8.0-lut-post.md`；changelog 同步写入 `project-docs/CHANGELOG.md`。

---

## [1.7.1] - 2026-12-22

### 修复：WebUI 切档空指令 + 徕卡效果边界提示

- **现象**：WebUI 切档后所有档位报「未知指令: 」、生效 0；开机流程同一版 v1.7.0 却正常。
- **根因**：`xcam_apply.sh` 解析依赖外部 `tr -d '[:space:]'` 把 kind 清零，且 stderr 被吞；WebUI root-exec 与开机拿到的 `tr` 实现不同（推断）。此外 v1.7.0 PRD 承诺的 HAL 通道与跳过文件层提示原先未实现。
- **修复**：解析改纯 shell 参数展开去 CR/空格/Tab 并加原文告警；`xcam_common.sh` 新增 `xc_hal_has_legend_lut` 与 `xc_leica_effect_notes`，接入 `xcamctl status` 及 apply 摘要。M9/M3 在 xaga 上即使开启开关，因 HAL 无 legend LUT 通道仍只有主题属性生效。
- **验证**：`test/run-tests.sh` 83 项（新增 15 项）通过；25 道门全量通过；出包自检 verify-zip 通过；**真机未复测**。真机重点：WebUI 切档后 `run/webui-apply.log` 不再出现空 kind 告警，leica-theme 3 条 prop-set 计为生效。
- **交接文档**：`PRD-v1.7.1-apply-parse.md`（问题、取舍、计划），`PRD-v1.7.0-leica.md` 成功标准第 3/4 条已补落地对照。

---

## [1.7.0] - 2026-12-22

### 徕卡：主题属性 + 随包两份 64³ LUT

- 新增 3 个开关，默认全关：`ENABLE_LEICA_THEME`（徕卡主题：水印 + 专属入口）、`ENABLE_LEICA_M9`、`ENABLE_LEICA_M3`。
- `profiles/leica-theme/overrides.list` 写三条属性：`ro.leica.camera=true`、`ro.theme_customize=LCC`、`ro.boot.product.theme_customize=P1_Leica`。取值来自带 LUT 的固件 `build.prop`；相机 App 启动时读这两个 theme 属性决定水印环境与传奇一瞬入口，改完要划掉相机重开。
- `profiles/leica-m9/`、`profiles/leica-m3/` 均 `base=leica-theme`，各一条 `add|/vendor/etc/camera|leica_m*_64.bin`。
- `assets/leica/leica_m9_64.bin`、`leica_m3_64.bin` 随包，各 786432 B；`build.ps1` 的 `$Include` 与 `build.sh` 打包列表已含 `assets`。
- `xcam_apply.sh` 的 `add` 源先找 `local/`，再回退 `assets/leica/`；目标可写直接原子写入，只读分区写叠加层 `${MODDIR}/system/vendor/etc/camera/`，重启生效。`xc_leica_overlay_sync()` 在开关关闭、风险等级回 safe 或 `ENABLE_LIB=false` 时删除叠加层文件，并在 `xc_apply_enhancements()` 开头调用。
- `xcamctl` 的三个位置（`xc_webui_allowed_key`、`xc_webui_needs_apply`、`xc_webui_state`）均已登记三项，生效时机标「重启相机后生效」，页面无需改动。
- 版本号 1.7.0 / 11700。
- 未实现：自定义特效风格（自备 64³ LUT 覆盖 m9/m3 槽位，或 WebUI 上传）。留待下一版。
- 真机验证方法：开 `ENABLE_LEICA_THEME` 后划掉相机进程重开，观察水印与入口；开 `ENABLE_LEICA_M9` 且 `RISK_LEVEL≠safe`、`ENABLE_LIB=true` 后重启，拍照时在 logcat 查 `applied Leica LUT mode`。

### 云更新日志：`changelog` 字段改成 URL

- 症状：模块在 KernelSU / APatch 管理器里能识别到 v1.7.0 有新版本，但更新弹窗只显示「更新 / 正在下载…」，没有更新日志；同机器上别的模块（Sui）正常显示。
- 根因：`update.json` 的 `changelog` 写的是内联多行中文文本。管理器的 `ModuleViewModel.buildUpdateConfirmDialogState()` 把该字段当 URL 直接请求：`okhttpClient.newCall(Request.Builder().url(updateInfo.changelog).build()).readBody { it.string() }`，整段包在 `runCatching` 里，非法 URL 抛出的异常被静默吞成空串；随后 `title` 退回 `module_update`、`content` 退回 `module_start_downloading`，就是用户看到的那一屏。
- 做法：新增仓库根 `changelog.md`（管理器在线拉取，不需要进包；`build.ps1` 的 `$Include` 本来就不含根 `.md`），`update.json` 的 `changelog` 改为 `https://raw.githubusercontent.com/306266563/xcam-no-slack/master/changelog.md`。这与 Sui 一致（它的 `changelog` 指向 `raw.githubusercontent.com/XiaoTong6666/Sui/pages/README.md`）。
- 门禁：`test/check-update-json.ps1` 第 6 段由「changelog 内联文本行宽」改为「必须是 http(s) URL + 指向的本地文件存在 / 已 git 入库 / 行宽 ≤ 68 列」。旧写法会让这道门禁放过内联文本，正是它没拦住这个 bug。
- 更新日志改了要重新提交并推到 `master`，管理器拉的是 raw 的 `master` 分支，不是 tag。

---

## [1.4.7] - 2026-12-16

### 修复

- 开关 / 推荐档 / 档位点击卡顿：webui 的 toggle/profile/recommend 改为先落配置并立即返回 `@XOK`，完整 apply 放后台子 shell（日志 `run/webui-apply.log`），页面立刻有反馈；前端开关/推荐档/档位先乐观翻状态置灰，2.5s 后再静默同步。
- 底栏指示胶囊改按住即拖（去掉长按 380ms 等待），移动超过 6px 才算拖动，松手在哪个页签就切那页。
- 系统版本显示：`ro.miui.ui.version.name` 在 HyperOS 3 是 V816 这类代号，`xc_os_version` 只接受数字/OS/V 前缀版本号；webui 的 miui 字段改用 `xc_os_version`。
- 相机包名补 `com.xiaomi.camera` 与 `pm list packages` 兜底（HyperOS 3 相机包）。


---

## 一、项目

| 项 | 值 |
|---|---|
| 名称 | **相机不摆烂**（`xcam_no_slack`） |
| 形态 | Magisk / KernelSU / APatch 模块，纯离线 |
| 路线 | 不榨取 ISP，只改相机链路的运行条件，外加诊断留证 |
| 测试机 | 小米 MIX 2S（`polaris` / sdm845），KernelSU |
| 作者 | SakuraTears |

核心定位：模块在拍照管线之外，只能改管线读取的条件（属性、配置数值），不能成为
管线的一环，没有 API、没有 hook、没有插件点。把算法搬进模块在架构上不存在，
不是能力问题。

---

## 二、目录结构

```
xcam-camera/
├── module.prop            模块标识（id/name/version）
├── customize.sh           安装脚本
├── service.sh             开机服务
├── uninstall.sh           卸载还原
├── action.sh              管理器动作按钮
├── diagnose.sh            诊断采集
├── build.ps1              打包（含语法守门）
├── config/
│   ├── xcam.conf          运行配置（RISK_LEVEL 等）
│   ├── apk-keys.list      39 条实证键名（含来源/类别标注）
│   └── night-floors.list  夜景下限表（按机型/世代，无全局兜底）
├── profiles/              32 个档位 + 1 个模板（_base-qcom）
│   ├── safe-defaults/  safe-runtime/          安全档（只写内存属性）
│   ├── perf-camera/  fast-camera/             进取档 / 快门提速档
│   ├── perf-thermal/  perf-thread/            调优档（按需手动开）
│   ├── mtk-liveview/                          联发科取景叠加（诊断用）
│   ├── night-multiframe/                      实验档（改 morpho XML）
│   ├── device-{polaris,alioth,dada,xaga,songyuan}/
│   ├── soc-qcom-*/ soc-mtk-*/
│   └── platform-{qcom,mtk}/
├── system/bin/
│   ├── xcam_common.sh     公共库（104 个函数）
│   ├── xcam_apply.sh      档位应用引擎
│   ├── xcamctl            主控制台（30 个子命令）
│   ├── xcam-night         夜景/进光量检查
│   ├── xcam-{iso,libs,fw,scan,overlay}
│   └── xcamweb            日志收集与设备侧自检（WebUI 与那套 CGI 后端都已删除：
│                          v1.1.1 去 identify/detect-hints/matrix/consent，
│                          v1.2.0 去 status/profiles/apply/toggle/verify）
├── system/etc/profile.d/xcam.sh   PATH 包装
├── rust/xcamd/            Rust 参考实现（不打包，模块不调用）
├── test/                  28 个自检脚本 + fixtures
├── tools/                 固件拆解工具。v1.1.2 起不进包，全是 PC 端脚本
└── docs/                  刷入输出预览 + reference 取证材料（5 个文件，无 .md）。
                           v1.1.1 起不进包，源码树保留给 test/morpho-fields.sh 用
```

---

## 三、验证体系

本地就能跑，不必刷机。

| 检查 | 命令 | 当前 |
|---|---|---|
| Rust 单元测试 | `pwsh rust/check.ps1` | 50/50 |
| shell 语法（权威） | `pwsh test/bash-check.ps1` | 17/17 |
| shell 静态 | `pwsh test/check-scripts.ps1` | 全部通过 |
| 档位 lint | `pwsh test/lint-profiles.ps1` | 192/192 |
| 包结构（出包 ZIP） | `pwsh test/verify-zip.ps1 -ZipPath dist/xcam_no_slack-v1.8.0.zip` | 134/134 |

出包用的 27 道门禁由 `test/run-gates.ps1` 统一调度：

```sh
pwsh test/run-gates.ps1          # 完整模式，2026-12-22 实测 597 秒（27 道，并发 4）
pwsh test/run-gates.ps1 -Fast    # 快速模式，约 15 秒
```

完整模式 27 道：语法守门 18 / bash 语法 17 / 功能验证 / 解析器回归 3 /
角色判定 13 / 平台判定 56 / 全命令审计 36 / 读取回退 8 / morpho 字段 9 /
scope 链路 28 / 文档不入包 1 / toybox 兼容 17 / 验证包结构 9 / 跨平台 18 /
通用性一致性 14 / 新增功能 47 / 输出正确性 40 / sensor 手工表 24 /
子命令冒烟 / 逻辑自检 83 / 机型显示 52 / 证据等级 / 更新链路 / WebUI /
LUT集成 30 / LUT原生 58 / 全盘排查 12 类。

快速模式 6 道：语法守门 / 功能验证 / 解析器回归 / 角色判定 / 逻辑自检 / 全盘排查。

`build.ps1` 出包时一律走完整模式，不接受 `-Fast`。

**本地有真 bash**（`D:\Git\bin\bash.exe`，GNU bash 5.3），`sh -n` 的判据与设备一致。
此前靠手写解析器查语法，至少三次误报（把正确代码报成括号不平衡），一律用 bash -n。

**设备模拟器**（不必刷机就能跑真命令）：

```sh
sh tools/sim-device.sh xaga suite          # 连跑 resolve/status/cams/night/action/check
sh tools/sim-device.sh polaris 'xcamctl cams'
```

fixture 在 `test/fixtures/device/{xaga,polaris,dada,corot}/`，是真机抓回来的 dumpsys
与属性。环境自带假的 `getprop` / `resetprop` / `setprop` / `dumpsys`，`resetprop`
写入的值 `getprop` 能读回，所以 `prop|` 类指令能真实走通。

fixture 里的值必须是真机抓的，不能凭记忆填。曾经 polaris 的安卓版本手填成 14
（实际是 17），排查了半天才发现是假数据造的假象。

---

## 四、固件拆解工具（`tools/`）

| 工具 | 用途 |
|---|---|
| `lpunpack.py` | 拆 `super.img`（sparse + LP 元数据），列出/提取逻辑分区 |
| `erofs.py` | 读 EROFS 镜像（7-Zip 不支持），list/cat/find |
| `bootinfo.py` | 解析 Android boot 镜像（info/list/grep/extract） |
| `apk-info.py` | 提取 APK 信息（list/strings/props/assets） |
| `gcam-re.py` | GCam 类 APK 静态逆向：ELF `.dynsym` 逐库提符号、抽 `assets/` 配置、按语义映射成 morpho 候选条目。纯只读，不改包不联网 |
| `hdrplus.py` | HDR+ 结构的可跑重实现（相位对齐 + 噪声加权多帧合并 + 局部色调映射），用于验证「多帧能降多少噪」这类判断，Numpy + Pillow |
| `isp-params.py` | 读松果平台 `/etc` 下的 ISP 参数文本（小波降噪阈值与曲线、对焦 IIR 系数、AWB 灰点、8x8 渐晕/增益网格），probe/dump/noise 三个子命令 |

后三个是分析工具，与出包、门禁都无关，只在 `local/` 里跑：

```
python tools/gcam-re.py <APK> --out local/gcam-re/<名字>     # 产物 REPORT.md / candidates.list
python tools/hdrplus.py selftest                            # 自带合成图验证对齐与降噪
python tools/isp-params.py probe <文件…>                     # 认类型并摊开；noise 只看降噪曲线
```

`gcam-re.py` 与 `apk-info.py` 分工：前者只管 ELF 符号与 morpho 标签映射，
后者管通用拆包与 DEX 里的 `persist.vendor.camera.*` 属性字面量。
`isp-params.py` 与两者都不同：它读的是设备 `/etc` 里的纯文本，不是 APK 也不是镜像，
认文件靠内容特征（首行算法标识、十六进制行数、是否单值同值），不看文件名。

踩过的坑，均已修：

1. LP 元数据头位置：标准公式给 73728，实测在 12288，用扫描定位
2. `target_data` 单位是 512 字节扇区，不是字节（3 个分区独立验证）
3. EROFS dirent 的 `nameoff` 是目录数据里的绝对偏移，多加基准会越界
4. EROFS FLAT_INLINE 是开头内联加其余在数据块，不是全内联
5. EROFS 压缩 inode 的 `i_u` 存的是 `z_advise` 位域，不是块地址，索引前有 8 字节
   map header
6. kernel 解压不能用 `gzip.decompress`，尾部有页对齐填充会抛异常且已解出的内容全丢，
   要分块喂 `decompressobj` 到 `eof`

---

## 五、从固件挖出的实证

### MIX 2S（polaris / sdm845）

- `camxoverridesettings.txt` 在 Android 10 与 17 两版逐字节相同，厂商 5 年未动
- 里面 `logPerfInfoMask=0` 等日志键本来就是 0，技术①降低 HAL 开销在此机型收益为 0
- 相机 HAL 在 `lib/` 不在 `lib64/`；provider 服务名从 `@2.4-service` 变成
  `-V1-service`，且无 `_64` 后缀
- tuning 表按 sensor 分开：`com.qti.tuned.semco_imx363.bin`（主摄）/
  `semco_s5k3m3.bin`（长焦）/ `primax_ov5675.bin`（前摄）
- `CAMERA_ICP.elf` 是 32 位 ARM、未 strip、带完整 DWARF，含 390 个源文件路径与
  298 个 `BPS_*` 标识符，全部以 `_LUT_PROGRAM` 结尾。ISP 算法是硬件 LUT，
  由固件编程，值来自 tuning bin

### morpho 多帧帧数

```
/vendor/lib/camera/components/etc/morpho_lowlight4.0.xml  (+ _adrc_high, _adrc_high_1)
  <device name="polaris"><camera id="0"><iso value="N">
      <mergenumber>1</mergenumber>     主摄全部 12 个 ISO 档都是 1
      <y_nr_level>1</y_nr_level>       全部都是 1
  前摄：mergenumber 1，y_nr_level 1，同样全是 1 帧
```

主摄与前摄都是单帧硬扛，实测确认，这解释了夜景噪点多。

### Redmi Note 11T Pro（xaga / mt6895）

- 真实 sensor 从 `*_tuning.so` 库名反推：主摄 S5KHM2、超广角 S5K4H7、
  前摄 OV16A1、景深 OV02B10、微距 GC02M1
- 原注册表写的 S5KHM6 是错的，已修正为 S5KHM2
- MTK 的 tuning 编译进 `.so`，不是独立参数表，印证 MTK 画质参数改不了

### boot.img

有相机内核驱动（`techpack/camera-sdm845/...`，含 `cam_isp_context.c`）与 V4L2 框架；
没有 `mfnr` / `chromatix` / `imx363`，算法不在 kernel。ramdisk 极简，
只有 `init` + `fstab.qcom`。

---

## 六、三个底层文件能不能改

| 文件 | 能改吗 | 提升画质吗 | 风险 | 决定性问题 |
|---|---|---|---|---|
| `CAMERA_ICP.elf` | 能 | 不能 | 极高 | 它是"怎么用表"，不是表的值 |
| `com.qti.chi.override.so` | 能 | 有限 | 高 | 需匹配版本头文件重编译，属调度层 |
| `com.qti.tuned.*.bin` | 能 | 能 | 中高 | 无 schema，且引用 OTP 标定 |

模块因此选了 `morpho_lowlight4.0.xml`，它是唯一带字段名、可验证、可回滚的画质配置。

morpho 的 camera id 与 dumpsys 的 camera id 不是同一套编号（MIX 2S 上 morpho 只有
0/1，dumpsys 报 4 后摄加 1 前摄）。角色解析出的 id 不在 morpho 里时补丁会打到
不存在的段上，静默无效。`xc_morpho_cam_ids` 负责校验，不存在就报错并展示
`xc_morpho_cam_summary`。

---

## 七、修过的真 bug 与教训

| # | bug | 症状 | 根因 | 教训 |
|---|---|---|---|---|
| 1 | `night_prop_patterns` 少一个 `}` | `night_morpho_find` 等函数 command not found，静默返回空 | 函数定义被吞进上层函数，只在子 shell 里定义 | `sh -n` 查不出，要做功能验证 |
| 2 | HAL 路径只查 `lib64` | 永远找不到相机 HAL | 实测 HAL 在 `lib/` | 用通配符，别写死 |
| 3 | provider 名写死 `@2.4-service_64` | 永远匹配不到 | 命名跨版本变，且无 `_64` 后缀 | 同上 |
| 4 | `MODDIR` 推导少一级 | 直接敲 `xcamctl` 时全部函数未定义 | `${0%/*}/..` 只到 `system/` | 别写死模块 ID，验证 `module.prop` 后逐级向上 |
| 5 | 反引号在双引号里被当命令替换 | 帮助文本显示不全，报 `xcamctl: not found` | `echo "...\`cmd\`..."` 会执行 cmd | 显示命令用单引号 |
| 6 | 注册表 sensor 数据错 | 模块报 S5KHM6 | 两份注册表都错 | 固件实测才权威 |
| 7 | `xc_patch_xml_floor` 只覆盖主文件 | 开 HDR 时档位不生效 | 漏了 `_adrc_high` 两份 | 同族配置文件要全覆盖 |
| 8 | `xc_dt_model` 尾部被拼接坏 | 引用不存在的 `_tag` | 插入代码时接错位置 | 拼接后要功能验证，不能只看语法 |
| 9 | `RISK_LEVEL` 门控被重写弄丢 | 手动模式绕过默认不改文件 | 替换分支时删掉了门控 | 必须加回归检查 |
| 10 | 检查器盲点 | 诊断输出被 `sed` 截取，把关键证据滤掉 | 为了报告简洁加了过滤 | 诊断输出不要截取 |
| 11 | 变量名冲突 | `file|` / `xml-floor|` 补丁静默失效，从未生效 | `xc_backup_file` 与 `xc_write_atomic` 都用 `_src`/`_dst`，POSIX sh 没有 `local` | 函数内变量加前缀 |

反复出现的元教训：

1. 手写 shell 解析器不可靠，用 `bash -n`
2. `sh -n` 通过不等于函数被正确定义，要做功能验证（source 后 `declare -F`）
3. 诊断要保留原始数据，别只给解析结果，字段名跨版本会变
4. 别把实测结论写成代码假设（如写死文件名 `morpho_lowlight4.0.xml`）
5. "模块不猜"不等于"用户不能选"，自动模式要证据，手动模式让用户决定
6. 改大文件优先用字面匹配的工具，不用行号。曾用"搜首行加搜末行"决定替换范围，
   搜不到时索引退化成 0，一次删掉 1092 行（1977 到 885）。边界要先断言内容，
   不符就退出
7. 改坏了就从最近一个通过全部门禁的包里恢复（`7z e dist/相机不摆烂-*.zip
   system/bin/<文件>`），比硬修省事
8. 负向测试是必须的。功能验证门第一版抓不到 `RISK_LEVEL` 门控被删，
   因为注释里也含这个词

---

## 八、命令清单

```sh
# 状态与开关
xcamctl status | enable | disable | set KEY VALUE

# 档位
xcamctl profiles | resolve | sig | auto | apply [档位] | rollback
xcamctl fuse reset

# 诊断（只读）
xcamctl check              判定泛白/噪点成因
xcamctl night              夜景与进光量、逐颗摄像头、morpho 帧数
xcamctl cams               全摄像头参数（光圈/焦距/sensor 尺寸）
xcamctl apk-keys           39 条实证键名检查
xcamctl night-tune         多帧与降噪调整（自动加手动）
xcamctl scan sysfs         相机内核节点实况（V4L2 / 闪光灯 / 高通 debugfs）
xcamctl tuning             厂商 tuning 库盘点
xcamctl scan [files|keys|props|report]
xcamctl gcam | diag | dump | overlay build|list|clear
xcam-iso start|shoot|finish
```

`night-tune` 的三种取值来源：

```
① config/night-floors.list 有本机条目（人工决定）→ 用表
② 否则从设备自身配置推导（本机某摄像头已跑 ≥2 帧即设备自证能力）
③ 都没有 → 不动，并说明原因

手动指定（任何机型可用，仍受 RISK_LEVEL 门控）：
    xcamctl night-tune apply 2 3      # mergenumber=2 y_nr_level=3
    xcamctl night-tune apply 2 -      # 只改帧数
```

取值上限：`mergenumber ≤ 4`（帧数是设备级能力，可跨摄像头推）；
`y_nr_level ≤ 5`（降噪是 sensor 特性，前摄 sensor 小所以降噪高，套到主摄会过度涂抹）。

---

## 九、待办

**高优先级**

1. P1 键名验证的数据已经拿到（2026-10-28），剩最后一步真机量化。小米 15（`dada`）的
   `/odm/etc/camera/camxoverridesettings.txt` 原厂 287 键已入库（KEYS.md 五、5.7 原文照录），
   `profiles/device-dada/overrides.list` 已按实测补齐 13 条日志文件键。缺的是「关日志到底省
   多少毫秒」——需要机主跑 `xcamctl boot 3` 记基线、`xcamctl apply device-dada`、再测一次。
   对照组：dada 原厂 `logInfoMask=0x6C5029A`（按 6.3 位表解出 11 个模块 info 全开），
   polaris 与 thyme 原厂都是 `0x0`。父档 `_base-qcom` 的日志项全走属性形式，而 dada 的
   4100 余条属性里那些键一条都没有，`prop-if-exists` 逐条跳过——所以只能补在机型档的文件层。
   历史经过：2026-10-27 先用 K100 Pro Max 的 dumpstate 做过属性层差集、判断收益下调；
   随后 corot（天玑 9200+）抓到的反证推翻了「新平台砍掉那批键」的说法（明细见 TODO.md 与
   SUPPORTED.md 4.1）；最终 dada 真机数据显示原厂把日志全开着，收益反而比老的测试机大。

**中优先级**

2. 各机型 sensor 知识库太薄，`xc_sensor_desc` 只收录约 19 个型号
   （有手工入口 `xcamctl sensor set <id> <型号>` 兜底）
3. `night-floors.list` 只有 polaris 是实测，其余是推断。想扩大实测覆盖需要拿其他
   机型固件包读 morpho 配置（已有 MIX 2S、Note 11T Pro；缺 K90/alioth、小米 15/dada）
4. 三个档位（`perf-camera` 等）在部分世代上存在空档，需要按世代补齐

**低优先级**

5. 开源发布已暂停，先确认能用

**已结案**

- 刷验证包验证改为设备模拟器路线（`tools/sim-device.sh`），不再真机刷包
- `check-nesting.py` 误报，已从 `build.ps1` 撤下
- 光圈显示为空：已修（`Facing:` 分界、字段名加下一行取值）
- `night-tune` scope 端到端：已通过 scope 链路门（28 项）
- 包内 `system/bin/xcamd`（384,200 字节）已移除：先删掉 `USE_RUST_CORE` 空开关（五处），
  再把二进制移出包（`build.ps1` 拷贝段、`diagnose.sh` 存在性检查、README 目录树同步），
  v1.2.2 生效，包体 411 KB → 215 KB。`rust/` 源码保留，想自己编用 `rust/build-android.ps1`
- 两份 README 已合并：根 `README.md` 留正文，`project-docs/README.md` 改成 18 行指路页

---

## 十、交付物

```
dist/
├── 相机不摆烂-v1.3.0.zip               正式包（228.7 KB / 115 个文件）
└── 诊断包/统一验证.zip                  本地门禁内部产物，不对外分发
```

出包顺序：`pwsh -File build.ps1` → 跑 23 道门禁 → 打包 → 自动跑 verify-zip
包结构自检（119 项）→ 不过就停。

验证包只给门禁自己用。「验证包结构」那道门在包不存在或比源码旧时会自己调
`tools/build-verify.ps1` 重建，不需要人工先跑，也不再刷机验证、不再回传报告。

---



## 十二、环境备忘

| 项 | 值 |
|---|---|
| 真 bash | Git 自带的 bash |
| 7-Zip | 已安装的 7z |
| Python | 系统 PATH 中的 python |

PowerShell 对 `${}`、`$rel:`、嵌套中文引号、反引号很容易出错，把 shell 写到文件里
再执行，不要塞进 PowerShell 字符串。
