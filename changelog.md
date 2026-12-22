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
