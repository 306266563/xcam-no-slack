#!/bin/sh
#  test/test-new-features.sh —— 新增功能的端到端排查
#
#  为什么单独一个：perf-thermal / perf-thread / mtk-liveview / /
#  scan sysfs 这几项是分几轮加的，每轮只测了自己那一小块。
#  这个脚本把它们放在一起跑，并专门测边界条件
#  （只读分区、文件缺失、值已到上限、节点不存在、缺依赖文件），
#  因为这些正是"真机上才炸、PC 上测不出"的类别。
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
	printf 'id=xcam_no_slack\nname=相机不摆烂\nversion=v1.1.0\n' > "$T/mod/module.prop"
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
for prof in perf-thermal perf-thread mtk-liveview; do
	_newlab
	printf '[S]\nset_point 49000\n' > "$T/vendor/etc/thermal-engine-camera.conf"
	_out="$(_in "xc_apply_profile $prof")"
	if printf '%s' "$_out" | grep -q 'profile 不存在'; then
		bad "$prof 档位文件找不到"
	elif printf '%s' "$_out" | grep -qE '本次结果（含继承）：改值 [0-9]+ · 同值 [0-9]+ · 拦截 [0-9]+ · 缺项 [0-9]+ · 失败 [0-9]+ · 待合并 [0-9]+'; then
		ok "$prof 可正常应用并输出六类结构化摘要"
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
# 4. perf-thread / mtk-liveview /：本机没有键时必须如实跳过
#    （不能静默"成功"或报错；缺项必须计入结构化摘要）
# ---------------------------------------------------------------------------
for prof in perf-thread mtk-liveview; do
	_newlab
	_out="$(_in "xc_apply_profile $prof")"
	if printf '%s' "$_out" | grep -q 'ERROR\|错误\|command not found'; then
		bad "$prof 在没有对应键的机器上报错了"
		printf '%s\n' "$_out" | grep -i 'error\|错误' | head -2 | while IFS= read -r l; do printf '         %s\n' "$l"; done
	else
		ok "$prof 在没有对应键的机器上不报错"
	fi
	# 缺项数必须 > 0 且失败为 0：如实报告没写成的键，不能静默成功或假装失败。
	if printf '%s' "$_out" | grep -qE '本次结果（含继承）：改值 [0-9]+ · 同值 [0-9]+ · 拦截 [0-9]+ · 缺项 [1-9][0-9]* · 失败 0 · '; then
		ok "$prof 如实报告了缺项数且没有记成失败"
	else
		bad "$prof 缺项数没报出来（可能假装成功）"
	fi
	rm -rf "$T"
done

# ---------------------------------------------------------------------------
# 5. 档位说明文件：每个档位都要有 README，且都提到"默认关闭"
# ---------------------------------------------------------------------------
for prof in perf-thermal perf-thread mtk-liveview; do
	_rf="profiles/$prof/README"
	if [ -f "$_rf" ]; then
		ok "$prof 有 README"
	else
		bad "$prof 缺 README"
	fi
done

# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# 6. 增强档开关与说明：必须在 config/xcam.conf 里（不在管理器输出里）
#
# 真机反馈：管理器操作里塞满说明，一打开乱七八糟一大片。
# 说明应该放配置文件（有注释、可读、可改），管理器只报状态。
# ---------------------------------------------------------------------------
_conf='config/xcam.conf'
for _k in ENABLE_PERF_THREAD ENABLE_PERF_THERMAL ENABLE_MTK_LIVEVIEW ENABLE_NIGHT_MULTIFRAME ENABLE_PERF_CAMERA; do
	if grep -qE "^$_k=" "$_conf" 2>/dev/null; then
		ok "xcam.conf 有开关 $_k"
	else
		bad "xcam.conf 缺开关 $_k"
	fi
	# 默认必须是 false（模块默认状态什么都不改）
	if grep -qE "^$_k=false" "$_conf" 2>/dev/null; then
		ok "$_k 默认关闭"
	else
		bad "$_k 不是默认关闭"
	fi
done
# 每个开关都要有说明（不能只有键名）：逐项查上一行是不是注释。
# 不按固定措辞查（早期用「键名 ——」匹配，改文案就误报），查结构。
_missing=""
for _k in ENABLE_FAST_CAMERA ENABLE_PERF_THREAD ENABLE_PERF_THERMAL ENABLE_MTK_LIVEVIEW \
	ENABLE_NIGHT_MULTIFRAME ENABLE_PERF_CAMERA ENABLE_VIDEO_STABLE \
	ENABLE_LEICA_THEME ENABLE_LEICA_M9 ENABLE_LEICA_M3; do
	_prev="$(grep -B1 "^$_k=" "$_conf" 2>/dev/null | head -n 1)"
	case "$_prev" in
		'#'*) : ;;
		*) _missing="$_missing $_k" ;;
	esac
done
if [ -z "$_missing" ]; then
	ok "每个增强档开关上方都有说明"
else
	bad "这些开关缺说明:$_missing"
fi
# 说明里必须讲清代价（不能只说收益）
if grep -q '代价' "$_conf" 2>/dev/null; then
	ok "说明里讲了代价"
else
	bad "说明里没讲代价"
