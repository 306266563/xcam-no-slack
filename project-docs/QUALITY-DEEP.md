# 深层画质增强（xcamctl quality-deep）

> 参数层能做的极限。成像算法在固件里，碰不到；这个命令把厂商暴露出来的
> 多帧 / 降噪 / 锐化 / 亮噪点 四个标签一起抬到可用的上限。

## 它改的是什么

`/vendor/lib/camera/components/etc/morpho_lowlight*.xml`（高通），四个标签：

| 标签 | 含义 | 方向 | 代价 |
|---|---|---|---|
| mergenumber | 多帧合成帧数 | 越大噪点越低 | 曝光时间线性增长，手抖糊、发热 |
| y_nr_level | 亮度降噪档 | 越高越干净 | 涂抹细节，最容易改坏 |
| sharpness | 锐化 | 越高越清楚 | 同时放大噪点 |
| spike_noise_level | 亮噪点抑制 | — | 影响有限 |

数值来源：`config/night-floors.list`（机型/世代实测或标注为推断的取值）。

## 用法

```
xcamctl quality-deep            # 只读体检：本机有没有 morpho、当前值、建议
xcamctl quality-deep plan       # 同上 + 能抬到哪
xcamctl quality-deep apply      # 启用 night-multiframe 档并应用（真实改文件）
xcamctl quality-deep status     # 应用后对照当前四标签
xcamctl quality-deep revert     # 停用并回滚最近改动
```

`apply` 做的事：
1. `RISK_LEVEL=file`、`ENABLE_NIGHT_MULTIFRAME=true`
2. `xcamctl apply night-multiframe`
3. 只读分区用户还要 `xcamctl overlay build` + 重启

## 本机实际

xaga（Redmi Note 11T Pro / mt6895）**没有 morpho 配置**，命令会直接说「本机改不了」并
说明原因（联发科走 Imagiq/mtkcam，参数在 dwp，能读不能改）。

## 边界

- 这不是「注入 ISP」。是改厂商允许改的参数值。
- 没有 morpho 的机型（多数联发科）这条路径无效，硬写也没用。
- 改动前有备份（xcam_apply 的 file| 记录），`revert`/`rollback` 可还原。
