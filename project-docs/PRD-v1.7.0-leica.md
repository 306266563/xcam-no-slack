# PRD v1.7.0 —— WebUI「徕卡 M9」「徕卡 M3」开关

状态：已实现（2026-12-22），决策记录见第九节
日期：2026-12-22

## 一、问题

需求：WebUI 配置页加「徕卡 M9」「徕卡 M3」两个开关，打开后把对应徕卡能力注入相机，并尽量覆盖全机型。

### 1.1 已查清的事实（证据）

| # | 事实 | 结论 |
|---|---|---|
| 1 | 带 LUT 的固件里 `/vendor/etc/camera/` 有 `leica_m9_64.bin`、`leica_m3_64.bin`，各 786432 B | 两份文件是 64×64×64×3 的单字节查表 3D LUT（机身色彩查找表），不是普通图片 |
| 2 | 相机 HAL 侧有一个成片调色函数，入参是调色 mode 与成片 JPEG，内部按 mode 选对应的 LUT 文件、校验 786432 字节、JPEG 解码、查表、重编码 | LUT 按 mode 生效，改的是成片 JPEG |
| 3 | 该函数只接受两种调色 mode，其它值直接返回原图；调色失败只打日志，不阻断拍照 | 模块只需保证两种 mode 要的文件都在位 |
| 4 | 调色 mode 由相机 App 随会话参数与帧送进 HAL，不是系统属性 | 模块无法用属性直接命令 HAL 上 LUT |
| 5 | 相机 HAL 侧的属性只有常规调试键，没有任何能强制调色 mode 或徕卡状态的属性 | 同上 |
| 6 | 相机 App 在进程启动时读 `ro.theme_customize`、`ro.boot.product.theme_customize`、`ro.product.mod_device` 与 `camera.debug.theme_customize.disabled` 并缓存 | 决定徕卡主题与水印环境；改完必须重开相机进程 |
| 7 | 带 LUT 的固件 `build.prop` 里配套写着 `ro.leica.camera=true`、`ro.theme_customize=LCC`、`ro.boot.product.theme_customize=P1_Leica` | 三个属性值可直接照抄 |
| 8 | 相机 App 的传奇一瞬入口判断比较 `ro.theme_customize == "LCC"`，再看 `camera.debug.theme_customize.disabled` | 入口受 theme 属性门控，具体放行条件待真机验证 |
| 9 | 模块定位：不改拍照管线，只写属性或改厂商配置（LEICA.md 旧结论） | 模块进不了出图路径 |

### 1.2 能做到哪一步

- 能：切「徕卡主题」属性（safe 层）→ 满足传奇一瞬入口的门控条件；给缺 LUT 文件的 ROM 补齐 `/vendor/etc/camera/leica_*_64.bin`（文件层，magic mount）。
- 不能：替 App 发送调色 mode；在 HAL 没有成片 LUT 调色通道的机型上造出该通道。
- 全机型通用的范围：ROM 自带 legend LUT 调色通道的机型通用（判据：HAL 里能查到该通道与 `leica_m9_64.bin` 的字面量）。不带的机型开开关只切主题，没有色彩效果，status / apply 摘要里写明。

## 二、成功标准

1. 配置页出现三个新开关「徕卡主题（水印+专属入口）」「徕卡 M9」「徕卡 M3」，标「重启相机后生效」。
2. 开任一开关 → `xcamctl apply` 后 `getprop` 读到 `ro.theme_customize=LCC`、`ro.leica.camera=true`、`ro.boot.product.theme_customize=P1_Leica`；关掉 → 属性回滚原值（或不再注入）。
3. `/vendor/etc/camera/` 缺对应 LUT 且 `RISK_LEVEL≠safe` + `ENABLE_LIB=true` 时，模块把随包 LUT 装进去并记账；`safe` 等级下不写任何文件，摘要里标「已跳过文件层（需要 lib）」。（v1.7.1 落地：`xc_leica_effect_notes` 在 status 与 apply 摘要输出该句，`ENABLE_LIB=false` 同样标注。）
4. 本机 HAL 不带 legend LUT 通道时，开关仍可开，status / apply 摘要写明只有主题属性生效。（v1.7.1 落地：`xc_hal_has_legend_lut` 查 HAL 库字面量 `leica_m9_64.bin` / `leica_m3_64.bin`，摘要输出「徕卡通道」判定。）
5. 全量门禁通过、verify-zip 通过；新增门禁覆盖：两开关的 toggle 白名单、增强档映射、profile lint、zip 内含 LUT。
6. 版本号 1.7.0 / 11700；README 7.5 开关数与十节内置档位同步。

