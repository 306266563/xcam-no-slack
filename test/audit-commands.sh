#!/bin/sh
#  test/audit-commands.sh —— 把用户会跑的命令全部跑一遍，找静默失败
#
#  为什么要这个
#  真机反馈的模式很糟：用户测一次 -> 我修一个 -> 用户再测 -> 我又发现一个。
#  根因是我只测了自己刚改的那条路径，没把整条用户流程一次跑完。
#
#  本脚本模拟真机环境（假 dumpsys / 假 getprop / 真 morpho 样本），
#  把用户手册里的每条命令都跑一遍，断言：
#    · 不崩、不返回空、不静默失败
#    · 关键输出里出现预期内容
#
#  用法: sh test/audit-commands.sh [仓库根目录]

SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32m[ok]\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31m[FAIL]\033[0m %s\n' "$1"; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT INT TERM
mkdir -p "$T/mod/run" "$T/mod/config" "$T/mod/profiles" "$T/fb" "$T/mod/system/bin"
cp "$SRC/config/"*.list "$T/mod/config/" 2>/dev/null
cp "$SRC/config/xcam.conf" "$T/mod/config/" 2>/dev/null
cp -r "$SRC/profiles/." "$T/mod/profiles/" 2>/dev/null
cp "$SRC/system/bin/"* "$T/mod/system/bin/" 2>/dev/null
printf 'id=xcam_no_slack\nname=相机不摆烂\nversion=v1.1.0\n' > "$T/mod/module.prop"

# 真机实测的 dumpsys（5 个逻辑 ID / 3 颗物理摄像头）
cp "$SRC/test/fixtures/dumpsys-android10.txt" "$T/mod/run/fake.txt" 2>/dev/null

# 假 dumpsys：media.camera 每次调用都带一个递增计数行，所以内容每次都变。
# boot 靠"内容与基线不同"判定设备被占用 —— 只要变化一定发生，
# 就能验证那段检测逻辑确实能触发。
#
# 不要用"前 N 次不变、之后变"的写法：审计里 boot 之前还有十几条命令
# 也会调 dumpsys，计数器早就跑过头了，baseline 里已经含了"已打开"，
# 于是永远比不出变化（第一版就踩了这个）。
cat > "$T/fb/dumpsys" <<STUB
#!/bin/sh
case "\$1" in
  media.camera)
    _c="$T/mod/run/dscount"
    _n=\$(cat "\$_c" 2>/dev/null || echo 0)
    _n=\$((_n + 1))
    printf '%s' "\$_n" > "\$_c"
    cat "$T/mod/run/fake.txt"
    printf '  probe #%s\\n' "\$_n"
    ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$T/fb/dumpsys"
printf '#!/bin/sh\ncase "$1" in\n  ro.product.device) printf "polaris\\n" ;;\n  ro.board.platform) printf "sdm845\\n" ;;\n  ro.product.model) printf "M1803D5XE\\n" ;;\n  ro.product.brand) printf "Xiaomi\\n" ;;\n  ro.build.version.sdk) printf "29\\n" ;;\n  persist.vendor.camera.overrideEnableMFNR) printf "1\\n" ;;\n  *) printf "\\n" ;;\nesac\n' > "$T/fb/getprop"
chmod +x "$T/fb/getprop"
printf '#!/bin/sh\nexit 0\n' > "$T/fb/sleep"; chmod +x "$T/fb/sleep"

# am：给 boot 命令用。start -W 返回一个固定的 TotalTime，验证解析逻辑。
printf '#!/bin/sh\ncase "$1" in\n  force-stop) exit 0 ;;\n  start) printf "Starting: Intent { act=android.intent.action.MAIN }\\nTotalTime: 1850\\nWaitTime: 1902\\n" ;;\n  *) exit 0 ;;\nesac\n' > "$T/fb/am"
chmod +x "$T/fb/am"

# pm / cmd：让相机包名能被解析出来（boot 需要它）
printf '#!/bin/sh\ncase "$*" in\n  *list*packages*) printf "package:com.android.camera\\n" ;;\n  *resolve-activity*) printf "com.android.camera/.MainActivity\\n" ;;\n  *) exit 0 ;;\nesac\n' > "$T/fb/pm"
chmod +x "$T/fb/pm"
printf '#!/bin/sh\nexit 0\n' > "$T/fb/cmd"; chmod +x "$T/fb/cmd"

