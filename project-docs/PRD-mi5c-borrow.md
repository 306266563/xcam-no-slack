# PRD：借小米5c 固件的相机参数与 Morpho 逆向结论

状态：已执行（用户指令「把隔壁窗口项目里小米5c相机算法相关的有用的结果借鉴下写进来」）
日期：2026-12-21

## 一、问题

隔壁 `mi5c-rev`（小米5c 固件逆向）里已经挖出一批与本模块直接相关的实证，但只有那边知道：

1. `/etc` 下四个相机参数文本（`ydns_param.txt` / `AFS.txt` / `awb1.txt` / `8x8_70per.txt`）
   被逐字节读出来了，格式、键名、值全在手上。本模块没有任何工具能读这类文件 ——
   `apk-info.py` 只管 APK，`gcam-re.py` 只管 ELF 符号。用户换到松果平台机型（或遇到
   任何把 ISP 参数摆在 `/etc` 的机型）时，只能靠肉眼看十六进制。
2. `libmorpho_easy_hdr.so` 是 Morpho EasyHDR 3.0.7，带完整 DWARF 源文件名与 50 个公开
   API，参数合法区间能从 `cmp rX, #imm` 读出来。其中 `merge` / `mergeEx` 入口有
   `cmp r3, #9` —— 库能吃的帧数上界是 9。本模块的 `night-tune apply <帧数>` 现在只校验
   「是不是数字」，写 20 也照写进 XML。超上限时 morpho 在 merge 阶段拒绝，补丁静默无效，
   用户只看到「生效 1 项」却拍不出区别。
3. Morpho 的函数字节分布本身是结论：`MILsm*` 128 函数 / 50,406 B、`SoftGyro*` 53 / 27,098 B，
   对齐族合计 276 函数 / 109,946 B，占全部函数字节 304,164 的 36.1%；而合并族
   `EasyHDR_merge` 3 函数 / 3,352 B、`blend*` 3 / 1,984 B。多帧的难点在对齐不在合并。
   这条直接支撑本模块「night-multiframe 抬帧数才有意义，光调降噪参数白忙」的判断，
   但现在文档里没有依据。

## 二、成功标准

1. `tools/isp-params.py probe <文件…>` 能认出四种文件类型并摊开数值，认文件靠内容不靠文件名；
   对 `mi5c-rev/sysfiles/` 下四份原件跑通，`py_compile` 通过。
2. `night-tune apply` 对手动帧数做上界校验，超限时拒绝并给出依据与合法范围；
   自动模式与既有默认行为不变。
3. `project-docs/FIRMWARE.md` 新增一节，写清小米5c 松果平台的三组实证与「能借鉴什么」，
   每条标明来源是隔壁项目、本仓库无法复验。
4. `project-docs/STATE.md` 工具表加一行；`config/night-floors.list` 的 mergenumber 上限
   注释补上「库支持到 9、设备证据仍取 4」的分界。
5. `test/run-gates.ps1 -Fast` 六道门全过。

## 三、范围

### 做

- 新增 `tools/isp-params.py`（probe / dump / noise 三个子命令）。
- `system/bin/xcamctl` 的 `night-tune apply` 手动模式：mergenumber 上界 9、y_nr_level 上界 5。
- `project-docs/FIRMWARE.md`：新增「### 六、小米5c（松果平台）的三组实证」。
- `project-docs/STATE.md`：工具表加 `isp-params.py` 一行 + 用法块补一条。
- `config/night-floors.list`：mergenumber 上界的依据注释。

### 不做

- 不改任何档位的 `overrides.list`，不动 `night-floors.list` 的数值。
- 不改 `xc_night_floor_self` 的 4 / 5 上限 —— 那是设备证据，与库能力是两回事。
- 不把小米5c 的参数文件拷进本仓库。`xcam-camera` 不含任何 `.so` 与固件样本，
  拷进来也没法验证，还会撑大仓库。
- 不改 morpho XML 的写入路径与 `xc_patch_xml_floor`。
- 不改 `apk-info.py` / `gcam-re.py` / `hdrplus.py`。
- 不做 Morpho API 的参数写入 —— 那些 setter 只能在 JNI 层调用，本模块走不到那一层。

## 四、限制条件

- 小米5c 的样本全在隔壁 `mi5c-rev`，本仓库没有对应机型。工具只能保证「格式读对」，
  读不到的语义（单位、Q 格式、行号与小波级的对应）一律标候选。
- 四份参数文件都没有公开格式文档。`ydns_param.txt` 的算法标识
  `CWaveletPyramidYUV420ProcessFilter_Hard` 只能说明它是小波金字塔 YUV420 降噪，
  各级阈值与曲线的物理单位无从确认。
- Morpho 的参数上界来自 `objdump` 反汇编。该文件有大量 `.hword` / `.word` 未解指令
  （Thumb-2 解码不全），立即数只能当候选，不当定论。
- 帧数上界 9 的解读本身是推断：`merge` 入口 `add.w r3, r8, #0x3ff` 后跟 `cmp r3, #9`，
  更像「掩码 + 比较」的取巧写法，r3 是否就是帧数没有寄存器级证明。所以校验写成
  「超过 9 拒绝」，并在文案里写清这是候选解读 —— 拒绝对用户无损，写进去静默无效才是损失。

## 五、开发计划

1. 写 `tools/isp-params.py`，四类文件各一个摊开函数 + 结论行。
2. 拿 `mi5c-rev/sysfiles/` 四份原件跑通，对着已读过的值逐项核对。
3. 改 `xcamctl` 手动模式校验。
4. 写 FIRMWARE.md 新节、STATE.md 工具表、night-floors.list 注释。
5. `py_compile` + `run-gates.ps1 -Fast`。

## 六、风险与回滚

| 风险 | 处置 |
|---|---|
| 帧数上界校验挡住用户本来能用的值（比如某机型真能跑 12 帧） | 校验只拦手动模式；`-` 仍表示不动；报错文案给 `xcamctl rollback` 与「等实测」两条出路。真要越过就先在实测区加一行，再改校验 |
| `isp-params.py` 认错文件类型 | `classify()` 只认四种特征，认不出时打「认不出来」并原样输出，不猜 |
| 新增文档把推断写成实测 | 每条结论加来源标记；`isp-params.py` 的结论行凡是不确定的都带「候选」 |
| 门禁因新增文件失败 | `test/check-scripts.ps1` 不扫 `tools/`，`build.ps1` 明确 `tools/` 不入包，理论无影响；失败就回滚该文件 |