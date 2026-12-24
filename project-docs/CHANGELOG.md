# 更新日志

> **相机不摆烂** ｜ 模块 id `xcam_no_slack` ｜ Magisk · KernelSU · APatch
>
> 本文件记录每个版本改了什么、修了什么。

---

## [1.8.9] - 2026-12-24

### 正式发布

- **授权**：用户明确「全部提交，全部发」，批准整包发布 v1.8.9。
- **后端**：推荐档改为独立持久标记 `run/recommend.key` 与 `RECOMMEND_ON`，`post-fs-data.sh`、`service.sh` 按期望态重放；关闭单个增强开关立即撤销它写入的属性（账本不可信时等重启恢复）；`rollback`/停用清空推荐与增强开关并写 `disable`，重新启用从 `safe-defaults` 起步；关闭推荐只收回自己启用的增强项，保留用户自选徕卡/性能项。
- **前端**：推荐开关读 `state.recommend` 而非 `profile === best`；徕卡标记与 M9/M3 卡片换内嵌矢量插画（`m9b-`/`m3b-` 前缀）；首页主插画换 v6 复古波普小相机，顶栏换 A 镜头章；`ENABLE_LEICA_THEME` 文案改为「写入徕卡主题环境（是否出水印取决于本机相机）」。
- **测试与发布**：第 35 道门禁「属性持久化」主机模拟 39 项通过；完整门禁 35/35（704.4 秒）；verify-zip 134 通过 / 0 失败；包 `xcam_no_slack-v1.8.9.zip` 1290056 B，SHA256 `650c38361faab035910d9f494e10e8abf70a7999a80d6047bd4e24c8a5c10cf1`；提交 `c6c24668a825d34207d462f09e7ce2138883ace0`，标签 `v1.8.9`，Release 已上线并标为 Latest。详见 `project-docs/STATE.md`。
- **发布后补丁**：`update.json` 的 `versionCode` 由字符串改为 JSON 数字（`11809`），`tools/release.ps1` 输出整数，`test/check-update-json.ps1` 增加数字类型断言；只改 master 更新清单，不动已发 zip 与 tag。KSU 侧检查机制见 `STATE.md`。

## [1.8.8] - 2026-12-24

### 改动
- Camera2 相机参数改为集中定义并按字段名读取，
  对外仍输出 11 列并兼容旧 8 列输入。
- 同一相机条目的多个参数合并为一次读取，减少重复
  进程启动，保留空值和字段内空格。
- `xcamctl cams` 增加 Camera2 诊断行：ISO 范围、
  卷帘快门毫秒、AE 可用模式名、超焦距。
- Camera2 列表追加卷帘、AE、超焦距三列，兼容旧夹具。
- 新增 `qcom-3a-dump` 显式诊断档，只启用有本机证据的
  3A 数据开关并恢复原厂缓冲；不改默认档。
- 统一真机拍照采集分析工具，支持两代 MIUI 日志、
  旧版 `live/` 与平铺 `hal/` 布局，按活动客户端解析
  HAL 相机、流、在途请求与 metadata。
- 成片与 HAL 相机按时间窗、夹逼等证据配对，保留
  不确定标记；可选属性夹具只输出白名单键。

### 修复
- 纠正 polaris 首张成片的 HAL 活动相机：JPEG 完成前只有
  id0，id5 在首张完成后才建立。该张不再误记 `0,5`，
  其余 14 张配对不变。

---

## [1.8.7] - 2026-12-23

### 新增
- 新增 mksh 参数模式静态门禁，拦截未转义的裸管道模式。
- 新增真机拍照 HAL/日志整理工具与脱敏属性夹具。

### 修复
- 修复真机 Android shell 下相机版本及其他条目解析为空的问题。
- 修复相机版本缓存过期后可能重复探测，失败时不回退旧值的问题。
- 修复增强档应用时可能覆盖用户主档状态的问题。

---

## [1.8.6] - 2026-12-23

### 修复
- 修复 LUT 成片时底部任务已用时间停在 0 秒的问题。
- 修复夜景多帧与降噪首次点加号会一次跳两档的问题。
- 修复夜景步进、摘要和应用结果可能不一致的问题。

---

## [1.8.5] - 2026-12-23

### 新增
- 设置页新增「关于本模块与社区」，可查看 GitHub 源码。
- 新增加入 QQ 群聊入口，安卓手机点击时优先唤起 QQ。
- 未能唤起 QQ 时转至官方分享页，其他设备直接打开。

### 改动
- 悬浮底栏支持左右拖动切换页面，松手吸附到最近页签。
- 底部弹层可从标题或正文顶部下拉关闭，轻甩也能关闭。
- 弹层下拉手势在减少动态效果模式下保留，松开后立即归位或关闭。

### 修复
- 修复点按底栏切页时整页重影发虚，改为只切换一次。
- 修复切回全宽底栏时偏左错位，展开全程保持居中。
- 修复拖动手势结束后底栏动画失效，后续点按仍有平滑过渡。

---

## [1.8.3] - 2026-12-23

### 新增
- WebUI 采用独立的 HyperOS × Leica 影廊主题。
- 亮色主题以浅雾底、高光蓝渐变主卡、彩色读数块和磨砂底栏呈现。
- 暗色主题以暗表面、白标题和红色品牌入口呈现。
- 首页新增暖金 Leica 影廊入口和成片调色台。
- 调色弹层保留 Leica 红标、影廊介绍与独立品牌海报。
- M9 调色卡采用暖金机身、深色上板与 Leica 红按钮。
- M9 海报呈现浓郁、温暖、厚重的暖金 CCD 风格。
- M3 调色卡采用银铬灰阶机身、石墨按钮与独立红标。
- M3 海报呈现灰阶、克制、胶片颗粒感的银盐黑白风格。

### 改进
- 亮色与暗色主题统一表面层次、文字和焦点对比度。
- 底栏与弹层保留键盘焦点、触控尺寸和原有操作。

---

## [1.8.2] - 2026-12-23

### 修复
- **相机版本仍显示未知**：版本字段解析兼容 `=`/`:` 与分隔符后空白，拒绝 `null`/`Unknown`/包名占位；没有可用 `versionName` 时展示真实数字 `versionCode`，并在 `dumpsys`/`cmd` 读取不全时用轻量包清单兜底。首个固定候选只是空壳时继续查后续真实相机包，不再被 `com.android.camera` 占位遮住；临时补齐系统 PATH，避免管理器壳找不到包命令。回归测试见下。
- **耗时操作点击无中间反馈**：v1.8.1 虽已写进度胶囊和按钮忙碌文案，却在同一个 JavaScript 任务里立刻调用执行桥；APatch 的同步 `APatch.exec` 会占住 WebView 主线程到 shell 结束，导致提示直到完成才首次上屏。现在先同步更新按钮、卡片、开始 toast 与底部进度胶囊，再等下一绘制帧后启动桥接；WebView 不派发动画帧时用 60ms 兜底。覆盖 M9/M3、诊断包、档位、风险等级、多帧/降噪与首次启用。
- **完成文案**：已确认入库时 toast 明确为「M9/M3 调色完成，已加入媒体库」；仅通知、登记失败、未知状态与超时继续使用各自的告警/错误语义。
- **耗时动作反馈**：保留开关/档位/推荐的后台 apply，不增加请求；开关保存与自动启用显示底部胶囊，风险等级先乐观预览，失败后静默刷新回真值；档位/风险/夜景调整结束明确 toast 成功或错误；忙碌标记改引用计数，并发任务互不清除。

### 验证
- 相机信息回归：`test/test-cam-info.sh` 53 通过、1 跳过、0 失败；覆盖分隔符空白、占位版本、空壳候选、仅版本码与 pm 兜底。真机现场仍待实测。
- 无头 Edge：`webui-progress-check.py` 65 项、`webui-switch-check.py` 30 项、`webui-action-check.py` 22 项、`webui-donate-check.py` 25 项通过；`test/webui.sh` shell 回归 44 项通过。完整门禁与出包自检见本轮构建记录。
- 版本 v1.8.2 / 11802。PRD 见 `project-docs/PRD-v1.8.2-lut-feedback.md`。本次仅本地构建验收，未推送 Git、未发布 Release。

---

## [1.8.1] - 2026-12-23

### 新增
- **成片入库反馈**：LUT 成片原子落盘后通过 MediaStore `scan_file` 请求登记并有限轮询确认；不可用时有兼容广播路径。CLI 与 WebUI 区分 `indexed` / `submitted` / `failed`，`@XOK` 在原三列后追加状态，旧消费方仍可读路径；登记失败不删成片，不把已通知说成已入库。新增 `test/webui-progress-check.py`，无头浏览器实跑 61 项通过。
- **长任务进度**：WebUI 底部共享进度胶囊按 `lut` / `diag` 任务 id 独立计时与收尾，逐秒刷新，不抢普通 toast，不挡底栏。诊断包超时提示可能仍在后台生成，错误透传后端原文。
- **Action 已开启摘要**：复用 WebUI 配置键定义，列出普通功能开关及增强档逐项状态；进度提示与摘要均以实际配置/命令结果为准。
- **捐赠入口**：WebUI 设置页最底部「关于」卡新增「捐赠作者」，沿用页面 MIUIX 卡片、主题变量与圆角按钮。弹层只展示用户提供的赞赏码原图与开源开发者插画原图（上方赞赏码、下方插画），不重绘、不改写、不发起支付或网络请求；支持按钮、遮罩与 Esc 关闭并返还焦点。离线资源固定在 `webroot/assets/`，专项测试校验两份原件的字节数与 SHA256。使用帮助保持原有四条操作说明，捐赠入口只放在「关于」卡与 README 捐赠说明中。

### 修复与硬朗
- **相机信息与 HAL 指纹**：`xc_cam_pkg_fields` 清理解析中嵌套全局变量污染；HAL 指纹覆盖软链、主路径优先级、ODM 与 MTK 多路径去重；缓存不返回脏空值，WebUI 显示实际相机版本与 HAL 指纹。新增 `test/test-cam-info.sh`，46 通过、1 跳过、0 失败。
- **开关竞态**：点击乐观显示后 80ms 去抖；共享一轮 `enable`；同键在途不并发，目标变化时旧回包不确认新值，成功后立即补发最新目标；失败回滚到已确认值并显示原文。不同键互不阻塞，后台刷新不抢清待确认状态。真实无头 Edge 下 `test/webui-switch-check.py` 24 项通过；修正了发 `true/false` 而后端只认 `on/off` 的协议错误。

### 性能与并发
- **状态热路径**：一次读取默认与 `applied.conf` 并纯 shell 清洗，配置与档位清单减少逐键进程。`.webuihw` 缓存九项硬件事实（mtime 0..599 秒），`.webuistate`/`.webuistate.key` 复用整页状态（0..29 秒）；指纹覆盖 `module.prop`、默认/应用配置、模块状态，并含相机与 HAL 缓存的校验和及 mtime，相关写入或过期必须失效。损坏、缺键、重复键、超时均自愈，仍读不到真值时留空，不造值。
- **后台 apply 合并**：`mkdir` 锁、死 pid 回收与 pending 标记，单 worker 循环消费最新 `run`/`state`，连续多次修改合并为必要轮次，不并行覆盖。隔离夹具中三次入队只执行两轮、最后档位正确、无重叠、锁释放并可回收假死锁。
- **实测**：同机隔离夹具旧实现墙钟 14.289 / 13.865 / 13.884 秒；优化后冷读约 2.566 秒，命中快照约 0.536 秒，输出内容一致。`test/test-webui-perf.sh` 24 项通过。以上仅主机 shell 趋势，不是手机绝对耗时；真机流畅度与媒体库可见性仍待实测。

### 版本与门禁
- 版本 v1.8.1 / 11801；新增 WebUI性能、WebUI捐赠 门禁并保留全盘排查为最后一道，共 29 道。浏览器开关脚本作为可重复的独立验收已保留；进度脚本为既有新增验收，本版一并入库。`test/webui-donate-check.py` 真实无头 Edge 25 项通过，`test/test-webui.sh` 44 项、`test/check-scripts.ps1` 153 项通过；静态检查词法器按嵌套引号上下文判断，避免把命令替换内双引号中的单引号误当未闭合字符串。
- 门禁维护：LUT 集成测试的成功回包断言同步为 `@XOK	lut	路径	入库状态`（与 WebUI 新增的三态反馈一致）；全盘排查将运行时生成的 `run/.webuistate`、`run/.webuistate.key` 加入白名单，避免把设备运行时状态误报为缺失的随包文件。完整 29 道门禁全过，出包自检 134 项通过。
- 更新记录见 `project-docs/PRD-v1.8.1-media-ui.md` 第九、十节；真机与主机、真浏览器与模拟执行桥的证据边界分开记录。

---

## [1.8.0] - 2026-12-22

