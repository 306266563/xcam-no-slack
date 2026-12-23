# 真机拍照采集报告：Xiaomi MIX 2S Emerald Edition（polaris，2026-12-23）

## 结论

- 系统相机 `com.android.camera` 6.7.000710.0 / 670007100（PID 10205）在第二组连续操作中触发 **15 次拍照，15 张 JPEG 均在预期时间窗口保存**；总大小 **102,274,487 B**，单张 **2,959,040–10,569,724 B**。本报告只统计第二组 20:47:54–20:48:49 的 15 张，不混入设备目录里首组 12 张 20:42–20:43 的照片。
- 应用日志的 `mCameraId` 为 **0 共 11 张、2 共 4 张**。按拍照时间窗配对，HAL 活动集合为：第 1 张只有 `{0}`；第 2–9、14–15 张为 `{0,5}`；第 10–13 张为 `{2,5}`。id5 的 4032×3024 高分辨率输出在首张 JPEG 完成后才建立，并非每张都有。CameraService 还在两组输出之间切换。因而本机这次不是一个 Camera ID、一条客户端链的采集，不能把应用选择的 0/2 当成 HAL 唯一活动相机。
- 应用自报 click→JPEG 的均值为 **1233.67 ms**、中位 **1123 ms**、范围 **917–1718 ms**；按键日志下行→JPEG 回调完成的均值为 **1264.53 ms**、中位 **1219 ms**、范围 **936–1726 ms**。两种口径大部分只差几毫秒，但第 10、11 张分别少报 **302 ms、81 ms**，不能把它们当成更快。
- 第 10、11 张恰好是切到应用 ID 2 后的前两张；同样走 ID 2 的第 12、13 张却没有这项大缺口。这是值得复测的时序线索，**不是已证明的相机 2 性能问题或软件缺陷**。
- 本次为**单机、单次场景、无对照组的观测**。没有读取或审查成片像素、EXIF 全量或图像质量，没有更改相机设置，也没有测不同模式、温度、手势节奏或重复批次的方差。

## 数据边界与可复现入口

原始材料只留本机 `tmp/device-polaris-20261223/`，不进公开仓库或安装包：`getprop.txt` 69,573 B、`dumpsys-media.camera.baseline.txt` 458,388 B、`dumpsys-package-camera.txt` 90,527 B，以及热控和 SurfaceFlinger 基线。原始 `getprop` 含设备标识，不能复制到仓库。

`tmp/device-polaris-20261223/ondevice-run1/` 保存第二组采集：`hal/` 下有 280 张全量 HAL 快照；`status.txt` 为 `done snapshots=280 bytes=34225548`，其中字节数与 `logcat-raw.log` 的 34,225,548 B 一致，原始日志共 234,283 行。`logcat-err.log` 为空，不能据此推断日志无错误。

- HAL 快照：`adb exec-out su -c 'dumpsys media.camera'`，由设备端连续抓取并落盘。快照有采样间隔，不能当作逐帧视频或完整事件流。
- 事件日志：`adb logcat -b main,system,events -v threadtime`。完整按键、相机应用、CameraService、HAL 与成片回调以日志时间线为准。
- 整理工具：正式 `tools/analyze-camera-capture.py`，仅依赖 Python 标准库；自动识别平铺 `logcat-raw.log` + `hal/` 布局与 `miui-multicam` 方言，输出 `photo-timeline.tsv`、`hal-time-series.tsv`、`summary.json`。默认写到 `<capture>/analysis/`；本次回归保留旧临时结果，显式写到 `analysis-v2/`。工具不读取成片像素，不修改采集原件或生产逻辑。
- 复现：在仓库工作目录运行 `python tools/analyze-camera-capture.py tmp/device-polaris-20261223/ondevice-run1 --out tmp/device-polaris-20261223/ondevice-run1/analysis-v2 --properties test/fixtures/device-polaris.properties`；从原始日志和快照重建三份派生表，不依赖人工抄写表格。

## 设备与属性基线

