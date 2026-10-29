> **状态：历史留档。** 本文是 2026-10-26 的自查记录，16 条问题已在 v1.1.1~v1.1.8
> 逐条处理完（门禁数字对齐、`_osz` 已删、`lib_patterns` 已抽公共库、`xcamweb` 废弃命令已清、
> `docs/` 确认不入包、`xc_model_display` 回退分支已补 fixture）。保留原文供追溯。

# xcam-camera v1.1.1 前的完善审查（2026-10-26）

基线：`f4496d9` + 未提交的「机型显示统一」改动（11 文件 + `test/test-model-display.sh`）。
22 道门全量实测：**856.1 秒，全部通过**（并发 4）。

## 一、一致性错误（必须修）

| # | 位置 | 问题 |
|---|---|---|
| 1 | `test/run-gates.ps1:5` | 「门禁从 4 道长到 18 道」，实际 22 道 |
| 2 | `test/run-gates.ps1:63` | 「18 道门全部通过，总耗时 9 秒」，实际 22 道 / 856 秒 |
| 3 | `project-docs/README.md:932` | 「自动跑 19 道门禁…约 4 分钟」，实际 22 道 |
| 4 | `project-docs/STATE.md:96,103` | 「19 道门禁」，实际 22 道 |
| 5 | `build.ps1:43` / `README.md:960` / `run-gates.ps1:211` | 「并行后压到一分钟级 / 246 秒」与实测矛盾：4 核并行 856 秒，串行基准 640 秒 —— **这台机器上并行比串行更慢** |
| 6 | `project-docs/PRD-v1.1.md:8,47` | 历史 PRD 里的「19 道」，标注为当时状态还是同步 |

## 二、死代码 / 冗余

| # | 位置 | 判断 |
|---|---|---|
| 7 | `test/test-subcommands.sh:49` `_osz` | 定义了从未调用，直接删 |
| 8 | `lib_patterns` 在 `xcam-libs:66` 与 `xcam-scan:81` 各一份 | 已漂移：xcam-libs 多 `libAlgo*` / `libdepth*`。抽到 `xcam_common.sh`，两处共用 |
| 9 | `xcamweb` 的 `identify` / `detect-hints` / `matrix` / `consent` / `selftest` | 约 300 行，服务对象是已废弃的 WebUI（`STATE.md:76`）。现无任何调用方，仅 `verify-zip.ps1` 有 5 条断言守着它们「必须存在」。**删不删需拍板** |
| 10 | 包内 `docs/`（5 文件，原始 55 KB） | 无任何代码引用，是 MIX 2S 的 morpho 参考 xml + 安装预览文本。是否该随模块分发，需拍板 |
| 11 | `project-docs/` 下 10 个 `.dsh-ops-update-*.lock` 空文件 | 已在 `.gitignore`，磁盘残留，删掉 |

## 三、代码质量

| # | 位置 | 问题 |
|---|---|---|
| 12 | `xcam-night:209`、`:460` | `$(xc_model_display 2>/dev/null \|\| getprop ...)` —— getprop 读不到属性时退出码仍是 0，这个兜底实际无效；且与 `action.sh` / `customize.sh` 的 `[ -n "$_md" ]` 判空写法不一致 |
| 13 | `system/bin/webui/index.html:268` | 一行 shell 里 `n=$(...) " "$(...)` 拼得很绕，注释写了原因但代码本身难读 |
| 14 | `xcam_common.sh` 3184 行 / `xcamctl` 2249 行 | 可拆，但属大工程，本轮不做（拆坏风险远大于收益） |

## 四、测试覆盖缺口

| # | 缺口 | 说明 |
|---|---|---|
| 15 | `xc_model_display` **回退分支零覆盖** | 六台 fixture 全有 `marketname`，「没有 marketname 就退 brand + model」这条路没人守。补一台无 marketname 的假设备 |
| 16 | `xcam-fw` / `xcam-iso` / `xcam-scan` 报头只被源码扫描间接覆盖 | 模拟环境缺对应文件系统，输出级验证成本高；可接受，但要在门注释里写明 |

## 五、结论

- 一、二（11）、三（12、13）、四（15）属低风险，建议本轮全做。
- 二（9、10）需拍板：删代码要同步改 `verify-zip.ps1` 断言与文档。
- 三（14）不建议动。
