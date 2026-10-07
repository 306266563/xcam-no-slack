# ---------------------------------------------------------------------------
# identify —— 显式执行一次「机型 / 相机版本 / 芯片」探测
#
# 与 status 的区别：
#   status 读的是运行状态快照；identify 是**当场重新探测一遍**并带时间戳，
#   适合"我改了什么，想立刻重新看一眼"的场景。
#
# 芯片信息分三层输出，因为这三层含义不同、不能混为一谈：
#   chip_platform  ro.board.platform（如 sm8750 / mt6895）—— 用于匹配世代档
#   chip_soc       世代标签（如 qcom-8elite）—— 本模块的档位粒度
#   chip_vendor    厂商（qcom / mtk / exynos）—— 决定"能不能改画质"
# ---------------------------------------------------------------------------
cmd_identify() {
	printf '@XRUN\tidentify\n'
	kv detect_time "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
	if [ -x "$XCAMD" ]; then kv detect_engine "rust"; else kv detect_engine "shell"; fi

	# --- 机型 ---
	kv device_brand "$(getprop ro.product.brand 2>/dev/null)"
	kv device_model "$(getprop ro.product.model 2>/dev/null)"
	_code="$(xc_device_code)"
	kv device_code "$_code"
	kv device_name "$(xc_dev_lookup "$_code" 2)"

	# --- 芯片（三层）---
	kv chip_platform "$(getprop ro.board.platform 2>/dev/null)"
	kv chip_hardware "$(getprop ro.hardware 2>/dev/null)"
	kv chip_soc "$(xc_soc_series)"
	kv chip_vendor "$(xc_platform)"
	kv chip_tier "$(xc_device_tier)"
	kv chip_arch "$(getprop ro.product.cpu.abi 2>/dev/null)"

	# --- 相机版本（当场重新取一次，而不是读缓存）---
	_camv="$(xc_cam_pkg_version)"
	if [ -n "$_camv" ]; then
		_cr="${_camv#*|}"
		kv camera_found "1"
		kv camera_pkg "${_camv%%|*}"
		kv camera_version "${_cr%%|*}"
		kv camera_version_code "${_cr#*|}"
	else
		kv camera_found "0"
	fi
	kv camera_sensor "$(xc_sensor_guess)"
	kv camera_hal "$(xc_cam_hal_sig)"

	# --- 系统 ---
	kv sys_android "$(getprop ro.build.version.release 2>/dev/null)"
	kv sys_sdk "$(getprop ro.build.version.sdk 2>/dev/null)"
	kv sys_miui "$(getprop ro.miui.ui.version.name 2>/dev/null)"

	# --- 结论：这台机器能做什么 ---
	kv verdict_platform "$(xc_iq_capability_text "$(xc_platform)")"
	if [ -n "$(xc_dev_lookup "$_code" 2)" ]; then
		kv verdict_supported "1"
	else
		kv verdict_supported "0"
	fi
	_caps="$(xc_camera2_caps)"
	kv verdict_c2level "$(printf '%s' "$_caps" | sed -n 's/^level=\([^;]*\).*/\1/p')"
	kv verdict_raw "$(printf '%s' "$_caps" | sed -n 's/.*raw=\([^;]*\).*/\1/p')"

	ok "检测完成"
}

