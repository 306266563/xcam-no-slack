#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
函数嵌套检查 —— 抓「函数定义被吞进另一个函数」这类 bug

为什么需要这个检查：
    实测踩过一次很隐蔽的坑：xcam-night 里 night_prop_patterns() 少了闭合的 }，
    导致后面 night_morpho_find / night_morpho_rows / night_morpho_verdict
    **全部被嵌进它里面**。后果：
      · 这些函数只有在 night_prop_patterns 被调用时才定义
      · 而它是在 $( ) 里调用的 -> 子 shell -> 定义全丢
      · 表现为 "command not found"，然后静默返回空
      · 排查了好几轮，因为看不出「找不到 morpho 配置」和「少一个花括号」有关

    **最要命的是 sh -n 查不出来** —— 整体括号是平衡的，语法完全合法。
    我手写的括号检查器也不可靠（多行引号、here-doc 处理不好）。

本检查的做法：
    逐行追踪花括号深度，正确处理单引号/双引号/反引号/here-doc。
    若某个 `name() {` 出现时深度 != 0，说明它被别的函数/块吞了 -> 报错。
    若某个独立 } 让深度变负 -> 报错。

用法: python check-nesting.py <文件> [<文件> ...]
退出码: 0 = 全部正常, 1 = 有问题
"""
import re
import sys


def check(path):
    try:
        text = open(path, encoding="utf-8", errors="replace").read()
    except Exception as e:
        return ["无法读取: %s" % e]

    lines = text.split("\n")
    depth = 0
    here = None
    sq = dq = bt = False
    in_awk = False
    problems = []
    fn_re = re.compile(r"^\s*[A-Za-z_][A-Za-z0-9_]*\(\)\s*\{")
    close_re = re.compile(r"^\s*\}\s*$")
    awk_start_re = re.compile(r"\bawk\b[^\n]*?'\s*$")
    awk_end_re = re.compile(r"^\s*'")

    def _match_end(s, i, opening, closing):
        """从开括号 s[i] 开始配对，返回闭括号下标；配不到返回 -1。

        只数括号、并按引号屏蔽括号。**不维护状态** ——
        找不到（例如引号跨行）就直接说找不到，交给上层决定怎么办。
        """
        n = len(s)
        lvl = 1
        i += 1
        while i < n:
            ch = s[i]
            if ch == "\\":
                i += 2
                continue
            if ch == "'" or ch == '"' or ch == "`":
                j = i + 1
                while j < n and s[j] != ch:
                    if ch == '"' and s[j] == "\\":
                        j += 1
                    j += 1
                if j >= n:
                    return -1          # 引号未在本行闭合 -> 无法可靠配对
                i = j + 1
                continue
            if ch == opening:
                lvl += 1
            elif ch == closing:
                lvl -= 1
                if lvl == 0:
                    return i
            i += 1
        return -1

    def skip_param(s, i):
        """从 s[i] == '$' 处开始，跳过整个 ${...} / $( ) / $name，返回新下标。

        为什么必须单独处理（这是本检查器第一类误报的根因）：
          `${var}` 和 `$(cmd)` 里的括号**不是** shell 代码块的分隔符。
          手工数括号时若把它们算进去，深度立刻错位，之后每一处
          `name() {` 都会被误报成"被上层函数吞了"。

        ⚠ 关键约束：**只在能在本行内可靠配对时才跳过**。
          反例（实测于 xcam_common.sh 第 708 行）：
              _m="$(awk -v dev="$_dev" -v tag="$_tag" '
                  ...awk 程序...
              ' "$_f" 2>/dev/null)"
          这里的 `$( )` 中间夹着一个**跨行**的单引号字符串。
          若在这里"跳过整个 $(...)"，就等于把中间整段 awk 程序
          当成"替换内容"跳过 —— 而主循环的 sq/dq 状态又没跟上，
          两步之后 quote 状态就错乱，嵌入的 awk 花括号被当成 shell 块。
          配不上就**不跳**：把控制权交回主循环，让它的 sq/dq 状态机
          正常吃掉那个跨行引号（这才是它该干的事）。
        """
        n = len(s)
        i += 1
        if i >= n:
            return i
        c = s[i]
        if c == "{":
            j = _match_end(s, i, "{", "}")
            if j >= 0:
                return j + 1
        elif c == "(":
            j = _match_end(s, i, "(", ")")
            if j >= 0:
                return j + 1
        # $name / $1 / $? / $$ 等：普通字符，直接吃掉名字
        m = re.match(r"[A-Za-z_][A-Za-z0-9_]*|[0-9]|.", s[i:])
        if m:
            i += len(m.group(0))
        return i

    for ln, raw in enumerate(lines, 1):
        if here is not None:
            if raw.rstrip("\r").strip() == here:
                here = None
            continue
        i = 0
        # awk 程序结束行（行首就是闭合的单引号）
        if in_awk and awk_end_re.match(raw):
            in_awk = False
        # awk 程序起始行（行尾是开启的单引号，且本行有 awk）
        if not in_awk and awk_start_re.search(raw):
            in_awk = True
        while i < len(raw):
            c = raw[i]
            # ⚠ 单引号**优先于**双引号判断 —— 这是本检查器第二个误报根因。
            #
            #   实测场景：`_m="$(awk -v dev="$_dev" ' ... ')"`
            #   这一行里双引号先进（`"$(awk -v dev="`），然后才进单引号。
            #   而 **POSIX 单引号里的一切都是字面量**，双引号不再起作用；
            #   若此时还停在"双引号状态"，嵌入的 awk 程序里的 `{` `}` 会被
            #   当成 shell 代码块去数 —— 深度从此错位，后面每个函数定义都被
            #   误报成"被上层函数吞了"。
            #   本仓库大量使用 `awk '...'` 内嵌，所以这个顺序是必须的。
            if sq:
                if c == "'":
                    sq = False
                    in_awk = False
                i += 1
                continue
            if not dq and not bt:
                if c == "#":
                    break
                if c == "\\":
                    i += 2
                    continue
                if c == "'":
                    sq = True
                    i += 1
                    continue
                if c == '"':
                    dq = True; i += 1; continue
                if c == "`":
                    bt = True; i += 1; continue
                if c == "$":
                    i = skip_param(raw, i)
                    continue
                if c == "<" and i + 1 < len(raw) and raw[i + 1] == "<":
                    m = re.match(r"<<-?\s*['\"]?([A-Za-z_][A-Za-z0-9_]*)", raw[i:])
                    if m:
                        here = m.group(1)
                        break
                if c == "{":
                    # ⚠ awk 程序里的花括号是 **awk 的**，不是 shell 代码块。
                    #   它们在单引号里对 shell 而言是纯字面量，数进来会让
                    #   深度永久错位（实测 xcam_common.sh 少算 1 层，
                    #   从第 762 行起 40 多个函数被误报）。
                    #   函数定义检查在 awk 里本来也没有意义，直接跳过。
                    #   注意：只跳花括号计数，`$` 展开与引号状态照常处理，
                    #   这样 `${MODDIR:-.}` 这类仍能被正确识别。
                    if not in_awk:
                        # 函数定义必须在顶层（深度 0）
                        if fn_re.match(raw) and depth != 0:
                            problems.append(
                                "第 %d 行: 函数定义 `%s` 出现在深度 %d —— "
                                "说明它被上层函数/代码块吞了（上层可能少了 }）。"
                                % (ln, raw.strip()[:48], depth))
                        depth += 1
                elif c == "}":
                    if not in_awk:
                        depth -= 1
                        if depth < 0:
                            problems.append("第 %d 行: 多出一个 }（深度变负）" % ln)
                            depth = 0
            elif dq:
                if c == "\\":
                    i += 2; continue
                if c == '"':
                    dq = False
            else:
                if c == "\\":
                    i += 2; continue
                if c == "`":
                    bt = False
            i += 1

    if depth != 0:
        problems.append("文件结束时深度 = %d（花括号不平衡）" % depth)
    if sq:
        problems.append("单引号未闭合")
    if dq:
        problems.append("双引号未闭合")
    if bt:
        problems.append("反引号未闭合")
    return problems


def main():
    # ---- 自检模式 --------------------------------------------------------
    # 为什么内置：这个检查器**必须证明它抓得住那个 bug**。
    # 实测教训 —— 它曾因误报被从 build.ps1 撤下；修误报的过程中
    # 又很容易"改成永远不报"。不做自检就会以为门是好的。
    # （同一条教训见 PROJECT-STATE：功能验证门第一版抓不到 RISK_LEVEL 门控被删）
    if len(sys.argv) > 1 and sys.argv[1] == "--selftest":
        return selftest()

    bad = 0
    total = 0
    for path in sys.argv[1:]:
        total += 1
        name = path.replace("\\", "/").split("/")[-1]
        probs = check(path)
        if probs:
            bad += 1
            print("  [嵌套错误] %s" % name)
            for p in probs:
                print("        %s" % p)
        else:
            print("  [OK]   %s" % name)
    print("")
    print("  通过: %d   失败: %d" % (total - bad, bad))
    return 1 if bad else 0


# ---------------------------------------------------------------------------
#  自检：把真实踩过的 bug 形状喂进来，确认检查器抓得住；
#        再把合法写法喂进来，确认不误报。
# ---------------------------------------------------------------------------
_SELFTEST_CASES = [
    # (名称, 期望是否报错, 源码)
    ("少一个 } 导致函数被吞（本检查器存在的理由）", True, """\
