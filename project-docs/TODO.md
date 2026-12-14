# 待办清单

更新：2026-12-14  
目标版本：v1.5.0

## 发布前验证

- [ ] KernelSU 真机验证 WASM 主界面、HTML 降级页、Root Shell 回调、系统栏 Insets、触摸与滚动。
- [ ] APatch 真机验证 `enableInsets`、Root Shell 回调、顶部状态栏和底部导航安全区。
- [ ] Magisk 验证完整刷入、覆盖升级、开机服务、操作按钮和 root CLI；不宣称原生 WebUI 支持。
- [ ] FPatch / FolkPatch 按具体版本检查模块脚本、WebView Bridge 与 Shell 回调。
- [ ] Compose 与 HTML fallback 的状态图标共享路径定义，并按 LSPosed 原版核对视觉。
- [ ] 对各 SoC 和已登记设备补充 Android/HyperOS 版本、相机 App 版本、sensor 与 vendor 组合的实测记录。
- [ ] 对拍照、夜景多帧、录像、温控和线程相关 profile 做设备内 A/B 测试，记录耗时、帧率、温度和相机稳定性。
- [ ] 真机验证覆盖安装、升级、旧模块目录迁移、重启、配置持久性、日志/备份保留及回滚。
- [ ] 完成 Windows PowerShell 构建与 ZIP 安装验证。
- [ ] 保持 README、SUPPORTED、STATE、CHANGELOG 与源码及发布包一致。

## 维护要求

1. 新增设备时同步更新 Rust 注册表、Shell 注册表、SoC 映射、profile 继承和测试 fixtures。
2. 设备代号识别、SoC 世代识别、profile 存在和实机验证分别记录，不把识别成功当作成像效果验证。
3. 未知平台、未知 sensor 或不存在的厂商键必须保留 unknown / skip 行为，不根据相似机型猜测。
4. MediaTek 的闭源 DWP tuning 不跨设备移植；仅启用有本机证据的运行时能力。
5. 修改厂商文件前必须有备份、原子替换、写后校验和可用的回滚路径。
6. 管理器兼容性分别验证安装脚本、开机服务、操作按钮、Root Shell Bridge、Insets 和 WASM 能力。
7. 发布包使用完整 ZIP；不要只替换 `webroot`。