- 平台：Xiaomi MIX 2S Emerald Edition（营销名与 `ro.product.model`），product/device/name 为 `polaris`；Android 17 / API 37，`ro.hardware=qcom`，`ro.board.platform=sdm845`，`ro.soc.model=SDM845`，`ro.product.first_api_level=26`。
- 系统：`ro.mi.os.version.name=OS4.0`，`ro.build.version.incremental=OS4.0.8.0.XPCCNXM`，fingerprint `Xiaomi/polaris/polaris:17/CP2A.260605.016/OS4.0.8.0.XPCCNXM:user/release-keys`，`ro.build.date=Wed Dec 2 15:13:04 CST 2026`，安全补丁 `2026-11-01`，`ro.build.type=user`。
- 相机包：当前启用 `com.android.camera`，versionName `6.7.000710.0`，versionCode `670007100`，UID/appId `10138`，minSdk 29、targetSdk 36；日志中拍照进程 PID 10205。预装但未启用的旧版本 `6.6.000460.0` 不作为本次观测对象。
- 模组属性：`persist.camera.module.info=back_camera=Sony_imx363_I;back_aux_camera=Samsung_s5k3m3_I;front_camera=OV_ov5675_I`。
- 相机与管线关键值：`camera.disable_zsl_mode=true`、`persist.vendor.camera.mivi.version=2`、`persist.vendor.camera.overrideEnableMFNR=1`、`persist.vendor.camera.af.depthfocus=1`、`persist.vendor.camera.disablePDAF=0`、`persist.vendor.camera.enableFPSLog=FALSE`、`persist.vendor.camera.autoImageDump=0`、各 `log*Mask=0x0`。这些是采集时原值，**不是本模块写入或推荐的调参值**。
- 另有 `ro.leica.camera=true`、`ro.camerax.extensions.enabled=true`、`hypercamera.disable_app_default_config=true`。这里只记录属性存在，不据此断言硬件 LUT、影调或成片效果。
- 脱敏夹具：`test/fixtures/device-polaris.properties`，80 个白名单键、3,304 B，保留平台、系统、相机与管线属性，不含 serial、fuse ID、MAC、sensor ID 或账号标识。以后单测读夹具，运行时仍读设备实际属性。

## 成片事件时间线与统计

以下时间均为设备日志本地时钟，保留日志毫秒精度。

- `press`：输入事件中的有效相机按键下行。按键日志共 29 条候选，其中 mode 140 为 14 条；第 4 张回退到 mode 10、`downTime=0` 的独立下行；另有 15 条 mode 10 是上一张的按键抬起回声，已排除。有效下行共 15 条，与 15 张成片一一对应。
- `start` / `finish`：应用成片日志中的 `capture start` 与 `JPEG done`。`自报 click→JPEG`、`shutterLag` 取应用同一张完整测量行的首次值。
- `按键下行→JPEG` 与 `start→finish` 是由原始日志时间戳相减的观测值。应用自报值单独列出，不用应用自报值替换原始时间差。

| # | 文件（`/sdcard/DCIM/Camera/`） | 应用 ID | HAL 活动 ID | 按键下行 | 成片 start | JPEG finish | 自报 click→JPEG ms | 按键下行→JPEG 日志 ms | 自报 shutterLag ms | 日志 start→finish ms | JPEG 字节 |
|---:|---|---:|---|---|---|---|---:|---:|---:|---:|---:|
| 1 | `IMG_20261223_204754.jpg` | 0 | 0 | 20:47:54.491 | 20:47:55.209 | 20:47:56.106 | 1608 | 1615 | 713 | 897 | 6130148 |
| 2 | `IMG_20261223_204756.jpg` | 0 | 0,5 | 20:47:56.504 | 20:47:56.793 | 20:47:57.972 | 1459 | 1468 | 281 | 1179 | 9028828 |
| 3 | `IMG_20261223_204758.jpg` | 0 | 0,5 | 20:47:58.043 | 20:47:58.755 | 20:47:59.769 | 1718 | 1726 | 705 | 1014 | 8452711 |
| 4 | `IMG_20261223_204759.jpg` | 0 | 0,5 | 20:47:59.783 | 20:48:00.508 | 20:48:01.434 | 1649 | 1651 | 724 | 926 | 8270445 |
| 5 | `IMG_20261223_204803.jpg` | 0 | 0,5 | 20:48:03.505 | 20:48:03.724 | 20:48:04.635 | 1123 | 1130 | 213 | 911 | 9250954 |
| 6 | `IMG_20261223_204806.jpg` | 0 | 0,5 | 20:48:06.102 | 20:48:06.368 | 20:48:07.398 | 1290 | 1296 | 261 | 1030 | 10221027 |
| 7 | `IMG_20261223_204809.jpg` | 0 | 0,5 | 20:48:09.616 | 20:48:10.110 | 20:48:11.061 | 1440 | 1445 | 491 | 951 | 10569724 |
| 8 | `IMG_20261223_204812.jpg` | 0 | 0,5 | 20:48:12.921 | 20:48:13.201 | 20:48:14.015 | 1087 | 1094 | 274 | 814 | 7305707 |
| 9 | `IMG_20261223_204816.jpg` | 0 | 0,5 | 20:48:16.214 | 20:48:16.424 | 20:48:17.250 | 1031 | 1036 | 206 | 826 | 7690901 |
| 10 | `IMG_20261223_204820.jpg` | 2 | 2,5 | 20:48:20.631 | 20:48:21.154 | 20:48:21.850 | 917 | 1219 | 222 | 696 | 4193014 |
| 11 | `IMG_20261223_204825.jpg` | 2 | 2,5 | 20:48:25.088 | 20:48:25.420 | 20:48:26.095 | 926 | 1007 | 253 | 675 | 3728014 |
| 12 | `IMG_20261223_204829.jpg` | 2 | 2,5 | 20:48:29.462 | 20:48:29.716 | 20:48:30.420 | 951 | 958 | 248 | 704 | 3280397 |
| 13 | `IMG_20261223_204833.jpg` | 2 | 2,5 | 20:48:32.994 | 20:48:33.246 | 20:48:33.930 | 932 | 936 | 249 | 684 | 4013867 |
| 14 | `IMG_20261223_204835.jpg` | 0 | 0,5 | 20:48:35.937 | 20:48:36.175 | 20:48:36.975 | 1035 | 1038 | 237 | 800 | 7179710 |
| 15 | `IMG_20261223_204848.jpg` | 0 | 0,5 | 20:48:48.070 | 20:48:48.753 | 20:48:49.419 | 1339 | 1349 | 675 | 666 | 2959040 |

