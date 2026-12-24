# 待办与调研清单

还没做的事，以及明确不再做的事。原 TODO-v1.0.2.txt / TODO-CAMERA2-TAGS.md 并入本文件。

## 2026-12-23/24 收口状态

- **Camera2 三标签已落代码**：`xc_camera_list` 追加卷帘、AE 模式、超焦距三列，`xcamctl cams` 同步显示；新增真实 polaris 片段与卷帘原文最小夹具。真机 dumpsys 未出现卷帘键，只有 HAL metadata 有原文，因此不假称已在真机读到该值，也未改 `boot`。见 `PRD-todo-closeout-20261223.md`。
- **Camera2 字段契约已完成（打磨 D）**：`XC_CAMERA_FIELDS` 单点定义 11 个字段，物理去重/角色判定按名字建列，`xc_sensor_coverage`、`xcamctl cams`、`xcam-night` 命名读取；对外仍输出 11 列并兼容旧 8 列。本地 RC 中三处消费者进一步改为一次批量读取（批量基准 13549 → 1414 ms，仅主机合成夹具）；契约门扩到 69 项并加了已知位置写法的静态禁令。B（ISO 对照）只保留文档，C（3A 会话）暂缓，均未写代码。见 `PRD-polish-round-20261223.md`、`PRD-rc-seal-20261223.md`。
- **qcom-3a-dump 已落独立诊断档**：只启用 KEYS 有原厂取值证据的三个开关并恢复缓冲；两个仅旧 TODO 提名的候选键留注释。无真机落盘验证，不能算已实测有效。
- **dada 日志量化仍待真机**：离线无设备，只交付 `RUNBOOK-dada-log-quantify.md`；未产生新的量化数字。
- **v1.8.8 已正式发布（2026-12-24）**：用户明确授权提交并完成发版；正式提交与轻量标签 `v1.8.8` 均为 `9dfccbba345c9a27ab86aac67b120217e1f024a7`。发布前完整重建 **34/34 通过（643.6 秒）**，包自检 **134/0**，133 个文件，最终包 1239319 B、SHA256 `5335851fec472e0f8b194c2d0976ce723c438377f94e512dcd7d1dfe2ab0c249`，与重建前候选包内 133 个文件逐字节一致。GitHub Release `https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.8` 为 Latest，资产重新下载、远端 `update.json` / `changelog.md` raw 与桌面副本均已核对；桌面新增同版 zip 与 `release-notes-v1.8.8.md`，旧 v1.8.7 保留。细节见 STATE.md。
- **更新弹窗只显示当前版本（2026-12-24）**：用户反馈 APatch 与另一管理器都列出全部历史；根 `changelog.md` 是 10 版累计归档，而管理器对 `update.json.changelog` 取回后整段展示、不过滤版本。新增 `changelogs/v1.8.8.md` 单版快照（23 行），`update.json.changelog` 改指它；累计 `changelog.md` 保留，`tools/release.ps1` 改指 `changelogs/<tag>.md` 并缺文件即停，`test/check-update-json.ps1` 卡标题数和标题版本，README 补说明并修正版本头。提交 `a8b5790` 已推 master，无参数 raw 更新源已返回新地址和单版正文。不改版本、安装包、标签或 Release 资产；见 STATE.md。
- **xaga 真机复核已有结果（2026-12-24）**：用户授权 USB 自主验证后，Redmi Note 11T Pro 上两版 `xcamctl cams` / `xcam-night keys` 功能通过；新版只多预期 5 行 Camera2 诊断，夜景输出逐字节相同。同代码真机微基准确认批量读取对 cams 省 87.7%（8.14×）、夜景省 81.9%（5.51×）；但整包端到端 3 轮在设备高负载下新版反而 cams 慢 10.3%、night keys 慢 2.6%，未显示整包提速，也不能凭 3 轮坐实回归。详见 `DEVICE-xaga-20261224.md`。未刷模块，手机临时目录已清理。
- **xaga 真机结果已固化为主机门禁（2026-12-24）**：`test/xaga-real.sh` 用脱敏整包夹具回归真机金样、Camera2 权限错误诊断、5 颗摄像头去重/角色和主机相对微基准，默认 3 轮 14 项通过、72.3 秒；`run-gates.ps1` 门数 33 → 34，完整门禁 **34/34 通过（1061.6 秒）**。仅主机对照，不替代下方仍挂起的真机项。
- **仍挂起**：dada 无真机，日志量化与 `qcom-3a-dump` 实际落盘/恢复沿用旧记录、未新增验证；polaris 真机卷帘实值仍未取得。xaga 上“批量函数提速、整包端到端收益未证实”，后续需拆解固定开销/新增诊断成本并在低负载更多轮复核；不能把函数级收益写成整包收益。
- **发版脚本后续**：`tools/release.ps1` 已加护栏：本地同名 `git tag` 失败立即中止，不再继续推送或建 Release；仍未改变正常发版流程，也未在旧标签场景整套重跑。

