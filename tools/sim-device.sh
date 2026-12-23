#!/bin/sh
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
#        sh tools/sim-device.sh polaris suite       # 常用组合，只建一次环境
#
#  suite 为什么存在（单条测试要一两分钟，太慢）：
#    Git Bash 下一次 fork 约 90ms，而单条命令内部本来就有一两百次 fork。
#    以前的用法是每条命令跑一次脚本，每次都重新 cp 一遍 config/profiles/system
#    （几十个文件），光搭环境就占掉相当一部分时间。
#    suite 把常用命令在一次会话里连着跑，临时目录只建一次，
#    输出统一带标题分隔。总耗时和单跑一条命令差不多，能测的东西多一倍。
#
#  已固化的机型（真机回传数据）：
#    polaris  Xiaomi MIX 2S          sdm845  高通  Android 17，有 morpho（覆盖 id 0/1）
#    xaga     Redmi Note 11T Pro     mt6895  联发科  Android 13，无 morpho
#    dada     Xiaomi 15 (新世代)      sun     高通  CamX 键名未知
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SRC" || exit 1

DEV="${1:-}"; shift 2>/dev/null || true
CMD="$*"

FX="$SRC/test/fixtures/device"
[ -d "$FX" ] || { echo "缺少 $FX（设备 fixture 目录）"; exit 1; }

# 机型名单不写死 —— 只要 test/fixtures/device/<名字>/ 目录存在就能用。
# 以前这里是 polaris|xaga|dada 三个固定值，新加 fixture 还得回来改脚本，
# 忘了改就报"未知机型"，白费一轮。
if [ -n "$DEV" ] && [ ! -d "$FX/$DEV" ]; then
	echo "未知机型: $DEV（$FX 下没有这个目录）"
	exit 1
fi
if [ -z "$DEV" ]; then
		echo "用法: sh tools/sim-device.sh <机型> <命令...>"
		echo ""
		echo "可用机型:"
		for d in "$FX"/*/ ; do
			[ -d "$d" ] || continue
			_n="${d%/}"; _n="${_n##*/}"
			[ -f "$d/desc" ] && printf '  %-10s %s\n' "$_n" "$(cat "$d/desc")"
		done
		echo ""
		echo "特殊命令: suite = 一次跑完 cams/status/resolve/check/night/action"
		exit 0
fi

