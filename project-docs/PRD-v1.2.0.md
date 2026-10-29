# PRD：v1.2.0 —— 门禁提速、死文件清理、工具与文档收尾

状态：待批准
日期：2026-10-28
承接：`PRD-tools-and-docs.md`（其四条并入本文件第三项，原文件保留不删）

---

## 一、问题

四件事，按收益排序。第一件是本轮新查出的，且**推翻了项目里原有的判断**。

### 1. 门禁慢的根因不是「搭环境」，是「命令内部无缓存、逐条 fork」

`tools/sim-device.sh` 的注释（v1.1.2 写的）把慢归因于搭环境，并说已用 `cp -al` 修好。
本轮实测，这个归因只解释了 7%：

| 测量项 | 实测 | 说明 |
|---|---|---|
| 搭环境（`sh tools/sim-device.sh polaris ':'`） | **1.8 秒** | 硬链接树 + 生成假 getprop，已是优化后的值 |
| `xcamctl help` | 1.4 秒 | 几乎只付环境成本 |
| `xcamctl status` | **9.4 秒** | 减去环境 ≈ 8 秒是命令自身 |
| `xcamctl cams` | **14.4 秒** | 减去环境 ≈ 13 秒 |
| `sh tools/sim-device.sh polaris suite`（6 条命令） | **57.7 秒** | |
| 200 次管道 fork（Git Bash） | **11.3 秒** | ≈56 毫秒/次，与下面源码计数对得上 |
| `awk` 扫 382 KB `dumpsys.txt` 一次 | 0.22 秒 | 大文件解析不是瓶颈 |

`sensor手工表` 门 24 项耗时 573 秒（23.9 秒/项），搭环境只占 1.8 秒（7.5%），
其余全是命令内部的进程创建。

源码静态计数（`system/bin/` 下出现次数）：

```
getprop 110   grep 114   tr 86   cut 57   cat 58   awk 55   sed 44   wc 34
dumpsys  58   basename 31   head 25   date 22   sort 14
```

`grep -rn "_CACHE\|cache" system/bin/xcam_common.sh` → **零命中**，全项目没有缓存层。

叠加因素：模拟环境的假 `getprop` 是 shell 脚本，每次调用内部还要 `grep` + `tail` + `cut`，
即 **1 次属性读取 = 4 个进程**。110 处 getprop 调用就是 440 次进程创建。

真机上 getprop 是单个二进制，成本低一些，但方向一致：**每读一个属性起一个进程**。

### 2. 废弃的 WebUI 文件仍在包里

`system/bin/webui/index.html`（源 16 KB，包内 9,003 → 3,174 字节）随 v1.1.8 一起分发。
WebUI 在 `STATE.md`、`README.md` 里都标注「已废弃」，`system/bin/xcamweb`（621 行）
对它**零引用**，唯一提到它的地方是两份 README 的目录树和一份 2026-10-26 的审查记录。

门禁只有「文档不入包」（拦 `.md`），没有「废弃资源不入包」。

### 3. `PRD-tools-and-docs.md` 那四条（原样承接，不重复论证）

- `tools/erofs.py` 读不出 COMPACTED_2B 压缩文件内容（根因已定位到 `h_advise=0x0001` + tail extent 换算）
- `config/camx-log-keys.list` 17 个键里 **14 行**写「未知」
- 两份 README 去链接后 diff 仅 14 行（776 / 780 行），重复实锤
- `build.ps1` 缺 pwsh 探测，缺了抛原生 `CommandNotFoundException`

### 4. 没有一条命令能出完整体检报告

`check` / `night` / `cams` / `tuning` / `apk-keys` / `scan report` 各自成篇，
用户要发一份「我这台机器什么情况」给别人的话，得敲五遍再手工拼。
WebUI 废弃后没有任何汇总出口。

---

## 二、成功标准

1. `xcamctl status` 模拟环境耗时 ≤ **3.0 秒**（现 9.4 秒），`cams` ≤ **5.0 秒**（现 14.4 秒）。
2. 完整 22 道门禁 ≤ **300 秒**（现 640~870 秒），全部通过。
3. 模块输出**逐字节不变**：提速前后，同一 fixture 下 `status` / `cams` / `check` / `night`
   的输出做 `diff` 必须为空。这是本项唯一的正确性判据。
4. 包内不含 `bin/webui/`，且新增门禁能在有人再把废弃资源塞回包时失败。
5. 第三项四条的验收标准见 `PRD-tools-and-docs.md` 第二节（原文照用）。
6. `xcamctl report` 一条命令输出可直接粘贴给他人的纯文本报告。

---

## 三、范围

### 做

1. **属性快照**：`xc_prop` 改为首次调用时一次性读全量（设备 `getprop` 无参；
   模拟器读 fixture 的属性集合），落到 `/data/local/tmp` 或 `$TMPDIR` 的一次性文件，
   之后查表用 shell 内建 `while read` + `case`。任何写属性的路径（`resetprop`
   包装、`xc_set_prop`）执行后**必须失效快照**。
2. **相机列表快照**：`xc_camera_list` 的结果在同一次进程内缓存（`dumpsys media.camera`
   只跑一次），供 `cams` / `status` / `night` / 角色判定共用。
3. **热点内建化**：高频 `tr -d ' '` / `cut -d: -f2` / `grep -q` 换参数展开与 `case`；
   只动确认安全的位置，逐处跑门禁。
