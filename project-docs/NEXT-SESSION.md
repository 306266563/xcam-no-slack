# 新会话从这里开始

> 这是一页纸的交接起点。**详细背景看 `docs/PROJECT-STATE.md`**（21 KB，含全部实证与教训）。

---

## 项目一句话

**相机不摆烂**（`xcam_no_slack`）—— Magisk / KernelSU 模块，
**在拍照管线之外**，只改管线读取的条件（属性、配置数值）。
纯离线，无联网，无代码注入。

- 路径：`C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-camera`
- 测试机：小米 MIX 2S（`polaris` / sdm845），KernelSU
- 用户偏好：**要诚实、不接受推测当结论、兼容第一、要更新日志**

---

## 当前状态：**功能完好，可以用**

```
dist\相机不摆烂-v1.0.0-20261003-1705.zip   507 KB
SHA256: 1d95b64c64d28e0caa3cf26f0f32544b0d787d622633fe9fb866782640b58985
```

**三道门全绿**（打包时自动跑，不过就不出包）：
```
语法守门 17  →  bash -n 16  →  功能验证门 12
```

**设备实测已确认正常**：
- 逐颗摄像头识别：主摄 IMX363 / **超广角: 无** / 长焦 s5k3m3 / 前置 ov5675
- morpho 读取：`morpho_lowlight4.0.xml`，机型段 `polaris`，两摄像头全部 1 帧
- 摄像头数量：后摄 4 颗 + 前摄 1 颗

---

## 待办（按建议顺序）

### ① 修「光圈」显示为空（小，已定位到具体代码）

**根因已确认**，见 `PROJECT-STATE.md` 的**附三**（含可直接用的 awk 代码）。

实际数据结构：
```
156:    Facing: Back
221:      android.lens.info.availableApertures (90000): float[1]
222:      [1.8]                                     ← 值在下一行
```

**只是展示项，不影响任何功能。**

### ② 让「全摄像头 sensor 列表」成为公共能力（中，有明确做法）

**问题**：`xcamctl status` / `xcamctl resolve` 里只显示**主摄** sensor：

```sh
xcamctl:106   printf 'sensor     : %s\n' "$(xc_sensor_guess)"     # status
xcamctl:289   printf '  %-12s : %s\n' 'sensor' "$(xc_sensor_guess)"  # resolve
```

**这不是 bug** —— `xc_sensor_guess` 的设计目标就是"找出**主摄**型号"
（sysfs → dumpsys → 机型注册表，三条路都只返回一个值）。

**但**完整四颗摄像头的列表**只存在于 `xcam-night` 第 1 节**里，
因为那段"按角色匹配 sensor"的逻辑（约 40 行）是**内联写在 xcam-night 里的**，
**没做成公共函数** → `xcamctl` 想用也用不上。

**这是真实的设计缺陷**：`xc_sensor_desc` / `xc_sensor_role` 已经在公共库了，
唯独"列出所有摄像头"这一块留在了使用处。

#### 做法

在 `xcam_common.sh` 里加一个公共函数（放在 `xc_sensor_role` 附近）：

```sh
# 输出（|分隔）：角色|sensor型号|规格说明
# 角色取值：主摄 / 超广角 / 长焦 / 前置 / 未知
xc_cam_sensor_rows() {
    _main="$(xc_sensor_guess 2>/dev/null)"
    [ "$_main" = "unknown" ] && _main=""
    # 收厂商 tuning 表里的型号（滤掉 default 兜底项、去掉模组厂前缀）
    _sens_list=""
    for _s in $(xc_tuning_sensors 2>/dev/null) ; do
        case "$_s" in default|Default|DEFAULT) continue ;; esac
        case "$_s" in
            semco_*|primax_*|sunny_*|ofilm_*|qtech_*|liteon_*) _s="${_s#*_}" ;;
        esac
        [ -n "$_s" ] || continue
        case "$_sens_list" in *" $_s "*) continue ;; esac
        _sens_list="$_sens_list $_s "
    done
    _lc() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }
    _used=" $(_lc "$_main") "
    for _role in 主摄 超广角 长焦 前置 ; do
        _found=""
        [ "$_role" = "主摄" ] && _found="$_main"
        if [ -z "$_found" ]; then
            for _s in $_sens_list ; do
                case "$_used" in *" $(_lc "$_s") "*) continue ;; esac
                [ "$(xc_sensor_role "$_s")" = "$_role" ] && { _found="$_s"; break; }
            done
        fi
        if [ -z "$_found" ]; then
            printf '%s|无|\n' "$_role"
        else
            _used="$_used$(_lc "$_found") "
            printf '%s|%s|%s\n' "$_role" "$_found" "$(xc_sensor_desc "$_found")"
        fi
    done
}
```

