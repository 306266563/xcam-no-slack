#!/bin/sh
# ============================================================================
#  test/output-correctness.sh —— 校验用户看到的输出内容对不对
#
#  为什么需要（这是根因级的一道门）：
#    之前的门禁只断言"命令不崩、输出里出现某个关键词"。
#    所以下面这类 bug 全能溜过去，只能靠真机反馈一轮一轮暴露：
#      · 数据源用错：xcam-night 硬件规格那节走 sensor 型号，
#        联发科拿不到型号 -> 整节只剩主摄一行（而 Camera2 有 5 颗）
#      · 格式串了：多值字段被 tr -d ' ' 粘成一个数（"7.40 5.60" -> "7.405.60"）
#      · 该报的数不对：拿逻辑 ID 数跟物理 sensor 数比 -> 假警报
#
#  本测试用两台真机的完整样本，断言每一项的具体内容。
#  样本放 test/fixtures/，逻辑保持通用。
#
#  用法: sh test/output-correctness.sh [仓库根目录]
# ============================================================================

SRC="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  [ok]   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  [FAIL] %s\n' "$1"; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT INT TERM
mkdir -p "$T/mod/run" "$T/mod/config" "$T/mod/system/bin" "$T/fb"
cp "$SRC/config/"*.list "$T/mod/config/" 2>/dev/null
cp "$SRC/config/xcam.conf" "$T/mod/config/" 2>/dev/null
cp "$SRC/profiles" -r "$T/mod/" 2>/dev/null
cp "$SRC/system/bin/"* "$T/mod/system/bin/" 2>/dev/null
printf 'id=xcam_no_slack\nname=相机不摆烂\nversion=v1.0.1.1\n' > "$T/mod/module.prop"

# ---------------------------------------------------------------------------
# 场景 A：联发科（xaga）。特点：dumpsys 不含任何 sensor 型号；
#         5 个摄像头规格齐全；没有 morpho 配置。
# ---------------------------------------------------------------------------
cat > "$T/mtk.txt" <<'EOF'
0|Back|1.88999999 |5.42999983 |7.40000010 5.59999990 |4640 3472 |50 6400 |LIMITED
1|Front|2.45000005 |3.25999999 |4.69999981 3.54999995 |2304 1728 |50 800 |LIMITED
2|Back|2.40000010 |1.98000002 |2.79999995 2.09999990 |1600 1200 |50 775 |LIMITED
3|Back|2.20000005 |1.64999998 |3.66000009 2.74000001 |3264 2448 |50 2000 |LIMITED
4|Back|1.78999996 |4.71000004 |6.40000010 4.80000019 |4640 3472 |100 16000 |LIMITED
EOF

# ---------------------------------------------------------------------------
# 场景 B：高通（polaris）。特点：有 tuning 表、逻辑 ID 比物理多、有 morpho
# ---------------------------------------------------------------------------
cat > "$T/qc.txt" <<'EOF'
0|Back|1.79999995|4.21600008|5.64480019 4.23360014|4032 3024|100 3200|
1|Front|2.00000000|3.85999990|2.90303993 2.17727995|2592 1944|100 1550|
2|Back|2.40000010|5.19999981|4.03200006 3.02399993|4032 3024|100 3200|
3|Back|1.79999995|4.21600008|5.64480019 4.23360014|4032 3024|100 3200|
4|Back|1.79999995|4.21600008|5.64480019 4.23360014|4032 3024|100 3200|
EOF

# 假 getprop / dumpsys
#
# ⚠ 用假 dumpsys 而不是"替换 xc_camera_list 函数"：
#   xcam-night 会自己重新 source 公共库，函数桩会被覆盖掉 ——
#   那样测的就不是真实代码路径了（第一版就踩了这个，
#   结果是测试假失败，而真机上是好的）。
#   放假 dumpsys 让真实解析器跑，更忠实。
cat > "$T/fb/getprop" <<EOF
#!/bin/sh
case "\$1" in
  ro.product.device)   printf 'xaga\\n' ;;
  ro.board.platform)   printf 'mt6895\\n' ;;
  ro.product.model)    printf '22041216C\\n' ;;
  ro.product.brand)    printf 'Redmi\\n' ;;
  ro.build.version.sdk) printf '33\\n' ;;
  *) printf '\\n' ;;