4. 删 `system/bin/webui/`，同步改两份 README 的目录树；新增门禁「废弃资源不入包」。
5. `PRD-tools-and-docs.md` 的全部「做」项。
6. 新增 `xcamctl report`（只读，汇总 check / night / cams / tuning / apk-keys 要点）。

### 不做

- 不拆 `xcam_common.sh`（2726 行）与 `xcamctl`（2188 行）。拆坏了风险远大于收益，
  2026-10-26 的审查结论仍然成立。
- 不动 `xcamd`（Rust）：已 `opt-level=z` + LTO + `panic=abort` + `strip`，压不动；
  删除决策已于 2026-10-24 定案，不重开。
- 不动任何档位配置（`profiles/`）、`night-floors.list`、`apk-keys.list`。
- 不做「只在门禁里开缓存」这种测试专用旁路 —— 那会让测的东西和生产跑的不是一条路径。
- 不做 P1 真机量化（等机主上机，不在本轮）。
- 不改 `tools/erofs.py` 的命令行接口。

---

## 四、限制条件

- **速率的唯一杠杆是减少进程创建**，不是调并发、不是换 shell。200 次 fork = 11.3 秒
  是这台机器的硬地板（Git Bash 单次约 56 毫秒）。
- 模块代码跑在 Android **toybox** 上，不是 GNU coreutils。任何新写法必须先过
  `toybox兼容` 门；`\s` / `\b` 这类 GNU 扩展绝对不能碰。
- 属性快照引入「读到旧值」的风险。这是本轮**唯一的高危改动**，必须有失效机制
  与一致性门禁，不能靠「反正没人改属性」这种假设。
- `sh` 无 `local`，函数内变量必须带前缀（bug #11 的教训）。
- 本机 `pwsh` 走 `C:\Users\1\.dsh\tools\pwsh7`；python 用
  `C:\Users\1\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`。
- python 不认 MSYS 的 `/tmp`，脚本写项目目录下；跑 `erofs.py` 需
  `MSYS2_ARG_CONV_EXCL='*'` 与 `PYTHONIOENCODING=utf-8`。

---

## 五、开发计划

按顺序，每步都要能独立回滚。

1. **建基线**（不改进代码）：写 `test/perf-baseline.sh`，测 `status` / `cams` / `night` /
   `check` 在 4 个 fixture 下的耗时与**输出快照**（存 `run/perf-baseline/`）。
   同时统计进程创建次数（在 `sim-device.sh` 的假 `getprop` / `dumpsys` 里加计数器）。
2. **属性快照**：改 `xc_prop` 单一入口，先不动调用点。跑基线对比 + 全部门禁。
3. **失效点加固**：所有写属性路径接失效；新增一致性门禁：同一进程内
   「快照值」与「直读值」逐属性比对，不一致即失败。
4. **相机列表快照**：同法。
5. **热点内建化**：按基线里最贵的前 5 个函数逐个改，每次全门禁。
6. **死文件 + 判据**：删 `bin/webui/`，加门禁。
7. **第三项四条**（erofs / 日志键 / README / pwsh 探测）。
8. **`xcamctl report`**。
9. 全量 22 道门禁 → 出包 → 更新 CHANGELOG / STATE / README 版本号。

第 2~5 步任一步骤输出有差异，立即停在原地查，不带着差异往下走。

---

## 六、风险与回滚

| 风险 | 概率 | 处置 |
|---|---|---|
| 属性快照读到过期值，真机上行为错 | 中 | 所有写属性路径强制失效；加「快照 vs 直读」一致性门禁；真机冒烟 `xcamctl status` |
| `xc_prop` 是全项目最热的函数（110 处调用），改坏 = 全盘失效 | 中高 | 单点入口改造，调用点零改动；`git checkout system/bin/xcam_common.sh` 立即回滚 |
| 内建化写法在 toybox 下行为不同 | 中 | 每处先过 `toybox兼容` 门；模拟环境用的就是 `sh`，与设备判据一致 |
| 快照文件残留 / 权限问题（`/data/local/tmp` 不可写） | 低 | 落不下就退回直读，并 `xc_log` 说明，不静默降级 |
| 删 `webui/` 后发现有人还要 | 低 | git 可恢复；README 目录树同步删 |

出包前后都要保留 `dist/相机不摆烂-v1.1.8.zip` 作为可回退基线。

---

## 七、待确认

1. **属性快照是本轮唯一高危改动，要不要做？** 收益：门禁从 10 分钟级降到 5 分钟级，
   真机上 `xcamctl status` 也会明显变快。代价：动了全项目最热的函数。
   备选方案（收益约三分之一、风险低）：只做第 3 项热点内建化 + 门禁内多命令合并，
   不碰 `xc_prop`。
2. **版本号**：本轮升 **v1.2.0**（含工具修复 + 文档结构变化 + 性能改动），
   还是只当 v1.1.9 收尾？（`PRD-tools-and-docs.md` 原定 v1.2.0）
3. **README 留哪份正文**：建议根 `README.md` 留正文（托管首页门面），
   `project-docs/README.md` 改指路（≤20 行）。
4. **`xcamctl report` 现在做还是往后放？** 它是纯新增，不影响已有功能，
   但也不解决任何现有问题。
