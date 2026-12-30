# BUG → 属性测试账本

> 任务：PRD `project-docs/PRD-bug-property-tests-20261227.md` ——「把修过的每一个 bug 变成一个属性测试」。  
> 自动生成：`python tools/bug_ledger_build.py`（`ALIASES`/`COVERED`/`BUGS` 在脚本里人工维护）。  
> 候选池：`project-docs/BUG-PROPERTY-CANDIDATES.md`（`python tools/bug_ledger_scan.py` 自动扫出）。

## 覆盖率（截至 2026-12-27）

| 指标 | 数值 |
|---|---|
| 原始候选条目（changelog 修复类 bullet） | 118 |
| 精确重复归并后（normalized 文本相同） | 93 |
| 语义别名再归并后（规范条目，账本 B-001…B-081） | 81 |
| **已 covered-new（新增属性测试锁定）** | **8** |
| covered-existing（既有门禁已锁） | 40 |
| manual-only（只能人工/真机验） | 29 |
| obsolete（代码/功能已删） | 4 |
| pending（待补属性 / 待分类） | 0 |
| 四项合计数 | 81 |
| 新增守卫（无候选，源码注释声明的历史坑） | 1（BUG-002） |
| 属性测试挖出的新缺口（未修） | 3（NEW-001 / NEW-002 / NEW-003） |

状态图例：`covered-new` = 本次新增属性测试锁定；`covered-existing` = 既有手写门禁已锁；`manual-only` = 只能人工/真机验；`obsolete` = 代码已删；`pending` = 未做（按 Phase 1 解析型 → Phase 2 状态机型 → Phase 3 数值/渲染型 补）。

## 已覆盖（covered-new，8 条规范条目 / 10 条属性：BUG-001…BUG-016 共 11 条，其中 BUG-012 未启用）

A 类解析型在 `test/property/prop-parsing.sh`；B 类状态型在 `test/property/prop-state.sh`；变异验证见 `project-docs/bug-property-red-evidence.txt`。

