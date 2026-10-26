#!/bin/sh
# ============================================================================
#  机型显示回归
#
#  为什么要有这一道：
#    ro.product.model 在真机上是 22041216C、M098FE、23078RKD5C 这种内部编号，
#    用户根本认不出是哪台机器。真正该显示的是 ro.product.marketname
#    （Redmi Note 11T Pro）。这个坑修过不止一次：xcamctl status 修好了，
#    action.sh、customize.sh、xcam-night、dump、gcam 段还各自写着旧的拼接，
#    于是同一台机器在不同界面显示两种名字。
#
#  这道门守三件事：
#    ① 面向用户的输出里不能再出现裸的内部编号
#    ② 不能再出现品牌重复（Xiaomi Xiaomi MIX 2S、Redmi REDMI K60 Ultra）
#    ③ 源码里不能再有 brand 与 model 相邻拼接的写法
#
#  判定只用 ASCII：内部编号本身就是 ASCII，不依赖中文匹配 ——
#  跨 shell 的中文 grep 在 GBK 环境下必然失败，本项目踩过。
#
#  性能：每台机型只搭一次模拟环境，四条命令在同一个环境里连着跑，
#  用 @@@CMD 标记切段后再逐段判定。分四次调用会把建环境的时间乘四
#  （实测 6 台 × 4 次 = 超过 400 秒，压不下来）。
# ============================================================================

set -u

ROOT="$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)"
[ -n "$ROOT" ] || ROOT="."
cd "$ROOT" || exit 1

_pass=0
_fail=0

ok() {
	_pass=$((_pass + 1))
	printf '  [ok] %s\n' "$1"
}

no() {
	_fail=$((_fail + 1))
	printf '  [FAIL] %s\n' "$1"
}

_T="$(mktemp -d 2>/dev/null)" || _T="/tmp/xcam_md_$$"
mkdir -p "$_T"

# 一次搭环境跑四条命令，输出按 @@@CMD 切段存进 $_T
_out=""
run_dev() {
	sh "$ROOT/tools/sim-device.sh" "$1" "
		printf '@@@CMD|status\n'
		sh \"\$MODDIR/system/bin/xcamctl\" status 2>&1
		printf '@@@CMD|check\n'
		sh \"\$MODDIR/system/bin/xcamctl\" check 2>&1
		printf '@@@CMD|action\n'
		sh \"\$MODDIR/action.sh\" 2>&1
		printf '@@@CMD|night\n'
		sh -c \". \\\"\\\$MODDIR/system/bin/xcam_common.sh\\\" >/dev/null 2>&1; . \\\"\\\$MODDIR/system/bin/xcam-night\\\"\" 2>&1
	" > "$_T/raw.txt" 2>/dev/null

	# 切段：awk 遇到 @@@CMD|x 就把后续行写进 x.txt
	awk '
		/^@@@CMD\|/ { name = substr($0, 8); next }
		name != "" { print > ("'"$_T"'/" name ".txt") }
	' "$_T/raw.txt" 2>/dev/null
}

printf '\n== 机型显示 ==\n'

# 只跑四台，各自覆盖一个分支：
#   polaris  model 是 marketname 子串（MIX 2S ⊂ Xiaomi MIX 2S），走跳过分支
#   xaga     联发科，model 是纯数字编号
#   songyuan 型号带品牌前缀 REDMI（全大写）
#   corot    marketname 全大写而 brand 是 Redmi，专测大小写不一致
# socrates 与 dada 的显示格式与上面重复，跑进来只是多花一分半钟。
for _dev in polaris xaga songyuan corot; do
	_mkt="$(cat "$ROOT/test/fixtures/device/$_dev/marketname" 2>/dev/null)"
	_mdl="$(cat "$ROOT/test/fixtures/device/$_dev/model" 2>/dev/null)"
	[ -n "$_mkt" ] || continue

	rm -f "$_T"/status.txt "$_T"/check.txt "$_T"/action.txt "$_T"/night.txt
	run_dev "$_dev"

	for _cmd in status check action night; do
		_o="$(cat "$_T/$_cmd.txt" 2>/dev/null)"
		_tag="$_dev / $_cmd"

		if [ -z "$_o" ]; then
			no "$_tag 没有输出（模拟环境没跑起来）"
			continue
		fi

		# ① 必须出现 marketname
		case "$_o" in
			*"$_mkt"*) ok "$_tag 显示 marketname" ;;
			*) no "$_tag 没显示 marketname（应含 $_mkt）" ;;
		esac

		# ② 不能出现裸内部编号。polaris 的 model 恰好是 marketname 的子串
		#    （MIX 2S ⊂ Xiaomi MIX 2S），对它跳过这一条。
		case "$_mkt" in
			*"$_mdl"*) ;;
			*)
				case "$_o" in
					*"$_mdl"*) no "$_tag 出现内部编号 $_mdl" ;;
					*) ok "$_tag 没有内部编号" ;;
				esac
				;;
		esac

		# ③ 不能品牌重复：marketname 首词连出现两次
		_first="$(printf '%s' "$_mkt" | awk '{print $1}')"
		_n="$(printf '%s' "$_o" | grep -oF "$_first $_first" | wc -l | tr -d ' ')"
		[ "$_n" = "0" ] && ok "$_tag 品牌没重复" || no "$_tag 品牌重复（$_first $_first）"
	done
