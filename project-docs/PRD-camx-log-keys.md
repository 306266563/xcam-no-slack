# PRD：默认值盲区检查与 overrideLogLevels 补充

## 1. 问题

v1.1.5 的 `device-dada` 档位是按「原厂 `camxoverridesettings.txt` 里写了什么键」挑的，
筛出 13 条低风险日志项。这个筛法有一整类漏网：**原厂没写、CamX 用内置默认值**的键。

dada 就是活例子。它那 287 个原厂键里 `overrideLogLevels` 零命中，chi-cdk 于是走默认值
`0x1F` —— 按 KEYS.md 6.3 三份独立来源的位表，是 error / warn / config / info / dump
五级全开。对照 polaris，原厂明确写着 `overrideLogLevels=0x1`（只留 error）。也就是说：
厂商在 polaris 上手动关掉的东西，在 dada 上没关，模块也没关。

现有 `xcamctl check` 的六步诊断里，没有任何一处回答「我的日志键有多少在走默认值」。
用户换一台新机器，看不出来哪里在裸奔。

## 2. 成功标准

1. `xcamctl check` 新增一节，逐键报出本机来源：原厂写了某个值 / 未写（走默认）。
2. 一个键占一行，能直接看出哪些建议补进档位。
3. MTK 机型、非 root、配置文件不存在这三种情况各有明确说明，不误报成「文件丢了」。

## 3. 范围

做：

- `config/camx-log-keys.list`：模块关心的日志键清单（键名、类别、一行说明），供 check 比对，
  也便于以后按机型扩充。
- `xcamctl check` 新增「第 3.4 步：CamX 日志键来源」。
- `profiles/device-dada/overrides.list` 补 `overrideLogLevels|0x1`（vendor 与 odm 各一行）。

不做：

- 不猜每个键的确切默认值。只有 `overrideLogLevels` 有明确依据（`0x1F`），其余一律标「未知」，
  不编数字。
- 不自动修改任何东西，只报事实。
- 不动其他机型的档位。

## 4. 限制

- 读 `/vendor|/odm/etc/camera/camxoverridesettings.txt` 需要 root；非 root 只报「需要 root」。
- MTK 机型没有这个文件，说明「本机不走 CamX」，不再往下比对，也不计入问题数。
- 键名必须与 CamX 的 `<VariableName>` 一致，即 `logInfoMask` 而不是 `persist.vendor.camera.logInfoMask`。

## 5. 开发计划

1. 建 `config/camx-log-keys.list`。
2. `xcamctl check` 在「第 3.3 步 冲突检测」之后插入「第 3.4 步」。
3. `device-dada` 补一行配置。
4. `bash -n` + `test/run-tests.sh`，本地模拟三种情形（有文件 / 无文件 / MTK）。
5. 22 道门禁 + 打包 v1.1.6。

## 6. 待拍板

1. 清单覆盖范围：只放日志键（约 12 个），还是把 `debugDataSize*` 这类调试缓冲键也放进去（+8 个）？
2. 版本号是否升 v1.1.6？