### 新增
- **成片 LUT 后处理（`xcam-lut`）**：`native/xcam-lut/xcam_lut.c` 用 C11 实现，固定 stb_image v2.30 / stb_image_write v1.16 头文件与许可证随源码保存。读取 `assets/leica/leica_m9_64.bin` 或 `leica_m3_64.bin`（严格 786432 B），按 B→G→R 轴序做整数三线性插值并重新编码 JPEG。NDK r27d / API 21 构建的 `system/bin/xcam-lut` 是 AArch64 PIE，仅动态依赖 Android 系统 `libdl.so`、`libc.so`，不随包夹带 `.so` 或运行时；支持单张显式输入输出、默认另存 `_m9.jpg` / `_m3.jpg` 以及顶层目录批处理。
- **原图保护与元数据**：规范化路径、同 inode/硬链接及 Windows 文件身份均拒绝覆盖输入；输出先写目标同目录临时文件，再原子替换；失败清理临时文件且不破坏既有输出。复制源 JFIF / EXIF（含内嵌缩略图原始字节和 Orientation）/ XMP / ICC_PROFILE，剔除非白名单 APP 段；Orientation 只保留标记不旋转像素，旧缩略图不重生成。重编码默认质量 95，>90 使用 4:4:4，属于有损二次编码。
- **`xcamctl lut` 与 WebUI**：`xcamctl lut m9|m3 [latest|输入] [--out 输出] [--quality 1..100]`；`latest` 只查 `/sdcard/DCIM/Camera` 顶层 mtime 最新的非派生 JPEG。WebUI 设置页新增 M9 / M3 两个处理按钮、互斥忙态、300 秒超时及成片路径或可读失败提示。批处理单项失败继续并最终非零；超 64 MiP、坏 JPEG、坏 LUT、不可写等情况明确报错。
- **版本与门禁**：版本 v1.8.0 / 11800；新增 `test/test-lut.sh`（30 项）与 `test/lut-native-gate.ps1`，接入原门禁调度器成为第 24、25 道，全盘排查仍最后执行，共 27 道。主机用同一份 C 源码编译 CLI 与核心对照程序，18080 个 RGB 点的 M9/M3 整数插值输出与独立 Python 参考逐字节一致；当前主机原生测试 58 项通过。

### 边界
- 只做手机端已有的 JPEG 成片后处理，不改相机 APK / HAL、不自动监听相册、不覆盖原片、不上传；不支持 RAW/DNG、HEIF/HEIC、PNG、视频、armv7、x86_64、自定义 `.cube`。
- 这是用随包 LUT 做的真实调色，**不是**让原厂相机直出徕卡色彩，也不保证与徕卡 HAL 逐像素一致。本机主机算法、接口、交叉构建依赖与包自检已验；**真机尚未运行**，仍需按 PRD 第六节验收。
- 2026-12-22 开发记录见 `PRD-v1.8.0-lut-post.md`、`PRD-v1.7.1-apply-parse.md` 与 `STATE.md`。

---

## [1.7.1] - 2026-12-22

### 修复
- **WebUI 切档后全部指令变成空 kind**：`xcam_apply.sh` 的 `read` 循环不再调用 `tr` 做行/指令名归一化，改用纯 POSIX sh 参数展开剥离行尾及 `kind` 首尾的 CR、空格、Tab。解析结果不再受调用环境里 `tr` 实现差异影响。
- **未知指令告警带上原始行文本**：拼写错误、分隔符问题和空指令名可直接从日志区分。

### 改动
- **徕卡效果边界提示**：开启任一徕卡开关时，`xcamctl status` 与 apply 摘要显示 HAL 是否含 legend LUT 调色通道字面量；无通道时明确「只有主题属性生效（M9/M3 不会有色彩效果）」。
- **文件层跳过提示**：M9/M3 因 `RISK_LEVEL=safe` 或 `ENABLE_LIB=false` 跳过 LUT 时，status 与 apply 摘要均提示「已跳过文件层（需要 lib）」，不再只在 debug 日志里可见。
- `xcam_common.sh` 新增 `xc_hal_has_legend_lut`（只 grep 厂商 HAL 库字面量，不加载）与 `xc_leica_effect_notes`；`test/run-tests.sh` 新增坏 `tr` 环境解析与徕卡提示回归。
- 版本 1.7.1 / 11701；`update.json`、`module.prop`、`changelog.md` 同步。真机未实测，待按 PRD 复测。

---

## [1.7.0] - 2026-12-22

### 新增
- **徕卡主题（`ENABLE_LEICA_THEME`）/ 徕卡 M9（`ENABLE_LEICA_M9`）/ 徕卡 M3（`ENABLE_LEICA_M3`）三个开关**，默认全关，WebUI「配置」页与 `xcamctl set` 均可改；三者都进 `xc_webui_allowed_key` / `xc_webui_needs_apply`，切完自动后台 apply。
- **`profiles/leica-theme/`**：`prop-set|ro.leica.camera|true`、`prop-set|ro.theme_customize|LCC`、`prop-set|ro.boot.product.theme_customize|P1_Leica`。取值照抄带 LUT 的固件 `build.prop`。相机 App 在进程启动时读取这几个 theme 属性决定水印环境与传奇一瞬入口，因此属性只写内存、重启后由 `post-fs-data.sh` + `service.sh` 重打，改完需划掉相机重开。
- **`profiles/leica-m9/`、`profiles/leica-m3/`**：`base` 指向 `leica-theme`，各带一条 `add|/vendor/etc/camera|leica_m9_64.bin` / `leica_m3_64.bin`。
- **随包资源 `assets/leica/`**：两份 64³ 3D LUT（各 786432 B，取自同一批固件的 `/vendor/etc/camera/`）。`build.ps1` 的 `$Include` 与 `build.sh` 的打包列表加入 `assets`；`verify-zip` 不禁 `.bin`。

### 改动
- **`xcam_apply.sh` 的 `add` 指令**：源文件先找 `local/<名>`，没有则回退 `${MODDIR}/assets/leica/<名>`；目标目录可写就原子写入，只读（EROFS `/vendor`）则写进模块叠加层 `${MODDIR}/system/vendor/etc/camera/<名>`，由 magic mount 开机盖上，日志标「叠加层，重启生效」。门控不变：`RISK_LEVEL≠safe` 且 `ENABLE_LIB=true`。
- **新增 `xc_leica_overlay_sync()`**（`xc_apply_enhancements` 开头调用）：开关关掉、或掉回 `safe` / 关掉 `ENABLE_LIB` 时删除叠加层里的 `leica_m9_64.bin` / `leica_m3_64.bin`，避免「关了开关重启后仍被盖着」。
- `xc_apply_enhancements()` 的 `ENABLE_*:档位` 映射表追加三项；WebUI 由 `xc_webui_state` 驱动，零前端改动，新开关标「重启相机后生效」。
- 版本 1.7.0 / 11700；README 7.5 开关数 15→18、内置档位补三行（共 35 档）、目录树补 `assets/leica/`。
- **云更新日志改成 URL**：`update.json` 的 `changelog` 由内联文本改为指向仓库根 `changelog.md`。管理器把 `changelog` 当 URL 请求（内联文本会抛异常被 `runCatching` 静默吞掉，弹窗只剩「更新 / 正在下载…」），这与 Sui 等模块的做法一致。`test/check-update-json.ps1` 相应改查 URL 形态与目标文件。

### 边界
- **不改相机 APK、不 hook、不 patch**，也不碰底层分区写 `build.prop`。改版相机需要动底层分区，否则相机连不上，该路线不做。
- 是否真的出水印 / 专属入口 / 传奇一瞬模式，取决于 ROM 的相机 App 与 HAL：模块只提供它们读取的属性与 LUT 文件。HAL 没有成片 LUT 调色通道的机型只有主题属性生效。
- 证据等级一律 inferred：属性名、取值、路径、长度、HAL 的两种调色 mode 门控均取自固件与相机 App，真机 A/B 未做。
- 自定义特效风格（自备 LUT 替换随包两份）本版未实现，见 `PRD-v1.7.0-leica.md` 第九节。

---

## [1.6.0] - 2026-12-21

### 新增
- **开机即生效：属性改在 `post-fs-data` 阶段注入**。新增根级 `post-fs-data.sh`，
  在 `/data` 刚挂载、Zygote 与相机 HAL 都还没起来的时机把属性写进内存。
  之前的做法要等 `sys.boot_completed=1`（`service.sh`），而相机在 init 阶段就把
  `persist.vendor.camera.*` / `vendor.camera.*` 读走了，等到那时 `resetprop` 已经晚了一步 ——
  这正是「开机后手动 apply 有效、重启又没了」的成因。现在 HAL 起来读到的就是模块的值。
- **应用引擎新增属性-only 模式**：`xcam_apply.sh` 认 `XC_PROP_ONLY=1`，只跑 `prop` /
  `prop-set` / `prop-if-exists` 三类条目，跳过文件、thermal、叠加层与熔断检查
  （那个阶段相机服务还没起，`xc_camera_health` 只会得到 0 台相机，白等还会误记一次失败）。
- **属性记账**：`run/early-props.stamp` 记下档位、写入条数与时间，`xcamctl status` / `diag` 可查，
  开机出问题能直接判断「属性到底有没有在 HAL 之前写进去」。
- **三个只读分析工具**（都在 `tools/`，不进包、不联网，只在电脑上跑）：
  `gcam-re.py` 拆 GCam 类 APK 的 ELF `.dynsym` 并把符号映射成 morpho 候选条目；
  `hdrplus.py` 是 HDR+ 结构的可跑重实现，用来验证「多帧到底能降多少噪」这类判断；
  `isp-params.py` 读松果平台 `/etc` 下的 ISP 参数纯文本（降噪阈值与曲线、对焦 IIR 系数、
  AWB 灰点、8x8 渐晕与增益网格），认文件靠内容特征不靠文件名。
- **夜景试调加了数值上界**：`night-tune apply` 与 WebUI 的 `tune` 都会拦下大于 9 的帧数 ——
  依据是 libmorpho_easy_hdr.so 的 merge 入口 `cmp r3, #9`（反汇编推断），超过库自己就拒、
  XML 写了也不生效；降噪侧库不设上界，超过厂商用过的最高值 5 只告警不拒绝。
  这条拦截在写配置之前发生，坏值不会留在 `config.conf` 里。

### 优化
- **WebUI 底栏重做**：玻璃质感变成底栏唯一的形态 —— 极薄底（alpha .2）+ 强模糊饱和提亮、
  边缘镜面 rim、跟手指走的色散光斑、液体高光；选中胶囊跟底栏同一套质感。删掉了整段
  `html[data-glass="on"]` 分支，也就删掉了「玻璃开关」这个二态。
- **删掉「液态玻璃」开关**：只剩「悬浮底栏」一个开关。关掉它底栏退成贴底的纯色条，
  开它就是玻璃胶囊 —— 不再是「玻璃开/关 × 悬浮开/关」四种组合。
- **删掉「刷新状态」按钮**：刷新全部走静默路径（后台 apply 完成后自己同步一次），
  超时也不再弹 toast 打断看状态。
- **首屏与切页**：底栏指示胶囊在窗口尺寸变化、紧凑模式切换、主题切换后都会重新量位置。

### 修复
- 帮助卡文案过时：去掉了「液态玻璃默认关闭，可在设置页打开」与「改这里刷新就能看到」。

## [1.5.6] - 2026-12-18

### 优化
- **设备卡片**：首页设备卡片多显示一项「SoC 世代」，平台代次一眼可见。
- **帮助与文档**：README 7.5 网页动作列表补上 `tune`；命令参考新增 9.5「选档、夜景与观察工具」，
  补齐 `resolve` / `night-tune` / `cams` / `sensor` / `morpho` / `diff` / `boot` / `apk-keys` /
  `pipeline` / `vignette` / `overlay` / `evidence`。
- **WebUI 自检**：`test-webui.sh` 从 16 项扩到 38 项，逐字段校验 state 协议（18 个字段）、
  `hal` 固定空串、`enabled` 取值，并检查页面确实读取 `state.soc`。

## [1.5.5] - 2026-12-18

### 优化
- **液态玻璃底栏**：改成 80% 透明（alpha .2）+ 高斯模糊，和默认半透明底一眼能分开；浅色/深色各自生效。
- **切页动画**：卡片入场动画整页只播一次，来回切标签不再重播。
- **首屏**：先套本地主题/液态玻璃/底栏/紧凑偏好再绘制，不再闪一下默认样式。
- **默认首页**：刷新固定停在首页，不再恢复上次的标签页。
- **状态读取**：不再计算 HAL 指纹（页面改显示「—」），首次读状态少一次 sha256 扫描；读取超时 12s→20s。

## [1.5.3] - 2026-12-17

### 修复
- **从管理器进入 WebUI 慢 / 切档卡顿**：渲染签名化，开关/档位内容没变就不再整块重建 DOM；切档、静默刷新的同步延迟从 2.5s 缩到 1.2s 并删掉重复刷新。
- **相机版本显示「未知」**：读缓存时丢弃含「未知」的脏值、不再把「未知」写进缓存；仍拿不到时现场重算一次。
- **帮助文案过时**：去掉「点启用来解开 disable」等旧步骤，改为最新的「点档位/开关自动应用（自动启用），出错 xcamctl rollback」流程。

### 优化
- **液态玻璃**：默认保持关闭；开启后 blur 30→42px、saturate 260→320%、底部更透、镜面高光更亮、选中胶囊 blur 22px，效果一眼能看出来。
- **WebUI 打磨**：`#lastlog` 长日志单行省略 + title 悬停全文；空值统一「—」。

## [1.5.2] - 2026-12-17

### 修复

**开关「开了又弹回去」**
- `xc_webui_bg_apply` 原先无论是否指定档位都执行 `printf '%s' "$1" > "$XC_MODSTATE"`：toggle 传空串会把 `run/state` 清空，`webui state` 于是回退到 `xc_best_profile()`，页面上的当前档位和「本机推荐」开关跟着乱跳。现在只有明确传入档位时才写，空串保持当前档位不动。

**脚本小修**
- `xc_stock_camera_pkgs` 兜底正则把拼错的 `xioami` 改回 `xiaomi`，ROM 改包名时按关键字找相机包不再漏掉 `com.xiaomi.camera`。
- `xcamctl status` 的「平台」行在 soc 为空时不再显示 `unknown ()`，只打印平台名；平台未知时显示 `未知`。

**底栏拖动收尾**
- `touchcancel` 现在只收尾，不再误切页签；旧 WebView 的触摸回退分支补上 `suppressClick = true`，拖完松手不会误触页签按钮。
- 「上次记录」单行省略 + `title` 悬停看全文，长日志不再撑爆卡片。

