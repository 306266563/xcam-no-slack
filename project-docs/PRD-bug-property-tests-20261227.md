# PRD（草案）：把修过的每一个 bug 变成一条属性测试

- 日期：2026-12-27
- 状态：**草案，等用户点头再开工**
- 触发：用户原话「把修过的每一个bug都变成一个属性测试」
- 与前一份 PRD 的关系：`PRD-startup-speed-20261227.md`（启动提速）用户未点头，**本轮不做**，原样搁着

## 1. 问题

这个项目的 bug 修得多、修得快，但防回归靠的是「一个 bug 一条手写断言」的确定性用例（`test/*.sh`，现有 39 道门禁）。这种用例只锁住当时那一个输入：

- `xc_platform` 曾把 `sdm845` 判成 unknown —— 当时补的测试枚举了「已知平台全集」，但再来一个没见过的前缀照样漏。
- 条目解析、字段解析踩过「空格粘连」「多值字段」「键在下一行」「值里带 `|`」「末行无换行」……每修一次只测当时那一种脏输入。
- 状态机（apply 六类事实、revert-last、回滚、属性生命周期、熔断）的 bug 全是「某几种状态组合下不对」，手写用例覆盖不了组合爆炸。

**属性测试**（property-based testing）换一种锁法：不测「这个输入对不对」，而测「**对任意合法（以及任意脏）输入，某条性质恒成立**」——用生成器灌几百上千个输入去打，打出的反例自动缩成最小样例。

## 2. 什么叫「每个 bug 变一个属性测试」

每条修过的 bug 都要落成：

1. **一条性质（invariant）**：用一句话写清「对所有输入恒成立的是什么」。不是复述 bug，而是它背后那条定律。
2. **一个可执行断言**：`test/property/prop-<zone>.sh`（或 `.py`）里的一个 `prop_<BUG-ID>` 函数，带固定种子生成器；失败时打印 seed + 最小反例，可复现。
3. **一条红-绿证据**：把修复回退（旧版文件 / 变异）后该属性必红，对当前代码必绿。**不红的属性测试等于没写。**
4. **一条账本记录**：`project-docs/BUG-PROPERTY-LEDGER.md` 里一行，串起 bug 来源 → 根因 → 性质 → 测试位置 → 红-绿状态。

### 三类属性模式（按 bug 性质归）

| 模式 | 适用 bug | 生成器打什么 | 例子 |
|---|---|---|---|
| A 解析型 | 平台/机型/角色/键值/条目/XML/LUT 解析，输出粘连、错位、空串 | 随机大小写、多余空白、缺字段、乱序、截断、含 `\|`/`&`/引号/中文/超长 | `sdm845` 必须落到 qcom 平台且非 unknown；任意乱串输入返回值 ∈ 合法标签集且不含空白与换行 |
| B 状态机型 | apply 六类计数、revert-last、rollback、属性生命周期、熔断、门控 | 随机操作序列（apply / 手改属性 / rollback / revert-last / 切档 / 重复调用）× 随机初始态 | 六类计数之和恒等于条目总数；失败聚合优先级恒为 failed；revert-last 第 2 次恒 `@XERR` 且不写任何值 |
| C 数值/渲染型 | LUT、调色、像素、计数、表格列宽、进度 | 随机尺寸/数值/边界值 | 像素输入任意 RGB，LUT 输出长度不变且 ∈[0,255]；每行输出字段数恒定 |

## 3. bug 总账从哪来（已先摸过底）

| 来源 | 规模（实测） |
|---|---|
| `project-docs/CHANGELOG.md`（v1.0.x → v1.8.9 全史） | 52 个版本，183 条 bullet，其中「修复」段条目 **66** 条 |
| 根 `changelog.md`（v1.7.0 → v1.8.12，给用户看的） | 14 个版本，99 条，修复段 **35** 条（与上表重叠） |
| `changelogs/v1.8.8.md` … `v1.8.12.md` | 6 个单版文件 |
| `git log`（全部 141 个提交，按标题筛 fix/修/补/回归/回退/恢复/错/漏…） | **≈ 62** 个提交命中 |
| `project-docs/STATE.md`（90 KB 收尾记录 / 根因） | 每条的「现象 · 根因 · 补丁 · 下次」 |

