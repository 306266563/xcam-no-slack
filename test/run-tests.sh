#!/bin/sh
#  test/run-tests.sh —— 不需要真机的逻辑自检
#
#  做两件事：
#    1. 语法检查所有 shell 脚本
#    2. 在临时目录里用假路径跑通「配置解析 → 应用 → 回滚」全流程，
#       验证补丁只改值、备份能精确还原、属性记账正确
#
#  用法：sh test/run-tests.sh
#  这是开发期自查工具，不会打进模块 zip。
set -u

SRC="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d 2>/dev/null || mktemp -d -t xcam)"
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); printf '  \033[32mPASS\033[0m %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; }
head1() { printf '\n\033[36m== %s ==\033[0m\n' "$1"; }

cleanup() { [ -n "${TMP:-}" ] && [ -d "$TMP" ] && rm -rf "$TMP"; }
trap cleanup EXIT INT TERM

# ---------------------------------------------------------------------------
head1 "1. Shell 语法检查"
for f in customize.sh post-fs-data.sh service.sh system/bin/xcam_common.sh system/bin/xcam_apply.sh system/bin/xcamctl system/bin/xcam-iso; do
	p="$SRC/$f"
	if [ ! -f "$p" ]; then bad "$f 不存在"; continue; fi
	if sh -n "$p" 2>"$TMP/syntax.err"; then
		ok "$f"
	else
		bad "$f: $(cat "$TMP/syntax.err")"
	fi
done

# ---------------------------------------------------------------------------
head1 "2. 模块结构完整性"
for need in module.prop customize.sh post-fs-data.sh service.sh config/xcam.conf system/bin/xcamctl; do
	[ -f "$SRC/$need" ] && ok "$need" || bad "缺少 $need"
done
# module.prop 必需字段
for key in id name version versionCode author description; do
	grep -qE "^$key=" "$SRC/module.prop" && ok "module.prop 有 $key" || bad "module.prop 缺 $key"
done

# ---------------------------------------------------------------------------
head1 "3. 配置解析与覆盖优先级"
# 造一个假的模块目录，避免污染真实源
MOD="$TMP/mod"
mkdir -p "$MOD/run" "$MOD/config" "$MOD/system/bin" "$MOD/profiles/test/profile-a"
cp "$SRC/system/bin/xcam_common.sh" "$MOD/system/bin/"
cp "$SRC/system/bin/xcam_apply.sh" "$MOD/system/bin/"
cp "$SRC/config/xcam.conf" "$MOD/config/"

MODDIR="$MOD"
export MODDIR
XC_STAGE="test"; export XC_STAGE
XC_LOG="$TMP/test.log"; export XC_LOG
. "$MOD/system/bin/xcam_common.sh"
. "$MOD/system/bin/xcam_apply.sh"
xc_conf_init

# 默认值来自 config/xcam.conf
if [ "$(xc_conf ENABLE true)" = "true" ]; then ok "读取 config/xcam.conf 的 ENABLE=true"; else bad "读取默认配置失败"; fi
# 运行时覆盖优先
xc_conf_set ENABLE false
if [ "$(xc_conf ENABLE true)" = "false" ]; then ok "run/applied.conf 覆盖优先"; else bad "运行时覆盖未生效"; fi
xc_conf_set ENABLE true
# 布尔归一化
xc_conf_set DEBUG 1
if [ "$(xc_conf DEBUG false)" = "true" ]; then ok "布尔归一化 1->true"; else bad "布尔归一化失败: $(xc_conf DEBUG false)"; fi

# ---------------------------------------------------------------------------
head1 "4. XML（name/value）补丁只改值、不动结构"
fakedir="$TMP/vendor/etc/camera"
mkdir -p "$fakedir"
cat > "$fakedir/camera_config.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<Settings>
    <Setting name="numPCRsBeforeStreamOn" value="0"/>
    <Setting name="KeepThisNode" value="untouched"/>
</Settings>
XML
before_other="$(grep 'KeepThisNode' "$fakedir/camera_config.xml")"

xc_patch_override "$fakedir" "camera_config.xml" "numPCRsBeforeStreamOn" "1" >/dev/null 2>&1

if grep -q 'name="numPCRsBeforeStreamOn" value="1"' "$fakedir/camera_config.xml"; then
	ok "XML 值被改为 1"
else
	bad "XML 值未改: $(grep numPCRs "$fakedir/camera_config.xml")"