esac
EOF
chmod +x "$T/fb/getprop"
printf '#!/bin/sh\nexit 0\n' > "$T/fb/sleep"; chmod +x "$T/fb/sleep"
PATH="$T/fb:$PATH"; export PATH

# 切换场景：写一个假 dumpsys，media.camera 返回指定 fixture
_use_fixture() {
	_f="$1"
	cat > "$T/fb/dumpsys" <<EOF
#!/bin/sh
case "\$1" in
  media.camera) cat "$_f" ;;
  *) exit 0 ;;
esac
EOF
	chmod +x "$T/fb/dumpsys"
}

# 跑一条命令（真实代码路径）
_run() {
	MODDIR="$T/mod" XC_LOG="$T/mod/run/a.log" XC_PRELUDE="${XC_PRELUDE:-}" \
	sh -c '
		. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1
		xc_conf_init
		[ -n "$XC_PRELUDE" ] && eval "$XC_PRELUDE"
		'"$*" 2>&1
}

printf '\n== 输出正确性校验（两台真机样本）==\n\n'

# ---------------------------------------------------------------------------
# A0c. 型号反推：型号读不到时必须按底尺寸给出候选
#      底尺寸 = 像素数 x 单像素尺寸，是型号的物理指纹，Camera2 一定报出来。
#      联发科不暴露型号，这条路是唯一能给出型号的办法。
# ---------------------------------------------------------------------------
if _run 'xc_sensor_by_size 7.40 5.60' | grep -q 'S5KGW1'; then
	ok "按底尺寸反推型号可用（7.40x5.60 -> S5KGW1）"
else
	bad "底尺寸反推型号失效"
fi
# MIX 2S 前置 2.90x2.18 应唯一命中 OV5675（与 tuning 表实测一致）
if _run 'xc_sensor_by_size 2.90 2.18' | grep -q 'OV5675'; then
	ok "反推结果与高通实测一致（MIX 2S 前置 OV5675）"
else
	bad "反推结果与实测不符"
fi
# 尺寸对不上时必须返回空，不能瞎给一个型号
if [ -z "$(_run 'xc_sensor_by_size 1.00 1.00')" ]; then
	ok "尺寸对不上时不编造型号"
else
	bad "尺寸对不上却给出了型号"
fi

# ---------------------------------------------------------------------------
# A0d. 物理去重：同一颗摄像头的多个逻辑 ID 只能显示一次
#      真机实测 Xiaomi 15（dada）：id 0/2/5/6 规格逐字段相同 = 同一颗主摄，
#      旧实现在硬件规格节里列了 4 条一模一样的，看着像装了 4 颗主摄。
# ---------------------------------------------------------------------------
cat > "$T/dup.txt" <<'EOF'
0|Back|1.62|6.55|9.81 7.35|4096 3072|50 3188|LEVEL_3
2|Back|1.62|6.55|9.81 7.35|4096 3072|50 3188|LEVEL_3
5|Back|1.62|6.55|9.81 7.35|4096 3072|50 3188|LEVEL_3
6|Back|1.62|6.55|9.81 7.35|4096 3072|50 3188|LEVEL_3
3|Back|2.20|2.16|5.22 3.93|4080 3072|50 3200|LEVEL_3
1|Front|2.00|2.83|4.58 3.44|3264 2448|50 800|LEVEL_3
EOF
_logical_n="$(XC_PRELUDE='xc_camera_list() { grep . "$XC_DUP"; };' XC_DUP="$T/dup.txt" _run 'xc_camera_count_logical')"
_phys_n="$(XC_PRELUDE='xc_camera_list() { grep . "$XC_DUP"; };' XC_DUP="$T/dup.txt" _run 'xc_camera_list_physical | grep -c .')"
if [ "$_logical_n" = "6" ] && [ "$_phys_n" = "3" ]; then
	ok "物理去重生效（6 个逻辑 ID -> 3 颗物理摄像头）"
else
	bad "去重不对：逻辑=$_logical_n（期望 6）物理=$_phys_n（期望 3）"
fi

# ---------------------------------------------------------------------------
# A1. xcam-night 硬件规格必须列出全部摄像头，不能只有主摄
# ---------------------------------------------------------------------------
_use_fixture "$SRC/test/fixtures/dumpsys-mtk-xaga.txt"
_out="$(_run '. "$MODDIR/system/bin/xcam-night"')"
_ncam_listed="$(printf '%s\n' "$_out" | grep -c '▶ ')"
if [ "$_ncam_listed" -ge 5 ]; then
	ok "xcam-night 列出全部 5 颗摄像头（旧实现只剩 1 颗主摄）"
