# PRD：相机配置采集脚本 v2（一次到位）

状态：待批准
日期：2026-10-28
相关：`tools/grab-camx.sh`（v1，已交付）、`project-docs/KEYS.md` 第五、六章

## 1 问题

v1 脚本只抓六段（身份、两个 camera 目录的文件名清单、camx 两份正文、全量 getprop）。
为了补齐 `cameraopt*.json` 和 dump 基线，又要麻烦机主跑一次。按「缺什么补什么」的
节奏还会有第三次、第四次。

机主不是项目成员，每次配合的固定成本是：微信收文件 → 用 MT 管理器放到 `/sdcard/`
→ 开终端 → `su` → 跑命令 → 发回结果。前两次已经各踩一个坑（记事本另存为带来
BOM+CRLF、`su -c '...'` 单引号嵌套把整条命令打散），每次都要重新讲解一遍。

结论：采集该按「这一代机型所有静态信息一次抓完」设计，不是按「当前缺什么」设计。

## 2 当前缺口清单

| 需要的东西 | 现状 | 价值 |
|---|---|---|
| `/odm/etc/camera/` 下 `cameraopt.json`、`cameracustomize.json`、`camdfx_config.json`、`camerascene.json`、`cameraopt_perf.json` 的内容 | 只有文件名与大小 | 小米自己的运行期调优配置，与「纯开销键」同属可调项，可能含日志/性能开关 |
| `/vendor/etc/camera/cameraopt_perf.json`、`cameraopt_vendor.json` 的内容 | 同上 | 同上 |
| `/vendor/lib64/camera/` 与 `/odm/lib64/camera/` 的 so 清单 | 无 | 判断 HAL 组件构成与 `com.qti.chi.override.so` 版本 |
| `/data/vendor/camera/` 下 dump / log 目录结构与占用 | 无 | 验证纯开销键效果的**基线**，没有它无法量化任何收益 |
| `dumpsys media.camera`（dada 版） | 只有 corot 版 | 反映实际生效的 override 与 vendor tag |
| 模块是否安装、当前档位、`module.prop` | 无 | 真机验证的前置状态 |
| `dada.xml` 本体 | 两份固件镜像里都没有 | 判定 `multiCameraLogicalXMLFile=dada.xml` 是否指向一个根本不存在的文件 |

## 3 成功标准

1. 机主**一次操作**产出一个包；之后相当长一段时间内不再需要他配合采集静态文件。
2. 包内信息足以回答：这台机型有哪些相机配置文件、内容是什么、camx 原厂键值、
   dump 与外置存储占用现状、HAL 组件构成、模块安装状态。
3. 脚本对没见过的机型也能跑，不写死任何机型路径。
4. 输出不重演上次的失败：脚本自身无 BOM、纯 LF；产物是纯文本；不依赖 `zip` 命令。
5. 脚本是**只读**的，不改设备任何状态。

## 4 范围

### 做

1. **身份与指纹**：`getprop` 里的 device / model / platform / soc / build 指纹 /
   A-B 槽位 / 是否为 MIUI 或 HyperOS。
2. **清单**：`/vendor/etc/camera/`、`/odm/etc/camera/`、`/vendor/etc/camera/` 递归、
   `/odm/etc/camera/` 递归，`ls -lR` 带大小与权限。
3. **配置正文**：上述两个目录下所有 **≤256KB 的文本文件**（扩展名 `json`/`xml`/`txt`/
   `ini`/`conf`/`cfg`/`prop`），逐个 `cat`，每段带 `=== FILE: <路径> (<字节数>) ===` 分隔头。
   二进制文件与超大文件跳过并记录在清单段。
4. **HAL 组件**：`/vendor/lib64/camera/`、`/odm/lib64/camera/`（存在才抓）的 so 清单。
5. **占用基线**：`/data/vendor/camera/` 及其一级子目录的 `du -sb`、`/sdcard/DCIM/Camera`
   与 `/sdcard/Android/data/*camera*` 的 `du -sb`。只取数字，不读文件内容。
6. **模块状态**：`/data/adb/modules/xcam_no_slack/` 是否存在、其 `module.prop` 内容、
   `xcamctl status` 的输出（有就抓，没有记 `NOT_INSTALLED`）。
7. **全量 getprop**（v1 已有，保留）。
8. **自动打包**：优先 `tar.gz`（Android 原生没有 `zip` 命令，v1 已确认）。
9. **降级**：任一段读不到就写 `PERMISSION_DENIED` 或 `NOT_FOUND` 继续往下跑，
   不整体中止。

### 不做

- 不抓 `dumpsys media.camera`（十万行级，本次目标不需要）；脚本里留开关，默认关。
- 不读 `/data/vendor/camera` 里的图片、视频本体。
- 不联网、不上传。
- 不改设备任何配置或属性（纯只读）。
- 不为不同机型写不同分支脚本（同一份脚本自适应）。
- 不做增量更新（每次都全量抓）。

## 5 限制条件

- 机主设备已 root（KernelSU），但脚本仍按「读不到就降级」写，不假设一定有 root。
- 必须在 `sh`（Android mksh）下跑：不用 bash 专有语法（无 `[[ ]]`、无数组、无 `local`）。
- 工具差异：`du -sb`、`find`、`tar` 按 toybox 的实现写，不依赖 busybox 专有参数。
- 输出总量上限 4MB；接近上限时截断配置正文段并在尾部标注 `TRUNCATED`。
- 产物路径固定在 `/sdcard/probe/`，避免与 v1 的 `/sdcard/dada-camx.txt` 混淆。

## 6 开发计划

| 步 | 内容 | 验收 |
|---|---|---|
| 1 | 写 `tools/probe-camera.sh`（通用版，不叫 grab-camx） | `bash -n` 通过；无 BOM；`grep -c $'\r'` 为 0；纯 ASCII 注释 |
| 2 | 本地演练：把脚本指向本机能访问的等价目录跑降级分支 | 不因缺路径中断，每段都出现 `NOT_FOUND` 或 `PERMISSION_DENIED` |
| 3 | 回归：用 v1 拿到的 dada 数据核对脚本设计是否覆盖了同等信息 | ODM 目录 275 项、camx 键 287 个都能被覆盖 |
| 4 | 交机主跑一次，回收产物入 `local/` | 产物完整、段头齐全、大小在限制内 |
| 5 | 按回收结果补 KEYS.md 第六章（cameraopt 配置与占用基线） | 文档有实证来源 |
| 6 | 复盘：把「采集脚本交给非项目成员」的坑写进台账 | 台账有条目 |

## 7 需要拍板的两点

1. 是否把 `dumpsys media.camera` 加进去（默认关，打开会让产物涨到 2MB 以上）。
2. 输出上限 4MB 是否能接受（微信传文件中转有大小与有效期限制）。

## 8 已知不能靠这个脚本解决的事

纯开销键是否真的生效、dump 是否真的变小，只能在**装上模块前后**各跑一次对比，
属于真机验证，不是采集问题。脚本能做的是把「装模块之前」的基线抓全。