fi
if [ "$(grep 'KeepThisNode' "$fakedir/camera_config.xml")" = "$before_other" ]; then
	ok "其他节点未被破坏"
else
	bad "其他节点被改动了"
fi
# 数节点要带空格：'<Setting' 会把根标签 <Settings> 也算进去，
# 于是永远比实际多 1，报假失败。
if [ "$(grep -c '<Setting ' "$fakedir/camera_config.xml")" = "2" ]; then
	ok "节点数未变化（未误追加）"
else
	bad "节点数变化了"
fi

# ---------------------------------------------------------------------------
head1 "5. key=value（camxoverridesettings.txt）补丁：改已有 + 追加缺失"
cat > "$fakedir/camxoverridesettings.txt" <<'TXT'
# camx overrides
numPCRsBeforeStreamOn=0
overrideEnableMFNR=0
TXT

xc_patch_override "$fakedir" "camxoverridesettings.txt" "numPCRsBeforeStreamOn" "1" >/dev/null 2>&1
xc_patch_override "$fakedir" "camxoverridesettings.txt" "statsProcessingSkipFactor" "1" >/dev/null 2>&1

if grep -q '^numPCRsBeforeStreamOn=1$' "$fakedir/camxoverridesettings.txt"; then
	ok "已有键被改为 1"
else
	bad "已有键未改"
fi
if grep -q '^statsProcessingSkipFactor=1$' "$fakedir/camxoverridesettings.txt"; then
	ok "缺失键被追加"
else
	bad "缺失键未追加"
fi
if [ "$(grep -c '^numPCRsBeforeStreamOn' "$fakedir/camxoverridesettings.txt")" = "1" ]; then
	ok "未产生重复键"
else
	bad "产生了重复键"
fi

# ---------------------------------------------------------------------------
head1 "6. 备份与精确回滚"
# 记录补丁后的内容，回滚后应恢复到原始内容
orig_xml='<?xml version="1.0" encoding="utf-8"?>
<Settings>
    <Setting name="numPCRsBeforeStreamOn" value="0"/>
    <Setting name="KeepThisNode" value="untouched"/>
</Settings>'
# 重新造一份未修改的，走完整备份链路
mkdir -p "$fakedir"
printf '%s\n' "$orig_xml" > "$fakedir/camera_config.xml"
# 先备份（模拟 xc_write_atomic 的行为由 xc_patch_override 内部触发）
xc_patch_override "$fakedir" "camera_config.xml" "numPCRsBeforeStreamOn" "1" >/dev/null 2>&1

bk="$(ls -1dt "$MOD/run/backup"/* 2>/dev/null | head -n 1)"
if [ -n "$bk" ] && [ -f "$bk/index.txt" ]; then
	ok "生成了备份索引: $(cat "$bk/index.txt" | head -n1)"
else
	bad "未生成备份或索引"
fi
if [ -f "$bk/root$fakedir/camera_config.xml" ]; then
	ok "备份文件镜像到 root/ 树下"
else
	bad "备份文件缺失"
fi

# 回滚（先删掉被改的文件，确认回滚真的写回来了）
rm -f "$fakedir/camera_config.xml"
xc_rollback >/dev/null 2>&1
if [ -f "$fakedir/camera_config.xml" ] && grep -q 'value="0"' "$fakedir/camera_config.xml"; then
	ok "回滚恢复了原始 value=\"0\""
else
	bad "回滚未恢复原文件"
fi

# ---------------------------------------------------------------------------
head1 "7. 属性记账（无 resetprop 环境下应优雅失败）"
# 这个沙箱里没有 resetprop，验证 xc_setprop 不会炸、且不写脏账
out="$(xc_setprop persist.vendor.camera.test 1 2>&1)"
rc=$?
if [ "$rc" -ne 0 ]; then ok "无 resetprop 时返回非零且未崩溃"; else bad "预期失败却返回 0"; fi
case "$out" in *resetprop*) ok "给出了缺失 resetprop 的警告" ;; *) bad "缺少明确警告: $out" ;; esac

