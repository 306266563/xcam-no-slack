## v1.8.0 成片 LUT 后处理 M9 / M3

### 新增
- 随包 arm64 原生 xcam-lut（Android API 21+）
  用随包 64³ LUT 对 JPEG 做真实三线性调色并另存
  不覆盖原片，不依赖相机 HAL 的调色通道
- 支持单张与目录批处理，跳过模块自己生成的成片
- xcamctl lut m9|m3 [latest|输入] [--out 输出] [--quality 1..100]
- WebUI 设置页新增「成片 LUT 后处理」卡片
  M9 / M3 各一个按钮，只处理相机目录最新原图

### 改动
- 保留 JFIF / EXIF（含 Orientation）/ XMP / ICC
  不保留未知元数据，质量默认 95，4:4:4 重编码
- 只支持 8 位 JPEG、arm64；RAW / HEIF / PNG / 视频不支持
  原厂相机不会自动调用 LUT，也不保证与徕卡 HAL 逐像素一致
- 版本 v1.8.0 / 11800

## v1.7.1 apply 解析去 tr 依赖 / 徕卡效果边界提示

### 修复
- WebUI 切档后所有档位报「未知指令: 」且生效 0 条
  apply 脚本的行和指令名归一化不再调用 tr，改用纯 shell 参数展开
  外部环境提供的 tr 不认 [:space:] 字符类也不会再把指令名抹空
- 未知指令告警附上原始行文本
  空指令名、拼写错误、分隔符问题可直接定位

### 改动
- 开启任一徕卡开关时，status 与 apply 摘要增加徕卡通道判定
  本机无 legend LUT 调色通道时明确写只有主题属性生效
  M9/M3 不会有色彩效果
  HAL 带通道时 status 写明通道存在
- leica-m9 / leica-m3 在 RISK_LEVEL=safe 或 ENABLE_LIB=false 时
  status 与 apply 摘要写明「已跳过文件层（需要 lib）」
  LUT 未写入、只有主题属性生效
- 版本 v1.7.1 / 11701

## v1.7.0 徕卡主题 / 传奇一瞬 M9 / M3

### 新增
- 三个开关，默认全关：徕卡主题、徕卡 M9、徕卡 M3
- WebUI「配置」页与 xcamctl set 均可改，切完自动后台 apply
- 徕卡主题写入三个 theme 属性，相机 App 启动时读取
  决定水印环境与传奇一瞬入口
- 徕卡 M9 / M3 继承主题，各带一份 64³ 3D LUT
  每份 786432 B

### 改动
- xcam_apply.sh 的 add：先找 local/，找不到回退随包 assets/leica/
- 只读分区写进模块叠加层，由 magic mount 开机盖上，重启生效
- 新增 xc_leica_overlay_sync()：开关关掉时删除叠加层
  避免关了开关重启后仍被盖着

### 注意
- 不改相机 APK、不 hook、不 patch，也不碰底层分区写 build.prop
- 是否真的出水印 / 专属入口 / 传奇一瞬
  取决于 ROM 的相机 App 与 HAL
- 改完需划掉相机重开；只读分区装上 LUT 后需重启
