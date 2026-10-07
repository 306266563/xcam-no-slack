# ---------------------------------------------------------------------------
# 识别当前管理器（Magisk / KernelSU / APatch）
#
# 为什么要识别并打印：
#   1. 用户反馈问题时，第一句就该是"你用的哪个管理器"——不如直接打出来
#   2. 三家的接口有细微差异（volume_key / VOLUME_KEY、模块目录位置、
#      service.d 约定），识别出来才能在后续走对分支
#   3. APatch 兼容 Magisk 的 customize.sh 契约，但要确认 SEPOLICY /
#      MAGISK_VER 之类的变量是否存在
#
# 判定依据（都是各家的标志，不靠猜）：
#   · APatch  : 存在 /data/adb/ap 目录，或设置了 APATCH 变量
#   · KernelSU: KernelSU 版本属性，或 ksud 二进制，或 /data/adb/ksu 目录
#   · Magisk  : MAGISK_VER 变量，或 magisk 二进制，或 /data/adb/magisk 目录
# ---------------------------------------------------------------------------
_XC_MANAGER="unknown"
_XC_MANAGER_VER=""
if [ -n "$APATCH" ] || [ -d /data/adb/ap ]; then
	_XC_MANAGER="APatch"
	_XC_MANAGER_VER="$(getprop ro.apatch.version 2>/dev/null)"
elif [ -n "$KSU" ] || [ -d /data/adb/ksu ] || command -v ksud >/dev/null 2>&1; then
	_XC_MANAGER="KernelSU"
	_XC_MANAGER_VER="$(getprop ro.kernelsu.version 2>/dev/null)"
	[ -n "$_XC_MANAGER_VER" ] || _XC_MANAGER_VER="$(su -v 2>/dev/null | head -n1)"
elif [ -n "$MAGISK_VER" ] || command -v magisk >/dev/null 2>&1 || [ -d /data/adb/magisk ]; then
	_XC_MANAGER="Magisk"
	_XC_MANAGER_VER="${MAGISK_VER:-$(magisk -V 2>/dev/null)}"
fi
export _XC_MANAGER _XC_MANAGER_VER
