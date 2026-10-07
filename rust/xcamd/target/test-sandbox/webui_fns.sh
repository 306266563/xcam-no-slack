# ---------------------------------------------------------------------------
# 检测提示引擎
#
# 为什么需要：检测结果里最容易被误读的是"这台机器到底值不值得调"。
# 用户看到"检测完成"往往会直接去点档位，但：
#   · 联发科机型上改文件参数**根本不可能生效**（dwp 参数表闭源）
#   · 新旗舰（8 Gen3 / 8 至尊版）厂商默认已很激进，改差比改好容易
#   · 845 那代键少，不先扫描就会写一堆不存在的键
# 这几种情况下"什么都不做"反而是最优解。所以检测后必须给出针对性提示，
# 而不是让用户自己去猜。
#
# 输出：hint_level(hint 级别) + hint:<n>:text（多条提示）
# ---------------------------------------------------------------------------
cmd_detect_hints() {
	printf '@XRUN\tidentify\n'
	_code="$(xc_device_code)"
	_vendor="$(xc_platform)"
	_soc="$(xc_soc_series)"
	_iq="$(xc_iq_capability "$_vendor")"
	_name="$(xc_dev_lookup "$_code" 2)"

	# 先看有没有系统相机 —— 这是最常见也最致命的"改了半天没效果"原因
	_camv="$(xc_cam_pkg_version)"
	if [ -z "$_camv" ]; then
		kv hint_level "error"
		kv "hint:0:text" "未找到系统相机。第三方相机（含 GCam）拿不到厂商的降噪与色彩处理链，出图天生更灰更脏 —— 这种情况下调本模块的参数没有意义。请先装回厂商相机。"
		ok "提示生成完成"
		return 0
	fi

	# 平台能力：这一条决定后面所有建议
	case "$_iq" in
		1)
			kv hint_level "warn"
			kv "hint:0:text" "本机是${_soc}（联发科）。相机 tuning 参数表是闭源二进制（dwp），没有公开覆盖机制，所以**减少噪点、改善泛白在这台机器上做不到**。这不是配置问题。模块在这里的价值是：诊断留证、相机版本监控、少一点 HAL 日志开销。"
			kv "hint:1:text" "真正可能改善出片的做法：① 用厂商相机；② 专业模式手动压 ISO + 延长快门（物理上唯一有效的降噪手段）；③ 九合一机型别开全像素模式（单像素进光量下降会让暗光噪点变差）。"
			;;
		0)
			# 高通：按世代给"收益预期"，这是最实用的分流
			case "$_soc" in
				qcom-870|qcom-865)
					kv hint_level "ok"
					kv "hint:0:text" "本机是${_soc} —— **这是收益最大的世代**：CamX 机制完整、性能余量足。值得认真按档位逐项验证。"
					kv "hint:1:text" "建议顺序：先 xcamctl scan keys 确认真实键名 → 应用当前档位 → 一次只放开一条激进项 → 用 xcam-iso 固定 ISO 做前后对比。"
					;;
				qcom-845)
					kv hint_level "ok"
					kv "hint:0:text" "本机是骁龙845（早期 CamX）。**能改，但可用键比后期世代少** —— 很多在新平台上通用的键在这里根本不存在。"
					kv "hint:1:text" "所以务必先跑 xcamctl scan keys：写了不存在的键不会报错，只会静默失效，你会以为已经调过了。"
					;;
				qcom-855|qcom-888|qcom-8gen1)
					kv hint_level "ok"
					kv "hint:0:text" "本机是${_soc}。CamX 支持完整，参数可调性中等偏好。"
					kv "hint:1:text" "注意骁龙888那代发热明显，厂商在功耗与画质间取舍更激进；改多帧相关参数时留意机身温度与掉帧。"
					;;
				qcom-8gen2|qcom-8gen3|qcom-8elite)
					kv hint_level "warn"
					kv "hint:0:text" "本机是${_soc} —— **收益空间最小的世代**。厂商默认策略已经很激进（多帧降噪 / HDR / 夜景合成默认全开且帧数充足），大底进光量也足，噪点不是主要矛盾。"
					kv "hint:1:text" "这一代**改差比改好容易**。建议不要盲改参数，把这台机器上的重点放在留证：xcamctl sig 记录相机版本与 HAL 指纹，cloud diff 看厂商有没有通过云控改过拍照策略。"
					;;
				*)
					kv hint_level "ok"
					kv "hint:0:text" "未识别的世代（${_soc}）。会按相机平台应用通用安全项，不做针对性改动。"
					;;
			esac
			;;
		*)
			kv hint_level "warn"
			kv "hint:0:text" "平台未识别，模块只会应用通用安全项。建议先跑 xcamctl dump 看本机真实的相机属性与目录。"
			;;
	esac

	# 是否在注册表里
	if [ -z "$_name" ]; then
		kv "hint:2:text" "这台设备的代号（${_code}）不在内置注册表中，会退到按世代档工作 —— 功能不受影响，只是少了机型专属参数。想补齐可以在 profiles/device-${_code}/ 里自己建一个档。"
	fi

	# 分区可写性提醒：决定 file| 补丁走哪条路
	_ro=0
	for _d in /vendor/etc/camera /odm/etc/camera; do
		[ -d "$_d" ] || continue
		if ! xc_can_write "$_d"; then _ro=1; fi
	done
	if [ "$_ro" = "1" ]; then
		kv "hint:3:text" "相机配置目录是只读的（现代 Android 的常态）。file| 类参数需要先生成配置叠加层（xcamctl overlay build）并重启一次才生效；prop| 属性类参数不受影响，立即生效。"
	fi

	# 冲突提醒
	_cfn="$(xc_detect_conflicts | grep -cE '^(module|prop)\|' 2>/dev/null)"
	if [ "${_cfn:-0}" -gt 0 ]; then
		kv "hint:4:text" "检测到 ${_cfn} 处潜在冲突（其他相机模块或第三方改动的属性）。跑 xcamctl check 看详情 —— 两个模块写同一批文件时结果不可预期，建议只保留一个。"
	fi

	ok "提示生成完成"
}

