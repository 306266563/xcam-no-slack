# PRD：相机影像算法工具（离线参考实现 + 参数调优对照）

- 日期：2026-12-31
- 状态：**待用户批准**
- 触发：用户「帮我写点算法」→ 澄清后「我说的相机影像算法哈」→「全都要」

## 1. 问题

仓库里只有两个影像算法工具，都偏「处理」：
- `tools/hdrplus.py`：多帧对齐（相位相关）→ 噪声模型加权合并 → 局部色调映射 + USM；不覆盖面阵的经典 ISP 前段（黑电平、去马赛克、白平衡）。
- `tools/isp-params.py`：只解析松果 miR 的 ISP 参数文本，不产生图像变换。

用户要的是 ISP 全链路的基础算法参考实现，能离线对图像做处理、跟现有工具对照。
真机 ISP 在联发科/高通固件里，改不了；这里做的是**可跑、可验证的参考实现**，用于对照、学习和参数调试。

## 2. 目标（成功标准）

1. 新增 `tools/isp-basic.py`（单文件，numpy + Pillow）：六个经典 ISP 前段算子各自独立可调，
   `--list` 列出算子，子命令 `run` 串成链路、`step` 单独跑一步。
   - `blc` 黑电平校正：减 OB 均值（`--black` 指定或自动取四角）
   - `demosaic` 去马赛克：RGGB 双线性插值（可扩展边缘自适应）
   - `awb` 白平衡：Gray World 增益（R/G、B/G），可 `--gain` 手动
   - `gamma` 伽马 + 色调映射：查表 LUT，可 `--gamma`
   - `usm` 增量锐化：`I + amount*(I-blur)`，`--radius`
   - `denoise` 双边去噪：保边，`--sigma-s`/`--sigma-r`
2. 每个算子有自测用例：合成图输入 → 断言不变量（如 blc 后最小值≈0、gamma 单调、blc 常量偏移、awb 后三通道均值接近、usm 边缘差值>0）。
3. 与 `hdrplus.py` 的 `load/save/tonemap/unsharp` 复用同一约定（float32 0..1、Pillow 读写），不重复造读写。
4. PRD 写完 → 用户批准 → 才动代码；改动落 `tools/` + `project-docs/`，不碰 `system/`、`native/`、`webroot/`。
5. 不联网、不引新依赖（只用 numpy + Pillow，仓库已有）。

## 3. 范围

做：
- 新增 `tools/isp-basic.py`（含命令行 + 算子 + 自测 `selftest`）。
- 新增 `project-docs/ISP-ALGORITHMS.md`：流水线总览 + 每个算子的原理、参数、复杂度与参考出处一句话。
- 改 `project-docs/STATE.md` 记一笔。

不做：
- 不改仓库运行逻辑（`system/bin/*`、`native/`、`webroot/`）。
- 不做真机 ISP 固件级改动（联发科/高通；本仓库改不了）。
- 不做「调优参数经营」，不改 profile/配置（那是 `isp-params.py` 与配置的活）。
- 不 commit / 不 push（等用户另说）。

## 4. 限制条件

- 单文件、纯 Python；算法用 numpy 向量化，避免逐像素 Python 循环。
- 读图只吃 PNG/JPEG（Pillow 已有）；Bayer 输入用单通道 16bit 灰度图或 `.npy`。
- 每个算子的参数要有默认值，不给 `--` 就用默认；输出打印用了哪些算子与参数。
- 失败要明确报错（图找不到、Bayer 尺寸奇数等），不静默出错图。

## 5. 开发计划

1. 写 PRD（本文件）→ 用户批准。
2. 写 `tools/isp-basic.py` 骨架：`load/save` 沿用 hdrplus 约定；六个算子 + 自测。
3. 跑自测：合成图断言全过；再拿仓库里现有 preview 图做一次端到端。
4. 写 `project-docs/ISP-ALGORITHMS.md`。
5. 回归：`python -m py_compile`、自测、`test/run-gates.ps1` 若有 python 门也要过。

## 6. 风险与取舍

- Bayer 去马赛克默认双线性（快、简单、有颜色伪影）；边缘自适应是后续增强，先不开。
- 查表 gamma 是标量 LUT，不做 OETF/EOTF 精确 sRGB 分段曲线（那是 `hdrplus.py` 的 gamma=2.2 近似，保持一致）。
- 不追求画质最优，追求「可读、可跑、可验证」的参考实现。
