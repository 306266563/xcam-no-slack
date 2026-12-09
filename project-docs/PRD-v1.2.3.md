# PRD · v1.2.3（补丁版本）

> 模块 id `xcam_no_slack` ｜ 基线 v1.2.2 (versionCode 11202) ｜ 目标 v1.2.3 (versionCode 11203)

---

## 一、问题

`service.sh` 判断「要不要生成配置叠加层」时实际上只看了一个目录。

代码写的是 `for _d in /vendor/etc/camera /odm/etc/camera`，但循环体末尾有个无条件 `break`：
第一轮（`/vendor/etc/camera`）跑完就退出，`/odm/etc/camera` 从未被检查。

**后果**（限定了影响面，不夸大）：

- 只影响「相机配置放在 `/odm/etc/camera`、`/vendor/etc/camera` 不存在或可写」的机型。
- 这类机器上 `_needs_overlay` 保持 0 → overlay 从不生成 → 档位里的 `file|` 条目
  以为已经落地，实际一个字节都没写。属于**静默不生效**，不是崩溃、不是变砖。
- 对 polaris（测试机）**无影响**：它的 `/vendor/etc/camera` 存在且只读，第一轮就命中。
- 默认 `RISK_LEVEL=safe` 时 `file|` 条目本就整条跳过，所以此 bug 只在用户把
  `RISK_LEVEL` 提到 `file` 或更高、且机器是 `/odm` 布局时才显形。

## 二、成功标准

1. 两个目录都被检查：任一目录存在且不可写、且当前档位 `overrides.list` 含 `file|` 条目 → 生成 overlay。
2. 对 polaris 的行为**完全不变**（回归基线）。
3. `bash -n` 五个入口脚本全过；`test/bash-check.ps1` 16/16；`test/run-gates.ps1 -Fast` 6 道门全绿。
4. 完整 22 道门禁全过，`verify-zip.ps1` 119/119。
5. 出包 `相机不摆烂-v1.2.3.zip`，包内 `module.prop` 版本号为 v1.2.3 / 11203。

## 三、范围

### 做

- `service.sh`：修 overlay 需求判定，两处目录都查。
- `module.prop`：`version=v1.2.3`、`versionCode=11203`。
- `project-docs/CHANGELOG.md`：`[未发布]` 段落改为 `[1.2.3] - 2026-12-09`。
- `project-docs/STATE.md`：第十节交付物路径更新到 v1.2.3。
- 重新出包 + 全量门禁。

### 不做（明确排除）

- **不动** `tools/erofs.py` 的 LZ4 解压（那是 v1.3.0 的活，规范已对齐完，代码还没写）。
- **不动** `tools/erofs.py` 的 FLAT_INLINE 拼接顺序 bug（根因已定位、修复已验证，但
  它属于工具链、不进设备包，单独排在 v1.3.0）。
- **不改** 任何 `profiles/` 内容、任何相机属性键、任何 XML 调参。
- **不动** `xcam-web` / CGI / 日志抓取链路。
- 不处理微信扫码弹窗（静态层面已排除与本模块有关；坐实需真机 logcat，不在本次范围）。

## 四、限制条件

- 只改 3 个文件（`service.sh`、`module.prop`、两份文档），二进制产物只重新打包。
- 必须过完整 22 道门禁（约 640~870 秒串行），不接受 `-Fast` 单独放行。
- `RISK_LEVEL=safe` 的默认行为不得改变。
- 版本号只在 `module.prop` 一处定义，其余脚本都从那里 `grep`，不需要改。

## 五、开发计划

1. 改 `service.sh`（已完成，`bash -n` + `-Fast` 门禁已过）。
2. 改 `module.prop` 版本号。
3. CHANGELOG `[未发布]` → `[1.2.3] - 2026-12-09`。
4. STATE.md 交付物段落更新。
5. `pwsh -File build.ps1` 出包。
6. `pwsh test/run-gates.ps1` 完整 22 道门禁。
7. `verify-zip.ps1` 包结构 119 项。
8. 汇报：包路径、字节数、门禁结果、改动 diff。

## 六、风险

| 风险 | 概率 | 处理 |
|---|---|---|
| 改完对 polaris 产生回归 | 低 | 逻辑等价性已论证；门禁的「角色判定」13 项覆盖 |
| `/odm` 机型首次生成 overlay 后需重启才生效 | 确定 | CHANGELOG 已写明「生成后需重启一次」 |
| 出包门禁某道不过 | 中 | 停在门禁，不发包，报具体哪道 |

**可逆性**：改动只有 3 个文本文件，`git checkout` 即回滚；v1.2.2 的包仍在 `dist/` 里不动。

---

**待批准**：确认后按第五节 2~8 执行。
