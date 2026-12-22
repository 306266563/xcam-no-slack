# PRD v1.8.2 相机版本号回退修复

状态：已实现，完整门禁、构建与发布验收
日期：2026-12-23
目标版本：v1.8.2 / 11802（追加修复，不另升版本）

## 一、问题

用户反馈更新后 WebUI 的「相机版本」显示「未知」。旧解析只按 `versionName=` 取首个
空白前的文本，若等号后先出现空白会把真实值删空；`null`/`Unknown` 等占位值会被当作
合法版本；`com.android.camera` 即使只是空壳或只读得到 `versionCode`，也会让候选
循环提前返回，遮住后续真实相机包。主机此前只使用无行内空白的合成 dump，未覆盖这些
格式差异，且没有真机现场 dump，不能把某一个原因说成已实测根因。

## 二、成功标准

1. `versionName` 使用 `=` 或 `:`、分隔符两侧有无空白都能取到实际值，不把后面的
   `minSdk` 等字段拼进版本。
2. `null`、`Unknown`、N/A、包名冒充值不作为版本展示，也不写入缓存。
3. 有可用 `versionName` 时优先展示；没有时展示真实纯数字 `versionCode`，包括只有
   `dumpsys`、只有 `cmd package dump`、或仅 `pm list packages --show-versioncode`
   可用的环境；任何真实版本都拿不到时才保留「未知」。
4. 首个固定候选为空壳或只含版本码时继续查后续候选，不让占位包遮住真实版本。
5. 缓存仍只接受合法三元组；旧脏缓存会重算覆盖。WebUI、Action、xcamctl 共用修复。
6. 补齐模拟器 PATH 不含系统目录时的命令定位；保持 Linux 主机回归与 Android sh 语法兼容。

## 三、范围

### 本次做
- `system/bin/xcam_common.sh`：新增行属性取值 helper；强化 `xc_cam_pkg_fields` 的
  PATH、格式、占位值、数值校验和多来源兜底；改造 `xc_cam_pkg_version` 候选选择与
  `versionCode` 展示回退。
- `test/test-cam-info.sh`：新增空白分隔、`null`/`Unknown`、空壳后续候选、仅版本码、
  pm 清单兜底与数值截断回归；保留旧脏缓存测试。
- 文档同步根/项目 changelog 与本 PRD。

### 本次不做
- 不改相机 APK、Xposed/HAL、模块版本号或 WebUI 协议/布局。
- 不伪造版本；没有可验证数据时继续显示「未知」。
- 不把主机合成测试当成真机验证；本轮未取得真机 `dumpsys` 现场文本。

## 四、实现

1. `xc_cam_field_value <raw> <key>`：先剥属性名，再跳过空白与首个 `=`/`:`，只取
   首行首 token；避免 `minSdk=29` 被误当值。
2. `xc_cam_pkg_fields`：临时补齐系统 PATH 并在返回前恢复；从 `dumpsys package`、
   `cmd package dump` 读两字段，版本码缺失时再试 `cmd package list` 与
   `pm list --show-versioncode`；版本码只保留数字，版本名拒绝占位与包名。
3. `xc_cam_pkg_version`：优先返回有版本名的候选；记录首个真实版本码兜底与首个已安装
   包兜底，全部候选结束后按优先级输出。

## 五、验证与限制

运行 `test/test-cam-info.sh`、相关 WebUI 状态/性能测试、静态 shell 检查与完整构建门禁；
最终数字以构建记录为准。真机需安装后打开 WebUI 确认相机版本不再为「未知」，并用
`xcamctl status` 交叉核对版本名或版本码。