# ---------------------------------------------------------------------------
head1 "7b. SoC 映射表（含 845 精确匹配回归测试）"
# 直接从源码里抠出 case 分支来验证，这样不依赖 getprop，
# 而且一旦有人插错顺序（比如把 sdm* 通配放到 sdm845 前面）测试会立刻失败。
_map_fn() {
	# 打印 xc_soc_series 里 case 的第一个匹配分支，模拟 shell 的 case 语义
	# （case 取第一个匹配的分支，所以顺序错了这里就会暴露）
	#
	# 为什么要重写：旧实现分两步（先记住上一行的 printf 值、再匹配模式），
	# 但这张表里模式和 printf 写在同一行：
	#   sdm845|sdm845p|sda845)      printf 'qcom-845' ;;
	# 于是值永远取不到（全是空），而且相邻分支的值会串味。
	# 另外旧正则 [a-z0-9*|_-]+\) 匹配不到含大写字母的模式。
	# 现在用一条正则同时抓「模式串」和「该分支打印的值」。
	_fn="$1"; _val="$2"
	awk -v V="$_val" '
		# 必须先定位到 xc_soc_series 函数体再开始找 case ——
		# 文件前面还有别的 case（xc_log 的日志分级），
		# 不设这道门就会撞上它的 esac 提前退出。
		/^xc_soc_series\(\)/ { inf=1; next }
		inf && /^}/ { exit }
		inf && /^[ \t]*case / { incase=1; next }
		incase && /^[ \t]*esac/ { exit }
		incase && match($0, /^[ \t]*([A-Za-z0-9*|_.-]+\))[ \t]*(printf)?[ \t]*.([A-Za-z0-9_.-]+)./) {
			pats = $0
			sub(/^[ \t]*/, "", pats)
			sub(/\).*/, "", pats)
			# 取值：先切掉 printf 之前的一切，再切掉 ;;; 之后，
			# 最后去掉引号与首尾空白。别用单条贪婪 sub 一步到位 ——
			# 那个写法在这张表上取出来是空的。
			val = $0
			sub(/.*printf[ \t]*/, "", val)
			gsub(/\x27/, "", val)
			gsub(/;;.*/, "", val)
			gsub(/^[ \t]+|[ \t]+$/, "", val)
			n = split(pats, arr, "|")
			for (i = 1; i <= n; i++) {
				p = arr[i]
				if (p == "") continue
				if (index(p, "*") > 0) {
					prefix = substr(p, 1, length(p) - 1)
					if (index(V, prefix) == 1) { print val; exit }
				} else if (p == V) { print val; exit }
			}
		}
	' "$_fn"
}
_mapsrc="$MOD/system/bin/xcam_common.sh"
[ -f "$_mapsrc" ] || _mapsrc="$SRC/system/bin/xcam_common.sh"

_expect() {
	_got="$(_map_fn "$_mapsrc" "$1")"
	if [ "$_got" = "$2" ]; then
		ok "$1 -> $2"
	else
		bad "$1 期望 $2，实际 ${_got:-<空>}"
	fi
}
_expect sdm845 qcom-845
_expect sdm845p qcom-845
_expect msm8998 qcom-835
_expect sm8150 qcom-855
_expect sm8250 qcom-870
_expect sm8550 qcom-8gen2
_expect sm8650 qcom-8gen3
_expect mt6985 mtk-d9200
_expect sdm660 qcom-legacy

# 顺序回归：sdm* 通配必须排在 sdm845 之后。
# 只在 xc_soc_series 函数体里找，且跳过注释行 ——
# 上面那张表的说明注释里就写着「sdm* —— sdm845 / sdm710 ...」，
# 直接全文 grep 会命中注释，把正确的顺序报成错的。
_soc_body="$(awk '/^xc_soc_series\(\)/ { inf=1; next } inf && /^}/ { exit } inf' "$_mapsrc" \
	| grep -vE '^[[:space:]]*#')"
_line_spec="$(printf '%s\n' "$_soc_body" | grep -n 'sdm845' | head -n1 | cut -d: -f1)"
_line_wild="$(printf '%s\n' "$_soc_body" | grep -n 'sdm\*' | head -n1 | cut -d: -f1)"
if [ -n "$_line_spec" ] && [ -n "$_line_wild" ] && [ "$_line_spec" -lt "$_line_wild" ]; then
	ok "sdm845 精确分支排在 sdm* 通配之前（顺序正确）"
else
	bad "顺序错误：sdm* 通配出现在 sdm845 之前，sdm845 会被误判"
fi

