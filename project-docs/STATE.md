# 项目状态与交接

当前进度、已知问题、下次接手要看什么。原 PROJECT-STATE.md / NEXT-SESSION.md 并入本文件。

> 最近一次收尾：2026-10-26，v1.1.1 出包（统一机型显示、机型显示门禁、清 227 行
> xcamweb 死代码、docs 不入包、verify-zip 接进构建流程）。待办仍是真机才能做的
> P1 新机型键名验证。


---

## 项目状态

（原文件 PROJECT-STATE.md，已并入本文件）

## 项目状态与交接说明

> ★ **新会话请先看 [STATE.md](STATE.md)** —— 一页纸的起点与待办。
> 本文档是详细背景（实证、教训、完整清单）。

> 生成时间：2026-10-03
> 用途：**上下文压缩后的交接文档** —— 把这一长段开发里所有重要的东西
> 落到文件里，避免依赖对话记忆。新会话从这份文档接着干即可。

---

### 一、项目是什么

| 项 | 值 |
|---|---|
| 名称 | **相机不摆烂**（`xcam_no_slack`） |
| 路径 | `C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-camera` |
| 形态 | Magisk / KernelSU / APatch 模块（纯离线，无联网） |
| 路线 | **不榨取 ISP**，只做：改相机链路的**运行条件** + 诊断留证 |
| 测试机 | 小米 MIX 2S（`polaris` / sdm845），已实测多轮 |
| 作者 | SakuraTears |

**核心定位（反复确认过的边界）**：

> 模块在拍照管线**之外**。它只能改管线**读取的条件**（属性、配置数值），
> **不能成为管线的一环** —— 没有 API、没有 hook、没有插件点。
> 所以「把算法搬进模块」在架构上不存在，不是能力问题。

---

### 二、目录结构

```
xcam-camera/
├── module.prop            模块标识（id/name/version）
├── customize.sh           安装脚本
├── service.sh             开机服务
├── uninstall.sh           卸载还原
├── action.sh              管理器动作按钮
├── diagnose.sh            诊断采集
├── build.ps1              打包（含语法守门）
├── config/
│   ├── xcam.conf          运行配置（RISK_LEVEL 等）
│   ├── apk-keys.list      39 条实证键名（含来源/类别标注）
│   └── night-floors.list  夜景下限表（按机型/世代，无全局兜底）
├── profiles/              32 个档位 + 1 个模板（_base-qcom）
│   ├── safe-defaults/  safe-runtime/          ← 安全档（只写内存属性）
│   ├── perf-camera/  fast-camera/             ← 进取档 / 快门提速档
│   ├── perf-thermal/  perf-thread/            ← 调优档（按需手动开）
│   ├── mtk-liveview/                          ← 联发科取景叠加（诊断用）
│   ├── night-multiframe/                       ← 实验档（改 morpho XML）
│   ├── device-{polaris,alioth,dada,xaga}/      ← 按机型
│   ├── soc-qcom-*/ soc-mtk-*/                  ← 按世代
│   ├── platform-{qcom,mtk}/
│   └── _base-qcom/
├── system/bin/
│   ├── xcam_common.sh     公共库（101 个函数）
│   ├── xcam_apply.sh      档位应用引擎
│   ├── xcamctl            主控制台（26 个子命令）
│   ├── xcam-night         夜景/进光量检查
│   ├── xcam-{iso,libs,fw,scan,overlay}
│   └── xcamweb            日志收集与设备侧自检（WebUI 早已废弃；
│                          v1.1.1 删掉 identify/detect-hints/matrix/consent 四组命令）
├── system/etc/profile.d/xcam.sh   PATH 包装
├── rust/xcamd/            Rust 控制核心（可选，默认不用）
├── test/                  26 个自检脚本 + fixtures
├── tools/                 固件拆解工具（见下）
│                          不进包（v1.1.2 起）：全是 PC 端脚本，手机跑不了
└── docs/                  刷入输出预览 + reference 取证材料（5 个文件，无 .md）
                           不进包（v1.1.1 起），源码树保留给 test/morpho-fields.sh 用
```

---

### 三、验证体系（本地就能跑，不必刷机）

| 检查 | 命令 | 当前 |
|---|---|---|
| Rust 单元测试 | `pwsh rust/check.ps1` | 50/50 |
| **shell 语法（权威）** | `pwsh test/bash-check.ps1` | 16/16 |
| shell 静态 | `pwsh test/check-scripts.ps1` | 全部通过 |
| 档位 lint | `pwsh test/lint-profiles.ps1` | 192/192 |
| 包结构（开发期，查源目录） | `pwsh test/verify-zip.ps1` | 119/119 |

出包用的 22 道门禁由 `test/run-gates.ps1` 统一调度：

