# PRD v1.3.0 — 证据等级：让「实测过的」和「还在试的」在输出上分得开

> 状态：已实施（2026-12-09）
> 关联：`m00520`（用户要求迭代升级 + 参考开源相机模块）
> 借鉴来源：`bitz010/OpenCamSilicon`（MIT）的三级验证状态
> `unverified_draft` / `offline_candidate` / `live_verified`

---

## 一、问题

模块有 33 个档位，真机做过前后对比的只有 MIX 2S 一条线（`device-polaris`）。
其余档位分两种：同世代推断（`soc-qcom-855` 之类），和「键名从固件实读、取值从没在本机量过」
（`_base-qcom`、`night-multiframe`、`fast-camera`）。

这个差别以前只写在 `overrides.list` 的注释里，**机器不读**。于是：

1. `xcamctl apply night-multiframe` 和 `xcamctl apply device-polaris` 的输出长得一模一样，
   用户看不出前者还在试、后者是实测；
2. `xcamctl profiles` 列出的 33 个档位没有任何一处告诉用户哪个敢信；
3. 用户自己在真机上做了 A/B、确认某个档位有效，这件事**无处记录**，下次照旧显示同一个样子。

## 二、成功标准

1. 每个档位有一个查询得到的等级，三级：`verified` / `inferred` / `unverified`；
2. 输出上能看见等级，且**实测档不多话**（不打扰已有的干净输出）；
3. 用户能在真机上把档位升级为 `verified`，并留下依据；
4. 新增档位忘了登记、等级拼错、查不到不兜底 —— 这三种错能被门禁抓住；
5. 所有改动对现有行为零影响：等级只影响显示与提醒，不影响执行。

## 三、范围

### 做

- `config/evidence-tiers.list`：33 个档位逐条登记 `档位|等级|依据`；
- `xcam_common.sh` 新增 `xc_evidence_*` 一组函数（rank / from_table / from_file / tier /
  reason / label / below_min / line / apply）；
- `xcamctl evidence [档位] [等级] ["依据"]` 子命令；
- `xcam_apply.sh` 摘要里按门槛加两行提醒；
- `config/xcam.conf` 两个开关：`ENABLE_EVIDENCE_TIER`、`EVIDENCE_MIN_SHOWN`；
- `test/evidence-tier.sh` + 第 22 道门禁。

### 不做（明确划出去）

- **不做自动判定**。等级是人写的判断，不是脚本猜出来的。写自动化去打 A/B 需要真机在环，
  当前没有在环设备，硬做出来只能是假的。
- **不用等级阻止执行**。`unverified` 档位照样应用 —— 门槛只控制说不说话。
- **不把等级写进 `module.prop` / 包名**。它是档位的属性，不是模块的属性。
- **不动 `xc_night_floor` 的取档逻辑**。`night-floors.list` 里新加的 `self|` 行本轮只占位，
  解析留到后续 —— 真要改那条 awk，需要先补量化的真机数据，否则改完也没法验证对错。

## 四、限制条件

| 限制 | 后果 |
|---|---|
| 只有 `device-polaris` 有实测 | 一上来就是 3 绿 18 黄 12 灰，大部分灰的其实是「没数据」不是「没价值」 |
| 等级靠人维护 | 档位改了内容、依据没更新时，等级会变陈旧；靠 `xcamctl evidence` 的「必须写依据」拦住一部分 |
| `profiles/<档位>/evidence` 会被打包 | 用户升级过的等级会跟着进下一次备份/回滚目录，这是有意的（保留用户结论），但要确保 `build.sh` 不把它当垃圾清掉 |

## 五、开发计划

1. 建表 `config/evidence-tiers.list`，逐档定级并写依据 ✅
2. `xc_evidence_*` 函数组 ✅
3. `xcamctl evidence` 子命令 + usage ✅
4. `xcam_apply.sh` 提醒块 ✅
5. 两个配置键 ✅
6. 门禁 `test/evidence-tier.sh` + 接入 `run-gates.ps1` ✅
7. 修 `test/audit-commands.sh` 的子命令抽取（新命令暴露了两处旧正则的漏判与误判）✅
8. 全套门禁 + 出包 ✅

## 六、风险

| 风险 | 概率 | 处理 |
|---|---|---|
| 等级显示让用户误以为「推断」= 没用 | 中 | 提示文案明写「结论照常生效，但别当成已证实的画质提升」 |
| 表格与磁盘档位脱节（加档忘了登记） | 高 | 门禁双向比对，任一方向不一致就红 |
| `evidence` 覆盖文件污染打包 | 低 | `build.sh` 收 `profiles` 整个目录，属有意保留；测试脚本跑完即删，且开跑前检测残留 |
| 新子命令再次被 `audit-commands.sh` 误判 | 中 | 判据改为「调实现函数」而非「特定分隔符」，并写清两版失败原因 |

## 七、验收

- `pwsh -NoProfile -File test/run-gates.ps1` → 23 道门全部通过；
- `bash test/evidence-tier.sh` → 30 项断言全过；
- `bash test/audit-commands.sh` → 36 项全过；
- 手工验证：`xc_evidence_apply` 列表 / 单查 / 升级 / 拒绝无依据 / 拒绝非法等级 / 拒绝不存在档位，
  返回码分别为 0 / 0 / 0 / 1 / 1 / 1。