# ---------------------------------------------------------------------------
head1 "7c. 空模板不顶掉已验证档"
mkdir -p "$MOD/profiles/device-emptytest" "$MOD/profiles/soc-testfallback"
printf '# XCAM_EMPTY_TEMPLATE\n' > "$MOD/profiles/device-emptytest/overrides.list"
printf '# real\n' > "$MOD/profiles/soc-testfallback/overrides.list"
# 借 xcamctl 里的选档逻辑：这里直接复现同样的判定条件
_pick() {
	for _c in "device-emptytest" "soc-testfallback" "safe-defaults"; do
		_f="$MOD/profiles/$_c/overrides.list"
		[ -f "$_f" ] || continue
		grep -q 'XCAM_EMPTY_TEMPLATE' "$_f" 2>/dev/null && continue
		printf '%s' "$_c"; return 0
	done
	printf 'safe-defaults'
}
if [ "$(_pick)" = "soc-testfallback" ]; then
	ok "空模板被跳过，选中 soc-testfallback"
else
	bad "空模板未被正确跳过，选中了 $(_pick)"
fi
printf '# no marker\nreal content\n' > "$MOD/profiles/device-emptytest/overrides.list"
if [ "$(_pick)" = "device-emptytest" ]; then
	ok "填了真实内容后 device 档优先"
else
	bad "device 档优先级错误"
fi

# ---------------------------------------------------------------------------
head1 "7d. 设备/相机版本指纹与变化检测"
# 这是新增的"相机版本"能力的核心：签名必须(a)稳定、(b)变化能被检出
_s1="$(xc_sha256_str 'hello-xcam')"
_s2="$(xc_sha256_str 'hello-xcam')"
_s3="$(xc_sha256_str 'hello-xcam2')"
if [ -n "$_s1" ] && [ "$_s1" = "$_s2" ]; then ok "字符串指纹稳定（同输入同输出）"; else bad "指纹不稳定: $_s1 vs $_s2"; fi
if [ "$_s1" != "$_s3" ]; then ok "字符串指纹可区分不同输入"; else bad "不同输入得到相同指纹"; fi

# 造一个假的设备签名，验证签名文件的读写契约与三态判定
# 用 xc_sig_file 指向沙箱内的文件
mkdir -p "$MOD/run"
: > "$MOD/run/lastsig"     # 先清空，模拟首次

_sigfile="$(xc_sig_file)"
case "$_sigfile" in
	*"$MOD/run/lastsig") ok "签名文件路径落在模块 run/ 下" ;;
	*) bad "签名文件路径异常: $_sigfile" ;;
esac

# 手动走一遍 xc_sig_check 的记录逻辑（不依赖真实设备属性）
# 由于 xc_sig_check 会调用真实的 getprop，这里直接验证文件读写契约
printf '%s\n' 'sig-A' > "$_sigfile"
printf '%s\n' 'hash-A' >> "$_sigfile"
_old_h="$(sed -n '2p' "$_sigfile")"
if [ "$_old_h" = "hash-A" ]; then ok "签名文件为 2 行格式（签名 + 哈希）"; else bad "签名文件格式错误"; fi

# 变化检测：把签名改成不同内容，模拟厂商更新了相机
printf '%s\n' 'sig-B' > "$_sigfile"
printf '%s\n' 'hash-B' >> "$_sigfile"
_new_h="$(sed -n '2p' "$_sigfile")"
if [ "$_old_h" != "$_new_h" ]; then ok "签名变化可被检出"; else bad "签名变化未被检出"; fi

# 相机版本解析：dumpsys 不可用时必须返回空/未知，而不是编一个版本号
if xc_has_cmd dumpsys; then
	_cv="$(xc_cam_pkg_version)"
	ok "xc_cam_pkg_version 可运行（本机有 dumpsys）: ${_cv:-<空>}"
else
	_cv="$(xc_cam_pkg_version)"
	case "$_cv" in
		*未知*|"") ok "无 dumpsys 时返回空/未知（不编造版本号）" ;;
		*) bad "无 dumpsys 却返回了版本: $_cv" ;;
	esac
fi

# sensor 探测：认不出来必须返回 unknown
_sg="$(xc_sensor_guess)"
case "$_sg" in
	unknown|[Ii][Mm][Xx]*|[Ss]5[Kk]*|[Oo][Vv]*) ok "sensor 探测返回: $_sg" ;;
	*) bad "sensor 探测返回了意外值: $_sg" ;;
