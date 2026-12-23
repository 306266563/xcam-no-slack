#!/usr/bin/env bash
# ============================================================================
#  相机信息回归：版本解析 / 参数隔离 / WebUI 缓存 / HAL 指纹 / Action 摘要
# ============================================================================
#  全部在 mktemp 的模块副本里跑：不改正式 config、run 缓存或任何 /vendor 路径。
#  用法：bash test/test-cam-info.sh     退出码 0 = 没有失败断言。
# ============================================================================

set -u

_dir="$(cd "$(dirname "$0")/.." && pwd)"
_pass=0
_fail=0
_skip=0
ok()   { _pass=$((_pass + 1)); printf '  ok   %s\n' "$1"; }
bad()  { _fail=$((_fail + 1)); printf '  FAIL %s\n' "$1"; }
skip() { _skip=$((_skip + 1)); printf '  skip %s\n' "$1"; }
expect_eq() {
	# label expected actual
	if [ "$2" = "$3" ]; then
		ok "$1"
	else
		bad "$1（期望 [$2]，实际 [$3]）"
	fi
}

_tmp="$(mktemp -d "${TMPDIR:-/tmp}/xcam-cam-info.XXXXXX")" || {
	echo '无法创建临时目录'
	exit 1
}
trap 'rm -rf "$_tmp"' EXIT HUP INT TERM

# ---- 隔离模块副本与假 Android 命令 ----
mkdir -p "$_tmp/mod/run" "$_tmp/fakebin" "$_tmp/dumpsys" "$_tmp/cmd" "$_tmp/root"
cp "$_dir/module.prop" "$_dir/action.sh" "$_tmp/mod/" || exit 1
cp -R "$_dir/config" "$_dir/profiles" "$_dir/system" "$_tmp/mod/" || exit 1

cat > "$_tmp/fakebin/dumpsys" <<'SH'
#!/bin/sh
[ "${1:-}" = "package" ] || exit 1
_pkg="${2:-}"
_d="${XCAM_TEST_DUMPSYS_DIR:-}"
[ -n "$_d" ] && [ -f "$_d/$_pkg" ] || exit 1
cat "$_d/$_pkg"
SH
cat > "$_tmp/fakebin/cmd" <<'SH'
#!/bin/sh
[ "${1:-}:${2:-}" = "package:dump" ] || exit 1
_pkg="${3:-}"
_d="${XCAM_TEST_CMD_DIR:-}"
[ -n "$_d" ] && [ -f "$_d/$_pkg" ] || exit 1
cat "$_d/$_pkg"
SH
cat > "$_tmp/fakebin/pm" <<'SH'
#!/bin/sh
if [ "${1:-}" = "path" ]; then
	if [ "${XCAM_TEST_PM_MODE:-}" = "vendor" ] && [ "${2:-}" = "vendor.camera.pro" ]; then
		echo "package:/data/app/vendor.camera.pro/base.apk"
		exit 0
	fi
	exit 1
fi
if [ "${1:-}:${2:-}:${3:-}" = "list:packages:--show-versioncode" ]; then
	if [ -n "${XCAM_TEST_PM_VERSION:-}" ] && [ "${4:-}" = "com.android.camera" ]; then
		echo "package:com.android.camera versionCode:${XCAM_TEST_PM_VERSION} minSdk:29"
		exit 0
	fi
	exit 1
fi
if [ "${1:-}:${2:-}" = "list:packages" ]; then
	if [ "${XCAM_TEST_PM_MODE:-}" = "vendor" ]; then
		printf '%s\n' \
			'package:com.google.android.GoogleCamera' \
			'package:com.example.camera360' \
			'package:vendor.camera.pro'
	else
		printf '%s\n' 'package:com.android.camera'
	fi
	exit 0
fi
exit 1
SH
chmod +x "$_tmp/fakebin/dumpsys" "$_tmp/fakebin/cmd" "$_tmp/fakebin/pm"