```sh
pwsh test/run-gates.ps1          # 完整模式，本机实测 640~870 秒（22 道，并发 4；串行 1033 秒）
pwsh test/run-gates.ps1 -Fast    # 快速模式，约 15 秒（改完代码先跑这个）
```

完整模式 22 道：语法守门 17 / bash 语法 16 / 功能验证 12 / 解析器回归 3 /
角色判定 13 / 平台判定 56 / 全命令审计 36 / 读取回退 8 / morpho 字段 9 /
scope 链路 28 / 文档不入包 1 / toybox 兼容 16 / 验证包结构 9 / 跨平台 15 /
通用性一致性 11 / 新增功能 47 / 输出正确性 36 / sensor 手工表 24 /
子命令冒烟 / 逻辑自检 61 / 机型显示 52 / 全盘排查 12 类。

快速模式 6 道：语法守门 / 功能验证 / 解析器回归 / 角色判定 / 逻辑自检 / 全盘排查。

`build.ps1` 出包时一律走完整模式，不接受 `-Fast`。

#### ★ 关键能力：本地有真 bash

```
D:\Git\bin\bash.exe   (GNU bash 5.3)
```

**这让 `sh -n` 可以在本地跑，判据与设备一致。**
此前靠手写解析器查语法，**至少三次误报**（把正确代码报成括号不平衡）。
**以后一律用 bash -n，不要手写解析器。**

#### 设备模拟器（不必刷机就能跑真命令）

```sh
sh tools/sim-device.sh xaga suite          # 连跑 resolve/status/cams/night/action/check
sh tools/sim-device.sh polaris 'xcamctl cams'
```

fixture 在 `test/fixtures/device/{xaga,polaris,dada}/`，是这三台真机抓回来的
dumpsys 与属性。环境自带假的 `getprop` / `resetprop` / `setprop` / `dumpsys`，
`resetprop` 写入的值 `getprop` 能读回，所以 `prop|` 类指令能真实走通。

**fixture 里的值必须是真机抓的，不能凭记忆填。** 曾经 polaris 的安卓版本
手填成 14（实际是 17），排查了半天才发现是假数据造的假象。

---

### 四、固件拆解工具（`tools/`）

| 工具 | 用途 |
|---|---|
| `lpunpack.py` | 拆 `super.img`（sparse + LP 元数据），列出/提取逻辑分区 |
| `erofs.py` | 读 EROFS 镜像（7-Zip 不支持），list/cat/find |
| `bootinfo.py` | 解析 Android boot 镜像（info/list/grep/extract） |
| `apk-info.py` | 提取 APK 信息（list/strings/props/assets） |

#### 踩过的坑（都已修，写在代码注释里）

1. **LP 元数据头位置**：标准公式给 73728，实测在 **12288** → 用扫描定位
2. **`target_data` 单位是 512 字节扇区**，不是字节（3 个分区独立验证）
3. **EROFS dirent 的 `nameoff` 是目录数据里的绝对偏移**，多加基准会越界
4. **EROFS FLAT_INLINE = 开头内联 + 其余在数据块**，不是"全内联"
5. **EROFS 压缩 inode 的 `i_u` 存的是 `z_advise` 位域**，不是块地址；索引前有 8 字节 map header
6. **kernel 解压不能用 `gzip.decompress`** —— 尾部有页对齐填充，会抛异常且**已解出的内容全丢**，要分块喂 `decompressobj` 到 `eof`

---

### 五、从固件挖出的关键实证

#### MIX 2S（polaris / sdm845）

- `camxoverridesettings.txt` **Android 10 与 17 两版逐字节相同**（厂商 5 年未动）
- 里面 **`logPerfInfoMask=0` 等日志键本来就是 0** → **「技术①降低 HAL 开销」在此机型收益 = 0**
- **相机 HAL 在 `lib/` 不在 `lib64/`**；provider 服务名从 `@2.4-service` 变成 `-V1-service`，且**无 `_64` 后缀**
- tuning 表按 sensor 分开：`com.qti.tuned.semco_imx363.bin`（主摄）/ `semco_s5k3m3.bin`（长焦）/ `primax_ov5675.bin`（前摄）
- `CAMERA_ICP.elf`：**32 位 ARM，未 strip，带完整 DWARF**，含 390 个源文件路径与 298 个 `BPS_*` 标识符
  - 全部以 `_LUT_PROGRAM` 结尾 → **ISP 算法 = 硬件 LUT，由固件编程，值来自 tuning bin**

#### ★ 最重要的实证：morpho 多帧帧数

```
/vendor/lib/camera/components/etc/morpho_lowlight4.0.xml  (+ _adrc_high, _adrc_high_1)
  <device name="polaris"><camera id="0"><iso value="N">
      <mergenumber>1</mergenumber>     ← 主摄全部 12 个 ISO 档都是 1
      <y_nr_level>1</y_nr_level>       ← 全部都是 1
  前摄：mergenumber 1，y_nr_level 1（**同样全是 1 帧**）
```