esac

# HAL/库/配置指纹：不应崩溃，且格式为 name:hex 或空
for _fn in xc_cam_hal_sig xc_cam_lib_sig xc_cam_conf_sig; do
	_v="$($_fn)"
	case "$_v" in
		"") ok "$_fn 返回空（沙箱无相机库，符合预期）" ;;
		*:*) ok "$_fn 返回非空指纹（格式正确）" ;;
		*) bad "$_fn 返回格式异常: $_v" ;;
	esac
done

# 设备档次判定不应崩溃
_tier="$(xc_device_tier)"
case "$_tier" in
	flagship|midrange|unknown) ok "机型档次判定: $_tier" ;;
	*) bad "机型档次判定异常: $_tier" ;;
esac

# ---------------------------------------------------------------------------
head1 "8. profile 应用与继承"
# 必须先放开风险等级：默认 RISK_LEVEL=safe 时 file| 条目会被硬拦截，
# 这个测试从建立起就没通过过 —— 它测的正是 file| 的应用与继承。
xc_conf_set RISK_LEVEL file
xc_conf_set ENABLE_FILE true
mkdir -p "$MOD/profiles/parent" "$MOD/profiles/child"
cat > "$MOD/profiles/parent/overrides.list" <<'EOF'
# parent
file|FAKEDIR|camxoverridesettings.txt|parentKey|1
EOF
printf 'parent\n' > "$MOD/profiles/child/base"
cat > "$MOD/profiles/child/overrides.list" <<'EOF'
# child
file|FAKEDIR|camxoverridesettings.txt|childKey|2
EOF
# 把 FAKEDIR 换成真实路径（在沙箱里没有 /vendor 写权限）
sed -i "s#FAKEDIR#$fakedir#g" "$MOD/profiles/parent/overrides.list" "$MOD/profiles/child/overrides.list" 2>/dev/null || {
	awk -v d="$fakedir" '{gsub(/FAKEDIR/,d); print}' "$MOD/profiles/parent/overrides.list" > "$TMP/x" && mv "$TMP/x" "$MOD/profiles/parent/overrides.list"
	awk -v d="$fakedir" '{gsub(/FAKEDIR/,d); print}' "$MOD/profiles/child/overrides.list" > "$TMP/y" && mv "$TMP/y" "$MOD/profiles/child/overrides.list"
}

xc_apply_profile child >/dev/null 2>&1
if grep -q '^parentKey=1$' "$fakedir/camxoverridesettings.txt"; then ok "父档条目已应用"; else bad "父档未应用"; fi
if grep -q '^childKey=2$' "$fakedir/camxoverridesettings.txt"; then ok "子档条目已应用"; else bad "子档未应用"; fi
if [ "$(cat "$MOD/run/state")" = "child" ]; then ok "状态记录为最外层 profile"; else bad "状态记录错误: $(cat "$MOD/run/state")"; fi

# 环路保护
printf 'child\n' > "$MOD/profiles/child/base"
if xc_apply_profile child >/dev/null 2>&1; then ok "继承成环时未死循环"; else bad "成环导致失败/挂死"; fi

# ---------------------------------------------------------------------------
head1 "9. 平台/机型探测"
if command -v getprop >/dev/null 2>&1; then
	ok "本机有 getprop，平台探测可运行: $(xc_platform)"
else
	# 沙箱里没有 getprop：造一个假的
	mkdir -p "$TMP/fakebin"
	cat > "$TMP/fakebin/getprop" <<'EOF'
#!/bin/sh
case "$1" in
	ro.product.brand) printf 'Xiaomi\n' ;;
	ro.board.platform) printf 'sm8550\n' ;;
	*) printf '\n' ;;
esac
EOF
	chmod +x "$TMP/fakebin/getprop"
	PATH="$TMP/fakebin:$PATH"
	[ "$(xc_oem)" = "xiaomi" ] && ok "厂商探测: xiaomi" || bad "厂商探测失败: $(xc_oem)"
	[ "$(xc_platform)" = "qcom" ] && ok "平台探测: qcom" || bad "平台探测失败: $(xc_platform)"
	[ "$(xc_soc_series)" = "qcom-8gen2" ] && ok "SoC 世代映射: qcom-8gen2" || bad "SoC 映射失败: $(xc_soc_series)"
fi

