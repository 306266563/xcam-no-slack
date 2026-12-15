# PRD v1.4.0 —— 管理器内云端更新（update.json + 一键发版）

## 一、问题

1. 目前模块没有任何更新通道。用户只能手动打开 GitHub Releases 页下载 zip 再刷，
   新版本发了也不知道。
2. Magisk / KernelSU / APatch 三家管理器都原生支持 `module.prop` 里的
   `updateJson=<url>`：管理器定期拉这个 JSON，比较 `versionCode`，发现有新版
   就在模块卡片上显示「更新」，点一下自动下载安装。模块没声明，这机制就是空的。
3. 发版步骤散在人工操作里：改版本号、打包、`gh release create`、更新 changelog，
   漏一步用户就看不到更新，或看到指向死链的下载地址。

## 二、成功标准

- 管理器侧：刷入新包后，在 Magisk / KernelSU / APatch 里点模块的「检查更新」，
  能读到 `update.json` 并显示为最新（当前版本号与 JSON 一致，无「更新」按钮）。
- JSON 格式：Android 模块通用更新 JSON —— `version`、`versionCode`、`zipUrl`、
  `changelog` 四个字段；`zipUrl` 指向 GitHub Release 附件，能 200 下载。
- 发版工具：改 `module.prop` 的 `version` / `versionCode` 后，跑一条命令完成
  打包 + 打 tag + 建 Release 上传 zip + 更新仓库内 `update.json` + `git commit/push`。
  中间任何一步失败要停在那一步并明确报出来，不能静默跳过。
- 门禁：`update.json` 必须与 `module.prop` 的 version 一致（防止有人改了版本
  忘了改 JSON，导致管理器永远看不到更新）。测试进 `test/` 并接入现有门禁。
- README 的安装段要写一句：管理器里可直接检查更新。

## 三、范围

### 做

- 新增根目录 `update.json`（当前 v1.4.0 的四个字段）。
- `module.prop` 加 `updateJson=https://raw.githubusercontent.com/306266563/xcam-no-slack/master/update.json`
  并把 `version` → `v1.4.0`、`versionCode` → `11400`。
- 新增 `tools/release.ps1`（以及等价 `tools/release.sh`）：一条命令发版。
- 新增 `test/check-update-json.ps1`：校验 JSON 字段齐全、version/versionCode
  与 `module.prop` 一致、zipUrl 符合 `releases/download/v<version>/xcam_no_slack-v<version>.zip`。
- 验证：真机（或本地模拟目录）上重打包、`verify-zip.ps1` 全绿、门禁全绿；
  用 `curl` 从 raw.githubusercontent 拉一次 JSON 确认可读。
- README：安装段补「管理器内检查更新」；目录结构放 `update.json`。
- CHANGELOG 新增 `## [1.4.0]`。

### 明确不做

- 不做手机主动接收推送（GitHub 没有这种通道）。更新只能在管理器点「检查」时触发。
- 不新增任何后台进程 / 常驻服务 / 权限申请。不写第二套更新逻辑——管理器原生机制够用。
- 不做「自动下载并静默刷入」：三家的更新都要用户点确认，这是它们的机制边界。
- 不引入第三方更新服务器/CDN。`raw.githubusercontent.com` 可被墙，但这是 Magisk 生态
  的惯例地址（其他人也这么写）；被墙时管理器只是读不到更新，不影响已装模块运行。
- 不升级 `xcamd` / `xcamweb` 等运行时脚本，不动模板。

## 四、限制条件

- JSON 必须用 LF 换行、无 BOM（项目 .gitattributes `* text=auto eol=lf`）。
- `changelog` 字段内容要短：管理器里显示空间很小，写一两句即可，不贴完整 CHANGELOG。
- `versionCode` 必须单调递增：v1.3.0=11300 → v1.4.0=11400（沿用 1xx00 规则）。
- 中文文件名曾导致部分客户端下载乱码，Release 附件名统一 `xcam_no_slack-v<ver>.zip`。
- 推送是外发操作，`release.ps1` 在真正 `git push` / `gh release create` 前要打印将做
  什么并等确认（`-Force` 可跳过），这是脚本行为而不是本轮就不做。

## 五、开发计划

1. 先写 `update.json` + `module.prop` 两行，本地 `curl` 验证 URL 形态。
2. 写 `tools/release.ps1`，先 `-DryRun` 跑一遍打印命令，再实际用 v1.4.0 走通。
3. 写 `test/check-update-json.ps1` 并接到 `test/run-gates.ps1`。
4. 全量门禁 + `build.ps1` + `verify-zip.ps1`。
5. 升级 `module.prop`，跑 release，确认 Release 页 zip 与 `update.json` 一致。