| 属性 ID | 账本 | 首修 | 一句话 bug | 根因 | 修复点（file:line） | 属性（固定种子生成器） | 红-绿（定向变异必红） |
|---|---|---|---|---|---|---|---|
| **BUG-001** | B-081 | 1.0.1 | 平台判定漏掉全部 sdm* 平台：匹配只写了 *sm*，sdm845 里没有 sm 子串，骁龙 845/710/660 被判 unknown | xc_platform 的 case 模式缺 *sdm*（及 canoe/kaanapali） | system/bin/xcam_common.sh:281（xc_platform 补 *sm*|*sdm*|*msm*|…|*kaanapali*） | prop-parsing.sh prop_begin BUG-001：24 case —— 已知 sdm/sm/msm/mt/exynos 平台串、ro.hardware 兜底、ro.soc.model=Dimensity、ro.soc.manufacturer、随机 sdm/sm/msm/mt 串 | 变异：去掉 *sdm* 分支 → PROP-FAIL BUG-001 platform=[sdm845] expected=[qcom] actual=[unknown] |
| **BUG-002** | —（守卫，不占候选） | — | xc_soc_series 世代标签映射顺序敏感：平台串互相包含，sdm845 会被 *sm* 吃成 8gen1 | case 按顺序匹配：更具体的老平台必须排在 sm* 兜底前 | system/bin/xcam_common.sh:289–323（295 sdm845|sdm845p|sda845 → qcom-845；319–321 兜底） | prop-parsing.sh prop_begin BUG-002：52 case —— 31 个已知平台（sdm845→qcom-845 … mt6989→mtk-d9300）+ 18 个随机 sdm/sm/mt 未知兜底非空 | 变异：删掉 sdm845 精确分支 → PROP-FAIL BUG-002（sdm845 落 qcom-legacy ≠ qcom-845） |
| **BUG-003** | B-080 | 1.0.1 | sensor 型号识别漏掉字母数字混合型号：正则只认纯数字后缀，S5KHM2 / S5KHM6 / OV50H / S5K3M3 / GC02M1 / SC201 匹配不上 | xc_sensor_pattern 的每组后缀写成 [0-9]{n} 而非 [A-Z0-9]{…} | system/bin/xcam_common.sh:754（xc_sensor_pattern 六组后缀放宽为字母数字） | prop-parsing.sh prop_begin BUG-003：50 case —— 36 个随机生成型号（S5K/IMX/OV/GC/SC/HI 六族）+ 8 个真实混合型号（S5KHM2…IMX766）+ 6 个无关串不得命中 | 变异：回退为纯数字后缀 → PROP-FAIL BUG-003（S5KHM2 抽不出） |
| **BUG-004** | B-028 | 1.8.2 | 相机版本仍显示未知：版本字段解析不兼容 `=`/`:` 与分隔符后空白、前导空白 | xc_cam_field_value 只按单一分隔符切且不剥空白 | system/bin/xcam_common.sh:1170–1190（1177 剥前导空白；1179 剥第一个 [=:]；1182–1187 剥分隔符后空白；1188 取首 token） | prop-parsing.sh prop_begin BUG-004：112 case —— versionName/versionCode × 11 种分隔符（=/:/带空白/tab）× 7 种前导（空/缩进/tab/干扰字段）× 随机版本串，另带尾部 minSdk=29 两轮 | 变异：删掉剥空白的 while 循环 → PROP-FAIL BUG-004（'versionName= v' 取到前导空格） |
| **BUG-005** | B-036 / B-040 | 1.5.3 / 1.5.2 | 相机版本缓存把脏值当合法版本读回：含「未知」、非法字符、或与包名相同的占位版本（camver 把包名再念一遍） | xc_cam_tuple_parse 早期只数两根竖线，不校验版本串 | system/bin/xcam_common.sh:1315–1328（1325 版本白名单 ''|未知|包名|[!0-9A-Za-z._-] 一律拒绝） | prop-parsing.sh prop_begin BUG-005：83 case —— 20 个随机合法三元组必须通过并回填；11 个畸形/占位/包名冒充/缺竖线必须拒绝且 XC_CAM_VER 保持空 | 变异：版本名校验整条删掉 → PROP-FAIL BUG-005（com.miui.camera||290000 被接受；未知/非法字符/包名冒充同样被放行） |
| **BUG-006** | B-054 | 1.5.1 / 1.8.2 | 版本名/版本号拼进状态行前未清洗：dumpsys 异常时可能抓到整段文本（展开进 printf 会 Argument list too long），null/Unknown/包名占位会进缓存 | 直接展开 dumpsys 抓到的原始值 | system/bin/xcam_common.sh:1251–1256（取首行 → tr -cd '0-9A-Za-z._-' → cut -c1-64 → 占位表清空 → 等于包名清空） | prop-parsing.sh prop_begin BUG-006：40 case —— 10 个随机含脏字符/超长版本名必须字符集合法且 ≤64；9 个占位值→空；70 位截到 64；versionCode=290000 取对 | 变异：去掉 tr 白名单 → PROP-FAIL BUG-006（脏字符进 _xcpf_vn） |
| **BUG-007** | B-017 | 1.8.7 | 相机版本缓存过期后可能重复探测；实时探测失败时不回退旧值（把可用版本变成「未知」） | 缓存过期路径没有 old 兜底；10 分钟内合法缓存才复用 | system/bin/xcam_common.sh:1335–1377（行 1355 age<600 复用；行 1371–1374 探测失败回退 _xccpc_old） | prop-parsing.sh prop_begin BUG-007：8 case —— 3 轮随机旧三元组 + 过期 2h + 探测失败必须 rc=0 且原样返回旧值；探测成功必须返回新元组并写回缓存 | 变异：删掉回退 old 分支 → PROP-FAIL BUG-007（probe-fail 返回空/rc=1） |
| **BUG-008** | B-052 | 1.5.2 | xc_stock_camera_pkgs 兜底正则把 xiaomi 拼成 xioami：ROM 改包名时按关键字找相机包漏掉 com.xiaomi.camera | 正则拼写错误 | system/bin/xcam_common.sh:350（grep -E 正则 xiaomi 拼写） | prop-parsing.sh prop_begin BUG-008：9 case —— pm 列出 com.xiaomi.camera 的 6 种后缀（空/.cn/.global/.pad/.camera/.cn.rc）必须收进候选；com.miui.camera.gp 必须收；GoogleCamera 不得混入；固定列表始终含 com.xiaomi.camera | 变异：xioami 拼回 → PROP-FAIL BUG-008（com.xiaomi.camera.cn 漏掉） |
| **BUG-009** | ? | 1.8.14 | 配置键被重复追加：xc_conf_set 在 applied.conf 里为同一键写多行（grep -q 命中后走整文件 awk 覆盖，但原逻辑若写错会 += 翻倍） | 配置写入需幂等：同键只留一行、后写覆盖先写 | system/bin/xcam_common.sh:107 xc_conf_set（awk 整体重写去重） | prop-state.sh prop_begin BUG-009：24 case —— 写 ENABLE_FAST_CAMERA 三次（true/false/true），同键只 1 行、后写生效、其它键不变 | 变异：if false; then（grep 分支永不生效，走 += 追加）→ PROP-FAIL BUG-009（duplicate lines expected 1 actual 3） |
| **BUG-010** | —（守卫，不占候选） | — | xc_conf 布尔值归一与缺省：1/yes/on/TRUE → true，0/no/off/false → false；缺键回默认 | 配置文件可能写 1/0、yes/no、ON/OFF 等不同写法 | system/bin/xcam_common.sh:88 xc_conf（归一段） | prop-state.sh prop_begin BUG-010：17 case —— 12 种写法归一 + 三种默认值 | （守卫性质：归一代码未被回退，变异不影响；见 PRD 说明） |
| **BUG-011** | ? | 1.8.14 | recommend off 分支应保持 RECOMMEND_ON=true（用户不手动关就不自动关），修复前会写回 false | v1.8.14 修复：recommend off 不再写 RECOMMEND_ON=false | system/bin/xcamctl:4011 xc_conf_set RECOMMEND_ON true | prop-state.sh prop_begin BUG-011：2 case —— 读 xcamctl off 分支源码，断言不存在 xc_conf_set RECOMMEND_ON false | （静态源码断言：源码里已无该串；属性靠 grep 锁） |