**前端开关只在服务端确认前保乐观值**
- 新增 `swPending` 表：点击开关/推荐开关后记录期望值，`render()` 重建开关时按期望值显示，不再被中途返回的旧 state 打回；`quietRefresh` 拿到与期望一致的服务端值才清除。超时自动作废（开关 15s / 推荐 20s）。
- 推荐开关调用超时从 90s 降到 30s，和其他操作一致。

**WebUI 不再有「启用」这一步**
- 首页「模块」卡片和配置页的启用/停用卡片都删了。点档位、点开关、套推荐、改夜景参数直接生效——以前要先点「启用并应用」才能改档位，换个档位还得回首页，纯属自己给自己设门槛。
- 模块若被 `xcamctl disable` 停用过，页面第一次改配置会自动先 `enable` 再应用，不用去别处点按钮。首页那行状态会写清楚「到配置页点任意档位或开关会自动重新启用」。

**进入页面不再白屏干等**
- 先把上次读到的状态画出来（存 localStorage），再后台刷新：慢设备、APatch/fp 分支这种起 shell 要几秒的环境，进去就有内容，右上角一个转圈表示还在刷新。
- 后端 `xc_webui_state` 里相机包版本（dumpsys）和 HAL 指纹（sha256）两份缓存都失效时改成并发跑，冷启动少等一半。

**液态玻璃右下角那圈洋红**
- `::after` 里右下角那层 `rgba(255,150,210,.20)` 色散光斑叠在 `mix-blend-mode:screen` 上会泛洋红。换成冷蓝，两条 inset 粉色边光也一并换掉。
- 顺带把玻璃档和默认档拉开距离：底更薄、`blur(30px) saturate(260%)`、选中胶囊更亮。以前开了跟没开一样，是因为底一直压着不透明。

**相机版本显示成包名**
- `camver` 取到版本串后若与包名相同就判空，页面显示「未知」而不是把包名再念一遍。

**操作按钮（action.sh）只给摘要**
- 删掉里面重复拼的机型/芯片/相机/档位/增强档清单（旧版 163 行，跟 `xcamctl status` 各维护一份，必然不同步）。现在三行：版本+运行状态、档位、相机版本+属性条数；熔断、HAL 异常、模块冲突才追加 `⚠` 行。
- 修 `MODDIR` 解析，`sh action.sh` 相对调用不再静默退出。
## [1.5.1] - 2026-12-17

### 修复

**拖动光标不再是浅蓝**
- 未开液态玻璃时，拖动中的指示胶囊按主题走底栏同色系（浅色 `rgba(0,0,0,.08)`、深色 `rgba(255,255,255,.16)`），不再是一块浅蓝；开液态玻璃时仍用玻璃质感胶囊。

**开关显示「已开/已关」后界面卡顿**
- 静默刷新 `quietRefresh` 不再置 `busy`、不再弹 toast、超时直接忽略（`callWithTimeout(..., true)`），不会再出现提示文字已经显示但界面还在等状态的情况。
- toggle 超时从 90s 降到 30s（后端 toggle 已是立即返回、apply 后台跑）。

**生成诊断包没提示**
- 点击后按钮变「正在生成诊断包…」并置灰，下方说明改为「正在收集状态与日志，通常需要几秒到十几秒，请稍等…」，同时弹 toast；成功/失败分别给提示并恢复按钮；超时放宽到 120s。

**相机版本显示错位 / `printf: Argument list too long`**
- `xc_cam_pkg_version` 里版本名/版本号先取第一行、只留 `[0-9A-Za-z._-]`、限 64 字符再拼状态行，避免 dumpsys 异常输出把整段文本展开进 printf。

## [1.5.0] - 2026-12-17

### 修正

**底栏拖动可用（1.4.9）之后手感优化**
- 拖动判定改为「移动 >6px 才开始」，按下瞬间不做任何视觉变化，避免点按被误判成拖（借鉴 iOS UITabBar 的 tap/pan 分离）；拖动中 `pointermove` 持续 `preventDefault()`，不让页面跟着滚。
- 松手切到的页签 = 手指最后所在的页签；拖动结束在捕获阶段吞掉 `click`，不会误触按钮切页。
- 旧 WebView 无 `PointerEvent` 时回退到 `touchstart/touchmove/touchend`，逻辑与 pointer 一致。

**液态玻璃重做（iOS 26 风格，不是原来那种「半透明 + 一层模糊」）**
- 底栏本体：`backdrop-filter:blur(34px) saturate(230%) brightness(1.12)`，底色降到 `.055/.02`（深色 `.05/.015`）——足够透，底下的卡片文字/色块能透出来。
- 边缘镜面（rim light）：`conic-gradient` 沿圆周的 1px 渐变描边（`::before`，用 `mask-composite` 只留边框）+ 多重 `inset box-shadow`：顶部冷白高光、底部蓝紫反光、左右冷暖色散（模拟玻璃边缘折射色带）。
- 动态镜面高光（`::after`）：`radial-gradient` 光斑跟随手指位置（CSS 变量 `--gl-x/--gl-y`，拖动和按下时都会更新），叠加斜向高光带与蓝/粉双色光斑；拖动时 `opacity` 提升到 1。
- 胶囊：背景 `.10→.04` 渐变 + `blur(14px) saturate(210%) brightness(1.1)` + 1px 内发光描边 + 上下双色内阴影；松手弹性动画改成压扁回弹（`scale(1.10,.98) → scale(.90,1.10) → scale(1.05,.96) → scale(1,1)`，0.52s `cubic-bezier(.22,1.4,.36,1)`）。
- 已知限制：Chromium WebView 的 `backdrop-filter` 不接受 `url()`，所以「真实折射位移」用边缘色带 + 镜面高光来模拟，没走 SVG 滤镜。

## [1.4.9] - 2026-12-17

### 修复

**底栏豆腐块可在三个按钮上拖动（借鉴 iOS 底栏交互）**
之前 `pointerdown` 里有一句 `if (ev.target.closest("button")) return;`，把三个导航按钮上的按压全拦掉了，而整个底栏几乎全是按钮——所以手指按哪都起不了拖。现在：
- `pointerdown` 落在底栏任意位置（含按钮上）都进入手势，**移动超过 6px 才判定为拖动**并锁定胶囊（`transition:none`、`dragging` 放大）；没移动就是普通点按，照常走 `button.onclick` 切页。
- 拖动过程中 `follow(x)` 让胶囊跟随手指、经过的页签 `data-hot="1"` 高亮；松手选最近页签并弹回（`bounce` 回弹动画，0.48s `cubic-bezier(.34,1.56,.64,1)`）。
- 拖动结束在捕获阶段吞掉 `click`，防止松手误触切页。
- 兼容旧 WebView：无 `window.PointerEvent` 时用 `touchstart/touchmove/touchend` 同一套逻辑。

**液态玻璃透明度改成 5 级**
`html[data-glass="on"] .tabbar` 背景从 `.12/.07` 降到 `.06/.05`（深色 `.05/.04`），`backdrop-filter:blur(28px) saturate(200%)` 保留；选中胶囊背景 `.22` → `.06`，更接近透明果冻。

**开关 / 推荐档关不掉**
（同 1.4.8 的 `xcamctl webui toggle`/`recommend` 后台 apply 路径；1.4.9 起前端 toggle 成功后会 2.5s 静默刷新对齐真实状态，若后端没写成功会按 `@XERR` 回滚开关位，不再出现「显示关了但内存里还是开」的假象。）

## [1.4.8] - 2026-12-17

### 修复

**相机包名不再显示成一条杠**
1.4.7 的 `xc_stock_camera_pkgs` 只试了四个固定包名（`com.android.camera`、`com.miui.camera`、`com.xiaomi.camera`、`com.android.camera2`），ROM 上如果系统相机包名不在其中就会整段探测失败。这一版在 `xc_cam_pkg_version` 末尾加了兜底：固定候选全不在时，用 `pm list packages` 抓所有含 `camera` 的包（排除 GCam/第三方）逐个取版本；WebUI 的 `state` 里再加一层：`xc_cam_pkg_version` 仍为空时直接用 `pm list packages | grep -i camera` 取第一个包名。同时给相机包和 HAL 指纹加了 10 分钟缓存（`run/.camcache`、`run/.halcache`），避免每次刷新状态都重跑 `dumpsys` / `sha256`。

**底栏胶囊拖动改为整条底栏都能起拖**
之前 pointerdown 只绑在 `.tab-ink` 胶囊本身上，胶囊只有选中按钮那么宽，手指很容易点到旁边的按钮或空白，拖动就失灵了。现在 pointerdown 绑在整个 `.tabbar` 上：点按按钮仍由 button 自己的 onclick 处理切页，在底栏任何位置按住拖动都能拖胶囊；移动超过 6px 才算拖动，跟手移动并高亮经过的页签，松手切到对应页。旧 WebView 没有 Pointer Events 时自动退回 touch 事件（touchstart/touchmove/touchend），并且底栏 `touchAction:none` 防止页面跟着滚。

**液态玻璃改回能生效的高斯模糊**
1.4.6 把 `url(#glass-refract)` 写进了 `backdrop-filter` 链里（`backdrop-filter:url(...) blur(34px)`），Chromium WebView 遇到 `url()` 滤镜组合会整条属性失效，结果底栏既没有模糊也不够透。这一版改回纯 CSS `backdrop-filter:blur(28px) saturate(200%)`，折射高光挪到 `.tabbar::after` 的斜向渐变上（`mix-blend-mode:screen`），背景透明度也从 20%/14% 降到 12%/7%（浅色）、9%/4%（深色），底栏内选中胶囊同样加 `blur(12px)`。

**开关点下去不再卡**
在开关补救之外，把 `state` 里两处最耗时的计算做了缓存（相机包检测和 HAL 指纹）；之前每次 `quietRefresh` 都会重跑 `dumpsys package` 4 次 + 至少 3 个相机库的 `sha256`，旧包在每次切换后 2.5 秒又会触发一次全量 state，页面看起来就是「卡一阵」才对上。配合 1.4.7 的后台 apply（`xc_webui_bg_apply` 子 shell 跑完整 apply），前端 toggle 的请求本身现在只写一行配置就立刻返回。

## [1.4.7] - 2026-12-16

### 修复

**开关、档位和推荐档切换不再卡顿**
以前在页面上点一下开关，界面会先显示一行提示，然后卡住几秒，开关状态才跳过去。原因是前端每次改动都同步调用完整的 `apply` 流程写入 thermal、改配置、记账，一跑就是好几秒，前端超时还设成了 45～90 秒。现在 `xcamctl webui toggle|profile|recommend` 只先把配置落到 `applied.conf`，马上返回 `@XOK`，完整 apply 丢给后台子 shell 去跑（日志在 `run/webui-apply.log`）。前端在请求发出后就先把开关翻过去并置灰，2.5 秒后再静默同步一次真实状态，避免旧的 state 把学会的开关又打回原形。

**底栏指示胶囊不用长按了**
之前要长按约 380ms 震动一下才能拖动。现在 pointerdown 下来就能拖，移动超过 6px 才算拖动，松手时落在哪个页签就切到哪页；不拖直接点仍然照常切页。

**系统版本不再显示 V816**
HyperOS 3 上 `ro.miui.ui.version.name` 放的是 V816 这类代号而不是版本号，没法直接当系统版本显示。现在改用 `xc_os_version` 判断，只认数字、`OS` 前缀或 `V` 前缀的版本号，不认识的就不显示。

**相机包名检测补全**
HyperOS 3 的相机包是 `com.xiaomi.camera`，原有的检测路径拿不到包名，界面上会显示成横杠。现在补上了 `com.xiaomi.camera` 和 `pm list packages` 兜底。

### 新增

**设置 → 帮助 → 使用方法**
设置页新增一张「帮助」卡，点「使用方法」展开，按顺序列出四步：① 启用 → ② 选档位或开关 → ③ 等生效 → ④ 出问题再停用并回滚。「模块」卡里的启用/停用按钮也补了一句说明，写清「启用只解 disable 标记、不动相机文件」和「平时只关开关就够，不必回滚」。

**WebUI 与 action.sh 状态同步**
两边现在读同一份状态源：开关状态读 `run/applied.conf`，档位读 `run/state`。action.sh 新增一行「档位」，显示当前应用的档位；「本机建议」一节会显示同一个 `xc_best_profile` 档位名，并提示当前已经是推荐档还是推荐档可以直接套用。之前 action.sh 的推荐行只判断 7 个 `ENABLE_*` 开关，套推荐档后仍显示「建议」，这一轮也一并修掉了。

## [1.4.6] - 2026-12-16

### 新增

液态玻璃底栏加折射：SVG feDisplacementMap 位移滤镜（不支持时自动退回普通 blur），并叠加顶部高光 / 底部暗角的透镜感。

## [1.4.5] - 2026-12-16

### 新增

底栏当前页指示器改成与底栏同材质的玻璃胶囊，长按震动后可拖到其它页签松手切换。
推荐档位「开/关」会同步写 ENABLE_* 开关，action.sh 的「本机建议」不再一直显示〔建议〕。

### 修复

首页三块快捷砖换内联 SVG 图标（原有 emoji 在 WebUI 字体里显示成豆腐块）。
使用推荐档/开关时不再被 busy 拦截、不再淡出整页；操作后只做一次静默刷新。
卡片背景改半透明 + backdrop-filter 模糊，body 加柔和渐变光斑；页面/卡片/按钮统一入场与按压动效。
相机包名检测补 com.xiaomi.camera 及 pm list 兜底。
液态玻璃更透明（linear-gradient 20%/14%、blur 34px saturate 210%），默认仍关。

## [1.4.3] - 2026-12-16

### 新增

