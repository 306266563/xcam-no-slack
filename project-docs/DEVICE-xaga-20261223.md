# 真机拍照采集报告：Redmi Note 11T Pro（xaga，2026-12-23）

## 结论

- 系统相机 `com.android.camera` 5.1.001360.0 / 510013600 在一次连续操作中触发 **10 次拍照、10 次 JPEG 保存回调成功**。HAL 仅一条活动客户端链，Camera ID 0，PID 18391。
- 拍照链实际出现多帧融合、RawSuperlightPlugin、AppNRCore、硬件 JPEG 编码（`JpgEncv4l2`，`/dev/video0`）和并行成片处理。日志能证明这些环节被调用，**不能仅凭一次配置文件 `Opened` 断言每张照片都使用同一个算法**。
- 10 张端到端耗时均值 **1220.5 ms**、中位 **897.5 ms**、范围 **520–3556 ms**；shutterLag 均值 **442.2 ms**、中位 **355.5 ms**、范围 **134–1151 ms**。第 3、8 张最值得做后续优化 A/B：第 3 张 shutterLag 只有 134 ms，但开始成片到回调用了 1689 ms；第 8 张 shutterLag 1151 ms，开始成片到回调 2397 ms。先作为线索，不直接定为缺陷。
- 本次为**单机、单次场景、无对照组的观测**。没有拉取或审查照片像素，没有改系统相机设置，也没有测不同模式、温度或重复批次的方差。

## 数据边界与可复现入口

原始材料留在本机 `tmp/device-xaga-20261223/`，不进公开仓库：全量 `getprop.txt` 105714 B（2467 条，含传感器 fuseID 等标识）、`dumpsys-media.camera.baseline.txt` 404156 B、`dumpsys-package-camera.txt` 25028 B、热区基线、相机配置文件列表等。`live/` 保留 105 张 HAL 全量快照和 64,123 行 logcat（8,447,796 B）。

- HAL 快照：`adb exec-out su -c 'dumpsys media.camera'`，约每 0.75–1.2 s 一张；`dumpsys media.camera` 不支持 `-h`，每次是全量转储。
- 事件日志：`adb logcat -b main,system,events -v threadtime -T 1`。完整拍照事件的判据以日志为准，因为 snapshot 会漏掉短时 metadata。
- 整理工具：正式 `tools/analyze-camera-capture.py`，自动识别旧版 `live/logcat-raw.log` + `live/hal-*` 布局与 `miui-savepath` 方言。复现：`python tools/analyze-camera-capture.py tmp/device-xaga-20261223 --out tmp/device-xaga-20261223/analysis-v2 --properties test/fixtures/device-xaga.properties`；默认写到 `<capture>/analysis/`。本次输出 `photo-timeline.tsv`（10 条成片）、`hal-time-series.tsv`（47 条活动 HAL 记录）与 `summary.json`（动态相机、流、在途请求、metadata、指标与时间证据）；摘要中的属性只含白名单键，不回写模块或设备。

## 设备与属性基线

- 平台：Redmi / xaga / 22041216C，Android 14 / API 34，增量版本 `OS2.0.12.0.ULOCNXM`，fingerprint `Redmi/xaga/xaga:14/UP1A.231005.007/OS2.0.12.0.ULOCNXM:user/release-keys`，`ro.hardware=mt6895`，`ro.soc.model=MT6895Z/TCZA`，Magisk root。
- 测试夹具：`test/fixtures/device-xaga.properties`（51 个白名单键，2420 B），不含 fuseID、serial、MAC、sensor ID。原始全文只留本地；以后加测试直接读该夹具，不要把原始 `getprop` 复制进仓库或模块。
- 相机/管线关键值：`camera.disable_zsl_mode=1`，`ro.vendor.camera3.zsl.default=260`，`ro.vendor.camera.aishutter.support=1`，`ro.vendor.camera.directfdyuv.support=1`，`persist.vendor.camera.overrideEnableMFNR=1`，`persist.vendor.camera.af.depthfocus=1`，`persist.vendor.camera.enableFPSLog=FALSE`。
- Pipeline buffer：`persist.vendor.camera3.pipeline.bufnum.base.*=6`（含 fdyuv/imgo/lcso/rrzo/rsso）；`min.high_ram.*=7`（imgo/lcso/rrzo/rsso）；`min.low_ram.*=6`。这些是厂商配置值，**不是本模块写入或推荐的调参值**。
- 性能/热控：`persist.sys.miui.camera.boost.opt=true`、`persist.sys.3rdcamera.boost.enable=true`、`persist.miui.miperf.enable=true`、`ro.vendor.mtk_thermal_2_0=1`；camerahalserver、cameraserver、fpsgo、mi_thermald、thermald、vendor.miperf、vendor.thermal-hal-2-0.mtk 均在运行。

## HAL 状态与六路流

活动窗口：2026-12-23 20:00:19.140–20:00:59.105，47 张含活动客户端的快照。Camera ID 0，Client package `com.android.camera`，PID 18391，State 0，Open 状态 ACTIVE，Operation mode CUSTOM(36869)，无输入流。HAL 列 5 台 device，公开 API1 可见 3 台（0/1/2），本次只使用 device0；不能据此推断隐藏摄像头可用性。