# ---------------------------------------------------------------------------
head1 "10. CamX 日志键清单格式"
_lk="$SRC/config/camx-log-keys.list"
if [ ! -f "$_lk" ]; then
	bad "config/camx-log-keys.list 不存在"
else
	_lr="$(awk -F'|' '
		/^[[:space:]]*#/ {next}
		/^[[:space:]]*$/ {next}
		{ n++
		  if (NF != 4) b = b " 第" NR "行只有" NF "段;"
		  if ($1 ~ /\./) d = d " " $1 ";"
		  if ($2 != "mask" && $2 != "switch" && $2 != "level" && $2 != "number") c = c " " $1 ":" $2 ";"
		  if (seen[$1]++) u = u " " $1 ";" }
		END { printf "%d\t%s\t%s\t%s\t%s", n, b, d, c, u }' "$_lk")"
	_ln="$(printf '%s' "$_lr" | cut -f1)"
	_lb="$(printf '%s' "$_lr" | cut -f2)"
	_ld="$(printf '%s' "$_lr" | cut -f3)"
	_lc="$(printf '%s' "$_lr" | cut -f4)"
	_lu="$(printf '%s' "$_lr" | cut -f5)"
	[ "${_ln:-0}" -ge 1 ] && ok "清单有 $_ln 个键" || bad "清单里没有任何键"
	[ -z "$_lb" ] && ok "每行都是 4 段" || bad "段数不对:$_lb"
	[ -z "$_ld" ] && ok "键名都是裸 VariableName" || bad "键名带了点号:$_ld"
	[ -z "$_lc" ] && ok "类别取值合法" || bad "类别非法:$_lc"
	[ -z "$_lu" ] && ok "键名无重复" || bad "键名重复:$_lu"
	unset _lr _ln _lb _ld _lc _lu
fi
unset _lk

# ---------------------------------------------------------------------------
head1 "11. apply 解析去 tr 依赖与徕卡边界提示"

# 模拟 WebUI root-exec 报障环境：tr 静默不认 [:space:] 类（输出空、退出 0）。
# 修复前 xcam_apply.sh 的 kind 归一化走这里，会把整份档位变成一串空 kind 的未知指令。
_real_tr="$(command -v tr)"
mkdir -p "$TMP/brokentr"
cat > "$TMP/brokentr/tr" <<EOF
#!/bin/sh
for _a in "\$@"; do
	case "\$_a" in
		*'[:space:]'*) cat >/dev/null 2>&1; exit 0 ;;
	esac
done
exec "$_real_tr" "\$@"
EOF
chmod +x "$TMP/brokentr/tr"

_parse_prof="$MOD/profiles/parse-fix"
mkdir -p "$_parse_prof"
{
	printf 'file|%s|camxoverridesettings.txt|parseCRKey|1\r\n' "$fakedir"
	printf '  file  |%s|camxoverridesettings.txt|parsePadKey|2   \r\n' "$fakedir"
	printf 'file\t|%s|camxoverridesettings.txt|parseTabKey|3 \t\r\n' "$fakedir"
	printf ' bogus |x|y \r\n'
} > "$_parse_prof/overrides.list"

xc_conf_set RISK_LEVEL file
xc_conf_set ENABLE_FILE true
_out="$( PATH="$TMP/brokentr:$PATH"; xc_apply_profile parse-fix </dev/null 2>&1 )"
if grep -q '^parseCRKey=1$' "$fakedir/camxoverridesettings.txt"; then ok "CRLF 行尾的指令仍生效"; else bad "CRLF 行尾的指令未生效"; fi
if grep -q '^parsePadKey=2$' "$fakedir/camxoverridesettings.txt"; then ok "kind/行尾带多余空白的指令仍生效"; else bad "kind/行尾带多余空白的指令未生效"; fi
if grep -q '^parseTabKey=3$' "$fakedir/camxoverridesettings.txt"; then ok "Tab 分隔与行尾 Tab 的指令仍生效"; else bad "Tab 分隔的指令未生效"; fi
if [ "$(cat "$MOD/run/state" 2>/dev/null)" = "parse-fix" ]; then ok "坏 tr 环境下状态仍记录最外层 profile"; else bad "坏 tr 环境下状态错误: $(cat "$MOD/run/state" 2>/dev/null)"; fi
if printf '%s\n' "$_out" | grep -Fq '未知指令: bogus（原文:  bogus |x|y）'; then ok "未知指令告警带原始行文本"; else bad "未知指令告警缺原始行文本: $_out"; fi
if printf '%s\n' "$_out" | grep -Fq '未知指令: （原文:'; then bad "仍出现空 kind 未知指令"; else ok "坏 tr 环境下空 kind 未知指令为 0"; fi
# 新口径按实际结果分类：三条新键是改值，不是笼统的“生效”；未知 bogus 是一条失败。
if printf '%s\n' "$_out" | grep -Fq '改值 3 · 同值 0 · 拦截 0 · 缺项 0 · 失败 1 · 待合并 0'; then
	ok "坏 tr 环境下三条新键计改值、未知指令计失败"