**主摄与前摄都是单帧硬扛 —— 实测确认。** 这也解释了"夜景噪点多"。

#### Redmi Note 11T Pro（xaga / mt6895）

- 真实 sensor（从 `*_tuning.so` 库名反推）：**主摄 S5KHM2**、超广角 S5K4H7、前摄 OV16A1、景深 OV02B10、微距 GC02M1
- **原注册表写的 S5KHM6 是错的，已修正为 S5KHM2**
- MTK 的 tuning 是**编译进 `.so`**（不是独立参数表）→ 印证"MTK 画质参数改不了"

#### boot.img

- **有**：相机内核驱动（`techpack/camera-sdm845/...`，含 `cam_isp_context.c`）、V4L2 框架
- **没有**：`mfnr` / `chromatix` / `imx363` —— 算法不在 kernel
- ramdisk 极简（只有 `init` + `fstab.qcom`）

---

### 六、三个底层文件能不能改（`ANALYSIS.md`）

| 文件 | 能改吗 | 提升画质吗 | 风险 | 决定性问题 |
|---|---|---|---|---|
| `CAMERA_ICP.elf` | ✅ | ❌ **不能** | 极高 | 它是"怎么用表"，不是表的值 |
| `com.qti.chi.override.so` | ✅ | ⚠️ 有限 | 高 | 需匹配版本头文件**重编译**；属调度层 |
| `com.qti.tuned.*.bin` | ✅ | ✅ **能** | 中高 | **无 schema** + 引用 OTP 标定 |

**所以模块选了 `morpho_lowlight4.0.xml`** —— 因为它是**唯一带字段名、可验证、可回滚**的画质配置。

---

### 七、本会话修掉的真 bug（都有教训价值）

| # | bug | 症状 | 根因 | 教训 |
|---|---|---|---|---|
| 1 | **`night_prop_patterns` 少一个 `}`** | `night_morpho_find` 等函数 "command not found" → 静默返回空 → "找不到 morpho 配置" | 函数定义被吞进上层函数，只在 `$( )` 子 shell 里定义 → 丢失 | **`sh -n` 查不出**（语法合法）；排查了好几轮 |
| 2 | **HAL 路径只查 `lib64`** | 永远找不到相机 HAL | 实测 HAL 在 `lib/` | 用通配符，别写死 |
| 3 | **provider 名写死 `@2.4-service_64`** | 永远匹配不到 | 命名跨版本变，且**无 `_64` 后缀** | 同上 |
| 4 | **`MODDIR` 推导少一级** | 用户直接敲 `xcamctl` 时全部函数未定义 | `${0%/*}/..` 只到 `system/` | **别写死自己的模块 ID**，验证 `module.prop` + 逐级向上 |
| 5 | **反引号在双引号里被当命令替换** | 帮助文本显示不全 + 报 `xcamctl: not found` | `echo "...\`cmd\`..."` 会**执行** cmd | 显示命令用**单引号** |
| 6 | **注册表 sensor 数据错** | 模块报 S5KHM6 | 两份注册表都错 | 固件实测才权威 |
| 7 | **`xc_patch_xml_floor` 只覆盖主文件** | 开 HDR 时档位不生效 | 漏了 `_adrc_high` 两份 | 同族配置文件要全覆盖 |
| 8 | **`xc_dt_model` 尾部被拼接坏** | 引用不存在的 `_tag` | 我插入代码时接错位置 | 拼接后要**功能验证**，不能只看语法 |
| 9 | **`RISK_LEVEL` 门控被我在重写时弄丢** | 手动模式绕过"默认不改文件" | 替换分支时删掉了门控 | 必须加**回归检查** |
| 10 | **检查器盲点** | 诊断输出被 `sed` 截取，把关键证据滤掉 | 我为了"报告简洁"加了过滤 | **诊断输出不要截取** |

#### 反复出现的元教训

1. **手写 shell 解析器不可靠** → 用 `bash -n`
2. **`sh -n` 通过 ≠ 函数被正确定义** → 要做**功能验证**（source 后 `declare -F`）
3. **诊断要保留原始数据**，别只给解析结果（字段名跨版本会变）
4. **别把"实测结论"写成"代码假设"**（如写死文件名 `morpho_lowlight4.0.xml`）
5. **"模块不猜" ≠ "用户不能选"** —— 自动模式要证据，手动模式让用户决定

---

### 八、当前命令清单