第 4 张虽走回退按键行，仍能由完整 JPEG 日志与 HAL 快照独立确认；没有把按键抬起回声另计为一张。

| 指标（ms） | 均值 | 中位 | 最小 | 最大 | 样本标准差 |
|---|---:|---:|---:|---:|---:|
| 应用自报 click→JPEG | 1233.67 | 1123 | 917 | 1718 | 284.73 |
| 应用自报 shutterLag | 383.47 | 261 | 206 | 724 | 211.04 |
| 应用自报派生尾段（总时长−shutterLag） | 850.20 | 825 | 664 | 1178 | 153.85 |
| 原始日志 按键下行→JPEG finish | 1264.53 | 1219 | 936 | 1726 | 265.69 |
| 原始日志 成片 start→finish | 851.53 | 826 | 666 | 1179 | 153.73 |
| 原始日志 按键下行→成片 start | 413 | 289 | 210 | 725 | 205.85 |

### 自报时长的两处覆盖缺口

- 除第 10、11 张外，应用自报 click→JPEG 比原始按键下行→JPEG 少约 2–10 ms；这可用日志毫秒取整和测量定义差异解释，且自报快门段与原始按键下行→start 只差 1–8 ms。
- 第 10 张：原始按键下行 20:48:20.631、start 20:48:21.154，实际相隔 **523 ms**；应用自报 shutterLag 只有 **222 ms**，总时长 917 ms 比日志少 **302 ms**。
- 第 11 张：原始按键下行 20:48:25.088、start 25.420，相隔 **332 ms**；应用自报 shutterLag 只有 **253 ms**，总时长 926 ms 比日志少 **81 ms**。
- 也就是说，日志上这两张的内部计时覆盖没有包含真实按键下行之后的大约 301 / 79 ms。只能确认覆盖缺口；是应用取时点、内部事件排队还是其他原因，现有日志不能判定。第 12、13 张同样由应用 ID 2 完成，却没有同类大缺口，因此也不能把这两张的差异归因于相机 2 整体更慢。

## HAL 状态、流与元数据

280 张快照中，60 张有活动 camera 集合、220 张为空闲；活动集合分布为仅 `{0}` 3 张、`{0,5}` 39 张、`{2,5}` 18 张。`hal-time-series.tsv` 的逐相机行共 117 条。下列计数是快照端点或样本统计，不直接等同照片数，也不代表全时段连续测量。

照片与 HAL 的配对只取时间证据：成片 `start→finish` 窗口内唯一的活动集合记为 `window`；窗口内无快照、且前后最近快照的活动集合一致时记为 `bracketed`。本次 5 张为 `window`、10 张为 `bracketed`，没有 `nearest` 或 `ambiguous`。第 1 张窗口内的快照只有 id0，id5 的首个活动快照在 20:47:56.956，晚于该张 20:47:56.106 的 JPEG 完成；旧临时脚本把第 1 张 HAL 活动 ID 误写为 `0,5`，现已按时间窗纠正为 `0`，其余 14 张配对不变。逐张证据字段保留在 `photo-timeline.tsv` 与 `summary.json`。

