# PRD v1.7.1：apply 解析去 tr 依赖 + 徕卡效果边界提示

## 一、问题

1. 2026-12-22 14:31 起，经 WebUI 切档后所有档位全部打印「未知指令: 」（kind 为空），生效 0 条；同一版 v1.7.0 在 14:17 由开机流程触发时正常（safe-runtime 生效 11 条）。差别在调用环境：WebUI 走 root-exec 的 sh，与开机流程拿到的 tr 实现不同。
2. `system/bin/xcam_apply.sh:92` 用 `tr -d '\r\n'`、`:104` 用 `tr -d '[:space:]'` 做归一化。APatch root-exec 环境里给到的 tr 若把字符类整体当普通字符删/不认 POSIX 字符类，结果为空：行尾处理失效事小，`:104` 把每一行的 kind 抹空，整份档位进入 `*` 分支，变成一串空 kind 的未知指令。解析器把自己的正确性押在外界 tr 实现上，是不可接受的脆弱点。
3. 未知指令告警只打印归一化后的 $_kind（此时为空），日志看不出原始指令是什么，现场难定位。
4. v1.7.0 成功标准 3/4 的摘要未落地：safe 下 leica-m9/m3 跳过 add 只写 debug 日志，摘要没有「已跳过文件层（需要 lib）」；status 和 apply 摘要都没有说明 HAL 无 legend LUT 通道的机型只有主题属性生效。用户看到「相机HAL 正常」「生效 0/11」容易误以为徕卡色彩已生效。

## 二、成功标准

1. `xcam_apply.sh` 的行归一化、kind 归一化不再调用 tr，只用 POSIX sh 参数展开；行尾 CR/空格/Tab 照常清掉，kind 前后空白照常清掉，指令解析结果与原本用 GNU tr 时一致。
2. 本地模拟「tr 不认 [:space:] 字符类」的受限环境，`xc_apply_profile` 仍能正确应用含 CRLF、行尾空白、`kind |` 前后多余空格的档位并记账；正常环境回归不坏。
3. 未知指令告警带原始行文本，能直接看出是空 kind、拼写错误还是分隔符不对。
4. 徕卡增强档（ENABLE_LEICA_THEME / M9 / M3 任一为 true）：
   - 本机 HAL 无 legend LUT 通道时，status 与 apply 摘要写明本机 HAL 无该通道、只有主题属性生效，M9/M3 无色彩效果；有通道时 status 写明通道存在。
   - leica-m9/m3 因 RISK_LEVEL=safe 或 ENABLE_LIB=false 跳过文件层时，status 与 apply 摘要写明「已跳过文件层（需要 lib）」，LUT 未写入、只有主题属性生效。
   - 三个开关默认全关时 status/apply 输出不多出无关行。
5. 不改开关默认值、属性名、LUT 文件、开机流程、门控规则。
6. 版本升至 v1.7.1 / 11701，`update.json` 同步，`changelog.md` 顶部写 v1.7.1 修复说明。
7. 全量门禁通过（含新增回归与打包校验），产出可安装 zip。

## 三、范围

### 做

- `system/bin/xcam_apply.sh`：:92 改为纯 shell 去行尾 CR/空白；:104 改为纯 shell 去 kind 首尾空白；:355 告警追加原始行。
- `system/bin/xcam_common.sh`：新增 `xc_hal_has_legend_lut`，在相机 HAL 库中查 legend LUT 通道字面量（leica_m9_64.bin / leica_m3_64.bin）。
- `system/bin/xcamctl`：`xc_cmd_status` 在开启任一徕卡开关时输出徕卡通道判定与文件层跳过提示。
- `test/run-tests.sh`：新增 v1.7.1 回归段（坏 tr 环境解析、告警原文、HAL 探测与摘要提示）。
- `project-docs/PRD-v1.7.0-leica.md`：补记成功标准 3/4 的落地对照。
- 版本号、changelog、update.json。

### 不做

- 不重写 WebUI 开关点击链路、不修 WebUI 其他已登记问题（另案）。
- 不改任何档位/配置的默认值，不加新开关，不改属性注入与 LUT 安装逻辑。
- 不评价或改动相机 HAL，不伪造 legend LUT 通道；无通道机型仍只给主题属性。
- 不尝试修改外部系统的 tr，不依赖外部命令的字符类行为。

## 四、限制条件

1. 模块脚本跑在 Android 的 POSIX sh（mksh/ash）与开发机 Git Bash 上，只用 POSIX 参数展开、case、test。
2. 三种 tr 环境都要稳定：toybox、busybox、GNU coreutils；修复后解析不再调用 tr。
3. `XC_CR` / `XC_TAB` 控制字符变量用 `printf '\r'`、`printf '\t'` 生成，不写入源码字面 CR/Tab。
4. HAL 探测是保守判据：候选库路径限定在 vendor/odm 的相机 HAL 库、libcamx、libmtkcam，只做 grep 字面量，不执行、不加载任何固件库。
5. 不能在本机真机环境跑整套测试，门禁用 Git Bash + powershell；Android 侧语法由门禁覆盖。

## 五、关键取舍

- 为什么不在 `case` 里写 `\r` 转义：POSIX sh 的 case 模式不解释 C 转义；用 `$(printf '\r')` 得到真实 CR 字符放进变量，再按字面匹配。
- 为什么保留为循环逐字裁剪而不是只去一个 CR：输入可能同时带多个空白；CR 与尾随空白都要清，和原先 `tr -d` + while 行为一致。
- 为什么只在 status/apply 摘要做提示而不是禁用开关：HAL 无通道的机型上，主题属性（水印、入口门控）仍有效，开关保留原语义；用户需要知道能做到哪一层。
- 为什么 HAL 判定用 grep 字面量而不是加载 HAL：不能执行厂商 `.so`，字符串字面量是 v1.7.0 PRD 已定的判据（「HAL 里能查到该通道与 leica_m9_64.bin 的字面量」）。
- 为什么不改属性名或 LUT 文件名：真机验证链路依赖这些名字，本版只修解析与提示。

## 六、开发计划

1. 写本 PRD，回填 v1.7.0 PRD 成功标准 3/4 的落地记录。
2. 改 xcam_apply.sh 解析与告警。
3. 加 xc_hal_has_legend_lut，接 xcamctl status 与 apply 摘要提示。
4. 补 test/run-tests.sh 回归（模拟坏 tr）。
5. 版本号与文档同步，跑全量门禁，出 zip。
6. 汇报用户，附真机复测步骤。