```sh
# 状态与开关
xcamctl status | enable | disable | set KEY VALUE

# 档位
xcamctl profiles | resolve | sig | auto | apply [档位] | rollback
xcamctl fuse reset

# 诊断（只读）
xcamctl check              判定"泛白/噪点"成因
xcamctl night              ★ 夜景/进光量 + 逐颗摄像头 + morpho 帧数
xcamctl cams               ★ 全摄像头参数（光圈/焦距/sensor 尺寸）
xcamctl apk-keys           ★ 39 条实证键名检查
xcamctl night-tune          ★ 多帧/降噪调整（自动 + 手动）
xcamctl scan sysfs          ★ 相机内核节点实况（V4L2 / 闪光灯 / 高通 debugfs，只读）
xcamctl scan [files|keys|props|report]
xcamctl gcam | diag | dump | overlay build|list|clear
xcam-iso start|shoot|finish
```

#### `night-tune` 三种取值来源

```
① config/night-floors.list 有本机条目（人工决定）→ 用表
② 否则从**设备自身配置推导**（本机某摄像头已跑 ≥2 帧 = 设备自证能力）
③ 都没有 → **不动**，并说明原因

手动指定（任何机型可用，仍受 RISK_LEVEL 门控）：
    xcamctl night-tune apply 2 3      # mergenumber=2 y_nr_level=3
    xcamctl night-tune apply 2 -      # 只改帧数
```

**取值上限**：`mergenumber ≤ 4`（帧数是设备级能力，可跨摄像头推）；
`y_nr_level ≤ 5`（降噪是 sensor 特性，前摄 sensor 小所以降噪高，套到主摄会过度涂抹）。

---

### 九、待办

#### 高优先级
1. **P1 新机型键名未验证**（PRD-v1.1 阶段一唯一剩下的增量方向）
   要在小米 15（`dada`）真机上跑一次，看 `camxoverridesettings.txt`
   有没有 polaris 上没有的键。模拟器造不出来，只能真机。
   没有这一步，键名表就只能停在「已验证 polaris + 推断其余」。

#### 已完成（本轮收尾）
2. ~~刷 `dist/诊断包/统一验证.zip` 验证~~ —— 改走设备模拟器路线
   （`tools/sim-device.sh`），用户 2026-10 明确不做真机实测。
3. ~~清理 `check-nesting.py` 误报~~ —— 已从 `build.ps1` 撤下。

#### 中优先级
4. **各机型 sensor 知识库太薄** —— `xc_sensor_desc` 只收录约 19 个型号
   （已有手工入口 `xcamctl sensor set <id> <型号>` 兜底）
5. **`night-floors.list` 只有 polaris 是【实测】**，其余是【推断】
   → 想扩大实测覆盖，需要**拿其他机型固件包读 morpho 配置**
   （已有：MIX 2S、Note 11T Pro；缺：K40/alioth、小米15/dada）

#### 低优先级
6. Rust 核心（`rust/xcamd/`）默认不用（`USE_RUST_CORE=false`）——
   老机型可能跑不了，可用性优先。
   判定：**保留**，不删除、不改默认值（用户 2026-10-24 决定）。
   核心理由：它只用在一个地方 —— `system/bin/xcamweb` 的 `resolve`
   与 `status` 两条读命令（`xcamweb:113` 的 `cmd_status`、`:207` 调 `resolve`），
   Rust 跑不了就当场退回
   `xc_best_profile` / shell 路径，模块功能与画质不受任何影响。
   留着不影响任何人，删了要把 `xcamweb`、`config/xcam.conf`、
   `customize.sh`、`test/verify-zip.ps1`、`rust/` 整个目录、
   `registry.rs:398-405` 那条 shell/Rust 注册表同步测试一起拆 ——
   风险远大于省下的 375 KB。
   决策记录落在 `project-docs/CHANGELOG.md` 的 v1.0.5 条目。
7. 开源发布：**已暂停**（用户要求先确认能用）

---

### 十、交付物

```
dist/
├── 相机不摆烂-v1.1.3.zip               正式包（453.3 KB / 115 个文件）
└── 诊断包/统一验证.zip                  本地门禁内部产物（不对外分发）
```

**出包顺序**：`pwsh -File build.ps1` → 跑 22 道门禁 → 打包 → **自动跑 verify-zip
包结构自检（118 项）** → 不过就停。

**验证包**：只给门禁自己用。「验证包结构」那道门在包不存在或比源码旧时会自己
调 `tools/build-verify.ps1` 重建，不需要人工先跑。不再刷机验证、不再回传报告。

---

### 十一、用户偏好（重要）

- **要诚实**：效果不保证就说不保证；做不到就说做不到
- **不要只优化测试机**：MIX 2S 只用来**借鉴**，不能当其他机型的默认
- **不做侵权的事**：不内置 GCam、不提取徕卡/小米专有资源
- **优先"能用"**：Rust 跑不了就用 shell
- **兼容第一**：不能因为改配置导致相机打不开
- **要更新日志**
- **反复要求实测验证**，不接受推测当结论
---

## 附：2026-10-03 会话补充（含未完成项）

### 本会话又修/加了什么

