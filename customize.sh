#!/system/bin/sh
# Wake up the camera - 安装脚本。刷入时检测环境、写初始配置、设权限。
# 流程：环境检测 -> 配置扫描 -> 权限设置 -> 状态写入 -> 自检
SKIPUNZIP=0

# 管理器接口兜底定义
if ! command -v ui_print >/dev/null 2>&1; then
	ui_print() { printf '%s\n' "$1"; }
fi
if ! command -v abort >/dev/null 2>&1; then
	abort() { printf '!! %s\n' "$1" >&2; exit 1; }
fi
if ! command -v set_perm >/dev/null 2>&1; then
	set_perm() {
		chown "$2:$3" "$1" 2>/dev/null || return 1
		chmod "$4" "$1" 2>/dev/null
	}
fi
if ! command -v set_perm_recursive >/dev/null 2>&1; then
	set_perm_recursive() {
		_sp_path="$1"
		_sp_owner="$2"
		_sp_group="$3"
		_sp_dir_mode="$4"
		_sp_file_mode="$5"
		chown -R "$_sp_owner:$_sp_group" "$_sp_path" 2>/dev/null || return 1
		find "$_sp_path" -type d -exec chmod "$_sp_dir_mode" {} + 2>/dev/null || return 1
		find "$_sp_path" -type f -exec chmod "$_sp_file_mode" {} + 2>/dev/null
	}
fi

# 定位模块目录：通过 module.prop 存在性判定真实路径
_xc_find_moddir() {
	for _c in "$MODPATH" "$MODDIR" "$OLDPWD" "${0%/*}" "$PWD" \
	          /data/adb/modules_update/xcam_no_slack \
	          /data/adb/modules/xcam_no_slack; do
		[ -n "$_c" ] || continue
		[ -f "$_c/module.prop" ] || continue
		printf '%s' "$_c"
		return 0
	done
	return 1
}
MODDIR="$(_xc_find_moddir)"
if [ -z "$MODDIR" ] || [ ! -f "$MODDIR/module.prop" ]; then
	ui_print "错误：无法定位模块目录"
	abort "找不到模块目录"
fi
export MODDIR

_XC_OLD_MODULE_DIR="/data/adb/modules/xcam_no_slack"
if [ "$MODDIR" != "$_XC_OLD_MODULE_DIR" ] &&
   [ -f "$_XC_OLD_MODULE_DIR/module.prop" ] &&
   [ -d "$_XC_OLD_MODULE_DIR/run" ]; then
	mkdir -p "$MODDIR/run" 2>/dev/null
	for _xc_old_item in "$_XC_OLD_MODULE_DIR"/run/* "$_XC_OLD_MODULE_DIR"/run/.[!.]*; do
		[ -e "$_xc_old_item" ] || continue
		_xc_old_name="${_xc_old_item##*/}"
		[ -e "$MODDIR/run/$_xc_old_name" ] && continue
		cp -a "$_xc_old_item" "$MODDIR/run/$_xc_old_name" 2>/dev/null
	done
fi

# 识别当前管理器（Magisk / KernelSU / APatch）
_XC_MANAGER="unknown"
_XC_MANAGER_VER=""
if [ -n "$APATCH" ] || [ -d /data/adb/ap ]; then
	_XC_MANAGER="APatch"
	_XC_MANAGER_VER="$(getprop ro.apatch.version 2>/dev/null)"
elif [ -n "$KSU" ] || [ -d /data/adb/ksu ] || command -v ksud >/dev/null 2>&1; then
	_XC_MANAGER="KernelSU"
	_XC_MANAGER_VER="$(getprop ro.kernelsu.version 2>/dev/null)"
	[ -n "$_XC_MANAGER_VER" ] || _XC_MANAGER_VER="$(su -v 2>/dev/null | head -n1)"
elif [ -n "$MAGISK_VER" ] || command -v magisk >/dev/null 2>&1 || [ -d /data/adb/magisk ]; then
	_XC_MANAGER="Magisk"
	_XC_MANAGER_VER="${MAGISK_VER:-$(magisk -V 2>/dev/null)}"
