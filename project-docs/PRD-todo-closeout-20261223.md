# PRD：TODO 收口（Camera2 诊断 / 3A 转储档 / 门禁与真机复测）

日期：2026-12-23　　状态：已获批准，直接执行

## 1. 问题

`TODO.md` 里还有几项「代码能推进、量化要等真机」的尾巴。若一直混在待办里，容易出现两种假完成：把文档里写过当成已经生效，或把有真机数据支撑的键和只听过名字的键一起下发。这次把能离线验证的部分做实，把必须插手机的部分写成一份可直接照做的复测单。

当前 `adb devices` 没有设备，因此本轮不产出新的 dada 真机量化数字，也不声称 3A 档已在真机落盘。

## 2. 成功标准

1. `xc_camera_list` 在原有 8 列之后追加 `rollingShutterSkew|aeAvailableModes|hyperfocalDistance`，旧排版缺列仍输出空字段；`xcamctl cams` 同步读取并显示 ISO、卷帘毫秒、AE 模式名、超焦距（Diopter 与米），不吞掉原有 sensor 推断。
2. 新增 `test/fixtures/dumpsys-camera2-tags.txt`：至少一段连续的真实 dumpsys 摄像头块（含 AE 模式与超焦距原值）。`camera-parse.ps1` 全跑，原有夹具期望同步为 11 列；旧 Android 排版回归不得坏。
3. 卷帘标签在目前抓到的真机 dumpsys 里没有、但在真实 HAL metadata 日志里有原文。单列来源说明，并用该原文制作最小回归夹具，不把合成排版冒充整份真机转储。
4. 新增独立诊断档 `profiles/qcom-3a-dump/`：继承 `soc-qcom-8elite`，只启用已有本机证据的三个 3A 数据开关并恢复对应缓冲；未在本机数据中出现过的候选键不默认下发。档案说明输出位置、成本、回退方法。
5. 更新 dada 量化复测单：机主按「基线 → 应用 → 再测 → 回退」能填出一张对照表；没有真机数字时 TODO/STATE 明确标「待真机」，不写成已完成量化。
6. 门禁全量重跑并如实记录通过数、耗时、失败项；复盘台账补记本轮。

## 3. 范围

做：Camera2 解析与展示、真实/最小夹具、测试、独立 3A 转储档、dada 复测单、TODO/STATE/CHANGELOG/PRD、全量门禁。

不做：不改默认档/默认参数/成像算法、不改 `xcamctl boot` 的完成判定、不发布不提交 git、不覆盖已有用户档、不把未实测的键写成已生效、不伪造 dada 实测数据、不增加 PC 端 3A 分析器。

## 4. 限制与取舍

- 旧 `read` 会因末尾多列让最后一列吃掉分隔符，因此 `xcamctl cams` 必须一起改。追加列而非插到中间，保留前八列位置。
- `hyperfocalDistance` 在 Camera2 是屈光度（实测 `0.04925877`），距离取倒数约 20.30 m；原始值精度保留四位，避免只显示 `0.05` 丢信息。
- `rollingShutterSkew` 是纳秒（真实 HAL 行 `32101911` → 32.10 ms），显示只做单位换算，不用它推断具体画质或失焦原因。
- 3A 档有写盘/I/O 成本，是深度诊断而非画质提升。`enableTuningMetadata`、`dumpDebugDataEveryProcessResult` 只在旧 TODO 出现过键名，现有本机转储里没有取值证据，默认只留注释候选；三个已确认开关及缓冲值来自 KEYS.md 的 dada/haotian 原厂表。
- 真机量化依赖机主设备和可用日志，离线只能完成工具与记录模板。

## 5. 开发计划

1. 固化真实 dumpsys 片段与卷帘原文夹具。
2. 改解析器、两处消费端、期望文件；跑 `camera-parse.ps1` 与 fallback 测试。
3. 新增 3A 诊断档与 README；跑 profile lint 和已有的档位门禁。
4. 写 dada 量化复测单，更新 TODO/STATE/CHANGELOG。
5. 全量门禁；修红；记录结果；追加复盘。