## 新发现缺口（属性测试挖出，未修；按 PRD 只记账、另开 PRD）

| 缺口 | 状态 | 现象 | 位置 | 证据 |
|---|---|---|---|---|
| NEW-001 | open（未修，另开 PRD） | ro.soc.manufacturer=MediaTek（驼峰 T）→ xc_platform 返回 unknown；xc_platform 的 *[Mm]ediatek* 只认小写「mediatek」，现实取值多为 MediaTek | system/bin/xcam_common.sh:275/282（xc_platform 的 mediatek 匹配） | `PROP-KNOWN-GAP NEW-001 seed=20261227 input=soc.manufacturer=MediaTek => unknown (want mtk)` |
| NEW-002 | open（未修，另开 PRD） | versionName=N/A → 先过 tr 白名单删掉 '/' 变成 NA，占位表 [Nn][Uu][Ll][Ll]|…|N/A 不再命中 → 脏值 NA 进缓存/状态行 | system/bin/xcam_common.sh:1251–1255（xc_cam_pkg_fields：先清洗后判占位） | `PROP-KNOWN-GAP NEW-002 seed=20261227 input=versionName=N/A => _xcpf_vn=[NA] (want empty)` |
| NEW-003 | open（第二轮属性测试挖出） | xc_lut_is_derived 的 *_[Ww][Mm].[Jj] 模式过宽：a_wm0123456789.jpg 这类名字被误判为派生图（会被跳过、不叠水印） | system/bin/xcamctl:3053–3063（xc_lut_is_derived 的 _wm 分支） | `PROP-KNOWN-GAP NEW-003 seed=20261227 input=a_wm0123456789.jpg` |

性质测试对这两条用 `PROP-KNOWN-GAP <缺口ID>` 单独打印、不计失败（门禁不红但每次都会提示），修好后应删除对应 known-gap 分支并改成正常断言。

## 规范条目表（B-001 起，全量）

