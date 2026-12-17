# PRD v1.5.0 —— 模块内可选安装 manager.apk

## 一、问题

1. WebUI 只能靠 KernelSU / APatch 的 `ksu.exec` 桥跑命令，Magisk 用户还得自己装
   KSUWebUI 之类的壳才能点。
2. 要往界面里加「AI 输入框」「状态面板」这类东西，放在 WebUI 里受桥限制，
   换成 APK 自己能联网、自己画界面，不受壳限制。
3. LSPosed 那种做法：模块包根目录带一个 APK，刷入时可以选择装不装。

## 二、成功标准

- 模块包根目录带 `manager.apk`，刷入时可以选装或不装，不装不影响模块本体。
- 选装后 APK 能启动，能看到当前状态（档位、开关）。
- 不装时刷入不报错、不卡住。
- 门禁覆盖：APK 在包内、customize.sh 的安装判断、不装不报错。

## 三、范围

### 做

- 模块根目录加 `manager.apk`（第一版先放一个真 APK，功能做状态面板）。
- `customize.sh` 加一段：检测到 `manager.apk` 后 `pm install`；默认走
  `ENABLE_APK_INSTALL` 配置（默认 true），失败只提示「手动安装」不中断。
- `build.ps1` 的 `$Include` 加 `manager.apk`；`test/full-audit.ps1` 的
  `$packList` 同步。
- `verify-zip.ps1` 加断言；新增门禁脚本 `test/test-apk.sh`。

### 明确不做

- 不做静默安装（系统也不允许）。
- 不做相机 hook / 云端算法。
- 不把 APK 读模块目录（没 root 读不了，第一版只做独立面板）。

## 四、限制条件

- 安装失败不能让整个模块刷入失败。
- APK 必须能卸载：卸载模块时提示用户自己卸载 APK，不自动删。

## 五、开发计划

1. 做 APK（状态面板，走命令行读取）。
2. customize.sh 加安装判断。
3. 同步 build.ps1 / full-audit.ps1 / verify-zip.ps1 / 门禁。
4. 全量门禁 → 打包 → 验证 → 文档。