else
	bad "xcam-night 只列出 $_ncam_listed 颗（应为 5）—— 数据源可能又退回 sensor 型号驱动"
	printf '%s\n' "$_out" | sed -n '1,12p' | while IFS= read -r l; do printf '         %s\n' "$l"; done
fi

# ---------------------------------------------------------------------------
# A2. 底尺寸/像素是两个数，中间空格必须保留（不能被 tr -d ' ' 粘连）
# ---------------------------------------------------------------------------
if printf '%s' "$_out" | grep -q '7\.40 5\.60'; then
	ok "底尺寸已round且保留两个数（7.40 5.60）"
else
	bad "底尺寸格式错 —— 宽高被粘在一起了"
	printf '%s\n' "$_out" | grep '底尺寸' | head -2 | while IFS= read -r l; do printf '         %s\n' "$l"; done
fi
# 小数精度：float32 原始值不能原样显示（真机反馈：f/1.88999999 像坏了）
if printf '%s' "$_out" | grep -q '1\.88999999'; then
	bad "光圈仍是 float32 原始精度（应显示 1.89）"
else
	ok "光圈已round到两位小数"
fi
if printf '%s' "$_out" | grep -q '5\.42999983'; then
	bad "焦距仍是原始精度（应显示 5.43）"
else
	ok "焦距已round"
fi
# I2C 上挂着充电 IC 等非摄像头设备。曾扫 i2c 设备名，
# 结果把 sc8561 / sc8551（南芯充电芯片）当成 sensor 报出来（真机实测）。
if printf '%s' "$_out" | grep -qiE 'sc85[0-9]{2}'; then
	bad "把充电 IC 当成 sensor 报出来了（sc85xx）"
else
	ok "未把非摄像头 I2C 设备误报为 sensor"
fi
if printf '%s' "$_out" | grep -q '4640 3472'; then
	ok "像素阵列保留两个数"
else
	bad "像素阵列格式错"
fi
# ISO 也是两值字段（下限 上限），同样不能被粘连。
# 这条是补的：只断言了底尺寸和像素，结果 ISO 的同类 bug 漏了过去。
if printf '%s' "$_out" | grep -q '50 6400'; then
	ok "ISO 范围保留两个数（50 6400）"
else
	bad "ISO 范围被粘连了（应显示 '50 6400'）"
	printf '%s\n' "$_out" | grep 'ISO' | head -2 | while IFS= read -r l; do printf '         %s\n' "$l"; done
fi
# 注：这里刻意不做"通用粘连检测"（例如扫 6 位以上连续数字）。
# 实测那样会误报：小数部分（1.88999999 -> 88999999）和机型号
# （22041216C -> 22041216）都会被当成"粘连"。
# 多值字段是有限且已知的（底尺寸/像素/ISO），逐条精确断言更可靠，
# 也不会因为小数位数变化而假失败。

# ---------------------------------------------------------------------------
# A3. 联发科上没有 morpho：不能报"N 颗 sensor 未识别"式的假警报
# ---------------------------------------------------------------------------
if printf '%s' "$_out" | grep -q '颗的 sensor 型号未能识别'; then
	bad "联发科上报了「N 颗 sensor 未识别」—— 平台不暴露型号，这是假警报"
else
	ok "联发科上不报 sensor 缺失假警报"
fi

# ---------------------------------------------------------------------------
# A4. 主摄必须按 sensor 面积判定（id 0 的底最大）
# ---------------------------------------------------------------------------
_use_fixture "$SRC/test/fixtures/dumpsys-mtk-xaga.txt"
_rm="$(_run 'xc_cam_role_map')"
if printf '%s\n' "$_rm" | grep -q '^0|主摄|'; then
	ok "联发科主摄判为 id 0（sensor 面积最大那颗）"
else
	bad "联发科主摄判错：$(printf '%s\n' "$_rm" | grep 主摄)"
fi