fi
export _XC_MANAGER _XC_MANAGER_VER

# 初始化环境与路径
if [ -d "$MODDIR/system/bin" ]; then
	PATH="$MODDIR/system/bin:$PATH"
	export PATH
fi
XC_STAGE="install"
export XC_STAGE
XC_LOG="$MODDIR/run/install.log"
mkdir -p "$MODDIR/run" "$MODDIR/local" 2>/dev/null
export XC_LOG

# 加载公共库
if [ ! -f "$MODDIR/system/bin/xcam_common.sh" ]; then
	ui_print "错误：模块包不完整，缺少 xcam_common.sh"
	abort "模块包不完整"
fi
if ! . "$MODDIR/system/bin/xcam_common.sh" 2>/dev/null; then
	ui_print "错误：xcam_common.sh 加载失败"
	abort "库加载失败"
fi
if [ -f "$MODDIR/system/bin/xcam_apply.sh" ]; then
	. "$MODDIR/system/bin/xcam_apply.sh" 2>/dev/null
fi
xc_conf_init

# UI 输出（MIUIX 风格，简洁陈述句）
ui_print ""
ui_print "Wake up the camera $(grep -E '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2-)"
ui_print ""

# 1. 环境信息
_abi="$(getprop ro.product.cpu.abi 2>/dev/null)"
_sdk="$(getprop ro.build.version.sdk 2>/dev/null)"
_oem="$(xc_oem)"
_plat="$(xc_platform)"
_soc="$(xc_soc_series)"
_code="$(xc_device_code)"
_name="$(xc_dev_lookup "$_code" 2)"
_camv="$(xc_cam_pkg_version)"

ui_print "设备信息"
# 机型走 xc_model_display：真机上 ro.product.model 是 22041216C 这类型号，
# 用户认不出是哪台机器，marketname 才是 Redmi Note 11T Pro。
_md="$(xc_model_display 2>/dev/null)"
[ -n "$_md" ] || _md="$(getprop ro.product.model 2>/dev/null)"
ui_print "  机型：${_md:-未知机型} (${_code:-未知})"
ui_print "  平台：${_plat} / ${_soc}"
ui_print "  系统：Android ${_sdk} $(getprop ro.miui.ui.version.name 2>/dev/null)"
ui_print "  ABI：${_abi}"

if [ -n "$_camv" ]; then
	_cr="${_camv#*|}"
	ui_print "  相机：${_camv%%|*} ${_cr%%|*}"
else
	ui_print "  相机：未检测到"
fi

_sall="$(xc_sensor_all 2>/dev/null)"
_ncam="$(xc_camera_count 2>/dev/null)"
if [ -n "$_sall" ]; then
	_sn="$(printf '%s\n' "$_sall" | grep -c .)"
	ui_print "  sensor：识别出 ${_sn} 颗"
	for _s1 in $_sall; do
		ui_print "            ${_s1}"
	done
	# 摄像头数与 sensor 型号数是两件事：前者 Camera2 一定有，后者靠厂商文件。
	# 只报其中一个会让人误读成"只有一颗摄像头"，所以两个都报。
	if [ "${_ncam:-0}" -gt "$_sn" ] 2>/dev/null; then
		ui_print "  摄像头：${_ncam} 颗（Camera2 报数）"
		ui_print "            ⚠ 有 $((_ncam - _sn)) 颗的 sensor 型号未能识别"
		ui_print "              —— 厂商没在可读位置留下型号，不是摄像头不存在"
	elif [ "${_ncam:-0}" -gt 0 ] 2>/dev/null; then
		ui_print "  摄像头：${_ncam} 颗"
	fi
else
	ui_print "  sensor：型号未能识别（主摄 $(xc_sensor_guess)）"
	[ "${_ncam:-0}" -gt 0 ] 2>/dev/null && ui_print "  摄像头：${_ncam} 颗"
