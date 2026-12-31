#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""red-check.py —— 属性测试的「红-绿」证据生成器（定向变异，必红）。

做法：把 system/bin/xcam_common.sh 复制到临时文件，对某个 BUG 的修复点做一处
回退式变异（恢复当年的坏行为），再用 XCAM_PROP_COMMON 让 prop-parsing.sh 跑这份
变异副本。该 BUG 的性质断言必须 FAIL（打印 PROP-FAIL <BUG-ID> ...），否则说明这条
属性没有真正锁住那个 bug（绿得不值钱）。

输出：project-docs/bug-property-red-evidence.txt（证据落盘）
用法：python test/property/red-check.py [BUG-001 ...] [--out FILE]
只读产品源码；只在临时目录写变异副本。
"""
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent
COMMON = ROOT / "system" / "bin" / "xcam_common.sh"
XCTL = ROOT / "system" / "bin" / "xcamctl"
PROP = ROOT / "test" / "property" / "prop-parsing.sh"
PROP_STATE = ROOT / "test" / "property" / "prop-state.sh"
OUT = ROOT / "project-docs" / "bug-property-red-evidence.txt"

# 每条：BUG-ID -> (说明, [(old, new), ...], 目标文件, prop 文件)
# 目标文件：源文件路径；prop 文件：要跑的 prop 脚本

# 每条：BUG-ID -> (说明, [(old, new), ...])
MUTATIONS = {
    "BUG-001": ("xc_platform 去掉 *sdm* 分支（回到 1.0.1 之前：sdm845 判 unknown）", [
        ("*sm*|*sdm*|*msm*|*qcom*", "*sm*|*msm*|*qcom*"),
    ]),
    "BUG-002": ("xc_soc_series 删掉 sdm845 精确分支（让 sdm845 掉进兜底）", [
        ("sdm845|sdm845p|sda845)      printf 'qcom-845' ;;\n", ""),
    ]),
    "BUG-003": ("xc_sensor_pattern 回退为纯数字后缀（S5KHM2 等混合型号匹配不上）", [
        ("(S5K[A-Z0-9]{3,5}|IMX[0-9]{3,4}|OV[0-9]{2,4}[A-Z0-9]{0,3}|GC[0-9]{2,4}[A-Z0-9]{0,2}|SC[0-9]{2,4}[A-Z0-9]{0,3}|HI[0-9]{3,4})",
         "(S5K[0-9]{3,5}|IMX[0-9]{3,4}|OV[0-9]{2,4}|GC[0-9]{2,4}|SC[0-9]{2,4}|HI[0-9]{3,4})"),
    ]),
    "BUG-004": ("xc_cam_field_value 删掉分隔符后剥空白的 while 循环（'versionName= v' 取到前导空格）", [
        ("\twhile :; do\n\t\tcase \"$_xcfv_raw\" in\n\t\t\t[[:space:]]*) _xcfv_raw=\"${_xcfv_raw#?}\" ;;\n\t\t\t*) break ;;\n\t\tesac\n\tdone\n", ""),
    ]),
    "BUG-005": ("xc_cam_tuple_parse 的版本名校验整条删掉（未知/非法字符/包名冒充版本都被当合法接受）", [
        ("\tcase \"$_xctp_ver\" in ''|未知|\"$_xctp_pkg\"|*[!0-9A-Za-z._-]*) return 1 ;; esac\n", "\t:\n"),
    ]),
    "BUG-006": ("xc_cam_pkg_fields 去掉版本名白名单 tr（脏字符原样进缓存）", [
        ("tr -cd '0-9A-Za-z._-' | cut -c1-64", "cut -c1-64"),
    ]),
    "BUG-007": ("xc_cam_pkg_cached 删掉探测失败时回退旧值的分支", [
        ("\tif [ -n \"$_xccpc_old\" ]; then\n\t\tprintf '%s' \"$_xccpc_old\"\n\t\treturn 0\n\tfi\n", ""),
    ]),
    "BUG-008": ("xc_stock_camera_pkgs 兜底正则把 xiaomi 改回拼错的 xioami", [
        ("grep -E '^(com\\.(android|miui|xiaomi)\\.camera|com\\.xiaomi\\.camera|com\\.miui\\.camera)'",
         "grep -E '^(com\\.(android|miui|xioami)\\.camera|com\\.xioami\\.camera|com\\.miui\\.camera)'"),
    ]),
}

# --- 第二轮新增：状态型变异（B/C 批），目标是 xcamctl 或 xcam_common.sh ---
MUTATIONS.update({
    "BUG-009": ("xc_conf_set 写成 += 追加（重复行翻倍，回到未去重行为）", [
        ("if grep -qE \"^${_key}=\" \"$XC_CONF_APPLIED\" 2>/dev/null; then",
         "if false; then"),
    ], COMMON, PROP_STATE),
    "BUG-014": ("xc_wm_norm_fields 不再拒绝重复字段（重复项被接受）", [
        ("[ $((_wf_have & _wf_bit)) -ne 0 ] && return 1",
         "[ $((_wf_have & _wf_bit)) -ne 0 ] && :"),
    ], XCTL, PROP_STATE),
    "BUG-016": ("xc_lut_is_derived 的 _wm 分支去掉（_wm 派生图被判非派生，会自激）", [
        ("*_[Ww][Mm].[Jj][Pp][Gg]|", "*_NEVER.[Jj][Pp][Gg]|"),
    ], XCTL, PROP_STATE),
    # --- NEW 缺口三条（2026-12-31 修复）：把修复点变异回退，属性必须红 ---
    "NEW-001": ("xc_platform 的 mediatek 分支退回只认小写 e 的写法（MediaTek 驼峰判 unknown）", [
        ("*[Mm][Ee][Dd][Ii][Aa][Tt][Ee][Kk]*|", "*[Mm]ediatek*|"),
    ], COMMON, PROP, "BUG-001"),
    "NEW-002": ("xc_cam_pkg_fields 的占位判定退回清洗之后（N/A 先被 tr 删成 NA 而漏网）", [
        ("\t# 占位值必须在清洗之前判：白名单 tr 会把 'N/A' 的 '/' 删掉变成 'NA'，清洗后再判就漏网了。\n"
         "\tcase \"$_xcpf_vn\" in\n"
         "\t\t[Nn][Uu][Ll][Ll]|[Uu][Nn][Kk][Nn][Oo][Ww][Nn]|[Nn]/[Aa]|[Uu][Nn][Kk][Nn][Oo][Ww][Nn]/[Nn]/[Aa]|未知) _xcpf_vn=\"\" ;;\n"
         "\tesac\n", ""),
    ], COMMON, PROP, "BUG-006"),
})


GIT_BASH = r"D:\Git\bin\bash.exe"


def find_bash():
    if os.path.exists(GIT_BASH):
        return GIT_BASH
    w = shutil.which("bash")
    if w:
        return w
    raise SystemExit("找不到 bash（Git Bash）")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    out_path = OUT
    if "--out" in sys.argv:
        i = sys.argv.index("--out")
        out_path = pathlib.Path(sys.argv[i + 1])
        args = [a for a in args if a != sys.argv[i + 1]]
    ids = args or list(MUTATIONS.keys())
    bash = find_bash()
    src = COMMON.read_text(encoding="utf-8")
    lines = []
    lines.append("# 属性测试红-绿证据（定向变异，必红）")
    lines.append("# 生成：python test/property/red-check.py")
    lines.append("# 方法：把 system/bin/xcam_common.sh 复制到临时文件，回退一处修复点（定向变异），")
    lines.append("#       用 XCAM_PROP_COMMON 让 prop-parsing.sh 加载变异副本；对应 BUG-ID 必须出现 PROP-FAIL。")
    lines.append("# 种子：XCAM_PROP_SEED=%s（与 prop-parsing.sh 默认一致）" % os.environ.get("XCAM_PROP_SEED", "20261227"))
    lines.append("")
    tmpdir = tempfile.mkdtemp(prefix="xcam-red-")
    all_red = True
    try:
        for bid in ids:
            ent = MUTATIONS[bid]
            desc, reps = ent[0], ent[1]
            tgt = ent[2] if len(ent) > 2 else COMMON
            prop = ent[3] if len(ent) > 3 else PROP
            src = COMMON.read_text(encoding="utf-8") if tgt == COMMON else XCTL.read_text(encoding="utf-8")
            text = src
            USING_ALT = tgt != COMMON
            ALT_TGT = tgt
            for old, new in reps:
                cnt = text.count(old)
                if cnt != 1:
                    lines.append("[%s] MUTATION-INVALID old 出现 %d 次（需要 1 次）: %r" % (bid, cnt, old[:60]))
                    all_red = False
                    print("[%s] MUTATION-INVALID count=%d" % (bid, cnt))
                    continue
                text = text.replace(old, new)
            mutname = "xcamctl_%s" % bid.replace("-", "_") if tgt != COMMON else "xcam_common_%s.sh" % bid.replace("-", "_")
            mut = pathlib.Path(tmpdir) / mutname
            mut.write_text(text, encoding="utf-8")
            env = os.environ.copy()
            if tgt != COMMON:
                env["XCAM_PROP_XCTL"] = str(mut)
            else:
                env["XCAM_PROP_COMMON"] = str(mut)
            env["XCAM_PROP_SEED"] = env.get("XCAM_PROP_SEED", "20261227")
            env["PYTHONIOENCODING"] = "utf-8"
            r = subprocess.run([bash, str(prop)], capture_output=True, text=True,
                               encoding="utf-8", errors="replace", env=env, timeout=400)
            out = (r.stdout or "") + (r.stderr or "")
            fails = [l for l in out.splitlines() if l.startswith("PROP-FAIL ")]
            hit = [l for l in fails if l.startswith("PROP-FAIL " + bid + " ")]
            # 变异行可显式声明「由哪条属性捕获」（第 5 个元素，字符串则精确匹配；
            # 列表则任一命中即可）。缺省行为不变：必须出现 PROP-FAIL <bid>。
            catch = ent[4] if len(ent) > 4 else bid
            if catch != bid:
                cands = catch if isinstance(catch, (list, tuple)) else [catch]
                hit = [l for l in fails if any(l.startswith("PROP-FAIL " + c + " ") for c in cands)]
            ok = bool(hit)
            all_red = all_red and ok
            verdict = "RED-OK（变异被性质测试抓住）" if ok else "NOT-RED（性质测试没抓住该变异！）"
            print("[%s] %s  exit=%s fails=%d" % (bid, verdict, r.returncode, len(fails)))
            if ok:
                print("     " + hit[0][:300])
            lines.append("## %s  %s" % (bid, verdict))
            lines.append("变异：%s（目标文件 %s）" % (desc, tgt.name))
            lines.append("退出码：%s；全部 PROP-FAIL 行数：%d" % (r.returncode, len(fails)))
            if ok:
                lines.append("命中行：%s" % hit[0][:400])
            else:
                lines.append("未命中 %s 的 PROP-FAIL；前 5 条失败行：" % bid)
                for l in fails[:5]:
                    lines.append("   " + l[:300])
            lines.append("")
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True); 
    lines.append("SUMMARY: %s" % ("ALL-RED-OK" if all_red else "SOME-NOT-RED"))
    out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("SUMMARY:", "ALL-RED-OK" if all_red else "SOME-NOT-RED", "->", out_path.name)
    return 0 if all_red else 1


if __name__ == "__main__":
    sys.exit(main())
