# PRD v1.8.14 —— 徕卡主题联动：新成片自动叠加水印

状态：已实现、未发版（版本 1.8.14 / 11814）。日期：2026-12-29

## 一、问题

v1.8.13 的水印是离线后处理：`xcamctl lut m9 --watermark` / WebUI「给最近一张加水印」
都是**用户手动点一次**才跑。用户实际想要的是：**开了徕卡主题（`ENABLE_LEICA_THEME=true`）
之后，相机新拍出来的照片自动带上徕卡水印**，而不是再手动去点那个按钮。
用户反馈「生效逻辑为什么不弄成开启徕卡主题水印那个开关生效，那你这个开关不是冗余了」
——同意把两者绑起来，但相机 HAL 没有给后处理留任何回调（`xcamctl` 里没有监听相册的钩子）。

## 二、成功标准

1. `ENABLE_LEICA_THEME=true` 时，相机拍出的**新 JPEG 成片**在落盘后数秒内自动叠加水印，
   生成 `原名_wm.jpg`（不调色只加水印，与 v1.8.13 手动「给最近一张加水印」一致）；
   原始照片**不修改、不删除**。
2. `ENABLE_LEICA_THEME=false`（或模块被停用）时不生成任何水印文件，不后台运行。
3. 开机后自动生效，无需用户手动点按钮；模块卸载/停用时监听自动退出。
4. 已存在的水印文件不重复生成（同一张照片按文件名去重）；派生图 `_wm` / `_m9_wm` /
   `_m3_wm` 不参与触发，避免自激循环。
5. 实现不修改相机 APK / HAL；不依赖相机回调（系统没有）；只读相册目录 + 调随包 native。
6. 新增开关 `ENABLE_AUTO_WATERMARK`（默认 `true`），可单独关掉自动叠加，不影响主题本身。

## 三、范围

做：
- `system/bin/xcamctl` 新增 `autowm [watch|once|on|off|status]`：
  - `watch`：前台循环（由 `service.sh` 开机后台拉起），轮询相机成片目录；
  - `once`：扫一遍当前目录，给尚未有水印成片的照片补一张水印（幂等，用于测试/手动补）。
- `service.sh`：若 `ENABLE_LEICA_THEME=true` 且 `ENABLE_AUTO_WATERMARK=true`，
  以 `nohup ... &` 方式拉起 `xcamctl autowm watch` 常驻进程；停用时 kill 掉。
- 开关写进 `config/xcam.conf`；权限/路径/派生图规则复用 `xcamctl` 现有 `xc_lut_latest_photo` 同源逻辑
  （相机目录 `XCAM_LUT_CAMERA_DIR`，默认相机真实成片路径）。
- 主机可测：测试用假目录 + 假 xcam-lut，覆盖「开关开=触发、开关关=不触发、旧照不重复、
  派生图跳过、开机拉起/停用杀掉」。
- 版本号 1.8.14 / 11814（module.prop、update.json、changelogs/v1.8.14.md、changelog.md）。

## 九、执行记录（2026-12-29）

- M1 主机实现：`system/bin/xcamctl` 新增 `xc_cmd_autowm` 与 `xc_autowm_once` / `xc_autowm_watch` / `xc_autowm_stop`；
  `service.sh` 按 `ENABLE_LEICA_THEME` 与 `ENABLE_AUTO_WATERMARK` 拉起/停止；`config/xcam.conf` 增 `ENABLE_AUTO_WATERMARK=true`；
  `disable` 与 WebUI `toggle ENABLE_LEICA_THEME` 联动停/启轮询。首次启用以 `run/autowm.state` 记基准 mtime，旧照不补；
  已有 `_wm` 成片不重复生成，派生图不进遍历。
- M1 附带修复（用户反馈）：`webui recommend off` 不再写 `RECOMMEND_ON=false`，用户不手动关就不会被自动关掉。
- M2 门禁：新增 `test/test-autowm.sh`（13 项全过）；`test/test-lut.sh` 65/0；`test/lut-native-gate.ps1` 98/0；
  `test/run-gates.ps1` 登记「自动水印」门（41 道）；`test/check-update-json.ps1` 25/0。
- M3 文档：`README.md` §7.6.2、`changelogs/v1.8.14.md`、`changelog.md`、`project-docs/STATE.md` 已同步。
- 未验边界：无 adb 在线设备，端上自动水印与推荐档行为未做真机实测。

不做：
- 不改相机 HAL / APK，不写相机属性以外的系统设置；
- 不加相机拍摄事件回调（系统没有公开接口，只能轮询相册目录）；
- 不自动调色（只叠水印；调色仍走手动 M9/M3 按钮）；
- 不处理 RAW / HEIF / PNG，只处理 8 位 JPEG（与 v1.8.13 一致）；
- 不覆盖原图、不删除原图、不改用户已有照片；
- 不常驻到内存吃满：轮询间隔默认 2 秒，空闲时开销只是一次目录 stat；
- 不在 `ENABLE_LEICA_THEME=false` 时保留任何后台进程。

## 四、限制条件

- 轮询不是事件驱动：成片落盘到叠加完成有 ≤ 一个轮询周期的延迟（默认 2s）+ native 运行时间。
- 相册目录里一次性出现大量照片时（如导入），`once` 会给每张生成 `_wm.jpg`；`watch`
  对超过上限（默认 50 张/轮）只处理一批，避免卡顿。
- xaga 等机型上 `ENABLE_LEICA_THEME` 生效但相机不直出水印——离线自动叠加正是补这个缺口，
  但结果仍是「后处理叠加」，不宣称等同原厂直出。
- 需要 root 才能读写相机成片目录与启动常驻进程（模块本身即 root 环境）。

## 五、开发计划

1. 读现有 `xcamctl` 中 `xc_lut_latest_photo` / 相机目录常量 / 配置开关的写法，照抄同一套。
2. 写 `xc_cmd_autowm`：
   - `watch`：`while true; do once; sleep 2; done`（带 `PCI_PID` 文件防重复起两个、带 TERM trap）。
   - `once`：遍历目录（只看顶层 JPEG），跳过派生图、跳过已有同名 `_wm` 的、只处理
     mtime 在启动后或最近 N 分钟内变化的，生成 `原名_wm.jpg`。
3. `service.sh` 开机段按开关拉起/不拉起；`xcamctl autowm status` 报告是否在跑。
4. `config/xcam.conf` 加 `ENABLE_AUTO_WATERMARK=true`，并进开关校验/注释（`xcamctl conf` 的合法键列表）。
5. 测试 `test/test-autowm.sh` + 接进 `run-gates.ps1`；主机跑。
6. 版本号与 changelog/README/STATE/PRD 同步；交叉编译 `system/bin/xcam-lut` 不必重编（本次不改 C）。

## 六、验收

- `xcamctl autowm once` 在主机假目录里：新照片生成 `_wm.jpg`，二次运行不重复生成，
  `_wm` 派生图不触发，原图字节不变。
- `xcamctl autowm on/off` 读写 `ENABLE_AUTO_WATERMARK`，`status` 如实报告。
- `service.sh` 在 `ENABLE_LEICA_THEME=true` 且 `ENABLE_AUTO_WATERMARK=true` 时拉起 watch 进程，
  任一为 false 时不拉起；模块停用目录存在时退出。
- 主机门禁全过；README / changelog / STATE / PRD 同步。