## 三、范围

### 做

- `config/xcam.conf`：`ENABLE_LEICA_M9=false`、`ENABLE_LEICA_M3=false` + 注释（生效时机、代价、平台）。
- `profiles/leica-m9/overrides.list`、`profiles/leica-m3/overrides.list`（各带一行 README）：
  - `prop-set|ro.leica.camera|true`
  - `prop-set|ro.theme_customize|LCC`
  - `prop-set|ro.boot.product.theme_customize|P1_Leica`
  - 文件层：`add|/vendor/etc/camera|leica_m9_64.bin`（m3 档位对应 m3 那份）
- 随包资源：`assets/leica/leica_m9_64.bin`、`leica_m3_64.bin`（786432 B ×2 ≈ 1.5 MB）；`add` 的源目录先找 `local/`，没有则找 `assets/leica/`；`build.ps1` / `build.sh` 的 `$Include` 显式带上；不放进 `local/`（build.ps1:62 规定 local/ 与 run/ 不入包）。
- `xcam_apply.sh`：`xc_apply_enhancements()` 映射加 `ENABLE_LEICA_M9:leica-m9`、`ENABLE_LEICA_M3:leica-m3`；apply 摘要里探测 HAL 有无 legend LUT 通道。
- `xcamctl`：`xc_webui_allowed_key`、`xc_webui_needs_apply`、`xc_webui_state` 的 switch 列表加两项。
- WebUI：确认开关列表是否完全由 state 驱动；是则零改动，否则加模板。
- 文档：README、CHANGELOG、STATE.md、LEICA.md（加「M9/M3 落地方案」一节）、module.prop、update.json。
- 门禁脚本同步。

### 不做

- 不改相机 App APK、不 hook、不 patch。
- 不做离线 LUT 调色工具（独立脚本给任意 JPEG 调色）——除非另开 PRD。
- 不写 `/vendor/build.prop`（只读；属性注入走内存已够）。
- 不动 `RISK_LEVEL` 语义，不自动把 `RISK_LEVEL` 调高。
- 不承诺把 M3 接进 App 的「黑白模式」：黑白是 App 侧滤镜，模块够不着。

## 四、限制条件

1. 属性注入只改内存（resetprop），重启即失效，靠 `post-fs-data.sh` + `service.sh` 每次开机重打。
2. 相机 App 在进程启动时缓存 theme 属性 → 必须 force-stop 相机再开才看到效果；模块不自动杀 App。
3. `add` 要求 `RISK_LEVEL≠safe` 且 `ENABLE_LIB=true`；默认 safe 下开关只落属性层。
4. `add` 直接写 `/vendor/etc/camera/...` 在只读分区（EROFS）上会失败 —— 落地前要确认改走模块 overlay 目录 `system/vendor/etc/camera/`（magic mount，重启生效）还是现有的 `xc_write_atomic` 路径能处理。
5. `ro.*` 属性是只读属性，KSU/Magisk 的 `resetprop` 可改内存值；`applied_props.txt` 要能记原值以支持 rollback。
6. 二进制进 zip 会改 verify-zip 白名单，需同步。

## 五、关键取舍

- 为什么采用「属性 + 文件」两级而不是只做属性：属性只负责让 App 进 LCC 主题（传奇入口门控）；真正的 M9/M3 色彩靠 HAL 读 LUT 文件，缺文件的 ROM 要靠文件层补。
- 为什么放 `assets/leica/` 不放 `local/`：`local/` 与 `run/` 是每机运行时数据不入包（build.ps1:62）。
- 为什么不用 persist 持久化属性：跨 ROM 留垃圾，SELinux 上下文未必允许；内存注入 + 开机重打够用。

## 六、开发计划

1. 实现已完成，此处为当时的开发顺序。
2. 定 mode 与文件的映射（哪个值对应 m9）：真机 logcat 抓相机的 LUT mode 记录确认。
3. 配置 / 档位 / 随包资源 + 打包脚本。
4. `xcamctl` / WebUI / `xcam_apply.sh` 接线。
5. 门禁与文档、版本号。
6. 真机验证（polaris）：开开关 → force-stop 相机 → 拍照 → logcat 看 LUT mode 记录。

## 七、风险与对策