---

## v1.0.2 待办

（原文件 TODO-v1.0.2.txt，已并入本文件）

v1.0.2 待办（v1.0.1 收尾时留）

1. 比对 Xiaomi 15（dada，新世代 CamX）的键名

   背景：模块现有的 CamX 键表全部来自 Xiaomi MIX 2S（polaris，骁龙 845，2018 年）。
   Xiaomi 15 是 sm8750 世代，键名可能完全不同，那些键可能就是新的可调项。

   做法：在 Xiaomi 15 上执行 xcamctl scan keys，把输出与现有键表比对，
   看有没有新出现的、且属于"纯开销类"（日志/转储/统计）的键可以收录。
   注意：涉及画质调优的键要谨慎，先看有无官方文档或实机验证支撑。

   这是 v1.0.1 之后唯一还能挖出新东西的方向，因为它是从真机数据出发，
   而不是继续在网上推测。

   2026-10-27 部分实证：K100 Pro Max（sm8850）差集结果

   材料：`local/probe-1026/k100_full.txt`（REDMI K100 Pro Max 的 dumpstate，
   `ro.board.platform=canoe`、`ro.soc.model=SM8850`，比小米 15 的 sm8750 新半代）
   与 `local/probe-1026/props.txt`（polaris 真机属性）。

   相机相关属性：polaris 47 条，K100 112 条。差集只有三类：

   ① polaris 那批 CamX 日志与转储键在 sm8850 上全部消失：`logInfoMask`、
      `logPerfInfoMask`、`logVerboseMask`、`imageDumpMask`、`autoImageDump`、
      `reprocessDump`、`offlineImageDumpOnly`、`enableFPSLog`、`operationMask`、
      `performance.mode` / `perf.mode`、`disablePDAF`、`af.depthfocus`、
      `overrideEnableMFNR`。
   ② 新增的基本是厂商私有功能开关，属行为类而非纯开销：`gesture.emoji.*`、
      `skynet.*`、`cameramind`、`dsac`、`mivi`、`mialgoengine.openlifo`、
      `cloud.camerabpf.enable`、`enableDymicDecreaseRFPower`、`3rd*.scenes`。
   ③ 看着像日志/调试的只剩 6 条：`persist.vendor.camera.logstate`、
      `persist.vendor.camera.mawlog.main`、`persist.vendor.cameraopt.loglevel`、
      `persist.sys.miui.cameraopt.debug`、`vendor.debug.camera.perframeDebug`、
      `vendor.camera.sensor.logsystem`。

   结论：原来指望的「新世代藏着一批零风险开销键」基本不成立，收益预期要下调。
   这 6 条也只是候选，能否设置、设了能减多少日志都还没验证。

   2026-10-27 补正：上面 ① 的判断已被后续实证推翻。Redmi K60 至尊版
   （corot，MTK 天玑 9200+）的整机 dump 里，那批 CamX 日志与转储键全部存在，
   说明「在 sm8850 上消失」只是那台机器没设置过，属取样偏差，不是新平台砍掉。
   收益预期下调的依据因此只剩 ② ③ 两类新增键的质量，不再是「键没了」。
   实测明细见 SUPPORTED.md 4.1。

   局限（结论别用过头）：getprop 只反映本机设置过的属性，没出现不等于键不存在，
   更不等于键无效。`camxoverridesettings.txt` 本体（最权威的键名来源）不在 dumpstate
   里，还得从真机或固件包读。

   2026-10-28 已补齐：dada 那份 `camxoverridesettings.txt` 拿到手了（287 键原厂配置，
   原文照录进 KEYS.md 五、5.7），`profiles/device-dada/overrides.list` 已按实测补上
   13 条日志文件键。取法二选一，键名层面等价：
     · 真机：`adb shell "su -c cat /vendor/etc/camera/camxoverridesettings.txt"`
     · 固件：`tools/lpunpack.py` 拆 `super.img` → `tools/erofs.py` 读 vendor 分区
   键名层面的事到此为止。「改了有没有效果」只能真机验证，与键名存在性是两件事——
   这项剩的是量化（dada 机主跑 `xcamctl boot 3` 记基线 → `xcamctl apply device-dada` → 再测），
   明细见 STATE.md 九、待办第 1 条。

