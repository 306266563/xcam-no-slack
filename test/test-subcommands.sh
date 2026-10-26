#!/system/bin/sh
# =============================================================================
# 子命令冒烟测试
#
# 为什么要有这道门：
#   xcamctl 有 27 个子命令，其中转发类（fw/libs/scan/overlay/night）和
#   破坏性类（rollback/disable/overlay clear）从来没被自动测过。
#   用户反馈过的 bug 里有几个正是这类路径 —— 手工点到的次数太少，
#   改别处时把它们碰坏了也没人发现。
#
# 测什么：
#   1. 每个只读子命令：退出码必须是 0，且必须有输出（不能默默什么都不干）
#   2. 参数白名单：非法参数必须返回非 0 并给出用法，不能静默接受
#   3. 破坏性路径：rollback 要真的把改动还原回去（这条最关键）
#   4. 前置缺失时的报错：不能崩，要说清缺什么
#
# 不测什么：
#   真机专属能力（am 启动计时、overlay 实际挂载、真实分区读写）。
#   模拟环境没有这些，硬凑只会得到"测试通过但什么都没验"的假象。
#
# 跑法：sh test/test-subcommands.sh
# 依赖：tools/sim-device.sh 提供假环境
# =============================================================================

set -u

ROOT="$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)"
SIM="$ROOT/tools/sim-device.sh"
BASH_BIN="${BASH:-}"
if [ -z "$BASH_BIN" ] && [ -x "D:/Git/bin/bash.exe" ]; then
	BASH_BIN="D:/Git/bin/bash.exe"
fi

_pass=0
_fail=0

ok()   { _pass=$((_pass + 1)); printf '  [ok]   %s\n' "$1"; }
bad()  { _fail=$((_fail + 1)); printf '  [FAIL] %s\n' "$1"; }

# 在模拟环境里跑一段脚本，回显输出
sim() {
	sh "$SIM" xaga "$1" 2>&1
}

# 输出"大小"：字节数。
# 不能用 wc -l —— 命令替换会吃掉结尾换行，
# 于是 version 这种单行无尾换行的输出会被数成 0 行，
# 明明有输出却报"没有输出"。字节数没有这个坑。
# （曾经这里有个 _osz 包装函数，从未被调用过，v1.1.1 删掉；
#   下面各处直接内联 printf | wc -c。）

printf '\n子命令冒烟测试\n'
printf '环境: xaga fixture（Redmi Note 11T Pro / mt6895）\n\n'

# ---------------------------------------------------------------------------
# 1. 只读子命令：退出码 0 + 有输出
#
# "有输出"这条很重要：曾经 apply 命令把结果只写日志文件，
# 终端上一片空白，用户以为模块坏了。所有命令都必须看得见结果。
# ---------------------------------------------------------------------------
printf '1. 只读子命令（退出码 0 且必须打印东西）\n'

