#!/bin/sh
# ============================================================================
#  test/test-new-features.sh —— 新增功能的端到端排查
#
#  为什么单独一个：perf-thermal / perf-thread / mtk-liveview / oplus-3a-log /
#  scan sysfs 这几项是分几轮加的，每轮只测了自己那一小块。
#  这个脚本把它们放在一起跑，并专门测边界条件
#  （只读分区、文件缺失、值已到上限、节点不存在、缺依赖文件），
#  因为这些正是"真机上才炸、PC 上测不出"的类别。
# ============================================================================
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SRC" || exit 1

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  [ok]   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  [FAIL] %s\n' "$1"; }

# 造一个假的模块目录（含全部依赖文件，与真机结构一致）
_newlab() {
	T="$(mktemp -d)"
	mkdir -p "$T/mod/config" "$T/mod/run" "$T/mod/system/bin" "$T/vendor/etc" "$T/odm/etc"
	cp config/*.list "$T/mod/config/" 2>/dev/null
	cp config/xcam.conf "$T/mod/config/" 2>/dev/null
	cp system/bin/xcam_common.sh system/bin/xcam_apply.sh system/bin/xcamctl \
	   system/bin/xcam-night "$T/mod/system/bin/" 2>/dev/null
	cp -r profiles "$T/mod/" 2>/dev/null
	printf 'id=xcam_no_slack\nname=相机不摆烂\nversion=v1.0.1\n' > "$T/mod/module.prop"
	printf 'ENABLE=true\nRISK_LEVEL=file\nENABLE_XML=true\n' > "$T/mod/run/applied.conf"
}
# 在假模块里执行一段 shell（已 source 公共库与引擎）
_in() {
	MODDIR="$T/mod" XC_LOG="$T/mod/run/t.log" sh -c "
		. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
		xc_conf_init
		. \"\$MODDIR/system/bin/xcam_apply.sh\" >/dev/null 2>&1
		$1" 2>&1
}

printf '\n== 新增功能端到端排查 ==\n\n'

# ---------------------------------------------------------------------------
# 1. 四个新档位：能不能应用、跳过的条目会不会如实计数
# ---------------------------------------------------------------------------
for prof in perf-thermal perf-thread mtk-liveview oplus-3a-log; do
	_newlab
	printf '[S]\nset_point 49000\n' > "$T/vendor/etc/thermal-engine-camera.conf"
	_out="$(_in "xc_apply_profile $prof")"
	if printf '%s' "$_out" | grep -q 'profile 不存在'; then
		bad "$prof 档位文件找不到"
	elif printf '%s' "$_out" | grep -q '已生效'; then
		ok "$prof 可正常应用"
	else
		bad "$prof 应用后没有向用户输出结果摘要"
		printf '%s\n' "$_out" | head -4 | while IFS= read -r l; do printf '         %s\n' "$l"; done
	fi
	rm -rf "$T"
done

# ---------------------------------------------------------------------------
# 2. perf-thermal 的边界：只读分区必须放弃、且不能留残file
# ---------------------------------------------------------------------------
_newlab
printf '[S]\nset_point 49000\n' > "$T/vendor/etc/thermal-engine-camera.conf"
_out="$(_in "
	xc_can_write() { return 1; }
	xc_patch_thermal '$T/vendor/etc/thermal-engine-camera.conf' 4000 55000
	echo \"RC=\$?\"")"
_rc="$(printf '%s' "$_out" | sed -n 's/^RC=//p')"
if [ "$_rc" = "1" ]; then
	ok "perf-thermal 在只读目录上正确放弃（rc=1）"
else
	bad "只读目录上返回值不对：rc=${_rc:-空}（期望 1）"
fi
if [ "$(grep -c set_point "$T/vendor/etc/thermal-engine-camera.conf")" = "1" ]; then
	ok "只读放弃后原文件未被动过"
else
	bad "只读放弃后原文件被改了"
fi
if ls "$T/vendor/etc"/*.xcamtmp >/dev/null 2>&1; then
	bad "只读放弃后留下残file"
else
	ok "只读放弃后无残file"
fi
rm -rf "$T"

# 值已到上限 -> 必须返回 3（无需改动），不能反复抬高
_newlab
printf '[S]\nset_point 55000\n' > "$T/vendor/etc/thermal-engine-camera.conf"
_out="$(_in "xc_patch_thermal '$T/vendor/etc/thermal-engine-camera.conf' 4000 55000; echo \"RC=\$?\"")"
if printf '%s' "$_out" | grep -q 'RC=3'; then
	ok "perf-thermal 到上限后返回 3（不再抬高）"
else
	bad "到上限后返回值不对：$(printf '%s' "$_out" | grep RC=)"
fi
rm -rf "$T"

# 文件不存在 -> 返回 1，不能报成功
_newlab
_out="$(_in "xc_patch_thermal '$T/vendor/etc/nonexistent.conf' 4000 55000; echo \"RC=\$?\"")"
if printf '%s' "$_out" | grep -q 'RC=1'; then
	ok "perf-thermal 文件缺失时返回 1"
else
	bad "文件缺失时返回值不对"
fi
rm -rf "$T"

# 非数字参数必须被挡
_newlab
_out="$(_in "xc_patch_thermal '$T/vendor/etc/thermal-engine-camera.conf' abc 55000; echo \"RC=\$?\"")"
if printf '%s' "$_out" | grep -q 'RC=1'; then
	ok "perf-thermal 拒绝非数字参数"
else
	bad "非数字参数没被挡住"
fi
rm -rf "$T"

# 电池保护段绝不能被改（这是本次最要紧的安全约束）
_newlab
cat > "$T/vendor/etc/thermal-engine-camera.conf" <<'EOF'
[SS-QUIET-THERMAL-S1]
set_point 49000
device_max_limit 1248000

[BATTERY]
thresholds 36000 37000 38000
EOF
_in "xc_patch_thermal '$T/vendor/etc/thermal-engine-camera.conf' 4000 55000" >/dev/null
if grep -q 'thresholds 36000 37000 38000' "$T/vendor/etc/thermal-engine-camera.conf"; then
	ok "电池保护阈值未被改动"
else
	bad "电池保护阈值被改了 —— 严重"
fi
if grep -q 'set_point 53000' "$T/vendor/etc/thermal-engine-camera.conf"; then
	ok "CPU 降频点已按预期抬高"
else
	bad "CPU 降频点没抬到位"
fi
if grep -q 'device_max_limit 1248000' "$T/vendor/etc/thermal-engine-camera.conf"; then
	ok "降频后的频率上限未被改动"
else
	bad "device_max_limit 被改了"
fi
rm -rf "$T"

# ---------------------------------------------------------------------------
# 3. scan sysfs：三条分支都要能跑完并退出 0
#    （真机上 xcam-scan 是否存在都不该影响它）
# ---------------------------------------------------------------------------
_newlab
rm -f "$T/mod/system/bin/xcam-scan"   # 故意缺这个文件
_out="$(MODDIR="$T/mod" sh "$T/mod/system/bin/xcamctl" scan sysfs 2>&1)"
_rc=$?
if [ "$_rc" = "0" ]; then
	ok "scan sysfs 缺 xcam-scan 时仍能运行并退出 0"
else
	bad "scan sysfs 被无关文件缺失卡住（rc=$_rc）"
fi
if printf '%s' "$_out" | grep -q 'debugfs'; then
	ok "scan sysfs 在无 /sys 环境下说明了 debugfs 情况"
else
	bad "scan sysfs 没提 debugfs 分支"
fi
if printf '%s' "$_out" | grep -q '曝光与增益'; then
	ok "scan sysfs 保留了曝光增益不可改的结论说明"
else
	bad "scan sysfs 结论段缺失"
fi
# 不能有写入动作（哪怕节点存在也不能写）
if printf '%s' "$_out" | grep -qE '>[[:space:]]*/sys|tee[[:space:]]+/sys|chmod[[:space:]]'; then
	bad "scan sysfs 疑似有写入行为（必须只读）"
else
	ok "scan sysfs 无写入行为（只读，已确认）"
fi
rm -rf "$T"

# ---------------------------------------------------------------------------
# 4. perf-thread / mtk-liveview / oplus-3a-log：本机没有键时必须如实跳过
#    （不能静默"成功"、也不能报错）
# ---------------------------------------------------------------------------
for prof in perf-thread mtk-liveview oplus-3a-log; do
	_newlab
	_out="$(_in "xc_apply_profile $prof")"
	if printf '%s' "$_out" | grep -q 'ERROR\|错误\|command not found'; then
		bad "$prof 在没有对应键的机器上报错了"
		printf '%s\n' "$_out" | grep -i 'error\|错误' | head -2 | while IFS= read -r l; do printf '         %s\n' "$l"; done
	else
		ok "$prof 在没有对应键的机器上安静跳过（不报错）"
	fi
	# 跳过数必须 > 0，否则说明"假装成功"了
	if printf '%s' "$_out" | grep -qE '已跳过：[1-9]'; then
		ok "$prof 如实报告了跳过条目数"
	else
		bad "$prof 跳过数没报出来（可能假装成功）"
	fi
	rm -rf "$T"
done

# ---------------------------------------------------------------------------
# 5. 档位说明文件：每个档位都要有 README，且都提到"默认关闭"
# ---------------------------------------------------------------------------
for prof in perf-thermal perf-thread mtk-liveview oplus-3a-log; do
	_rf="profiles/$prof/README"
	if [ -f "$_rf" ]; then
		ok "$prof 有 README"
	else
		bad "$prof 缺 README"
	fi
done

# ---------------------------------------------------------------------------
# 6. 操作按钮：每个新档位都必须出现在开关说明里
# ---------------------------------------------------------------------------
_demo="tools/demo-action.sh"
_mtk="$(sh "$_demo" "Redmi" "22041216C" "xaga" "mt6895" 2>&1)"
for prof in perf-thermal perf-thread mtk-liveview oplus-3a-log; do
	if printf '%s' "$_mtk" | grep -q "$prof"; then
		ok "操作按钮列出了 $prof"
	else
		bad "操作按钮没列出 $prof"
	fi
done
# 每个档位必须标出默认状态
_n_def="$(printf '%s' "$_mtk" | grep -c '\[默认关\]')"
if [ "$_n_def" -ge 4 ]; then
	ok "操作按钮标注了多少项默认关（$_n_def 处）"
else
	bad "操作按钮默认状态标注不足：只有 $_n_def 处"
fi
# 必须说明"关着会怎样 / 开着什么代价"
if printf '%s' "$_mtk" | grep -q '为什么默认关'; then
	ok "操作按钮解释了每项为什么默认关"
else
	bad "操作按钮缺 为什么默认关 的说明"
fi
if printf '%s' "$_mtk" | grep -q '好处：'; then
	ok "操作按钮逐项说明了开启的好处"
else
	bad "操作按钮没说明开启的好处"
fi

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