**然后**：
1. `xcam-night` 第 1 节改成调它（**去掉内联的重复实现**）
2. `xcamctl status` / `resolve` / `cams` 也调它，显示全部摄像头

#### ⚠️ 注意

**这个改动要同时动 `xcam_common.sh`（加函数）和 `xcamctl`（改调用）** ——
正是上个会话最容易出错的两个文件。**务必**：
- 先固定恢复源：`7z e dist/相机不摆烂-*.zip system/bin/xcam_common.sh`
- 用 `edit` 工具，不用行号
- **每改一步立刻 `bash -n`**，不过就还原，不硬修
- 全部改完跑 `build.ps1`（三道门）

**建议与 ① 一起做** —— 都要改 `xcam_common.sh` 的 sensor 相关区域，
**一次改完一次验证**，比分两次改风险低。

### ③ 档位文档（纯文档，零风险）

`profiles/*/overrides.list` 要说明：
- 每个配置项**对应什么功能**
- **各档位之间的区别**

`config/xcam.conf` 要**检查错别字**。

### ④ 删冗余/过期/重复代码

**⚠️ 必须小步走 + 每步跑三道门。** 见下方"血泪教训"。
**前面几项做完再动这个。**

---

## ⚠️ 血泪教训：改文件的方式

**上个会话我因为文本替换弄坏文件 9 次**，最严重一次**删掉 1092 行**
（`xc_common.sh` 1977 → 885 行）。

| 弄坏了什么 | 怎么坏的 |
|---|---|
| `night_prop_patterns` 少 `}` | 导致 3 个函数被吞，`sh -n` 查不出 |
| `RISK_LEVEL` 门控被删 | 重写分支时连带删掉（**安全机制失效**） |
| `xc_sensor_desc` 被删 **2 次** | 替换范围把它包进去 |
| `bash-check.ps1` 调用被删 | 撤下另一段时连带 |
| `printf` 引号被拆坏 | `.Replace()` 边界错 |
| **`xc_common.sh` 删掉 1092 行** | **"搜首行+搜末行"定位，搜不到→索引退化成 0** |

### 必须遵守的规则

1. **优先用 `edit` 工具**（字面匹配），**不要用行号**
2. 非要用行号时，**必须先断言边界内容符合预期，不符立刻退出**
3. **改完立刻 `bash -n`**，不过就**立即还原，不硬修**
4. **先把恢复源固定好**：
   ```
   7z e dist/相机不摆烂-*.zip system/bin/<文件>
   ```
   **这是救命手段 —— 上个会话用了两次。**
5. **诊断输出不要截取** —— 曾用 `grep` 只挑关键行，把证据滤掉了，白查好几轮

---

## 本地验证（不用刷机）

```powershell
cd C:\Users\1\Documents\deepseek-harness\default-workspace\xcam-camera
pwsh -File rust\check.ps1              # Rust 50 项
pwsh -File test\bash-check.ps1         # 真 bash 跑 sh -n（权威）
pwsh -File test\check-functions.ps1    # 功能验证门（查函数被删/门控丢失）
pwsh -File test\lint-profiles.ps1      # 档位 lint
pwsh -File build.ps1                   # 打包（自动跑三道门，不过就中止）
```

**关键**：本地有真 bash → `D:\Git\bin\bash.exe`
**判据与设备上的 `sh -n` 一致** —— 不要手写 shell 解析器（试过，至少 3 次误报）。

---

## 设备验证

刷 `dist\诊断包\统一验证.zip`（安装为独立 ID `xcam_verify`，**不会覆盖正式模块**），
然后把 `/sdcard/xcam-verify-*.txt` 发回来。

---

## 环境备忘

| 项 | 值 |
|---|---|
| 真 bash | `D:\Git\bin\bash.exe` |
| 7-Zip | `D:\7-Zip\7z.exe` |
| Python | `C:\Users\1\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe` |
| MIX 2S 固件 | `D:\mix2s刷机包\polaris_images_OS4.0.0.31...\images\` |

**注意**：PowerShell 对 `${}`、`$rel:`、嵌套中文引号、反引号很容易出错 ——
**把 shell 写到文件里再执行，不要塞进 PowerShell 字符串。**