| # | 项目 | 状态 |
|---|---|---|
| 1 | **`night_prop_patterns` 少一个 `}`** → 三个函数被吞进它里面，只在子 shell 定义 → "找不到 morpho 配置" | ✅ 已修（这是困扰多轮的根因） |
| 2 | **变量名冲突**：`xc_backup_file` 与 `xc_write_atomic` 都用 `_src`/`_dst`，shell 变量全局 → **所有 file\| / xml-floor\| 补丁静默失效、从未生效过** | ✅ 已修（`xc_backup_file` 改用 `_bk_*` 前缀） |
| 3 | **逐位置摄像头识别**（主摄/超广角/长焦/前置，没有就写"无"） | ✅ 已验证正确 |
| 4 | **`config/sensors.list`** 数据文件（35 条，数据与代码分离） | ✅ |
| 5 | **`test/check-functions.py`** 功能验证门（已接进 `build.ps1` 强制） | ✅ 12 项，负向测试通过 |
| 6 | **`test/bash-check.ps1`** 权威语法检查（真 bash 跑 sh -n） | ✅ 已恢复接入 |
| 7 | **按摄像头定向修改**（`xc_patch_xml_floor` 第 5 参 = camera id） | ✅ 函数级已验证：`scope=0` 只改 cam0、`scope=1` 只改 cam1 |
| 8 | **前摄帧数错误**：文档写"2~4 帧"，实测**全部摄像头都是 1 帧** | ✅ 已修正全部文档 |

### ★ 未完成项（下次继续）

#### 高优先级
1. **`night-tune` 的 scope 参数端到端未验证**
   底层函数已验证可用，但经 `xcamctl night-tune apply 2 3 主摄` 这条链路
   在测试环境里没跑通（测试脚本自身的问题，未隔离完）。
   **需要在真机上确认**：`xcamctl night-tune apply 2 3 主摄` 只改主摄。

2. **档位文档重做**（用户要求）
   - `profiles/*/overrides.list`：每个项目要说明**对应什么功能**
   - 要说明**各档位之间的区别**
   - `config/xcam.conf` 要检查有没有**错别字**

#### 中优先级
3. **删除冗余/过期/重复代码**（用户要求）
   ⚠️ **必须在功能验证通过之后做**，而且要小步走 + 每步跑三道门。
   本会话的教训：删代码本身就会引入 bug（`xc_dt_model` 被我拼接坏、
   `RISK_LEVEL` 门控被删、`xc_sensor_desc` 被删两次、`bash-check` 调用被连带删掉）。

4. `test/check-nesting.py` 有误报（`${var}` 处理不好），已从 build 撤下 —— 修好或删掉

5. `night-floors.list` 只有 polaris 是【实测】，其余是【推断】
   → 要扩大实测覆盖，需要其他机型固件（缺 alioth / dada）

### ★★ 本会话最重要的三条教训

1. **变量名冲突是隐形地雷**：POSIX sh 没有 `local`，两个函数用同名变量
   会导致**调用方变量被被调方覆盖**，而且**返回成功**。
   这类 bug 让功能"看起来正常"但实际什么都没做。

2. **诊断输出不要截取**：我曾用 `sed` 只截取报告的一小段，
   结果把唯一的证据（头部空白 = 函数未定义）滤掉了，白查了好几轮。

3. **负向测试是必须的**：功能验证门第一版**抓不到** RISK_LEVEL 门控被删
   （因为注释里也含这个词）。不做负向测试就会以为门是好的。

### 交付（截至本会话末）

```
dist/
├── 相机不摆烂-v1.0.0-<时间戳>.zip     约 501 KB
└── 诊断包/统一验证.zip                 约 283 KB
```

**打包顺序**：语法守门(17) → bash(16) → 功能验证门(12) → 打包
**任一门不过就中止，不出坏包。**
---

## 附二：2026-10-03 会话末状态（重要 —— 下次从这里接）

### 按摄像头定向修改：已实现，四个角色都支持

`xcamctl night-tune apply <帧数> <降噪> [范围]`

```
范围取值：
  省略 / all / 全部   全部摄像头
  主摄 / main         只改主摄
  超广角 / wide       只改超广角
  长焦 / tele         只改长焦
  前置 / front        只改前置
  0 / 1 / 2 …         直接按 camera id
```

**函数级已验证**（`xc_patch_xml_floor` 第 5 参 = camera id）：
```
scope=全部 -> cam0=3 cam1=3
scope=0    -> cam0=3 cam1=1    ★ 只改主摄
scope=1    -> cam0=1 cam1=3    ★ 只改另一颗
```

### ★ 未完成（下次第一件事）