DF="$FX/$DEV"
[ -d "$DF" ] || { echo "缺 fixture: $DF"; exit 1; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

M="$T/xcam_verify"
# 目录名必须含 xcam_verify：验证脚本的 MODDIR 定位靠这个关键字匹配
# （真机上是 /data/adb/modules_update/xcam_verify）。叫别的名字会"定位失败"。
mkdir -p "$M/config" "$M/run" "$M/system/bin" "$M/fb"

# 用硬链接搭环境：同一台机器上同一分区，不需要真的复制内容。
# 模块脚本只读不写这些文件，硬链接完全够用；Git Bash 的 cp 每次都真实复制
# 几十个文件，这就是"搭环境"里最费的部分。
# 跨分区（mktemp 落在别处）时 ln 会失败，退回 cp。
#
# v1.1.2 改成 cp -al 批量做：以前是逐文件 ln，一台机器 100 多次 fork，
# Git Bash 下一次 fork 约 90 ms。改成批量后搭环境只要约 1.8 秒（v1.1.8 实测），
# 搭环境已经不是瓶颈 —— 现在时间大头在命令内部：一条 `xcamctl status` 9.4 秒、
# `cams` 14.4 秒，因为同几份 382 KB 的 dumpsys 被反复读和解析
# （归因与改法见 project-docs/PRD-v1.2.0.md）。
# 几个门禁对同一台机器反复搭环境（sensor 手工表门 24 次、机型显示门 5 次），
# cp -al 仍然值得留：一条命令硬链整棵树，省掉上百次 fork。
# 不支持 -l 的 cp 退回普通复制。
# 写入安全：模块对 config/ 的写入都走"临时文件 + mv 替换"，会断开硬链接，
# 不会把改动写回源码树（xc_sensor_manual_set 就是这么写的）。
_ln_tree() {
	_src="$1"; _dst="$2"
	mkdir -p "$_dst" 2>/dev/null
	cp -al "$_src/." "$_dst/" 2>/dev/null || cp -a "$_src/." "$_dst/" 2>/dev/null
}
for _d in config profiles system; do
	[ -d "$_d" ] && _ln_tree "$_d" "$M/$_d"
done
[ -f action.sh ] && {
	ln action.sh "$M/action.sh" 2>/dev/null || cp action.sh "$M/action.sh" 2>/dev/null
}

printf 'id=xcam_no_slack\nname=相机不摆烂\nversion=%s\n' \
	"$(grep -E '^version=' module.prop 2>/dev/null | cut -d= -f2-)" > "$M/module.prop"
printf 'ENABLE=true\nRISK_LEVEL=file\nENABLE_XML=true\n' > "$M/run/applied.conf"

# ---- 假 getprop：值来自 fixture ----
_brand="$(cat "$DF/brand" 2>/dev/null)"
_model="$(cat "$DF/model" 2>/dev/null)"
_code="$(cat "$DF/code" 2>/dev/null)"
_plat="$(cat "$DF/platform" 2>/dev/null)"
# SDK 由 fixture 的 sdk 文件给；没有就留空。
# 以前这里写死 33，于是"Android 17 / SDK 33"这种自相矛盾的输出出现过 ——
# 假数据造得比真机还离谱，测试就没意义了。
_sdk="$(cat "$DF/sdk" 2>/dev/null)"
XC_FX="$DF" export XC_FX
cat > "$M/fb/getprop" <<EOF
#!/bin/sh
# 先查假 resetprop 写入的值（模拟"运行时注入后能读回"）
if [ -f "${M}/fb/props.db" ]; then
  # 注意引号层数：heredoc 会把 \$ 变成 $ 交给生成的脚本，
  # 少一个反斜杠会被本体 shell 提前展开成空串，多一个会变成字面量 \$1。
  _v="\$(grep "^\$1=" "${M}/fb/props.db" 2>/dev/null | tail -1 | cut -d= -f2-)"
  [ -n "\$_v" ] && { printf '%s\n' "\$_v"; exit 0; }
fi
# 整包真机快照优先：getprop 无参数要能原样吐出全部行，供夜景门按属性名筛选。
if [ -f "${XC_FX}/getprop.txt" ]; then
  if [ \$# -eq 0 ]; then
    cat "${XC_FX}/getprop.txt"
    exit 0
  fi
  awk -v k="\$1" 'BEGIN { p = "[" k "]: [" } index(\$0, p) == 1 { s = substr(\$0, length(p) + 1); sub(/\]\$/, "", s); print s; exit }' "${XC_FX}/getprop.txt"
  exit 0
fi
case "\$1" in
  ro.product.brand) printf '%s\n' "$_brand" ;;
  ro.product.model) printf '%s\n' "$_model" ;;
  # 市场名。真机上小米/红米机型都有这一条（如 Redmi K60 Pro），
  # fixture 里放 marketname 文件才有，没有就回空 —— 与不带这条属性的机型一致。
  ro.product.marketname) cat "${XC_FX}/marketname" 2>/dev/null ;;
  ro.product.device) printf '%s\n' "$_code" ;;
  ro.board.platform) printf '%s\n' "$_plat" ;;
  ro.build.version.sdk) printf '%s\n' "$_sdk" ;;
  # 厂商模块清单属性（小米自家写的 sensor 角色=型号表）。
  # fixture 里放了 props-mi-module-info 文件就照原样吐出来，
  # 没有则返回空 —— 与真机上非小米机型的行为一致。
  persist.vendor.camera.mi.module.info)
    cat "${XC_FX}/props-mi-module-info" 2>/dev/null ;;
  persist.vendor.camera.mi.module.infoext)
    cat "${XC_FX}/props-mi-module-infoext" 2>/dev/null ;;
  # 系统版本（fixture 里没有就退回 Android 版本号）
  ro.mi.os.version.name) cat "${XC_FX}/osver" 2>/dev/null ;;
  ro.build.version.release) cat "${XC_FX}/android" 2>/dev/null ;;
  *) printf '\n' ;;
esac
EOF
chmod +x "$M/fb/getprop"

