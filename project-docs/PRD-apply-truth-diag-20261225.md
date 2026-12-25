# PRD：应用结果说真话 + 诊断带冲突详情

- 日期：2026-12-25
- 目标版本：v1.8.10（工作区未发布候选）
- 授权：用户看过 v1.8.9 两份真机诊断结论后回复「全部修复改善」

## 1. 问题

1. `xcam_apply.sh` 把「成功处理」都写成生效：同值重写也计 `_n`，风险门/功能开关直接 `continue` 不计「跳过」。K40 因此出现 `leica-theme 生效 3`（实际三个 prop 都已是目标值）和 `night-multiframe 跳过 0`（实际 14 条 XML 条目全被 safe 门拦住）。
2. `xcamctl status` 只显示基础档和累计属性账本；增强档是否启用、这一轮到底改了什么、缺了什么键、被什么门拦截都看不到。诊断包只带这个顶层状态。
3. `xcamctl status` / `xcamctl diag` 的冲突告警只给数量，不给对象和原因；两机均报 `⚠1`，但没有可定位信息。

## 2. 成功标准

- 每次完整 apply（非 `XC_PROP_ONLY=1`）写一份覆盖式报告 `run/last_apply.tsv`，第一行运行信息，之后每个顶层档位一行结果。
- 每种结果只落一个桶：**改值**（实测旧值不同且写入核对成功）、**同值**（已是目标值/策略无需改）、**拦截**（RISK_LEVEL 门或功能开关阻止，未尝试写）、**缺键/缺项**（本机无此键/文件/字段或范围不匹配）、**失败**（配置畸形、写入/自检失败）、**待合并**（thermal 已交合并器，未在报告里冒充已改）。
- `xc_apply_profile` 的档位摘要和 `xcamctl status` 的「最近应用」用同样口径；继承条目汇总到最外层档位，不再以「本档自己条目」掩盖继承链。
- `xcamctl status` 逐个列出当前启用的增强档及上次结果；未运行、找不到档位也要显示，不默认为成功。
- `xcamctl status` 和 `xcamctl diag` 展示每个潜在冲突的 kind、对象名、原因；告警文案明确是启发式候选，不等于已证实争抢。
- 新逻辑有离线回归夹具覆盖：属性改值/同值/缺键/失败、风险拦截、XML 同值与改值、继承聚合、增强档落盘、status 输出、diag 内嵌详情、旧报告无记录。
- 既有测试（更新第 11 节旧「已生效」断言后）通过，POSIX sh / mksh 语法检查通过。

## 3. 范围

做：
- `system/bin/xcam_common.sh`：属性与文件/XML 补丁暴露结构化结果 `XC_PROP_RESULT` / `XC_PATCH_RESULT`；不改写入策略。
- `system/bin/xcam_apply.sh`：结果计数、继承聚合、run 报告、增强档来源记录。
- `system/bin/xcamctl`：status 最近应用/增强档/冲突明细；diag 增加冲突详情段。
- 测试、变更记录、状态文档。

明确不做：
- 不提高风险等级、不绕过 safe 门、不为不存在的键伪造写入；
- 不承诺 K40 没有硬件通道的 LUT/MTK 键或 XML 效果；
- 不改 `xc_detect_conflicts` 的模块命中规则来压掉告警（未拿到真机 3.3 详情前不删除启发式信号）；仅把它讲清楚并带名字；
- 不新增 WebUI 接口、不发布、不提交 git、不升级 version（仍是未发布 v1.8.10 候选）。

## 4. 限制条件

- 目标机 Android `/system/bin/sh`（mksh/toybox）；变量无 `local`，递归共享变量必须显式快照。
- `/vendor`、`/odm` 实际写入不在 Windows 验证范围；用沙箱目录和 fake resetprop 测逻辑。
- 现有 v1.8.10 未提交 WebUI/计时等改动不得回退。

## 5. 开发计划

1. 公共库返回结果：`xc_setprop` / `xc_setprop_if_exists` / `xc_setprop_soft`、`xc_patch_override` / `xc_patch_xml_floor`。
2. apply 计数：所有 `prop*`、`file`、`thermal-raise`、`xml-floor-auto`、`add`、`copy`、`raw`、未知指令分支统一记账。
3. 报告：开始轮次、递归继承聚合、深度 1 写结果；增强档循环带 key。
4. status/diag 展示与冲突详情。
5. 新回归脚本 + 全量相关门禁 + 文档记录。

## 6. 关键取舍

- 结果由写入函数直接报告，不在日志尾部 grep：「同值」与「失败」必须有真实返回码，日志会被轮转。
- 旧 `已生效 N 条` 文案删除而不是保留容易误读的数字；兼容旧测试只更新断言，不保留误导字段。
- `run/last_apply.tsv` 是运行事实，不放进模块包、不回滚；回滚/重装不影响诊断解读。
