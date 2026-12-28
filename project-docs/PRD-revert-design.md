# xcamctl revert-last 开发设计 (v1.8.11)

## 1. 核心流程
1.  **扫描**：读取 `run/last_apply_detail.tsv`，筛选出 `changed` 行。
2.  **验证**：对比明细中的 `旧值` 与当前系统/文件实际值。
    -   如果 `实际值` != `明细.写入值`（用户手动改过），则报错拒绝回滚（防止破坏用户后续操作）。
3.  **回滚**：
    -   属性：调用 `xc_setprop` 恢复 `旧值`。
    -   文件：调用对应的补丁反向 apply。
4.  **报告**：生成 `run/revert-report.tsv` 记录回滚状态。

## 2. 伪代码逻辑
```bash
# xc_revert() 框架
for entry in last_apply_detail.tsv:
    if status == 'changed':
        current_val = read(target)
        if current_val != entry.written_val:
            abort("检测到手动干预，拒绝回滚")
        restore(target, entry.old_val)
```

## 3. 待处理事项
- [ ] 解析 TSV 复杂格式（防止字段内含分隔符导致解析错误）。
- [ ] 实现针对 `xc_setprop` 和 `patch` 的逆向函数。
- [ ] WebUI 增加 `/revert` 入口及确认弹窗。