export PATH="$_tmp/fakebin:$PATH"
export MODDIR="$_tmp/mod"
export XCAM_TEST_DUMPSYS_DIR="$_tmp/dumpsys"
export XCAM_TEST_CMD_DIR="$_tmp/cmd"
export XCAM_HAL_PREFIX="$_tmp/root"
unset XCAM_TEST_PM_MODE 2>/dev/null || true

# shellcheck disable=SC1091
. "$_tmp/mod/system/bin/xcam_common.sh"
. "$_tmp/mod/system/bin/xcam_apply.sh"
xc_conf_init

write_dump() {
	# write_dump PKG FORMAT ARG...
	_p="$1"; _f="$2"; shift 2
	# shellcheck disable=SC2059
	printf "$_f" "$@" > "$_tmp/dumpsys/$_p"
}

echo '== 一、相机版本解析（假 dumpsys / cmd / pm） =='

cat > "$_tmp/dumpsys/com.android.camera" <<'EOF'
Packages:
  Package [com.android.camera] (abc):
    versionCode=510013600 minSdk=29 targetSdk=34
    versionName=5.1.001360.0
EOF
expect_eq 'dumpsys 正常多行输出' 'com.android.camera|5.1.001360.0|510013600' "$(xc_cam_pkg_version)"

write_dump com.android.camera '    versionName=5.1.001360.0 extra\r\n    versionCode=420010000 minSdk=29 targetSdk=34\r\n'
expect_eq 'CRLF、前导空白、属性同行附加字段' 'com.android.camera|5.1.001360.0|420010000' "$(xc_cam_pkg_version)"

write_dump com.android.camera '    versionName = 5.1.001360.0 extra\r\n    versionCode : 420010000 minSdk=29\r\n'
expect_eq '等号/冒号两侧空白不吞版本值' 'com.android.camera|5.1.001360.0|420010000' "$(xc_cam_pkg_version)"

_long="5.$(printf 'a%.0s' {1..80})"
write_dump com.android.camera 'versionName=%s\nversionCode=77 minSdk=29\n' "$_long"
expect_eq '超长版本截到 64 字符且不串入 minSdk' "com.android.camera|${_long:0:64}|77" "$(xc_cam_pkg_version)"

write_dump com.android.camera 'versionName=com.android.camera\nversionCode=510013600\n'
expect_eq '版本名是包名时展示真实 versionCode' 'com.android.camera|510013600|510013600' "$(xc_cam_pkg_version)"

write_dump com.android.camera 'versionName=null\nversionCode=510013600\n'
expect_eq 'versionName=null 时展示真实 versionCode' 'com.android.camera|510013600|510013600' "$(xc_cam_pkg_version)"

write_dump com.android.camera 'versionName=Unknown\nversionCode=510013600\n'
expect_eq 'versionName=Unknown 时展示真实 versionCode' 'com.android.camera|510013600|510013600' "$(xc_cam_pkg_version)"

write_dump com.android.camera 'versionName=null\nversionCode=null\n'
write_dump com.miui.camera 'versionName=5.2.000222.0\nversionCode=520000222\n'
expect_eq '首个候选空壳时继续找带版本名的真相机包' 'com.miui.camera|5.2.000222.0|520000222' "$(xc_cam_pkg_version)"
rm -f "$_tmp/dumpsys/com.miui.camera"

write_dump com.android.camera 'versionName=null\nversionCode=510013600\n'
expect_eq '仅 versionCode 可用时不再返回未知版本' 'com.android.camera|510013600|510013600' "$(xc_cam_pkg_version)"

rm -f "$_tmp/dumpsys/com.android.camera" "$_tmp/cmd/com.android.camera"
export XCAM_TEST_PM_VERSION=610013700
expect_eq 'dump 都失败时用 pm 清单补 versionCode' 'com.android.camera|610013700|610013700' "$(xc_cam_pkg_version)"
unset XCAM_TEST_PM_VERSION

rm -f "$_tmp/dumpsys/com.android.camera"
write_dump com.android.camera 'versionName=6.2.000123.0\r\nversionCode=620000123 minSdk=31\r\n'
mv "$_tmp/dumpsys/com.android.camera" "$_tmp/cmd/com.android.camera"
expect_eq 'dumpsys 无结果时回退 cmd package dump' 'com.android.camera|6.2.000123.0|620000123' "$(xc_cam_pkg_version)"
rm -f "$_tmp/cmd/com.android.camera"