#!/bin/sh
night_prop_patterns() {
	for p in a b; do
		case "$p" in
			a) echo a ;;
		esac
	done

night_morpho_find() {
	echo find
}

night_morpho_rows() {
	echo rows
}
"""),
    ("函数没闭合就写下一个函数（真实事故形状）", True, """\
#!/bin/sh
foo() {
	if true; then
		echo hi
	fi

bar() {
	echo bar
}
"""),
    ("多出一个 }", True, """\
#!/bin/sh
foo() {
	echo hi
}
}
"""),
    ("合法：嵌套 if/for/case", False, """\
#!/bin/sh
foo() {
	for i in 1 2; do
		if [ "$i" = 1 ]; then
			case "$i" in
				1) echo one ;;
			esac
		fi
	done
}
bar() {
	echo bar
}
"""),
    ("合法：awk 程序里的花括号（曾误报的主因）", False, """\
#!/bin/sh
foo() {
	_m="$(awk -v dev="$_dev" '
		BEGIN { inDev = 0 }
		/<device[ \\t]+name="/ {
			if (match($0, /name="[^"]*"/))
				inDev = 1
			next
		}
		{
			if (inDev) { print $0 }
		}
		END { print 0 }
	' "$_f" 2>/dev/null)"
	printf '%s' "$_m"
}
bar() {
	echo ok
}
"""),
    ("合法：${var} 与 $( ) 展开（曾误报的主因）", False, """\