1. **camera id 校验没加上**
   风险：**morpho 的 camera id 与 dumpsys 的 camera id 可能不是同一套编号**
   （实测 MIX 2S：morpho 只有 0/1，dumpsys 报 4 后摄 + 1 前摄）。
   若角色解析出的 id 不在 morpho 里，补丁会打到一个不存在的段上 —— **静默无效**。
   需要的代码：调 `xc_morpho_cam_ids` 校验，不存在就报错并展示
   `xc_morpho_cam_summary`（已写好，在 common.sh 里可直接用）。

2. **`night-tune` scope 未在真机端到端验证**（函数级已过，链路未过）

3. **档位文档重做**（用户要求）：`profiles/*/overrides.list` 要说明每个项目
   对应什么功能、各档位区别；`config/xcam.conf` 检查错别字

4. **删除冗余代码**（用户要求）—— ⚠️ 见下方警告

5. `test/check-nesting.py` 有误报，修好或删掉

### ⚠️ 关于"删除冗余代码"的强烈建议

**本会话我因为文本替换弄坏文件的次数：7 次**

| 弄坏了什么 | 怎么坏的 |
|---|---|
| `night_prop_patterns` 少一个 `}`（根源 bug） | 早前编辑 |
| `xc_dt_model` 尾部拼接错位 | 插入代码接错位置 |
| **`RISK_LEVEL` 门控被删** | 重写分支 |
| `xc_sensor_desc` 被删 **2 次** | 替换范围把它包进去 |
| **`bash-check.ps1` 调用被连带删** | 撤下另一段时 |
| **`build.ps1` 坏 3 次** | 行号插入算错 |
| **`printf` 引号被拆坏 → xcamctl 语法错** | `.Replace()` 边界错 |
| **`xc_cmd_night_tune` 丢失闭合 `}`** | 连续替换 |

**结论**：`xcamctl` 最后是从「上一次通过全部门禁的 zip」里**恢复**的
（`7z e dist/相机不摆烂-*.zip system/bin/xcamctl`）—— 这是个有效的救命手段，
**以后改坏了大文件，直接从最近的好包里恢复，别硬修。**

**删代码必须在状态好、上下文充裕时做，小步 + 每步跑三道门。**
现在有 4 个未验证项，**叠加结构清理 = 风险不可控**。

### 交付（会话末）

```
dist/相机不摆烂-v1.0.0-20261003-1645.zip    503 KB
SHA256: e03a9a2d9ed7b46cea017bc2810ad78431c2c434687997f27927a77c4f041c6c
```

三道门：语法 17 / bash 16 / 功能 12 —— 全绿
---

## 附三：光圈字段的精确修法（已定位，待实施）

### 根因（已从设备实测数据确认）

MIX 2S 的 `dumpsys media.camera` **真实结构**：

```
156:    Facing: Back                                    ← 摄像头分界（已能解析）
221:      android.lens.info.availableApertures (90000): float[1]   ← 光圈
222:      [1.8]                                          ← **值在下一行**
225:      android.lens.info.availableFocalLengths (90002): float[1]
237:      android.lens.facing (80005): byte[1]
2030:   Facing: Front                                   ← 下一个摄像头
```

**两个关键点**：

1. **根本没有 `Camera N information:` 标题**
   → 原解析器认标题，所以解析结果全空（不报错，就是没值）。
   → **已修**：改用 `Facing:` 作分界，与标题格式无关。

2. **字段名是 `android.lens.info.availableApertures`，且值在下一行**
   → 原解析器找 `Available apertures:`，**从来没匹配过**。
   → **待修**：见下方代码。

### 待实施的修改（在 `xc_camera_list` 的 awk 里）

```awk
# 字段名行：记住下一个 [...] 行属于哪个字段
/android\.lens\.info\.availableApertures/    { pend = "ap";  next }
/android\.lens\.info\.availableFocalLengths/ { pend = "fl";  next }
/android\.sensor\.info\.sensitivityRange/    { pend = "iso"; next }
/android\.sensor\.info\.physicalSize/        { pend = "psz"; next }
/android\.sensor\.info\.pixelArraySize/      { pend = "px";  next }

# 值行：只在刚出现过字段名时才取值（否则会误吃别的方括号行）
pend != "" && /^[ \t]*\[/ {
    v = $0
    sub(/^[ \t]*\[/, "", v); sub(/\].*$/, "", v)
    if      (pend == "ap")  ap  = v
    else if (pend == "fl")  fl  = v
    else if (pend == "iso") iso = v
    else if (pend == "psz") psz = v
    else if (pend == "px")  px  = v
    pend = ""
    next
}

# 摄像头块结束时清挂起状态，避免跨块错配
/^[ \t]*Facing[ \t]*:/ { pend = "" }
```

**同时保留老写法**（`Available apertures:` 等）以兼容其它 Android 版本。

### ⚠️ 实施时的注意

**这次修改导致过严重损坏**：用 PowerShell 按"找首行/找末行"的方式定位替换范围时，
`$s` 算成了 0，**一次删掉了 1092 行**（1977 → 885）。
恢复方式：`7z e dist/相机不摆烂-*.zip system/bin/xcam_common.sh`