PATH="$T/fb:$PATH"; export PATH

export MODDIR="$T/mod"
export XC_CONF_DEFAULT="$T/mod/config/xcam.conf"
export XC_CONF_APPLIED="$T/mod/run/applied.conf"
export XC_LOG="$T/mod/run/xcam.log"
: > "$XC_CONF_APPLIED"

printf '\n== 全命令审计（模拟真机）==\n'

# run <名字> <期望在输出里出现的关键字> <命令...>
run() {
	_name="$1"; _want="$2"; shift 2
	_out="$(MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" "$@" 2>&1)"
	_rc=$?
	if [ "$_rc" != "0" ]; then
		bad "$_name: 退出码 $_rc（应为 0）"
		printf '%s\n' "$_out" | head -3 | while IFS= read -r l; do printf '         %s\n' "$l"; done
		return
	fi
	if [ -z "$_out" ]; then
		bad "$_name: 输出为空（静默失败）"
		return
	fi
	if [ -n "$_want" ]; then
		case "$_out" in
			*"$_want"*) ok "$_name（含「$_want」）" ;;
			*) bad "$_name: 输出里没有「$_want」" ;;
		esac
	else
		ok "$_name"
	fi
}

run "status"          "风险等级"       status
run "version"         ""               version
run "profiles"        "night-multiframe" profiles
run "resolve"         ""               resolve
run "cams"            "本机 sensor"    cams
run "night"           "合成帧数"       night
run "apk-keys"        "存在"           apk-keys
run "scan files"      ""               scan files
run "scan keys"       ""               scan keys
run "scan props"      ""               scan props
run "diag"            ""               diag
run "check"           "结论"           check
run "gcam"            ""               gcam
run "libs"            ""               libs
run "fw"              ""               fw
run "sig"             ""               sig
run "overlay list"    ""               overlay list
run "dump"            "相机相关属性"   dump

# boot 要能测出"会话就绪"这段。假 dumpsys 第 3 次起内容变化，
# 所以这里断言输出里出现了实际的毫秒数，而不是"未测到"。
_boot="$(MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" boot 1 2>&1)"
if printf '%s' "$_boot" | grep -q '就绪中位数'; then
	ok "boot（测出会话就绪耗时）"
else
	bad "boot: 没测出会话就绪耗时"
	printf '%s\n' "$_boot" | head -6 | while IFS= read -r l; do printf '         %s\n' "$l"; done
fi
# ⚠ 命令名是 apk-keys，没有 keys 这个别名 —— 第一版测试写成 keys，
#    于是报"未知命令"（测试自身的错，不是模块的错）。
run "apk-keys 别名检查" ""             apk-keys

# night-tune probe 需要本机真有 morpho 文件才会列标签；
# 沙箱里没有 /vendor 下的真文件，所以这里只断言"跑通且不空"。
run "night-tune probe（无 morpho 也应说明原因）" "" night-tune probe

# night-tune apply 必须能接受 5 个参数（帧数/降噪/范围/清晰度/亮噪点）
_ap="$(MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" night-tune apply 2 3 0 40 8 2>&1)"
_rc=$?
if [ "$_rc" = "0" ] && [ -n "$_ap" ]; then
	ok "night-tune apply 2 3 0 40 8（五参数形式不崩）"
else
	bad "night-tune apply 五参数形式失败（退出码 $_rc）"
	printf '%s\n' "$_ap" | head -3 | while IFS= read -r l; do printf '         %s\n' "$l"; done
fi

run "night-tune revert" ""             night-tune revert