配置页新增「夜景多帧 / 降噪」：多帧帧数 mergenumber（1~4）、亮降噪 y_nr_level（0~5）、作用范围（全部/主摄/超广角/长焦/前置），走 xcamctl night-tune。
`xcamctl webui tune <帧数|-> <降噪|-> <范围>`；state 回显 nm/nr/ns。

### 修改

首页加 hero 卡（相机插画 + 机型副标题）和三块快捷状态砖（档位 / 风险 / 运行）。
液态玻璃只作用于悬浮底栏，不再给卡片套玻璃。
前端命令优先走 /data/adb/modules/xcam_no_slack/system/bin/xcamctl；xc_gp 的 getprop 改为绝对路径探测。
补上紧凑模式开关与刷新状态按钮（上包 HTML 里缺元素，初始化抛错导致开关点不动）。

## [1.4.2] - 2026-12-16

### 新增

WebUI 改成三页：首页（设备/相机/状态）、配置（本机推荐、风险等级、15 个选项开关、档位）、
设置（主题风格、悬浮底栏、液态玻璃、诊断包、启用/停用、关于）。

配置页每个开关标清生效时机（立即生效 / 重启后生效）；档位带「需 file」「需 lib」标记。
设置页新增紧凑模式（缩小卡片间距与行高）与刷新状态按钮；关于里补模块 ID 与作者。

`xcamctl webui` 新增 `risk safe|file|lib`、`recommend on|off`、`diag`；`state` 增加 device/android/miui/soc/campkg/camver/hal，
`switch` 和 `profile_item` 各多一段生效时机/风险等级。`toggle` 只对增强档和 PROPS/XML/LIB 重新 apply。
白名单扩到 15 键，仍排除总开关 ENABLE。

### 修改

底栏改成 LSPosed 风格的选中指示胶囊（左右滑动跟随选中项，按下有缩放与染色反馈）；去掉长按拖动底栏。
液态玻璃重做：按 miuix 玻璃规格（20px 模糊叠加层、浅色 6% / 深色 12% 染色指示器）。
按钮超时分级：读状态 8 秒、配置操作 45 秒、启用/停用 90 秒，不再被 8 秒一刀切截断。

### 修复

去掉总开关；修复 WebUI 整页卡在「读取中…」、底栏和开关点了无反应的问题（脚本里 `html` 变量在初始化后才声明，启动即抛错）。
修复设备信息（机型 / 芯片 / 平台 / 代号）在 WebUI 环境取不到时全空：属性读取加 build.prop 兜底。
修复打开开关后状态信息不刷新、生成诊断包超时：配置类操作不再被 8 秒超时中断。

test/test-webui.sh 与 test/test-subcommands.sh 调 xcamctl 时加 </dev/null：Git Bash 下子 shell 继承控制台 stdin 会阻塞，导致门禁一直不返回。

## [1.4.1] - 2026-12-16

### 新增

`webroot/index.html` 网页界面：总开关、7 个增强档开关、档位选择、启用 / 停用，
不用记命令。KernelSU / APatch 在模块卡片上直接点开；Magisk 用 KSUWebUI 这类壳打开同一个页面。

`xcamctl webui <动作>`（`state` / `toggle` / `profile` / `enable` / `disable`）作为页面唯一的后端，
输出 `@XKV key<TAB>value` 机器格式；开关名、档位名都在后端查白名单，页面传不进任意字符串。

新增门禁 `test/test-webui.sh` 并接入 `test/run-gates.ps1`（「WebUI」），覆盖页面入包、
协议不被脏数据撑破、白名单拦截、toggle 真能改到配置。

### 修改

`module.prop` 版本改为 v1.4.1（versionCode 11401）；`update.json` 同步。

README 加「7.5 网页界面（WebUI）」一节与目录结构里的 `webroot/`。

### 修复

包名改成纯 ASCII 的 `xcam-vX.Y.Z.zip`：GitHub Release 附件名里的中文会被丢掉，
`update.json` 的 zipUrl 会 404；README 与 `tools/release.ps1` 同步。

### 交付

```
xcam-v1.4.1.zip
```

---

## [1.4.0] - 2026-12-15

### 新增

模块根目录新增 `update.json`，`module.prop` 新增 `updateJson` 指向它，管理器里可检查更新并一键下载安装。

新增 `tools/release.ps1`：读 `module.prop` 的版本号，同步 `update.json`、出包、打 tag、建 Release、推送。

新增门禁 `test/check-update-json.ps1` 并接入 `test/run-gates.ps1`（「更新链路」），核对 `update.json` 与 `module.prop` 的版本、`versionCode`、`zipUrl` 一致。

### 修改

`module.prop` 版本改为 v1.4.0（versionCode 11400）。

README 安装段补管理器内检查更新的说明；Release 附件名与打包名统一为 `相机不摆烂-vX.Y.Z.zip`。

### 修复

无。

### 交付

```
相机不摆烂-v1.4.0.zip
```

---
## [1.3.0] - 2026-12-09

### 新增

每个档位带证据等级（`verified` / `inferred` / `unverified`），输出时与档位名一并显示，33 个档位登记在 `config/evidence-tiers.list`。

新增 `xcamctl evidence`：列出全部档位、查看单档、修改等级，依据写入 `profiles/<档位>/evidence`。

`xcamctl apply` 在等级低于门槛时多给一行等级、依据与升级命令。

### 修改

`config/night-floors.list` 新增 `self` 推导行；`system/bin/xcamctl` 整理 `fuse)` 分发缩进。

### 修复

修正 `test/audit-commands.sh` 的子命令漏判、`xc_evidence_apply` 的参数吞掉与返回码污染、`xc_evidence_from_file` 的等级读空。

### 交付

```
相机不摆烂-v1.3.0.zip
```

---
## [1.2.3] - 2026-12-09

### 修复

`service.sh` 判断"要不要生成配置叠加层"时只看了一个目录。循环写成 `for _d in /vendor/etc/camera /odm/etc/camera` 但末尾放了个无条件 `break`，第一轮跑完就退出，所以 `/odm/etc/camera` 从来没被检查过。相机配置只放在 `/odm` 的机型（部分联发科、部分定制 ROM）会被判成"不需要叠加层"，overlay 一次都不生成，于是 `file|` 条目以为已经生效、实际从未落地。改成两处都判：任一目录存在且不可写、且当前档位含 `file|` 条目，就生成。

---

## [1.2.2] - 2026-10-28

### 改进

`system/bin/xcamd`（384,200 字节）不再打包。它是 Rust 写的并行参考实现，但从未接进模块调用链（`system/bin/*.sh`、`service.sh`、`action.sh` 里零引用），v1.2.1 已删掉无人读取的 `USE_RUST_CORE` 开关，二进制留在包里纯属占体积。`rust/` 源码保留，可用 `rust/build-android.ps1` 自行交叉编译。

`run/applied.conf`（模块写到用户机器上的运行时配置）重写了注释：四个专用档位按「降开销 / 抬高算力 / 看画面参数」分组，每个键加了中文名与白话说明（如 `ENABLE_PROPS` = 第一层·属性注入：只写内存，重启还原），不懂英文也能看懂每一项管什么。

`xcamctl check` 第 3.5 步对改不了成像策略的机器（联发科/三星）多说了「那该开哪个档」：联发科可以开 `mtk-liveview` 叠取景参数；`night-multiframe` / `fast-camera` / `video-stable` 别开——它们改 CamX 参数表，这类机器改不了，开了纯空转。

### 修复

未找到系统相机时的提示以前带 ❌ 且语气肯定，会让装 GCam 的用户以为出事了。改成中性说明「装了第三方相机属正常，属性注入不依赖它」。

---

## [1.2.1] - 2026-10-28

### 修复

`action.sh` 在真机上会打印一行 `sh: bad number`：`case "${_fc:-0}"` 里 `${_fc:-0}` 只在展开时补默认值、不写回变量，`run/fuse.count` 是空文件时 `_fc` 仍是空串，下一行 `[ "" -gt 0 ]` 就报错。改成 `case "$_fc"` 后空值会真正落到 `_fc=0`。

`xcamctl status` 的冲突检测在真机上会误报「⚠ 发现 1 处需注意」，而 `xcamctl check` 同一步显示「✅ 未发现」。根因是计数用了 `grep -cE '^(module|prop)\|'`：POSIX ERE 里 `\|` 属未定义行为，toybox grep 会把它解析出空分支，导致任何一行都算命中（GNU grep 本地复现不出）。改成 `awk -F'|' '$1=="module"||$1=="prop"'` 按字段判类型，不再依赖转义语义。

`xcamctl check` 第 3.3 步原来用 `for _row in $(xc_detect_conflicts)` 遍历，会按空格分词，描述里带空格的行会被拆断。改成 `while IFS='|' read -r` 配合 heredoc，不产生子 shell、也不分词。

### 改进

`xcam_apply.sh` 的 `key=value` 覆盖不再把「原值本来就等于目标值」算作生效一条。fast-camera 档有四个日志键（`logPerfInfoMask` / `logInfoMask` / `logWarningMask` / `overrideLogLevels`）原厂就是目标值，以前每次都报「生效」，现在是「已是目标值，跳过」并注明原厂即此值 —— 免得让人以为动过什么。

`perf-thermal` 与 `video-stable` 两个档位的 thermal 配置匹配模式 `thermal-engine-camera*.conf` 改不到 `thermal-engine-sdm845-camera.conf`（型号夹在中间），形同空转。改成 `thermal-engine-*camera*.conf`。

thermal 配置如果是二进制而不是文本，以前会被当成「已达标，未改」——这句话是假的。现在识别出二进制后明确报「thermal 配置是二进制（非文本），本档对它无效」。

### 新增

`xcamctl morpho` 直接读出这台机器 Morpho 低光配置的当前值：每颗摄像头、每档 ISO 的帧数、亮降噪、彩降噪、锐化、亮噪点。改之前先看，不用猜。没有 Morpho 配置的机器（比如 MTK 机型）会说明原因，不是静默返回空。

`xcamctl diff` 对比模块到底改了什么：属性列出「记录的原值 → 现在的值」，文件列出备份与当前的实际差异行。`xcamctl diff <时间戳>` 可以回看某一次 apply 改了什么。


---

## [1.2.0] - 2026-10-28

### 清理

删掉三样被误当成功能的东西：`system/bin/webui/index.html`（v1.1.1 起 WebUI 已废弃，文件一直白躺在包里）、`system/bin/xcamweb` 的 `status` / `profiles` / `apply` / `toggle` / `verify` 五个 CGI 接口（全仓零调用方，只有 WebUI 时代的前端用过；连同 `valid_profile_name` / `valid_toggle_name` / `xcamd_available` 三个只服务它们的校验函数一起删，`xcamweb` 从 629 行降到 380 行）、`USE_RUST_CORE` 开关（从来没有一行脚本读它，Rust 核心从未接进调用链）。

### 修复

`ENABLE_AUTO_CHECK` 之前是个空开关：`service.sh` 开机无条件执行 apply，不读这个键，填 `false` 也拦不住。现在真的读了 —— 关掉后开机不再自动套用档位，需要手动 `xcamctl apply`。

### 改进

`config/xcam.conf` 整份重写：19 个键按功能分组（总开关 / 风险等级 / 功能层 / 增强档 / 监控 / 安全阀 / 日志），每个键统一写「好处 / 代价 / 关掉后」，并逐个标注生效时机（`xcamctl apply` 一下立刻改 / 下一条命令就生效 / 改完要重启）。修掉两处错误引导：原来推荐「抓日志用 `xcamweb logs`」是敲不出来的命令（`xcamweb` 不在 PATH），改为 `xcamctl diag`；总开关原写「等价 `xcamctl enable` / `disable`」不准确，`disable` 会额外触发回滚，已在注释里分开说明。

`action.sh` 的「本模块只做两件事：降低 HAL 日志与转储开销、诊断留证」写在增强档出现之前，与紧接着列出的七个增强档自相矛盾，改为「降 HAL 日志与转储开销、抬高 CPU 降频点、取景叠加参数、诊断留证」。

`module.prop` 的 `description` 写「五档可开」，实际是七个增强档，改正。

### 文档

两份 README 合并：`README.md` 留正文，`project-docs/README.md` 从 780 行改成 18 行指路页（此前两份只有 14 行差异，改一处要改两遍）。档位表补上 6 个专用档位（`fast-camera` / `night-multiframe` / `video-stable` / `perf-thread` / `perf-thermal` / `mtk-liveview`），目录树去掉已删的 `webui/`。

`docs/INSTALL-OUTPUT-PREVIEW.txt` 重新生成：旧版停在 v1.0.1 时代（89 行），缺 v1.1.5~v1.1.8 新增的「这台机器可以开什么」区块。

`tools/sim-device.sh` 的注释纠正一个反向归因：原写「实测光搭环境就要 9 秒，而命令本身只要 0.3 秒」，实测正好反过来 —— 搭环境约 1.8 秒，`xcamctl status` 要 9.4 秒。

### 门禁

`test/output-correctness.sh` 补两处缺口：增强档断言从「六项」改为「七项」（`action.sh` 实际列七项）、默认关检查列表补上漏掉的 `ENABLE_VIDEO_STABLE`。

`test/verify-zip.ps1` 删掉 `USE_RUST_CORE` 与三个校验函数的断言（对象已不存在），注释同步改写。

---

## [1.1.8] - 2026-10-28

新增

`xcamctl check` 第 3.4 步加反向核对：按命名模式（含 `log` / `dump` / `trace`，排除 `Logical`）扫一遍本机配置，报出清单没收录的日志类键。厂商在不同机型上会换键名，静态清单收不全。

`config/camx-log-keys.list` 从 13 个键补到 17 个（`chiLogWarningMask`、`customLogNumber`、`offlineLogNumber`、`xiaomiBinLogNumber`），并新增 `number` 类别。

