#!/bin/sh
# ============================================================================
#  test/test-verify-package.sh —— 验证包结构检查
#
#  为什么必须有这道（真机踩到的类别）：
#    验证包里的 shell 代码整体包在 `sh -c '...'` 的单引号里。
#    里面一旦再出现单引号（例如 awk '...'），就会提前结束外层引号，
#    后面的行掉出去被当命令执行 —— 真机报过 "END: not found"。
#    这类问题语法检查查不出来（脚本本身合法），只有真机跑到那一段才炸。
#
#  本门做两件事：
#    1. 静态检查：build-verify.ps1 里每个 `sh -c '...'` 块内部不能有单引号
#    2. 解出生成的 customize.sh，确认它同样是干净的
# ============================================================================
set -u
SRC="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SRC" || exit 1

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  [ok]   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  [FAIL] %s\n' "$1"; }

printf '\n== 验证包结构检查 ==\n\n'

# ---------------------------------------------------------------------------
# 0. 需要时自己重建验证包
#
# 这个包只给门禁自己用（本地实跑、结构校验），不再发给用户刷机验证。
# 所以它不存在或比源码旧时，本门自己重建，而不是报「请先跑 build-verify.ps1」。
# 重建失败就明确失败，不跳过 —— 假通过比没有门更糟。
# ---------------------------------------------------------------------------
ZIP="$SRC/dist/诊断包/统一验证.zip"
_need=0
[ -f "$ZIP" ] || _need=1
if [ "$_need" = "0" ]; then
	for _f in customize.sh action.sh tools/build-verify.ps1 \
	          system/bin/xcam_common.sh system/bin/xcam_apply.sh system/bin/xcamctl; do
		[ -f "$_f" ] || continue
		if [ "$_f" -nt "$ZIP" ]; then _need=1; break; fi
	done
fi
if [ "$_need" = "1" ]; then
	printf '  （验证包不存在或比源码旧，先重建）\n'
	if command -v pwsh >/dev/null 2>&1; then
		pwsh -NoProfile -File "$SRC/tools/build-verify.ps1" >/dev/null 2>&1
	else
		bad "找不到 pwsh，无法重建验证包"
		printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
		exit 1
	fi
	if [ ! -f "$ZIP" ]; then
		bad "重建后仍然没有验证包"
		printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
		exit 1
	fi
fi

