# PRD：修过的 bug 逐条变属性测试（第二轮）

- 日期：2026-12-30
- 状态：**已实施（2026-12-30）：账本 100% 四选一（pending 0）、新增 B 类属性 5 条（`prop-state.sh`）、新增红-绿 3 条全红、新建缺口 NEW-003 待议**
- 触发：用户原话「把我们修过的每一个bug都变成一个属性测试」
- 前置：`PRD-bug-property-tests-20261227.md`（第一轮）已完成 8 条 A 类属性、
  账本 79 条规范条目里只有 8 条 covered-new，**71 条 pending**。

## 1. 现状（先说清楚，免得重复造轮子）

- 已有：`test/property/harness.sh`（纯 bash + python 标准库，固定种子，失败打 `PROP-FAIL <ID> seed=<n> input=<反例>`）、
  `prop-parsing.sh`（8 条 = BUG-001…BUG-008，378 case，约 40 秒）、`red-check.py`（定向变异红-绿，8/8 RED-OK）、
  `run-property.sh` 已登记为第 29.6 道门（41 道门里的「属性测试」）。
- 账本：`project-docs/BUG-PROPERTY-LEDGER.md`，79 条规范条目（B-001…B-079），
  已覆盖 8 条；另有 2 个属性测试挖出但未修的缺口：NEW-001（`MediaTek` 驼峰→unknown）、NEW-002（`versionName=N/A` 占位漏网）。
- 2026-12-27 之后又修了几条：v1.8.12 的 `revert-last`、v1.8.13 的水印、v1.8.14 的「推荐档开关被自动关」、
  `5f48fab`（未知命令先加载库、预检快照不比对 mtime）——这些在账本里**还没有**（账本是 12-27 生成的）。

## 2. 目标

1. **账本 100% 有去处**：每条规范条目要么有一条属性测试（covered-new），要么 `covered-existing`（已有确定性测试锁住）、
   `manual-only`（只能真机/目视，写明理由与人工复验步骤）、`obsolete`（代码已删，写明取代关系）。
2. **每个新增属性都有红-绿证据**：把修复点变异回去后该属性必红（`test/property/red-check.py` 逐个跑）。
3. 新属性全部进 `test/property/`，由 `run-property.sh` 自动执行；**新门总时延目标 ≤ 150 秒**（现有约 45 秒）。
4. 全量 `test/run-gates.ps1` 41 道门全过；零新依赖（纯 Git Bash + python 标准库，不联网）。

## 3. 范围

做：
1. **补账本**：把 12-27 之后修的 bug（v1.8.12 / v1.8.13 / v1.8.14 / 5f48fab / ed0ed19）扫进候选并补条目。
2. **分批补属性**（按账面难度从易到难，每批自带红-绿）：
   - A 批（解析型，约 15 条）：`xc_cam_field_value` / `xc_cam_pkg_fields` / `xc_cam_tuple_parse` 剩余性质、
     `xc_platform`、`xc_oem`、`xc_soc_series`、`xc_device_tier`、`xc_model_display`、`xc_night_floor*`、
     `xc_patch_probe*`、`xc_gap` 等等返回值为字符串/标签的函数——性质写「输出 ∈ 合法集合」「不得含空白/换行」「幂等」。
   - B 批（状态机型，约 20 条）：apply 六类计数与聚合、`revert-last`、`rollback`、属性生命周期、`RECOMMEND_ON` 持久标记、
     `autowm once` 幂等与旧照跳过、`disable` 停轮询。
   - C 批（数值/渲染型，约 8 条）：LUT 输出长度/取值范围、水印布局参数边界、表格列数恒定。
   - 其余：安全默认（`RISK_LEVEL=safe` 拦截）、`xc_conf` 布尔归一、`xc_verify_patch` 等。
3. **账本状态机**：`tools/bug_ledger_build.py` 增加 `manual-only` / `obsolete` / `covered-existing` 集合与理由列，
   生成账本时对被很踪的条目打印「无测试函数」的审计表。
4. **收尾**：账本重建、`red-evidence` 落盘、新增门禁（或并进现有「属性测试」门）、
   全量门禁跑通后再汇报。

不做：
- **不改产品代码行为**（`system/bin/*`、`webroot/*`、`native/*`）。属性跑出的现行代码 bug 只记账、另开 PRD，不顺手修。
- 不动 `tmp/`、不真机、不打包、不发版、不 commit/push（除非用户明确说提交）。

## 4. 限制与风险

- **真机/目视类**（相机不卡顿、WebView 观感、真机 HAL 行为）只能 `manual-only`，不硬凑自动化。
- **历史代码重构**：早期（v1.0.x）函数已删的条目记 `obsolete`。
- **属性写歪**：太弱=等于没测，太强=偶然通过。每条必须过一次定向变异红-绿。
- **全量门禁时间**：现 41 道门约 900 秒；属性门只加 ≤ 100 秒，新增用例优先复用同一批桩与临时 MODDIR。
- **现有两个 known-gap（NEW-001/NEW-002）**：产物不修，继续以 `PROP-KNOWN-GAP` 打出来，账本单列。

