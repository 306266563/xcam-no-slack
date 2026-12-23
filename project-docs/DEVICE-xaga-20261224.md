# xaga 真机复核：v1.8.7 与 v1.8.8 候选（2026-12-24 凌晨）

## 结论

- **功能：通过。** 在 Redmi Note 11T Pro（xaga）真机上以 root 调用 v1.8.8 候选，`xcamctl cams`、`xcam-night keys` 均退出 0、stderr 为空。`cams` 新增的 5 行 Camera2 诊断是候选预期功能；去掉这 5 行后，旧版 37 行逐行一致。`xcam-night keys` 两版输出逐字节一致。
- **批量函数：真机显著更快。** 同一 v1.8.8 进程内对照，`cams` 的 11 字段读取均值 **2386.7 → 293.3 ms**（少 2093.3 ms，87.7%，8.14 倍）；夜景的 7 字段读取均值 **1616.7 → 293.3 ms**（少 1323.3 ms，81.9%，5.51 倍）。
- **整条命令端到端：未看到提速。** 当前高负载下，整包 v1.8.8 对 v1.8.7 的 `cams` 均值 **16846.7 → 18583.3 ms**（多 1736.7 ms，10.3%），`xcam-night keys` **16736.7 → 17173.3 ms**（多 436.7 ms，2.6%），每项各 3 轮且新包每对都更慢。样本小、机器负载高，不能把它当成严格的回归定论；但**不能用这次真机数据宣称 v1.8.8 整条命令提速**，也不能把批量函数的收益冒充整包收益。整包新增功能与原有固定开销的占比需要继续剖析。
- **范围仍有限。** 没有刷入模块、没有改系统设置或相机参数。没有 dada，也没有可验证卷帘真值的 polaris；`qcom-3a-dump` 实际落盘/恢复未测。本次只覆盖 xaga 上所列只读命令。

## 设备与操作边界

- 设备：Redmi Note 11T Pro，`ro.product.device=xaga`，型号 `22041216C`，Android 14 / SDK 34，`ro.board.platform=mt6895`。USB 序列号不写入报告。
- 权限：普通 adb shell 为 uid 2000，直接运行 `xcamctl cams` 拿不到 Camera2 参数（rc 1）；`su` 为 uid 0（Magisk），root 下 `dumpsys media.camera` 可读，最终所有被测命令 rc 0。这是权限对照，不是 v1.8.8 相对 v1.8.7 的差异。
- 被测件只来自本地封版包：v1.8.7 备份 `tmp/release-v1.8.7-backup/xcam_no_slack-v1.8.7.zip`，SHA256 `d26aaded3e927d12ccb848b94c23b174e452d5bb7cb937b2527715a5007820b1`；v1.8.8 候选 `dist/xcam_no_slack-v1.8.8.zip`，SHA256 `e1532d6b0dc783b764c30d6a4fe48048999b4e16d89190f7f99a7a732c54d063`。两包解压到手机 `/data/local/tmp/xcam-rc-c6Iagy/{v187,v188}`，只在临时目录运行；测完该目录已删除。未安装或替换手机里的模块。
- 设备状态：测量时 `uptime` 的 load average 约为 `11.94, 13.33, 15.81`，内存约 5.33 GB / 5.59 GB 已用，swap 约 2.21 GB 已用。负载与存储压力是端到端计时的重要背景，不能把不同时间点的绝对值当低噪声基准。

## 功能对照

命令形式（临时绝对路径，root 下执行）：

```sh
sh /data/local/tmp/xcam-rc-c6Iagy/v187/system/bin/xcamctl cams
sh /data/local/tmp/xcam-rc-c6Iagy/v188/system/bin/xcamctl cams
sh /data/local/tmp/xcam-rc-c6Iagy/v187/system/bin/xcam-night keys
sh /data/local/tmp/xcam-rc-c6Iagy/v188/system/bin/xcam-night keys
```

| 命令 | v1.8.7 | v1.8.8 候选 | 对照结果 |
|---|---:|---:|---|
| `xcamctl cams` | 37 行、2378 B、rc 0、stderr 0 B | 42 行、2994 B、rc 0、stderr 0 B | 新版每颗摄像头多一行 `└ Camera2: ...`；去掉这 5 行后，其余 37 行逐行相同 |
| `xcam-night keys` | 4362 B、rc 0、stderr 0 B | 4362 B、rc 0、stderr 0 B | 两文件逐字节相同，SHA256 均为 `42725631065859E34586F1585BEDF1449E66D0B8FE2E12F8EBE6C04A3BB0FDBA` |

v1.8.8 新显示的 5 行 Camera2 诊断（本机实际读数）：