关键状态迁移（来自 device0 事件）：

| 时间（本地） | 事件 |
|---|---|
| 18:57:45.803 | initialized |
| 20:00:19.247 / 19.308 | open+ / open-OK |
| 20:00:19.441 / 19.442 | constructDefaultRequestSettings type0x1 开始 / 完成 |
| 20:00:19.545 | CaptureSession ctor |
| 20:00:19.558 / 19.811 | configure(operationMode0x9005)+ / -OK |
| 20:00:20.082 | 第 1 个 capture request OK |
| 20:00:24.511 | 再次 constructDefaultRequestSettings type0x2 |

六路输出流及最终累计帧数：

| Stream | 尺寸 / 格式 / dataspace | Consumer / 用途 | 最终帧数 |
|---|---|---|---:|
| 0 | 1440×1080 / 0x11 / 0x0 | `SurfaceTexture-1-18391-1`，预览 | 812 |
| 1 | 4640×3472 / 0x23 / 0x8c20000 | `MiuiCamera-BQ-orignal`，全尺寸 YUV 成片处理 | 10 |
| 2 | 4640×3472 / 0x20 / 0x1 | `MiuiCamera-BQ-orignal`，RAW | 42 |
| 3 | 2560×1920 / 0x32315659 / 0x8c20000 | `MiuiCamera-BQ-orignal`，中间处理 | 42 |
| 4 | 1280×720 / 0x32315659 / 0x8c20000 | `MiuiCamera-BQ-orignal`，缩略图 | 10 |
| 5 | 1440×1080 / 0x23 / 0x8c20000 | `ImageReader-1440x1080f23m21-18391-5`，分析/预览相关 | 805 |

解释要点：

- stream1 与 stream4 的帧数同步变化，且最终都是 10；两者才直接对齐成片批次。stream2/3 的 42 是中间处理帧累计，**不能当成保存了 42 张 RAW 或成片**。
- 同步跃升在 20:00:33.231 →1、20:00:51.615 →2、20:00:56.446 →3、20:00:57.235 →10；说明快照能看到批次落账但看不到每次回调，不能拿采样次数当拍照张数。
- 预览 stream0 在首末样本间由 0→812 帧，按 39.965 s 粗算约 **20.32 fps**；包含启动充流、拍摄和空闲，不是性能基准。
- Request ID counter 从 0 到 84。各快照的在途请求数分布：0:2、2:1、4:1、5:18、6:16、7:4、8:5 张；buffers left 大多 1–2，偶见 3。它记录了成片压力窗口的队列深度，但没有对照基线，不能直接把 5–8 判为异常。
- HAL events 在本次窗口未见 error；启动 warning 只有 20:00:19.560 `FeatureMode not exist`。`App Stream Manager error [no events yet]`、`DeviceSessionPolicy::onEvaluateRequest` 缺少可选 vendor tag 的 debug、以及日志中的 `CAM_ENQUEUE missing vendor tags` 都记录为原始事实，不据此判故障；10 次保存全部成功。
- 20:00:39.402 单张快照的 `ProcessCaptureRequest latency histogram` 共 410 samples：≤40 ms 43.17%、≤80 ms 56.10%、≤120 ms 0.73%。仅代表该快照，未聚合为全程分布。

## 成片事件时间线

时间均为本地时钟。`耗时` 取日志 `jpegCallback finished) = Nms` 的首次值；`shutterLag` 同一张日志有重复测量行时取首次值。`首帧` 是 `CAM_PostProcessor onCaptureStarted`；`回调` 是 `CAM_MiCamera2 onPictureTakenFinished succeed`。

| # | 拍照下行 | 成片首帧 | JPEG 回调 | 耗时 ms | shutterLag ms | 文件（`/sdcard/DCIM/Camera/`） | 字节 |
|---:|---|---|---|---:|---:|---|---:|
| 1 | 20:00:24.373 | 20:00:24.865 | 20:00:25.258 | 923 | 515 | `IMG_20261223_200024.jpg` | 5251602 |
| 2 | 20:00:26.331 | 20:00:27.756 | 20:00:27.819 | 1524 | 746 | `IMG_20261223_200026.jpg` | 5813378 |
| 3 | 20:00:31.158 | 20:00:31.296 | 20:00:32.985 | 1838 | 134 | `IMG_20261223_200031.jpg` | 3751833 |
| 4 | 20:00:42.480 | 20:00:42.913 | 20:00:43.417 | 952 | 445 | `IMG_20261223_200042.jpg` | 3295466 |
| 5 | 20:00:43.618 | 20:00:44.016 | 20:00:44.484 | 872 | 398 | `IMG_20261223_200043.jpg` | 3746661 |
| 6 | 20:00:45.075 | 20:00:45.383 | 20:00:45.892 | 854 | 313 | `IMG_20261223_200045.jpg` | 5629025 |
| 7 | 20:00:46.793 | 20:00:47.040 | 20:00:47.302 | 520 | 241 | `IMG_20261223_200046.jpg` | 4667664 |
| 8 | 20:00:48.461 | 20:00:49.603 | 20:00:52.000 | 3556 | 1151 | `IMG_20261223_200048.jpg` | 3655769 |
| 9 | 20:00:53.389 | 20:00:53.663 | 20:00:53.922 | 544 | 277 | `IMG_20261223_200053.jpg` | 4667785 |
| 10 | 20:00:56.548 | 20:00:56.745 | 20:00:57.161 | 622 | 202 | `IMG_20261223_200056.jpg` | 3569309 |

