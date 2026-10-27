# PRD：小米 15（dada）日志开销档位补齐

状态：待批准
日期：2026-10-28
提出依据：`local/probe-1028/` 实测数据（dada 真机采集，287 键原厂配置 + 4100 条属性）

---

## 一、问题

`device-dada` 档位在 dada 上对日志开销零覆盖，头注释写的「提升空间最小、不做调参」依据已被推翻。

### 1.1 属性通道：键不存在

dada 的 PROPS 段（4100 余条）里，`_base-qcom` 与本档依赖的日志属性**一条都没有**：

| 键 | polaris（sdm845） | dada（sm8750） |
| --- | --- | --- |
| `persist.vendor.camera.logInfoMask` | `0x0`（存在） | 不存在 |
| `persist.vendor.camera.logVerboseMask` | `0x0`（存在） | 不存在 |
| `persist.vendor.camera.logPerfInfoMask` | `0x0`（存在） | 不存在 |

`prop-if-exists` 的语义是「本机没有这个键就跳过」，所以父档那批日志属性在 dada 上逐条跳过，实际动作近乎为零。

### 1.2 文件通道：原厂全开

dada 的日志开关全在 `/odm/etc/camera/camxoverridesettings.txt`，且原厂几乎全开：

| 键 | 原厂值 | 含义 |
| --- | --- | --- |
| `logInfoMask` | `0x6C5029A` | 按 6.3 位表解出 11 个模块 info 全开（Sensor/ISP/PProc/HAL/Stats/Core/Chi/LRME-CVP/NCS/AEC/AWB） |
| `logVerboseMask` | `0x2` | Sensor verbose 开 |
| `logConfigMask` | `0x2000002` | Sensor + AEC config 开 |
| `CamxLogCoreCfg` | `0x80` | Core 层日志开 |
| `chiLogInfoMask` | `0xF03FFF` | bit0–13 + bit20–23 全置 |
| `chiLogTraceMask` | `0x3FFF` | bit0–13 全置 |
| `traceGroupsEnable` | `0x10000000000104C2` | 大掩码 |
| `enableTxtLogging` / `enableCustomLogging` | `1` / `1` | 文本/自定义日志开 |
| `enableXiaomiBinLogging` | `1` | 小米二进制日志开 |
| `customLogNumber` / `offlineLogNumber` / `xiaomiBinLogNumber` | `10` / `15` / `10` | 日志文件轮转上限 |
| `enable3ADebugData` 及两个变体 | `TRUE` | 3A 调试数据落盘 |

对照 polaris / thyme 原厂 `logInfoMask=0x0`、`overrideLogLevels=0x1`（本来就关着）。**两代平台以两种不同方式让现有档位在日志项上无收益：老机型属性在但原厂已关，新机型属性压根不存在。**

### 1.3 档位现状

`device-dada/overrides.list` 30 行，生效行 0 条（全部为注释的验证区）。`soc-qcom-8elite` 生效行 0 条。对 dada 生效的只有 `_base-qcom` 的 `numPCRsBeforeStreamOn=1`（与原厂同值）与 `statsProcessingSkipFactor=1`（原厂无此键）。

---

## 二、成功标准

1. `device-dada/overrides.list` 新增 13 条生效的 `file|` 日志键，`xcamctl profile show device-dada` 能完整列出。
2. `test/run-tests.sh` 保持 61/61 通过；门禁第 10 项不因新增 .md 误报。
3. `tools/check-profile-dups.ps1` 无重复键告警。
4. 文档三处同步：`KEYS.md` 5.4 记档位决策、`STATE.md` 更新待办、`CHANGELOG.md` 记本次变更。
5. 若机主实测冷启动无改善，如实记录「日志不是瓶颈」并保留档位（无害），不夸大收益。

---

## 三、范围

### 做

- `device-dada/overrides.list` 补 13 条低风险日志文件键。
- 4 条中风险键（`chiLogInfoMask`、`chiLogTraceMask`、`traceGroupsEnable`、`enableXiaomiBinLogging`）写成注释，留说明让人手动开。
- 改掉档位头注释里「提升空间最小、不做调参」的错误判断，换成实测依据。
- `KEYS.md` 5.4 补一段：属性通道在 dada 上不存在，档位原有日志项全部跳过。
- **vendor 与 odm 两个目录都写**（与既有 24 条 `file|` 的做法一致）。

### 不做

- 不动 `_base-qcom`、`fast-camera`、`soc-qcom-8elite` —— 那是 polaris 验证过的路径。
- 不新增档位目录，不加新 profile。
- 不碰属性侧（dada 上没有对应键，写了也是跳过）。
- 不碰 4 条中风险键的默认生效行为。
- 不动 `debugDataSizeAEC/AF/AWB` 现有值（已在验证区，等真机数据再定）。
- 不改任何影响成像的参数（3A 收敛门槛、MFNR、EIS、tuning）。
- 不内置 GCam。

---

## 四、限制条件

1. **无真机**：dada 不在手边，验证只能靠机主跑 `xcamctl boot 3` 前后对比。
2. **无基准数据**：关日志能省多少毫秒没有实测，只能定性（启动期 IO 减少）。不在文档里写具体毫秒数。
3. **风险点**：`enableXiaomiBinLogging` 关掉会影响小米自己的问题诊断（这是把它列为中风险的原因）。
4. **对其它机型无害**：`xc_patch_override`（`system/bin/xcam_common.sh:2566` 起）对 key=value 文件是「键不存在就追加」，polaris/thyme 上多这几行只是多解析几行，不改行为。
5. **分区可写性**：`/odm` 分区能否写入未经验证。`overlay build` 失败要如实报错，不能静默跳过。

---

## 五、开发计划

1. **改档位**：`profiles/device-dada/overrides.list`，13 条生效 + 4 条注释 + 头注释重写，每条带原厂值与依据注释。
2. **自检**：`pwsh -File tools/check-profile-dups.ps1`（pwsh 不可用时改用 grep 对拍）。
3. **测试**：`test/run-tests.sh` 全跑。
4. **文档**：`KEYS.md` 5.4、`STATE.md`、`CHANGELOG.md` 三处。
5. **提交**：一个 commit，message 用陈述句，说明依据是 dada 实测 287 键。
6. **交付**：不重打包，等版本号定了一起打；给机主一份验证步骤（`xcamctl boot 3` 基线 → apply → 再测）。

## 六、待拍板

1. 要不要顺手把 `_base-qcom` 里那批在 dada 上永远跳过的属性键加一句注释说明？（纯文档，不改行为）
2. 版本号：这次算 v1.1.4 的补充还是发 v1.1.5？
