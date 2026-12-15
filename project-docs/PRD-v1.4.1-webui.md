# PRD v1.4.1 —— WebUI（三管理器通用）

## 一、问题

1. 现在的开关全在命令行和 `config/xcam.conf` 里。用户反馈：**手动改参数太麻烦，
   而且对一些人（不懂 shell 的）不友好**。
2. 管理器里点「操作」按钮（action.sh）只输出一段纯文本状态，看完还得回去敲命令。
3. KernelSU / APatch 有 WebUI 入口（模块内 `webroot/index.html`），Magisk 没有，
   但能借第三方壳（如 KSUWebUI）打开页面 —— 三边入口不同，页面必须**不依赖
   任何一个管理器的专有 JS 桥**才能通用。

## 二、成功标准

- KernelSU：模块卡片上能看到「WebUI」入口，打开就是本模块页面，能切档位 / 开关。
- APatch：同上（内置 WebUI 认 `webroot/`）。
- Magisk：页面本身不依赖桥，任何能执行命令的 WebUI 壳都能跑；文档写清两种用法。
- 一个动作点下去要真的落到 `xcamctl`：读状态 → 显示当前档位、风险等级、7 个开关 →
  改 → 改完立刻回读显示新状态，失败要回显错误。
- `xcamctl webui` 是唯一后端入口，输出固定 `@XKV key<TAB>value` 机器格式
  （和 `xcamweb` 的协议一致），页面只认这个协议，不解析人读文本。
- 门禁：新增 `test/test-webui.sh` 接进门禁，覆盖
  ① `webroot/index.html` 存在且在包内；
  ② 页面里没有把用户输入直接拼进命令的地方（白名单校验在后端）；
  ③ `xcamctl webui` 的各动作输出格式合法、开关/档位名校验生效。

## 三、范围

### 做

- 新增 `webroot/index.html`（单文件，内联 CSS + JS，无外部依赖，离线可用）。
- 新增 `xcamctl webui <动作>`：`state|toggle|profile|enable|disable|refresh`，
  输出 `@XKV` 协议。
- 接入 `build.ps1` 的 `$Include`（加 `webroot`）—— 别忘了 `full-audit.ps1`
  里 `$packList` 也要同步（它断言两份清单一致）。
- `verify-zip.ps1` 加几条断言（webroot 在包内、页面无外链）。
- 门禁 `test/test-webui.sh` + 接 `run-gates.ps1`。
- README 加「WebUI」小节：KernelSU / APatch 直接点；Magisk 用 KSUWebUI 类壳。
- CHANGELOG 补 1.4.1 段。

### 明确不做

- 不做「打开管理器就自动弹 WebUI」—— 三家机制不同，做不到统一。
- 不替代 `action.sh`、不改它的输出。
- 不做前端框架、不做构建管线 —— 就是一个静态 HTML。
- 不引入任何外部 CDN / 字体 / 图片（离线也要能看）。
- 不开放任意命令执行：页面只能触发上面那几个固定动作。

## 四、限制条件

- 页面必须在无 JS 桥时也能工作：优先探测 `ksu.exec`（KernelSU）、其次是
  `APatch` 提供的执行接口；都没有时提示「请用支持执行命令的 WebUI 打开」，
  页面本身正常渲染（只读）。
- 后端做白名单校验：档位名只允许 `[A-Za-z0-9._-]` 且必须真实存在于 `profiles/`；
  开关只允许 `config/xcam.conf` 里 `ENABLE_*` 白名单内的键。
- 输出不得含用户可控的原始字符串（转义）。
- 文件必须 LF、无 BOM；`webroot/` 进包。

## 五、开发计划

1. 写 `xcamctl webui`（在 `xcamctl` 的 case 里加 `webui)`），先跑通 state / toggle。
2. 写 `webroot/index.html`，对着 `xcamctl webui state` 的输出渲染。
3. 接 build.ps1 / full-audit.ps1 / verify-zip.ps1。
4. 写 `test/test-webui.sh` 并接门禁。
5. 全量门禁 → 打包 → 验证 → 文档。
