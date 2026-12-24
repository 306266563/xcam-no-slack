# 单版本更新说明

这里每个 `vX.Y.Z.md` 只放对应版本的一节，供 `update.json` 的 `changelog` 指向。
KernelSU、APatch 等管理器会把取回的文本整段显示，不按已装版本筛选，所以更新弹窗不应读取累计日志。

仓库根的 `changelog.md` 继续保留完整历史；发版前新增本目录下的当前版本快照，并让 `update.json` 指向它。
