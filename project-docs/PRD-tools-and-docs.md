# PRD：工具修复与文档清理（v1.2.0）

状态：待批准
日期：2026-10-28

## 一、问题

四件事，互不依赖，共同点是「不做也不会崩，做了少踩坑」。

### 1. `tools/erofs.py` 读不出压缩文件的内容

现状：`cat /build.prop` 输出的是 inode 表与目录区的原始字节，不是文件内容。

已定位的根因（本次实测）：

`build.prop` 的 inode 是
```
nid=88  fmt=0x0006  xattr=0x0002  mode=0o100600
version=0  layout=3（压缩）  size=13760  i_u=2
data_off = 2816+32+16 = 2864
```

`_read_compressed()` 在 2864 读到 map header，`h_advise = 0x0001`。

`0x0001` 是 `Z_EROFS_ADVISE_COMPACTED_2B`。这个标志意味着**索引项里的逻辑簇号只占 2 字节**，一个 8 字节索引项可能塞进两个簇号；而当前代码用 `<HHI` 按 4 字节读 `di_u`，把相邻簇号一起当成物理块号，算出的 `src` 落在 inode 表附近，于是读出来的全是元数据。

同一段代码还假设 `di_u` 是物理块号（LEGACY 格式），而 COMPACTED_2B 里它是**逻辑簇号**（tailextent），必须经 tail extent 换算才能得到物理位置。

影响：`/vendor/etc/camera/cameraopt_perf.json`、`cameraopt_vendor.json` 这两个文件至今取不出来，只能靠真机 `cat`；`build.prop` 也读不对。

### 2. `config/camx-log-keys.list` 的「默认值依据」列全是「未知」

17 个键里 13 个写「未知」。polaris 的原厂文件就在 `local/` 里（680 字节、27 个键），其中有 5 个与本清单重合，可以直接当参照填进去。第 3.4 步报「走默认」时用户不知道 CamX 内置大概是什么，只能干瞪眼。

### 3. 两份 README 内容重复

`README.md` 776 行、`project-docs/README.md` 780 行，正文几乎逐字相同，只差链接路径。改一处要记得改两处，已经有过只改一份的情况。

### 4. `build.ps1` 缺 pwsh 检测

第 46 行与第 227 行直接 `& pwsh`。pwsh 不在 PATH 时抛原生 `CommandNotFoundException`，看不出「你缺 pwsh」还是「脚本写错了」。本机刚踩过：Store 版 pwsh 被 WindowsApps 挡住，报的是 `Permission denied`，与脚本无关。

## 二、成功标准

1. `erofs.py cat /build.prop` 输出以 `ro.` 开头的属性行，不是二进制元数据；`list` 能列出 `/vendor/etc/camera/` 下两个 json。
2. `config/camx-log-keys.list` 里凡是有厂商实测值的键，第四列不再是「未知」；无数据的仍写「未知」，不编。
3. 仓库只剩一份 README 正文，另一份是指路文件（不超过 20 行）。
4. `build.ps1` 在 pwsh 缺失时打印一句中文提示并退出，不抛 .NET 异常。
5. `test/run-tests.sh` 66/66 通过；22 道门禁全过。

## 三、范围

### 做

- `tools/erofs.py`：按 `h_advise` 分支处理 COMPACTED_2B 索引；tail extent 逻辑簇号换算物理块；保留 LEGACY 路径。
- `config/camx-log-keys.list`：填 polaris 实测值。
- README：`README.md` 保留正文，`project-docs/README.md` 改为指路。
- `build.ps1`：加 pwsh 探测 + 提示。

### 不做

- 不改 `profiles/` 下任何档位（本轮不含配置变更）。
- 不动 `night-floors.list`、`apk-keys.list`。
- 不升级版本号到 v1.2.0 之后的形态（本轮只到 v1.2.0）。
- 不做「扫其余世代档空洞」——用户本轮没选。
- 不引入第三方 EROFS 库（`erofsfuse` 之类），保持纯 python + lz4。
- 不改变 `erofs.py` 的命令行接口。

## 四、限制条件

- 唯一的 EROFS 样本是 dada 的**残缺镜像**（vendor.img 92 MB / 声明 1.45 GB，只有 6.3%）。修好的判定标准只能是「在已下载区域内的文件能正确读出」；`/vendor/etc/` 这类目录 inode 落在截断区，读不到属正常，不算失败。
- 本机 `pwsh` 必须走 `C:\Users\1\.dsh\tools\pwsh7`（加 PATH）；`powershell.exe` 5.1 跑不了门禁。
- python 不认 MSYS 的 `/tmp`，脚本要写在项目目录下。
- `MSYS2_ARG_CONV_EXCL='*'` 与 `PYTHONIOENCODING=utf-8` 两个环境变量跑 erofs.py 时必须设。

## 五、开发计划

1. 写 `local/dbg/verify_erofs.py`：对已知内容做断言（`build.prop` 首行、`/vendor/etc/camera/` 目录项数），作为回归基线。
2. 改 `_read_compressed()`：读 `h_advise`，COMPACTED_2B 时按 2 字节取 lcn，补 tail extent 换算。
3. 跑基线，先让 `build.prop` 通过，再看两个 json。
4. 填清单第四列。
5. 合并 README。
6. `build.ps1` 加检测。
7. `test/run-tests.sh` + 22 道门禁 + 打包 v1.2.0。
8. 更新 CHANGELOG / STATE / KEYS.md（若 json 内容拿到，补进 KEYS.md 第五章）。

## 六、风险与回滚

| 风险 | 处置 |
|---|---|
| erofs.py 改完连原本能读的 `list` 也坏了 | 先跑基线；`git checkout tools/erofs.py` 可回滚；改动不碰 `listdir` 与 `inode` |
| 合并 README 丢内容 | 两边内容先做 diff，确认只差链接路径；删的是 `project-docs/README.md` 正文，git 里可恢复 |
| 版本号与包名 | 出包前确认 `module.prop`、两份 README、SUPPORTED、STATE 四处一致 |

## 七、待确认

1. `project-docs/README.md` 改成指路文件（指向根 README），还是反过来——根 `README.md` 改成指路？我建议**根 README 留正文**（GitHub 首屏、仓库门面），`project-docs/` 那份变短。
2. 版本号是否升到 **v1.2.0**（本轮含工具修复 + 文档结构变化），还是继续 v1.1.9。