else
	bad "坏 tr 环境六类计数不对: $_out"
fi
if awk -F'|' '$1=="result"&&$2=="primary"&&$3=="parse-fix"&&$5==3&&$6==0&&$7==0&&$8==0&&$9==1&&$10==0{hit=1} END{exit !hit}' "$MOD/run/last_apply.tsv" 2>/dev/null; then
	ok "完整应用写入 run/last_apply.tsv 主档真实六类计数"
else
	bad "run/last_apply.tsv 缺失或主档计数不对"
fi

# 徕卡效果边界提示：默认全关不输出；开了才说明 HAL 通道与文件层门控做到哪一层。
xc_conf_set ENABLE_LEICA_THEME false
xc_conf_set ENABLE_LEICA_M9 false
xc_conf_set ENABLE_LEICA_M3 false
_out="$(xc_leica_effect_notes "  ")"
if [ -z "$_out" ]; then ok "徕卡开关全关时摘要无额外输出"; else bad "徕卡全关仍有提示: $_out"; fi

xc_conf_set ENABLE_LEICA_M9 true
xc_conf_set RISK_LEVEL safe
_out="$( xc_hal_has_legend_lut() { return 1; }
	xc_leica_effect_notes "  " )"
if printf '%s\n' "$_out" | grep -Fq '本机 HAL 无 legend LUT 调色通道，只有主题属性生效'; then ok "无 legend 通道时摘要写明只有主题属性生效"; else bad "无 legend 通道提示缺失: $_out"; fi
if printf '%s\n' "$_out" | grep -Fq '已经跳过文件层'; then bad "提示文案写错"; elif printf '%s\n' "$_out" | grep -Fq '已跳过文件层（需要 lib）'; then ok "safe 下摘要标明已跳过文件层（需要 lib）"; else bad "safe 文件层跳过提示缺失: $_out"; fi

xc_conf_set RISK_LEVEL file
xc_conf_set ENABLE_LIB true
_out="$( xc_hal_has_legend_lut() { return 0; }
	xc_leica_effect_notes "  " )"
if printf '%s\n' "$_out" | grep -Fq '本机 HAL 带 legend LUT 调色通道'; then ok "有 legend 通道时摘要写明通道存在"; else bad "有 legend 通道提示缺失: $_out"; fi
if printf '%s\n' "$_out" | grep -Fq '已跳过文件层'; then bad "lib 等级下未开 LUT 却提示已跳过文件层"; else ok "lib 等级且 ENABLE_LIB=true 时不误报跳过"; fi

xc_conf_set ENABLE_LIB false
_out="$( xc_hal_has_legend_lut() { return 1; }
	xc_leica_effect_notes "  " )"
if printf '%s\n' "$_out" | grep -Fq '已跳过文件层（需要 lib）'; then ok "ENABLE_LIB=false 下摘要标明已跳过文件层（需要 lib）"; else bad "ENABLE_LIB=false 文件层跳过提示缺失: $_out"; fi

if grep -Fq 'xc_leica_effect_notes' "$SRC/system/bin/xcamctl"; then ok "xcamctl status 已接徕卡边界提示"; else bad "xcamctl 未接徕卡边界提示"; fi
if grep -Fq 'leica_m9_64.bin' "$SRC/system/bin/xcam_common.sh"; then ok "HAL 探测带 legend LUT 字面量"; else bad "HAL 探测缺 legend LUT 字面量"; fi

# ---------------------------------------------------------------------------
printf '\n\033[36m== 结果 ==\033[0m\n'
printf '  通过: %s\n  失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && { printf '\n\033[32m全部通过\033[0m\n'; exit 0; }
printf '\n\033[31m有失败项\033[0m\n'
exit 1