# ---------------------------------------------------------------------------
# 坏指令必须被拒绝，且要计入跳过数
#
# 为什么必须有这条：file| 少写一段竖线会让 4 个参数整体错位，
# 结果是往错位的目录/键上写。手写档位的用户会直接踩到。
# 更糟的是计数变量曾经有两套（_skipped / _nskip），
# 于是"跳过 N 条"永远显示 0 —— 把问题藏起来。
# ---------------------------------------------------------------------------
T2="$(mktemp -d)"
mkdir -p "$T2/mod/run" "$T2/mod/config" "$T2/mod/profiles/bad" "$T2/mod/system/bin"
cp "$SRC/config/xcam.conf" "$T2/mod/config/" 2>/dev/null
cp "$SRC/system/bin/xcam_common.sh" "$SRC/system/bin/xcam_apply.sh" "$T2/mod/system/bin/" 2>/dev/null
printf 'id=xcam_no_slack\nname=x\n' > "$T2/mod/module.prop"
{
	printf 'file|/no/such/dir|camxoverridesettings.txt|K|1\n'
	printf 'file|A|B|C\n'
	printf 'prop-if-exists|no.such.key.xyz|1\n'
} > "$T2/mod/profiles/bad/overrides.list"
printf 'ENABLE=true\nRISK_LEVEL=file\nENABLE_XML=true\n' > "$T2/mod/run/applied.conf"

MODDIR="$T2/mod" XC_LOG="$T2/mod/run/t.log" sh -c "
	. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
	xc_conf_init
	. \"\$MODDIR/system/bin/xcam_apply.sh\" >/dev/null 2>&1
	xc_apply_profile bad
" >/dev/null 2>&1

_t="$T2/mod/run/t.log"
if [ -f "$_t" ] && grep -q '字段数不对' "$_t"; then
	ok "坏 file| 指令被拒绝（not silently mis-applied）"
else
	bad "坏 file| 指令没被拒绝 —— 会静默按错位参数执行"
fi
if [ -f "$_t" ] && grep -qE '跳过 3 条' "$_t"; then
	ok "跳过计数正确（3 条全部计入）"
else
	bad "跳过计数不对 —— 问题会被汇总掩盖"
	[ -f "$_t" ] && tail -1 "$_t" | while IFS= read -r l; do printf '         %s\n' "$l"; done
fi
rm -rf "$T2" 2>/dev/null

# ---------------------------------------------------------------------------
# 相机版本解析
#
# 为什么必须有：这个函数里连抓到两个 bug，都只有真机才暴露。
#   ① 取值用了 `dumpsys package | head -n 60`，而 versionName 常在 60 行
#      之后（dumpsys 开头是 Activity/Service 解析表）—— 表现是相机明明
#      装着，版本号永远显示"未知"。
#   ② 取 versionCode 时先 `tr -d ' '` 再 cut，删空格让相邻字段粘连：
#      `versionCode=420010000 minSdk=29` -> `420010000minSdk`。
# ---------------------------------------------------------------------------
T3="$(mktemp -d)"
mkdir -p "$T3/fb" "$T3/mod/config" "$T3/mod/run" "$T3/mod/system/bin"
cp "$SRC/config/sensors.list" "$T3/mod/config/" 2>/dev/null
cp "$SRC/system/bin/xcam_common.sh" "$T3/mod/system/bin/" 2>/dev/null
{
	i=1
	while [ "$i" -le 118 ]; do printf '  resolver entry %s\n' "$i"; i=$((i + 1)); done
	printf '    versionCode=420010000 minSdk=29 targetSdk=33\n'
	printf '    versionName=4.2.1\n'
} > "$T3/pkg.txt"
printf '#!/bin/sh\ncase "$1" in\n  package) cat "%s/pkg.txt" ;;\n  *) exit 0 ;;\nesac\n' "$T3" > "$T3/fb/dumpsys"
chmod +x "$T3/fb/dumpsys"
printf '#!/bin/sh\nexit 0\n' > "$T3/fb/pm"; chmod +x "$T3/fb/pm"

_v="$(PATH="$T3/fb:$PATH" MODDIR="$T3/mod" sh -c '
	. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
	xc_cam_pkg_version' 2>/dev/null)"

if printf '%s' "$_v" | grep -q '4\.2\.1'; then
	ok "相机版本可解析（versionName 在第 60 行之后也抓得到）"
else
	bad "相机版本解析失败：'$_v'（旧实现在此显示 未知）"
fi
if printf '%s' "$_v" | grep -q '420010000$'; then
	ok "相机 versionCode 未被相邻字段污染"
else
	bad "versionCode 解析错：'$_v'（应结尾是 420010000）"
fi
rm -rf "$T3" 2>/dev/null