### Camera ID 0

- 42 条活动记录，时间 20:47:53.076–20:47:59.707，首尾两段打开周期。Request ID 从 0→11，重开后从 2→6。
- Stream 0：`SurfaceTexture-0-10205-0`，1280×960，格式 `0x22`，dataspace `0`，usage `0x20020100`，maxBuffers 8；两段活动窗口帧计数 0→349、3→291。它是预览渲染目标。
- Stream 1：`ImageReader-1280x960f23m4-10205-27`，1280×960，格式 `0x23`，dataspace `0x8c20000`，usage `0x20003`，maxBuffers 8；首段帧计数 0→9，重开后 0→2。
- 在途请求分布：0 张 1 次、3 张 2 次、5 张 4 次、6 张 35 次；延迟直方图样本从 4 到 354。该分行给出快照时的队列状态，不能直接把在途数判为异常。
- 其中可读到 metadata 的记录以 PREVIEW 为主（40 条），只有 1 条 STILL：20:47:55.538，request 2，ISO 1003，曝光 `100000000 ns`，AE `SEARCHING`、AF `PASSIVE_FOCUSED`。AE 全部样本为 SEARCHING 15 / CONVERGED 26，AF 为 PASSIVE_FOCUSED 37 / INACTIVE 2 / PASSIVE_SCAN 2，AWB 为 CONVERGED 39 / INACTIVE 1 / SEARCHING 1。
- ISO 41 个样本范围 262–3200、中位 914；曝光时长出现 30 / 40 / 60 / 90 / 100 ms；光圈 1.8、焦距 4.216 mm；90° 方向只出现 1 条。这些是零散 metadata 采样，不代表每张成片的最终曝光。

### Camera ID 2

- 18 条活动记录，时间 20:48:20.195–20:48:34.671。Request ID 从 1→76，增量并不连续（18/8/8/4/3/3/13/17 等跳跃），是内部请求计数，不能当作 76 次请求或拍摄张数。
- Stream 0：同一预览消费者 `SurfaceTexture-0-10205-0`，1280×960，格式 `0x22`，dataspace `0`，usage `0x20020100`，帧计数 3→336。
- Stream 1：`ImageReader-1280x960f23m4-10205-31`，1280×960，格式 `0x23`，dataspace `0x8c20000`，usage `0x20003`，活动窗口里帧计数 0→3，最后 33.239 s 为 3。第 4 张在 20:48:33.930 完成 JPEG，之后流与 session 被拆除；34.671 的记录已无 stream 字段。计数没有在拆除前显示 +1，**不能据此断言最后一张没有输出**，成片文件与完成日志均已确认。
- 在途请求分布：0 张 1 次、5 张 1 次、6 张 16 次；延迟样本 8–341。18 条 metadata 的 `android.intent` 均为 PREVIEW；AE LOCKED 9 / CONVERGED 7 / SEARCHING 2，AF FOCUSED_LOCKED 9 / PASSIVE_FOCUSED 6 / INACTIVE 1 / PASSIVE_SCAN 1 / ACTIVE_SCAN 1，AWB CONVERGED 17 / INACTIVE 1。
- ISO 样本 453–1193、中位 1062；曝光 20 ms 1 条、30 ms 17 条；30 ms 对应帧时长 `33333333 ns`；光圈 2.4、焦距 5.2 mm。

### Camera ID 5

- 57 条活动记录，时间 20:47:56.956–20:47:59.707，Request ID 与累计帧计数均 1→15。Stream 0 为 `ImageReader-4032x3024f23m30-10205-28`，4032×3024，格式 `0x23`，dataspace `0x8c20000`，usage `0x33`，maxHALBuffers 2，帧计数 1→15。
- 在途请求分布 0 张 56 次、1 张 1 次；唯一在途样本出现在 20:48:21.512，request 10、frames 9、inflight 1。延迟样本范围 1–15。
- 该路没有可用的 intent/AE/AF/AWB metadata；ISO 57 个样本 249–3200、中位 731，共 12 个不同值；曝光 30 ms 37 条 / 100 ms 10 条 / 40 ms 7 条 / 80 ms 3 条；光圈 1.8 40 条 / 2.4 17 条，焦距 4.216 mm 40 条 / 5.2 mm 17 条，方向均 90°。
- id5 建立后，同一条高分辨率输出在应用选择 ID 0 时呈 1.8 / 4.216，在 ID 2 活动时呈 2.4 / 5.2；说明应用的两条主摄路径配对到了同一类 id5 高分辨率输出。CameraService 记录的应用侧切换也与此一致：20:47:53 CONNECT 0、20:47:56 CONNECT 5、20:48:19 DISCONNECT 0 + CONNECT 2、20:48:34 DISCONNECT 2、20:48:35 CONNECT 0（服务日志整秒，不能替代微秒级精度的应用日志）。
- 因此性能分析至少要分应用选路（0 / 2）、id5 高分辨率流是否已建立、以及保存回调三段；只看一个 Camera ID 的帧计数会漏掉实际活动路径。

