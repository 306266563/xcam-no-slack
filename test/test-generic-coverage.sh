#!/bin/sh
# ============================================================================
#  test/test-generic-coverage.sh —— 通用性一致性门
#
#  为什么需要（这是本模块最容易出的错）：
#    模块是通用型的，但 bug 总在某台真机上被发现，
#    改的时候很容易"就着那台机器修" —— 结果这台对了，下台又不对。
#    真机反馈原话："以免这个机型对了下个机型又不对了"。
#
#  这道门做的事：把各张辅助表和设备注册表交叉核对，
#    注册表认得的每台机器，它的芯片名和主摄型号都必须能被解析出来。
#    对不上就报出来 —— 不靠真机发现。
# ============================================================================
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SRC" || exit 1

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  [ok]   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  [FAIL] %s\n' "$1"; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/mod/config" "$T/mod/system/bin"
cp config/*.list "$T/mod/config/" 2>/dev/null
cp system/bin/xcam_common.sh "$T/mod/system/bin/"
printf 'id=x\nname=x\n' > "$T/mod/module.prop"

_in() { MODDIR="$T/mod" sh -c "
	. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
	$1" 2>&1; }

printf '\n== 通用性一致性门 ==\n\n'

# ---------------------------------------------------------------------------
# 1. 注册表里每台机器的平台串，都要能被 xc_chip_name 解析成商品名
#    （解析不出来会退回显示原始串，如 "sun" —— 不算崩，但不好看也不通用）
# ---------------------------------------------------------------------------
printf -- '--- 芯片名覆盖 ---\n'
# 直接从注册表函数体里取，不依赖有没有 dump 接口
# （原先调用 xc_dev_registry_dump，那函数不存在，于是"0 个平台串全通过" ——
#   一个什么都没测的绿灯，比红灯更危险）
_reg="$(sed -n '/^xc_device_registry()/,/^}/p' system/bin/xcam_common.sh)"
if [ -z "$_reg" ]; then
	bad "取不到设备注册表（函数改名了？）—— 本节没测到东西"
else
	_plats="$(printf '%s\n' "$_reg" | grep -E '^[a-z0-9]' | awk -F'|' 'NF>=3 {print $3}' | sort -u | grep .)"
	_n_plat=0; _n_miss=0; _miss=""
	for _p in $_plats; do
		_n_plat=$((_n_plat + 1))
		_cn="$(_in "xc_chip_name '$_p'")"
		if [ "$_cn" = "$_p" ]; then
			_n_miss=$((_n_miss + 1))
			_miss="$_miss $_p"
		fi
	done
	if [ "$_n_plat" = "0" ]; then
		bad "注册表里没抽到任何平台串 —— 本节没测到东西"
	elif [ "$_n_miss" = "0" ]; then
		ok "注册表全部 $_n_plat 个平台串都有芯片商品名"
	else
		bad "$_n_miss/$_n_plat 个平台串没有商品名:$_miss"
		printf '         这些机型在操作按钮里会显示原始平台串（如 sun）\n'
	fi
fi

# ---------------------------------------------------------------------------
# 2. 注册表里每台机器的主摄型号，都要能在 sensor-sizes.list 里被反推出来
#    （否则那台机器上"按底尺寸反推型号"给不出候选）
# ---------------------------------------------------------------------------
printf -- '--- 主摄型号覆盖 ---\n'
_mains="$(printf '%s\n' "$_reg" | awk -F'|' 'NF>=6 {print $6}' | tr ',' '\n' | grep -vE '^$|unknown|未知' | sort -u)"
_n_main=0; _n_miss=0; _missm=""
for _s in $_mains; do
	_n_main=$((_n_main + 1))
	# 只要能在这张表里找到该型号即可（表里任一候选命中就算覆盖）
	if ! grep -qiE "(^|[|,])$_s([,|]|$)" config/sensor-sizes.list 2>/dev/null; then
		_n_miss=$((_n_miss + 1))
		_missm="$_missm $_s"
	fi
done
if [ "$_n_miss" = "0" ]; then
	ok "注册表全部 $_n_main 个主摄型号都在尺寸表里"
else
	bad "$_n_miss/$_n_main 个主摄型号不在尺寸表里:$_missm"
	printf '         这些机型上底尺寸反推会给不出候选\n'
fi

# ---------------------------------------------------------------------------
# 3. 尺寸表里每一条都要能被 xc_sensor_by_size 真的匹配上
#    （写了但匹配不到 = 死数据，等于没写）
# ---------------------------------------------------------------------------
printf -- '--- 尺寸表自洽 ---\n'
_n_row=0; _n_dead=0; _dead=""
while IFS='|' read -r _dim _cand _note; do
	case "$_dim" in ''|\#*) continue ;; esac
	_w="${_dim%%x*}"; _h="${_dim#*x}"
	_n_row=$((_n_row + 1))
	_got="$(_in "xc_sensor_by_size '$_w' '$_h'")"
	[ -n "$_got" ] || { _n_dead=$((_n_dead + 1)); _dead="$_dead $_dim"; }
done < config/sensor-sizes.list
if [ "$_n_dead" = "0" ]; then
	ok "尺寸表 $_n_row 条全部可匹配（无死数据）"
else
	bad "$_n_dead/$_n_row 条匹配不到:$_dead"
fi

# ---------------------------------------------------------------------------
# 4. 每个档位目录都要同时有 overrides.list 和 README
#    （通用性的一部分：任何机型拿到任何档位，都要能看懂它干什么）
# ---------------------------------------------------------------------------
printf -- '--- 档位完整性 ---\n'
_n_p=0; _n_bad=0; _badp=""
for _d in profiles/*/ ; do
	[ -d "$_d" ] || continue
	_n="$(_basename="${_d%/}"; printf '%s' "${_basename##*/}")"
	_n_p=$((_n_p + 1))
	if [ ! -f "$_d/overrides.list" ] || [ ! -f "$_d/README" ]; then
		_n_bad=$((_n_bad + 1))
		_badp="$_badp $_n"
	fi
done
if [ "$_n_bad" = "0" ]; then
	ok "全部 $_n_p 个档位都有 overrides.list + README"
else
	bad "$_n_bad 个档位不完整:$_badp"
fi

# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# 5. 每个用户可选档位都要在 config/xcam.conf 里有对应开关与说明
#
# 真机反馈：说明不该堆在管理器输出里（一打开满屏字），
# 应该放配置文件。所以这里查的是 xcam.conf，不是 action.sh。
# 自动选择链的内部档位（device-*/soc-*/platform-*/safe-*）不查 ——
# 它们按机型自动套用，不需要用户开关。
# ---------------------------------------------------------------------------
printf -- '--- 档位开关覆盖 ---\n'
_n_undoc=0; _undoc=""
for _d in profiles/*/ ; do
	[ -d "$_d" ] || continue
	_b="${_d%/}"; _nm="${_b##*/}"
	case "$_nm" in
		_*|base|safe-*|device-*|soc-*|platform-*) continue ;;
	esac
	if grep -q -- "$_nm" config/xcam.conf 2>/dev/null; then
		:
	else
		_n_undoc=$((_n_undoc + 1))
		_undoc="$_undoc $_nm"
	fi
done
if [ "$_n_undoc" = "0" ]; then
	ok "全部用户可选档位都在 xcam.conf 里有说明"
else
	bad "$_n_undoc 个档位没在 xcam.conf 里出现:$_undoc"
fi
# 每个增强档开关都要有对应的接线（否则开关是摆设）
_applyf='system/bin/xcam_apply.sh'
for _k in ENABLE_FAST_CAMERA ENABLE_PERF_THREAD ENABLE_PERF_THERMAL ENABLE_MTK_LIVEVIEW ENABLE_NIGHT_MULTIFRAME ENABLE_PERF_CAMERA; do
	if grep -q "$_k" "$_applyf" 2>/dev/null; then
		ok "开关 $_k 已接线到应用引擎"
	else
		bad "开关 $_k 没接线（改了不会生效）"
	fi
done
printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