# ---------------------------------------------------------------------------
# B1. 高通：逻辑 ID 5 个、物理 3 颗，不能报假警报
# ---------------------------------------------------------------------------
# 把 fixture 与打桩代码先导出再调用。
#   不能写成 `VAR=x _run ...`：那样赋值只作用于 `_run` 这一条命令的词法环境，
#   而 `$( )` 在赋值生效前就已展开，子 shell 里拿到的是空值（实测踩到）。
QC="$SRC/test/fixtures/role/camera-list-mix2s.txt"
XC_QCDATA="$QC"
XC_PRELUDE='xc_camera_list() { grep -v "^#" "$XC_QCDATA" | grep .; }; xc_tuning_sensors() { printf "%s" "default primax_ov5675 semco_imx363 semco_s5k3m3"; }'
export XC_QCDATA XC_PRELUDE
_logical="$(_run 'xc_camera_count_logical')"
_physical="$(_run 'xc_camera_count')"
if [ "$_logical" = "5" ] && [ "$_physical" = "3" ]; then
	ok "高通物理/逻辑计数正确（物理 3 / 逻辑 5）"
else
	bad "计数错：逻辑='$_logical'（期望 5）物理='$_physical'（期望 3）"
fi
_sens="$(_run 'xc_sensor_all | grep -c .')"
if [ "$_sens" = "3" ]; then
	ok "高通识别 3 颗 sensor 型号（default 兜底表已剔除）"
else
	bad "高通 sensor 识别数错：$_sens（期望 3）"
fi
if _run 'xc_sensor_coverage' >/dev/null 2>&1; then
	ok "高通 sensor 覆盖完整，不报假警报"
else
	bad "高通报了假警报（3 颗 sensor / 3 颗物理摄像头，本应完整）"
fi

# ---------------------------------------------------------------------------
# B2. 高通主摄判定（真机 fixture 是权威样本）
# ---------------------------------------------------------------------------
_rmq="$(_run 'xc_cam_role_map')"
if printf '%s\n' "$_rmq" | grep -q '^0|主摄|' && printf '%s\n' "$_rmq" | grep -q '^2|长焦|'; then
	ok "高通主摄=0 / 长焦=2（真机 fixture）"
else
	bad "高通角色判定错：$(printf '%s\n' "$_rmq" | tr '\n' ' ')"
fi

# ---------------------------------------------------------------------------
# C1. sensor 型号匹配：15 个真机型号必须全中
# ---------------------------------------------------------------------------
_pat="$(MODDIR="$T/mod" sh -c '. "$MODDIR/system/bin/xcam_common.sh" >/dev/null 2>&1; xc_sensor_pattern')"
_miss=""
for m in IMX363 IMX586 S5KHM2 S5KHM6 S5KGW1 S5K3M3 S5KGD1 OV5675 OV50H OV32B GC02M1 SC201 HI846 OV02B10 IMX989; do
	printf '%s' "$m" | grep -qiE "$_pat" || _miss="$_miss $m"
done
if [ -z "$_miss" ]; then
	ok "15 个真机 sensor 型号全部匹配"
else
	bad "未匹配的型号:$_miss"
fi
# 反向：普通词不该命中
_fp=""
for w in camera sensor video4linux registry default unknown module; do
	printf '%s' "$w" | grep -qiE "$_pat" && _fp="$_fp $w"
done
if [ -z "$_fp" ]; then
	ok "普通词不误判为 sensor 型号"
else
	bad "误判为型号的词:$_fp"
fi

# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# D. 管理器输出的外观（action.sh）+ 说明的归属（xcam.conf）
#
# 真机反馈过两轮，方向刚好相反，这里把最终设计固定下来：
#   第一轮：精简过度 -> 信息量少于旧版（丢了分割线与能力说明）
#   第二轮：说明全堆在管理器里 -> 一打开满屏文字，状态反而找不到
#   最终：管理器只报状态且要短；说明放 config/xcam.conf（有注释可改）
# ---------------------------------------------------------------------------
_demo="$SRC/tools/demo-action.sh"
if [ -f "$_demo" ]; then
	_mtk_out="$(sh "$_demo" "Redmi" "22041216C" "xaga" "mt6895" 2>&1)"
	_qc_out="$(sh "$_demo" "Xiaomi" "MIX 2S" "polaris" "sdm845" 2>&1)"

	# 必须报状态
	if printf '%s' "$_mtk_out" | grep -q '状态'; then
		ok "管理器报告运行状态"
	else
		bad "管理器没报运行状态"
	fi
	if printf '%s' "$_mtk_out" | grep -q '增强'; then
		ok "管理器报告增强档状态"
	else
		bad "管理器没报增强档状态"
	fi
	if printf '%s' "$_mtk_out" | grep -q '改动'; then
		ok "管理器报告实际改动量"
	else
		bad "管理器没报改动量"
	fi
	# 必须短（说明已搬走，不该再长篇）
	_n="$(printf '%s\n' "$_mtk_out" | grep -c .)"
	if [ "$_n" -le 22 ]; then
		ok "管理器输出精简（$_n 行，说明已移到 xcam.conf）"
	else
		bad "管理器输出过长（$_n 行，应 <= 22）"
	fi
	# 芯片商品名
	if printf '%s' "$_mtk_out" | grep -q '天玑 8100'; then
		ok "管理器显示芯片商品名（天玑 8100，非 mtk-d8xxx）"
	else
		bad "管理器没显示芯片商品名"
	fi
	if printf '%s' "$_qc_out" | grep -q '骁龙 845'; then
		ok "管理器显示高通芯片名（骁龙 845）"
	else
		bad "管理器没显示高通芯片名"
	fi
	# 增强档状态位必须右对齐（同一显示列）。
	# 这条是补的：第一版做歪过 —— 列宽写死成 30，而每行左侧都比 30 宽，
	# 结果一个空格都补不上，六行状态位参差不齐。
	#
	# 判定要用显示列宽，不能用 awk index() 的字节位置 ——
	# 中英混排下同一列宽对应的字节数不同，拿字节位置比必然误报（踩过）。
	_cols="$(printf '%s\n' "$_mtk_out" | grep '〔' | while IFS= read -r _l; do
		_pre="${_l%%〔*}"
		printf '%s' "$_pre" | od -An -tu1 2>/dev/null | tr -s ' \t\n' '\n' | awk '
			$1 == "" { next }
			$1 < 128 { w += 1; next }
			$1 < 192 { next }
			$1 >= 192 { w += 2 }
			END { print w + 0 }'
	done | sort -u | grep -c .)"
	if [ "$_cols" = "1" ]; then
		ok "增强档状态位右对齐（所有行同一显示列）"
	else
		bad "增强档状态位没对齐（出现了 $_cols 个不同列位置）"
		printf '%s\n' "$_mtk_out" | grep '〔' | while IFS= read -r _l; do printf '         %s\n' "$_l"; done
	fi

	# 开关块里"（说明）"的起点也要对齐。
	# 真机截图反馈过：档位名长短不一（fast-camera 11 列、night-multiframe 16 列），
	# 只按整行补空格的话，括号起点参差不齐。
	_pcols="$(printf '%s\n' "$_mtk_out" | grep '〔' | grep '（' | while IFS= read -r _l; do
		_pre="${_l%%（*}"
		printf '%s' "$_pre" | od -An -tu1 2>/dev/null | tr -s ' \t\n' '\n' | awk '
			$1 == "" { next }
			$1 < 128 { w += 1; next }
			$1 < 192 { next }
			$1 >= 192 { w += 2 }
			END { print w + 0 }'
	done | sort -u | grep -c .)"
	if [ "$_pcols" = "1" ]; then
		ok "增强档说明括号起点对齐（同一显示列）"
	else
		bad "增强档说明括号起点未对齐（$_pcols 个不同列位置）"
	fi

	# 下一步指引不能丢
	if printf '%s' "$_mtk_out" | grep -q 'xcamctl rollback'; then
		ok "管理器给出回滚入口"
	else
		bad "管理器没给回滚入口"
	fi
else
	bad "找不到 tools/demo-action.sh"
fi

# 说明必须落在 xcam.conf 里，且讲清好处与副作用
_conf="$SRC/config/xcam.conf"
for _k in ENABLE_FAST_CAMERA ENABLE_PERF_THREAD ENABLE_PERF_THERMAL ENABLE_MTK_LIVEVIEW ENABLE_NIGHT_MULTIFRAME ENABLE_PERF_CAMERA; do
	if grep -qE "^$_k=false" "$_conf" 2>/dev/null; then
		ok "$_k 在 xcam.conf 里且默认关"
	else
		bad "$_k 不在 xcam.conf 或不是默认关"
	fi
done
if grep -q '好处' "$_conf" 2>/dev/null; then
	ok "xcam.conf 说明了开启的好处"
else
	bad "xcam.conf 没说明开启的好处"
fi
if grep -qE '代价|副作用|默认关' "$_conf" 2>/dev/null; then
	ok "xcam.conf 说明了代价/副作用"
else
	bad "xcam.conf 没说明代价/副作用"
fi
printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1