| 逻辑 ID | ISO 范围 | 超焦距 D（约米） | AE 模式 |
|---:|---|---|---|
| 0 | 50–6400 | 0.1000（10.00 m） | OFF、ON、ON_AUTO_FLASH、ON_ALWAYS_FLASH |
| 1 | 50–800 | 0.1000（10.00 m） | OFF、ON、ON_EXTERNAL_FLASH |
| 2 | 50–775 | 22.7273（0.04 m） | OFF、ON、ON_AUTO_FLASH、ON_ALWAYS_FLASH |
| 3 | 50–2000 | 0.1000（10.00 m） | OFF、ON、ON_AUTO_FLASH、ON_ALWAYS_FLASH |
| 4 | 100–16000 | 0.3333（3.00 m） | OFF、ON、ON_AUTO_FLASH、ON_ALWAYS_FLASH |

`xcam-night keys` 在两版里都先跑完整夜景诊断、到脚本后段才因 `keys` 退出，所以它也包含实际采集与展示的计算，不是纯打印常量。两版输出一致说明该路径的展示与检测值未变；输出没有 `rollingShutterSkew` 实值，不能拿它填 polaris 的待测项。

## 核心批量读取：同代码真机对照

为避免拿整包功能差冒充批量优化，只加载 **v1.8.8** 的 `xcam_common.sh`，先取得同一次 `xc_camera_list_physical` 的 5 行，再在同一进程内对照：

- `old`：每颗逐字段调用 `xc_camera_field`；`cams` 每颗 11 次，夜景每颗 7 次。
- `new`：每颗一次 `xc_camera_fields`，再用 `IFS=$XC_CAMERA_US read` 接回对应变量。

两种实现均 rc 0。每项先 warm-up 一次后测 3 轮，奇偶轮交换 old/new 顺序。计时用 `/proc/uptime` 毫秒，端点读取有约 10 ms 级量化。

| 负载 | 逐字段各轮 ms | 均值 | 批量各轮 ms | 均值 | 节省 | 倍数 |
|---|---:|---:|---:|---:|---:|---:|
| `cams` 11 字段 × 5 行 | 2470、2290、2400 | 2386.7 ms | 290、290、300 | 293.3 ms | 2093.3 ms（87.7%） | 8.14× |
| 夜景 7 字段 × 5 行 | 1650、1610、1590 | 1616.7 ms | 300、300、280 | 293.3 ms | 1323.3 ms（81.9%） | 5.51× |

这组数据才是批量实现本身的真机收益；它不包含整条脚本启动、配置加载、诊断枚举、输出等固定成本。

## 整包命令端到端计时

`tmp/device-xaga-20261224-v188/bench.sh` 已在 root 下运行：每版每命令先各 warm-up 一次（不纳入均值），随后用 `/proc/uptime` 测 3 轮，均 rc 0。奇偶轮交换旧/新顺序；测时输出重定向到 `/dev/null`。warm-up 为 `cams` 10770 / 19140 ms、`nightkeys` 14020 / 16860 ms（旧/新），只说明首跑有缓存和状态影响，不混入统计。

| 命令 | v1.8.7 各轮 ms | 均值 | v1.8.8 各轮 ms | 均值 | 新−旧 | 相对变化 |
|---|---:|---:|---:|---:|---:|---:|
| `xcamctl cams` | 17600、15800、17140 | 16846.7 ms | 17940、18590、19220 | 18583.3 ms | +1736.7 ms | +10.3% |
| `xcam-night keys` | 16650、16490、17070 | 16736.7 ms | 17240、17230、17050 | 17173.3 ms | +436.7 ms | +2.6% |

如何解读：

1. 两版功能输出符合预期，且核心批量读取在真机上确实比逐字段快数秒；这不是主机模拟结果。
2. 整包新候选在本次 3 轮里反而更慢。`cams` 每对新版都比旧版慢（+340、+2790、+2080 ms），不能简单说只坏了某一轮；但设备当时负载高、每项仅 3 轮，还不构成统计上严格的发布阻断结论。
3. `xcam-night keys` 输出逐字节相同却仍是新版略慢，说明整包耗时里存在与批量读取收益相抵/盖过它的其它固定成本或运行噪声；不能把差值归因于输出内容，更不能声称批量改动使整条命令变慢。
4. 后续应按剖面拆开脚本启动、配置/属性加载、每颗摄像头的其它子进程与 v1.8.8 新增诊断成本，再在较低负载下做更多配对轮；在此之前保留“核心函数真机提速、整包端到端收益未证实”的双重结论。候选包未修改。

## 归档与清理

- 有效证据在 host 项目 `tmp/device-xaga-20261224-v188/`（`tmp/` 不入库）：`timing-raw.txt`、`micro-raw.txt`、`device-output/{cams,nightkeys}-{v187,v188}.{txt,err,rc}`、`bench.sh`、`micro.sh`、`capture.sh`、`remote-path.txt`。
- 两轮作废计时另存 `timing-invalid-date-wrap.txt`（`date +%s%N` 在 mksh 算术中大数溢出出现负数）与 `timing-invalid-unit.txt`（把已换算毫秒又除 1000000 得全 0）。只用于提醒，不能作性能证据。
- 手机临时目录 `/data/local/tmp/xcam-rc-c6Iagy` 已删除，复查不存在；设备仍连接。仓库候选提交、标签、zip 校验和均未改。
