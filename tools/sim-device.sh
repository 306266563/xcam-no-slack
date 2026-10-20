#!/bin/sh
# ============================================================================
#  tools/sim-device.sh —— 用真实设备数据在本地模拟跑模块
#
#  为什么做这个（用户提出的要求）：
#    "我每次测试的时候手机的一些属性信息你不能记住点吗？
#     你直接模仿我手机去测试不就好了，就省得我测试了"
#    对的。每次让用户刷包验证，本质是把验证成本推给用户。
#    这个脚本把已知机型的真实数据固化成 fixture，本地跑一遍，
#    能在推送前发现大部分问题。
#
#  用法：
#    sh tools/sim-device.sh <机型> <命令...>
#    例：sh tools/sim-device.sh polaris xcamctl check
#        sh tools/sim-device.sh polaris xcam-night
#        sh tools/sim-device.sh polaris action
#        sh tools/sim-device.sh polaris verify      # 跑验证包 customize.sh
#
#  已固化的机型（数据来自用户真机回传）：
#    polaris  Xiaomi MIX 2S          sdm845  高通  相机正常，有 morpho（覆盖 id 0/1）
#    xaga     Redmi Note 11T Pro     mt6895  联发科  相机正常，无 morpho
#    dada     Xiaomi 15 (新世代)      sun     高通  CamX 键名未知
# ============================================================================
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SRC" || exit 1

DEV="${1:-}"; shift 2>/dev/null || true
CMD="$*"

FX="$SRC/test/fixtures/device"
[ -d "$FX" ] || { echo "缺少 $FX（设备 fixture 目录）"; exit 1; }

case "$DEV" in
	polaris|xaga|dada) ;;
	"")
		echo "用法: sh tools/sim-device.sh <机型> <命令...>"
		echo ""
		echo "可用机型:"
		for d in "$FX"/*/ ; do
			[ -d "$d" ] || continue
			_n="${d%/}"; _n="${_n##*/}"
			[ -f "$d/desc" ] && printf '  %-10s %s\n' "$_n" "$(cat "$d/desc")"
		done
		exit 0
		;;
	*) echo "未知机型: $DEV"; exit 1 ;;
esac

DF="$FX/$DEV"
[ -d "$DF" ] || { echo "缺 fixture: $DF"; exit 1; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

M="$T/xcam_verify"
# 目录名必须含 xcam_verify：验证脚本的 MODDIR 定位靠这个关键字匹配
# （真机上是 /data/adb/modules_update/xcam_verify）。叫别的名字会"定位失败"。
mkdir -p "$M/config" "$M/run" "$M/system/bin" "$M/fb"
cp config/*.list "$M/config/" 2>/dev/null
cp config/xcam.conf "$M/config/" 2>/dev/null
cp system/bin/* "$M/system/bin/" 2>/dev/null
cp -r profiles "$M/" 2>/dev/null
cp action.sh "$M/" 2>/dev/null
printf 'id=xcam_no_slack\nname=相机不摆烂\nversion=%s\n' \
	"$(grep -E '^version=' module.prop 2>/dev/null | cut -d= -f2-)" > "$M/module.prop"
printf 'ENABLE=true\nRISK_LEVEL=file\nENABLE_XML=true\n' > "$M/run/applied.conf"

# ---- 假 getprop：值来自 fixture ----
_brand="$(cat "$DF/brand" 2>/dev/null)"
_model="$(cat "$DF/model" 2>/dev/null)"
_code="$(cat "$DF/code" 2>/dev/null)"
_plat="$(cat "$DF/platform" 2>/dev/null)"
XC_FX="$DF" export XC_FX
cat > "$M/fb/getprop" <<EOF
#!/bin/sh
case "\$1" in
  ro.product.brand) printf '%s\n' "$_brand" ;;
  ro.product.model) printf '%s\n' "$_model" ;;
  ro.product.device) printf '%s\n' "$_code" ;;
  ro.board.platform) printf '%s\n' "$_plat" ;;
  ro.build.version.sdk) printf '33\n' ;;
  # 系统版本（fixture 里没有就退回 Android 版本号）
  ro.mi.os.version.name) cat "${XC_FX}/osver" 2>/dev/null ;;
  ro.build.version.release) cat "${XC_FX}/android" 2>/dev/null ;;
  *) printf '\n' ;;
esac
EOF
chmod +x "$M/fb/getprop"

# ---- 假 dumpsys：返回该机型真实回传的 dumpsys ----
if [ -f "$DF/dumpsys.txt" ]; then
	cat > "$M/fb/dumpsys" <<EOF
#!/bin/sh
case "\$1" in
  media.camera) cat "$DF/dumpsys.txt" ;;
  *) exit 0 ;;
esac
EOF
else
	printf '#!/bin/sh\nexit 0\n' > "$M/fb/dumpsys"
fi
chmod +x "$M/fb/dumpsys"
printf '#!/bin/sh\nexit 0\n' > "$M/fb/sleep"; chmod +x "$M/fb/sleep"

# ---- 按命令分发 ----
case "$CMD" in
	verify)
		# 真正跑一遍验证包（与刷机时 execute 的路径一致）
		ZIP="$SRC/dist/诊断包/统一验证.zip"
		[ -f "$ZIP" ] || { echo "先跑 tools/build-verify.ps1 生成验证包"; exit 1; }
		"D:/7-Zip/7z.exe" e "$ZIP" customize.sh -o"$T" -y >/dev/null 2>&1
		cp "$T/customize.sh" "$M/customize.sh"
		# 验证脚本会把报告写到 /sdcard/（真机路径）。PC 上没有这个目录，
		# 不建的话它连第一行都跑不到就退出。Git Bash 里 /sdcard 落在 D:/Git/sdcard。
		_SDCARD="$(cd / && pwd -W 2>/dev/null)/sdcard"
		mkdir -p "$_SDCARD" 2>/dev/null
		PATH="$M/fb:$PATH" MODDIR="$M" sh "$M/customize.sh" 2>&1
		# 顺手把生成的报告路径报出来，方便查看完整输出
		_last="$(ls -t "$_SDCARD"/xcam-verify-*.txt 2>/dev/null | head -1)"
		[ -n "$_last" ] && echo "" && echo "（完整报告: $_last）"
		;;
	action)
		PATH="$M/fb:$PATH" MODDIR="$M" sh "$M/action.sh" 2>&1
		;;
	xcam-night)
		PATH="$M/fb:$PATH" MODDIR="$M" sh -c "
			. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
			. \"\$MODDIR/system/bin/xcam-night\"" 2>&1
		;;
	xcamctl\ *|"")
		# $CMD 是 "xcamctl cams" 这种整串，执行时要先把开头的 xcamctl 去掉，
		# 否则它会被当成 $1 传给 xcamctl 自己（实测分发出了未知命令 xcamctl）。
		_ARGS="${CMD#xcamctl}"
		PATH="$M/fb:$PATH" MODDIR="$M" sh "$M/system/bin/xcamctl" $_ARGS 2>&1
		;;
	*)
		PATH="$M/fb:$PATH" MODDIR="$M" sh -c "
			. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
			xc_conf_init 2>/dev/null
			. \"\$MODDIR/system/bin/xcam_apply.sh\" >/dev/null 2>&1
			$CMD" 2>&1
		;;
esac
