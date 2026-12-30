# 修复条目候选清单（自动生成，勿手改）

> 生成：`python tools/bug_ledger_scan.py`  
> 用途：`project-docs/BUG-PROPERTY-LEDGER.md` 对账的候选池。编号 C-NNN 仅作引用，不是账本编号。

## 统计

| 来源 | 候选条数 |
|---|---|
| project-docs/CHANGELOG.md | 66 |
| changelog.md | 37 |
| changelogs/v1.8.10.md | 9 |
| changelogs/v1.8.11.md | 1 |
| changelogs/v1.8.12.md | 0 |
| changelogs/v1.8.13.md | 0 |
| changelogs/v1.8.14.md | 1 |
| changelogs/v1.8.8.md | 1 |
| changelogs/v1.8.9.md | 3 |
| **合计** | **118** |
| git 修复类提交（交叉引用） | 41 |

## 候选条目

| 编号 | 版本 | 小节 | 位置 | 条目 |
|---|---|---|---|---|
| C-001 | 1.8.8 | 修复 | project-docs/CHANGELOG.md:38 | 纠正 polaris 首张成片的 HAL 活动相机：JPEG 完成前只有id0，id5 在首张完成后才建立。该张不再误记 `0,5`，其余 14 张配对不变。 |
| C-002 | 1.8.7 | 修复 | project-docs/CHANGELOG.md:51 | 修复真机 Android shell 下相机版本及其他条目解析为空的问题。 |
| C-003 | 1.8.7 | 修复 | project-docs/CHANGELOG.md:52 | 修复相机版本缓存过期后可能重复探测，失败时不回退旧值的问题。 |
| C-004 | 1.8.7 | 修复 | project-docs/CHANGELOG.md:53 | 修复增强档应用时可能覆盖用户主档状态的问题。 |
| C-005 | 1.8.6 | 修复 | project-docs/CHANGELOG.md:60 | 修复 LUT 成片时底部任务已用时间停在 0 秒的问题。 |
| C-006 | 1.8.6 | 修复 | project-docs/CHANGELOG.md:61 | 修复夜景多帧与降噪首次点加号会一次跳两档的问题。 |
| C-007 | 1.8.6 | 修复 | project-docs/CHANGELOG.md:62 | 修复夜景步进、摘要和应用结果可能不一致的问题。 |
| C-008 | 1.8.5 | 修复 | project-docs/CHANGELOG.md:79 | 修复点按底栏切页时整页重影发虚，改为只切换一次。 |
| C-009 | 1.8.5 | 修复 | project-docs/CHANGELOG.md:80 | 修复切回全宽底栏时偏左错位，展开全程保持居中。 |
| C-010 | 1.8.5 | 修复 | project-docs/CHANGELOG.md:81 | 修复拖动手势结束后底栏动画失效，后续点按仍有平滑过渡。 |
| C-011 | 1.8.2 | 修复 | project-docs/CHANGELOG.md:107 | **相机版本仍显示未知**：版本字段解析兼容 `=`/`:` 与分隔符后空白，拒绝 `null`/`Unknown`/包名占位；没有可用 `versionName` 时展示真实数字 `versionCode`，并在 `dumpsys`/`cmd` 读取不全时用轻量包清单兜底。首个固定候选只是空壳时继续查后续真实相机包，不再被 `com.android.camera` 占位遮住；临时补齐系统 PATH，避免管理器壳找不到包命令。回归测试见下。 |
| C-012 | 1.8.2 | 修复 | project-docs/CHANGELOG.md:108 | **耗时操作点击无中间反馈**：v1.8.1 虽已写进度胶囊和按钮忙碌文案，却在同一个 JavaScript 任务里立刻调用执行桥；APatch 的同步 `APatch.exec` 会占住 WebView 主线程到 shell 结束，导致提示直到完成才首次上屏。现在先同步更新按钮、卡片、开始 toast 与底部进度胶囊，再等下一绘制帧后启动桥接；WebView 不派发动画帧时用 60ms 兜底。覆盖 M9/M3、诊断包、档位、风险等级、多帧/降噪与首次启用。 |
| C-013 | 1.8.2 | 修复 | project-docs/CHANGELOG.md:109 | **完成文案**：已确认入库时 toast 明确为「M9/M3 调色完成，已加入媒体库」；仅通知、登记失败、未知状态与超时继续使用各自的告警/错误语义。 |
| C-014 | 1.8.2 | 修复 | project-docs/CHANGELOG.md:110 | **耗时动作反馈**：保留开关/档位/推荐的后台 apply，不增加请求；开关保存与自动启用显示底部胶囊，风险等级先乐观预览，失败后静默刷新回真值；档位/风险/夜景调整结束明确 toast 成功或错误；忙碌标记改引用计数，并发任务互不清除。 |
| C-015 | 1.8.1 | 修复与硬朗 | project-docs/CHANGELOG.md:128 | **相机信息与 HAL 指纹**：`xc_cam_pkg_fields` 清理解析中嵌套全局变量污染；HAL 指纹覆盖软链、主路径优先级、ODM 与 MTK 多路径去重；缓存不返回脏空值，WebUI 显示实际相机版本与 HAL 指纹。新增 `test/test-cam-info.sh`，46 通过、1 跳过、0 失败。 |
| C-016 | 1.8.1 | 修复与硬朗 | project-docs/CHANGELOG.md:129 | **开关竞态**：点击乐观显示后 80ms 去抖；共享一轮 `enable`；同键在途不并发，目标变化时旧回包不确认新值，成功后立即补发最新目标；失败回滚到已确认值并显示原文。不同键互不阻塞，后台刷新不抢清待确认状态。真实无头 Edge 下 `test/webui-switch-check.py` 24 项通过；修正了发 `true/false` 而后端只认 `on/off` 的协议错误。 |
| C-017 | 1.7.1 | 修复 | project-docs/CHANGELOG.md:161 | **WebUI 切档后全部指令变成空 kind**：`xcam_apply.sh` 的 `read` 循环不再调用 `tr` 做行/指令名归一化，改用纯 POSIX sh 参数展开剥离行尾及 `kind` 首尾的 CR、空格、Tab。解析结果不再受调用环境里 `tr` 实现差异影响。 |
| C-018 | 1.7.1 | 修复 | project-docs/CHANGELOG.md:162 | **未知指令告警带上原始行文本**：拼写错误、分隔符问题和空指令名可直接从日志区分。 |
| C-019 | 1.6.0 | 修复 | project-docs/CHANGELOG.md:229 | 帮助卡文案过时：去掉了「液态玻璃默认关闭，可在设置页打开」与「改这里刷新就能看到」。 |
| C-020 | 1.5.3 | 修复 | project-docs/CHANGELOG.md:253 | **从管理器进入 WebUI 慢 / 切档卡顿**：渲染签名化，开关/档位内容没变就不再整块重建 DOM；切档、静默刷新的同步延迟从 2.5s 缩到 1.2s 并删掉重复刷新。 |
| C-021 | 1.5.3 | 修复 | project-docs/CHANGELOG.md:254 | **相机版本显示「未知」**：读缓存时丢弃含「未知」的脏值、不再把「未知」写进缓存；仍拿不到时现场重算一次。 |
| C-022 | 1.5.3 | 修复 | project-docs/CHANGELOG.md:255 | **帮助文案过时**：去掉「点启用来解开 disable」等旧步骤，改为最新的「点档位/开关自动应用（自动启用），出错 xcamctl rollback」流程。 |
| C-023 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:266 | `xc_webui_bg_apply` 原先无论是否指定档位都执行 `printf '%s' "$1" > "$XC_MODSTATE"`：toggle 传空串会把 `run/state` 清空，`webui state` 于是回退到 `xc_best_profile()`，页面上的当前档位和「本机推荐」开关跟着乱跳。现在只有明确传入档位时才写，空串保持当前档位不动。 |
| C-024 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:269 | `xc_stock_camera_pkgs` 兜底正则把拼错的 `xioami` 改回 `xiaomi`，ROM 改包名时按关键字找相机包不再漏掉 `com.xiaomi.camera`。 |
| C-025 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:270 | `xcamctl status` 的「平台」行在 soc 为空时不再显示 `unknown ()`，只打印平台名；平台未知时显示 `未知`。 |
| C-026 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:273 | `touchcancel` 现在只收尾，不再误切页签；旧 WebView 的触摸回退分支补上 `suppressClick = true`，拖完松手不会误触页签按钮。 |
| C-027 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:274 | 「上次记录」单行省略 + `title` 悬停看全文，长日志不再撑爆卡片。 |
| C-028 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:277 | 新增 `swPending` 表：点击开关/推荐开关后记录期望值，`render()` 重建开关时按期望值显示，不再被中途返回的旧 state 打回；`quietRefresh` 拿到与期望一致的服务端值才清除。超时自动作废（开关 15s / 推荐 20s）。 |
| C-029 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:278 | 推荐开关调用超时从 90s 降到 30s，和其他操作一致。 |
| C-030 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:281 | 首页「模块」卡片和配置页的启用/停用卡片都删了。点档位、点开关、套推荐、改夜景参数直接生效——以前要先点「启用并应用」才能改档位，换个档位还得回首页，纯属自己给自己设门槛。 |
| C-031 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:282 | 模块若被 `xcamctl disable` 停用过，页面第一次改配置会自动先 `enable` 再应用，不用去别处点按钮。首页那行状态会写清楚「到配置页点任意档位或开关会自动重新启用」。 |
| C-032 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:285 | 先把上次读到的状态画出来（存 localStorage），再后台刷新：慢设备、APatch/fp 分支这种起 shell 要几秒的环境，进去就有内容，右上角一个转圈表示还在刷新。 |
| C-033 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:286 | 后端 `xc_webui_state` 里相机包版本（dumpsys）和 HAL 指纹（sha256）两份缓存都失效时改成并发跑，冷启动少等一半。 |
| C-034 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:289 | `::after` 里右下角那层 `rgba(255,150,210,.20)` 色散光斑叠在 `mix-blend-mode:screen` 上会泛洋红。换成冷蓝，两条 inset 粉色边光也一并换掉。 |
| C-035 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:290 | 顺带把玻璃档和默认档拉开距离：底更薄、`blur(30px) saturate(260%)`、选中胶囊更亮。以前开了跟没开一样，是因为底一直压着不透明。 |
| C-036 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:293 | `camver` 取到版本串后若与包名相同就判空，页面显示「未知」而不是把包名再念一遍。 |
| C-037 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:296 | 删掉里面重复拼的机型/芯片/相机/档位/增强档清单（旧版 163 行，跟 `xcamctl status` 各维护一份，必然不同步）。现在三行：版本+运行状态、档位、相机版本+属性条数；熔断、HAL 异常、模块冲突才追加 `⚠` 行。 |
| C-038 | 1.5.2 | 修复 | project-docs/CHANGELOG.md:297 | 修 `MODDIR` 解析，`sh action.sh` 相对调用不再静默退出。 |
| C-039 | 1.5.1 | 修复 | project-docs/CHANGELOG.md:303 | 未开液态玻璃时，拖动中的指示胶囊按主题走底栏同色系（浅色 `rgba(0,0,0,.08)`、深色 `rgba(255,255,255,.16)`），不再是一块浅蓝；开液态玻璃时仍用玻璃质感胶囊。 |
| C-040 | 1.5.1 | 修复 | project-docs/CHANGELOG.md:306 | 静默刷新 `quietRefresh` 不再置 `busy`、不再弹 toast、超时直接忽略（`callWithTimeout(..., true)`），不会再出现提示文字已经显示但界面还在等状态的情况。 |
| C-041 | 1.5.1 | 修复 | project-docs/CHANGELOG.md:307 | toggle 超时从 90s 降到 30s（后端 toggle 已是立即返回、apply 后台跑）。 |
| C-042 | 1.5.1 | 修复 | project-docs/CHANGELOG.md:310 | 点击后按钮变「正在生成诊断包…」并置灰，下方说明改为「正在收集状态与日志，通常需要几秒到十几秒，请稍等…」，同时弹 toast；成功/失败分别给提示并恢复按钮；超时放宽到 120s。 |
| C-043 | 1.5.1 | 修复 | project-docs/CHANGELOG.md:313 | `xc_cam_pkg_version` 里版本名/版本号先取第一行、只留 `[0-9A-Za-z._-]`、限 64 字符再拼状态行，避免 dumpsys 异常输出把整段文本展开进 printf。 |
| C-044 | 1.5.0 | 修正 | project-docs/CHANGELOG.md:320 | 拖动判定改为「移动 >6px 才开始」，按下瞬间不做任何视觉变化，避免点按被误判成拖（借鉴 iOS UITabBar 的 tap/pan 分离）；拖动中 `pointermove` 持续 `preventDefault()`，不让页面跟着滚。 |
| C-045 | 1.5.0 | 修正 | project-docs/CHANGELOG.md:321 | 松手切到的页签 = 手指最后所在的页签；拖动结束在捕获阶段吞掉 `click`，不会误触按钮切页。 |
| C-046 | 1.5.0 | 修正 | project-docs/CHANGELOG.md:322 | 旧 WebView 无 `PointerEvent` 时回退到 `touchstart/touchmove/touchend`，逻辑与 pointer 一致。 |
| C-047 | 1.5.0 | 修正 | project-docs/CHANGELOG.md:325 | 底栏本体：`backdrop-filter:blur(34px) saturate(230%) brightness(1.12)`，底色降到 `.055/.02`（深色 `.05/.015`）——足够透，底下的卡片文字/色块能透出来。 |
| C-048 | 1.5.0 | 修正 | project-docs/CHANGELOG.md:326 | 边缘镜面（rim light）：`conic-gradient` 沿圆周的 1px 渐变描边（`::before`，用 `mask-composite` 只留边框）+ 多重 `inset box-shadow`：顶部冷白高光、底部蓝紫反光、左右冷暖色散（模拟玻璃边缘折射色带）。 |
| C-049 | 1.5.0 | 修正 | project-docs/CHANGELOG.md:327 | 动态镜面高光（`::after`）：`radial-gradient` 光斑跟随手指位置（CSS 变量 `--gl-x/--gl-y`，拖动和按下时都会更新），叠加斜向高光带与蓝/粉双色光斑；拖动时 `opacity` 提升到 1。 |
| C-050 | 1.5.0 | 修正 | project-docs/CHANGELOG.md:328 | 胶囊：背景 `.10→.04` 渐变 + `blur(14px) saturate(210%) brightness(1.1)` + 1px 内发光描边 + 上下双色内阴影；松手弹性动画改成压扁回弹（`scale(1.10,.98) → scale(.90,1.10) → scale(1.05,.96) → scale(1,1)`，0.52s `cubic-bezier(.22,1.4,.36,1)`）。 |
| C-051 | 1.5.0 | 修正 | project-docs/CHANGELOG.md:329 | 已知限制：Chromium WebView 的 `backdrop-filter` 不接受 `url()`，所以「真实折射位移」用边缘色带 + 镜面高光来模拟，没走 SVG 滤镜。 |
| C-052 | 1.4.9 | 修复 | project-docs/CHANGELOG.md:337 | `pointerdown` 落在底栏任意位置（含按钮上）都进入手势，**移动超过 6px 才判定为拖动**并锁定胶囊（`transition:none`、`dragging` 放大）；没移动就是普通点按，照常走 `button.onclick` 切页。 |
| C-053 | 1.4.9 | 修复 | project-docs/CHANGELOG.md:338 | 拖动过程中 `follow(x)` 让胶囊跟随手指、经过的页签 `data-hot="1"` 高亮；松手选最近页签并弹回（`bounce` 回弹动画，0.48s `cubic-bezier(.34,1.56,.64,1)`）。 |
| C-054 | 1.4.9 | 修复 | project-docs/CHANGELOG.md:339 | 拖动结束在捕获阶段吞掉 `click`，防止松手误触切页。 |
| C-055 | 1.4.9 | 修复 | project-docs/CHANGELOG.md:340 | 兼容旧 WebView：无 `window.PointerEvent` 时用 `touchstart/touchmove/touchend` 同一套逻辑。 |
| C-056 | 1.0.3 | 修复 | project-docs/CHANGELOG.md:924 | 清除 5 处指向已移出模块的 md 文档的死引用（用户点开是空的）。 |
| C-057 | 1.0.3 | 修复 | project-docs/CHANGELOG.md:925 | `module.prop` 的 description 去掉失效链接。 |
| C-058 | 1.0.3 | 修复 | project-docs/CHANGELOG.md:926 | 开关块的括号起点对齐。 |
| C-059 | 1.0.1 | 修复 | project-docs/CHANGELOG.md:979 | **平台判定漏掉全部 `sdm*` 平台**：匹配模式只写了 `*sm*`，而 `sdm845` 里`s` 后面是 `d`，不存在 `sm` 子串 —— 骁龙 845/710/660 等机型整机被判成`unknown`，连带"画质可调性"报成"平台未识别"、档位退到 `platform-unknown`。已补上 `*sdm*` 与 `*canoe*` / `*kaanapali*`。 |
| C-060 | 1.0.1 | 修复 | project-docs/CHANGELOG.md:983 | **sensor 型号识别漏掉字母数字混合型号**：正则要求纯数字后缀，于是`S5KHM2` / `S5KHM6` / `OV50H` / `S5K3M3` / `GC02M1` / `SC201` / `HI846`全部匹配不上。高通机型有 tuning 表兜底所以没暴露，**MTK 机型直接只剩主摄一颗**（实测 xaga 报"全部 sensor: 1 颗"）。已改为广谱匹配，15 个真机型号全中。 |
| C-061 | 1.0.1 | 修复 | project-docs/CHANGELOG.md:987 | **sensor 数与摄像头数混为一谈**：识别不出型号时会被误读成"只有一颗摄像头"。现在两个数字分开报，并明确提示"有 N 颗型号未识别，不是摄像头不存在"。 |
| C-062 | 1.0.1 | 修复 | project-docs/CHANGELOG.md:989 | **跳过计数有两套变量**（`_skipped` / `_nskip`）：7 处跳过写在 `_nskip` 上，而汇总只读 `_skipped`，于是"跳过 N 条"永远是 0 —— 恰好把"为什么我的档位没生效"这条线索藏了起来。已统一，并补上两处原本不计数的跳过。 |
| C-063 | 1.0.1 | 修复 | project-docs/CHANGELOG.md:992 | **`file\|` 指令字段数不校验**：少写一段竖线会让 4 个参数整体错位，往错位的目录/键上写且不报错。运行时现已先数字段并明确跳过。 |
| C-064 | 1.0.1 | 修复 | project-docs/CHANGELOG.md:994 | **`xcamctl dump` 退出码假失败**：结尾是 `[ -f ] && {...}`，文件不存在时整个命令返回 1。已加显式 `return 0`。 |
| C-065 | 1.0.1 | 修复 | project-docs/CHANGELOG.md:996 | **`test/verify-package-customize.sh` 语句粘连**：`_say ""_say ""` 缺换行，会打印出字面量 `_say`。 |
| C-066 | 1.0.1 | 修复 | project-docs/CHANGELOG.md:998 | **`erofs.py` 超级块字段偏移错误**：`blocks` / `meta_blkaddr` /`feature_incompat` 都读错了位置，导致 inode 表基准算飞、子目录全部越界。 |
| C-067 | 1.8.14 | 修复 | changelog.md:15 | 重启后页面只显示「运行中/已启用」：本机推荐开关在关闭时不写回 `RECOMMEND_ON=false`，重启后又被读成开启。 |
| C-068 | 1.8.11 | 修复 | changelog.md:71 | 修复夜景多帧与降噪设为 1 后刷新状态被误转为布尔值、导致页面数值跳回 0 的问题。 |
| C-069 | 1.8.10 | 修复 | changelog.md:77 | 修复生成成片、应用风险等级等场景的「已用 Ns」计时停在 0s 不动的问题。 |
| C-070 | 1.8.10 | 修复 | changelog.md:79 | 应用结果按事实分六类：改值、同值、拦截、缺项、失败、待合并。同值重写不再虚报新增，safe/功能开关拦截与缺键不再混成「已生效」。 |
| C-071 | 1.8.10 | 修复 | changelog.md:81 | 每轮完整应用写 run/last_apply.tsv；继承条目汇总到最外层，增强档记录触发开关与各自结果，缺失档位不默认为成功。 |
| C-072 | 1.8.10 | 修复 | changelog.md:83 | xcamctl status 展示主档与已启用增强档六类计数、最近应用阶段；冲突告警列出对象、中文原因与信号强弱，明确只是启发式候选。 |
| C-073 | 1.8.10 | 修复 | changelog.md:85 | xcamctl diag 增加冲突详情段，保留模块/属性候选与证据供人工核对。 |
| C-074 | 1.8.10 | 修复 | changelog.md:86 | 属性与文件/XML 写入返回结构化结果；同值不重写，缺文件或字段归缺项。 |
| C-075 | 1.8.10 | 修复 | changelog.md:88 | 新增 `xcamctl plan <档位>` 只读预检：按当前门控、继承与增强档预计六类结果，不触碰属性或文件。 |
| C-076 | 1.8.10 | 修复 | changelog.md:90 | 每轮完整应用另写 `run/last_apply_detail.tsv`，逐条记录目标、键、旧值、回读值、结果与原因，带收尾标志。 |
| C-077 | 1.8.10 | 修复 | changelog.md:92 | WebUI 档位预览内嵌只读预检；诊断弹层显示最近应用，可导出固定字段白名单的脱敏应用报告（非整机诊断包）。 |
| C-078 | 1.8.9 | 修复 | changelog.md:112 | 关闭单个增强开关后立即撤销它写入的属性，不再需要重启才恢复。 |
| C-079 | 1.8.9 | 修复 | changelog.md:114 | 回滚后清空推荐与增强开关并停用模块，重启不再复活，重新启用从安全档开始。 |
| C-080 | 1.8.9 | 修复 | changelog.md:116 | 关闭推荐只收回它自己启用的增强项，手动开启的徕卡开关不再被一起关掉。 |
| C-081 | 1.8.8 | 修复 | changelog.md:138 | 纠正 polaris 首张成片的 HAL 活动相机：JPEG 完成前只有id0，id5 在首张完成后才建立。该张不再误记 `0,5`，其余 14 张配对不变。 |
| C-082 | 1.8.7 | 修复 | changelog.md:149 | 修复真机 Android shell 下相机版本及其他条目解析为空的问题。 |
| C-083 | 1.8.7 | 修复 | changelog.md:150 | 修复相机版本缓存过期后可能重复探测，失败时不回退旧值的问题。 |
| C-084 | 1.8.7 | 修复 | changelog.md:151 | 修复增强档应用时可能覆盖用户主档状态的问题。 |
| C-085 | 1.8.6 | 修复 | changelog.md:156 | 修复 LUT 成片时底部任务已用时间停在 0 秒的问题。 |
| C-086 | 1.8.6 | 修复 | changelog.md:157 | 修复夜景多帧与降噪首次点加号会一次跳两档的问题。 |
| C-087 | 1.8.6 | 修复 | changelog.md:158 | 修复夜景步进、摘要和应用结果可能不一致的问题。 |
| C-088 | 1.8.5 | 修复 | changelog.md:173 | 修复点按底栏切页时整页重影发虚，改为只切换一次。 |
| C-089 | 1.8.5 | 修复 | changelog.md:174 | 修复切回全宽底栏时偏左错位，展开全程保持居中。 |
| C-090 | 1.8.5 | 修复 | changelog.md:175 | 修复拖动手势结束后底栏动画失效，后续点按仍有平滑过渡。 |
| C-091 | 1.8.2 | 修复 | changelog.md:197 | 修复相机版本仍显示未知：兼容字段空白与占位值 |
| C-092 | 1.8.2 | 修复 | changelog.md:198 | 拿不到版本名时展示真实版本码，并继续查找后续真实相机包 |
| C-093 | 1.8.2 | 修复 | changelog.md:199 | 临时补齐系统命令路径，仅轻量包清单可用时也能回退版本码 |
| C-094 | 1.8.2 | 修复 | changelog.md:200 | 点击 M9 / M3 先显示进度胶囊、旋转指示与按钮忙碌文案 |
| C-095 | 1.8.2 | 修复 | changelog.md:201 | 绘制一帧后才调用同步桥，不再结束后才首次显示提示 |
| C-096 | 1.8.2 | 修复 | changelog.md:202 | 入库完成明确写「调色完成，已加入媒体库」 |
| C-097 | 1.8.2 | 修复 | changelog.md:203 | 失败、待确认与超时继续使用各自的告警或错误提示 |
| C-098 | 1.8.2 | 修复 | changelog.md:204 | 诊断、档位、风险、多帧降噪与自动启用同样先上屏处理中 |
| C-099 | 1.8.2 | 修复 | changelog.md:205 | 开关处理时显示底部胶囊；风险先预览，失败刷新回真值 |
| C-100 | 1.8.2 | 修复 | changelog.md:206 | 耗时动作成功后仍明确提示完成；并发忙碌状态独立计数 |
| C-101 | 1.8.1 | 新增 | changelog.md:219 | 修复 WebUI 相机版本与 HAL 指纹显示 |
| C-102 | 1.7.1 | 修复 | changelog.md:251 | WebUI 切档后所有档位报「未知指令: 」且生效 0 条apply 脚本的行和指令名归一化不再调用 tr，改用纯 shell 参数展开外部环境提供的 tr 不认 [:space:] 字符类也不会再把指令名抹空 |
| C-103 | 1.7.1 | 修复 | changelog.md:254 | 未知指令告警附上原始行文本空指令名、拼写错误、分隔符问题可直接定位 |
| C-104 | 1.8.10 | 修复 | changelogs/v1.8.10.md:4 | 修复生成成片、应用风险等级等场景的「已用 Ns」计时停在 0s 不动的问题。 |
| C-105 | 1.8.10 | 修复 | changelogs/v1.8.10.md:6 | 应用结果按事实分六类：改值、同值、拦截、缺项、失败、待合并。同值重写不再虚报新增，safe/功能开关拦截与缺键不再混成「已生效」。 |
| C-106 | 1.8.10 | 修复 | changelogs/v1.8.10.md:8 | 每轮完整应用写 run/last_apply.tsv；继承条目汇总到最外层，增强档记录触发开关与各自结果，缺失档位不默认为成功。 |
| C-107 | 1.8.10 | 修复 | changelogs/v1.8.10.md:10 | xcamctl status 展示主档与已启用增强档六类计数、最近应用阶段；冲突告警列出对象、中文原因与信号强弱，明确只是启发式候选。 |
| C-108 | 1.8.10 | 修复 | changelogs/v1.8.10.md:12 | xcamctl diag 增加冲突详情段，保留模块/属性候选与证据供人工核对。 |
| C-109 | 1.8.10 | 修复 | changelogs/v1.8.10.md:13 | 属性与文件/XML 写入返回结构化结果；同值不重写，缺文件或字段归缺项。 |
| C-110 | 1.8.10 | 修复 | changelogs/v1.8.10.md:15 | 新增 `xcamctl plan <档位>` 只读预检：按当前门控、继承与增强档预计六类结果，不触碰属性或文件。 |
| C-111 | 1.8.10 | 修复 | changelogs/v1.8.10.md:17 | 每轮完整应用另写 `run/last_apply_detail.tsv`，逐条记录目标、键、旧值、回读值、结果与原因，带收尾标志。 |
| C-112 | 1.8.10 | 修复 | changelogs/v1.8.10.md:19 | WebUI 档位预览内嵌只读预检；诊断弹层显示最近应用，可导出固定字段白名单的脱敏应用报告（非整机诊断包）。 |
| C-113 | 1.8.11 | 修复 | changelogs/v1.8.11.md:4 | 修复夜景多帧与降噪设为 1 后刷新状态被误转为布尔值、导致页面数值跳回 0 的问题。 |
| C-114 | 1.8.14 | 修复 | changelogs/v1.8.14.md:15 | 重启后页面只显示「运行中/已启用」：本机推荐开关在关闭时不写回 `RECOMMEND_ON=false`，重启后又被读成开启。 |
| C-115 | 1.8.8 | 修复 | changelogs/v1.8.8.md:20 | 纠正 polaris 首张成片的 HAL 活动相机：JPEG 完成前只有id0，id5 在首张完成后才建立。该张不再误记 `0,5`，其余 14 张配对不变。 |
| C-116 | 1.8.9 | 修复 | changelogs/v1.8.9.md:16 | 关闭单个增强开关后立即撤销它写入的属性，不再需要重启才恢复。 |
| C-117 | 1.8.9 | 修复 | changelogs/v1.8.9.md:18 | 回滚后清空推荐与增强开关并停用模块，重启不再复活，重新启用从安全档开始。 |
| C-118 | 1.8.9 | 修复 | changelogs/v1.8.9.md:20 | 关闭推荐只收回它自己启用的增强项，手动开启的徕卡开关不再被一起关掉。 |