**去重后初估 ≈ 90–120 条独立 bug**。最终以 `tools/bug_ledger_scan.py` 扫出的账本为准（Phase 0 产物）。

**总账口径（每条 bug 必带）**：`BUG-ID｜首修版本/commit｜一句话 bug｜根因｜修复点 file:line｜属性一句话｜测试函数｜类别(A/B/C)｜红-绿证据｜状态`

状态取值：
- `covered-new`：新属性测试锁定，已红-绿验证
- `covered-existing`：已有确定性测试已锁（也补属性化包装）
- `manual-only`：只能真机/主观判断（如「真机上相机不再卡顿」「WebUI 在 WebView 里的实际观感」），进账本不进自动化，写明理由与人工复验步骤
- `obsolete`：相关代码已重构删除，记明取代关系后关账（不可自动化）

## 4. 成功标准

1. **账本覆盖率 100%**：总账里每一条 bug 都有 `测试函数` 与 `红-绿` 两列（或明确的 `manual-only` / `obsolete` 理由）。
2. 每个自动化属性：当前代码上通过；把对应修复回退（或做定向变异）后**必红**，证据写进账本（commit hash 或变异补丁）。
3. **零新依赖**：纯 Git Bash + python 标准库（不引入 hypothesis），不联网。
4. 新增 `test/property/` 目录与 1 道新门禁（`test/run-gates.ps1` 登记），全量 39 道老门 + 新门全过；新门单次控制在 **≤ 60 秒**内（四核机器）。
5. 固定 seed 可复现；测试失败输出 `PROP-FAIL <BUG-ID> seed=<n> input=<最小反例>`。

## 5. 范围（要做的）

1. **Phase 0 账本**：写扫描脚本抽 changelog + git log 成初版账本；人工去重、归并、定 ID、标类别与可测性。
2. **框架**：`test/property/harness.sh`（断言、随机串/脏输入生成器、seed 管理、最小反例打印；K 个用例参数化），必要时 `harness.py` 做 JSON/二进制/数值生成。
3. **Phase 1 解析类（A）**：platform、SoC/机型、camera list、sensor/role、night/morpho 键值、overrides 行解析、XML/prop 读写边界。
4. **Phase 2 状态机类（B）**：apply 六类事实与聚合、revert-last、rollback、属性生命周期、熔断、RISK_LEVEL/safe 门控。复用现有临时 MODDIR + 假 getprop/resetprop 桩。
5. **Phase 3 数值/渲染类（C）**：LUT M9/M3 数值属性、像素输出范围、表格/字段列数、WebUI 静态契约。
6. **Phase 4 收口**：账本跑覆盖率脚本（无 `测试函数` 的条目数必须为 0，或全部标了 manual/obsolete）；登记新门禁；写 `project-docs/BUG-PROPERTY-LEDGER.md` 终稿；STATE.md 记一笔。

## 6. 不做什么

- **不改产品代码行为**（`system/bin/*`、`webroot/*` 等）。属性测试若抓出「现行代码仍有 bug」，只记账另开 PRD，不顺手改。
- 不动 `promo/`、不碰 v1.8.12 的未提交改动本身（它属于当前基线）。
- 不真机、不打包、不提交、不发版。
- 不引入新测试框架/依赖，不联网。
- 不做启动提速（用户没点头，另搁）。

## 7. 限制与风险