write_dump vendor.camera.pro 'versionName=3.2.1\nversionCode=77\n'
export XCAM_TEST_PM_MODE=vendor
expect_eq '固定候选不在时从 pm list 找非固定相机包' 'vendor.camera.pro|3.2.1|77' "$(xc_cam_pkg_version)"
unset XCAM_TEST_PM_MODE
rm -f "$_tmp/dumpsys/vendor.camera.pro"

echo '== 二、相机元组校验与变量隔离 =='

xc_cam_tuple_parse 'com.android.camera|5.1.001360.0|510013600'
expect_eq '合法三元组解析成功' '0|com.android.camera|5.1.001360.0' "$?|$XC_CAM_PKG|$XC_CAM_VER"
xc_cam_tuple_parse 'com.android.camera|510013600|510013600'
expect_eq 'versionCode 代作展示版本也是合法三元组' '0|com.android.camera|510013600' "$?|$XC_CAM_PKG|$XC_CAM_VER"
xc_cam_tuple_parse '|com.android.camera|510013600'
expect_eq '空包名无效且不保留版本' '1||' "$?|$XC_CAM_PKG|$XC_CAM_VER"
xc_cam_tuple_parse 'com.android.camera|com.android.camera|510013600'
expect_eq '包名冒充版本无效但保留包名' '1|com.android.camera|' "$?|$XC_CAM_PKG|$XC_CAM_VER"
xc_cam_tuple_parse 'com.android.camera|未知|510013600'
expect_eq '未知版本无效但保留包名' '1|com.android.camera|' "$?|$XC_CAM_PKG|$XC_CAM_VER"
xc_cam_tuple_parse 'com.android.camera|5.1 beta|510013600'
expect_eq '版本含空格无效' '1|com.android.camera|' "$?|$XC_CAM_PKG|$XC_CAM_VER"
xc_cam_tuple_parse 'com.android.camera'
expect_eq '缺少三元组分隔符无效' '1||' "$?|$XC_CAM_PKG|$XC_CAM_VER"

write_dump com.android.camera 'versionName=5.1.001360.0\nversionCode=510013600\n'
_p='OUTER_P'; _d='OUTER_D'; _sentinel_pkg='OUTER_PKG'
xc_cam_pkg_fields com.android.camera
expect_eq 'xc_cam_pkg_fields 不改调用方变量' 'OUTER_P|OUTER_D|OUTER_PKG' "$_p|$_d|$_sentinel_pkg"
_p='KEEP_P'
xc_pkg_exists com.android.camera
_pkg_exists_rc=$?
expect_eq 'xc_pkg_exists 不覆盖调用方 _p' 'KEEP_P' "$_p"
expect_eq 'xc_pkg_exists 经 pm list 找到已装包' '0' "$_pkg_exists_rc"

echo '== 三、HAL 指纹扫描（临时 XCAM_HAL_PREFIX） =='

expect_eq '空 device tree 返回空指纹' '' "$(xc_cam_hal_sig)"
if grep -Fq '[ -f "$_hcs_l" ] || continue' "$_tmp/mod/system/bin/xcam_common.sh"; then
	ok 'HAL 扫描以 -f 跟随软链，不再用 -L continue 跳过'
else
	bad 'HAL 扫描缺少 -f 跟随软链的入口'
fi

rm -rf "$_tmp/root" && mkdir -p "$_tmp/root/vendor/lib64/hw" "$_tmp/root/vendor/lib64/mt6895" "$_tmp/root/odm/lib64/hw"
printf 'alpha-camera-hal' > "$_tmp/root/vendor/lib64/hw/camera.mt6895.so"
printf 'beta-core-hal' > "$_tmp/root/vendor/lib64/mt6895/libmtkcam_hw.so"
printf 'gamma-duplicate-basename' > "$_tmp/root/odm/lib64/hw/camera.mt6895.so"
_ha="$(sha256sum "$_tmp/root/vendor/lib64/hw/camera.mt6895.so" | cut -d' ' -f1 | cut -c1-12)"
_hb="$(sha256sum "$_tmp/root/vendor/lib64/mt6895/libmtkcam_hw.so" | cut -d' ' -f1 | cut -c1-12)"
expect_eq 'MTK 嵌套目录 + 同名 basename 去重 + 最多三枚' \
	"camera.mt6895.so:$_ha,libmtkcam_hw.so:$_hb" "$(xc_cam_hal_sig)"