| 风险 | 对策 |
|---|---|
| 属性打开了但相机不出现 M9/M3（入口还可能受编译期设备配置与机型白名单约束） | 先真机验证；不生效就把预期降为主体属性，文档写明，或另开 APK 改版 PRD |
| 写 `ro.*` 主题属性导致系统 UI / 水印异常 | 只写与徕卡主题相关的 3 个；rollback 可还原；applied_props 记原值 |
| `/vendor/etc/camera` 只读，`add` 写不进 | 改走模块 overlay 路径（`system/vendor/etc/camera`），重启生效；或明确只在 lib 等级可用 |
| 调色 mode 与文件名对应搞反 | 真机 logcat 验证 |
| 包体 +1.5 MB | 可接受，两份 LUT 随包分发 |

## 八、待定决策

1. 边界取「属性层 + LUT 文件层两级、真正的 M9/M3 调色由 App 的传奇一瞬模式触发」。改相机 APK 强开 Legendary 入口需要动底层分区，否则相机连不上，该路线放弃。
2. 随包带两个 786 KB LUT（+1.5 MB），已落盘 `assets/leica/`。
3. 「M3 接入黑白模式」随 APK 路线一并放弃，列入「不做」。

## 九、决策与最终实现对照（2026-12-22）

### 9.1 四个功能目标与模块侧落点

| # | 目标 | 落点 | 状态 |
|---|---|---|---|
| 1 | 切换徕卡水印 | `ENABLE_LEICA_THEME` → `profiles/leica-theme` 写 3 个 theme 属性；相机 App 启动时拿 theme 属性与 `leica` 比对决定水印环境 | 已实现（inferred，真机待验） |
| 2 | 显示徕卡相机专属功能入口（设置项、菜单和模式） | 同一组 theme 属性：`ro.theme_customize == "LCC"` 再加 `camera.debug.theme_customize.disabled` 决定入口门控；另受编译期设备配置影响，属性打开后能出多少入口以真机为准 | 已实现（inferred，效果待验） |
| 3 | 特效风格实现（上传自己的特效） | 本版未做。设计方向是自备 64³ LUT 覆盖 m9/m3 槽位（模块侧命令/文件槽位，替换随包 LUT 叠加层），不依赖 APK 改动；WebUI 上传另议 | 待下一版（v1.7.1 候选） |
| 4 | 传奇一瞬 M9、M3 | `ENABLE_LEICA_M9` / `ENABLE_LEICA_M3` → 继承 `leica-theme` + `add|/vendor/etc/camera|leica_m9_64.bin` / `leica_m3_64.bin`；文件层 `RISK_LEVEL≠safe` + `ENABLE_LIB=true`，只读分区写进叠加层后重启生效 | 已实现（inferred，真机待验） |

### 9.2 最终设计（相对第三节的差异）

- 开关由 2 个变 3 个：新增 `ENABLE_LEICA_THEME`（水印 + 专属入口共用一个开关，因为两者同受 theme 属性门控，拆开就会出现「只开一个另一半天生跟着变」的假开关）。
- `ENABLE_LEICA_M9` / `ENABLE_LEICA_M3` 的档位 `base = leica-theme`：只开 M9 或 M3 也会带上主题属性。
- `add` 指令：源目录 `local/` → 没有则回退 `assets/leica/`；目标可写直接原子写，只读分区写 `system/vendor/etc/camera/` 叠加层（magic mount，重启生效）。
- 新增 `xc_leica_overlay_sync()`：开关关闭、风险等级回到 safe 或 `ENABLE_LIB=false` 时删除叠加层里的 LUT，避免开关关闭后叠加层仍然生效。
- `xcamctl`：三项进 `xc_webui_allowed_key`、`xc_webui_needs_apply`、`xc_webui_state` 的 switch 列表，标注「重启相机后生效」。
- 打包：`build.ps1` `$Include` 加 `assets`，`build.sh` 列表加 `assets`；`verify-zip` 的禁止表不含 `.bin`，无需改白名单。
- 版本 1.7.0 / 11700；README 7.5 开关数 15→18、内置档位 +3（35 档）、目录树补 `assets/leica/`；`lint-profiles.ps1` 的 add 分支认随包资源不再告警。

### 9.3 明确不做

- 改版相机 APK：动底层分区才能连上相机，该路线放弃。
- 替 App 发调色 mode、在无成片 LUT 调色通道的 HAL 上造该通道、写 `/vendor/build.prop`、把 M3 接进黑白模式。
- 「上传自己的特效」（目标 3）不进入本版：本版先交付 3 个开关与 2 份 LUT 的验证，自定义槽位排入下一版。
