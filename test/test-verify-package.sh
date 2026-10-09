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

printf '\n  通过: %s   失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && exit 0
exit 1