## 相机服务与错误日志

- `CameraService`（PID 2525）观测到 18 次 `Start camera streaming`、17 次 `Stop camera streaming`。除首尾启停外，多张成片完成后的约 0.2–0.5 s 内出现一次短暂 Start→Stop 或 Stop→Start，切换 0/2 时另有 close/connect/flush。日志只证明流被反复启停，是否导致时延或错误需对照实验，不能直接定为故障。
- `CameraDevice-JV-0` / `-JV-2` 共 37 条 warning：JV-0 有 32 条，其中 16 条 `Device error received, code 3` 与 16 条 `got error frame` 成对；JV-2 有 5 条 `Device error received, code 3`。全日志含 21 条 code 3 和 16 条 got error frame。
- 这些错误集中在流停止、重配置或关相机附近。例如 20:47:57.941 frame 40，20:47:58.147 frames 39/41，20:47:59.928 frames 45–47，20:48:19.561–563 附近 frame 367 / request 10；ID 2 在 20:48:34.747 frame 356 / request 71，20:48:35.031 frames 357–360 / request 72–75。它们与流拆除时间相邻，但日志本身不给出 code 3 的直接原因；15 次保存全部完成，未出现 `FATAL EXCEPTION`，不能仅凭这些 warning 判成片失败或模块缺陷。
- 重复出现的应用侧错误还有 `MCAM_PortraitDepthMap: Illegal depthmap format` 30 条、`MCAM_ComponentUtil: INVALID BEAUTY! Please adapter!` 15 条；`MCAM_VendorTagHelper` 缺可选厂商标签 943 条、`ExifInterface` 的 `Invalid value for ExposureTime` 30 条。它们通常按张重复，与本次没有启用景深或美颜的成片是否有关未隔离；只记录事实，不把告警数量当作失败数。
- 原始日志中传感器服务等其它 tag 的噪声很大，但 `logcat-err.log` 为空不等于无告警；筛选本报告时按 PID 10205、CameraService/HAL 与上述关键字聚合，未把 vendor 噪声算进相机保存失败。

## 后续可做的对照与落点

1. **优先复测第 10、11 张的计时缺口**：在固定场景下重复“停留 ID 0 → 切到 ID 2 后连拍”，另做随机顺序和保持单一选路两组；同步采集 `adb logcat -b main,system,events -v threadtime` 与每张 `SubmitInfo` 行，逐事件对齐按键下行、应用内部取时点、成片 start 与 JPEG 完成。关注缺口是否只随“刚切换后的前两张”出现，而不是只随某一张 JPEG 或某段尾延迟出现。
2. **给时延回归统一口径**：同时保留应用自报与外部可观测的按键→JPEG、start→finish，允许日志取整，不拿自报数字单独宣布更快；分别统计 ID 0、ID 2 及切换边界，报告成功率、mean/median、最大/最小和样本数。本次 15 张只作单机线索，不能当跨机型阈值。
3. **验证流启停与 code 3**：若以后授权改拍照控制逻辑，可对照“当前每张后流重启、切换 flush”与“保持会话”两种方案，比较尾延迟、预览恢复、成片成功率和 code 3 计数；先只做观测，不改默认参数。日志相关性还不足以证明重启造成错误。
4. **HAL 采集与夹具分清边界**：用 `test/fixtures/device-polaris.properties` 做属性解析或机型展示单测；不要把 raw `getprop`、serial 或 fuse 信息带进仓库。HAL 计数和 app 日志仅作机制证据，不能替代对实际成片的解码与视觉验收。
5. **质量另行验收**：本次只证明文件落盘与事件完成。若要评色彩、对焦、噪点或徕卡属性是否真正影响成片，需另设固定光源、固定构图、白平衡锁定与多模式对照，并且不把 `ro.leica.camera=true` 当成效果已生效的证据。