# ---------------------------------------------------------------------------
# usage 与分发必须一一对应
#
# 为什么必须自动查：实测漏过四个子命令（version / libs / fw / night），
# 它们能跑、有实现、有用法提示，但 `xcamctl` 的用法列表里一个字都没有 ——
# 用户敲 xcamctl 想看能干什么，这四个等于不存在。
# 靠手测发现这种遗漏纯属运气，所以做成门禁。
# ---------------------------------------------------------------------------
_ctl="$SRC/system/bin/xcamctl"
# 用法列表：从 xc_usage 的 heredoc 里抽 "xcamctl <名字>"。
#   两个坑：
#   1) `xcamctl enable | disable` 是一行两个，要按 | 切开；
#   2) 「示例」段里 `xcamctl apply $(xcamctl resolve | grep ...)` 的管道
#      也会被当成 (1) 的分隔符，把 grep 当成子命令名 —— 示例段不参与解析。
_usage_cmds="$(sed -n '/^xc_usage()/,/^}/p' "$_ctl" \
	| sed '/^[[:space:]]*示例/,$d' \
	| grep -oE 'xcamctl [a-z][a-z0-9-]*(\s*\|\s*[a-z][a-z0-9-]*)*' \
	| sed -e 's/^xcamctl //' -e 's/[[:space:]]*|[[:space:]]*/\n/g' \
	| sort -u | grep -v '^$')"
# 实际分发：末尾 case 分发段里 "<名字>)  xc_cmd_xxx" 或 "<名字>) case"。
#   fuse 那行写成 `fuse)     case "$1" in reset)`，所以不能只认 xc_cmd_。
#   evidence 那行写成 `evidence) shift; xc_evidence_apply "$@" ;;` —— 分号紧跟
#   `)` 不留空白。而只放宽成「) 后跟空白或分号」又会把 case 分支里的普通短语
#   （`active) printf ...` 这种在 case "$_mode" in 里的分支）全捞进来。
#   所以判据不是"后面跟什么"，而是"后面那句是不是在调 xcamctl 的实现函数"：
#   xc_cmd_* / xc_evidence_apply / 内联 case / grep。
#   注意分隔段必须用 `.*`：`[[:space:]]*;?[[:space:]]*` 这种"空白+可选分号+空白"
#   在 `) shift; xc_` 上匹配不到（shift; 夹在中间），会在真机上静默漏项。
_disp_cmds="$(grep -oE '^[[:space:]]+[a-z][a-z0-9-]*\).*(xc_cmd_[a-z_]+|xc_evidence_apply|case |grep )' "$_ctl" \
	| grep -oE '^[[:space:]]+[a-z][a-z0-9-]*\)' \
	| sed -e 's/^[[:space:]]*//' -e 's/)$//' | sort -u)"

_missing=""
for _c in $_disp_cmds; do
	printf '%s\n' "$_usage_cmds" | grep -qx "$_c" || _missing="$_missing $_c"
done
if [ -z "$_missing" ]; then
	ok "用法列表覆盖全部子命令"
else
	bad "有子命令没写进用法列表：$_missing（用户敲 xcamctl 看不到它们）"
fi

# 反向：用法里写了但根本没实现（死帮助，用户照着敲会报未知命令）
_ghost=""
for _c in $_usage_cmds; do
	printf '%s\n' "$_disp_cmds" | grep -qx "$_c" || _ghost="$_ghost $_c"
done
if [ -z "$_ghost" ]; then
	ok "用法列表没有写错的子命令"
else
	bad "用法列表里有不存在的子命令：$_ghost"
fi

# ---------------------------------------------------------------------------
# 熔断必须真的会开火
#
# 为什么必须自动查：xc_fuse_trip() 曾经从头到尾没有任何调用点 ——
# xcamctl status 照样显示「熔断计数 0/3」、xcamctl fuse reset 照样能清，
# 计数却永远不涨，用户拿到的是一个假的自我保护承诺。
# 死函数门抓不到这种：只要有一处写着调用就绿了，不验它真会涨。
# 这里验三档行为：计数会累加 / 到阈值会停用 / 阈值以下不动手。
# ---------------------------------------------------------------------------
_ft="$(mktemp -d 2>/dev/null)" || _ft="/tmp/xcam-ft.$$"
mkdir -p "$_ft"
cp -a "$SRC/config" "$_ft/" 2>/dev/null
mkdir -p "$_ft/run"

