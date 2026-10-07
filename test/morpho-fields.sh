#!/bin/sh
# ============================================================================
#  test/morpho-fields.sh —— 验证 night_morpho_rows 解析出全部可调字段
#
#  为什么需要
#  夜景报告原来只解析 mergenumber / y_nr_level。后来发现固件里还有
#  sharpness（清晰度，主摄实测=0 = 锐化被关掉）和 spike_noise_level
#  （亮噪点抑制，主摄实测=0），它们才是"清晰度/解析力"与"夜景亮噪点"
#  这两个需求真正的抓手。
#
#  但如果解析器没把它们读出来，报告就会静默少两列 —— 用户看不到，
#  以为厂商没这个能力，于是白白放弃优化空间。所以必须锁住。
#
#  断言
#    ① 6 个字段都在（camera iso mergenumber y_nr_level sharpness spike）
#    ② 主摄 sharpness 全部为 0（这是厂商关掉锐化的事实，
#       我们的档位能否抬高它，取决于这个事实成立）
#    ③ 前置 sharpness = 100（满值）—— 证明"只抬高不降低"不会去动它
#    ④ 字段顺序不能变：night_morpho_verdict 只认前 4 个
#
#  用法: sh test/morpho-fields.sh [仓库根目录]
# ============================================================================

SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32m[ok]\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31m[FAIL]\033[0m %s\n' "$1"; }

FX="$SRC/docs/reference/polaris-morpho_lowlight4.0.xml"
for need in "$FX" "$SRC/system/bin/xcam-night" "$SRC/system/bin/xcam_common.sh"; do
	[ -f "$need" ] || {
		printf '  [跳过] 缺少 %s\n\n  通过: 0   失败: 0   警告: 1\n' "$need"
		exit 0
	}
done

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT INT TERM

# 假 getprop：让 xc_device_code 返回 polaris（固件样本就是这个机型段）
mkdir -p "$T/fb"
printf '#!/bin/sh\ncase "$1" in\n  ro.product.device) printf "polaris\\n" ;;\n  ro.board.platform) printf "sdm845\\n" ;;\n  *) printf "\\n" ;;\nesac\n' > "$T/fb/getprop"
chmod +x "$T/fb/getprop"
PATH="$T/fb:$PATH"; export PATH

mkdir -p "$T/mod/run" "$T/mod/config"
# ⚠ 必须把 config/ 也放进临时 MODDIR —— xc_sensor_lookup 读的是
#   $MODDIR/config/sensors.list。漏了这一步，规格查询永远返回空，
#   会把"测试环境没搭好"误报成"规格库有问题"。
cp "$SRC/config/sensors.list" "$T/mod/config/" 2>/dev/null
MODDIR="$T/mod"
XC_CONF_DEFAULT="$SRC/config/xcam.conf"
XC_CONF_APPLIED="$T/mod/run/applied.conf"
export MODDIR XC_CONF_DEFAULT XC_CONF_APPLIED

( . "$SRC/system/bin/xcam_common.sh" 2>/dev/null
  command -v xc_device_code >/dev/null 2>&1 || exit 9
  xc_device_code ) > "$T/dev.txt" 2>/dev/null
if [ "$(cat "$T/dev.txt" 2>/dev/null)" != "polaris" ]; then
	printf '  [跳过] 机型探测未生效（得到 "%s"），测试环境不成立\n' "$(cat "$T/dev.txt")"
	printf '\n  通过: 0   失败: 0   警告: 1\n'
	exit 0
fi

# 抽 night_morpho_rows 定义。
# ⚠ 不能用 `sed -n '/^fn()/,/^}/p'` —— 这个函数里嵌了 awk 程序，
#   而 awk 的 `}`（比如 END 块）也顶格写，sed 会在那里提前截断，
#   抽到一个半截函数。改成抽到下一个顶层函数定义或文件末尾。
awk '
	/^night_morpho_rows\(\)/ { inf = 1 }
	inf && NR > 1 && /^[A-Za-z_][A-Za-z0-9_]*\(\)/ && !/^night_morpho_rows\(\)/ { exit }
	inf { print }
' "$SRC/system/bin/xcam-night" > "$T/fn.sh" 2>/dev/null
if [ ! -s "$T/fn.sh" ]; then
	printf '  [FAIL] 抽不出 night_morpho_rows 定义\n\n  通过: 0   失败: 1\n'
	exit 1
fi
# 抽取边界自检：必须是个像样的函数体，不许退化成空/半截
_fn_lines="$(grep -c . "$T/fn.sh")"
if [ "$_fn_lines" -lt 20 ]; then
	printf '  [FAIL] 抽到的函数只有 %s 行（<20）—— 抽取边界错了，测试不可信\n' "$_fn_lines"
	printf '\n  通过: 0   失败: 1\n'
	exit 1
fi
# ⚠ 锚点要按文件里的实际写法写：
#    · awk 里是 <\/iso> 而不是 </iso>
#    · 这个函数的 awk 没有 END 块（我第一版想当然写了 END，于是误报——
#      又一次"先怀疑测试，别急着怀疑被测代码"）
for _anchor in 'mergenumber' 'y_nr_level' 'sharpness' 'spike_noise_level' 'iso>' 'inDev' 'printf'; do
	grep -q "$_anchor" "$T/fn.sh" || {
		printf '  [FAIL] 抽到的函数里缺锚点 "%s" —— 抽取范围错了\n\n  通过: 0   失败: 1\n' "$_anchor"
		exit 1
	}
done
# 反向锚点：不许越界吃到下一个函数
if grep -q '^night_morpho_verdict()' "$T/fn.sh"; then
	printf '  [FAIL] 抽取越界（吃进了 night_morpho_verdict）\n\n  通过: 0   失败: 1\n'
	exit 1
fi

printf '\n== morpho 字段解析（night_morpho_rows）==\n'

# 单独 source 这个函数（不 source xcam-night 主体：它有顶层执行代码）
# ⚠ 还必须 source 公共库：night_morpho_rows 依赖 xc_device_code 拿机型代号，
#   不 source 的话它退化成 __none__，解析结果全空 —— 会被误判成"函数坏了"。
. "$SRC/system/bin/xcam_common.sh" 2>/dev/null
. "$T/fn.sh" 2>/dev/null
if ! command -v night_morpho_rows >/dev/null 2>&1; then
	printf '  [FAIL] night_morpho_rows 未定义\n\n  通过: 0   失败: 1\n'
	exit 1
fi
if [ "$(xc_device_code 2>/dev/null)" != "polaris" ]; then
	printf '  [FAIL] xc_device_code 不是 polaris（实际 "%s"）—— 测试前提不成立\n' "$(xc_device_code 2>/dev/null)"
	printf '\n  通过: 0   失败: 1\n'
	exit 1
fi
ok "抽到 night_morpho_rows（$_fn_lines 行，含全部锚点）"

_rows="$(night_morpho_rows "$FX" 2>/dev/null)"
if [ -z "$_rows" ]; then
	bad "night_morpho_rows 返回空（polaris 段没解析出来）"
	printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
	exit 1
fi

# ① 字段数必须是 6
_nf="$(printf '%s\n' "$_rows" | head -n1 | awk -F'\t' '{print NF}')"
if [ "$_nf" = "6" ]; then
	ok "每行 6 个字段（camera/iso/mergenumber/y_nr_level/sharpness/spike）"
else
	bad "字段数应为 6，实际 $_nf —— 新字段没解析出来？（报告会静默少两列）"
fi

# ② 主摄(cam0) sharpness 必须全部是 0 —— 这是"厂商关掉锐化"的事实依据
_c0="$(printf '%s\n' "$_rows" | awk -F'\t' '$1=="0"{print $5}' | sort -u | tr '\n' ' ' | sed 's/ *$//')"
if [ "$_c0" = "0" ]; then
	ok "主摄 sharpness 全部为 0（厂商确实关掉了锐化 —— 档位可以抬高它）"
else
	bad "主摄 sharpness 期望全 0，实际 '$_c0' —— 固件样本变了？档位策略需重新评估"
fi

# ③ 前置(cam1) sharpness 必须是 100（满值）—— 证明"只抬高不降低"不会动它
_c1="$(printf '%s\n' "$_rows" | awk -F'\t' '$1=="1"{print $5}' | sort -u | tr '\n' ' ' | sed 's/ *$//')"
if [ "$_c1" = "100" ]; then
	ok "前置 sharpness 全为 100（满值）—— 只抬高不降低，不会把它改差"
else
	bad "前置 sharpness 期望 100，实际 '$_c1'"
fi

# ④ 主摄 spike_noise_level 必须是 0（没开）
_sp0="$(printf '%s\n' "$_rows" | awk -F'\t' '$1=="0"{print $6}' | sort -u | tr '\n' ' ' | sed 's/ *$//')"
if [ "$_sp0" = "0" ]; then
	ok "主摄 spike_noise_level 全为 0（亮噪点抑制没开 —— 夜景可提升点）"
else
	bad "主摄 spike_noise_level 期望 0，实际 '$_sp0'"
fi

# ⑤ 字段顺序不能变：前 4 个字段必须仍是 camera/iso/mergenumber/y_nr_level，
#    否则 night_morpho_verdict（只认前 4 个）会读错
_verdict_src="$(sed -n '/^night_morpho_verdict()/,/^}/p' "$SRC/system/bin/xcam-night" 2>/dev/null)"
if printf '%s' "$_verdict_src" | grep -q "read -r _c _i _m _y"; then
	ok "night_morpho_verdict 仍按前 4 字段读（字段是追加而非插入）"
else
	bad "night_morpho_verdict 的读取字段变了 —— 新字段可能插错位置"
fi

# ⑥ 主摄 mergenumber 全 1（这仍是"需要多帧"的根本依据）
_mn="$(printf '%s\n' "$_rows" | awk -F'\t' '$1=="0"{print $3}' | sort -u | tr '\n' ' ' | sed 's/ *$//')"
if [ "$_mn" = "1" ]; then
	ok "主摄 mergenumber 全为 1（单帧硬扛 —— 多帧档位的依据仍成立）"
else
	bad "主摄 mergenumber 期望全 1，实际 '$_mn'"
fi

# ===========================================================================
#  ⑦ sensor 名清洗（真机回传暴露的问题）
#
#  用户真机（MIX 2S）回传的 tuning 表原始名是：
#      default primax_ov5675 semco_imx363 semco_s5k3m3
#  第一版直接把原始名当 sensor 型号用，于是：
#    · `default` 被当成一颗 sensor -> 报告写"合计 4 颗"（多了个不是 sensor 的）
#    · `semco_imx363` 带着模组厂前缀 -> config/sensors.list 查不到 -> 规格栏全空
#
#  这些断言用的就是真机实际出现过的字符串，不是编的。
# ===========================================================================
if command -v xc_sensor_strip_prefix >/dev/null 2>&1; then
	_sp_ok=1
	# (输入 -> 期望) 全部来自真机回传
	for _pair in "default:" "unknown:" "primax_ov5675:ov5675" "semco_imx363:imx363" \
	             "semco_s5k3m3:s5k3m3" "s5k3m3sn03:s5k3m3sn03" "imx333:imx333"; do
		_in="${_pair%%:*}"; _want="${_pair##*:}"
		_got="$(xc_sensor_strip_prefix "$_in" 2>/dev/null)"
		if [ "$_got" != "$_want" ]; then
			bad "xc_sensor_strip_prefix '$_in' 期望 '$_want'，实际 '$_got'"
			_sp_ok=0
		fi
	done
	[ "$_sp_ok" = "1" ] && ok "sensor 名清洗正确（去模组厂前缀 + 丢掉 default/unknown）"

	# 清洗后的名字必须能在规格库里查到 —— 这是"前缀没去干净"的判据
	_d="$(xc_sensor_desc imx363 2>/dev/null)"
	if [ -n "$_d" ]; then
		ok "清洗后的 imx363 能在规格库查到：$_d"
	else
		bad "imx363 查不到规格 —— 型号名或规格库有问题"
	fi
else
	bad "xc_sensor_strip_prefix 未定义（sensor 名清洗功能缺失）"
fi

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