2. qcom-3a-dump 档位（可选，优先级低）

   用 CamX 的 3A 调试数据组把每帧 3A 数据落盘：
   enable3ADebugData / enableTuningMetadata / dumpDebugDataEveryProcessResult

   性质：这是诊断工具，不是画质提升。产出在 /data/vendor/camera/，
   需 PC 端工具分析。有落盘体积与 I/O 成本。
   如果不是为了深度调试，做了也用不上 —— 所以列为可选。

3. 已明确不做的事（别再重复调研）

   - ISP 算法替换：编译进 .so，厂商不公开格式，需要重编 HAL
   - 曝光/增益/帧率/OIS 调节：源码里零个 sysfs 节点，全部走 V4L2 ioctl
   - 高通 debugfs 高级节点：量产版 CONFIG_DEBUG_FS=n，真机上不存在
     （MIX 2S 已实证）
   - 联发科 tuning 调参：dwp 二进制表闭源，一个键都改不了
   - 高通取景画面叠加：官方文档级证据表明不存在等价机制，
     画面叠字是应用层的工作
   - 提升进光量：光圈与传感器是硬件固定的
   - vivo 专门适配：公开的相机内核与联发科参考实现一致，无额外节点

4. 已冻结的机型

   Redmi Note 11T Pro（xaga，联发科）：连续多份真机报告零异常，视作验证冻结。
   后续验证以高通机型为主。仅当改动联发科专属代码
   （mtk-liveview、联发科属性、scan sysfs 的联发科分支）时才需复测。


---

## Camera2 标签待补

（原文件 TODO-CAMERA2-TAGS.md，已并入本文件）

## 待办：从 AOSP 标签表扩充 Camera2 元数据读取

> 记录时间：v1.0.1 周期
> 状态：字段解析与三标签已落代码，11 列协议已收口为字段契约；下方 Camera2→morpho ISO 对照仍只保留调研，未写代码，3A 会话命令暂缓。见顶部收口状态与 `PRD-polish-round-20261223.md`。

### 为什么值得做

模块现在只解析 4 个 Camera2 标签：

```
android.lens.info.availableApertures
android.lens.info.availableFocalLengths
android.sensor.info.physicalSize
android.sensor.info.pixelArraySize
```

`camera_metadata_tags.h`（AOSP，`system/media/camera/include/system/`）
里有完整的 `android.*` 标签定义，其中几个能直接改善现有功能：

| 标签 | 用在哪 |
|---|---|
| `android.sensor.info.sensitivityRange` | **把 morpho camera id 映射从"推断"变成"比对"**（见下） |
| `android.sensor.rollingShutterSkew` | 卷帘快门时序，与"抓拍糊"相关，可写进 `xcamctl boot` 的诊断 |
| `android.control.aeAvailableModes` | 判断本机是否有 OFF/ON_AUTO_FLASH 等模式 |
| `android.lens.info.hyperfocalDistance` | 对焦诊断 |

### 最关键的一条：ISO 范围比对

**现状**：`xc_morpho_cam_summary` 从 morpho XML 里算出每颗摄像头的 ISO 档位范围，
然后靠"哪颗 ISO 范围最宽就是主摄"来**推断** morpho 的 camera id 对应哪颗真机摄像头。
这是有依据的推断，但仍是推断。

**改进**：Camera2 的 `android.sensor.info.sensitivityRange` 直接给出每颗摄像头的
ISO 范围。拿它和 morpho 里算出的范围**对一下**，就能确定映射，而不是推断。

好处：`night-multiframe` 现在写 `|主摄` 这种角色名，靠角色解析；有了直接映射，
可以写 `|morpho:0` 这类确定性引用，跨机型更稳。

### 风险与要求

- `xc_camera_list` 的 awk 解析器**改坏过两次**（一次是 `float[1]` 类型描述符被当成值，
  一次是旧版 `Available apertures` 同行写法漏匹配）。
- 现有两道回归门守着：`test/camera-parse.ps1`（解析器回归）、
  `test/camera-list-fallback.sh`（读取回退）。
- **动手前必须先补 fixture**：把新标签的真实 dumpsys 片段加进
  `test/fixtures/`，先让门禁能覆盖新字段，再改解析器。

### 参考

- AOSP `camera_metadata_tags.h` —— 全部 `android.*` 标签名与类型
- AOSP 会话参数文档 —— `org.codeaurora.qcamera3.sessionParameters.*`
- 模块内已有：`config/pipeline.list`、`project-docs/KEYS.md`