- 10 次 `onCaptureStarted` 的 `fusionType` 均为 `FusionType(type: 0, algo: 0, mcnt: 0, scnt: 0)`。保存回调会对同一路径重复写日志，不能计成多张。
- 首帧→回调：393、63、1689、504、468、509、262、2397、259、416 ms。第 3、8 张的成片尾段显著长于同批其他张；第 2、7 张端到端差异主要发生在拍照下行→首帧之前（分别为 1425、247 ms），而首帧→回调很短。这提示至少存在**两段不同瓶颈**：一段在首帧之前，一段在并行成片/保存尾段，需分阶段 A/B，不能把所有慢拍都归因于曝光或快门。
- 本批唯一能直接抓到 STILL_CAPTURE metadata 的快照只有两张：20:00:24.604（request 6，ISO 863，曝光 60004000 ns）与 20:00:46.820（request 55，ISO 240，曝光 39998000 ns）。前者对应首张的曝光启动附近，不能代表全部 10 张。
- 采样 47 张的 metadata：41 张 PREVIEW、2 张 STILL_CAPTURE、4 张空。拍后 20:00:59.105 的收尾状态为 request 84，六路帧数 812/10/42/42/10/805，device0 仍为打开状态（拍摄会话尚未关闭），因此该快照不是 idle 基线。

## 成片管线证据与热状态

- `CAM_ShotParallelBurst` 出现于拍照入口；`CAM_PostProcessor` 创建 `ImageProcessor_S_4640x3472`；`JpgEncv4l2` 打开 `/dev/video0` 做硬件 JPEG 编码；`CAM_ParallelDataZipper` 样本 `CaptureData{algoType=15, streamNum=1, burstNum=6}`；`RawSuperlightPlugin::ProcessRequest` 样本 `inputNum=6`；`AppNRCore Version(1,1,1)`；`mtkcam-ZslProc` 有处理日志。
- `MiAlgoEngine` 首次打开 `/vendor/etc/camera/xiaomi/satsnapshot.json` 在 20:00:31.009，首次打开 `/vendor/etc/camera/xiaomi/superlowlightsnapshot.json` 在 20:00:42.504；有 `MI_Algo_JNI getGraphDescriptor is_snapshot=1`。这些说明运行中加载过两套 snapshot 图；不能只凭文件打开次数给每张成片指定算法。
- 冷启动有 `CAM_CameraUtil: NoSuchMethodException:miui.process.ProcessManager.adjBoost [class java.lang.String, int, long, int]`，是相机调用私有性能接口不匹配的记录；对拍摄成功与否的影响本次未隔离验证。
- 拍后热区：`soc_max=38790`、`cpu_little1=33394`、`cpu_bigbig1=35676`、`cpu_big1=29528`、`gpu1=29326`（millidegC，约 29–39°C）；`camera0..3` 全为 `-274000`，是未就绪/无效哨兵，**不得当作 -274°C 或真实热区读数参与模块热控判断**。本报告只记录拍后一次读数，不推断全程温度曲线。

## 对后续调优与测试的落点

1. **成片尾段优先做 A/B**：以第 3/8 张为样本，分别记录拍照下行→首帧、首帧→JPEG 回调两段；候选变量为并行成片 worker/队列深度、RawSuperlight 多帧合并等待、ZSL 重处理、JPEG 编码排队、连续快拍是否被前一张阻塞。没有单变量对照前不要改默认参数。
2. **把可量化指标放进回归**：10 张成功率、end-to-end 的 mean/median/P90/max、shutterLag、首帧→回调尾段、in-flight 分布、六路 stream 计数关系（s1==s4==回调数，s2/s3 仅中间帧）。本次原始表可作单机基线，不能当跨机型阈值。
3. **夹具用于单测/对照，不塞进运行时模块**：`test/fixtures/device-xaga.properties` 可供以后测试解析/展示/写入策略；模块运行时仍应读设备实际属性，避免把这一台机器的静态值固化进安装包。
4. **热控过滤哨兵**：若以后模块加入热区观测，必须先丢弃负值、非数、明显不合理的 sentinel，并只使用可信区域；不要把 camera0..3 的 -274000 纳入均值或阈值判定。
5. **原始数据脱敏边界**：全量 getprop、hal 全量中的 sensor/fuse 信息、logcat 中设备私有信息只留本地；报告、TSV 和 fixture 仅保留机制、计数、耗时和文件名。