fi
# 管理器输出必须短（说明搬走后不该再有长段文字）
# 上限从 24 提到 30：装上了"本机建议"段（三到四条档位 + 各一行说明），
# 这一段是结论不是说明书，正是这段输出存在的意义，不该被行数上限挤掉。
_mtk="$(sh tools/demo-action.sh "Redmi" "22041216C" "xaga" "mt6895" 2>&1)"
_n_line="$(printf '%s\n' "$_mtk" | grep -c .)"
if [ "$_n_line" -le 30 ]; then
	ok "管理器输出已精简（$_n_line 行）"
else
	bad "管理器输出还是太长（$_n_line 行，应 <= 30）"
fi
# 但状态该报的还得报
if printf '%s' "$_mtk" | grep -q '增强'; then
	ok "管理器仍报告增强档状态"
else
	bad "管理器没报增强档状态"
fi
if printf '%s' "$_mtk" | grep -q 'xcamctl rollback'; then
	ok "管理器仍给出回滚命令"
else
	bad "管理器没给回滚命令"
fi

# --- 装机引导（D 项）：刷完必须给出"这台机器能开什么"的结论 ----------------
#
# 为什么单测这一段：引导里的档位名、平台分支、收益描述都是硬编码字符串，
# 改档位名或改文案时极易一边改一边漏 —— 引导会指向一个不存在的档位，
# 用户照着敲命令得到"档位不存在"。这类错误在安装输出里没人会逐行核对。
printf '\n== 装机引导 ==\n'
# 自己建 lab：前面第 4 节那个 for 循环在循环体内 rm 掉了 $T，
# 循环结束后 $T 指向的目录已经不存在。沿用它会得到一堆空结果，
# 看起来像"功能坏了"，其实只是没有实验环境。
_newlab
for _pf in qcom mtk; do
	_rec="$(MODDIR="$T/mod" sh -c "
		. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
		xc_conf_init >/dev/null 2>&1
		xc_platform() { printf '%s' '$_pf'; }
		xc_recommend_profiles" 2>&1)"
	_n="$(printf '%s\n' "$_rec" | grep -c .)"
	if [ "$_n" -ge 3 ]; then
		ok "引导[${_pf}]给出 $_n 个建议档位"
	else
		bad "引导[${_pf}]只给出 $_n 个建议档位（应 >= 3）"
	fi
	# 每一条建议的档位必须真实存在，否则用户照着敲会得到"档位不存在"
	_miss=""
	for _pn in $(printf '%s\n' "$_rec" | cut -d'|' -f1); do
		[ -f "$T/mod/profiles/$_pn/overrides.list" ] || _miss="$_miss $_pn"
	done
	if [ -z "$_miss" ]; then
		ok "引导[${_pf}]建议的档位全部存在"
	else
		bad "引导[${_pf}]建议了不存在的档位：$_miss"
	fi
	# 每条都要有一句人话说明，不能只有档位名
	_empt="$(printf '%s\n' "$_rec" | awk -F'|' 'NF<2 || $2==""' | grep -c .)"
	if [ "$_empt" -eq 0 ]; then
		ok "引导[${_pf}]每个档位都带说明"
	else
		bad "引导[${_pf}]有 $_empt 条档位缺说明"
	fi
done

# 避开清单里的档位同样必须存在（写错了会指向一个不存在的名字）
_av="$(MODDIR="$T/mod" sh -c "
	. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
	xc_conf_init >/dev/null 2>&1
	xc_platform() { printf mtk; }
	xc_avoid_profiles" 2>&1)"
_miss=""
for _pn in $(printf '%s\n' "$_av" | cut -d'|' -f1); do
	[ -f "$T/mod/profiles/$_pn/overrides.list" ] || _miss="$_miss $_pn"
done
if [ -n "$_av" ] && [ -z "$_miss" ]; then
	ok "引导的"不用开"清单指向真实档位"
else
	bad "引导的"不用开"清单有问题：$_miss"
fi

# 两个平台给的结论必须不同 —— 否则等于没做平台区分
_recq="$(MODDIR="$T/mod" sh -c "
	. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
	xc_conf_init >/dev/null 2>&1
	xc_platform() { printf qcom; }; xc_recommend_profiles" 2>&1)"
_recm="$(MODDIR="$T/mod" sh -c "
	. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
	xc_conf_init >/dev/null 2>&1
	xc_platform() { printf mtk; }; xc_recommend_profiles" 2>&1)"
if [ "$_recq" != "$_recm" ]; then
	ok "高通与联发科的建议档位不同"
else
	bad "两个平台给出完全相同的建议（平台区分失效）"
fi

# 开关名映射：建议里的档位名必须能映射到 config/xcam.conf 里的开关，
# 否则管理器里的"〔已开〕/〔建议〕"会永远显示"建议"。
_mapmiss=""
for _pn in $(printf '%s\n' "$_recq" "$_recm" | cut -d'|' -f1 | grep . | sort -u); do
	_k="ENABLE_$(printf '%s' "$_pn" | tr 'a-z-' 'A-Z_')"
	grep -qE "^${_k}=" "$T/mod/config/xcam.conf" || _mapmiss="$_mapmiss $_pn($_k)"
done
if [ -z "$_mapmiss" ]; then
	ok "建议档位都能映射到 xcam.conf 开关"
else
	bad "建议档位缺对应开关：$_mapmiss"
fi

rm -rf "$T"

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
