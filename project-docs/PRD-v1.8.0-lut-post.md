# PRD v1.8.0 —— 成片 LUT 后处理（xcam-lut）

状态：主机实现、出包与 GitHub Release 发布完成（2026-12-22）；真机验收待执行
日期：2026-12-22
目标版本：v1.8.0 / 11800

## 一、问题

v1.7.0 的 `leica-m9` / `leica-m3` 档位只能写 theme 属性，并在非 safe 等级把两份 LUT 放进
`/vendor/etc/camera/`。真正的 M9/M3 成片调色由相机 HAL 完成；xaga 这类非徕卡联名机的
ROM 没有可用的 legend LUT 调色通道，原厂相机也不会为模块发送调色 mode，所以没有色彩效果。

用户要的是「真的能吃上 M9/M3 的色彩」，并已批准先做成片后处理的方向。

## 二、成功标准

1. 随模块提供一个无需运行时依赖的 arm64 Android 原生命令 `xcam-lut`（Android API 21+）。
2. 读取随包 `leica_m9_64.bin` / `leica_m3_64.bin`，严格校验 786432 B（64×64×64×3），
   用带三线性插值的 3D LUT 对 JPEG 的 RGB 像素做真实查表，输出新的 JPEG。
3. 支持单张显式输入输出、单张默认另存为 `原名_m9.jpg` / `原名_m3.jpg`，以及目录批处理
   （顶层 `.jpg` / `.jpeg`，不递归，跳过模块自己生成的 `_m9` / `_m3` 成片）。
4. 永不覆盖输入；输出走同目录临时文件再原子替换；同一输入硬链接/符号链接指向原图也拒绝。
5. 保留 EXIF（含 Orientation）与 ICC_PROFILE，其他不认识的元数据不保留；嵌入的 EXIF 缩略图
   是原图缓存，不在 v1.8 重生成。解码/编码使用固定的 stb 头文件，不新增系统服务或网络访问。
6. `xcamctl lut m9|m3 [latest|输入] [--out 输出] [--quality 1..100]` 可调用；
   WebUI 设置页有「M9 处理最近一张」「M3 处理最近一张」两个按钮，只处理
   `/sdcard/DCIM/Camera` 最新且不是模块成片的 JPEG，结果与提示原样反馈。
7. 失败必须可读且不损坏原图/不留下临时文件：LUT 大小不对、坏 JPEG、超限像素、输出等于输入、
   目录不可写都返回非零并说明原因；批处理单项失败继续其它项，最后汇总并非零退出。
8. 主机端用同一份 C 源码编译 Windows 测试二进制，验证 LUT 轴向/插值、元数据保留、文件保护、
   批处理跳过、退出码；Android NDK 交叉编译出 aarch64 ELF 并检查无动态非系统依赖。
9. 旧有 25 道门禁与更新链路继续通过；版本同步 v1.8.0 / 11800。

## 三、范围

### 做
- `native/xcam-lut/`：C11 单文件实现、固定版本的 stb 头文件及许可证、构建脚本、主机测试。
- `system/bin/xcam-lut`：aarch64 release 可执行文件（不把源码/头文件塞进模块包）。
- `xcamctl lut` 命令与 `xc_cmd_webui lut ...` 机器输出接口。
- WebUI 设置页「成片 LUT 后处理」卡片、两个处理按钮、忙态、结果/错误提示。
- PRD、STATE、changelog、update.json、module.prop 同步。

### 不做（明确边界）
- 不改原厂相机 APK、不注入/替换 HAL，不声称原厂相机里出现真实「传奇一瞬」色彩或直出。
- 不做取景实时预览、不常驻监听相册、不自动覆盖原片、不上传照片。
- 不支持 RAW/DNG、HEIF/HEIC、PNG、视频；输入必须是 stb 能解码的 8 位 JPEG。
- 不支持 armv7 / x86_64（本版只发 xaga 同类的 arm64；其它架构明确提示不支持）。
- 不提供自定义 LUT 上传或 `.cube` 解析；v1.8 只用随包的两份 64³ bin。
- 不保证与徕卡 HAL 的成片逐像素一致，不宣称与 M9/M3 真机实拍做过 A/B。

## 四、关键事实与取舍

### 4.1 二进制布局（数据推断，高置信）

两份 LUT 无文件头，每份 786432 B。用角点探测随包文件：
- `leica_m9_64.bin`：慢轴单开 63 → 输出 `(0,0,254)`（蓝）；中轴单开 → `(1,255,71)`（绿）；
  快轴单开 → `(255,40,35)`（红）。与「慢轴=B、中轴=G、快轴=R，表项按 R,G,B 字节存放」吻合。
- `leica_m3_64.bin` 输出三通道相等（黑白）：慢/中/快轴单开 63 → 灰度约 12/253/125，
  呈蓝暗、绿亮、红中等，亦与上述轴序吻合。

因此索引固定为 `byte_offset = (((B * 64) + G) * 64 + R) * 3`，输出字节为 `R', G', B'`。
这是从 LUT 数据本身反推，不是拿到了厂商 HAL 的查表指令；若以后真机对照证伪必须改布局并出新版。

### 4.2 插值