`KEYS.md` 补 6.7，列出两台真机原厂文件里未收录的日志类键及取值。

---

## [1.1.7] - 2026-10-28

改进

17 个 CamX 日志键从 `profiles/device-dada/` 移到 `profiles/soc-qcom-8elite/`。该世代档覆盖小米 15（dada）、小米 15 Pro（haotian）、K80 Pro（miro），一份配置三台生效；此前只有小米 15 吃得到。依据是两台真机采集的日志类键取值一致。

`profiles/device-dada/overrides.list` 不再放配置，只留机型说明、迁移原因与三代继承关系。

新增

`KEYS.md` 第五章补小米 15 Pro 实测数据（5.8 节）：与小米 15 同平台（sun / SM8750），原厂 `/odm/etc/camera/camxoverridesettings.txt` 有 293 个键，比小米 15 多 24 个、少 18 个；日志类键只有六处不同，其余 11 个取值完全一致。

---

## [1.1.6] - 2026-10-28

新增

`xcamctl check` 增加第 3.4 步「CamX 日志键来源」。逐个核对 `config/camx-log-keys.list` 里 13 个日志类键在本机 `camxoverridesettings.txt` 中写了什么，报出「已写」（附原厂值）或「走默认」，末尾统计两类各多少个并列出走默认的键名。做这一步是因为档位原来是按「原厂文件里写了哪些键」挑的，天然漏掉原厂压根没写的键——没写不等于不存在，CamX 会给它内置默认值，而默认值往往是最啰嗦的那一档。小米 15 就是例子：287 个原厂键里没有 `overrideLogLevels`，chi-cdk 于是走默认 `0x1F`，即 error / warn / config / info / dump 五级全开。MTK 等不走 CamX 的平台没有这个文件，直接说明后跳过，不计入问题数。

小米 15 档位补 `overrideLogLevels=0x1`（vendor 与 odm 各一行）。依据是同为高通平台的小米 MIX 2S 原厂文件里写的就是这个值——厂商自己在老机型上把 chi-cdk 日志等级压到只留 error，说明它是安全档位。这一条此前遗漏，因为筛选只看原厂写了的键。

改进

日志键清单单独成表（`config/camx-log-keys.list`），以后按机型扩充不用改代码。默认值没有依据的键一律标「未知」，不填数字。

`test/run-tests.sh` 增加第 10 节，检查该清单的格式：每行四段、键名是裸 `<VariableName>` 不带属性前缀、类别取值限于 `mask` / `switch` / `level`、键名不重复。

---

## [1.1.5] - 2026-10-28

改进

小米 15（`dada`）档位补上日志开销项。真机采集到的原厂配置显示，这台机器的日志开关全写在 `/odm/etc/camera/camxoverridesettings.txt` 里且基本全开：`logInfoMask=0x6C5029A` 按位表解出 11 个模块 info 全开，`chiLogInfoMask=0xF03FFF`、`chiLogTraceMask=0x3FFF`、`traceGroupsEnable=0x10000000000104C2`，三种日志通道（文本／自定义／小米二进制）全开，3A 调试数据一族全 TRUE，`debugDataSizeAWB` 给到 250000。此前父档的日志项全走属性形式，而这台机器的 4100 余条属性里那些键一条都不存在，`prop-if-exists` 逐条跳过，等于没有生效。`profiles/device-dada/overrides.list` 改为直接压文件，新增 13 条默认生效的文件键，连同三个调试缓冲共 16 个键、32 条 `file|` 行（vendor 与 odm 各写一份）。四个语义没有公开依据的键（`chiLogInfoMask`、`chiLogTraceMask`、`traceGroupsEnable`、`enableXiaomiBinLogging`）留作注释，需要时逐个手动开。

修掉一条格式错误的注释。该档原有的 `# file|/vendor/etc/camera/camxoverridesettings.txt|overrideEnableMFNR|1` 只有 3 段，而生效行必须是 4 段（目录、文件名、键、值），按原样启用会被 `xcam_apply.sh` 判为字段数不符而跳过。

档位头注释里「四台测试机里提升空间最小、不做调参」的判断作废。依据是实测：这台机器的日志开销是四台里最大的，而原有档位对它的日志项覆盖为零。

---

## [1.1.4] - 2026-10-27

改进

注释与说明文字重写。脚本、档位文件与配置表里的说明原来带着明显的写作腔：先用一两句铺动机再给结论、括号里插话、拿「这里」「本段」指代、用 ⚠/★/✅ 当标题。全仓 87 个 sh/ps1/list/conf 文件的注释行从 5198 降到 3470，总行数 15928 → 14028。删掉的是修辞，实测数值、字段名、判定依据与踩过的坑原样保留。

档位与配置表统一格式：文件头三行交代这是什么、管什么、怎么生效；分组用 `# ---------- 名称 ----------`；每项上方一行「原值→新值: 为什么」。`profiles/` 17 个档与 `config/` 7 张表按此重排，数据行逐字未动——重排后用 `git show HEAD:<文件>` 逐条比对非注释行，21 个文件全部一致。

世代档模板与生成器同步改造。`tools/profile-templates/` 五个模板、`tools/generate-profiles.ps1` 的头部拼装与世代说明统一成同一格式，重新生成 15 个世代档不会把注释冲回旧样式。

文档去重：README 988 → 780 行，STATE 575 → 345 行。去掉重复的小节、目录块与过程流水账，事实表格与判定依据全部保留。

两条断言改为查结构而不是查措辞：每个增强档开关上方必须有注释（按行查，不再要求出现固定串「键名 ——」），收益描述接受「好处/收益」两种写法。文案调整不再误报。

---

## [1.1.3] - 2026-10-26

新增

`xcamctl tuning`：联发科 tuning 参数表的体检命令。扫本机 `/vendor|/odm|/system` 下的 `crossbuild/DataSet/SQLiteModule`，报告 `ISP_param.db` 与四套 3A 参数库（AWB/AE/AF/tone）的路径、大小、修改时间和 SQLite 魔数。只读，不改任何文件。

分辨率要注意的是修改时间：`ISP_param.db` 多是机型上市期冻结的，3A 四库却常被 OTA 更新，两者的时间差就是厂商后期调过什么的直接证据。参数表能读不能改的原因（值按本机镜头标定、写回要过 dm-verity）在输出里一并说明。

修复

联发科平台的画质说明用了错误理由。此前多处在界面上写「联发科 tuning 参数表闭源/加密，改不了噪点、影调与色彩」，实际情况是这些参数表为明文 SQLite 数据库：`/vendor/bin/crossbuild/DataSet/SQLiteModule/db/tuning_DB/<sensor>/<平台>/ISP_param.db` 里 121 个 ISP 模块全部可解析，CCM（9 参数 × 5 色温档）、LSC（15×15×4 通道）、3D LUT（9³ 与 17³ 两组）、COLOR 参数都已解出，另四个 3A 库（AWB/AE/AF/tone）的锚点也是明文。

改不了的真实原因是另外三条：参数表只描述「参数是什么」、算法在 `lib3a.*.so` 里；数值按本机 sensor 与镜头标定，换硬件即失效；写回 `/vendor` 要过 dm-verity。界面文案统一改成「能读不能改」，涉及操作按钮、安装界面、`xcamctl status` / `check`、`xcam-night`、机型注册表 3 台联发科机型、`config/xcam.conf` 与 `config/night-floors.list`，共 12 处。

改进

验证包改为门禁内部产物。不再发给用户刷机、不再回传报告，日常验证全在本地门禁完成（用真机回传数据模拟跑）。「验证包结构」这道门在包不存在或比源码旧时会自己调 `tools/build-verify.ps1` 重建，不需要人工先跑。

注释按 CODE-STYLE 规范清理 10 处：「为什么需要」「背景是」这类开场改成第一句给结论，重复的同一段说明去掉一处。

---

## [1.1.2] - 2026-10-26

改进

正式包不再附带 `tools/`。里面 19 个文件（压缩后 48.7 KB，占整包近一成）全是 PC 端脚本——pwsh 出包、python 拆固件、7z 解包，刷进手机一次也跑不起来，模块运行时对它的引用为零。源码树里保留，出包与分析照旧在仓库里做。同步去掉包结构自检里「世代档生成器必须在包内」那条断言。

运行日志加上限。`run/xcam.log` 以前只追加、从不截断，刷机加调试一天能写出几 MB，全落在 `/data` 上。现在超过 256 KB 自动截成最近 200 行：刚发生的现场留着，远古记录清掉。备份那边本来就有「保留 N 份」的策略，日志这次补齐。

统一验证包里同样不再带 `tools/` 与 `docs/`。

门禁提速：模拟设备搭环境从「逐个文件 ln」改成 `cp -al` 批量硬链。以前一台机器要 100 多次 fork（Git Bash 一次约 90 ms），实测光搭环境 9 秒、而命令本身只要 0.3 秒；几个门对同一台机器反复搭环境，时间全耗在这里。改完搭环境降到 1.3 秒。

单独跑该门时的实测：sensor 手工表 653 → 136 秒、子命令冒烟 445 → 98 秒、机型显示 494 → 190 秒、验证包结构 497 → 155 秒，断言数一个没少。全量门禁（22 道、并发 4）从优化前的 856~938 秒降到 640~870 秒（同机多次实测，负载影响大）；四核跑四道重门时 CPU 是主要瓶颈，所以整体提升不如单门明显。

---

## [1.1.1] - 2026-10-26

修复

同一台机器在不同界面显示成两种名字。真机上 `ro.product.model` 是 22041216C、M098FE 这种内部编号，用户认不出是哪台机器，该显示的是 `ro.product.marketname`（Redmi Note 11T Pro）。此前只有 `xcamctl status` 修过，`action.sh`、`customize.sh` 安装界面、`xcam-night`、`xcamctl check`、`xcamctl gcam`、`xcam-fw`、`xcam-iso`、`xcam-libs`、`xcam-scan` 的报告头、KernelSU 网页首页还各自拼 brand + model，于是同一台机器换个界面就换个名字，还会出现「Xiaomi Xiaomi MIX 2S」这种品牌重复。现在统一走 `xc_model_display`：优先市场名，没有市场名的机型才退回 brand + model。

`xcam-night` 里两处 `|| getprop` 兜底其实无效。getprop 读不到属性时退出码仍然是 0，`||` 永远不会触发，机型行可能吐一个空值。改成先取值再判空。

改进

新增第 21 道门禁「机型显示」：四台 fixture 各跑 status / check / action / night 四个界面，核对每个界面都显示市场名、不出现内部编号、不出现品牌重复；另有一台故意没有 marketname 的 fixture 专测回退分支，再加源码扫描防止以后有人又写回 brand + model 的拼接。

`xcamweb` 删掉 227 行死代码：`identify`、`detect-hints`、`matrix`、`consent` 四组命令是给已废弃的网页版界面用的，现在没有任何调用方。`selftest` 与 `logs` 保留——抓日志时会自动跑一次自检。

相机库文件名清单不再两边各写一份。`xcam-libs` 与 `xcam-scan` 原来各有一份 `lib_patterns`，已经悄悄漂移（前者多 `libAlgo*`、`libdepth*`），同一个问题两个工具给出不同答案。合并到 `xcam_common.sh` 的 `xc_cam_lib_patterns`，以后只改一处。

模块包不再附带 `docs/`（MIX 2S 的 morpho 参考 xml 与安装预览文本，模块代码零引用，约 55 KB）。源码树里保留，`test/morpho-fields.sh` 仍然要用它。

文档里过期的门禁数字全部对齐：脚本注释里的「18 道」、README/STATE 里的「19 道门禁」改为 22 道；「并行后压到一分钟级」这句与实测不符（22 道门本机并行实测 820~860 秒、串行基准约 640 秒）已删掉。

`verify-zip` 包结构自检接进构建流程，并修好其中三条失效断言。它此前不在任何流程里，于是「安全档含 perf.mode」「进取档含相机管线性能档位」「写明了过热会让处理管线降频」这三条早就随档位重写而失效，谁偶尔跑一次都报假失败——没人跑的检查等于没有检查。现在 `build.ps1` 打完包自动跑它，不过就停；三条断言改成按结构判断（性能提示项在进取档、正文提到过发热代价），不再依赖会漂移的措辞。

---

## [1.1.0] - 2026-10-26

新增

录像稳定档（video-stable）。针对长时间录像把 CPU 降频点抬得更晚更平缓，并关掉录像期间的帧率日志，解决录到几分钟后掉帧、对焦发飘。与拍照用的 perf-thermal 分开，两个同时开时取较大的那个，不叠加。

外接设备识别。USB 摄像头在 Camera2 里也会占一个编号，此前被算成本机前置，摄像头数量报多。现在按画面朝向标成外接，不参与计数与角色判定。

sensor 型号识别的第二个来源。REDMI K100 Pro Max 这类新机型不再写型号名，改存 0x9B 这样的十六进制代号；小米早期的 MIX 2S 则用不带 vendor 的键名，型号还带 Sony_、Samsung_、OV_ 厂商前缀与 _I 后缀。两种写法现在都认，前缀后缀自动剥掉。

REDMI K100 Pro Max（songyuan，骁龙 8 至尊版 Gen 5）加入支持，建立专属档位。

修复

sensor 型号覆盖率的判断会误报。此前拿型号清单的条数直接比摄像头数量，凡是靠尺寸反推出来的型号都不算数，导致明明三颗全识别到了还提示有两颗识别不出。改成逐颗核对，任一种来源给出型号就算识别到。

提示里的档位路径少了个前缀。写着 profiles/qcom-8elite-gen5/overrides.list，磁盘上实际叫 soc-qcom-8elite-gen5，照着找找不到文件。

