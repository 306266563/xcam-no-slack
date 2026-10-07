# ---------------------------------------------------------------------------
# selftest —— 设备侧自检
#
# 作用：当 WebUI 显示"无法与后端通信 / 无法读取状态"时，
# 需要能区分三种完全不同的原因：
#   1. 脚本没有执行权限（装了但跑不起来）
#   2. 脚本能跑但缺依赖文件（模块安装不完整）
#   3. 脚本正常、是 WebView 桥接的问题（那就是前端的事）
# 这个命令把答案直接给出来，附上可复制的修复命令。
# ---------------------------------------------------------------------------
cmd_selftest() {
	printf '@XRUN\tselftest\n'
	kv self_time "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
	kv self_moddir "$MODDIR"

	# 1) 模块目录与关键文件
	if [ -d "$MODDIR" ]; then kv self_moddir_exists "1"; else kv self_moddir_exists "0"; fi
	_missing=""
	for _f in module.prop customize.sh service.sh \
	          system/bin/xcamctl system/bin/xcamweb system/bin/xcam_common.sh \
	          system/bin/xcam_apply.sh config/xcam.conf; do
		[ -e "$MODDIR/$_f" ] || _missing="$_missing $_f"
	done
	if [ -z "$_missing" ]; then
		kv self_files "ok"
	else
		kv self_files "missing:$_missing"
	fi
	# 档位是否挂上
	_nprof=$(ls -1 "$MODDIR/profiles" 2>/dev/null | wc -l | tr -d ' ')
	kv self_profiles "${_nprof:-0}"

	# 2) 执行权限（这是"装了但没反应"最常见的原因）
	_x_ok=1
	_x_bad=""
	for _f in system/bin/xcamctl system/bin/xcamweb system/bin/xcam-scan \
	          system/bin/xcam-overlay service.sh customize.sh; do
		_p="$MODDIR/$_f"
		[ -e "$_p" ] || continue
		if [ ! -x "$_p" ]; then _x_ok=0; _x_bad="$_x_bad $_f"; fi
	done
	if [ "$_x_ok" = "1" ]; then
		kv self_exec_perm "ok"
	else
		kv self_exec_perm "bad:$_x_bad"
	fi

	# 3) 基础命令是否可用
	_cmds=""
	for _c in getprop resetprop dumpsys sha256sum curl wget; do
		if command -v "$_c" >/dev/null 2>&1; then _cmds="$_cmds $_c:yes"; else _cmds="$_cmds $_c:no"; fi
	done
	kv self_commands "$_cmds"

	# 4) 库函数是否真能加载（脚本语法/依赖问题会在这里暴露）
	if ( . "$MODDIR/system/bin/xcam_common.sh" ) 2>/dev/null; then
		kv self_load_common "ok"
	else
		kv self_load_common "fail"
	fi
	if ( . "$MODDIR/system/bin/xcam_apply.sh" ) 2>/dev/null; then
		kv self_load_apply "ok"
	else
		kv self_load_apply "fail"
	fi

	# 5) 关键函数是否存在（缺函数会让后续命令静默失败）
	_missing_fn=""
	for _fn in xc_conf xc_device_code xc_platform xc_soc_series xc_cam_pkg_version \
	           xc_dev_lookup xc_can_write xc_patch_override xc_best_profile xc_apply_profile; do
		if ! command -v "$_fn" >/dev/null 2>&1; then _missing_fn="$_missing_fn $_fn"; fi
	done
	if [ -z "$_missing_fn" ]; then
		kv self_functions "ok"
	else
		kv self_functions "missing:$_missing_fn"
	fi

	# 6) Rust 核心是否可用（可选，不影响 shell 路径）
	if [ -f "$MODDIR/system/bin/xcamd" ]; then
		if [ -x "$MODDIR/system/bin/xcamd" ]; then
			_v="$("$MODDIR/system/bin/xcamd" --version 2>/dev/null)"
			case "$_v" in
				xcamd\ *) kv self_core "ok:$_v" ;;
				*)        kv self_core "not-executable" ;;
			esac
		else
			kv self_core "no-exec-perm"
		fi
	else
		kv self_core "absent"
	fi

	kv self_abi "$(getprop ro.product.cpu.abi 2>/dev/null)"

	# 7) 结论与修复建议
	_issues=0
	[ "$(xc_conf ENABLE true)" = "true" ] || _issues=$((_issues + 0))
	if [ -n "$_missing" ]; then _issues=$((_issues + 1)); fi
	if [ "$_x_ok" = "0" ]; then _issues=$((_issues + 1)); fi
	if [ -n "$_missing_fn" ]; then _issues=$((_issues + 1)); fi

	if [ "$_issues" -eq 0 ]; then
		kv self_verdict "ok"
		kv self_advice "设备侧一切正常。若 WebUI 仍读不到状态，问题在 WebView 桥接（点界面上的「WebUI 诊断」看探测结果），命令行不受影响。"
	else
		kv self_verdict "issues"
		_adv=""
		if [ -n "$_missing" ]; then _adv="${_adv}文件缺失，模块安装不完整，建议重新刷入；"; fi
		if [ "$_x_ok" = "0" ]; then _adv="${_adv}执行权限缺失，可在终端执行：chmod -R 0755 $MODDIR/system/bin；"; fi
		if [ -n "$_missing_fn" ]; then _adv="${_adv}库函数缺失，说明 xcam_common.sh / xcam_apply.sh 未正确加载；"; fi
		kv self_advice "$_adv"
	fi

	ok "自检完成"
}