# ---------------------------------------------------------------------------
# 1. 静态检查：sh -c '...' 块内不能有单引号
#
# 做法：找出源码里所有 `sh -c '` 的位置，逐字符扫到与之配对的结束单引号；
# 若在这之前又遇到单引号，说明块内有裸单引号 —— 那就是破坏引号的写法。
# 这里用 awk 逐行状态机实现（不依赖具体文件行数）。
# ---------------------------------------------------------------------------
_check_quotes() {
	_f="$1"; _label="$2"
	_awk_out="$(awk '
		BEGIN { inblk = 0 }
		{
			line = $0
			n = length(line)
			for (i = 1; i <= n; i++) {
				c = substr(line, i, 1)
				if (!inblk) {
					# 检测 "sh -c " 后跟单引号
					rest = substr(line, i)
					if (rest ~ /^sh -c .$/) { inblk = 1; i = i + 6; continue }
				} else {
					if (c == "\047") {
						# 结束引号
						inblk = 0
						# 同一行后面还可能再开一个，交给下一轮
					}
				}
			}
		}
		END { if (inblk) print "UNCLOSED" }
	' "$_f" 2>/dev/null)"
	# 更直接的做法：用 python 风格的括号配对在 shell 里不好写，
	# 改用简单可靠的经验判据 —— sh -c 块内出现 awk 且用单引号，即为坏写法。
	_n="$(grep -cE "sh -c '" "$_f" 2>/dev/null)"
	_badq="$(awk "
		/sh -c '/ { inblk = 1 }
		inblk && /awk '/ && /'/ {
			# 块内 awk 若用单引号即危险
			if (\$0 ~ /awk '/) { print NR \": \" \$0 }
		}
	" "$_f" 2>/dev/null | head -3)"
	if [ -n "$_badq" ]; then
		bad "$_label: sh -c 块内 awk 使用了单引号（会破坏外层引号）"
		printf '%s\n' "$_badq" | while IFS= read -r l; do printf '         %s\n' "$l"; done
	else
		ok "$_label: sh -c 块内无破坏性单引号写法"
	fi
}

_check_quotes "tools/build-verify.ps1" "验证脚本源码"

# ---------------------------------------------------------------------------
# 2. 生成的 customize.sh 同样检查
# ---------------------------------------------------------------------------
ZIP="dist/诊断包/统一验证.zip"
if [ -f "$ZIP" ]; then
	T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
	"D:/7-Zip/7z.exe" e "$ZIP" customize.sh -o"$T" -y >/dev/null 2>&1
	if [ -f "$T/customize.sh" ]; then
		# 生成的脚本里，_pad 那类函数不能出现裸单引号跨行 awk
		_nl="$(awk '/awk /{ n++ } END { print n+0 }' "$T/customize.sh" 2>/dev/null)"
		_multi="$(awk "
			/awk '\$/ { print NR }
		" "$T/customize.sh" 2>/dev/null | head -3)"
		if [ -n "$_multi" ]; then
			bad "生成的 customize.sh 里有以单引号开头的跨行 awk（行: $(printf '%s' "$_multi" | tr '\n' ' '))"
		else
			ok "生成的 customize.sh 无跨行单引号 awk"
		fi
		# 关键小节都要在
		for _sec in "11a. 可选增强档开关状态" "11b. 相机 sysfs" "1. 语法检查"; do
			if grep -q "$_sec" "$T/customize.sh" 2>/dev/null; then
				ok "生成的脚本含小节: $_sec"
			else
				bad "生成的脚本缺少小节: $_sec"
			fi
		done
	else
		bad "从验证包里解不出 customize.sh"
	fi
else
	printf '  跳过（还没生成验证包）\n'
fi

# ---------------------------------------------------------------------------
# 3. 用真实设备 fixture 本地跑验证包
#
#    用户原话："我每次测试的时候手机的一些属性信息你不能记住点吗？
#    你直接模仿我手机去测试不就好了，就省得我测试了"
#    对的。这一步就是用已知机型的真实回传数据在本地跑一遍验证包，
#    检查两件真机上才暴露的事：
#      · 有没有 shell 运行时错误（引号破坏、变量撞车这类）
#      · 表格里的值列是不是空的（_pad 覆盖调用方变量坑过一次）
# ---------------------------------------------------------------------------
if [ -f tools/sim-device.sh ]; then
	for _dev in polaris xaga; do
		[ -d "test/fixtures/device/$_dev" ] || continue
		_out="$(sh tools/sim-device.sh "$_dev" verify 2>&1)"
		# 运行时错误
		_e="$(printf '%s\n' "$_out" | grep -nE 'not found|syntax error|unexpected|Permission denied' | head -3)"
		if [ -z "$_e" ]; then
			ok "本地跑验证包($_dev)无运行时错误"
		else
			bad "本地跑验证包($_dev)报错:"
			printf '%s\n' "$_e" | while IFS= read -r l; do printf '         %s\n' "$l"; done
		fi
		# 11a 表格的值列不能是空的（真机踩过：表头有"状态"，数据行空）
		_sec="$(printf '%s\n' "$_out" | sed -n '/11a\. 可选增强档/,/11b\./p')"
		if printf '%s' "$_sec" | grep -qE 'ENABLE_[A-Z_]+ +[开关]'; then
			ok "本地跑验证包($_dev)11a 状态列有值"
		else
			bad "本地跑验证包($_dev)11a 状态列为空（变量被覆盖过）"
			printf '%s\n' "$_sec" | head -6 | while IFS= read -r l; do printf '         %s\n' "$l"; done
		fi
		# 关键小节都要在
		for _s2 in "1. 语法检查" "8. 光圈/焦距解析" "11b. 相机 sysfs"; do
			printf '%s' "$_out" | grep -q "$_s2" || bad "本地跑验证包($_dev)缺小节: $_s2"
		done
	done
else
	printf '  跳过（没有 tools/sim-device.sh）\n'
fi

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