改进

管理器界面把档位说明合并到同一行，五个建议档位不再占十行。

---

## [1.0.9] - 2026-10-26

新增

镜头暗角自检（xcamctl vignette）。拍一张纯白画面，算出中心与四角的亮度比，和出厂标定的 3.0 对照，判断镜头、保护玻璃与装配是否正常。

修复

暗角判据的方向写反了。此前算的是四角除以中心，得到 0.3 左右的小数，于是每台机器都被判成矫正过度。改为中心除以四角，正常值落在 3.0 附近。

改进

暗角自检的图片分析与判断都在手机上完成，不需要联网，也不需要上传照片。

---

## [1.0.8] - 2026-10-26

新增

联发科机型上 sensor 型号现在能识别了。小米在系统里留了一份「角色=型号」的清单，写明主摄、超广角、长焦、微距、前置各对应哪颗，模块读这份清单，不再依赖厂商日志。此前联发科平台两万行日志里搜不到任何型号，只能显示识别不出。

联发科 3A 库自带的日志开关与调试转储开关，已加入快拍档。键名从相机库的二进制里逐个挖出，确认过每个键在哪个库里。关掉它们省的是日志拼接与写盘，不动成像参数。

设备支持表补上 REDMI K60 Ultra（corot，天玑 9200+）。

修复

天玑 9200 的芯片名少了个加号。K60 Ultra 用的是 9200+，此前统一显示成 9200。

改进

sensor 型号的来源按可信度排序：手工指定、厂商模块清单、厂商标定文件名、按底尺寸反推。前两级命中就不再往下猜。

---

## [1.0.7] - 2026-10-25

修复

纯逻辑自检脚本有十三项断言写错，长期报假失败。SoC 映射表的九项验证取值方式有误，取出来永远是空；XML 节点计数把根标签算了进去，永远多一；档位继承测试少建了一层目录，且没放开风险等级，file 类指令被默认拦掉；SoC 顺序检查命中的是注释行，把正确的顺序报成错的。全部改正，并接入常规自检。

打包结果的检查里有一条断言写死了上一版的介绍文字，介绍一改就报假失败，已改为不依赖具体文案的判断。

改进

安装包文件名不再带时间戳。此前每次打包都生成一个不同时间的同名包，久了分不清哪个过了验证。现在文件名只用模块名加版本号，重打包直接覆盖。

新增

自检体系增加一道纯逻辑检查，覆盖配置解析、XML 补丁、档位继承、SoC 映射表。

移除

无

---

## [1.0.6] - 2026-10-25

修复

相机自我保护此前没有生效。检测到相机启动失败时，本应累计失败次数并在连续三次后自动停用模块、回滚改动，但计数从未累加过，状态里显示的「熔断计数 0/3」也从未变过。现在每次应用档位后都会检查相机服务是否正常，异常才计入。

相机硬件能力曾显示错误。状态里的相机等级在多数机型上显示为未知，RAW 支持判断会把格式名当成能力名，相机数量在某些机型上数不出来。三项都已按实际的 dumpsys 格式重新解析。

相机包版本号解析有一处漏改，相邻字段会粘在一起。

xcamctl 的用法列表漏了四个子命令：version、libs、fw、night。它们能正常使用，但敲 xcamctl 看用法时看不到。

管理器与 xcam-night 里，相机包找不到时只输出一个空的「相机:」，现在会写明是没找到系统相机，并说明第三方相机拿不到厂商处理链。

档位列表里，night-multiframe 的说明显示成了自己的名字，已改正。

改进

档位列表把世代基底单独分组。此前 31 个档位混在一列里，其中 18 个只负责继承关系、本身没有任何指令，现在分开列出并写明不用手动开。

相机包检测的两份重复实现合并为一份。

新增

自动检查增加九项：用法列表与子命令是否一一对应、熔断四档行为是否正常、应用档位后是否真的做了健康检查、档位列表是否区分世代基底、档位说明是否重复自己的名字。

移除

无

---

## [1.0.5] - 2026-10-20

新增

安装完成后给出本机建议。刷完直接显示这台机器适合开哪几个档位、按收益排好序，每个档位附一句说明。

安装完成后列出不建议开启的档位。写明是哪个档位，以及不开的理由。

管理器操作按钮新增本机建议。显示建议档位的同时标出当前已开启还是仅建议，与安装时的判断一致。

新增 sensor 型号手工指定。输入 xcamctl sensor set 加相机编号与型号即可补上，用 sensor list 查看、sensor clear 清除。联发科机型的 dumpsys 不提供 sensor 型号，此前只能按底尺寸推测，现在可以填确定的型号。

改进

管理器输出新增本机建议，内容更完整，篇幅相应放宽。

sensor 型号判定改为三级来源。依次查手工指定、厂商调参表、底尺寸反推，三级都取不到时提示可以手工补。

项目文档按主题合并为十二份，内容无删减。

手机端目录结构说明按实际情况更正。

修复

在管理器里点击执行、或把输出重定向时，错误与警告不再被隐藏。此前这类情况只返回一个退出码，看不到失败原因。

sensor 型号手工表重复写入会丢失。此前连写两次后表内为空，已改为就地覆盖。

移除

无

---

## [1.0.4] - 2026-10-13

**定位**：操作按钮的可读性修正。

### 改变

- 操作按钮恢复平台能力说明：联发科能做什么、高通能做什么分开写清。
  此前一句"部分项需要诊断"太含糊，用户不知道到底该期待什么。
- 底部命令区与配置区分组标注，改单列不换行，窄屏下不再折成一团。
- 开关状态位改为固定列左对齐，不再依赖字体宽度 —— 等宽字体缺失时右对齐会错位。

---

## [1.0.3] - 2026-10-10

**定位**：界面补版本信息，清掉指不到文件的引用。

### 新增

- 操作按钮显示系统版本与安卓版本两行。反馈问题时把这两行贴出来就够定位，
  不用再追问机型。

### 修复

- 清除 5 处指向已移出模块的 md 文档的死引用（用户点开是空的）。
- `module.prop` 的 description 去掉失效链接。
- 开关块的括号起点对齐。

---

## [1.0.1] - 2026-10-08

**定位**：修掉一批静默失效与漏报，新增相机就绪耗时测量与提速档，清理代码与文档。

### 新增

- **`xcamctl boot [次数]`** —— 相机就绪耗时测量。分别测两段：
  App 启动（`am start -W`）与相机设备被占用（对比 `dumpsys` 前后变化，
  不依赖固定字段名，各 ROM 通用）。用来在改前改后比中位数，
  而不是凭感觉说"好像快了点"。
  它测不到快门键本身的可用时刻（那取决于 3A 收敛），输出里已说明。
  同一命令会先列出相机日志目录占用（MTK 的 `/data/vendor/cam_ulog` 一类），
  这类目录涨到几百 MB 后每次启动都要往里追加写，是实打实的 IO 负载。
  只报告不自动删 —— 那是用户数据。
- **`xcamctl pipeline [功能]`** —— 相机处理管线算法清单，数据来自出厂固件
  实测提取（`config/pipeline.list`）。按功能分类（多帧/降噪/夜景/解析力/HDR/
  防抖/3A/人像/辅助），并标出每一项模块能否影响其运行条件。
  用途是分清「算法本体」与「算法的运行条件」—— 前者模块碰不到。
- **档位 `fast-camera`** —— 快门就绪提速档，跨平台：
  - 保住 ZSL（零延迟快门）：`overrideDisableZSL=0`。这是"打开即可拍"
    背后的机制；厂商若为省电关了它，写回即可恢复。
  - 降低 HAL 日志与调试转储开销（均来自高通官方调试键名，见
    `project-docs/KEYS.md`）：日志掩码、进出/断言/DRQ/trace 日志、
    FPS 统计、`overrideLogLevels`（出厂常见 7，最高详细度）、
    `debugDataSize{AEC,AWB,AF}`、`tuningDumpDataSize{IFE,BPS,IPE}`、
    MTK 的 `log_level` 与 ulog/olog。
  - 可选（默认关闭，因为会改行为）：`disableAECconvergeDependency=TRUE`
    不等 AE 收敛就放行快门；`afFullsweep=0` 关掉对焦全行程扫描
    （全行程更可靠但明显更慢，直接拖长快门可点前的等待）。
- **`project-docs/KEYS.md`** —— 高通 CamX 覆盖键名册：日志类位掩码、
  调试转储缓冲、行为开关、以及明确不该碰的一类。
- **平台判定回归测试**（`test/test-platform.sh`，46 项）并接入打包门禁。
- **`xcamctl scan sysfs`** —— 相机内核节点实况（只读）。一次列出本机真实存在的：
  video4linux 与 media 设备、V4L2 子设备（由子设备名可看出有没有 OIS、
  闪光灯、几路 CSIPHY）、闪光灯 LED（`brightness` 可写、`max_current` 上限、
  `enable`）、相机内核模块参数（`debug_mdl`、`csiphy_dump` 一类开日志入口）、
  以及高通 debugfs 那一批错误恢复与 dump 节点（`cam_req_mgr`、`camera_ife`、
  `camera_cpas`、`camera_sync`、`camera_smmu`、`camera_cdm`、`camera_icp`、
  `camera_lrme`、`clk_dir_*`；老机型另有 `camera/logsync`、`msm_isp*`、`msm_cpp`）。
  目录内文件名随内核版本变，所以按目录枚举、不硬编码文件名。
  节点名逐条对过公开内核源码（CodeAurora camera / `techpack/camera` /
  老架构 `camera_v2`），不是推测。
  这个命令同时是「抬高曝光/增益上限」这个想法的实证结论：相机内核树里没有
  曝光 / 增益 / 帧率 / OIS 的 sysfs 节点，可写的高通节点只有错误恢复、时钟档位
  与 dump 开关；量产 user 版内核按 `arch/arm64/configs/vendor/debugfs.config`
  把 `CONFIG_DEBUG_FS` 关掉，所以 debugfs 那批只在 eng/userdebug 固件上出现。

### 修复

- **平台判定漏掉全部 `sdm*` 平台**：匹配模式只写了 `*sm*`，而 `sdm845` 里
  `s` 后面是 `d`，不存在 `sm` 子串 —— 骁龙 845/710/660 等机型整机被判成
  `unknown`，连带"画质可调性"报成"平台未识别"、档位退到 `platform-unknown`。
  已补上 `*sdm*` 与 `*canoe*` / `*kaanapali*`。
- **sensor 型号识别漏掉字母数字混合型号**：正则要求纯数字后缀，于是
  `S5KHM2` / `S5KHM6` / `OV50H` / `S5K3M3` / `GC02M1` / `SC201` / `HI846`
  全部匹配不上。高通机型有 tuning 表兜底所以没暴露，**MTK 机型直接只剩主摄一颗**
  （实测 xaga 报"全部 sensor: 1 颗"）。已改为广谱匹配，15 个真机型号全中。
- **sensor 数与摄像头数混为一谈**：识别不出型号时会被误读成"只有一颗摄像头"。
  现在两个数字分开报，并明确提示"有 N 颗型号未识别，不是摄像头不存在"。
- **跳过计数有两套变量**（`_skipped` / `_nskip`）：7 处跳过写在 `_nskip` 上，
  而汇总只读 `_skipped`，于是"跳过 N 条"永远是 0 —— 恰好把
  "为什么我的档位没生效"这条线索藏了起来。已统一，并补上两处原本不计数的跳过。
- **`file|` 指令字段数不校验**：少写一段竖线会让 4 个参数整体错位，
  往错位的目录/键上写且不报错。运行时现已先数字段并明确跳过。
- **`xcamctl dump` 退出码假失败**：结尾是 `[ -f ] && {...}`，文件不存在时
  整个命令返回 1。已加显式 `return 0`。
- **`test/verify-package-customize.sh` 语句粘连**：`_say ""_say ""` 缺换行，
  会打印出字面量 `_say`。
- **`erofs.py` 超级块字段偏移错误**：`blocks` / `meta_blkaddr` /
  `feature_incompat` 都读错了位置，导致 inode 表基准算飞、子目录全部越界。

### 代码与文档

- 移除 850 余处 markdown 粗体标记（`**`）—— 终端与脚本里没有渲染，纯噪音。
- 清理口语化措辞与历史叙事型注释，压缩过长的注释块。
- `night-multiframe` 档位从 550 行压到 148 行（原 96% 是注释）。
- `soc-qcom-*` 十个档位里逐字重复的 3 个模板块上移到父档 `_base-qcom`，
  消除约 330 行重复。
- `README.md` / `CHANGELOG.md` 移出模块包，改放 `project-docs/`。
- 删除死代码：`xc_sensor_all_line`、`xc_tuning_sensor_models`、
  `xml-floor` 指令分支（已被 `xml-floor-auto` 取代）。
- 删除全部「第一梯队」表述。
- 版本号改为从 `module.prop` 读取，不再在脚本里硬编码。
- `tools/rename-module.sh` 参数化并改为自动扫描文件（原写死清单漏过 9 个文件）。

### 说明

- 新增的 ZSL / 日志 / 调试缓冲数值来自出厂配置实读与社区资料，
  **尚未在真机上做效果验证**。用 `xcamctl boot 3` 在改动前后各测一轮，
  比中位数，别凭感觉。
- MTK 机型的画质 tuning 参数仍是闭源的，本版本不改变这一结论。

---

## [1.0.0] - 2026-10-08

**定位**：刷入即用的稳定版本。默认零风险档，入口是命令行 + 管理器操作按钮。

### 刷入流程

- **刷入即生效**：安装脚本自动选定档位并写入状态，重启后由 `service.sh` 自动应用，
  不需要任何操作