rm -rf "$_tmp/root" && mkdir -p "$_tmp/root/vendor/lib64/special" "$_tmp/root/vendor/lib64/hw"
printf 'symlink-target-hal' > "$_tmp/root/vendor/lib64/special/real_mtk_hw.bin"
if (cd "$_tmp/root/vendor/lib64/hw" && MSYS=winsymlinks:nativestrict ln -s ../special/real_mtk_hw.bin camera.mt6895.so 2>/dev/null) && [ -L "$_tmp/root/vendor/lib64/hw/camera.mt6895.so" ]; then
	_hs="$(sha256sum "$_tmp/root/vendor/lib64/special/real_mtk_hw.bin" | cut -d' ' -f1 | cut -c1-12)"
	expect_eq '软链入口按目标内容取指纹' "camera.mt6895.so:$_hs" "$(xc_cam_hal_sig)"
else
	skip '本机不允许创建符号链接；软链目标哈希需在支持 ln -s 的主机/真机补验（静态跟随分支已检查）'
fi

rm -rf "$_tmp/root" && mkdir -p "$_tmp/root/vendor/lib64/hw" "$_tmp/root/odm/lib64/hw"
printf 'priority-mtkcam3' > "$_tmp/root/vendor/lib64/libmtkcam3.so"
printf 'priority-odm-entry' > "$_tmp/root/odm/lib64/hw/camera.mt7000.so"
printf 'priority-generic' > "$_tmp/root/vendor/lib64/hw/camera.other.so"
_hp="$(sha256sum "$_tmp/root/vendor/lib64/libmtkcam3.so" | cut -d' ' -f1 | cut -c1-12)"
_ho="$(sha256sum "$_tmp/root/odm/lib64/hw/camera.mt7000.so" | cut -d' ' -f1 | cut -c1-12)"
expect_eq 'libmtkcam3 优先于 odm/hw 入口与泛 camera*.so' \
	"libmtkcam3.so:${_hp:0:12},camera.mt7000.so:${_ho:0:12}" "$(xc_cam_hal_sig)"

echo '== 四、WebUI state 相机与 HAL 缓存 =='

rm -rf "$_tmp/root" && mkdir -p "$_tmp/root/vendor/lib64/hw" "$_tmp/root/vendor/lib64/mt6895"
printf 'web-alpha' > "$_tmp/root/vendor/lib64/hw/camera.mt6895.so"
printf 'web-beta' > "$_tmp/root/vendor/lib64/mt6895/libmtkcam_hw.so"
_wa="$(sha256sum "$_tmp/root/vendor/lib64/hw/camera.mt6895.so" | cut -d' ' -f1 | cut -c1-12)"
_wb="$(sha256sum "$_tmp/root/vendor/lib64/mt6895/libmtkcam_hw.so" | cut -d' ' -f1 | cut -c1-12)"
_wh="camera.mt6895.so:${_wa:0:12},libmtkcam_hw.so:${_wb:0:12}"

cat > "$_tmp/dumpsys/com.android.camera" <<'EOF'
    versionCode=510013600 minSdk=29 targetSdk=34
    versionName=5.1.001360.0
EOF
_cache="$_tmp/mod/run/.camcache"
_hcache="$_tmp/mod/run/.halcache"

web_state() {
	MODDIR="$_tmp/mod" XCAM_HAL_PREFIX="$_tmp/root" XCAM_TEST_DUMPSYS_DIR="$_tmp/dumpsys" \
		sh "$_tmp/mod/system/bin/xcamctl" webui state </dev/null 2>/dev/null
}
state_field() {
	printf '%s\n' "$1" | awk -F '\t' -v k="$2" '$1=="@XKV" && $2==k { print $3; exit }'
}