**教训**：
- **不要用"搜索首行 + 搜索末行"来决定替换范围** —— 搜不到时索引会退化成 0 或 -1，
  而代码会照常执行。**必须先断言边界内容符合预期，不符就退出**（这次断言写得不严）。
- 改大文件优先用 `edit` 工具（字面匹配），不用行号。

### 影响评估

**光圈只是展示项**，不影响任何功能：
- 逐颗摄像头识别 ✅
- morpho 读取 ✅
- 按摄像头定向修改 ✅
- 档位应用 ✅

**所以这一项可以慢慢修，不急。**


---

## 下次开工先看

（原文件 NEXT-SESSION.md，已并入本文件）

## 新会话从这里开始

> 这是一页纸的交接起点。**详细背景看 `STATE.md`**（21 KB，含全部实证与教训）。

---

### 项目一句话

**相机不摆烂**（`xcam_no_slack`）—— Magisk / KernelSU 模块，
**在拍照管线之外**，只改管线读取的条件（属性、配置数值）。
纯离线，无联网，无代码注入。

- 路径：`C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-camera`
- 测试机：小米 MIX 2S（`polaris` / sdm845），KernelSU
- 用户偏好：**要诚实、不接受推测当结论、兼容第一、要更新日志**

---

### 当前状态：**功能完好，可以用**

```
dist\相机不摆烂-v1.0.0-20261003-1705.zip   507 KB
SHA256: 1d95b64c64d28e0caa3cf26f0f32544b0d787d622633fe9fb866782640b58985
```

**三道门全绿**（打包时自动跑，不过就不出包）：
```
语法守门 17  →  bash -n 16  →  功能验证门 12
```

**设备实测已确认正常**：
- 逐颗摄像头识别：主摄 IMX363 / **超广角: 无** / 长焦 s5k3m3 / 前置 ov5675
- morpho 读取：`morpho_lowlight4.0.xml`，机型段 `polaris`，两摄像头全部 1 帧
- 摄像头数量：后摄 4 颗 + 前摄 1 颗

---

### 待办（按建议顺序）

#### ① 修「光圈」显示为空（小，已定位到具体代码）

**根因已确认**，见 `STATE.md` 的**附三**（含可直接用的 awk 代码）。

实际数据结构：
```
156:    Facing: Back
221:      android.lens.info.availableApertures (90000): float[1]
222:      [1.8]                                     ← 值在下一行
```

**只是展示项，不影响任何功能。**

#### ② 让「全摄像头 sensor 列表」成为公共能力（中，有明确做法）

**问题**：`xcamctl status` / `xcamctl resolve` 里只显示**主摄** sensor：

```sh
xcamctl:106   printf 'sensor     : %s\n' "$(xc_sensor_guess)"     # status
xcamctl:289   printf '  %-12s : %s\n' 'sensor' "$(xc_sensor_guess)"  # resolve
```

**这不是 bug** —— `xc_sensor_guess` 的设计目标就是"找出**主摄**型号"
（sysfs → dumpsys → 机型注册表，三条路都只返回一个值）。

**但**完整四颗摄像头的列表**只存在于 `xcam-night` 第 1 节**里，
因为那段"按角色匹配 sensor"的逻辑（约 40 行）是**内联写在 xcam-night 里的**，
**没做成公共函数** → `xcamctl` 想用也用不上。

**这是真实的设计缺陷**：`xc_sensor_desc` / `xc_sensor_role` 已经在公共库了，
唯独"列出所有摄像头"这一块留在了使用处。

##### 做法

在 `xcam_common.sh` 里加一个公共函数（放在 `xc_sensor_role` 附近）：

```sh
# 输出（|分隔）：角色|sensor型号|规格说明
# 角色取值：主摄 / 超广角 / 长焦 / 前置 / 未知
xc_cam_sensor_rows() {
    _main="$(xc_sensor_guess 2>/dev/null)"
    [ "$_main" = "unknown" ] && _main=""
    # 收厂商 tuning 表里的型号（滤掉 default 兜底项、去掉模组厂前缀）
    _sens_list=""
    for _s in $(xc_tuning_sensors 2>/dev/null) ; do
        case "$_s" in default|Default|DEFAULT) continue ;; esac
        case "$_s" in
            semco_*|primax_*|sunny_*|ofilm_*|qtech_*|liteon_*) _s="${_s#*_}" ;;
        esac
        [ -n "$_s" ] || continue
        case "$_sens_list" in *" $_s "*) continue ;; esac
        _sens_list="$_sens_list $_s "
    done
    _lc() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }
    _used=" $(_lc "$_main") "
    for _role in 主摄 超广角 长焦 前置 ; do
        _found=""
        [ "$_role" = "主摄" ] && _found="$_main"
        if [ -z "$_found" ]; then
            for _s in $_sens_list ; do
                case "$_used" in *" $(_lc "$_s") "*) continue ;; esac
                [ "$(xc_sensor_role "$_s")" = "$_role" ] && { _found="$_s"; break; }
            done
        fi
        if [ -z "$_found" ]; then
            printf '%s|无|\n' "$_role"
        else
            _used="$_used$(_lc "$_found") "
            printf '%s|%s|%s\n' "$_role" "$_found" "$(xc_sensor_desc "$_found")"
        fi
    done
}
```

