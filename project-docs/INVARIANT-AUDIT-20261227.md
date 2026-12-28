# xcam-camera 隐式不变量审计报告

- 日期：2026-12-27
- 对象：`system/bin/xcam_common.sh`（3457 行、126 个函数）为主，含 `xcam_apply.sh` 对它的调用约束、`config/*.list` 与 `profiles/*` 数据文件
- 探针：`test/invariants/prop-invariants.sh`（可重复执行，全部写操作落在临时 `MODDIR`，不碰仓库与真机）
- 原始证据：`project-docs/invariant-audit-evidence.txt`（探针 stdout 全文，末行 `SUMMARY`）
- 结论：**抽取并执行验证 40 条隐式不变量——23 条在探针覆盖域内无反例，17 条找到可复现反例。** 未修改任何产品代码。

---

## 1. 范围与方法

**什么叫「隐式不变量」**：代码没有写成断言、但作者和调用方都默默依赖的性质。本报告把它们分成四类：

| 类型 | 含义 | 例子 |
|---|---|---|
| 值域类 | 函数输出永远落在某个集合/格式里 | `xc_platform` ∈ {qcom,mtk,exynos,unknown} |
| 代数律 | 重复调用、逆操作、顺序无关 | 同档重复 apply 不再抬温；+d 后 -d 还原 |
| 跨函数一致性 | A 的输出必须能被 B 吃掉 | `xc_cam_pkg_version` 的输出必须被 `xc_cam_tuple_parse` 接受 |
| 数据完整性 | 配置表/继承图自身成立 | night-floors 数值 ≤ 9；profiles 的 base 存在且无环 |

**方法**：逐段读码抽出候选契约 → 写成可执行探针。探针 `source` 真实 `xcam_common.sh`，用函数级 stub 替换 `getprop`（8 个 ro.* 属性可注入）、`dumpsys` / `cmd` / `pm`（版本字段可注入），在临时 `MODDIR` 下调用真函数。判定规则：

- `INV-HOLDS`：在探针覆盖的输入域内（有限字面表**穷举**全部 51 项；字符串属性做 150–900 组随机；写路径做边界 fixture）未发现反例。
- `INV-COUNTEREXAMPLE`：真实执行得到的反例，输入、输出、返回码都写在这一行里。

**诚实声明**：这不是 Coq/Lean 级别的机器形式化证明。对查表型函数（`C04`、`W13`）是穷举了全部字面分支，等价于 case 分析证明；对字符串类属性是随机 + 定向测试。下文「成立」一律指*探针覆盖域内无反例*。

**本轮未覆盖**：`webroot/` 前端 JS（约 408 KB）、`xcamctl` 4184 行里未走到的子命令、rust/native 组件、真机上对 `/vendor` 等分区的实际写入。

---

## 2. 反例（17 条，按主题分组）

### 2.1 配置写入路径（`xc_patch_override`，行 3069–3184）——最重的一组

**W08 键名被当成 ERE（扩展正则）去匹配**
陈述：key 应按字面匹配，不得命中别的键。
实测：`camxoverridesettings.txt` 内含 `vendorXcamera.log=1`；调用 `xc_patch_override <dir> "*.txt" "vendor.camera.log" 3`，返回 `rc=0 XC_PATCH_RESULT=changed`，文件变为：
```
vendor.camera.log=3
other=2
```
`vendorXcamera.log` 被 `vendor.camera.log` 顶掉（`.` 在正则里匹配了 `X`）。注释自己写过「点号是正则特殊字符」，但只转义了 grep，`sed` 的匹配模式仍用原始 key。