rm -f "$_cache" "$_hcache"
_st="$(web_state)"
expect_eq '无缓存：现场解析出真实版本' '5.1.001360.0' "$(state_field "$_st" camver)"
expect_eq '无缓存：包名正确' 'com.android.camera' "$(state_field "$_st" campkg)"
expect_eq '无缓存：返回真实 HAL 指纹而非固定空串' "$_wh" "$(state_field "$_st" hal)"
expect_eq '有效结果写入 .camcache' 'com.android.camera|5.1.001360.0|510013600' "$(cat "$_cache")"
expect_eq '有效 HAL 结果写入 .halcache' "$_wh" "$(cat "$_hcache")"

for _dirty in '|com.android.camera|510013600' 'com.android.camera|com.android.camera|510013600' 'com.android.camera|未知|510013600' 'com.android.camera'; do
	printf '%s' "$_dirty" > "$_cache"
	_st="$(web_state)"
	expect_eq "脏缓存 [$_dirty] 被重算为真实版本" '5.1.001360.0' "$(state_field "$_st" camver)"
	expect_eq "脏缓存 [$_dirty] 被有效结果覆盖" 'com.android.camera|5.1.001360.0|510013600' "$(cat "$_cache")"
done

printf '%s' 'com.android.camera|9.9.9.9|12345' > "$_cache"
_st="$(web_state)"
expect_eq '有效且未过期的缓存命中（不拿现场 dumpsys 覆盖）' '9.9.9.9' "$(state_field "$_st" camver)"
printf '%s' 'com.android.camera|9.9.9.9|12345' > "$_cache"
touch -d '2 hours ago' "$_cache"
_st="$(web_state)"
expect_eq '超过 10 分钟的旧缓存被重算' '5.1.001360.0' "$(state_field "$_st" camver)"
expect_eq '过期缓存被新值覆盖' 'com.android.camera|5.1.001360.0|510013600' "$(cat "$_cache")"

printf '%s' 'held.so:abcdef012345' > "$_hcache"
touch -d '2 hours ago' "$_hcache"
_st="$(web_state)"
expect_eq '过期 HAL 缓存按当前文件重算' "$_wh" "$(state_field "$_st" hal)"
printf '%s' 'bad value with spaces:1234' > "$_hcache"
_st="$(web_state)"
expect_eq '含非法字符的 HAL 缓存被丢弃重算' "$_wh" "$(state_field "$_st" hal)"
printf '%s' 'held.so:abcdef012345' > "$_hcache"
_st="$(web_state)"
expect_eq '未过期的合法 HAL 缓存被采用' 'held.so:abcdef012345' "$(state_field "$_st" hal)"

echo '== 四B、Action 与 WebUI 共用缓存：成功写回、失败回退旧值 =='

# 模拟 WebUI 壳里的探测失败：缓存已经过期，dumpsys/cmd 都拿不到版本。
printf '%s' 'com.android.camera|5.1.001360.0|510013600' > "$_cache"
touch -d '2 hours ago' "$_cache"
rm -f "$_hcache"
mv "$_tmp/dumpsys/com.android.camera" "$_tmp/dumpsys/com.android.camera.hidden"
_st="$(web_state)"
expect_eq '探测失败时回退上次有效版本，不显示未知' '5.1.001360.0' "$(state_field "$_st" camver)"
expect_eq '回退旧值时不把过期缓存伪装成刚写入的新结果' 'com.android.camera|5.1.001360.0|510013600' "$(cat "$_cache")"
_age=$(( $(date +%s) - $(stat -c %Y "$_cache") ))
if [ "$_age" -ge 7000 ]; then ok '探测失败后旧缓存时间戳保持原样'; else bad "探测失败却刷新了缓存时间戳（age=$_age）"; fi
mv "$_tmp/dumpsys/com.android.camera.hidden" "$_tmp/dumpsys/com.android.camera"

echo '== 五、Action 已开启配置摘要（临时 applied.conf） =='