输入 0..255 映射到 0..63：`pos = v * 63`，整数商为低索引，余数/255 为权重；八邻点三线性插值后
四舍五入到 0..255。选三线性而非最近邻，因为 64 级直接取整在渐变上会出现色带。厂商 HAL 的
具体取整/插值实现未知，所以输出是「用这份 LUT 做的真实成片调色」，不是 bit-exact 复刻。

### 4.3 编解码与元数据

- 用 stb_image v2.30 解码（仅 JPEG、无 stdio），stb_image_write v1.16 编码（质量默认 95，
  >90 时 4:4:4，无色度抽样），固定提交 `5c205738c191bcb0abc65c4febfa9bd25ff35234`，随仓附 LICENSE。
- 这是有损重编码，不能宣称画质无损；通过高质量与 4:4:4 尽量减小二次损失。
- 从源 JPEG 复制 APP0 JFIF、EXIF/XMP 的 APP1、ICC_PROFILE 的 APP2；丢弃 stb 新写的 JFIF 后
  按源顺序接回。Orientation 不旋转像素，只保留标记。不做 ICC→sRGB 转换；按解码后的编码值查表。
- 最多处理 67,108,864 像素（64 MiP）；超过直接报错，避免 108MP 解码把进程 OOM。
- 输出同目录临时文件写完后替换；拒绝输出与输入同 inode/同路径。

### 4.4 为什么用 C 而不是继续扩 rust/xcamd

本机 PATH 无 rustc/cargo（旧 `rust/out` 是历史产物），NDK r27d 与 clang 现成；LUT 是逐像素紧循环，
C11 + 固定 stb 最容易交叉编译成小二进制。`rust/xcamd` 保持原样，不接入调用链。

## 五、开发计划

1. 落 PRD、固定 stb 头文件与许可证。
2. 实现 `xcam-lut.c`：CLI/路径定位/LUT 校验/三线性插值/JPEG 编解码/元数据/safe rename/批处理。
3. NDK 交叉编译 aarch64 到 `system/bin/xcam-lut`；Zig 便携工具把同一源码编成主机 exe 跑测试。
4. 主机自动化测试：合成测试 LUT 与真实 M9/M3 抽样、Pillow 合成带 EXIF/ICC JPEG、输出像素对照
   Python 参考实现、坏输入/坏 LUT/超限/同路径/已有输出替换/批处理跳过/默认命名/质量范围。
5. 接 `xcamctl lut`、`xcamctl webui lut m9|m3`（只回 `@XOK`/`@XERR` 协议行，详细文本压成一行），
   WebUI 按钮。最近一张的候选只来自 `/sdcard/DCIM/Camera`，按 mtime 取最大，跳过 `_m9/_m3`。
6. 补 shell 回归：静态接线、假 `xcam-lut` 捕获参数、latest 选择与跳过派生图、错误透传、WebUI
   动作协议、未知样式拒绝。`test/test-webui.sh` 增补对应断言。
7. 更新版本/文档，跑逻辑自检、WebUI、语法/全盘等相关门禁与完整 25 道，构建并自检 zip。
8. 交付限制写清：主机算法/接口已验，Android 二进制已构建/反汇编依赖检查，但**真机未运行**。

## 六、真机验收（交付后）

```sh
xcamctl lut m9                         # 处理最新一张；另存 _m9.jpg
xcamctl lut m3 latest --quality 95
xcamctl lut m9 --in /sdcard/DCIM/Camera/IMG_xxx.jpg --out /sdcard/DCIM/Camera/IMG_xxx_m9.jpg
xcam-lut --help
```

看输出文件能打开、尺寸一致、Orientation 正确、与原图色彩不同；原图哈希/大小不变。
WebUI 点按钮后提示成片路径。若要验证与厂商 HAL 的一致性，只能在带真实通道的设备上同图对照。

## 七、交付结果（2026-12-22）

- 已交付 `system/bin/xcam-lut`（60288 B，AArch64 PIE，NEEDED 仅 `libdl.so` 与 `libc.so`）、`native/xcam-lut/` 源码/固定头文件/构建脚本/主机测试、`xcamctl lut` 与 WebUI 两个按钮。
- 主机对照：同一份 C 源码编译的 CLI 与测试核心，用 18080 个 RGB 点（256 灰阶、24 个边界值三轴组合、4000 随机）分别验 M9/M3，输出与独立 Python 整数参考逐字节一致。主机集成 30 项、原生 58 项通过。
- 27 道完整门禁全部通过；修订后的 `verify-zip.ps1` 对成品 134/134 通过，包内二进制是完整 AArch64 ELF 且 SHA256 与源码树一致，native 源文件未入包。
- 成品：`dist/xcam_no_slack-v1.8.0.zip`（1076.7 KB，SHA256 `550650B988BE4EF77ED8FA7FDC9CAC72ACC4900A229F567E17245EEEF7D8AD04`）。已推送源码提交 `efba237` 与标签 `v1.8.0`，GitHub Release 已发布并上传附件，服务端摘要与本地一致：https://github.com/306266563/xcam-no-slack/releases/tag/v1.8.0 。
- **未验**：Android 真机执行、系统 linker 实际加载、真实相册 JPEG 的视觉结果、原厂相机色彩/HAL 一致性。模拟器/交叉编译通过不等于真机已验收。