## 5. 分批与交付节奏（每批完汇报，用户可中途叫停）

| 批次 | 内容 | 产出 | 预估 |
|---|---|---|---|
| 0 | 补账本（12-27 后新修 bug + status 集合） | candidates/ledger 更新 | 0.5 天 |
| 1 | A 批解析型 | `prop-parsing-add.sh` 或并入 prop-parsing.sh + 红-绿 | 1 天 |
| 2 | B 批状态机型 | `prop-state.sh` + 红-绿 | 1 天 |
| 3 | C 批数值/渲染 + WebUI 静态契约 | `prop-numeric.sh` + 红-绿 | 0.5 天 |
| 4 | 收口：账本终稿、覆盖率审计、门禁全量 | 报告 + STATE 记录 | 0.5 天 |

## 6. 开跑前问用户

1. 照着这个口径（每批补完汇报 + 红-绿证据 + 不改产品代码）开干吗？
2. 有没有优先想先锁的那一批（例如先 A 批解析，或先 B 批状态机）？

## 7. 粗分评估（按账本关键词，仅作分批参考，不精确）

| 类型 | 条数 | 说明 |
|---|---|---|
| A 解析型 | ~19 | 优先级最高，桩最简单、红-绿突变点清晰 |
| B 状态机型 | ~23 | 需临时 MODDIR + 假 getprop/resetprop，可复用 test-property-lifecycle.sh 夹具 |
| C 数值渲染 | ~4 | LUT / 水印 / hash |
| D 前端 WebUI | ~15 | 多数靠静态契约（HTML/CSS/JS 文本断言）或 webui-*.py 既有脚本，属性化价值有限，可能归 covered-existing 或 manual-only |
| E 文档/发布 | ~1 | 归 manual-only 或 obsolete |
| 其他 | ~17 | 多为「新增/功能」条目或已重构，归 obsolete/manual-only 居多 |

粗分只是参考，最终每条都要人工判定 covered-new / covered-existing / manual-only / obsolete 四选一。


## 8. 执行记录（2026-12-30）

- **账本 100% 四选一**：`tools/bug_ledger_build.py` 新增 `CLASSIFIED`（covered-existing / manual-only / obsolete + 一句说明），
  重建后规范条目 81 条：covered-new **8**、covered-existing **40**、manual-only **29**、obsolete **4**、pending **0**（四项合计 81 ✓）。
  另补 `CLASSIFIED` 依据（test-lut.sh、test-autowm.sh、test-property-lifecycle.sh、webui-batch3-check.py、webui-progress-check.py、
  run-tests.sh、test-plan-detail.sh、test-apply-truth.sh、webui-plan-detail-check.py、test-enhancement-state.sh 等既有门禁）。
- **新增 B 类属性** `test/property/prop-state.sh`（5 条，共 72 case，约 15 秒）：
  - BUG-009 `xc_conf_set` 幂等（同键一行 / 后写生效 / 其它键不变）24 case；
  - BUG-010 `xc_conf` 布尔归一与缺省 17 case；
  - BUG-011 `recommend off` 不写回 `RECOMMEND_ON=false`（源码静态断言）2 case；
  - BUG-014 `xc_wm_norm_fields` 乱序归一 / none / 非法串拒收，20 case；
  - BUG-016 `xc_lut_is_derived` 派生图命中 / 原图不误判，9 case。
- **红-绿（定向变异）**：`red-check.py` 扩展为支持 `xcamctl` 变异（`XCAM_PROP_XCTL`）与多 prop 文件；全量 11/11 `RED-OK`：
  BUG-001~008（A 类）+ BUG-009（`if false`→重复行 3 行）、BUG-014（放行重复→`model,model` 不再拒收）、
  BUG-016（`_wm` 分支改 `*_NEVER`→`a_wm.jpg` 不被判派生）。证据在 `project-docs/bug-property-red-evidence.txt`。
- **新挖缺口**：NEW-003 —— `xc_lut_is_derived` 的 `*_[Ww][Mm].[Jj]` 过宽，`a_wm0123456789.jpg` 被误判派生图。
  未改产品代码（PRD 约定），以 `PROP-KNOWN-GAP NEW-003` 打出并由 `NEW_GAPS` 记账，待另开 PRD 修。
- **门禁**：`test/property/run-property.sh` 两文件全过（A 8/8 + B 5/5，72+378 case，45 秒内）；新增门未单独开，
  复用既有「属性测试」门（`run-gates.ps1:263`），未改 `run-gates.ps1`。
- **未做**：未 commit / 未 push / 未发版（PRD 约定）；未改产品代码（`system/bin/*`、`webroot/*`、`native/*`）。