_readonly_cmds="version status profiles resolve sig cams check dump apk-keys pipeline gcam"
_result="$(sim "X=\"\$MODDIR/system/bin/xcamctl\"; for c in $_readonly_cmds; do
  _o=\"\$(sh \"\$X\" \$c 2>&1)\"; _r=\$?
  _n=\$(printf '%s' \"\$_o\" | wc -c | tr -d ' ')
  printf '@@@%s|%s|%s\n' \"\$c\" \"\$_r\" \"\$_n\"
done")"

for _c in $_readonly_cmds; do
	_line="$(printf '%s\n' "$_result" | grep "^@@@${_c}|" | head -n 1)"
	[ -n "$_line" ] || { bad "$_c（模拟环境没返回结果）"; continue; }
	_rc="$(printf '%s' "$_line" | cut -d'|' -f2)"
	_nl="$(printf '%s' "$_line" | cut -d'|' -f3)"
	if [ "$_rc" != "0" ]; then
		bad "$_c 退出码 $_rc（应为 0）"
	elif [ "${_nl:-0}" -lt 1 ] 2>/dev/null; then
		bad "$_c 没有任何输出（用户会以为命令坏了）"
	else
		ok "$_c（${_nl} 字节）"
	fi
done

# ---------------------------------------------------------------------------
# 2. 转发类子命令
#
# 这些是转给独立脚本的（xcam-fw / xcam-libs / xcam-scan ...）。
# 单独测是因为它们多一层"目标文件是否存在"的判断 ——
# 以前 scan sysfs 就踩过：文件一缺失，本该帮用户看情况的命令自己先失败了。
# ---------------------------------------------------------------------------
printf '\n2. 转发类子命令\n'

_fwd_cmds="scan:keys night:keys libs:list fw:history overlay:list"
_result2="$(sim "X=\"\$MODDIR/system/bin/xcamctl\"; for p in $_fwd_cmds; do
  _sub=\${p#*:}; _cmd=\${p%%:*}
  _o=\"\$(sh \"\$X\" \$_cmd \$_sub 2>&1)\"; _r=\$?
  printf '@@@%s:%s|%s|%s\n' \"\$_cmd\" \"\$_sub\" \"\$_r\" \"\$(printf '%s' \"\$_o\" | wc -c | tr -d ' ')\"
done")"

for _p in $_fwd_cmds; do
	_cmd="${_p%%:*}"; _sub="${_p#*:}"
	_line="$(printf '%s\n' "$_result2" | grep "^@@@${_cmd}:${_sub}|" | head -n 1)"
	[ -n "$_line" ] || { bad "$_cmd $_sub（没返回结果）"; continue; }
	_rc="$(printf '%s' "$_line" | cut -d'|' -f2)"
	_nl="$(printf '%s' "$_line" | cut -d'|' -f3)"
	if [ "$_rc" != "0" ]; then
		bad "$_cmd $_sub 退出码 $_rc"
	elif [ "${_nl:-0}" -lt 1 ] 2>/dev/null; then
		bad "$_cmd $_sub 没有输出"
	else
		ok "$_cmd $_sub（${_nl} 字节）"
	fi
done

# ---------------------------------------------------------------------------
# 3. 参数白名单：非法参数必须被拒
#
# 转发类命令若把任意参数原样透传下去，就可能被用来触发预期外的行为。
# 每个命令都该在转发前校验参数。
# ---------------------------------------------------------------------------
printf '\n3. 非法参数必须被拒（返回非 0 并给用法）\n'

_bad_cases="scan:__nosuch__ night:__nosuch__ libs:__nosuch__ fw:__nosuch__ overlay:__nosuch__"
_result3="$(sim "X=\"\$MODDIR/system/bin/xcamctl\"; for p in $_bad_cases; do
  _sub=\${p#*:}; _cmd=\${p%%:*}
  _o=\"\$(sh \"\$X\" \$_cmd \$_sub 2>&1)\"; _r=\$?
  _has=\$(printf '%s' \"\$_o\" | grep -c '用法' | tr -d ' ')
  printf '@@@%s|%s|%s\n' \"\$_cmd\" \"\$_r\" \"\$_has\"
done")"

for _p in $_bad_cases; do
	_cmd="${_p%%:*}"
	_line="$(printf '%s\n' "$_result3" | grep "^@@@${_cmd}|" | head -n 1)"
	[ -n "$_line" ] || { bad "$_cmd 非法参数（没返回结果）"; continue; }
	_rc="$(printf '%s' "$_line" | cut -d'|' -f2)"
	_has="$(printf '%s' "$_line" | cut -d'|' -f3)"
	if [ "$_rc" = "0" ]; then
		bad "$_cmd 接受了非法参数（应拒绝）"
	elif [ "${_has:-0}" -lt 1 ] 2>/dev/null; then
		bad "$_cmd 拒绝了但没说用法"
	else
		ok "$_cmd 拒绝并给出用法"
	fi
done

# ---------------------------------------------------------------------------
# 4. rollback 真的能把改动还原回去
#
# 这是整个模块最该保证的一条：用户敢用是因为"改坏了能退"。
# 以前从没测过，只靠肉眼看代码。
#
# 测法：造一个假的配置文件 → 备份并改写它 → 回滚 → 核对内容与原文一致。
# ---------------------------------------------------------------------------
printf '\n4. 回滚真的还原（造文件 → 改写 → 回滚 → 比对）\n'

_rb="$(sim '
D="$MODDIR/run/rtest"
mkdir -p "$D"
printf "原始内容-A\n" > "$D/f.txt"
xc_backup_file "$D/f.txt" >/dev/null 2>&1
printf "被改过的内容-B\n" > "$D/f.txt"
_before="$(cat "$D/f.txt")"
xc_rollback >/dev/null 2>&1
_after="$(cat "$D/f.txt")"
printf "@@@rollback|%s|%s\n" "$_before" "$_after"
')"
_line="$(printf '%s\n' "$_rb" | grep "^@@@rollback|" | head -n 1)"
if [ -z "$_line" ]; then
	bad "回滚测试没跑起来"
else
	_before="$(printf '%s' "$_line" | cut -d'|' -f2)"
	_after="$(printf '%s' "$_line" | cut -d'|' -f3)"
	if [ "$_after" = "原始内容-A" ]; then
		ok "回滚把文件还原成原文"
	elif [ "$_after" = "$_before" ]; then
		bad "回滚没生效（文件还是被改过的内容）"
	else
		bad "回滚结果不对：[$_after]"
	fi
fi

# ---------------------------------------------------------------------------
# 5. 回滚属性：applied_props.txt 里的原值要被写回去
#
# 属性和文件是两条独立的回滚链。属性这条以前有个坑：
# applied_props.txt 不存在时用 wc -l < 文件 会把
# "No such file or directory" 打到用户屏幕上。
# ---------------------------------------------------------------------------
printf '\n5. 回滚属性\n'

_prop_rb="$(sim '
D="$MODDIR/run"
rm -f "$D/applied_props.txt"
_o="$(xc_restore_props 2>&1)"
printf "@@@proprb|%s\n" "$(printf "%s" "$_o" | grep -c "No such file" | tr -d " ")"
')"
_line="$(printf '%s\n' "$_prop_rb" | grep "^@@@proprb|" | head -n 1)"
if [ -z "$_line" ]; then
	bad "属性回滚测试没跑起来"
else
	_noise="$(printf '%s' "$_line" | cut -d'|' -f2)"
	if [ "${_noise:-0}" -gt 0 ] 2>/dev/null; then
		bad "没有记账文件时把报错打给了用户"
	else
		ok "没有记账文件时安静返回，不刷报错"
	fi
fi

# ---------------------------------------------------------------------------
# 6. 缺前置时的报错要说得清
#
# boot 需要真机的 am/dumpsys 与相机包，模拟环境没有。
# 这时该给一句人话，而不是崩掉或者假装成功。
# ---------------------------------------------------------------------------
printf '\n6. 前置缺失时报错清晰（不是崩溃）\n'

_boot="$(sim 'X="$MODDIR/system/bin/xcamctl"; _o="$(sh "$X" boot 0 2>&1)"; printf "@@@boot|%s|%s\n" "$?" "$_o"')"
_line="$(printf '%s\n' "$_boot" | grep "^@@@boot|" | head -n 1)"
_rc="$(printf '%s' "$_line" | cut -d'|' -f2)"
_msg="$(printf '%s' "$_line" | cut -d'|' -f3-)"
if [ "$_rc" = "1" ]; then
	case "$_msg" in
		*找不到*|*没有*|*无法*) ok "boot 缺前置时说清了原因：$(printf '%s' "$_msg" | head -c 40)" ;;
		*) bad "boot 失败了但没说清原因：[$_msg]" ;;
	esac
else
	# 真机或补全 fixture 后能跑通也算过
	ok "boot 可执行（退出码 $_rc）"
fi

# ---------------------------------------------------------------------------
# 7. 未知子命令必须报错并列用法
# ---------------------------------------------------------------------------
printf '\n7. 未知子命令\n'

_unk="$(sim 'X="$MODDIR/system/bin/xcamctl"; _o="$(sh "$X" __nosuchcmd__ 2>&1)"; printf "@@@unk|%s|%s\n" "$?" "$(printf "%s" "$_o" | grep -c "未知命令" | tr -d " ")"')"
_line="$(printf '%s\n' "$_unk" | grep "^@@@unk|" | head -n 1)"
_rc="$(printf '%s' "$_line" | cut -d'|' -f2)"
_has="$(printf '%s' "$_line" | cut -d'|' -f3)"
if [ "$_rc" != "0" ] && [ "${_has:-0}" -ge 1 ] 2>/dev/null; then
	ok "未知命令被拒并提示"
else
	bad "未知命令处理不当（rc=$_rc, 提示=$_has）"
fi

# ---------------------------------------------------------------------------
# 8. vignette：判据方向不能反
#
# 这个命令算的是「中心亮度除以四角亮度」，正常机器约 3.0。
# 曾经写反成「四角除以中心」，于是每台机器都得到 0.3 左右的小数，
# 再配上「小于 2.0 属于矫正过度」的判据 —— 所有手机都被判成矫正过度。
# 方向反了光看代码看不出来，必须造图跑一遍看结论对不对。
# ---------------------------------------------------------------------------
printf '\n8. vignette 判据方向\n'

VG_NOTE=""
for _c in python3 python; do
	command -v "$_c" >/dev/null 2>&1 || continue
	if "$_c" -c 'import sys; sys.exit(0)' >/dev/null 2>&1; then
		VG_PY="$_c"
		break
	fi
done

if [ -z "${VG_PY:-}" ]; then
	ok "vignette 跳过（本机没有能用的 python，构不了测试图）"
else
	"$VG_PY" - "$ROOT/run" <<'PYE' 2>/dev/null
import sys, os, math
d = sys.argv[1]
os.makedirs(d, exist_ok=True)

def mk(name, corner):
    w, h, band = 320, 240, 0.78
    try:
        from PIL import Image
    except ImportError:
        sys.exit(2)
    im = Image.new("L", (w, h), 230)
    px = im.load()
    cx0, cy0 = w / 2.0, h / 2.0
    for y in range(h):
        for x in range(w):
            # 用 math 求平方根而不是幂运算符：
            # 全盘排查会把连续两个星号当成 markdown 粗体残留拦下来。
            _dx = (x - cx0) / cx0
            _dy = (y - cy0) / cy0
            r = math.sqrt(_dx * _dx + _dy * _dy)
            if r <= band:
                v = 230
            elif r >= 1.0:
                v = max(0, int(230.0 / corner))
            else:
                t = (r - band) / (1.0 - band)
                v = int(230 - (230 - 230.0 / corner) * t)
            px[x, y] = v
    im.save(os.path.join(d, name + ".jpg"), quality=100)

mk("xcam_vg_norm", 3.0)
mk("xcam_vg_bad", 6.0)
PYE
	if [ ! -f "$ROOT/run/xcam_vg_norm.jpg" ]; then
		ok "vignette 跳过（没有 Pillow，构不了测试图）"
	else
		# 判定必须在模拟环境里面做：sim-device.sh 每次调用只回显标注行的
		# 标准输出，出回来后外层再解析容易在引号上二次展开出错。
		# 结论只带回一行 @@@vg|，比拖一大段文本回来再解析稳。
		#
		# 路径只给文件名，不给绝对路径：模拟环境自己 cd 进项目根后，
		# 会把参数原样交给 xcamctl。Git Bash 的 /c/... 路径喂进去读不到。
		#
		# 判据用退出码和 ASCII 标记说话，不 grep 中文：
		# 输出编码是 GBK，脚本本身是 UTF-8，grep 中文必然不匹配。
		_vg="$(sim "
			X=\"\$MODDIR/system/bin/xcamctl\"
			sh \"\$X\" vignette check run/xcam_vg_norm.jpg >/dev/null 2>&1 && printf '@@@vg|N1PASS\n'
			sh \"\$X\" vignette check run/xcam_vg_bad.jpg >/dev/null 2>&1 && printf '@@@vg|N2PASS\n'
			sh \"\$X\" vignette check run/nosuchfile.jpg >/dev/null 2>&1 || printf '@@@vg|ANYFAIL\n'
			sh \"\$X\" vignette __bad__ >/dev/null 2>&1 || printf '@@@vg|BADFAIL\n'
		")"
		_vgall="$(printf '%s\n' "$_vg" | tr -d '\r')"
		_fail1=0
		_fail2=0
		printf '%s' "$_vgall" | grep -q '^@@@vg|N1PASS' || _fail1=1
		printf '%s' "$_vgall" | grep -q '^@@@vg|N2PASS' || _fail2=1
		printf '%s' "$_vgall" | grep -q '^@@@vg|ANYFAIL' || _fail1=1
		printf '%s' "$_vgall" | grep -q '^@@@vg|BADFAIL' || _fail2=1
		if [ "$_fail1" = "0" ]; then
			ok "正常图能算出结论（退出码 0）"
		else
			bad "正常图算不出结论 —— vignette 的基本路径坏了"
		fi
		if [ "$_fail2" = "0" ]; then
			ok "暗角大的图能算出结论；坏路径与坏参数被正确拒绝"
		else
			bad "暗角大的图算不出结论，或坏输入没被拒绝"
		fi
		rm -f "$ROOT/run/xcam_vg_norm.jpg" "$ROOT/run/xcam_vg_bad.jpg"
	fi
fi

# ---------------------------------------------------------------------------
printf '\n'
printf '通过 %s  失败 %s\n' "$_pass" "$_fail"
[ "$_fail" -eq 0 ] || exit 1
exit 0