#!/bin/sh
foo() {
	_p="${MODDIR:-.}/run/x"
	_s="$(basename "$_p" 2>/dev/null)"
	case "${_s:-none}" in
		x) echo yes ;;
	esac
}
bar() {
	printf '%s' "${MODDIR:-.}/run/lastsig"
}
"""),
    ("合法：函数体内嵌单引号文本", False, """\
#!/bin/sh
foo() {
	printf '%s' '[ok]'
	echo "done"
}
bar() {
	echo bar
}
"""),
]


def selftest():
    import os
    import tempfile
    ok = 0
    bad = 0
    print("== check-nesting 自检 ==")
    for name, want_bad, src in _SELFTEST_CASES:
        fd, tmp = tempfile.mkstemp(suffix=".sh")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(src)
            probs = check(tmp)
        finally:
            try:
                os.unlink(tmp)
            except OSError:
                pass
        got_bad = bool(probs)
        if got_bad == want_bad:
            ok += 1
            print("  [ok]   %s" % name)
        else:
            bad += 1
            verb = "应报错却没报" if want_bad else "不该报错却报了"
            print("  [FAIL] %s —— %s" % (name, verb))
            for p in probs:
                print("         %s" % p)
    print("")
    print("  通过: %d   失败: %d" % (ok, bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
