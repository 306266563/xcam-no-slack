# PRD v1.3.1 —— 注释与文档清理 + 开源准备

## 一、问题

1. 代码里的注释分两类混在一起：解释「这段代码为什么这么写」的工程注释，和「我以前改错过、所以现在这样写」的复盘叙述。后者对第三方读者没有价值，读起来像流水账。
2. `system/bin/xcam_common.sh` 里 `xc_conf_doc()` 的 heredoc 有 157 行，每次 `apply` 都会写进 `/data/adb/modules/xcam_no_slack/run/applied.conf`。这段是用户可见的说明书，里面有 ASCII 表格、「⚠ 慎用」「强烈推荐」这类腔调，还有四个档位的长篇卖点。
3. 仓库要开源，需要确认哪些目录公开、许可证一致、README 与新版本对齐。

## 二、成功标准

- 16 个 shell 脚本 `bash -n` 全部返回 0。
- 23 道门禁全部通过。
- 出包后 `test/verify-zip.ps1` 全部通过。
- 全仓 `grep` 不到「原先/以前/曾经/踩过/白跑/历史遗留」这类复盘叙述（用户可见输出正文中表示「更改之前/之后」的正常用法除外）。
- `applied.conf` 生成说明书控制在 45 行以内，档位信息保留，去掉 ASCII 表格与卖点式段落。

## 三、范围

### 做

- 清理 `system/bin/` 下 10 个脚本、根目录 6 个脚本、`config/*.conf|*.list` 的复盘叙述型注释。
- 重写 `xc_conf_doc()` 的 157 行 heredoc。
- 修正 `README.md` 里过时的版本号。
- 补齐开源所需文件并在 GitHub 建仓推送。

### 明确不做

- **不动任何执行逻辑**。本轮改动限定在注释、heredoc 文案、README。任何 `case`/`if`/函数体的实际行为都不改。
- 不重新翻译变量名、函数名、配置键名。
- 不删除「这个值为什么是这个值」的工程依据注释（比如 `y_nr_level` 是 sensor 特性不能跨摄像头抄）。
- 不清理 `test/` 下的 106 个文件（测试脚本里的断言消息是给开发看的，不在本次范围）。
- 不改 `profiles/<档位>/overrides.list` 里的配置项本身。
- 不把 `memes/`、`local/`、`run/`、`rust/target` 推进仓库。

## 四、限制条件

- Windows 下唯一的可用 bash 是 `D:\Git\bin\bash.exe`，PowerShell 里必须 `pwsh -NoProfile -File`。
- 注释清理脚本必须逐条精确匹配（用哈希校验），不能整段重建文件。上一轮就是整段重建时把注释行的 `#` 吃掉了，造成 20 多处语法错误，最后靠 `git revert` 恢复。
- 每改一个文件立刻 `bash -n`，红了就地回退，不许攒到最后一起查。
- 推送 GitHub 是不可逆外发操作，必须先确认仓库公开范围。

## 五、开发计划

1. 以当前 HEAD 为基线，建分支 `cleanup/annotations`。
2. 逐文件清理：先 `bash -n` 通过，再逐条替换，每条替换后校验行数与语法。
3. 重写 `xc_conf_doc()` heredoc，以 `apply` 后实际生成的文件为准验收。
4. 全量门禁 + 出包 + 包自检。
5. 补 `LICENSE` 一致性、`README` 版本号、`.gitignore` 复核。
6. GitHub 建仓 `xcam-no-slack`，推 `master`。

## 六、风险

| 风险 | 后果 | 对策 |
|---|---|---|
| 批量替换吃掉 `#` 或缩进 | 脚本语法错误，刷机后模块不生效 | 每条替换做哈希校验 + 每文件 `bash -n`；失败立即 `git checkout` |
| heredoc 改短后信息缺失 | 用户看不懂 applied.conf | 保留档位表与键名默认值，长说明指向 `xcamctl profiles` |
| 推送时带上本地路径 | 泄漏本机目录结构 | `.gitignore` 已含 `run/` `local/` `dist/`；推前 `git ls-files` 复核 |
| 许可证与仓库不符（仓内是 GPLv3，用户选了 MIT） | 协议冲突 | 先问用户，不擅自替换 |

## 七、验收

用户按以下顺序自查：

1. `bash -n` 全部脚本 → 0。
2. `pwsh -NoProfile -File test/run-gates.ps1` → 23 道门全过。
3. `pwsh -NoProfile -File build.ps1` + `test/verify-zip.ps1` → 全过。
4. 打开 GitHub 仓库，能看到 README、LICENSE、`system/`、`profiles/`、`config/`、`test/`。