| 账本 | 首修版本 | 状态 | 属性 | 一句话 bug（changelog 原文） | 归并进来的候选 |
|---|---|---|---|---|---|
| B-001 | 1.8.14 | covered-existing — test/test-autowm.sh + test-property-lifecycle.sh：recommend off 不写回 RECOMMEND_ON=false |  | 重启后页面只显示「运行中/已启用」：本机推荐开关在关闭时不写回 `RECOMMEND_ON=false`，重启后又被读成开启。 | C-067, C-114 |
| B-002 | 1.8.11 | covered-existing — test/webui-batch3-check.py：夜景多帧/降噪=1 不被转布尔、不跳回 0 |  | 修复夜景多帧与降噪设为 1 后刷新状态被误转为布尔值、导致页面数值跳回 0 的问题。 | C-068, C-113 |
| B-003 | 1.8.10 | covered-existing — test/webui-plan-detail-check.py：预检/最近应用/脱敏导出 |  | WebUI 档位预览内嵌只读预检；诊断弹层显示最近应用，可导出固定字段白名单的脱敏应用报告（非整机诊断包）。 | C-077, C-112 |
| B-004 | 1.8.10 | covered-existing — test/test-plan-detail.sh：last_apply_detail.tsv 头/尾 done/逐条/原因 |  | 每轮完整应用另写 `run/last_apply_detail.tsv`，逐条记录目标、键、旧值、回读值、结果与原因，带收尾标志。 | C-076, C-111 |
| B-005 | 1.8.10 | covered-existing — test/test-plan-detail.sh：plan 六类预计、零写入、快照一致 |  | 新增 `xcamctl plan <档位>` 只读预检：按当前门控、继承与增强档预计六类结果，不触碰属性或文件。 | C-075, C-110 |
| B-006 | 1.8.10 | covered-existing — test/test-apply-truth.sh：同值不重写、缺文件缺字段归缺项 |  | 属性与文件/XML 写入返回结构化结果；同值不重写，缺文件或字段归缺项。 | C-074, C-109 |
| B-007 | 1.8.10 | covered-existing — test/test-subcommands.sh / webui-batch3-backend.py：diag 冲突详情段 |  | xcamctl diag 增加冲突详情段，保留模块/属性候选与证据供人工核对。 | C-073, C-108 |
| B-008 | 1.8.10 | covered-existing — test/webui-batch3-backend.py + test-webui.sh：status 六类计数与最近阶段 |  | xcamctl status 展示主档与已启用增强档六类计数、最近应用阶段；冲突告警列出对象、中文原因与信号强弱，明确只是启发式候选。 | C-072, C-107 |
| B-009 | 1.8.10 | covered-existing — test/run-tests.sh:480 + test-plan-detail.sh：继承汇总/增强触发开关/缺档位不默认成功 |  | 每轮完整应用写 run/last_apply.tsv；继承条目汇总到最外层，增强档记录触发开关与各自结果，缺失档位不默认为成功。 | C-071, C-106 |
| B-010 | 1.8.10 | covered-existing — test/test-apply-truth.sh：应用结果六类计数（同值不重写、拦截/缺项不虚报） |  | 应用结果按事实分六类：改值、同值、拦截、缺项、失败、待合并。同值重写不再虚报新增，safe/功能开关拦截与缺键不再混成「已生效」。 | C-070, C-105 |
| B-011 | 1.8.10 | covered-existing — test/webui-progress-check.py：已用 Ns 计时逐秒独立 |  | 修复生成成片、应用风险等级等场景的「已用 Ns」计时停在 0s 不动的问题。 | C-069, C-104 |
| B-012 | 1.8.9 | covered-existing — test/test-property-lifecycle.sh：关闭推荐只收回自己启用的增强项 |  | 关闭推荐只收回它自己启用的增强项，手动开启的徕卡开关不再被一起关掉。 | C-080, C-118 |
| B-013 | 1.8.9 | covered-existing — xC_clear_persisted_selection（rollback 清推荐+增强+置 safe-defaults）+ test-property-lifecycle.sh |  | 回滚后清空推荐与增强开关并停用模块，重启不再复活，重新启用从安全档开始。 | C-079, C-117 |
| B-014 | 1.8.9 | covered-existing — test/test-enhancement-state.sh：关单个增强开关立即撤销属性 |  | 关闭单个增强开关后立即撤销它写入的属性，不再需要重启才恢复。 | C-078, C-116 |
| B-015 | 1.8.8 | manual-only — polaris 真机实拍 15 张成片做 HAL 活动相机配对，只能真机验 |  | 纠正 polaris 首张成片的 HAL 活动相机：JPEG 完成前只有id0，id5 在首张完成后才建立。该张不再误记 `0,5`，其余 14 张配对不变。 | C-001, C-081, C-115 |
| B-016 | 1.8.7 | covered-existing — test/test-apply-truth.sh / test-plan-detail.sh：增强档不覆盖主档（XC_APPLY_ENHANCEMENT 语义） |  | 修复增强档应用时可能覆盖用户主档状态的问题。 | C-004, C-084 |
| B-017 | 1.8.7 | covered-new | BUG-007 | 修复相机版本缓存过期后可能重复探测，失败时不回退旧值的问题。 | C-003, C-083 |
| B-018 | 1.8.7 | manual-only — 真机 Android shell（mksh/toybox）下分包体解析，主机 bash 不等价 |  | 修复真机 Android shell 下相机版本及其他条目解析为空的问题。 | C-002, C-082 |
| B-019 | 1.8.6 | manual-only — 夜景步进、摘要与应用结果一致性，需真机交互 |  | 修复夜景步进、摘要和应用结果可能不一致的问题。 | C-007, C-087 |
| B-020 | 1.8.6 | manual-only — WebUI 夜景多帧/降噪加号步进，需真机 WebView 手测 |  | 修复夜景多帧与降噪首次点加号会一次跳两档的问题。 | C-006, C-086 |
| B-021 | 1.8.6 | covered-existing — test/webui-progress-check.py：LUT/卡片已用时间逐秒更新、不归零 |  | 修复 LUT 成片时底部任务已用时间停在 0 秒的问题。 | C-005, C-085 |
| B-022 | 1.8.5 | manual-only — 拖动手势结束后底栏动画状态（真机触摸观感） |  | 修复拖动手势结束后底栏动画失效，后续点按仍有平滑过渡。 | C-010, C-090 |
| B-023 | 1.8.5 | manual-only — 底栏全宽切换居中错位（视觉几何） |  | 修复切回全宽底栏时偏左错位，展开全程保持居中。 | C-009, C-089 |
| B-024 | 1.8.5 | manual-only — 底栏切页重影（真机 WebView 渲染观感） |  | 修复点按底栏切页时整页重影发虚，改为只切换一次。 | C-008, C-088 |
| B-025 | 1.8.2 | covered-existing — test/webui-action-check.py + webui-switch-check.py：耗时动作进度胶囊/乐观值 |  | **耗时动作反馈**：保留开关/档位/推荐的后台 apply，不增加请求；开关保存与自动启用显示底部胶囊，风险等级先乐观预览，失败后静默刷新回真值；档位/风险/夜景调整结束明确 toast 成功或错误；忙碌标记改引用计数，并发任务互不清除。 | C-014, C-098, C-099 |
| B-026 | 1.8.2 | covered-existing — test-lut.sh / webui-action-check.py：完成 toast 文案含「已加入媒体库」 |  | **完成文案**：已确认入库时 toast 明确为「M9/M3 调色完成，已加入媒体库」；仅通知、登记失败、未知状态与超时继续使用各自的告警/错误语义。 | C-013, C-095, C-096 |
| B-027 | 1.8.2 | covered-existing — test/webui-action-check.py：耗时动作先画进度胶囊再调执行桥 |  | **耗时操作点击无中间反馈**：v1.8.1 虽已写进度胶囊和按钮忙碌文案，却在同一个 JavaScript 任务里立刻调用执行桥；APatch 的同步 `APatch.exec` 会占住 WebView 主线程到 shell 结束，导致提示直到完成才首次上屏… | C-012, C-093, C-094, C-097 |
| B-028 | 1.8.2 | covered-new | BUG-004, BUG-006 | **相机版本仍显示未知**：版本字段解析兼容 `=`/`:` 与分隔符后空白，拒绝 `null`/`Unknown`/包名占位；没有可用 `versionName` 时展示真实数字 `versionCode`，并在 `dumpsys`/`cmd` 读取不全时用… | C-011, C-091, C-092 |
| B-029 | 1.8.1 | covered-existing — test/webui-switch-check.py：80ms 去抖/同键串行/失败回滚 |  | **开关竞态**：点击乐观显示后 80ms 去抖；共享一轮 `enable`；同键在途不并发，目标变化时旧回包不确认新值，成功后立即补发最新目标；失败回滚到已确认值并显示原文。不同键互不阻塞，后台刷新不抢清待确认状态。真实无头 Edge 下 `test/web… | C-016 |
| B-030 | 1.8.1 | covered-existing — test/test-cam-info.sh、test-cam-info 脚本：xc_cam_pkg_fields 全局变量与 HAL 指纹多路径去重 |  | **相机信息与 HAL 指纹**：`xc_cam_pkg_fields` 清理解析中嵌套全局变量污染；HAL 指纹覆盖软链、主路径优先级、ODM 与 MTK 多路径去重；缓存不返回脏空值，WebUI 显示实际相机版本与 HAL 指纹。新增 `test/test… | C-015, C-100 |
| B-031 | 1.7.1 | covered-existing — 同 C-018（未知指令告警带原始行文本；test/test-apply-truth.sh） |  | 未知指令告警附上原始行文本空指令名、拼写错误、分隔符问题可直接定位 | C-103 |
| B-032 | 1.7.1 | covered-existing — test-apply-truth.sh：未知指令告警带原始行文本 |  | **未知指令告警带上原始行文本**：拼写错误、分隔符问题和空指令名可直接从日志区分。 | C-018, C-102 |
| B-033 | 1.7.1 | covered-existing — test-apply-truth.sh/check-mksh-patterns.py：read 循环不再用 tr 归一化 |  | **WebUI 切档后全部指令变成空 kind**：`xcam_apply.sh` 的 `read` 循环不再调用 `tr` 做行/指令名归一化，改用纯 POSIX sh 参数展开剥离行尾及 `kind` 首尾的 CR、空格、Tab。解析结果不再受调用环境里 … | C-017, C-101 |
| B-034 | 1.6.0 | manual-only — 帮助卡文案为静态展示文本，需肉眼核对 |  | 帮助卡文案过时：去掉了「液态玻璃默认关闭，可在设置页打开」与「改这里刷新就能看到」。 | C-019 |
| B-035 | 1.5.3 | manual-only — 帮助卡文案为静态展示文本，需肉眼核对 |  | **帮助文案过时**：去掉「点启用来解开 disable」等旧步骤，改为最新的「点档位/开关自动应用（自动启用），出错 xcamctl rollback」流程。 | C-022 |
| B-036 | 1.5.3 | covered-new | BUG-005 | **相机版本显示「未知」**：读缓存时丢弃含「未知」的脏值、不再把「未知」写进缓存；仍拿不到时现场重算一次。 | C-021 |
| B-037 | 1.5.3 | covered-existing — test/webui-perf.sh + test-webui.sh：渲染签名化与去重刷新 |  | **从管理器进入 WebUI 慢 / 切档卡顿**：渲染签名化，开关/档位内容没变就不再整块重建 DOM；切档、静默刷新的同步延迟从 2.5s 缩到 1.2s 并删掉重复刷新。 | C-020 |
| B-038 | 1.5.2 | covered-existing — test-subcommands.sh / test-apply-truth.sh：xcamctl MODDIR 解析 |  | 修 `MODDIR` 解析，`sh action.sh` 相对调用不再静默退出。 | C-038 |
| B-039 | 1.5.2 | covered-existing — action.sh 状态精简：test-webui.sh 断言状态含必要字段且不含清单 |  | 删掉里面重复拼的机型/芯片/相机/档位/增强档清单（旧版 163 行，跟 `xcamctl status` 各维护一份，必然不同步）。现在三行：版本+运行状态、档位、相机版本+属性条数；熔断、HAL 异常、模块冲突才追加 `⚠` 行。 | C-037 |
| B-040 | 1.5.2 | covered-new | BUG-005 | `camver` 取到版本串后若与包名相同就判空，页面显示「未知」而不是把包名再念一遍。 | C-036 |
| B-041 | 1.5.2 | covered-existing — webui 液态玻璃 CSS 常量（玻璃档/默认档对比） |  | 顺带把玻璃档和默认档拉开距离：底更薄、`blur(30px) saturate(260%)`、选中胶囊更亮。以前开了跟没开一样，是因为底一直压着不透明。 | C-035 |
| B-042 | 1.5.2 | covered-existing — webui 液态玻璃 CSS 常量（视觉项，可用 ui 门禁或人工） |  | `::after` 里右下角那层 `rgba(255,150,210,.20)` 色散光斑叠在 `mix-blend-mode:screen` 上会泛洋红。换成冷蓝，两条 inset 粉色边光也一并换掉。 | C-034 |
| B-043 | 1.5.2 | manual-only — 后端两缓存并发跑（冷启动提速）属性能，需真机测量 |  | 后端 `xc_webui_state` 里相机包版本（dumpsys）和 HAL 指纹（sha256）两份缓存都失效时改成并发跑，冷启动少等一半。 | C-033 |
| B-044 | 1.5.2 | covered-existing — test/webui-polish-check.py：localStorage 回显最近记录 |  | 先把上次读到的状态画出来（存 localStorage），再后台刷新：慢设备、APatch/fp 分支这种起 shell 要几秒的环境，进去就有内容，右上角一个转圈表示还在刷新。 | C-032 |
| B-045 | 1.5.2 | covered-existing — test/webui-switch-check.py：disable 后首次改配置自动先 enable |  | 模块若被 `xcamctl disable` 停用过，页面第一次改配置会自动先 `enable` 再应用，不用去别处点按钮。首页那行状态会写清楚「到配置页点任意档位或开关会自动重新启用」。 | C-031 |
| B-046 | 1.5.2 | manual-only — 首页模块卡/启用卡删除属页面结构，需真机 WebView 核对 |  | 首页「模块」卡片和配置页的启用/停用卡片都删了。点档位、点开关、套推荐、改夜景参数直接生效——以前要先点「启用并应用」才能改档位，换个档位还得回首页，纯属自己给自己设门槛。 | C-030 |
| B-047 | 1.5.2 | manual-only — 推荐开关调用超时数值（90000→30000）属实现常量，需真机/跨机验证 |  | 推荐开关调用超时从 90s 降到 30s，和其他操作一致。 | C-029 |
| B-048 | 1.5.2 | covered-existing — test/webui-switch-check.py：swPending 期望值不被旧 state 打回 |  | 新增 `swPending` 表：点击开关/推荐开关后记录期望值，`render()` 重建开关时按期望值显示，不再被中途返回的旧 state 打回；`quietRefresh` 拿到与期望一致的服务端值才清除。超时自动作废（开关 15s / 推荐 20s）。 | C-028 |
| B-049 | 1.5.2 | manual-only — 「上次记录」单行省略与 title 悬停属视觉，需真机 WebView |  | 「上次记录」单行省略 + `title` 悬停看全文，长日志不再撑爆卡片。 | C-027 |
| B-050 | 1.5.2 | manual-only — 旧 WebView 触摸回退分支（无 PointerEvent），需老 WebView 真机 |  | `touchcancel` 现在只收尾，不再误切页签；旧 WebView 的触摸回退分支补上 `suppressClick = true`，拖完松手不会误触页签按钮。 | C-026 |
| B-051 | 1.5.2 | covered-existing — test-subcommands.sh：status 平台行 soc 为空时不打印 unknown () |  | `xcamctl status` 的「平台」行在 soc 为空时不再显示 `unknown ()`，只打印平台名；平台未知时显示 `未知`。 | C-025 |
| B-052 | 1.5.2 | covered-new | BUG-008 | `xc_stock_camera_pkgs` 兜底正则把拼错的 `xioami` 改回 `xiaomi`，ROM 改包名时按关键字找相机包不再漏掉 `com.xiaomi.camera`。 | C-024 |
| B-053 | 1.5.2 | covered-existing — test-lut.sh/test-autowm.sh：webui background apply 不传档位不清空 state |  | `xc_webui_bg_apply` 原先无论是否指定档位都执行 `printf '%s' "$1" > "$XC_MODSTATE"`：toggle 传空串会把 `run/state` 清空，`webui state` 于是回退到 `xc_best_pro… | C-023 |
| B-054 | 1.5.1 | covered-new | BUG-006 | `xc_cam_pkg_version` 里版本名/版本号先取第一行、只留 `[0-9A-Za-z._-]`、限 64 字符再拼状态行，避免 dumpsys 异常输出把整段文本展开进 printf。 | C-043 |
| B-055 | 1.5.1 | manual-only — 诊断包按钮忙碌态文案与超时 120s（真机 WebView 交互） |  | 点击后按钮变「正在生成诊断包…」并置灰，下方说明改为「正在收集状态与日志，通常需要几秒到十几秒，请稍等…」，同时弹 toast；成功/失败分别给提示并恢复按钮；超时放宽到 120s。 | C-042 |
| B-056 | 1.5.1 | covered-existing — test/webui-switch-check.py：toggle 超时缩短（常量） |  | toggle 超时从 90s 降到 30s（后端 toggle 已是立即返回、apply 后台跑）。 | C-041 |
| B-057 | 1.5.1 | covered-existing — test/webui-polish-check.py：quietRefresh 不置 busy 不弹 toast |  | 静默刷新 `quietRefresh` 不再置 `busy`、不再弹 toast、超时直接忽略（`callWithTimeout(..., true)`），不会再出现提示文字已经显示但界面还在等状态的情况。 | C-040 |
| B-058 | 1.5.1 | manual-only — 液态玻璃胶囊/高光/边缘镜面（CSS 观感），需真机 WebView |  | 未开液态玻璃时，拖动中的指示胶囊按主题走底栏同色系（浅色 `rgba(0,0,0,.08)`、深色 `rgba(255,255,255,.16)`），不再是一块浅蓝；开液态玻璃时仍用玻璃质感胶囊。 | C-039 |
| B-059 | 1.5.0 | obsolete — 已知限制：Chromium WebView 的 backdrop-filter 不支持 url()，设计取舍而非缺陷 |  | 已知限制：Chromium WebView 的 `backdrop-filter` 不接受 `url()`，所以「真实折射位移」用边缘色带 + 镜面高光来模拟，没走 SVG 滤镜。 | C-051 |
| B-060 | 1.5.0 | manual-only — 液态玻璃胶囊（CSS 观感） |  | 胶囊：背景 `.10→.04` 渐变 + `blur(14px) saturate(210%) brightness(1.1)` + 1px 内发光描边 + 上下双色内阴影；松手弹性动画改成压扁回弹（`scale(1.10,.98) → scale(.90,1… | C-050 |
| B-061 | 1.5.0 | manual-only — 液态玻璃动态镜面高光（CSS 观感） |  | 动态镜面高光（`::after`）：`radial-gradient` 光斑跟随手指位置（CSS 变量 `--gl-x/--gl-y`，拖动和按下时都会更新），叠加斜向高光带与蓝/粉双色光斑；拖动时 `opacity` 提升到 1。 | C-049 |
| B-062 | 1.5.0 | manual-only — 液态玻璃边缘镜面 conic-gradient（CSS 观感） |  | 边缘镜面（rim light）：`conic-gradient` 沿圆周的 1px 渐变描边（`::before`，用 `mask-composite` 只留边框）+ 多重 `inset box-shadow`：顶部冷白高光、底部蓝紫反光、左右冷暖色散（模拟玻… | C-048 |
| B-063 | 1.5.0 | manual-only — 液态玻璃底栏 backdrop-filter（CSS 观感） |  | 底栏本体：`backdrop-filter:blur(34px) saturate(230%) brightness(1.12)`，底色降到 `.055/.02`（深色 `.05/.015`）——足够透，底下的卡片文字/色块能透出来。 | C-047 |
| B-064 | 1.5.0 | manual-only — 旧 WebView 触摸回退（真机老 WebView） |  | 旧 WebView 无 `PointerEvent` 时回退到 `touchstart/touchmove/touchend`，逻辑与 pointer 一致。 | C-046 |
| B-065 | 1.5.0 | manual-only — 松手切到手指最后所在页签（真机触摸交互） |  | 松手切到的页签 = 手指最后所在的页签；拖动结束在捕获阶段吞掉 `click`，不会误触按钮切页。 | C-045 |
| B-066 | 1.5.0 | manual-only — 拖动阈值 >6px 与 preventDefault（真机触摸交互） |  | 拖动判定改为「移动 >6px 才开始」，按下瞬间不做任何视觉变化，避免点按被误判成拖（借鉴 iOS UITabBar 的 tap/pan 分离）；拖动中 `pointermove` 持续 `preventDefault()`，不让页面跟着滚。 | C-044 |
| B-067 | 1.4.9 | manual-only — 旧 WebView 触摸回退（同 C-046） |  | 兼容旧 WebView：无 `window.PointerEvent` 时用 `touchstart/touchmove/touchend` 同一套逻辑。 | C-055 |
| B-068 | 1.4.9 | manual-only — 拖动结束吞 click（真机触摸交互） |  | 拖动结束在捕获阶段吞掉 `click`，防止松手误触切页。 | C-054 |
| B-069 | 1.4.9 | manual-only — 拖动跟随/高亮/回弹（真机触摸交互） |  | 拖动过程中 `follow(x)` 让胶囊跟随手指、经过的页签 `data-hot="1"` 高亮；松手选最近页签并弹回（`bounce` 回弹动画，0.48s `cubic-bezier(.34,1.56,.64,1)`）。 | C-053 |
| B-070 | 1.4.9 | manual-only — pointerdown 手势与 6px 阈值（真机触摸交互） |  | `pointerdown` 落在底栏任意位置（含按钮上）都进入手势，**移动超过 6px 才判定为拖动**并锁定胶囊（`transition:none`、`dragging` 放大）；没移动就是普通点按，照常走 `button.onclick` 切页。 | C-052 |
| B-071 | 1.0.3 | obsolete — 开关块括号起点对齐（一次性排版） |  | 开关块的括号起点对齐。 | C-058 |
| B-072 | 1.0.3 | obsolete — module.prop description 去失效链接（一次性文案） |  | `module.prop` 的 description 去掉失效链接。 | C-057 |
| B-073 | 1.0.3 | obsolete — 清除 5 处死引用（一次性清理，已无对应文件） |  | 清除 5 处指向已移出模块的 md 文档的死引用（用户点开是空的）。 | C-056 |
| B-074 | 1.0.1 | covered-existing — tools/erofs.py 偏移与 superblock 字段：test_capture_analyzer.py / erofs 相关门禁 |  | **`erofs.py` 超级块字段偏移错误**：`blocks` / `meta_blkaddr` /`feature_incompat` 都读错了位置，导致 inode 表基准算飞、子目录全部越界。 | C-066 |
| B-075 | 1.0.1 | covered-existing — test/verify-package-customize.sh：_say 语句粘连已修 |  | **`test/verify-package-customize.sh` 语句粘连**：`_say ""_say ""` 缺换行，会打印出字面量 `_say`。 | C-065 |
| B-076 | 1.0.1 | covered-existing — test-subcommands.sh：dump 结尾显式 return 0 |  | **`xcamctl dump` 退出码假失败**：结尾是 `[ -f ] && {...}`，文件不存在时整个命令返回 1。已加显式 `return 0`。 | C-064 |
| B-077 | 1.0.1 | covered-existing — test-apply-truth.sh：未知指令带原始行文本（同 C-018） |  | **`file\|` 指令字段数不校验**：少写一段竖线会让 4 个参数整体错位，往错位的目录/键上写且不报错。运行时现已先数字段并明确跳过。 | C-063 |
| B-078 | 1.0.1 | manual-only — 跳过计数 _skipped/_nskip 统一，需真机实拍档位查看跳过数 |  | **跳过计数有两套变量**（`_skipped` / `_nskip`）：7 处跳过写在 `_nskip` 上，而汇总只读 `_skipped`，于是"跳过 N 条"永远是 0 —— 恰好把"为什么我的档位没生效"这条线索藏了起来。已统一，并补上两处原本不计数… | C-062 |
| B-079 | 1.0.1 | manual-only — sensor 数与摄像头数分开报，需真机实拍相机信息确认 |  | **sensor 数与摄像头数混为一谈**：识别不出型号时会被误读成"只有一颗摄像头"。现在两个数字分开报，并明确提示"有 N 颗型号未识别，不是摄像头不存在"。 | C-061 |
| B-080 | 1.0.1 | covered-new | BUG-003 | **sensor 型号识别漏掉字母数字混合型号**：正则要求纯数字后缀，于是`S5KHM2` / `S5KHM6` / `OV50H` / `S5K3M3` / `GC02M1` / `SC201` / `HI846`全部匹配不上。高通机型有 tuning 表… | C-060 |
| B-081 | 1.0.1 | covered-new | BUG-001 | **平台判定漏掉全部 `sdm*` 平台**：匹配模式只写了 `*sm*`，而 `sdm845` 里`s` 后面是 `d`，不存在 `sm` 子串 —— 骁龙 845/710/660 等机型整机被判成`unknown`，连带"画质可调性"报成"平台未识别"、档… | C-059 |

## 复核方式

```
python tools/bug_ledger_scan.py        # 重扫 changelog → candidates.json / .md
python tools/bug_ledger_build.py        # 重建本账本
bash test/property/run-property.sh      # 属性测试门（默认 seed=20261227）
python test/property/red-check.py       # 定向变异红验证（约 6 分钟，产出 red-evidence）
XCAM_PROP_SEED=12345 bash test/property/run-property.sh   # 换种子复跑
```