- **刷入时环境检测**：机型代号 / 机型型号 / 芯片平台 → 世代 / 相机厂商 / 系统版本 /
  ABI / 相机 App 与版本 / sensor / **当前管理器**
- **刷入时检测配置生效性**：逐个相机配置目录的可写性，以及当前档位有多少条目在本机适用
  （属性 N 条 / 配置 N 条 / 本机不适用 N 条）
- **刷入时安装自检**：确认必需文件在位、档位文件可读、旧模块是否已清理
- **安装确认**：默认直接继续安装（早期版本的音量键确认段在部分设备上会导致刷入失败，
  已改为可选开关 `ENABLE_VOLUME_KEY_CONFIRM`）
- 安装完成提示只保留结果，去掉了命令用法与排障说明

### 风险等级（硬约束，不是提示）

由应用引擎强制执行，配置在 `config/xcam.conf`：

| 等级 | 行为 | 变砖风险 |
|---|---|---|
| **`safe`**（默认） | `file\|` / `add\|` / `copy\|` 条目**被直接跳过**，一个字节都不写进系统分区 | **零**（属性在内存里，断电即消失） |
| `file` | 允许改相机配置文件（改前备份、原子替换、改后自检） | 低（走叠加挂载，不碰原分区） |
| `lib` | 允许替换 HAL 库 | ⚠️ **变砖级** |

### 档位

三档，越往下能力越强、风险越高。完整说明写在 `run/applied.conf` 顶部。

| 档位 | 说明 |
|---|---|
| **`safe-runtime`**（默认） | 零风险：只注入内存属性，不写任何文件 |
| **`perf-camera`** | 进取档：多帧 / HDR 与管线性能更激进，**功耗与发热会增加** |
| `soc-<世代>` / `device-<代号>` | 最强档：会修改厂商配置文件，需要 `RISK_LEVEL=file` |

**世代档清单**：`soc-qcom-845` / `855` / `870` / `888` / `8gen1` / `8gen2` / `8gen3` /
`8elite` / `8elite-gen5` / `8elite-gen6`，联发科 `soc-mtk-d9300` / `d9200` / `d9000` /
`d8xxx` / `d6xxx`。

`device-polaris`（MIX 2S）、`device-alioth`（K40）、`device-dada`（小米 15）、
`device-xaga`（Note 11T Pro）为机型专属档，优先级最高。

### 能触碰的算法层（三项技术）

这是本版**真正影响成像的核心内容**。

#### 为什么这三项能影响画质

决定照片好坏的参数（tuning 参数表）是闭源的，模块碰不到。但这三项碰的是
**算法的运行条件**：

```
多帧合成 = 连拍 N 张 → 对齐 → 合成 → 降噪

  HAL 日志/统计占用 CPU 与 IO  → 连拍掉帧 → 实际合成帧数不足 → 降噪打折（噪点多）
  厂商为省电把 MFNR 关掉/压到 1 帧 → 夜景退化为「单帧硬扛」 → 噪点多、暗部死黑
  管线性能档位偏低 → 帧率不稳 → 多帧间位移变大 → 对齐失败 → 合成分辨率下降（糊）
```

所以它们不改变算法本身，但**决定算法能不能跑完**。

#### 技术① 降低 HAL 自身开销（最确定的一项）

| 属性 | 值 |
|---|---|
| `persist.vendor.camera.logVerboseMask` | `0x0` |
| `persist.vendor.camera.logPerfInfoMask` | `0x0` |
| `persist.vendor.camera.enableFPSLog` | `FALSE` |

verbose 日志、性能统计、FPS 日志**与成像毫无关系**，却占用 CPU 与 IO。
关掉后省下的算力直接让给合成管线。老机型（845/855 这代 CPU 余量小）收益相对最明显。

#### 技术② 打开多帧降噪（夜景噪点最直接）

| 属性 | 值 |
|---|---|
| `persist.vendor.camera.overrideEnableMFNR` | `1` |

厂商为省电与提高快门响应，常把多帧帧数压到 1 或干脆关掉合成。
这条是**幂等**的：默认已开 → 写入无变化；被砍过 → 打开即恢复多帧。

联发科机型没有这个键，会自动跳过。

#### 技术③ 提高相机管线性能档位（最容易被忽略）

| 属性 | 值 |
|---|---|
| `persist.vendor.camera.perf.mode` | `1` |
| `persist.vendor.camera.performance.mode` | `1` |
| `persist.vendor.camera.highperf` | `1` |
| `vendor.camera.perf.level` | `2` |

不同机型对这个提示的命名不同，所以四个都写，存在哪个用哪个。

**代价必须知道**：提高性能档位 = 更多功耗 + 更多发热。
而**过热会让处理管线降频，反而可能更差**。所以：

| 机型情况 | 建议 |
|---|---|
| 性能余量足（骁龙 870 / 8 系） | 收益小、发热也小，可开 |
| 本来就热（如骁龙 888） | **可能得不偿失** |
| 算力紧张（如骁龙 845） | 收益相对最明显，但也最容易热 |

#### 附带：调试 dump 清零

`imageDumpMask` / `autoImageDump` / `offlineImageDumpOnly` / `reprocessDump` 全部置 0。
残留的 dump 会一直往 `/data` 写 RAW 大文件，**拖慢 IO 并占满存储** ——
这会直接影响多帧连拍的成功率。

#### 用 `prop-set` 而非 `prop-if-exists`

写入走 `prop-set|`：**属性不存在也写**，但只写内存（`resetprop`），断电即消失。

> 早期版本这 14 条全用 `prop-if-exists|`（只在属性已存在时才写）。结果是
> `persist.vendor.camera.*` 这一族本来就不在系统属性里（要等相机 HAL 第一次读
> 才有值），于是**一条都没写进去**，档位形同虚设 —— 操作按钮显示"已注入属性 0 条"。
> 改用 `prop-set` 后 14 条全部生效，而风险仍是零。

对键名没有公开清单的场景（比如联发科），仍保留 `prop-if-exists|`，不编造键名。

#### 预期收益要诚实

| 你的机器情况 | 预期 |
|---|---|
| 厂商默认已开多帧 + 算力充足 | 提升很小（本来就没被拖累） |
| 厂商压了多帧 / 算力紧张 | **提升明显**（夜景噪点、暗部细节） |
| 联发科 | 只有技术①有效（其余键不存在） |

**别期待「一眼可见的巨大变化」**。这套东西做的是「把被厂商保守策略吃掉的那部分
拿回来」，不是突破硬件上限。完整说明见 `project-docs/SUPPORTED.md`。

### 命令

| 命令 | 作用 |
|---|---|
| `xcamctl status` | 模块状态、生效情况、HAL 健康度、熔断计数、风险等级 |
| `xcamctl check` | 问题诊断（可写性、冲突、成因判定，**不改任何东西**） |
| `xcamctl night` | 夜景与进光量检查：讲清物理边界、判断你是「单帧硬扛」还是「多帧合成」 |
| `xcamctl libs` | 相机 HAL 库清点 + **替换风险评估**（架构校验、依赖缺失检测） |
| `xcamctl fw` | 固件相机配置**版本比对**：同机型回退到拍照更好的旧版配置，不用降级整个系统 |
| `xcamctl overlay` | 只读分区机型的配置叠加层生成 / 查看 / 清除 |
| `xcamctl rollback` | 回滚全部改动（文件 + 属性一起还原） |
| `action.sh` | 管理器操作按钮入口：点一下直接看识别结果 / 生效状态 / 异常检查，**不用开终端** |
| `system/etc/profile.d/xcam.sh` | 把命令目录加入 PATH，任意终端直接敲 `xcamctl` |

### 配置文件说明

三个文件分工明确：

| 文件 | 作用 |
|---|---|
| `config/xcam.conf` | **默认值**（出厂设置），每项都写清了填什么、什么效果 |
| `run/applied.conf` | **运行时覆盖值，优先级最高**。顶部自带「档位怎么选」说明书 |
| `run/applied_props.txt` | **实际注入了哪些属性 + 原值是什么**（回滚依据） |

改动一律走命令（会自动记账，方便精确回滚）：

```sh
xcamctl set RISK_LEVEL file
xcamctl set DEBUG true
```

### 文档

| 文档 | 内容 |
|---|---|
| `project-docs/SUPPORTED.md` | 支持机型清单（按芯片查 / 按机型查 / 收益预期）+ 零风险方案 + 「能触碰的算法层」 |
| `project-docs/FIRMWARE.md` | 固件版本实证（14 Ultra 2.0.200 vs 1.0）+ 为什么跨机型搬参数必然偏色（OTP 标定原理） |
| `docs/INSTALL-OUTPUT-PREVIEW.txt` | 刷入输出的完整预览，含各种机型情况的差异（在模块包内，不是 .md） |
| `project-docs/ANALYSIS.md` | 为什么 GCam 算法无法注入厂商处理链 |

档位模板独立成纯文本文件（`tools/profile-templates/`），生成器只做拼装。

### 卸载自动还原

删除模块时 `uninstall.sh` 自动执行：从备份**精确还原**改过的文件 → 撤销注入的属性 →
清理备份 / 叠加层 / 命令软链 / PATH 初始化文件。

> 持久化属性（`persist.*`）的持久化值需**下次重启**才彻底清除 —— 它只在开机早期可写。
> 模块删除后不会再注入，重启即恢复原状。

**模块在自身目录之外写了这些，卸载时都会清**：

| 路径 | 内容 |
|---|---|
| `/data/adb/xcam/bin/` + `/data/adb/xcam/` | 命令软链与父目录（非空时如实列出而非硬删） |
| `/data/local/tmp/xcam-*`、`.xcam-vk.*` | 安装与运行期的临时文件 |
| `/data/adb/modules_update/xcam*` | 暂存区副本（安装中断时可能留下） |
| `/data/adb/service.d/xcam-cleanup.sh` | 卸载后自检脚本（一次性，跑完自删） |

**卸载后自检**：`uninstall.sh` 跑完时模块目录会被管理器删除，那时已无法自查。
所以卸载时会在 `/data/adb/service.d/` 留一个一次性脚本，**下次开机确认残留清干净**，
然后自删。

> ⚠ 自检脚本有一个关键防护：如果用户**卸载后、重启前又装了新版**，
> 新模块是有效安装而非残留。判定方式是「正规安装会写 `run/installed.marker`，
> 卸载会删掉它」—— marker 存在就什么都不做。**少了这个防护，自检脚本会把
> 刚装好的模块误删**。

### 支持范围

| 芯片 | 平台串 |
|---|---|
| 骁龙8 至尊版 Gen 6 | `sm8950` |
| 骁龙8 至尊版 Gen 5 | `sm8850` / `canoe` / `kaanapali` |
| 骁龙8 至尊版 | `sm8750` |
| 骁龙8 Gen 3 / Gen 2 | `sm8650` / `sm8550` |
| 骁龙8 Gen 1 + 8+ Gen 1 | `sm8450` / `sm8475` |
| 骁龙888 | `sm8350` |
| 骁龙865 + 骁龙870 | `sm8250` |
| 骁龙855 / 845 | `sm8150` / `sdm845` |
| 天玑 9300 / 9200 / 9000 / 8000 系 / 6000 系 | `mt6989` / `mt6985` / `mt6983` / `mt6895` 等 |

注册表含 **56 个机型代号**，未收录机型按平台串匹配世代档，功能完整。

---

### 本版修复的缺陷

> 共 **13 条**（模块本身 11 条 + 检查工具 2 条）。前 3 条是**会导致刷入失败**的，
> 也是排查最久的 —— 它们的共同点是"`sh -n` 说语法正确，但运行行为完全错误"。

#### 严重（会导致刷入失败或功能整体失效）

| # | 缺陷 | 现象 / 后果 |
|---|---|---|
| 1 | **注册表 here-doc 起始行丢失** | `xc_device_registry()` 里的起始语句被误删，只留下结束符 `EOF`。后果链：函数体第一行变成命令 → **函数定义永不完成** → 56 行注册表数据被当命令逐行执行（几百行 `xxx: not found`）→ 所有依赖它的函数（`xc_best_profile` / `xc_dev_lookup` …）**一起失效**。而 `sh -n` 报告语法正确，极难定位 |
| 2 | **`xcamweb` 孤儿 `else`** | 删除云控功能时只删了 `if`，留下了 `else`/`fi`。shell 整体解析后才执行，**一个语法错误让整个脚本一行都跑不起来** → 刷入失败 |
| 3 | **`xc_apply_profile` 调用不存在的函数** | 调用已删除的 `_conf_init_applied`（早期叫 `xc_conf_init_applied`，清理死代码时删了定义但漏改调用点）。调用不存在的函数返回 127，在 `set -e` 下终止整个安装脚本 |
| 4 | **模块目录定位不可靠** | 只用 `${0%/*}` 判断位置，但 `customize.sh` 是被管道喂给 `sh` 执行的，此时 `$0` 就是 `sh` 本身 → 得到错误的目录 → 后续 `source` 失败。改为用 `module.prop` 是否存在来验证并自动纠正 |
| 5 | **`volume_key` 被当成环境变量读** | 它是 Magisk 提供的**命令**，调用后才阻塞等按键并打印 `up`/`down`。按 `${volume_key}` 读**永远读不到** → 音量键确认形同不存在 |
| 6 | **`prop-if-exists` 导致档位形同虚设** | 14 条属性全用「已存在才写」，而 `persist.vendor.camera.*` 本来就不在系统属性里 → **一条都没写进去**，操作按钮显示"已注入属性 0 条"。新增 `prop-set`（不存在也写，仅内存）后 14 条全部生效 |

#### 中等（功能异常或判定错误）

