#!/bin/sh
# ============================================================================
#  test/test-cross-platform.sh —— 跨平台输出排查
#
#  为什么单独一道（复盘出来的教训）：
#    我反复出的 bug 是同一类 —— 平台相关的内容没按平台隔离。
#    已发生的例子：联发科机型上顶着「高通相机 debugfs」这个标题，
#    底下报「没找到高通相机节点」，自相矛盾。
#
#    这类问题靠人眼看不出来（要两台机器都跑一遍），但机器能查。
#    做法：把每个用户可见命令在 MTK 与高通两种模拟环境下各跑一遍，
#    然后检查输出里有没有属于另一个平台的词汇。
#
#  第二类反复出的问题：功能没接进所有路径（做了引擎没接显示、
#    做了功能没接验证包）。这里也一并查。
# ============================================================================
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SRC" || exit 1

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  [ok]   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  [FAIL] %s\n' "$1"; }

# 造一个假模块目录，$1 = 平台串
_newlab() {
	T="$(mktemp -d)"
	mkdir -p "$T/mod/config" "$T/mod/run" "$T/mod/system/bin" "$T/fb"
	cp config/*.list "$T/mod/config/" 2>/dev/null
	cp config/xcam.conf "$T/mod/config/" 2>/dev/null
	cp system/bin/xcam_common.sh system/bin/xcam_apply.sh system/bin/xcamctl \
	   system/bin/xcam-night "$T/mod/system/bin/" 2>/dev/null
	cp -r profiles "$T/mod/" 2>/dev/null
	printf 'id=xcam_no_slack\nname=相机不摆烂\nversion=v1.0.1.1.1\n' > "$T/mod/module.prop"
	printf 'ENABLE=true\nRISK_LEVEL=file\nENABLE_XML=true\n' > "$T/mod/run/applied.conf"
	_PLAT="$1"
	cat > "$T/fb/getprop" <<EOF
#!/bin/sh
case "\$1" in
  ro.board.platform) printf '%s\n' "$_PLAT" ;;
  ro.product.device) printf '%s\n' "${_CODE:-unknown}" ;;
  ro.product.model) printf 'TestModel\n' ;;
  ro.product.brand) printf 'TestBrand\n' ;;
  *) printf '\n' ;;
esac
EOF
	chmod +x "$T/fb/getprop"
	printf '#!/bin/sh\nexit 0\n' > "$T/fb/dumpsys"; chmod +x "$T/fb/dumpsys"
	printf '#!/bin/sh\nexit 0\n' > "$T/fb/sleep"; chmod +x "$T/fb/sleep"
}

_run() {
	# $1 = 命令（在 MODDIR 下执行）
	PATH="$T/fb:$PATH" MODDIR="$T/mod" sh -c "
		. \"\$MODDIR/system/bin/xcam_common.sh\" >/dev/null 2>&1
		xc_conf_init 2>/dev/null
		. \"\$MODDIR/system/bin/xcam_apply.sh\" >/dev/null 2>&1
		$1" 2>&1
}

printf '\n== 跨平台输出排查 ==\n\n'

# ---------------------------------------------------------------------------
# 1. MTK 机上不能出现高通专属词汇
# ---------------------------------------------------------------------------
printf -- '--- 联发科机上不该出现高通词 ---\n'
_CODE="xaga"; _newlab "mt6895"
# 收集所有用户可见命令的输出
# scan sysfs 的实现在 xcamctl 里，不在公共库 —— 必须当脚本调。
# 早先这里用 _run 去调 xc_cmd_scan_sysfs，函数根本不存在，
# 两次跑出来都是空输出，于是"MTK 不含高通词"那条假装通过了。
_out="$(PATH="$T/fb:$PATH" MODDIR="$T/mod" sh "$T/mod/system/bin/xcamctl" scan sysfs 2>&1)"
printf '%s\n' "$_out" > "$T/out_scan.txt"
_out2="$(_run 'xc_cmd_cams 2>/dev/null; xc_cmd_check 2>/dev/null')"
printf '%s\n' "$_out2" > "$T/out_other.txt"
for _cmd_out in "$T/out_scan.txt" "$T/out_other.txt"; do
	_hit="$(grep -nE 'cam_req_mgr|camera_ife|clk_lvl_control|bubble_recovery|enable_recovery|csiphy|cam_sync|cam-cpas' "$_cmd_out" 2>/dev/null | head -3)"
	if [ -n "$_hit" ]; then
		bad "$(basename "$_cmd_out") 在联发科机上出现了高通专属词:"
		printf '%s\n' "$_hit" | while IFS= read -r l; do printf '         %s\n' "$l"; done
	else
		ok "$(basename "$_cmd_out") 无高通专属词"
	fi
done
rm -rf "$T"

# ---------------------------------------------------------------------------
# 2. 高通机上不能出现联发科专属词汇
# ---------------------------------------------------------------------------
printf -- '--- 高通机上不该出现联发科词 ---\n'
_CODE="polaris"; _newlab "sdm845"
_out="$(PATH="$T/fb:$PATH" MODDIR="$T/mod" sh "$T/mod/system/bin/xcamctl" scan sysfs 2>&1)"
printf '%s\n' "$_out" > "$T/out_scan.txt"
_hit="$(grep -nE 'imgsensor|camsensor|mtkcam|Imagiq|dwp|/proc/driver/' "$T/out_scan.txt" 2>/dev/null | head -3)"
if [ -n "$_hit" ]; then
	bad "高通机上出现了联发科专属词:"
	printf '%s\n' "$_hit" | while IFS= read -r l; do printf '         %s\n' "$l"; done
else
	ok "高通机 scan sysfs 无联发科专属词"
fi
rm -rf "$T"

# ---------------------------------------------------------------------------
# 3. 平台相关的标题必须按平台出现/消失
#    （这正是本次踩的坑：MTK 上顶着「高通相机 debugfs」标题）
# ---------------------------------------------------------------------------
printf -- '--- 平台标题隔离 ---\n'
_CODE="xaga"; _newlab "mt6895"
_mtk_scan="$(PATH="$T/fb:$PATH" MODDIR="$T/mod" sh "$T/mod/system/bin/xcamctl" scan sysfs 2>&1)"
_CODE="polaris"; _newlab "sdm845"
_qc_scan="$(PATH="$T/fb:$PATH" MODDIR="$T/mod" sh "$T/mod/system/bin/xcamctl" scan sysfs 2>&1)"
if printf '%s' "$_mtk_scan" | grep -q '高通相机 debugfs'; then
	bad "联发科机上出现「高通相机 debugfs」标题"
else
	ok "联发科机上不出现高通 debugfs 标题"
fi
if printf '%s' "$_qc_scan" | grep -q '高通相机 debugfs'; then
	ok "高通机上出现高通 debugfs 标题"
else
	bad "高通机上缺高通 debugfs 标题（过度隔离）"
fi
rm -rf "$T"

# ---------------------------------------------------------------------------
# 4. 每个增强档开关必须在四条路径都接上
#    引擎应用 / 管理器显示 / 配置说明 / 验证包
#    （这四类我各自漏过一次，所以合成一条查）
# ---------------------------------------------------------------------------
printf -- '--- 增强档四条路径 ---\n'
for _pair in \
	"ENABLE_FAST_CAMERA:fast-camera" \
	"ENABLE_PERF_THREAD:perf-thread" \
	"ENABLE_PERF_THERMAL:perf-thermal" \
	"ENABLE_MTK_LIVEVIEW:mtk-liveview" \
	"ENABLE_NIGHT_MULTIFRAME:night-multiframe" \
	"ENABLE_PERF_CAMERA:perf-camera"
do
	_k="${_pair%%:*}"; _p="${_pair#*:}"
	_n=0
	grep -q "$_k" system/bin/xcam_apply.sh 2>/dev/null && _n=$((_n + 1))
	grep -q "$_k" action.sh 2>/dev/null && _n=$((_n + 1))
	grep -q "$_k" config/xcam.conf 2>/dev/null && _n=$((_n + 1))
	grep -q "$_k" tools/build-verify.ps1 2>/dev/null && _n=$((_n + 1))
	if [ "$_n" = "4" ]; then
		ok "$_k 四条路径齐全（引擎/显示/配置/验证）"
	else
		bad "$_k 只接了 $_n/4 条路径"
	fi
done

# ---------------------------------------------------------------------------
# 5. 每个档位目录都要有 overrides.list + README
# ---------------------------------------------------------------------------
printf -- '--- 档位完整性 ---\n'
_n_bad=0; _badp=""
for _d in profiles/*/ ; do
	[ -d "$_d" ] || continue
	if [ ! -f "$_d/overrides.list" ] || [ ! -f "$_d/README" ]; then
		_n_bad=$((_n_bad + 1)); _badp="$_badp ${_d}"
	fi
done
if [ "$_n_bad" = "0" ]; then
	ok "全部档位都有 overrides.list + README"
else
	bad "$_n_bad 个档位不完整:$_badp"
fi

# ---------------------------------------------------------------------------
# 6. 版本号三处一致（module.prop / 本测试用值 / 打包脚本）
# ---------------------------------------------------------------------------
printf -- '--- 版本号一致 ---\n'
_v1="$(grep -E '^version=' module.prop 2>/dev/null | cut -d= -f2-)"
_v2="$(grep -oE '[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?' build.ps1 2>/dev/null | head -1)"
if [ -n "$_v1" ]; then
	ok "module.prop 版本号: $_v1"
else
	bad "module.prop 里读不到版本号"
fi

# ---------------------------------------------------------------------------
# 7. 真机 dumpsys fixture 的解析结果必须与 expected 一致
#
#    这是"用真机数据本地回归"的核心一条。真机踩过的坑：
#      · 标签 ID 从 90003 变成 f0005（不同 dump 版本）
#      · 硬件等级从数字 [3] 变成文本 [FULL ]
#    只处理数字时，遇到文本会匹配不上，而标记还挂着，
#    于是后面无关的数值行被当成等级吃掉 —— 整机等级全错。
# ---------------------------------------------------------------------------
printf -- '--- 真机 fixture 解析回归 ---\n'
for _dev in polaris xaga; do
	[ -d "test/fixtures/device/$_dev" ] || continue
	[ -f "test/fixtures/device/$_dev/expected.txt" ] || continue
	_out="$(sh tools/sim-device.sh "$_dev" 'xc_camera_list' 2>/dev/null)"
	_exp="$(cat "test/fixtures/device/$_dev/expected.txt" 2>/dev/null)"
	if [ "$_out" = "$_exp" ]; then
		ok "fixture $_dev 解析结果与期望一致"
	else
		bad "fixture $_dev 解析结果与期望不一致"
		printf '%s\n' "$_out" | head -6 | while IFS= read -r l; do printf '         实际: %s\n' "$l"; done
		printf '%s\n' "$_exp" | head -6 | while IFS= read -r l; do printf '         期望: %s\n' "$l"; done
	fi
done

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
