# ---------------------------------------------------------------------------
# logs —— 抓取日志与诊断信息，打包放到 Download 目录
#
# 设计要点：
#   1. **优先 zip，退化成单文件**。Android 上不一定有 zip 命令，
#      所以要能拼成一个纯文本文件（照样能看，只是不便于分文件）。
#   2. **写之前先确认目标目录可写**，写不进去就换备选路径，
#      并把实际路径回给前端（不能只报"失败"）。
#   3. **绝不抓取凭据内容**。云端凭据文件只记录"存在与否"，
#      不把内容写进日志包 —— 否则用户一发日志就等于泄露凭据。
# ---------------------------------------------------------------------------
cmd_logs() {
	printf '@XRUN\tlogs\n'
	_ts="$(date '+%Y%m%d-%H%M%S' 2>/dev/null)"

	# --- 选可写的目标目录（优先 Download，符合用户预期）---
	_dest=""
	for _d in /sdcard/Download /storage/emulated/0/Download /sdcard /data/local/tmp; do
		[ -d "$_d" ] || continue
		_t="$_d/.xcam-wtest.$$"
		if ( : > "$_t" ) 2>/dev/null; then
			rm -f "$_t" 2>/dev/null
			_dest="$_d"
			break
		fi
	done
	if [ -z "$_dest" ]; then
		kv result "failed"
		kv error "找不到可写目录（试过 Download / sdcard / data/local/tmp）"
		err "抓取失败：没有可写目录"
		return 1
	fi
	kv dest_dir "$_dest"

	# --- 收集内容到临时目录 ---
	_tmp="/data/local/tmp/xcam-logs.$$"
	rm -rf "$_tmp" 2>/dev/null
	mkdir -p "$_tmp" 2>/dev/null || { kv result "failed"; kv error "无法创建临时目录"; err "抓取失败"; return 1; }

	# 1) 模块信息
	{
		printf '模块信息\n生成时间: %s\n\n' "$(date 2>/dev/null)"
		if [ -f "$MODDIR/module.prop" ]; then
			cat "$MODDIR/module.prop"
		else
			printf '(module.prop 缺失)\n'
		fi
		printf '\n安装路径: %s\n' "$MODDIR"
		printf '目录可写: %s\n' "$(xc_can_write "$MODDIR" && printf yes || printf no)"
	} > "$_tmp/01-module.txt" 2>&1

	# 2) 设备与系统
	{
		printf '设备事实\n\n'
		for _k in ro.product.brand ro.product.model ro.product.device ro.board.platform \
		          ro.hardware ro.product.cpu.abi ro.build.version.release \
		          ro.build.version.sdk ro.miui.ui.version.name; do
			printf '%-34s = %s\n' "$_k" "$(getprop "$_k" 2>/dev/null)"
		done
		printf '\n本模块识别: 代号=%s 平台=%s 世代=%s 厂商=%s\n' \
			"$(xc_device_code)" "$(xc_platform)" "$(xc_soc_series)" "$(xc_iq_capability_text "$(xc_platform)")"
	} > "$_tmp/02-device.txt" 2>&1

	# 3) 配置开关与状态
	{
		printf '运行时配置\n\n'
		printf '--- config/xcam.conf ---\n'
		grep -vE '^\s*#' "$MODDIR/config/xcam.conf" 2>/dev/null | grep -v '^$'
		printf '\n--- run/applied.conf ---\n'
		cat "$MODDIR/run/applied.conf" 2>/dev/null || printf '(无)\n'
		printf '\n--- run/state ---\n'
		cat "$MODDIR/run/state" 2>/dev/null || printf '(无)\n'
		printf '\n--- 已注入属性记账 ---\n'
		cat "$MODDIR/run/applied_props.txt" 2>/dev/null || printf '(无)\n'
		printf '\n--- 熔断计数 ---\n'
		cat "$MODDIR/run/fuse.count" 2>/dev/null || printf '0\n'
	} > "$_tmp/03-config.txt" 2>&1

	# 4) 模块日志
	{
		printf '模块日志尾部 500 行\n\n'
		tail -n 500 "$MODDIR/run/xcam.log" 2>/dev/null || printf '(无日志文件)\n'
	} > "$_tmp/04-xcam.log" 2>&1

	# 5) 相机属性快照
	{
		printf '相机相关属性\n\n'
		getprop 2>/dev/null | grep -iE 'camera|camx|chi|isp|mtk' | sort
	} > "$_tmp/05-camera-props.txt" 2>&1

	# 6) 相机配置目录清单
	{
		printf '相机配置目录与文件指纹\n\n'
		for _d in /vendor/etc/camera /odm/etc/camera /system/etc/camera; do
			[ -d "$_d" ] || continue
			printf '\n[%s]  挂载=%s  可写=%s\n' "$_d" "$(xc_mount_opts "$_d")" \
				"$(xc_can_write "$_d" && printf yes || printf no)"
			for _f in "$_d"/*; do
				[ -f "$_f" ] || continue
				printf '  %-52s %8s  %s\n' "$(basename "$_f")" \
					"$(wc -c < "$_f" 2>/dev/null | tr -d ' ')" "$(xc_sha256 "$_f" | cut -c1-12)"
			done
		done
	} > "$_tmp/06-camera-files.txt" 2>&1

	# 7) 诊断（xcamctl diag 会生成到 /sdcard，这里把内容并进来）
	if [ -f "$MODDIR/system/bin/xcamctl" ]; then
		MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamctl" dump > "$_tmp/07-dump.txt" 2>&1
	fi

	# 8) 自检结果
	if [ -f "$MODDIR/system/bin/xcamweb" ]; then
		MODDIR="$MODDIR" sh "$MODDIR/system/bin/xcamweb" selftest > "$_tmp/08-selftest.txt" 2>&1
	fi

	# 9) 冲突与叠加层状态
	{
		printf '冲突检测\n\n'
		xc_detect_conflicts 2>/dev/null || printf '(无结果)\n'
		printf '\n配置叠加层\n\n'
		if [ -d "$MODDIR/system/vendor" ]; then
			find "$MODDIR/system/vendor" -type f 2>/dev/null | while IFS= read -r _f; do
				printf '  %s\n' "${_f#$MODDIR/system/vendor}"
			done
			printf '状态: %s\n' "$(xc_overlay_state 2>/dev/null)"
		else
			printf '(未生成叠加层)\n'
		fi
		printf '\n云端凭据文件: '
		if [ -f "$MODDIR/run/cloud/credential.txt" ]; then
			printf '存在（内容不纳入日志包，避免泄露凭据）\n'
		else
			printf '不存在\n'
		fi
	} > "$_tmp/09-conflicts.txt" 2>&1

	# 10) logcat 里的模块日志与相机错误（尽力而为，拿不到就跳过）
	if command -v logcat >/dev/null 2>&1; then
		logcat -d -t 400 -s XCam 2>/dev/null > "$_tmp/10-logcat-xcam.txt"
		logcat -d -t 300 2>/dev/null | grep -iE 'camera|CamX|CHI|mtkcam' | tail -n 300 \
			> "$_tmp/11-logcat-camera.txt" 2>/dev/null
	fi

	# --- 打包：优先 zip，退化成单文件 ---
	_n=$(ls -1 "$_tmp" 2>/dev/null | wc -l | tr -d ' ')
	_out=""
	_fmt=""
	if command -v zip >/dev/null 2>&1; then
		_out="$_dest/xcam-log-$_ts.zip"
		( cd "$_tmp" && zip -qr9 "$_out" . ) 2>/dev/null
		if [ -f "$_out" ]; then
			_fmt="zip"
		else
			_out=""
		fi
	fi
	if [ -z "$_out" ]; then
		# 退化：拼成一个纯文本文件
		_out="$_dest/xcam-log-$_ts.txt"
		{
			printf 'XCam 日志包（单文件模式 —— 本机没有 zip 命令）\n'
			printf '生成时间: %s\n' "$(date 2>/dev/null)"
			printf '=' | head -c 70; printf '\n'
			for _f in "$_tmp"/*; do
				[ -f "$_f" ] || continue
				printf '\n\n########## %s ##########\n\n' "$(basename "$_f")"
				cat "$_f" 2>/dev/null
			done
		} > "$_out" 2>/dev/null
		_fmt="txt"
	fi

	rm -rf "$_tmp" 2>/dev/null

	if [ -f "$_out" ]; then
		kv result "ok"
		kv format "$_fmt"
		kv path "$_out"
		kv size "$(wc -c < "$_out" 2>/dev/null | tr -d ' ')"
		kv files "$_n"
		ok "日志已生成: $_out"
	else
		kv result "failed"
		kv error "打包失败（目标目录 $_dest）"
		err "抓取失败"
		return 1
	fi
}