action_text() {
	MODDIR="$_tmp/mod" XCAM_HAL_PREFIX="$_tmp/root" XCAM_TEST_DUMPSYS_DIR="$_tmp/dumpsys" \
		sh "$_tmp/mod/action.sh" </dev/null 2>/dev/null
}
_applied="$_tmp/mod/run/applied.conf"
rm -f "$_applied"
# Action 实时取得版本后必须写回同一缓存，WebUI 随后才能直接用这份结果。
rm -f "$_cache"
_ao="$(action_text)"
expect_eq 'Action 取得有效版本后写入共享 .camcache' 'com.android.camera|5.1.001360.0|510013600' "$(cat "$_cache")"
rm -f "$_cache"
_ao="$(action_text)"
expect_eq '默认配置摘要只列真实开启的六项（含非增强档）' \
	'已开启配置 6 项：属性注入、改相机配置、开机自动应用、版本指纹监控、自动熔断、证据等级标注' \
	"$(printf '%s\n' "$_ao" | grep '^已开启配置 ' | head -n 1)"
expect_eq 'Action 相机行不再把包名当版本' '相机 5.1.001360.0 · 改动：属性 0 条 · 配置 0 个' \
	"$(printf '%s\n' "$_ao" | grep '^相机 ' | head -n 1)"

cat > "$_applied" <<'EOF'
ENABLE=true
ENABLE_XML=false
ENABLE_AUTO_CHECK=no
ENABLE_FAST_CAMERA=yes
ENABLE_MTK_LIVEVIEW=1
ENABLE_LEICA_M3=on
ENABLE_PROPS=TRUE
DEBUG=1
EOF
_ao="$(action_text)"
expect_eq '混开/布尔别名/覆盖默认值后的摘要' \
	'已开启配置 8 项：属性注入、版本指纹监控、自动熔断、证据等级标注、详细日志、快速启动、取景叠加参数、徕卡 M3' \
	"$(printf '%s\n' "$_ao" | grep '^已开启配置 ' | head -n 1)"
expect_eq '增强档明细仍列三项开启' '3' "$(printf '%s\n' "$_ao" | grep -c '^〔开〕 ')"
expect_eq '关闭的 XML 不在摘要中' '0' "$(printf '%s\n' "$_ao" | grep '^已开启配置 ' | grep -c '改相机配置')"

printf 'ENABLE=false\n' >> "$_applied"
_ao="$(action_text)"
expect_eq '总开关停用时摘要注明不生效' \
	'已开启配置 8 项（总开关已停用，当前不生效）：属性注入、版本指纹监控、自动熔断、证据等级标注、详细日志、快速启动、取景叠加参数、徕卡 M3' \
	"$(printf '%s\n' "$_ao" | grep '^已开启配置 ' | head -n 1)"

: > "$_applied"
for _k in ENABLE_FAST_CAMERA ENABLE_NIGHT_MULTIFRAME ENABLE_PERF_THREAD ENABLE_PERF_CAMERA \
	ENABLE_PERF_THERMAL ENABLE_VIDEO_STABLE ENABLE_MTK_LIVEVIEW ENABLE_LEICA_THEME ENABLE_LEICA_M9 \
	ENABLE_LEICA_M3 ENABLE_PROPS ENABLE_XML ENABLE_LIB ENABLE_AUTO_CHECK ENABLE_VERSION_WATCH \
	ENABLE_FUSE ENABLE_EVIDENCE_TIER DEBUG; do
	printf '%s=false\n' "$_k" >> "$_applied"
done
printf 'ENABLE=true\n' >> "$_applied"
_ao="$(action_text)"
expect_eq '全部关闭时摘要为零项' '已开启配置 0 项' "$(printf '%s\n' "$_ao" | grep '^已开启配置 ' | head -n 1)"
expect_eq '全部关闭时增强档无开启项' '0' "$(printf '%s\n' "$_ao" | grep -c '^〔开〕 ')"

printf '\n== 结果：%d 通过，%d 跳过，%d 失败 ==\n' "$_pass" "$_skip" "$_fail"
[ "$_fail" -eq 0 ]
