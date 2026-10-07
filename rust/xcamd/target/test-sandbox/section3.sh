# ---------------------------------------------------------------------------
# 3. 安装确认
#
# 设计变更说明（重要）：
#   早先的版本会尝试三种方式读取音量键（Magisk 的 volume_key 命令、
#   KernelSU/APatch 的 VOLUME_KEY 变量、getevent 兜底扫描），并等待用户按键。
#
#   但这段代码在部分设备上会触发 shell 语法错误导致**整个安装脚本失败**：
#       sh: customize.sh: line 455: syntax error: unexpected "done" (expecting "}")
#   而且它依赖的三种方式在实际环境中经常都不可用（拿不到按键），
#   于是这段代码"付出风险却没有收益"。
#
#   所以改成：**默认不读按键，直接继续安装**。
#     · 安装是可逆的（卸载脚本会自动还原，或 xcamctl rollback）
#     · 想看安装内容，正式输出的"将要安装的内容"段落已经写清楚了
#     · 真要人工确认，把 ENABLE_VOLUME_KEY_CONFIRM 设为 true 再刷
#
#   这样去掉了安装流程里最脆弱的一段，换来的是**能装上**。
# ---------------------------------------------------------------------------
ui_print "*******************************"
ui_print " 将要安装的内容："
ui_print " "
ui_print " 会自动做的事："
ui_print "   · 注入相机相关系统属性（立即生效，可一键回滚）"
ui_print "   · 修改相机配置文件（只读分区改走叠加挂载，需重启一次）"
ui_print "   · 开机自动应用当前档位，并比对相机版本是否变化"
ui_print " 不会做的事："
ui_print "   · 不替换相机 HAL 库（默认关闭，需手动提供文件）"
ui_print "   · 不碰启动分区，不会导致开不了机"
ui_print "   · 不联网、不需要账号"
ui_print "*******************************"
ui_print " "
ui_print " 直接继续安装（如需人工确认，见脚本内说明）"
ui_print " "
xc_trace "[到达] 安装确认段（跳过按键读取）"

# 可选：需要人工按键确认时，把下面这行改成 true 再刷
_ENABLE_KEY_CONFIRM="${ENABLE_VOLUME_KEY_CONFIRM:-false}"

if [ "$_ENABLE_KEY_CONFIRM" = "true" ]; then
	_key=""
	if command -v volume_key >/dev/null 2>&1; then
		_vkf="/data/local/tmp/.xcam-vk.$$"
		rm -f "$_vkf" 2>/dev/null
		( volume_key > "$_vkf" 2>/dev/null ) &
		_vkpid=$!
		_i=0
		while [ "$_i" -lt 60 ]; do
			[ -s "$_vkf" ] && break
			sleep 1
			_i=$((_i + 1))
		done
		[ -s "$_vkf" ] && _key="$(cat "$_vkf" 2>/dev/null)"
		kill "$_vkpid" 2>/dev/null
		rm -f "$_vkf" 2>/dev/null
	fi
	[ -n "$_key" ] || _key="${VOLUME_KEY:-}"
	xc_trace "按键读取结果: ${_key:-（未取到）}"
	case "$_key" in
		*VOLUMEDOWN*|*volumedown*|*down*)
			ui_print "- 已收到【音量下】→ 取消安装"
			abort "用户选择取消安装"
			;;
	esac
fi