- **历史代码已重构**：早期（v1.0.x）有些函数/文件现在没了，对应 bug 只能 `obsolete` 或迁到现行等价函数上，不能硬凑。
- **红-绿验证成本**：逐条切旧版本代码可能很费时；对无法直接切旧版的用「把修复点改回去」的定向变异在临时副本里跑，跑完即丢。
- **测试跑得慢会拖门禁**：全量门禁本来 ~915 秒；新门必须控时（每属性限用例数/生成器规模）。
- **属性写歪**：性质写太弱（测了等于没测）或太强（偶然通过）。用「红验证」+ code review 双保险。
- **真机项**：没有 adb 设备，「真机上生效/不卡顿」类只能 `manual-only`。

## 8. 分批与交付节奏

| 批次 | 内容 | 交付物 | 粗估 |
|---|---|---|---|
| Phase 0 | 扫总账 + 定稿账本骨架 + harness | `tools/bug_ledger_scan.py`、`BUG-PROPERTY-LEDGER.md`、`test/property/harness.sh` | 本轮第一批 |
| Phase 1 | 解析类 A 全部 | `test/property/prop-parsing.sh` | 逐条红-绿 |
| Phase 2 | 状态机类 B 全部 | `test/property/prop-state.sh` | 逐条红-绿 |
| Phase 3 | 数值/渲染 C + 其余 | `test/property/prop-numeric.sh` 等 | — |
| Phase 4 | 门禁登记 + 覆盖率报告 | `run-gates.ps1` 新门、账本终稿 | 全门全过 |

每批完：跑新门 → 汇报账本进度（covered/total、manual、obsolete）→ 再进下一批。用户中途可叫停。

## 9. 待用户确认

- 就按这个口径开干吗？（重点确认两条：①严格 PBT——每条 bug 一条性质 + 生成器随机/枚举打，而不是只写一条固定输入的回归用例；②真机/主观类记 `manual-only` 不进自动化。）

## 10. 进展记录（滚动）

### 2026-12-27 — Phase 0 完成 + Phase 1 首批 8 条（全部 A 类解析型）

- 扫描：	ools/bug_ledger_scan.py → project-docs/BUG-PROPERTY-CANDIDATES.md / .json。原始候选 116 条，精确归并后 92 组，语义别名归并后 79 条规范条目（账本 B-001…B-079）。
- harness：	est/property/harness.sh（固定种子 LCG、prop_begin/prop_eq/prop_ne/prop_true/prop_fail/prop_end、prop_known_gap）。
- 属性：	est/property/prop-parsing.sh — 8 条（BUG-001…BUG-008），共 378 case，默认 seed=20261227，整跑约 45 秒；换种子 XCAM_PROP_SEED=…。
- 覆盖：**covered-new 8 / 79 规范条目**（10.1%）；另有 BUG-002 为无候选的守卫性质（源码注释声明的历史坑）；pending 71 条。
  - 对应关系：BUG-001↔C-059；BUG-003↔C-060；BUG-004↔C-011（含别名 C-090…C-092）；BUG-005↔C-021、C-036；BUG-006↔C-043；BUG-007↔C-003；BUG-008↔C-024。
- 红-绿：	est/property/red-check.py 定向变异（恢复当年坏行为）→ project-docs/bug-property-red-evidence.txt：8/8 RED-OK（含一次修正：BUG-005 最初变异只删「未知」分支无效——「未知」同时被字符白名单拦截；改为整条删除版本名校验后 RED-OK）。
- 门禁：	est/run-gates.ps1 新增第 29.6 道门「属性测试」（	est/property/run-property.sh）。
- 属性测试挖出的新缺口（未修，只记账）：NEW-001（ro.soc.manufacturer=MediaTek 驼峰 → unknown）、NEW-002（versionName=N/A → 清洗后变 NA 绕过占位表）。测试以 PROP-KNOWN-GAP 报告，不计失败。
- 未完成：pending 71 条（Phase 2 状态机型 / Phase 3 数值渲染类）仍待补；PRD 成功标准「账本覆盖率 100%」尚未达到。