fi
ui_print "  管理器：${_XC_MANAGER} ${_XC_MANAGER_VER}"
ui_print ""

if [ -n "$_name" ]; then
	ui_print "已收录机型：${_name}"
else
	ui_print "未收录机型，按 ${_soc} 世代档运行"
fi
ui_print ""

if [ "$_oem" != "xiaomi" ]; then
	ui_print "提示：非小米设备，参数仅供参考"
	ui_print ""
fi

ui_print "画质可调性：$(xc_iq_capability_text "$_plat")"
if [ "$(xc_iq_capability "$_plat")" = "1" ]; then
	ui_print "  MTK 平台 tuning 参数表能读不能改，模块仅提供诊断与降开销"
fi
ui_print ""

# 2. 配置生效检测
ui_print "配置检测"
_have_dir=0
for _d in $(xc_camera_dirs); do
	_have_dir=1
	_n=$(ls -1 "$_d" 2>/dev/null | wc -l | tr -d ' ')
	if xc_can_write "$_d"; then _w="可写"; else _w="只读"; fi
	ui_print "  [${_w}] ${_d} (${_n} 文件)"
done
if [ "$_have_dir" = "0" ]; then
	ui_print "  未找到相机配置目录"
fi
ui_print ""

# 选择档位：升级时保留上次成功应用的档位。
_sel="$(cat "$MODDIR/run/state" 2>/dev/null)"
case "$_sel" in
	''|*/*|*..*|*[!A-Za-z0-9._-]*) _sel="" ;;
	*) [ -f "$MODDIR/profiles/$_sel/overrides.list" ] || _sel="" ;;
esac
if [ -z "$_sel" ]; then
	if [ -f "$MODDIR/profiles/safe-runtime/overrides.list" ]; then
		_sel="safe-runtime"
	else
		_sel="$(xc_best_profile)"
	fi
fi
ui_print "应用档位：${_sel}"

_ovf="$MODDIR/profiles/$_sel/overrides.list"
if [ -f "$_ovf" ]; then
	_nprop=0; _nfile=0; _nskip=0
	while IFS= read -r _line; do
		case "$_line" in ''|'#'*) continue ;; esac
		_line="$(printf '%s' "$_line" | tr -d '\r\n')"
		_kind="${_line%%|*}"
		case "$_kind" in
			prop) _nprop=$((_nprop + 1)) ;;
			prop-if-exists)
				_k="$(printf '%s' "$_line" | cut -d'|' -f2)"
				if [ -n "$(getprop "$_k" 2>/dev/null)" ]; then
					_nprop=$((_nprop + 1))
				else
					_nskip=$((_nskip + 1))
				fi
				;;
			file)
				_rest="${_line#*|}"; _d2="${_rest%%|*}"
				_rest="${_rest#*|}"; _g="${_rest%%|*}"
				if [ -d "$_d2" ] && ls "$_d2"/$_g >/dev/null 2>&1; then
					_nfile=$((_nfile + 1))
				else
					_nskip=$((_nskip + 1))
				fi
				;;
		esac
	done < "$_ovf"
	ui_print "  属性 ${_nprop} 条 / 配置 ${_nfile} 条 / 跳过 ${_nskip} 条"
fi
ui_print ""

_cf="$(xc_detect_conflicts 2>/dev/null | grep -cE '^module\|' 2>/dev/null)"
case "$_cf" in ''|*[!0-9]*) _cf=0 ;; esac
if [ "${_cf:-0}" -gt 0 ]; then
	ui_print "警告：检测到 ${_cf} 个冲突模块"
	ui_print ""
fi

# 3. 安装确认（默认直接继续）
# ENABLE_VOLUME_KEY_CONFIRM=true 可开启按键确认
ui_print "安装内容"
ui_print "  · 注入相机系统属性"
ui_print "  · 修改相机配置文件（只读分区走叠加挂载）"
ui_print "  · 开机自动应用档位"
ui_print "  · 不替换 HAL 库，不碰启动分区，不联网"
ui_print ""

_ENABLE_KEY_CONFIRM="${ENABLE_VOLUME_KEY_CONFIRM:-false}"
if [ "$_ENABLE_KEY_CONFIRM" = "true" ]; then
	_key=""
	if command -v volume_key >/dev/null 2>&1; then
		_vkf="/data/local/tmp/.xcam-vk.$$"
		rm -f "$_vkf" 2>/dev/null
		( volume_key > "$_vkf" 2>/dev/null ) &
		_vkpid=$!
		_i=0
		while [ "$_i" -lt 60 ]; do
			[ -s "$_vkf" ] && break
			sleep 1
			_i=$((_i + 1))
		done
		[ -s "$_vkf" ] && _key="$(cat "$_vkf" 2>/dev/null)"
		kill "$_vkpid" 2>/dev/null
		rm -f "$_vkf" 2>/dev/null
	fi
	[ -n "$_key" ] || _key="${VOLUME_KEY:-}"
	case "$_key" in
		*VOLUMEDOWN*|*volumedown*|*down*)
			ui_print "已取消安装"
			abort "用户取消"
			;;
	esac
fi

# 4. 权限设置
ui_print "设置权限"
set_perm_recursive "$MODDIR" 0 0 0755 0644 2>/dev/null || true
set_perm_recursive "$MODDIR/system/bin" 0 0 0755 0755 2>/dev/null || true
set_perm_recursive "$MODDIR/config" 0 0 0755 0644 2>/dev/null || true
set_perm_recursive "$MODDIR/profiles" 0 0 0755 0644 2>/dev/null || true
set_perm "$MODDIR/module.prop" 0 0 0644 2>/dev/null || true
set_perm "$MODDIR/diagnose.sh" 0 0 0755 2>/dev/null || true
set_perm "$MODDIR/uninstall.sh" 0 0 0755 2>/dev/null || true
set_perm "$MODDIR/action.sh" 0 0 0755 2>/dev/null || true
chmod 0755 "$MODDIR/customize.sh" "$MODDIR/service.sh" 2>/dev/null || true
chmod 0755 "$MODDIR/system/bin/"* 2>/dev/null || true
chmod 0755 "$MODDIR/system/etc/profile.d/xcam.sh" 2>/dev/null || true

# 5. 初始化运行状态并保留已有设置
ui_print "写入配置"
printf '%s' "$(date 2>/dev/null)" > "$MODDIR/run/installed.marker" 2>/dev/null
XC_CONF_APPLIED="$MODDIR/run/applied.conf"
export XC_CONF_APPLIED
[ -f "$XC_CONF_APPLIED" ] || : > "$XC_CONF_APPLIED" 2>/dev/null || abort "无法创建运行时配置"

for _xc_entry in \
	"ENABLE=true" \
	"ENABLE_PROPS=true" \
	"ENABLE_XML=true" \
	"ENABLE_LIB=false" \
	"ENABLE_VERSION_WATCH=true" \
	"ENABLE_AUTO_CHECK=true" \
	"ENABLE_FUSE=true" \
	"RISK_LEVEL=safe" \
	"FUSE_FAIL_LIMIT=3" \
	"BACKUP_KEEP=5" \
	"DEBUG=false"; do
	_xc_key="${_xc_entry%%=*}"
	_xc_value="${_xc_entry#*=}"
	if ! xc_conf_key_exists "$XC_CONF_APPLIED" "$_xc_key"; then
		xc_conf_set "$_xc_key" "$_xc_value" || abort "无法初始化配置项：$_xc_key"
	fi
done

printf '%s' "$_sel" > "$MODDIR/run/state" 2>/dev/null || abort "无法保存当前档位"
if [ "$(xc_conf ACTIVE_PROFILE '')" != "$_sel" ]; then
	xc_conf_set ACTIVE_PROFILE "$_sel" || abort "无法保存当前档位配置"
fi
command -v xc_conf_doc >/dev/null 2>&1 && xc_conf_doc
ui_print "  档位：${_sel}"
ui_print "  已有配置与备份已保留"
ui_print "  重启后自动生效"
ui_print ""
 
# 6. 命令行工具
ui_print "安装命令"
mkdir -p /data/adb/xcam/bin 2>/dev/null
if [ -d /data/adb/xcam/bin ]; then
	for _t in xcamctl xcam-iso xcam-night xcam-libs xcam-fw xcam-scan xcam-overlay xcamweb; do
		[ -f "$MODDIR/system/bin/$_t" ] && ln -sf "$MODDIR/system/bin/$_t" "/data/adb/xcam/bin/$_t" 2>/dev/null
	done
	chmod 0755 /data/adb/xcam/bin 2>/dev/null
fi
if [ -d "$MODDIR/system/etc/profile.d" ]; then
	chmod 0755 "$MODDIR/system/etc/profile.d" 2>/dev/null
	chmod 0644 "$MODDIR/system/etc/profile.d/xcam.sh" 2>/dev/null
fi
if [ -d /data/adb/xcam/bin ] && [ -e /data/adb/xcam/bin/xcamctl ]; then
	ui_print "  路径：/data/adb/xcam/bin/"
else
	ui_print "  软链未完整建立，可使用 $MODDIR/system/bin/xcamctl"
fi
ui_print ""

# 7. 装机引导：刷完面对一堆命令，没人告诉他这台机器能开什么、建议从哪档起。
# 档位有 30 个，绝大多数跟平台无关，真正的分歧只有平台这一条，这里直接把结论给出来。
ui_print "这台机器可以开什么"
_plat_txt="$(xc_iq_capability_text "$_plat")"
ui_print "  画质可调性：${_plat_txt}"

_rec="$(xc_recommend_profiles "$_plat" 2>/dev/null)"
if [ -n "$_rec" ]; then
	ui_print "  建议档位（按收益从高到低）："
	printf '%s\n' "$_rec" | while IFS='|' read -r _pn _pdesc; do
		[ -n "$_pn" ] || continue
		if [ -f "$MODDIR/profiles/$_pn/overrides.list" ]; then
			ui_print "    ${_pn}"
			ui_print "      ${_pdesc}"
		fi
	done
fi

_avoid="$(xc_avoid_profiles "$_plat" 2>/dev/null)"
if [ -n "$_avoid" ]; then
	ui_print "  这些档位不用开："
	printf '%s\n' "$_avoid" | while IFS='|' read -r _an _adesc; do
		[ -n "$_an" ] || continue
		ui_print "    ${_an}：${_adesc}"
	done
fi

ui_print "  打开方式：xcamctl apply <档位名>"
ui_print "  取消全部改动：xcamctl rollback"
ui_print "  逐项看还有什么：xcamctl check"
ui_print ""

# 8. 自检
ui_print "安装自检"
_miss=""
for _f in module.prop customize.sh service.sh uninstall.sh action.sh \
          system/bin/xcamctl system/bin/xcam_common.sh system/bin/xcam_apply.sh \
          system/etc/profile.d/xcam.sh config/xcam.conf; do
	[ -e "$MODDIR/$_f" ] || _miss="$_miss $_f"
done
if [ -n "$_miss" ]; then
	ui_print "  缺失文件："
	for _f in $_miss; do ui_print "    $_f"; done
else
	ui_print "  文件完整"
fi

_seltest="$(cat "$MODDIR/run/state" 2>/dev/null)"
if [ -n "$_seltest" ] && [ -f "$MODDIR/profiles/$_seltest/overrides.list" ]; then
	_n="$(grep -vcE "^[[:space:]]*(#|$)" "$MODDIR/profiles/$_seltest/overrides.list" 2>/dev/null | tr -d " ")"
	ui_print "  档位可读：${_seltest} (${_n} 条指令)"
else
	ui_print "  档位文件不可读"
fi

ui_print ""
ui_print "安装完成，请重启设备"
ui_print ""

