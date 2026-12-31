# PRD：修掉属性测试挖出的两个缺口（NEW-001 / NEW-002；NEW-003 复核作废）

- 日期：2026-12-31
- 状态：**已实施（2026-12-31）；NEW-003 复核不成立，已作废**
- 进展：NEW-001 / NEW-002 已修 + 属性 + 红-绿；属性门 PASS、red-check 13 条全 RED-OK；未 commit（按 PRD 不做）
- 触发：用户原话「全干吧」（在「第三没法干没实机」之后，指代前两件可落地的事）
- 前置：`PRD-bug-property-tests-round2-20261230.md`；`project-docs/BUG-PROPERTY-LEDGER.md` 第 47–49 行

## 1. 现状（2026-12-31 实测，不是记忆）

工作区 `xcam-camera` 全干净：`git status --porcelain -- system test project-docs tools` 无输出，
`git diff --stat` 空，HEAD = `e64f92e`（origin/master 同步）。

原先以为「属性测试第二轮未 commit」——**不成立**，那批改动随 v1.8.15 的 `7992575` 一起进了：
`test/property/prop-state.sh`、`test/property/red-check.py`、`tools/bug_ledger_build.py`、
`project-docs/BUG-PROPERTY-LEDGER.md` 等 22 个文件都在该提交里。

所以真正剩的活只有账本里三个 open 缺口（`BUG-PROPERTY-LEDGER.md:47-49`）：

| ID | 症状 | 位置 |
| --- | --- | --- |
| NEW-001 | `ro.soc.manufacturer=MediaTek`（驼峰 T）→ `xc_platform` 返回 `unknown`，应为 `mtk` | `system/bin/xcam_common.sh:271-282` |
| NEW-002 | `versionName=N/A` → 先 `tr -cd '0-9A-Za-z._-'` 删掉 `/` 变 `NA`，占位表 `N/A` 不再命中 → 脏值 `NA` 进缓存 | `system/bin/xcam_common.sh:1251-1255` |
| ~~NEW-003~~ | ~~`xc_lut_is_derived` 的 `*_[Ww][Mm].[Jj][Pp][Gg]` 模式过宽，`a_wm0123456789.jpg` 被误判派生~~ → **复核不成立：该模式里 wm 后必须紧跟 `.jpg`，`a_wm0123456789.jpg` 匹配不上；原版就返回非派生。已作废，未改代码** | `system/bin/xcamctl:3053-3063` |

## 2. 目标（成功标准）

1. 三个缺口各修一处，**改动最小**、不改变其余行为。
2. 每个修复配一条属性测试，进 `test/property/`，由 `run-property.sh` 自动跑。
3. 三个修复都能被 `test/property/red-check.py` 变异回退 → 属性必红（红-绿证据）。
4. 账本 `BUG-PROPERTY-LEDGER.md` 三条从 `open` 改为 `covered-new`，计数同步。
5. 全量 `test/run-gates.ps1` 41 道门全过；零新依赖（纯 Git Bash + python 标准库，不联网）。

## 3. 范围

做：
1. **NEW-001**：`xc_platform` 的 mediatek 分支改成大小写不敏感匹配（`*[Mm][Ee][Dd][Ii][Aa][Tt][Ee][Kk]*`），
   并保留现有 `*[Mm][Tt][Kk]*`、`[Dd]imensity*`、`mt[0-9]*` 分支。
2. **NEW-002**：占位判定**提到 `tr` 清洗之前**（先判原始值是否 `N/A` / `n/a` / `null` / `unknown` / `未知`），
   或者把 `N/A` 加入清洗白名单保留 `/` 后再判。**倾向前者**——清洗后判占位，永远会漏掉含被删字符的占位串。
3. **NEW-003**：`xc_lut_is_derived` 的 `_wm` 分支收紧成「`_wm` 后必须是结尾」（`*_[Ww][Mm].[Jj][Pp][Gg]` 已有锚定 end，
   问题在 `*_` 前面允许任意前缀）。改为只认「文件名去掉后缀后，末段恰为 `_wm` / `_m9_wm` / `_m3_wm`」，
   即 `*_wm.jpg` 中 `wm` 前那个 `_` 必须是文件名里最后的分隔——具体落法用 `case` 精确匹配（见实现）。
4. 三条属性进 `test/property/prop-state.sh`（或新建 `prop-gaps.sh`，按现有分组决定）。
5. 账本重建 + `red-evidence` 落盘 + `run-gates.ps1` 登记（若新增文件）。

不做：
- 不碰真机相关（`autowm watch` 长跑、WebUI 水印区目视、实拍落盘触发、dada 38 处 `/vendor/etc/camera/` 判据）——用户已明确「没实机」。
- 不改版本号、不打包、不提交、不发布（除非用户在批准时另说）。
- 不改 `native/`、`webroot/`、`config/` 下的任何东西。
- 不做 `BUG-PROPERTY-LEDGER.md` 之外的新账本条目。

## 4. 限制条件

- 纯 Git Bash + python 标准库；不联网。
- 每条属性必须固定种子、可复现；失败输出 `PROP-FAIL <ID> seed=<n> input=<反例>` 格式沿用现有 harness。
- `xcamctl` / `xcam_common.sh` 是 shell，改完跑 `sh -n` 语法检查。
- 改动前先 `git stash` 不可行（工作区干净），直接改；出错靠 `git checkout -- <file>` 回退。

## 5. 开发计划

1. 写三条属性测试（先红：当前代码下必失败）。
2. 改三处代码 → 属性变绿。
3. `red-check.py` 变异回退 → 三条全红；恢复。
4. 账本重建（`tools/bug_ledger_build.py`）→ 账本条数、`open` 计数归零。
5. 跑 `test/property/run-property.sh`、`test/run-gates.ps1` 全量 → 41/41。
6. 落 `project-docs/STATE.md` 收尾 + 复盘台账一条。