| # | 缺陷 | 现象 / 后果 |
|---|---|---|
| 7 | **`grep -c` 空输出导致 `bad number`** | 无匹配时 `grep -c` 输出空而非 `0`，`[ "" -gt 0 ]` 报错。`${var:-0}` 只对"未设置"生效，**空串不触发默认值** |
| 8 | **运行引擎不抗 `\r`** | 档位文件里只要有一处 CRLF，整行匹配失败 → 报「未知指令」且**生效条目 0**、静默失效 |
| 9 | **联发科档继承了高通基底** | 生成器硬编码 `base=_base-qcom` → MTK 机器上声明 `camxoverridesettings.txt`（不存在的文件）并注入高通命名空间的属性 |
| 10 | **`safe-defaults` 名不副实** | 里面装了高通专属的 camx 文件条目与 EIS 属性，而 `platform-mtk` 继承它 → MTK 间接继承高通内容 |
| 11 | **ELF 字节序判反** | 合法库会被判为「架构不匹配」而拒绝 |

#### 检查工具的缺陷（不是模块本身，但值得记录）

| # | 缺陷 | 说明 |
|---|---|---|
| 12 | **自制 shell 解析器误报严重** | 先后写过两版：把 `${var}` 参数展开当括号（报"函数未闭合"）、把多行 `for` 的续行数成两个 `for`、剥离字符串后破坏单行 `case`。**误报比不报更有害** —— 会让人开始无视检查结果 |
| 13 | **批量正则删除误伤其它文件** | 用宽泛正则删含 `usbcheck`/`xcam-sources` 的行时，删掉了 `customize.sh` 与 `uninstall.sh` 的 `for` 循环头、`diagnose.sh` 多行列表的中间一行 |

### 本版新增的自动检查

| 检查 | 作用 |
|---|---|
| **here-doc 起止配对** | 有结束符必有起始。**专为缺陷 1 加的**，且做过反向验证——故意删掉起始行，确认能抓到 |
| **已移除功能关键词扫描** | 代码里出现 `云端凭据` / `cmd_cloud` / `xcam-sources` 等即为删漏。**专为缺陷 2 加的** |
| **未定义函数调用检测** | 扫描调用了但未定义的 `xc_*` 函数。**专为缺陷 3 加的** |
| **孤儿收尾关键字检测** | 顶格的 `else`/`fi`/`done`/`esac` 多为删代码残留 |
| **大括号平衡（理解 shell 词法）** | 正确跳过 `${...}`、字符串、here-doc，不误报 |
| **CRLF / shebang / 执行权限检查** | 包内文本必须无 CR、脚本必须有 shebang |
| **注册表同步测试** | 强制 Rust 与 shell 两份机型注册表代号一致、世代档一致 |
| **平台隔离检查** | MTK 世代档的父档必须是 `platform-mtk`（防缺陷 9 复发） |
| **默认安全性断言** | `RISK_LEVEL=safe`、`ENABLE_LIB=false`、`ENABLE_FUSE=true` 必须成立 |
| **包/工作区一致性** | 逐个文本文件比对，防止打包内容与源码不一致 |

**设计原则：宁可漏报，不可误报。** 权威语法验证用设备上的 `sh -n`（`dist/诊断包/语法自检.zip`）。

---

## [1.0.1] 完整记录

（原文件 CHANGELOG-v1.0.1-full.txt，已并入本文件）

相机不摆烂 v1.0.1 完整开发记录

一、相机识别与显示
1. 硬件规格改为以 Camera2 真实数据驱动。原先以 sensor 型号驱动，联发科拿不到型号时整节只剩主摄一行。现逐颗列出全部摄像头，含光圈、焦距、底尺寸、像素阵列、ISO 范围、硬件等级。
2. 多值字段空格粘连修复。底尺寸、像素阵列、ISO 范围都是两个数，中间空格被 tr 一并删除，显示成 7.400000105.59999990、506400。三处全部修正。
3. 数值精度修正。dumpsys 返回 float32 原始值，显示为 f/1.88999999、5.42999983 mm。现统一在解析层四舍五入到两位小数。
4. 硬件等级解析修正。真实字段是 android.info.supportedHardwareLevel，值为下一行数字枚举，原先显示问号。现映射为 LIMITED / FULL / LEGACY / LEVEL_3 / EXTERNAL。
5. 摄像头物理去重。逻辑 ID 常多于物理摄像头（Xiaomi 15 的 id 0/2/5/6 规格相同，是同一颗主摄）。原先列出 4 条重复条目。
6. 微距与超广角区分。低于 300 万像素的短焦副摄判为微距（辅助）。Redmi Note 11T Pro 的 190 万像素副摄不再冒充超广角。
7. 主摄判定改用传感器面积，原先按光圈会把副摄误判为主摄。

二、传感器型号
8. 删除误报来源。曾扫描 /sys/bus/i2c/devices 获取型号，把充电 IC 的 sc8561、sc8551 当成摄像头报出。该扫描整体删除。
9. 新增按底尺寸反推型号。底尺寸 = 像素数 x 单像素尺寸，是型号的物理指纹；联发科不提供型号但底尺寸一定有。对任何机型成立，不依赖机型表。MIX 2S 验证与厂商 tuning 表实测一致（前置 OV5675、长焦 S5K3M3 唯一命中）。规格相同的多颗列出全部候选。
10. 修正 xaga 主摄型号 S5KHM2 -> S5KGW1（6400 万），并注明 Pro+ 版本确实为 S5KHM2。
11. 补充漏收型号：IMX576、IMX800、OV50E、OV50X、OV64B、S5KGN2、S5KHMX。

三、平台识别
12. 高通世代映射补齐 10 个内部代号（sun、pineapple、kalama、taro、cape、waipio、kona、lahaina、canoe、kaanapali）。原先平台判定表支持 sun 但世代表只写 sm8750，导致显示「平台: sun -> sun」。
13. 新增芯片商品名显示（天玑 8100、骁龙 8 至尊版），不再显示 qcom-8elite、mtk-d8xxx 这类程序用档位名。

四、操作按钮
14. 恢复分割线与六节结构（本机、能力、运行状态、实际改动、检查、常用命令）。上一版精简过度，信息量少于旧版。
15. 补齐能力说明。联发科原先只说「仅提供诊断」，现列出能做的三件事与不能做的两件事，并附夜景实际有效的操作建议。
16. 命令附说明，不再只列命令名。
17. 档位开关逐项说明好处、为什么默认关、开启代价。

五、新增档位（全部默认关闭）
18. perf-thermal 抬高相机场景 CPU 降频阈值。厂商在相机场景较早降频（实测 49 度即降至 1.25GHz），多帧合成因此变慢。代价：机身更热；传感器温度升高增加暗电流噪声，可能处理更快但照片更噪。安全约束：只改 set_point，不碰电池/屏幕/热插拔保护；只抬高不降低；抬高量固定 4 度、上限 55 度；改前备份，改后核对行数与完整性，异常则放弃且不动原文件。
19. perf-thread 抬高相机 HAL 线程优先级。减少多帧合成被抢占导致的掉帧。收益是更稳不是更快，不提升画质。采用键存在才写语义，本机无对应键则自动跳过。
20. mtk-liveview 联发科取景叠加实时 ISO/曝光/增益/场景。属性名出自真实资料（debug.cam.draw.ctrl 等）。代价：调试通道有开销，取景可能变卡。
21. oplus-3a-log OPPO/Realme/OnePlus 分开开 3A 日志。默认只开最轻的场景日志，对焦/测光/白平衡按需单独开。属性名出自 OPPO 官方 sepolicy 的 property_contexts。

六、诊断能力
22. 新增 xcamctl scan sysfs。探测相机 sysfs / V4L2 节点，全程只读。节点清单来自公开内核源码：高通 V4L2 子设备拓扑、闪光灯、内核模块参数、debugfs 目录；OPPO 自加节点；联发科 /proc/driver 节点。修正可写性标注，不再用权限位冒充实际可写性（sysfs 权限位可写不代表内核允许写入，典型如 i2c 的 name 属性），目录不再标注可写。
23. 修复 xcamctl apply 无输出。原先信息只写入日志，用户看到空白，无法判断是否生效。现输出生效与跳过条目数，并在生效为零时给出原因。
24. 修复 scan sysfs 被无关文件（xcam-scan）的存在性拦住。
25. 验证包补充 scan sysfs 与档位输出两节，此前功能已实现但验证脚本未调用。
26. 本机无 morpho 时不再逐角色打叉，改为一句说明并列出各角色实际 id。

七、工程质量
27. 新增输出正确性门 26 项。此前门禁只断言「不崩溃、含某关键词」，从不检查输出内容，导致数据源用错、格式串了这类问题只能靠真机暴露。
28. 新增新增功能端到端门 34 项，覆盖只读分区、文件缺失、数值到上限、节点不存在、依赖缺失等边界条件。
29. 新增通用性一致性门 5 项。交叉核对辅助表与设备注册表，防止只针对某台机器修复。首跑抓出 7 个主摄型号漏收。
30. 全盘排查提速，10.6 秒降至 6.2 秒（不再遍历 rust 目录、移除与构建重复的语法检查）。
31. 建立 git 仓库，此前无版本控制。
32. 注释按「先结论、后理由」重写，全仓库 AI 套话零命中。

八、技术调研结论
33. 高通无取景叠加机制。官方文档级证据：调试手段只有日志掩码与内核调试节点。画面叠字是应用层工作（AOSP 官方源码有实例）。故未做该档位，避免无效属性。
34. 高通相机内核节点：曝光、增益、帧率、OIS 在源码中无任何 sysfs 节点，全部走 V4L2 ioctl。量产版内核 CONFIG_DEBUG_FS=n，错误恢复与时钟档位覆盖等节点在正式固件上不存在。唯一可直接调节的是闪光灯亮度。
35. OPPO 公开内核有上游没有的自有节点；vivo 公开的相机内核与联发科参考实现一致，无额外节点，不值得单独适配。


---

## [1.0.1.1] 记录

（原文件 CHANGELOG-v1.0.1.1.txt，已并入本文件；补遗性质，不单列日期）

相机不摆烂 v1.0.1.1 更新日志


修复

硬件等级解析错误。原先只认数字枚举，遇到文本枚举（FULL、LIMITED）匹配不上，
而且"等下一行取值"的标记不会撤销，导致后面无关的数值行被当成硬件等级吃掉。
表现为整机硬件等级全错，Xiaomi MIX 2S 五颗摄像头全部报 LEGACY，实际是 FULL。
这条从该功能加入起就存在，历经多次验证包测试都没发现，
最终由真机 dumpsys 回归测试定位。

验证包增强档表格的"状态"列显示为空。原因是表格填充函数的内部变量与调用方
变量重名（都叫 _s），函数执行时把调用方的值清空了。shell 没有局部变量，
已给内部变量加前缀区分。

平台相关内容未按平台隔离。联发科机型上会出现高通专属节点名
（bubble_recovery、clk_lvl_control 等），高通机型上会出现联发科驱动名。
已改为按平台显示，各平台只看到自己相关的部分。

表格中英文混排错位。printf 的 %-Ns 按字节补空格，而中文是双宽字符，
表头与数据行必然错位。已改为按显示列宽计算。

执行 xcamctl apply 后终端无任何输出，无法判断是否生效。
原先所有信息只写日志文件。现输出生效与跳过条目数，
并在生效为零时说明原因（键不存在、风险等级为 safe、分区只读）。

run/applied.conf 里的说明段重复堆叠，实测堆了三段。
根因是幂等判断写错：判断找的是"# ==== 相机不摆烂"同一行，
而实际写入时这两部分是相邻两行，判断永远不匹配。
已修正判断，并加入去重，已堆叠的机器会自动收敛为一份。

执行 xcamctl scan sysfs 被无关文件卡住。该命令原先在检查 xcam-scan
是否存在之后才分发，导致一个诊断命令被无关文件的缺失拦住。已改为优先分发。

scan sysfs 的可写性标注会误导。原先用权限位判断可写，
但 sysfs 的权限位不等于实际可写，典型如 i2c 的 name 属性。
已改为区分目录与文件，并注明实际能否写入由内核决定。


移除

删除 oplus-3a-log 档位及相关 OPPO 节点探测。
该功能仅适用于 OPPO、Realme、OnePlus，对小米红米等机型无效。


改进

管理器操作按钮的增强档改为一行一项，左侧档位名与简短说明，右侧开关状态。
状态位按显示列宽右对齐，开了哪几项一眼可扫。

所有档位的详细说明（好处、为什么默认关、代价、适用范围、对应档位名）
移入 config/xcam.conf。管理器只报状态，不再堆满文字。

新增六个增强档开关，全部默认关闭：
ENABLE_FAST_CAMERA、ENABLE_PERF_THREAD、ENABLE_PERF_THERMAL、
ENABLE_MTK_LIVEVIEW、ENABLE_NIGHT_MULTIFRAME、ENABLE_PERF_CAMERA。
改这些开关即生效，不需要记档位名。

验证包新增三节：可选增强档开关状态、scan sysfs 节点探测、
应用档位时的输出。此前功能已实现但验证包未调用，刷机报告里看不到。


工程

新增设备模拟器。把真实机型数据固化为 fixture，可在本地跑完整验证流程。
已固化 Xiaomi MIX 2S（高通）与 Redmi Note 11T Pro（联发科）两台。
显示、格式、解析、引号、变量、路径类问题可本地发现，不必真机验证。

新增四道门禁：跨平台输出门（检查平台串词与功能路径完整性）、
验证包结构门（检查生成脚本里的引号破坏写法）、
设备模拟实跑门（用真机数据跑验证包）、
通用性一致性门（交叉核对设备注册表与辅助表）。

通用性一致性门首次运行即发现七个主摄型号未收录，
导致对应机型无法按底尺寸反推 sensor 型号，已全部补齐。

全盘排查提速，从 10.6 秒降至 6.2 秒。