# ---------------------------------------------------------------------------
# 支持矩阵：哪些世代收益大、哪些小
#
# 这张表是"我该不该在这台机器上花时间"的直接答案。
# 数据源是注册表与世代档清单，不另维护一份（避免漂移）。
# ---------------------------------------------------------------------------
cmd_matrix() {
	printf '@XRUN\tmatrix\n'
	# 格式：soc|平台|机型举例|收益等级|说明
	for _row in \
		"soc-qcom-870|sm8250|K40 / POCO F3 / Mi 10S / Mi 10 / K30 Pro|high|CamX 成熟 + 性能余量足，参数可玩性最好，认真调有实际收益" \
		"soc-qcom-845|sdm845|MIX 2S / Mi 8 / Mi 8 SE / MIX 3 / POCO F1|medium|早期 CamX，可用键较少；改前必须先扫描确认键名存在" \
		"soc-qcom-855|sm8150|Mi 9 / Mi 9 SE / K20 Pro / MIX 3 5G|medium|CamX 支持开始完整，可调性中等偏好" \
		"soc-qcom-888|sm8350|Mi 11 / Mi 11 Ultra / K40 Pro / Mi 11 Lite|medium|该代发热明显，厂商功耗与画质取舍更激进，注意温度与掉帧" \
		"soc-qcom-8gen1|sm8450|Xiaomi 12 / 12 Pro / 12X / K50 Gaming|medium|控制面变复杂，厂商默认开始偏直出好看，盲改易破坏平衡" \
		"soc-qcom-8gen2|sm8550|Xiaomi 13 / 13 Pro / K60 Pro|low|大底 + 厂商激进默认策略，改动收益递减" \
		"soc-qcom-8gen3|sm8650|Xiaomi 14 / 14 Pro / K70 / K70 Pro|low|默认策略已成熟，**改差比改好容易**" \
		"soc-qcom-8elite|sm8750|Xiaomi 15 / 15 Pro / K80 Pro|low|多帧/HDR 默认全开且帧数足，可提升空间最小；重点应放在留证" \
		"soc-mtk-d8100|mt6895|Redmi Note 11T Pro / K50i|none|联发科链，dwp 参数表闭源 —— **画质参数改不了**，只能做诊断与属性" \
	; do
		_soc="${_row%%|*}"; _rest="${_row#*|}"
		_plat="${_rest%%|*}"; _rest="${_rest#*|}"
		_models="${_rest%%|*}"; _rest="${_rest#*|}"
		_gain="${_rest%%|*}"; _note="${_rest#*|}"
		kv "mx:$_soc:plat"   "$_plat"
		kv "mx:$_soc:models" "$_models"
		kv "mx:$_soc:gain"   "$_gain"
		kv "mx:$_soc:note"   "$_note"
	done
	# 本机命中的世代（前端可高亮）
	kv current_soc "$(xc_soc_series)"
	kv current_platform "$(xc_platform)"
	kv current_code "$(xc_device_code)"
	ok "支持矩阵读取完成"
}

# ---------------------------------------------------------------------------
# 风险确认状态
#
# 为什么要有：本模块会修改系统分区的文件、注入系统属性，属于对系统组件的
# 改写。首次启用前必须让用户明确知道这一点并自己确认 —— 而不是默认就打开、
# 出了问题才来问。做了确认之后记一个标记，之后不再反复打扰。
# ---------------------------------------------------------------------------
cmd_consent() {
	printf '@XRUN\tconsent\n'
	# 只接受 true，避免前端传别的值把标记写坏
	if [ "$1" = "accept" ]; then
		xc_conf_set CONSENT_ACCEPTED true
		xc_conf_set CONSENT_AT "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
		kv consent "accepted"
		kv consent_at "$(xc_conf CONSENT_AT '')"
		ok "已记录确认"
		return 0
	fi
	if [ "$(xc_conf CONSENT_ACCEPTED false)" = "true" ]; then
		kv consent "accepted"
	else
		kv consent "pending"
	fi
	kv consent_at "$(xc_conf CONSENT_AT '')"
	ok "确认状态读取完成"
}

