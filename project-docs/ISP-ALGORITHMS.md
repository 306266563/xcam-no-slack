# ISP 前段算法参考（tools/isp-basic.py）

> 离线参考实现，不是真机 ISP。真机 ISP 在联发科/高通固件里，闭源，改不了。
> 本文件是「可跑、可验证」的教学/对照用实现，供参数调优时看链路形状。

## 流水线（从 Bayer 到可看图像）

```
Sensor Bayer(RGGB)
  -> blc      黑电平校正（减 OB 均值）
  -> demosaic 去马赛克（双线性 RGGB -> RGB）
  -> awb      白平衡（Gray World 增益）
  -> gamma    伽马/色调映射（查表 LUT）
  -> usm      增量锐化（I + amount*(I-blur)）
  -> denoise  双边去噪（保边）
```

## 每个算子

| 算子 | 作用 | 关键参数 | 复杂度 | 备注 |
|---|---|---|---|---|
| `blc` | 减黑电平 | `--black`（缺省取四角 3x3 均值） | O(HW) | 黑电平是 sensor 读出底噪，不减会偏灰 |
| `demosaic` | RGGB 双线性插值 | `--pattern rggb` | O(HW) | 双线性快、有颜色伪影；边缘自适应是后续增强 |
| `awb` | Gray World | 无（自动）/ `--gain r,g,b` | O(HW) | 假设场景平均为灰；色卡场景会偏 |
| `gamma` | 线性→显示 | `--gamma`（默认 2.2） | O(HW) | 查表 1024 档；与 hdrplus 的 2.2 近似一致 |
| `usm` | 锐化 | `--amount`、`--radius` | O(HW) | 只作用亮度，按比例缩放色度避免色噪放大 |
| `denoise` | 双边去噪 | `--sigma-s`、`--sigma-r` | O(HW·k²) | k=2*ceil(sigma_s)+1，小窗逐像素加权 |

## 用法

```
python tools/isp-basic.py --list
python tools/isp-basic.py run in.png --out out.png --ops awb,gamma,usm
python tools/isp-basic.py step gamma in.png --out out.png --gamma 2.0
python tools/isp-basic.py selftest
```

- `run` 串链路，`step` 单步；参数不传用默认。
- 自测断言 6 项：blc 最小值≈0、blc 整体下降、demosaic 三通道、demosaic 灰阶近灰、awb 三通道均值接近、gamma 单调+端点、usm 梯度增大、denoise 方差下降。

## 边界（必读）

- 这是**成片/中间图**上的离线处理，不是 RAW 域的相机 ISP。
- 真正决定「泛白/噪点」的是 RAW 上的 AWB + 多帧合成 + 噪声模型——在固件里，改不了。
- 本工具只做「可读、可跑、可验证」的参考实现，不承诺提升相机画质。