_ft_out="$(MODDIR="$_ft" sh -c '
	. "'"$SRC"'/system/bin/xcam_common.sh" >/dev/null 2>&1
	i=1
	while [ "$i" -le 2 ]; do xc_fuse_trip; i=$((i + 1)); done
	printf "cnt=%s\n" "$(cat "$MODDIR/run/fuse.count" 2>/dev/null)"
	printf "en=%s\n" "$(xc_conf ENABLE true)"
	printf "dis=%s\n" "$([ -f "$MODDIR/disable" ] && echo y || echo n)"
	i=1
	while [ "$i" -le 2 ]; do xc_fuse_trip; i=$((i + 1)); done
	printf "en3=%s\n" "$(xc_conf ENABLE true)"
	printf "dis3=%s\n" "$([ -f "$MODDIR/disable" ] && echo y || echo n)"
' 2>/dev/null)"

case "$_ft_out" in
	*cnt=2*) ok "熔断计数会累加（不是永远 0/3 的摆设）" ;;
	*) bad "熔断计数没涨：'$_ft_out'（熔断器又变摆设了）" ;;
esac
case "$_ft_out" in
	*en=true*) ok "熔断阈值以下不动手（2 次 / 上限 3 次不误熔断）" ;;
	*) bad "没到阈值就误熔断：'$_ft_out'" ;;
esac
case "$_ft_out" in
	*en3=false*) ok "熔断到阈值自动停用模块" ;;
	*) bad "到阈值没停用模块：'$_ft_out'" ;;
esac
case "$_ft_out" in
	*dis3=y*) ok "熔断后留 disable 文件（管理器据此提示用户）" ;;
	*) bad "熔断后没留 disable 文件：'$_ft_out'" ;;
esac

# 应用档位之后必须真的做健康检查 —— 这是熔断唯一的触发入口。
# 判据只找调用点，不管缩进（实际写在 if 里面，用过严的锚点会误报）。
if grep -qE 'xc_camera_health' "$SRC/system/bin/xcam_apply.sh" \
   && grep -qE 'xc_fuse_trip' "$SRC/system/bin/xcam_apply.sh"; then
	ok "应用档位后接入了 HAL 健康检查（熔断有触发入口）"
else
	bad "xcam_apply.sh 里没有接 HAL 健康检查，熔断永远不会被触发"
fi

rm -rf "$_ft" 2>/dev/null

# ---------------------------------------------------------------------------
# 档位列表必须把「有料的」和「只挂继承链的空壳」分开
#
# 为什么必须自动查：31 个档位里有 18 个世代基底一条指令都没有，
# 原先跟真能用的档位混在一列里打出来，用户分不清点哪个有反应 ——
# 实测他自己也提过这个问题。
# ---------------------------------------------------------------------------
_pf="$(MODDIR="$T/mod" sh "$SRC/system/bin/xcamctl" profiles 2>/dev/null)"
case "$_pf" in
	*世代基底*) ok "档位列表区分了世代基底（不跟可用档位混排）" ;;
	*) bad "档位列表没区分世代基底，31 个档位会混在一列里" ;;
esac
# 说明不能是档位名自己重复自己（night-multiframe 的 README 首行曾是「night-multiframe —— 实验档位」）
_dup_desc=""
for _d in "$SRC"/profiles/*/; do
	[ -d "$_d" ] || continue
	_n="${_d%/}"; _n="${_n##*/}"
	for _rf in "$_d/README" "$_d/overrides.list"; do
		[ -f "$_rf" ] || continue
		_f1="$(head -n 1 "$_rf" | sed 's/^[[:space:]]*#*[[:space:]]*//' | tr -d '\r')"
		case "$_f1" in "$_n ——"*|"$_n -"*|"$_n "*) _dup_desc="$_dup_desc $_n(${_rf##*/})" ;; esac
		break
	done
done
if [ -z "$_dup_desc" ]; then
	ok "档位说明不是名字自己重复"
else
	bad "档位说明是名字自重复：$_dup_desc（列表里会打出「xxx —— xxx」）"
fi

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
