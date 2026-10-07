# ---------------------------------------------------------------------------
# 定位模块目录（这一步必须可靠，否则后面全都白干）
#
# 为什么不能只用 $MODPATH 或 ${0%/*}：
#   · customize.sh 是被**管道喂给 sh 执行**的（cat customize.sh | sh），
#     此时 $0 就是 "sh" 本身，${0%/*} 得到的是**当前工作目录**（可能是 /），
#     不是模块目录。
#   · $MODPATH 由管理器注入，但**部分管理器/版本并不设置它**。
#   · $MODDIR 也可能被上层设成别的东西。
#
# 所以这里不信任任何单一来源：把候选路径逐个试，**用 module.prop 是否存在
# 来判定哪个才是真正的模块目录**。module.prop 是模块的必备文件，它在哪，
# 模块目录就在哪。全部失败才报错退出 —— 绝不在路径错误的情况下继续往下跑，
# 那只会产生一堆"命令找不到 / 文件找不到"的误导性错误。
# ---------------------------------------------------------------------------
_xc_find_moddir() {
	# 依次尝试的候选（顺序有意义：先信管理器给的值）
	for _c in "$MODPATH" "$MODDIR" "$OLDPWD" "${0%/*}" "$PWD" \
	          /data/adb/modules_update/xcam_no_slack \
	          /data/adb/modules/xcam_no_slack; do
		[ -n "$_c" ] || continue
		[ -f "$_c/module.prop" ] || continue
		printf '%s' "$_c"
		return 0
	done
	return 1
}
MODDIR="$(_xc_find_moddir)"
if [ -z "$MODDIR" ] || [ ! -f "$MODDIR/module.prop" ]; then
	ui_print " "
	ui_print "!! 安装中止：找不到模块目录"
	ui_print "   试过的位置都没有 module.prop："
	ui_print "     MODPATH=${MODPATH:-（未设置）}"
	ui_print "     MODDIR=${MODDIR:-（未设置）}"
	ui_print "     当前目录=$PWD"
	ui_print "   这通常意味着管理器没有按标准方式解压模块包。"
	ui_print "   请把这几行发给模块作者。"
	abort "找不到模块目录"
fi
export MODDIR

# 把命令目录加入 PATH —— 安装过程中就能直接敲 xcamctl，不必写全路径。
# 安装阶段系统是只读的，所以这里用模块内路径；重启后由 system/etc/profile.d/
# 的 xcam.sh 继续提供（那时 /data/adb/xcam/bin 已可用）。
if [ -d "$MODDIR/system/bin" ]; then
	PATH="$MODDIR/system/bin:$PATH"
	export PATH
fi
XC_STAGE="install"
export XC_STAGE
XC_LOG="$MODDIR/run/install.log"
mkdir -p "$MODDIR/run" "$MODDIR/local" 2>/dev/null
export XC_LOG

# 库文件必须加载成功 —— 加载不了就没必要继续，否则后面全是误导性报错
if [ ! -f "$MODDIR/system/bin/xcam_common.sh" ]; then
	ui_print "!! 安装中止：模块包不完整（缺 system/bin/xcam_common.sh）"
	abort "模块包不完整"
fi
if ! . "$MODDIR/system/bin/xcam_common.sh" 2>/dev/null; then
	ui_print "!! 安装中止：xcam_common.sh 加载失败（脚本语法或编码问题）"
	ui_print "   请把这一行发给模块作者"
	abort "库加载失败"
fi
if [ -f "$MODDIR/system/bin/xcam_apply.sh" ]; then
	. "$MODDIR/system/bin/xcam_apply.sh" 2>/dev/null
fi
xc_conf_init
