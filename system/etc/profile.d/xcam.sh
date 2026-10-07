#!/system/bin/sh
# ============================================================================
#  相机不摆烂 —— shell 初始化
#
#  由 Magisk / KernelSU / APatch 在每次启动交互式 shell 时自动 source。
#  作用：把命令目录加进 PATH，这样终端里可以直接敲
#
#      xcamctl status
#
#  而不必写全路径 /data/adb/modules/xcam_no_slack/system/bin/xcamctl
#
#  说明：Magisk 本来就会把模块的 system/bin 加入 PATH，所以正常情况下
#        命令名已经可用。这个文件是兜底：某些管理器或某些 shell
#        （非登录 shell、su 的受限环境）不会自动加，这里有它就不会失效。
#
#  卸载时由 uninstall.sh 删除本文件。
# ============================================================================

XCAM_BIN="/data/adb/xcam/bin"

if [ -d "$XCAM_BIN" ]; then
	case ":$PATH:" in
		*":$XCAM_BIN:"*)
			# 已在 PATH 中，不重复添加
			;;
		*)
			PATH="$XCAM_BIN:$PATH"
			export PATH
			;;
	esac
fi

# 顺带把模块目录也导出，方便直接调用 diagnose.sh 与 action.sh
if [ -d "/data/adb/modules/xcam_no_slack" ]; then
	XCAM_MODDIR="/data/adb/modules/xcam_no_slack"
	export XCAM_MODDIR
fi