# ---- 假 resetprop：写入 props.db，供上面的 getprop 读回 ----
# 不补这个的话 xc_setprop 一律判失败，模拟环境里 prop 类指令永远"没生效"，
# 测不出真实路径（会让人误以为档位写错了）。
cat > "$M/fb/resetprop" <<'EOF'
#!/bin/sh
[ "${1:-}" = "-n" ] && shift
[ $# -ge 2 ] || exit 1
printf '%s=%s\n' "$1" "$2" >> "$(dirname "$0")/props.db"
exit 0
EOF
chmod +x "$M/fb/resetprop"

# ---- 假 dumpsys：返回该机型真实回传的 dumpsys ----
if [ -f "$DF/dumpsys.txt" ]; then
	if [ -f "$DF/dumpsys-package-camera.txt" ]; then
		cat > "$M/fb/dumpsys" <<EOF
#!/bin/sh
case "\$1" in
  media.camera) cat "$DF/dumpsys.txt" ;;
  package)
    if [ "\$2" = "com.android.camera" ]; then cat "$DF/dumpsys-package-camera.txt"; exit 0; fi
    exit 1 ;;
  *) exit 0 ;;
esac
EOF
	else
		cat > "$M/fb/dumpsys" <<EOF
#!/bin/sh
case "\$1" in
  media.camera) cat "$DF/dumpsys.txt" ;;
  *) exit 0 ;;
esac
EOF
	fi
else
	printf '#!/bin/sh\nexit 0\n' > "$M/fb/dumpsys"
fi
chmod +x "$M/fb/dumpsys"
# 真机整包夹具里相机包版本来自 dumpsys package。宿主 Windows 的 cmd.exe 不能冒充 Android cmd。
if [ -f "$DF/dumpsys-package-camera.txt" ]; then
	printf '#!/bin/sh\nexit 0\n' > "$M/fb/cmd"
	printf '#!/bin/sh\nexit 0\n' > "$M/fb/pm"
	chmod +x "$M/fb/cmd" "$M/fb/pm"
fi
# 假 setprop：PC 上没有 setprop，不补的话所有 prop-* 指令一律算失败，
# 模拟环境里永远"生效 0 条"，测不出 prop 路径的真实行为。
printf '#!/bin/sh\nexit 0\n' > "$M/fb/setprop"; chmod +x "$M/fb/setprop"
printf '#!/bin/sh\nexit 0\n' > "$M/fb/sleep"; chmod +x "$M/fb/sleep"

# ---- 执行器 ----
# 一个命令一个函数，参数就是原样的命令行，便于 suite 复用。
run_cmd() {
	_c="$1"
	case "$_c" in
		verify)
			ZIP="$SRC/dist/诊断包/统一验证.zip"
			[ -f "$ZIP" ] || { echo "先跑 tools/build-verify.ps1 生成验证包"; return 1; }
			"D:/7-Zip/7z.exe" e "$ZIP" customize.sh -o"$T" -y >/dev/null 2>&1
			cp "$T/customize.sh" "$M/customize.sh"
			# 验证脚本会把报告写到 /sdcard/（真机路径）。PC 上没有这个目录，
			# 不建的话它连第一行都跑不到就退出。Git Bash 里 /sdcard 落在 D:/Git/sdcard。
			_SDCARD="$(cd / && pwd -W 2>/dev/null)/sdcard"
			mkdir -p "$_SDCARD" 2>/dev/null
			PATH="$M/fb:$PATH" MODDIR="$M" sh "$M/customize.sh" 2>&1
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
		xcam-night\ *)
			_night_args="${_c#xcam-night}"
			PATH="$M/fb:$PATH" MODDIR="$M" sh "$M/system/bin/xcam-night" $_night_args 2>&1
			;;
		xcamctl\ *|"")
			# 先把开头的 xcamctl 去掉，否则它会被当成 $1 传进去（实测分发出未知命令）
			PATH="$M/fb:$PATH" MODDIR="$M" sh "$M/system/bin/xcamctl" ${_c#xcamctl} 2>&1
			;;
		*)
			PATH="$M/fb:$PATH" MODDIR="$M" sh -c "
				. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
				xc_conf_init 2>/dev/null
				. \"\$MODDIR/system/bin/xcam_apply.sh\" >/dev/null 2>&1
				$_c" 2>&1
			;;
	esac
}

if [ "$CMD" = suite ]; then
	# 常用组合：一次建环境，连着跑。顺序有讲究 ——
	# 先 resolve/status/cams 这类只读的，最后才 check（它最慢）。
	for _c in "xcamctl resolve" "xcamctl status" "xcamctl cams" "xcam-night" "action" "xcamctl check"; do
		printf '\n===== %s =====\n' "$_c"
		run_cmd "$_c"
	done
	exit 0
fi

run_cmd "$CMD"