**然后**：
1. `xcam-night` 第 1 节改成调它（**去掉内联的重复实现**）
2. `xcamctl status` / `resolve` / `cams` 也调它，显示全部摄像头

##### ⚠️ 注意

**这个改动要同时动 `xcam_common.sh`（加函数）和 `xcamctl`（改调用）** ——
正是上个会话最容易出错的两个文件。**务必**：
- 先固定恢复源：`7z e dist/相机不摆烂-*.zip system/bin/xcam_common.sh`
- 用 `edit` 工具，不用行号
- **每改一步立刻 `bash -n`**，不过就还原，不硬修
- 全部改完跑 `build.ps1`（三道门）

**建议与 ① 一起做** —— 都要改 `xcam_common.sh` 的 sensor 相关区域，
**一次改完一次验证**，比分两次改风险低。

#### ③ 档位文档（纯文档，零风险）

`profiles/*/overrides.list` 要说明：
- 每个配置项**对应什么功能**
- **各档位之间的区别**

`config/xcam.conf` 要**检查错别字**。

#### ④ 删冗余/过期/重复代码

**⚠️ 必须小步走 + 每步跑三道门。** 见下方"血泪教训"。
**前面几项做完再动这个。**

---

### ⚠️ 血泪教训：改文件的方式

**上个会话我因为文本替换弄坏文件 9 次**，最严重一次**删掉 1092 行**
（`xc_common.sh` 1977 → 885 行）。

| 弄坏了什么 | 怎么坏的 |
|---|---|
| `night_prop_patterns` 少 `}` | 导致 3 个函数被吞，`sh -n` 查不出 |
| `RISK_LEVEL` 门控被删 | 重写分支时连带删掉（**安全机制失效**） |
| `xc_sensor_desc` 被删 **2 次** | 替换范围把它包进去 |
| `bash-check.ps1` 调用被删 | 撤下另一段时连带 |
| `printf` 引号被拆坏 | `.Replace()` 边界错 |
| **`xc_common.sh` 删掉 1092 行** | **"搜首行+搜末行"定位，搜不到→索引退化成 0** |

#### 必须遵守的规则

1. **优先用 `edit` 工具**（字面匹配），**不要用行号**
2. 非要用行号时，**必须先断言边界内容符合预期，不符立刻退出**
3. **改完立刻 `bash -n`**，不过就**立即还原，不硬修**
4. **先把恢复源固定好**：
   ```
   7z e dist/相机不摆烂-*.zip system/bin/<文件>
   ```
   **这是救命手段 —— 上个会话用了两次。**
5. **诊断输出不要截取** —— 曾用 `grep` 只挑关键行，把证据滤掉了，白查好几轮

---

### 本地验证（不用刷机）

```powershell
cd C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-camera
pwsh -File rust\check.ps1              # Rust 50 项
pwsh -File test\bash-check.ps1         # 真 bash 跑 sh -n（权威）
pwsh -File test\check-functions.ps1    # 功能验证门（查函数被删/门控丢失）
pwsh -File test\lint-profiles.ps1      # 档位 lint
pwsh -File build.ps1                   # 打包（自动跑三道门，不过就中止）
```

**关键**：本地有真 bash → `D:\Git\bin\bash.exe`
**判据与设备上的 `sh -n` 一致** —— 不要手写 shell 解析器（试过，至少 3 次误报）。

---

### 设备验证

不再需要刷验证包、不再回传报告 —— 日常验证全在本地门禁里做完（`sim-device.sh`
用真机回传数据模拟跑）。只有遇到真机才暴露的问题（掉帧、发热、实际成像差异）
才需要用户在真机上操作并给回输出，届时用 `xcamctl check` 与 `diagnose.sh` 取数据。

---

### 环境备忘

| 项 | 值 |
|---|---|
| 真 bash | `D:\Git\bin\bash.exe` |
| 7-Zip | `D:\7-Zip\7z.exe` |
| Python | `C:\Users\1\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe` |
| MIX 2S 固件 | `D:\mix2s刷机包\polaris_images_OS4.0.0.31...\images\` |

**注意**：PowerShell 对 `${}`、`$rel:`、嵌套中文引号、反引号很容易出错 ——
**把 shell 写到文件里再执行，不要塞进 PowerShell 字符串。**

