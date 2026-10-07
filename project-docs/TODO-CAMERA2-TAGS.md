# 待办：从 AOSP 标签表扩充 Camera2 元数据读取

> 记录时间：v1.0.1 周期
> 状态：未做。需要改 `xc_camera_list` 的 awk 解析器，属高风险区，单独做。

## 为什么值得做

模块现在只解析 4 个 Camera2 标签：

```
android.lens.info.availableApertures
android.lens.info.availableFocalLengths
android.sensor.info.physicalSize
android.sensor.info.pixelArraySize
```

`camera_metadata_tags.h`（AOSP，`system/media/camera/include/system/`）
里有完整的 `android.*` 标签定义，其中几个能直接改善现有功能：

| 标签 | 用在哪 |
|---|---|
| `android.sensor.info.sensitivityRange` | **把 morpho camera id 映射从"推断"变成"比对"**（见下） |
| `android.sensor.rollingShutterSkew` | 卷帘快门时序，与"抓拍糊"相关，可写进 `xcamctl boot` 的诊断 |
| `android.control.aeAvailableModes` | 判断本机是否有 OFF/ON_AUTO_FLASH 等模式 |
| `android.lens.info.hyperfocalDistance` | 对焦诊断 |

## 最关键的一条：ISO 范围比对

**现状**：`xc_morpho_cam_summary` 从 morpho XML 里算出每颗摄像头的 ISO 档位范围，
然后靠"哪颗 ISO 范围最宽就是主摄"来**推断** morpho 的 camera id 对应哪颗真机摄像头。
这是有依据的推断，但仍是推断。

**改进**：Camera2 的 `android.sensor.info.sensitivityRange` 直接给出每颗摄像头的
ISO 范围。拿它和 morpho 里算出的范围**对一下**，就能确定映射，而不是推断。

好处：`night-multiframe` 现在写 `|主摄` 这种角色名，靠角色解析；有了直接映射，
可以写 `|morpho:0` 这类确定性引用，跨机型更稳。

## 风险与要求

- `xc_camera_list` 的 awk 解析器**改坏过两次**（一次是 `float[1]` 类型描述符被当成值，
  一次是旧版 `Available apertures` 同行写法漏匹配）。
- 现有两道回归门守着：`test/camera-parse.ps1`（解析器回归）、
  `test/camera-list-fallback.sh`（读取回退）。
- **动手前必须先补 fixture**：把新标签的真实 dumpsys 片段加进
  `test/fixtures/`，先让门禁能覆盖新字段，再改解析器。

## 参考

- AOSP `camera_metadata_tags.h` —— 全部 `android.*` 标签名与类型
- AOSP 会话参数文档 —— `org.codeaurora.qcamera3.sessionParameters.*`
- 模块内已有：`config/pipeline.list`、`project-docs/CAMX-KEYS.md`