done

# ---------------------------------------------------------------------------
# 回退分支：机型没有 ro.product.marketname（老固件、非小米、部分定制 ROM）
#
# fixture「nomarket」故意不放 marketname 文件，tools/sim-device.sh 的假 getprop
# 就会回空 —— 正好走 xc_model_display 里「退回 brand + model」那条路。
# 这条分支以前一条断言都没有：真出问题（型号丢了、或品牌重复）没人会发现。
# ---------------------------------------------------------------------------
printf '\n== 没有 marketname 的回退 ==\n'
_nm="$(sh "$ROOT/tools/sim-device.sh" nomarket "
	sh \"\$MODDIR/system/bin/xcamctl\" status 2>&1
	sh \"\$MODDIR/action.sh\" 2>&1
" 2>/dev/null)"

case "$_nm" in
	*"Redmi 22041216C"*) ok "nomarket / 退回 brand + model" ;;
	*) no "nomarket / 没有退回 brand + model（应出现「Redmi 22041216C」）" ;;
esac
case "$_nm" in
	*"Redmi Redmi"*) no "nomarket / 品牌重复（Redmi Redmi）" ;;
	*) ok "nomarket / 品牌没重复" ;;
esac
case "$_nm" in
	"") no "nomarket / 整段没有输出（模拟环境没跑起来）" ;;
	*) ok "nomarket / 有输出" ;;
esac

# 报告类命令的头部走同一套
printf '\n== 报告头部 ==\n'
sh "$ROOT/tools/sim-device.sh" xaga "sh \"\$MODDIR/system/bin/xcamctl\" libs list" > "$_T/libs.txt" 2>/dev/null
if grep -q '22041216C' "$_T/libs.txt" 2>/dev/null; then
	no "libs 报头出现内部编号"
else
	ok "libs 报头没有内部编号"
fi
if grep -qF 'Redmi Note 11T Pro' "$_T/libs.txt" 2>/dev/null; then
	ok "libs 报头显示 marketname"
else
	no "libs 报头没显示 marketname"
fi

# 安装界面的设备信息段
printf '\n== 安装界面 ==\n'
if sed -n '/设备信息/,/ABI/p' "$ROOT/customize.sh" 2>/dev/null | grep -q 'xc_model_display'; then
	ok "customize.sh 设备信息走 xc_model_display"
else
	no "customize.sh 设备信息还在拼 brand + model"
fi

# 源码兜底扫描
printf '\n== 源码扫描 ==\n'
_hits=""
for _f in "$ROOT"/system/bin/xcamctl "$ROOT"/system/bin/xcam-night \
	"$ROOT"/system/bin/xcam-fw "$ROOT"/system/bin/xcam-libs \
	"$ROOT"/system/bin/xcam-iso "$ROOT"/system/bin/xcam-scan \
	"$ROOT"/action.sh "$ROOT"/customize.sh; do
	[ -f "$_f" ] || continue
	_n="$(awk '
		/ro\.product\.brand/ { b = NR }
		/ro\.product\.model/ { if (b > 0 && NR - b <= 3) c++ }
		END { print c + 0 }
	' "$_f")"
	[ "$_n" = "0" ] || _hits="$_hits ${_f##*/}:$_n"
done
[ -z "$_hits" ] && ok "没有残留的 brand + model 拼接" || no "残留拼接:$_hits"

# xc_sig 的 model= 是指纹字段，不是给人看的，必须保持原样：
# 换成 marketname 会让新旧签名无法比对。
printf '\n== 指纹字段 ==\n'
if grep -q 'model=%s(%s)' "$ROOT/system/bin/xcam_common.sh" 2>/dev/null; then
	ok "xc_sig 指纹仍用 model"
else
	no "xc_sig 的 model= 指纹字段被改动了"
fi

rm -rf "$_T"

printf '\n  通过: %s   失败: %s\n' "$_pass" "$_fail"
[ "$_fail" = "0" ] || exit 1
exit 0