## git 修复类提交（交叉引用，不计独立条目）

| hash | 日期 | 标题 |
|---|---|---|
| 5f48fab | 2026-12-28 | fix: 未知命令先加载库再提示；预检快照不比对 mtime |
| ed0ed19 | 2026-12-28 | fix: full-audit 白名单补上运行时目录 run/backup |
| a213d2a | 2026-12-24 | fix: update.json 的 versionCode 改为 JSON 数字并加门禁 |
| a8b5790 | 2026-12-24 | fix: 更新弹窗改读单版本日志快照 |
| 9dfccbb | 2026-12-24 | 补齐 xaga 真机验收并接入回归门禁 |
| ee9c6dd | 2026-12-23 | fix(webui): 修复底栏手势与弹层下拉交互 |
| 6877319 | 2026-12-22 | fix(update): changelog 字段改为 URL，管理器才会显示更新日志 |
| 06522df | 2026-12-18 | fix(xcamctl): webui state 临时目录改写法，避开全盘排查路径误报 |
| bea8345 | 2026-12-18 | fix: WebUI 提速/默认关液态玻璃/去底线/启动占位/诊断进度；修复 camver 未知与 printf too long |
| 3991d48 | 2026-12-17 | v1.5.3 修复：帮助文案/相机版本未知/WebUI 提速/液态玻璃增强 |
| b2acefb | 2026-12-17 | v1.5.2：WebUI 去启用/精简 action/启动快照/玻璃修复/相机版本修正 |
| 3f09cae | 2026-12-16 | 更新日志 1.4.1：补「修复」段，交付路径改 xcam-v1.4.1.zip |
| 2760139 | 2026-12-16 | 修 update.json 链接：资产名改 ASCII，zipUrl 指向 xcam-v1.4.1.zip |
| 7fa2119 | 2026-10-29 | tools/erofs.py 修跨块目录解析，丢项不再无声 |
| b17b457 | 2026-10-28 | 文档：补第六章 CamX 日志开关机制，修正 5.5 的 file/ 统计 |
| c33d0d0 | 2026-10-27 | v1.1.4 文档收尾：KEYS/PROFILES/SUPPORTED 去修辞重写，新增根 README 与 LICENSE |
| f1a00a1 | 2026-10-26 | v1.0.9: 新增镜头暗角自检 vignette，修正判据方向，补子命令回归 |
| 2db0b3d | 2026-10-25 | v1.0.7：修 run-tests 失效断言并接入门禁、包名去时间戳 |
| 91e9849 | 2026-10-25 | 修复 run-tests.sh 的 13 项失效断言并接入常规门禁（第 20 道） |
| c5f260a | 2026-10-25 | v1.0.6：熔断接线、用法列表补全、档位列表分组、Camera2 能力判据修正 |
| 35277f3 | 2026-10-25 | usage 与分发对齐检查、熔断真正接线、修 6 处打磨期 bug |
| c99fba7 | 2026-10-24 | 更新日志 v1.0.5 重排：新增/修复/改进/决定 四段归位 |
| a53cb90 | 2026-10-24 | 新增子命令冒烟门（27 个子命令 + 回滚真还原）；修 xc_err/xc_warn 在非终端被吞 |
| ba860fd | 2026-10-23 | 文档与现状对齐：档位清单 27→30、验证体系表重写、verify-zip 过时匹配串修正、撤出 105MB 构建产物 |
| 33eeb73 | 2026-10-23 | 修复档位递归丢失档位名、摘要重复打印、模拟环境 getprop 读回 |
| ac0b819 | 2026-10-10 | polaris fixture 更新为最新真机 dumpsys（9547 行） |
| 6306daf | 2026-10-09 | 修复硬件等级只认数字不认文本（真机全报 LEGACY，实际 FULL）；polaris fixture 换用真机新格式样本并加解析回归 |
| ca36eef | 2026-10-09 | 新增设备模拟器（用真机回传数据本地跑）；修 _pad 覆盖调用方变量导致状态列为空；验证包门补本地实跑 |
| f522072 | 2026-10-09 | 新增验证包结构门：静态扫 sh -c 块内单引号写法；修角色列同类问题 |
| 1a6ac7d | 2026-10-09 | v1.0.1.1：修平台串词（cross-platform 门首跑抓 2 处）；新增跨平台输出门；版本号统一 |
| 7d4747a | 2026-10-09 | 管理器输出重做：增强档改为一行一项+右对齐状态；说明搬进 xcam.conf；删 oplus-3a-log；修 applied.conf 说明重复 |
| dc2aee1 | 2026-10-09 | 新增通用性一致性门（交叉核对注册表与辅助表，首跑抓出 7 个主摄型号漏收）；修 scan sysfs 可写性标注误导 |
| e2e1f20 | 2026-10-09 | 修复 apply 无输出（用户看不到结果）；新增功能端到端门 34 项并接入构建；注释瘦身 |
| 6f9ea64 | 2026-10-08 | 修 scan sysfs 分发顺序：不再被无关的 xcam-scan 存在性卡住 |
| 5a74e20 | 2026-10-08 | 操作按钮重做：恢复分割线、补齐能力说明、显示芯片商品名、命令带解释；修 sun 世代映射与摄像头去重 |
| 6e78954 | 2026-10-08 | 修正 sensor 型号说明文案（已能反推，不再说'留空'） |
| 3a2c499 | 2026-10-08 | 新增按底尺寸反推 sensor 型号（联发科也能显示型号）；修正 xaga 主摄型号为 S5KGW1；全盘排查提速 |
| da1c29c | 2026-10-08 | 修复：删除误报充电IC为sensor的i2c扫描；数值round到两位小数；微距与超广角区分；硬件等级解析 |
| e20f985 | 2026-10-08 | 修复 xcam-night ISO 字段空格粘连；输出正确性门补 ISO 断言 |
| 6460016 | 2026-10-08 | 修复：xcam-night 硬件规格改用 Camera2 驱动（联发科不再只剩主摄）；多值字段空格粘连；新增输出正确性门与全盘排查门 |
| 346540f | 2026-10-08 | baseline: v1.0.1 修复轮次起点 |
