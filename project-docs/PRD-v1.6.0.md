# PRD v1.6.0 —— 属性层前移到开机早期阶段、WebUI 精简与重排

## 一、问题

### 1.1 属性注入实际上"重启就白干"

现在的属性注入全部发生在 `service.sh`，而它开头有一段等待：

```sh
_wait=0
while [ "$_wait" -lt 60 ]; do
	_boot="$(getprop sys.boot_completed 2>/dev/null)"
	if [ "$_boot" = 1 ]; then break; fi
	sleep 2
	_wait=$((_wait + 1))
done
```

也就是说，模块要等到 `sys.boot_completed=1` 才动 `resetprop`。而 `persist.vendor.camera.*`、`vendor.camera.*` 这类属性是相机 HAL 在 `init` 阶段、`boot_completed` 之前就读进内存的。等模块写进去，HAL 已经拿旧值初始化完了，只有少数"每次拍摄现读"的键能沾上光。

结果就是用户看到的现象：**开机后手动 apply 一下有效果，重启后效果又没了**。

### 1.2 WebUI 上三个可直接砍的东西

- 「刷新状态」按钮：`quietRefresh()` 已经在切档、翻开关、后台 apply 之后自动同步，页面切回来也走静默刷新。这个按钮除了让用户多点一次，没有别的作用。
- 「液态玻璃」开关：底栏本来的设计就是玻璃胶囊，关掉玻璃只是让它变成一块灰板，没有使用价值。留着等于给一个错误选项。
- 两者对应的 CSS 分支和 `localStorage` 键，都是多余状态。

### 1.3 设置页与首页的排版问题

- 设备/相机/状态三张卡是单列 `kv` 直排，一屏塞不下，滚动很长。
- 底栏 `docked`（贴底）规则写在玻璃规则**之前**，所以一旦开玻璃，贴底条会被玻璃背景覆盖（同为 0,2,1 特异性，玻璃规则在后）。
- `.tabbar` 上方有一行重复注释。

## 二、成功标准

1. 开机后**不做任何手动操作**，相机 HAL 起来时属性已经是模块的值。判据：`run/applied_props.txt` 里有记录，且 `dmesg`/`logcat` 里 HAL 加载时读到的值等于档位值。
2. 属性注入不再依赖 `sys.boot_completed`。
3. WebUI 设置页不存在「刷新状态」按钮、不存在「液态玻璃」开关，页面上没有 `xcam.glass.v2` 残留。
4. 悬浮底栏开关仍然有效；关掉后底栏贴底、纯色、无玻璃模糊。
5. 首页 kv 两列排布，信息密度提高，不再出现一屏只放三张长卡。
6. 全部门禁通过，`verify-zip` 通过，包可刷。

## 三、范围

### 做

- 新增 `post-fs-data.sh`：只跑属性类条目（`prop` / `prop-set` / `prop-if-exists`），在 HAL 之前完成注入。
- `xcam_apply.sh` 增加 `XC_PROP_ONLY=1` 模式：非属性类条目整段跳过，不改文件、不碰 thermal、不生成 overlay。
- `service.sh` 保留原职责（文件类、thermal、overlay、版本指纹、熔断），属性部分允许重复注入（幂等）。
- WebUI 删刷新按钮、删玻璃开关，玻璃质感改为底栏默认形态。
- WebUI 首页 kv 改两列、设置页重排、CSS 去重。
- 版本 1.6.0 / 11600，README、CHANGELOG、update.json 同步。
- 门禁脚本清单补上 `post-fs-data.sh`，`verify-zip` 增加对应断言。

### 不做

- 不改档位内容、不动 `profiles/`。
- 不改 `RISK_LEVEL` 三级语义，不改熔断逻辑。
- 不做属性持久化写入磁盘（`persist.*` 的实际持久化值不动）—— 那会跨设备、跨 ROM 留垃圾。
- 不动 Rust 参考实现、不动 `tools/`。
- 不改成常驻 daemon（不需要，`post-fs-data` 一次性注入就够）。

## 四、限制条件

1. `post-fs-data` 是**阻塞式**阶段，任何 `sleep` 都会拖慢开机。脚本内禁止等待、禁止 `dumpsys`（服务未起）、禁止 `find` 全盘扫描。
2. 该阶段失败绝不能影响开机：所有路径都要 `|| exit 0` 兜底。
3. `resetprop` 在三个管理器（Magisk / KernelSU / APatch）的 `post-fs-data` 阶段都可用，但找不到时必须安静退出，不报错刷屏。
4. `post-fs-data` 时 `/data` 已挂载，`run/applied.conf`、`run/applied_props.txt` 可读写。
5. 回滚语义不变：`applied_props.txt` 仍然只记原始值，`xcamctl rollback` 仍然能撤销。

## 五、开发计划

1. 写 PRD（本文件）。
2. `xcam_apply.sh` 加 `XC_PROP_ONLY` 分支。
3. 写 `post-fs-data.sh`。
4. 改 `service.sh`：加一段说明，指明属性已由前阶段完成，本阶段负责余下部分。
5. WebUI：删按钮、删玻璃、改 CSS、重排、去重。
6. `customize.sh` 权限、`build.ps1` / `build.sh` 打包清单、各门禁清单、`verify-zip` 断言。
7. 文档与版本号。
8. 跑全量门禁 → 打包 → 提交 → 发 Release。

## 六、风险与对策

| 风险 | 对策 |
| --- | --- |
| `post-fs-data` 里 resetprop 不可用，属性没注入 | `service.sh` 保留原注入路径，作为第二道兜底；两次都幂等 |
| 早期阶段读不到 `run/applied.conf`（解密延迟） | 配置缺失时 `xc_conf` 回落到 `config/xcam.conf` 默认值；读不到档位名就用 `safe-defaults` |
| 阻塞开机 | 脚本内零 `sleep`，只有一次档位解析 + 几十条 `resetprop`，实测开销在百毫秒级 |
| 玻璃默认开启后低端 WebView 卡顿 | 玻璃只作用在 54px 高的底栏上，`backdrop-filter` 单层；关掉悬浮底栏即无模糊 |