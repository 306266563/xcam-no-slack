#!/system/bin/sh
#  平台判定回归测试
#
#  为什么要这个测试：xc_platform 曾把 sdm845 判成 unknown。
#  原因是匹配模式只写了 *sm*，而 sdm845 里 s 后面是 d 不是 m，
#  不存在 "sm" 子串。后果是整台机器平台未识别 ——
#  连带"画质可调性"报成"平台未识别"，档位选择退到 platform-unknown。
#
#  这个测试覆盖全部已知高通/联发科平台串，防止再次漏掉某一代前缀。
#
#  用法: sh test/test-platform.sh

LAB="${XCAM_TEST_LAB:-.}"
if [ ! -f "$LAB/system/bin/xcam_common.sh" ]; then
	printf '找不到 xcam_common.sh（LAB=%s）\n' "$LAB"
	exit 1
fi

_pass=0
_fail=0

# 用一个只认 ro.board.platform 的 getprop 桩来驱动 xc_platform
#
# 桩放在私有临时目录里，用完整个删掉。
# 不要写 /tmp/getprop：那会覆盖系统上的真 getprop，
# 测试中途被打断就会把假命令留在设备上。
_probe() {
	# $1 = 平台串, $2 = ro.hardware（可空）
	_d="$(mktemp -d 2>/dev/null || echo "/tmp/xc-plat.$$")"
	mkdir -p "$_d" 2>/dev/null
	cat > "$_d/getprop" <<EOF
#!/bin/sh
case "\$1" in
  ro.board.platform) echo "$1" ;;
  ro.hardware)       echo "$2" ;;
  *) exit 0 ;;
esac
EOF
	chmod +x "$_d/getprop"
	(
		PATH="$_d:$PATH"
		MODDIR="$LAB" . "$LAB/system/bin/xcam_common.sh" >/dev/null 2>&1
		xc_platform
	)
	rm -rf "$_d" 2>/dev/null
}

_check() {
	_want="$1"; _plat="$2"; _hw="$3"
	_got="$(_probe "$_plat" "$_hw")"
	if [ "$_got" = "$_want" ]; then
		_pass=$((_pass + 1))
	else
		_fail=$((_fail + 1))
		printf '  [FAIL] %-12s (hw=%-10s) 期望 %s，得到 %s\n' "$_plat" "${_hw:--}" "$_want" "$_got"
	fi
}

printf '平台判定回归测试\n\n'

printf '高通（sm 系，8150 起）:\n'
for p in sm8150 sm8250 sm8350 sm8450 sm8475 sm8550 sm8650 sm8750 sm8850 \
         sm7325 sm6375 sm6225; do
	_check qcom "$p" ""
done

printf '高通（sdm 系，845 及更早 —— 历史 bug 就在这一代）:\n'
for p in sdm845 sdm710 sdm660 sdm636 sdm632 sdm439 sdm429; do
	_check qcom "$p" ""
done

printf '高通（msm 系，835 及更早）:\n'
for p in msm8998 msm8996 msm8994 msm8974; do
	_check qcom "$p" ""
done

printf '高通（代号型平台串）:\n'
for p in kona kalama taro cape waipio pineapple sun canoe kaanapali; do
	_check qcom "$p" ""
done

printf '高通（ro.hardware 兜底）:\n'
_check qcom "unknownplat" "qcom"
_check qcom "" "sdm845"

printf '联发科:\n'
for p in mt6989 mt6985 mt6983 mt6895 mt6893 mt6877 mt6833 mt6789 mt6768 mt6765; do
	_check mtk "$p" ""
done
_check mtk "" "mt6789"

printf '三星:\n'
_check exynos "exynos990" ""

# ---------------------------------------------------------------------------
# 世代映射（xc_soc_series）
#
# 为什么单独测：平台判定与世代映射是两张表，往一张加代号很容易忘了另一张。
# 真机实测踩到：Xiaomi 15（dada）报的是 sun（不是 sm8750）——
# xc_platform 有 *sun* 所以认出是高通，而 xc_soc_series 只写了 sm8750，
# 世代就退化成字符串 "sun"，比 unknown 更糟（看起来像个正常值，
# 档位解析会去找一个叫 soc-sun 的档位）。
# ---------------------------------------------------------------------------
printf '世代映射（含高通内部代号）:\n'
_probe_soc() {
	# $1 = ro.board.platform, $2 = 期望世代
	_d="$(mktemp -d 2>/dev/null || echo "/tmp/xc-soc.$$")"
	mkdir -p "$_d" 2>/dev/null
	cat > "$_d/getprop" <<EOF
#!/bin/sh
case "\$1" in
  ro.board.platform) echo "$1" ;;
  *) exit 0 ;;
esac
EOF
	chmod +x "$_d/getprop"
	_got="$( PATH="$_d:$PATH" MODDIR="$LAB" sh -c '
		. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
		xc_soc_series' )"
	rm -rf "$_d" 2>/dev/null
	if [ "$_got" = "$2" ]; then
		_pass=$((_pass + 1))
	else
		_fail=$((_fail + 1))
		printf '  [FAIL] %-12s 期望 %s，得到 %s\n' "$1" "$2" "$_got"
	fi
}
_probe_soc_label() {
	# $1 = device code, $2 = ro.soc.model, $3 = board platform, $4 = expected label
	_d="$(mktemp -d 2>/dev/null || echo "/tmp/xc-soc-label.$")"
	mkdir -p "$_d" 2>/dev/null
	cat > "$_d/getprop" <<EOF
#!/bin/sh
case "\$1" in
  ro.product.device) echo "$1" ;;
  ro.soc.model) echo "$2" ;;
  ro.board.platform) echo "$3" ;;
  *) exit 0 ;;
esac
EOF
	chmod +x "$_d/getprop"
	_got="$(PATH="$_d:$PATH" MODDIR="$LAB" sh -c '
		. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
		xc_soc_label
	')"
	rm -rf "$_d" 2>/dev/null
	if [ "$_got" = "$4" ]; then
		_pass=$((_pass + 1))
	else
		_fail=$((_fail + 1))
		printf '  [FAIL] SoC label device=%s model=%s board=%s expected=%s got=%s\n' "$1" "$2" "$3" "$4" "$_got"
	fi
}
_probe_soc_label umi "" kona "Snapdragon 865"
_probe_soc_label alioth "" kona "Snapdragon 870"
_probe_soc_label unknown "SM8250-AC" kona "Snapdragon 870"
_probe_soc_label unknown "SM8250-AB" kona "Snapdragon 865 Plus"
_probe_soc_label unknown "" kona "SM8250 family (model unknown)"
printf '  （5 条 SoC 实际型号显示规则已校验）\n'

_probe_soc sun          qcom-8elite
_probe_soc sm8750       qcom-8elite
_probe_soc pineapple    qcom-8gen3
_probe_soc sm8650       qcom-8gen3
_probe_soc kalama       qcom-8gen2
_probe_soc taro         qcom-8gen1
_probe_soc cape         qcom-8gen1
_probe_soc canoe        qcom-8elite-gen5
_probe_soc kona         qcom-870
_probe_soc lahaina      qcom-888
printf '  （10 个代号已校验）\n'

printf '\n  通过: %s   失败: %s\n' "$_pass" "$_fail"
[ "$_fail" = "0" ] || exit 1
exit 0
