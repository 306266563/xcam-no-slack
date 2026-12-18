# Xiaomi Mi 10（umi）设备采集记录

采集日期：2026-12-17  
来源：XCam v1.5.0 设备日志包  
状态：**已采集，未完成参数实拍验证**

## 设备身份

| 字段 | 采集值 |
|---|---|
| 设备代号 | `umi` |
| 品牌 | Xiaomi |
| `ro.product.model` | `2509FPN0BC` |
| `ro.board.platform` | `kona` |
| `ro.hardware` | `qcom` |
| ABI | `arm64-v8a` |
| Android | 17 / API 37 |
| MIUI/HyperOS 标识 | `V816` |

`ro.product.model=2509FPN0BC` 与设备代号及 HAL 文件名不一致，可能是移植 ROM 的产品属性覆盖值。本模块对已登记设备优先使用设备代号识别，不以该字段覆盖 `umi` 的硬件身份。

芯片识别：Snapdragon 865（SM8250）。`kona` 是平台标识，不能据此将设备判成 Snapdragon 870。历史相机参数族仍使用 `qcom-870` 作为兼容 profile key；它表示 SM8250 共用参数族，不表示精确芯片型号。

## 相机链路

日志显示以下服务处于运行状态：

- `cameraserver`
- `vendor.camera-provider-2-4`

已观测到的相机模块属性：

| 相机角色 | 传感器型号 | HAL 模组文件 | Vendor ID |
|---|---|---|---|
| 后置主摄 | Samsung S5KHMx | `umi_semco_s5khmx` | `03` |
| 后置超广角 | OmniVision OV13B10 | `umi_sunny_ov13b10` | `01` |
| 后置深度 | GalaxyCore GC02M1 | `umi_sunny_gc02m1_depth` | `01` |
| 后置微距 | GalaxyCore GC02M1 | `umi_sunny_gc02m1_macro` | `01` |
| 前置主摄 | Samsung S5K3T2 | `umi_sunny_s5k3t2` | `01` |

传感器角色来自 `persist.vendor.camera.mi.module.info`、`persist.vendor.camera.mi.module.infoext`、各角色的 `.info` 属性及 HAL 文件名。日志中的 fuse ID 不写入仓库，避免保存设备唯一标识。

## 相机配置与挂载

| 路径 | 状态 |
|---|---|
| `/vendor/etc/camera` | 存在、只读 |
| `/vendor/etc/camera/camxoverridesettings.txt` | 存在 |
| `/vendor/etc/camera/sceneDetection.xml` | 存在 |
| `/odm/etc/camera` | 存在、只读 |
| `/odm/etc/camera/camerabooster.json` | 存在 |
| XCam overlay | 日志采集时未生成 |

日志同时列出了与 UMI 对应的 CamX sensor module / tuned 文件。它们可用于后续设备指纹和配置匹配；文件存在不代表应当修改这些二进制 tuning 数据。

## v1.5.0 暴露的问题

1. **SoC 文案误导**：`kona` 映射到历史 `qcom-870` 参数族，旧日志把它称为 SoC 世代。v1.5.1 将精确芯片标签与参数族分开显示。
2. **机型名被 ROM 属性覆盖**：旧界面优先使用 `ro.product.marketname`，可能显示移植 ROM 的目标机型。已改为已登记设备代号优先。
3. **自检误报安装文件缺失**：安装器执行结束后，管理器可删除 `customize.sh`。运行时自检不应把它列为必需文件；v1.5.1 已移除该检查。
4. **空白 profile 行产生空指令警告**：旧解析器跳过空字符串，却没有跳过仅含空格/制表符的行。v1.5.1 已规范化首尾空白并增加回归覆盖。
5. **配置写入失败**：v1.5.0 的设置写入在这台设备上返回失败；v1.5.1 改为原子 hard-link 锁，仍需在 Android 管理器的真实 root shell 上验证。

## 当前调参边界

日志中 `ENABLE_NIGHT_MULTIFRAME=false` 与 `persist.vendor.camera.overrideEnableMFNR=1` 同时出现。前者只关闭额外的 Morpho XML 夜景档；后者是基础档写入的 Qualcomm HAL 属性请求，应用会话参数可能覆盖它。属性读回为 1 不证明当前拍摄实际执行 MFNR。

本次采集不能证明某个 CamX 参数会改善 UMI 的成像，也没有提供同场景 A/B 照片。现阶段不为 UMI 建立包含未经验证的专属 tuning 值的设备档。

后续验证顺序：

1. 只读采集当前相机 App、HAL/配置指纹及属性现值。
2. 在不改 vendor 配置的前提下，验证 v1.5.1 的安装、自检、配置读写、日志导出和回滚记录。
3. 单项试验任何运行时属性前，先备份原值，保持其他变量不变。
4. 文件类 CamX/Morpho 参数必须先确认具体键、解析方式与本机 HAL 读取路径，再进行单项 A/B 和回滚测试。
5. 未完成实拍对比前，保持状态为“已采集”，不能标成“实机验证通过”。