**W09 / W09b value 里的 `&` 被 sed 替换串展开**
陈述：写入文件的 value 应等于传入的 value。
实测（key=value 分支）：文件 `overrideLogLevels=1`，传入 value `a&b` → 写成
`overrideLogLevels=aoverrideLogLevels=1b`。
实测（XML 分支）：`<Setting name="someKey" value="1"/>`，传入 `a&b` → 写成
`<Setting name="someKey" value="aname="someKey" value="1b"/>`（`&` 展开成整段匹配，XML 直接坏掉）。
根因：`sed "s#...#...${_val}#"` 中 value 未对 `&`、`#`（分隔符）、`\` 做转义。两条分支都中招。

### 2.2 热配置写入路径（`xc_patch_thermal` 行 460–540、`xc_thermal_plan` 行 552–575）

**W01 不幂等：同一档位重复 apply 会累积抬高**
陈述：同一参数重复调用不应再改文件。
fixture：`[SS]` / `set_point 52000 54000 56000` / `set_point_clr 50000`，参数 `(+2000, cap=55000)`：
- 第 1 次 rc=0 → `set_point 54000 54000 56000`，`set_point_clr 52000`
- 第 2 次 rc=0 → `set_point_clr` 变成 `54000`（又抬了一次）
- 第 3 次 rc=3（终于贴顶）

根因：判据只有 `v + d <= cap`，没有「这个文件已经抬过」的状态；只要值还没顶到 cap，每次调用都会再加 d。而 `xcam_apply.sh:333–346` 的调用顺序是每轮 `xc_thermal_plan` → `xc_thermal_commit` → `xc_patch_thermal`，账本每轮重置，所以用户每次重新点应用同一档位，温度阈值都会继续往上走。

**W02 声称「严格逆运算」，实际正负不互逆**
陈述：`xc_patch_thermal` 注释（行 501 附近）承诺退回是抬高的严格逆运算。
实测：上面的 fixture 先 `+2000 cap=55000`，再 `-2000 cap=55000` → 文件为 `set_point 54000 54000 56000` / `set_point_clr 50000`；`set_point` 的第一个值留在 54000 不再退回（因为退的判据是 `v + |d| <= cap`，54000+2000>55000 不满足），而 `set_point_clr` 退回了。同一份文件两种格子两种行为，且与原始不一致。
补充：`grep` 全仓库，没有任何调用方传负 delta（`xcam_apply.sh:316` 明确拒绝非数字），这段负分支目前是死路径——但注释把它写成了质量承诺。

**W05 `xc_thermal_plan` 不满足交换律**
陈述：同一文件多条 thermal-raise 计划，最终取「最大抬高量」，应与登记顺序无关。
实测（同 delta、不同 cap）：先 `(/x/f, 4000, 55000)` 再 `(4000, 60000)` → 账本 `/x/f|4000|55000`；反序 → `/x/f|4000|60000`。同 delta 时只比 delta 不比 cap（`_pv > d` 才替换），cap 沿用先到者。
边界：不同 delta 时取大与顺序无关（2000/4000 两种顺序都得 `4000|60000`）✓；同参幂等 ✓。

### 2.3 自检与配置账本

**W11 `xc_verify_patch` 对行数膨胀只告警仍返回 0**
陈述：补丁后自检异常应返回非 0，让调用方回滚。
实测：1 行文件被写成 4 行，`before=2:1 after=8:4` → 只打一行 `补丁后行数从 1 增到 4，可能产生了重复行`，返回 `rc=0`。`xcam_common.sh:3139`、`3242` 的调用方看到 0 就认为自检通过。
（空文件被写空、文件消失则确实返回非 0 ✓，W11b。）

**W12 `xc_conf_set` 不保证每键单行**
陈述：applied.conf 每个键只有一行，`xc_conf`（读 `tail -1`）才有确定语义。
实测：预存两行 `ENABLE=true`、`ENABLE=false`，执行 `xc_conf_set ENABLE true` 后仍 2 行 `ENABLE=true`（grep 替换只改匹配行、不删除重复）。最终值对是因为读 tail；但文件会随历史累积。

### 2.4 版本字符串解析 / 缓存

**P05 `xc_cam_field_value` 在行内没有该 key 时仍返回非空**
陈述：`xc_cam_field_value <line> <key>`，行内找不到 key（或行是别的字段格式）应返回空。
实测：`('package:com.miui.camera versionName=1.0', versionCode)` → `package:com.miui.camera`；`('versionCode=5', versionName)` → `versionCode=5`；`('foo : bar baz', versionName)` → `foo`。不匹配时把整行原样透传到取首 token 的兜底分支。

**P06 `xc_cam_field_value` 不幂等**
`f('versionName=versionName=1', versionName)` = `versionName=1`；再 f → `1`。值里若本身含 `key=` 前缀会被逐轮剥掉。

**P03 `xc_cam_tuple_parse` 接受非良构包名**
只检查字符集 `[0-9A-Za-z._]` 与前缀，不检查点分段、首尾点。实测 `...|1|1`、`..|1|1`、`.|1|1`、`.a|1|1`、`a.|1|1`、`a..b|1|1`、`..a|1|1` 全部 rc=0 且 pkg 原样接受。

**P08 `xc_cam_pkg_fields` 的占位值过滤漏网**
名单只有 `NULL/UNKNOWN/N/A/n/a/未知`，且 `tr -d` 先把 `/` 删了，于是 `N/A`→`NA`、`n/a`→`na` 永远匹配不上；`None`/`none` 不在名单。实测 `N/A→NA`、`n/a→na`、`None→None`、`none→none` 都被当成合法版本号留下。

**P09 跨函数不一致：`xc_cam_pkg_version` 的输出不被自己的解析器接受**
`xc_cam_pkg_version`（行 1262–1309）在「包已安装但拿不到版本」的分支输出 `com.miui.camera|未知|未知`（行 1295，另有行 1303 兜底同样写 `未知`）；而 `xc_cam_tuple_parse`（行 1325）明确拒绝 `未知`。探针对该输出调用 tuple_parse → `rc=1`。依赖「输出可解析」的缓存写入分支因此永远存不进去。另注：`xc_cam_tuple_parse` 本身是有意拒绝字面 `未知` 的（防止把占位写进缓存），所以应改的是产出口。

### 2.5 平台 / SoC / 档位识别（`xc_platform` 262–286、`xc_soc_series` 288–324、`xc_device_tier` 328–338、`xc_oem` 253–258）

**C07 大小写敏感**
- `ro.board.platform=SM8550` → `unknown | SM8550 | unknown`；小写 `sm8550` → `qcom | qcom-8gen2 | flagship`
- `MT6989` → `unknown | MT6989 | unknown`；`Exynos9820` → `unknown`（小写 `exynos9820` 正常）
- `ro.soc.manufacturer=MediaTek` 在 bp=sm8550 时 → `qcom`（厂商词 `*mtk*` 命中不了 `MediaTek`，掉到 platform 串兜底）
- `xc_oem`：`brand=XIAOMI`→`other`、`brand=POCO`→`other`（匹配式是 `*[Xx]iaomi*|*[Rr]edmi*|*[Pp]oco*`，只容忍首字母大小写）

**C06 platform 与 soc_series 不一致**
`xc_platform` 认出平台，但 `xc_soc_series` 不带 `qcom-`/`mtk-` 前缀：`ro.hardware=qcom` → `qcom | qcom`；`ro.board.platform=mediatek` → `mtk | mediatek`；`ro.hardware=mediatek` → `mtk | mediatek`。凡是用 `soc_series` 作 profiles 查找键或 night-floors 匹配键的地方，这些输入都会查空。

**C05 `xc_soc_series` 可为空串**
所有底层属性为空 → `xc_platform` 回退 `unknown`（✓），但 `xc_soc_series` 的兜底是 `printf '%s' "$_p"`，直接输出空串。调用方拿到的是空标签而不是 `unknown`。

**C08 `soc_series` 已识别、`device_tier` 仍 unknown**
`xc_device_tier` 的表与 `xc_soc_series` 不同步：`kalama/pineapple/sun/taro/waipio/lahaina/kona/canoe/glyph` 等代号在 `soc_series` 有明确世代，但 tier 判为 `unknown`（tier 只认 `sm8xxx` 这类原始码）。9 个代号全部复现。另注：`xc_platform` 的 `*sm*` / `*sun*` 是子串匹配，`bp=mismatch` → `qcom`、`bp=sunfish` → `qcom`（系列名 `sunfish`）属误中，一并记录。

---

## 3. 成立项（23 条）

| ID | 陈述 | 验证方式（探针证据见 evidence 文件） |
|---|---|---|
| P01 | tuple_parse 接受 ⇒ 两字段非空、互异、VER≠未知、字符在白名单；stdout 恒空 | 600 随机非结构化 + 300 结构化，accepted=301，0 违反 |
| P02 | 解析结果只依赖前两段，第三段任意 + CR 不影响 | 200 组随机第三段 |
| P04 | `xc_cam_field_value` 输出永不含空白 | 400 组含空格/Tab 随机行 |
| P07 | `xc_cam_pkg_fields`：versionName ⊆ `[0-9A-Za-z._-]{0,64}`、versionCode ⊆ `[0-9]{0,64}`、正常值原样 | 150 组脏字符注入 + 正常用例 |
| C01 | `xc_platform` ∈ 4 值；`xc_oem` ∈ 2 值 | 300 组随机平台串（兜底分支穷举） |
| C03 | `xc_device_tier` ∈ 3 值 | 同一批 300 组 |
| C04 | `xc_soc_series`：46 个精确字面值 + 4 个前缀兜底全部命中预期 | 逐项穷举 51 例 |
| W03 | `xc_patch_thermal` 正增量只改 `v+d<=cap` 的格子、结果 ≤ cap、其余逐字不动 | 边界 fixture 逐行比对 |
| W04 | 非法参数 rc=1；无需改动 rc=3；每次调用后无 `.xcamtmp` 残留 | 6 组定向 |
| W06 | `xc_thermal_plan` 幂等、同文件取最大；不同量时取大与顺序无关 | 定向 |
| W07 | `xc_thermal_plan` 拒非数字且不建账本 | 定向 |
| W10 | `xc_patch_override` 同值重复调用不改文件（第二次 `rc=1 XC_PATCH_RESULT=same`） | 定向 |
| W11b | `xc_verify_patch` 检出文件被写空 | 定向 |
| W13 | `xc_conf` 布尔归一：14 个字面量（1/yes/YES/on/ON/true/TRUE/0/no/NO/off/OFF/false/FALSE）全部正确映射 | 穷举 |
| W14 | `xc_patch_xml_floor(devA, mergenumber, 4, cam=1)`：只改 devA 的 cam1；cam0 不动；devB 不动 | 逐行 diff，唯一变更行 = cam1 的 mergenumber |
| W14b | 二次调用 `XC_PATCH_RESULT=same`、文件不动 | 定向 |
| W14c | 行数守恒 | wc 比对 |
| W14d | 省略 cam = 该 device 两颗摄像头都抬、其它 device 不动 | 定向 |
| E01 | `xc_evidence_rank`：verified=2 > inferred=1 > unverified=0，未知输入落 0 | 穷举 |
| E02 | `xc_evidence_tier` 输出恒 ∈ 三级（默认 unverified） | 随机/不存在/超长档位名 |
| D01 | `night-floors.list` 数据：16 行五段式（code/soc，第 3–4 列下限）+ 3 行 self 式（第 3 列阈值），全部 ∈ {-, 0..9}，无其它行型 | 全表扫描 |
| D02 | `profiles/` 继承图：37 个目录的 base 引用全部存在且无环 | 逐目录沿链上溯 |

---

## 4. 未验证 / 只做了静态推理的点

1. **`xc_patch_xml_floor` 的 `curCam` 生命周期**：`awk` 只靠遇到 `<camera id="N">` 才更新 `curCam`，不追踪 `</camera>` 闭合，换 `<device>` 时也不清空。对「标签只出现在 camera 块内部」的规范文件无影响（W14 系列已验证）；若某份 morpho XML 在 `</camera>` 与下一个 `<camera>` 之间还有同名标签，会沿用上一个 camera id 判定 → 可能误改或漏改。未构造真实样本，列为潜在宽松点。另 `<camera facing="back" id="0">`（属性序不同）不匹配 `/<camera[ \t]+id="[0-9]+"/`。
2. **负 delta 分支**（`xc_patch_thermal`）：无任何调用方，W02 是直接调用函数复现的；从真实入口（`xcamctl apply`）触发不到。
3. **`xc_fuse_trip`**（3258–3279）：`ENABLE_FUSE!=true` 不计数、计数 ≥ `FUSE_FAIL_LIMIT` 时写 conf + restore + disable，仅静态阅读，探针未驱动（依赖 restore_props 等真机路径）。
4. **`xc_model_display`**：marketname 已带品牌时忽略大小写不重复拼品牌，静态确认，未跑。
5. **`xcamctl` 其它子命令、`xcam_apply.sh` 端到端、webroot JS、rust/native**：不在本轮范围。

---

## 5. 复现

```bash
# Git Bash 或任意 bash（Windows 上： & 'D:\Git\bin\bash.exe' -lc '...'）
bash test/invariants/prop-invariants.sh | tee project-docs/invariant-audit-evidence.txt
grep COUNTEREXAMPLE project-docs/invariant-audit-evidence.txt
grep SUMMARY project-docs/invariant-audit-evidence.txt
```

单点手测（Git Bash，仓库根目录）：
```bash
. system/bin/xcam_common.sh
xc_cam_field_value 'versionCode=5' versionName              # -> versionCode=5（应为空）
xc_patch_thermal tmp/t.conf 2000 55000; xc_patch_thermal tmp/t.conf 2000 55000   # 第二次仍 rc=0 并改值
printf 'overrideLogLevels=1\n' > tmp/o/camxoverridesettings.txt
xc_patch_override tmp/o '*.txt' overrideLogLevels 'a&b'; cat tmp/o/camxoverridesettings.txt
# -> overrideLogLevels=aoverrideLogLevels=1b
```
`tmp/o` 需自建空目录。探针本身自动清理临时目录。

---

## 6. 修复方向（建议，未动代码）

| 优先级 | 项 | 方向 |
|---|---|---|
| P0 | W08 / W09 / W09b | 写入路径不要再让 key/value 进 sed 正/替换表达式：整行按字面比对（`grep -F` 或 awk `substr==`），替换用 awk `index`/固定字符串拼接，或先转义 `\`、`&`、分隔符 |
| P1 | W01 / W02 / W05 | thermal 抬高需要「已抬过」的状态判据（或账本按文件持久化 delta），否则重复 apply 累积；cap 进「取最大」比较（或按 (delta,cap) 双键）；注释与实现二选一对齐（修实现或删掉逆运算承诺并在调用方禁负值） |
| P1 | W11 | `xc_verify_patch` 在行数增长超阈值时返回非 0，让调用方回滚；或明确注释「只告警不回滚」并核对所有调用方 |
| P1 | W12 | `xc_conf_set` 先删同键所有旧行再追加一行（或 awk 重写去重） |
| P2 | C05–C08 | 平台分类统一 `tr A-Z a-z` 小写化；`xc_soc_series` 兜底至少返回 `unknown` 或让 platform 自己出 `qcom-unknown`；`xc_device_tier` 与 `xc_soc_series` 用同一张表；去掉子串 `*sm*`/`*sun*` 误中（按前缀/词边界） |
| P3 | P03 / P05 / P06 / P08 / P09 | tuple_parse 校验包名点分段；field_value 找不到 key 返回空；pkg_fields 占位名单补全并在 tr 之前比对；pkg_version 的兜底不要产出解析器拒收的字面 `未知`（例如改输出空版本走另一分支） |

---

## 附：探针结构

`test/invariants/prop-invariants.sh` 分 8 组共 40 个检查点：A tuple_parse（P01–P03）、B field_value（P04–P06）、C 版本字段（P07–P09）、D 平台识别（C01–C08）、E thermal（W01–W07）、F 写入与自检（W08–W13）、G xml_floor（W14 系列）、H 证据等级与数据文件（E01、E02、D01、D02）。结果行以 `INV-HOLDS` / `INV-COUNTEREXAMPLE` 开头，末行 `SUMMARY: holds=.. counterexamples=..`。
