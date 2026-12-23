# dada 日志量化复测单（等真机）

目的：量化 `soc-qcom-8elite` 日志收敛是否减少 dada 上的相机日志量，不把「键写进去了」当成「开销降了」。
现状：截至 2026-12-23 本轮工作区没有连接设备，以下未实测；机主接上 Xiaomi 15（dada）后照做并填表。

## 步骤

1. 先记录环境与时间：`adb shell getprop ro.product.device`、`ro.build.display.id`、`date`。
2. 固定使用场景（例如冷启动相机 → 预览 30 s → 拍 3 张 → 返回桌面），记录每步开始/结束时刻。
3. **基线（原厂日志态）**：若此前已应用过档位，先 `xcamctl rollback` 还原到未收敛的原厂配置，并用 `xcamctl status`、只读查看 `camxoverridesettings.txt` 确认；重启相机，执行相同场景。结束立即停相机并收集这段时间的 `logcat -d -v threadtime` 与 `/data/vendor/camera/` 体积/文件清单。已回滚不了的状态不能冒充基线。
4. **处理**：放开文件门控（`xcamctl set RISK_LEVEL file`，否则 `file|` 条目会被跳过），`xcamctl apply device-dada`（别名档，继承 `soc-qcom-8elite`）后重启相机，重复同一场景；同样的时间窗与收集命令。确认 status 显示的是目标档而不是 safe-defaults。
5. **回退**：`xcamctl rollback`，确认 status 与文件值恢复原厂；保留原厂备份，失败则先恢复再继续。
6. 至少各做 3 轮，交替 B/T 顺序；不要同时开 `qcom-3a-dump`（它故意恢复大量落盘，会污染比较）。

## 记录表

| 轮次 | 顺序 | 档位 | logcat 行数 | logcat 字节 | camera 目录字节 | camera 文件数 | 备注 |
|---|---|---|---|---|---|---|---|
| 1 | B | 基线 | 待填 | 待填 | 待填 | 待填 | |
| 2 | T | soc-qcom-8elite | 待填 | 待填 | 待填 | 待填 | |
| 3 | T | soc-qcom-8elite | 待填 | 待填 | 待填 | 待填 | |
| 4 | B | 基线 | 待填 | 待填 | 待填 | 待填 | |

判定：只有同设备、同场景、时间窗对齐时，logcat 字节/行数与目录写盘量的中位数差才写成收益。样本少或波动大于差值时，结论只能写「未观察到稳定差异」，不能外推到所有拍照负载。结果与原始摘要存 `project-docs/`，不要把整份含敏感标识的 logcat 提交。
