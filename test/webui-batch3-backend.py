#!/usr/bin/env python3
"""WebUI 第三批后端只读逻辑测试（不依赖 Android/真机）。

从 system/bin/xcamctl 抽取 xc_webui_val / xc_webui_kv / xc_webui_night_live /
xc_webui_profile_file / xc_webui_manifest_walk / xc_webui_manifest_emit /
xc_webui_profile_preview，配临时 profiles 与 XML fixture，在 Windows 上用
仓内 tmp/busybox64.exe sh 运行。

覆盖：
  night-live   注释/其他机型隔离、主摄/超广角/数字作用域、多配置聚合、
               nofile/nodevice/norole/badscope/notags 与无 live_reason 输出。
  profile-preview  风险/开关门控、新增/变更/不再应用分类、lib 重启级别、
               继承与循环保护、启用增强档、180 字节截断、最多 40 行明细、
               错误输入，以及只读（无状态/备份/残留临时文件）。
只使用 Python 标准库。
"""
from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parent.parent
XCTL = ROOT / "system" / "bin" / "xcamctl"
BUSYBOX = ROOT / "tmp" / "busybox64.exe"

FUNCS = [
    "xc_webui_val",
    "xc_webui_kv",
    "xc_webui_night_live",
    "xc_webui_profile_file",
    "xc_webui_manifest_walk",
    "xc_webui_manifest_emit",
    "xc_webui_profile_preview",
]


def extract_functions(text):
    lines = text.splitlines()
    chunks = []
    for name in FUNCS:
        start = None
        for i, line in enumerate(lines):
            if line == name + "() {":
                start = i
                break
        if start is None:
            raise SystemExit("FAIL 未找到函数定义: " + name)
        end = None
        for j in range(start + 1, len(lines)):
            if lines[j] == "}":
                end = j
                break
        if end is None:
            raise SystemExit("FAIL 函数没有结束: " + name)
        chunks.append("\n".join(lines[start:end + 1]))
    return "\n\n".join(chunks)


STUBS = r"""
xc_conf() {
	eval "printf '%s' \"\${TEST_$1:-$2}\""
}
xc_best_profile() {
	printf '%s\n' "${TEST_BEST_PROFILE:-safe-defaults}"
}
xc_device_code() {
	[ "${TEST_NO_DEVICE:-0}" = "1" ] || printf '%s\n' "$TEST_DEVICE"
}
xc_morpho_find_all() {
	[ "${TEST_NOFILE:-0}" = "1" ] && return 0
	printf '%s\n' "$TEST_XML_ONE"
	[ "${TEST_TWO:-0}" = "1" ] && printf '%s\n' "$TEST_XML_TWO"
	return 0
}
xc_cam_id_of_role() {
	case "$1" in
		主摄) printf '%s\n' "${TEST_CAM_MAIN:-0}" ;;
		超广角) printf '%s\n' "${TEST_CAM_WIDE:-1}" ;;
		前置) [ "${TEST_NO_FRONT:-0}" = "1" ] || printf '%s\n' "2" ;;
	esac
}
"""

MAIN = r"""
case "$1" in
	night-live) xc_webui_night_live "$2" ;;
	profile-preview) xc_webui_profile_preview "$2" ;;
	*) printf 'unknown action\n' >&2; exit 2 ;;
esac
"""

FAST_PROFILE = """# all declaration kinds used by preview
prop|ro.cam.fast|1
prop|ro.cam.shared|2
prop-if-exists|ro.cam.dropme|1
file|/vendor/etc|/cam.xml|feature|off
xml-floor-auto|mergenumber|3|all
thermal-raise|zone0|thermal_node|1|5
add|/vendor/lib/libfast.so|/product/lib/libfast.so
"""

SAFE_PROFILE = """prop|ro.cam.shared|1
prop-if-exists|ro.cam.dropme|1
prop|ro.cam.old|1
"""


class BackendTest:
    def __init__(self, td):
        self.td = Path(td)
        self.fx = self.td / "fixture"
        self.fx.mkdir()
        self.run_dir = self.fx / "run"
        self.run_dir.mkdir()
        self.state = self.run_dir / "modstate"
        self.total = 0
        self.fails = []
        self.last_raw = ""

        self.busybox = str(BUSYBOX)
        self.harness = self.td / "harness.sh"
        text = XCTL.read_text(encoding="utf-8")
        body = STUBS + "\n" + extract_functions(text) + "\n" + MAIN
        self.harness.write_text(body, encoding="utf-8", newline="\n")

        self.xml_one = self.fx / "night-one.xml"
        self.xml_two = self.fx / "night-two.xml"
        self.xml_comments = self.fx / "night-comments.xml"
        self.xml_other = self.fx / "night-other.xml"
        self.write_fixtures()

    def write_profile(self, name, text, subdir="profiles"):
        p = self.fx / subdir / name / "overrides.list"
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8", newline="\n")
        return p

    def write_fixtures(self):
        self.write_profile("empty", "# no entries\n")
        self.write_profile("fast", FAST_PROFILE)
        self.write_profile("safe-defaults", SAFE_PROFILE)
        self.write_profile("parent-prof", "prop|ro.parent|1\nprop|ro.shared-parent|1\n")
        p = self.write_profile("child-prof", "prop|ro.child|2\nprop|ro.shared-parent|9\n")
        (p.parent / "base").write_text("parent-prof\n", encoding="utf-8", newline="\n")
        self.write_profile("cycle-a", "prop|ro.a|1\n")
        p = self.write_profile("cycle-b", "prop|ro.b|2\n")
        (p.parent / "base").write_text("cycle-a\n", encoding="utf-8", newline="\n")
        p = self.fx / "profiles" / "cycle-a" / "base"
        p.write_text("cycle-b\n", encoding="utf-8", newline="\n")
        self.write_profile("fast-camera", "prop|ro.extra.fastcam|1\n")
        long_key = "ro.long." + ("a" * 240)
        self.long_label = long_key + " = 1"
        self.write_profile("long-label", "prop|" + long_key + "|1\n")
        many = "".join("prop|ro.m.%02d|%d\n" % (i, i) for i in range(45))
        self.write_profile("many-props", many)
        self.write_profile("legacy", "prop|ro.legacy|1\n", subdir="config/profiles")

        self.xml_one.write_text("""<root>
  <!-- <device name="polaris"><camera id="0"><mergenumber>9</mergenumber><y_nr_level>9</y_nr_level></camera></device> -->
  <device name="polaris">
    <camera id="0"><mergenumber>2</mergenumber><y_nr_level>1</y_nr_level></camera>
    <camera id="1"><mergenumber>4</mergenumber><y_nr_level>3</y_nr_level></camera>
    <camera id="2"><mergenumber>3</mergenumber><y_nr_level>2</y_nr_level></camera>
  </device>
  <device name="other">
    <camera id="0"><mergenumber>99</mergenumber><y_nr_level>99</y_nr_level></camera>
  </device>
</root>
""", encoding="utf-8", newline="\n")
        self.xml_two.write_text("""<root>
  <device name="polaris">
    <camera id="0"><mergenumber>5</mergenumber></camera>
  </device>
</root>
""", encoding="utf-8", newline="\n")
        self.xml_comments.write_text("""<root>
  <!--
  <device name="polaris">
    <camera id="0"><mergenumber>9</mergenumber><y_nr_level>9</y_nr_level></camera>
  </device>
  -->
</root>
""", encoding="utf-8", newline="\n")
        self.xml_other.write_text("""<root>
  <device name="other">
    <camera id="0"><mergenumber>99</mergenumber><y_nr_level>99</y_nr_level></camera>
  </device>
</root>
""", encoding="utf-8", newline="\n")

    @staticmethod
    def parse(raw):
        kv = {}
        rows = []
        for line in raw.replace("\r\n", "\n").split("\n"):
            if not line.startswith("@XKV\t"):
                continue
            p = line.split("\t")
            key = p[1] if len(p) > 1 else ""
            if key == "pdiff":
                rows.append((p[2] if len(p) > 2 else "", p[3] if len(p) > 3 else "", "\t".join(p[4:])))
            else:
                kv[key] = p[2] if len(p) > 2 else ""
        return kv, rows

    def base_env(self):
        env = {k: v for k, v in os.environ.items() if not k.startswith("TEST_")}
        env.update({
            "MODDIR": self.fx.as_posix(),
            "XC_MODSTATE": self.state.as_posix(),
            "TEST_BEST_PROFILE": "safe-defaults",
            "TEST_DEVICE": "polaris",
            "TEST_XML_ONE": self.xml_one.as_posix(),
            "TEST_XML_TWO": self.xml_two.as_posix(),
            "TEST_RISK_LEVEL": "safe",
            "TEST_ENABLE_PROPS": "true",
            "TEST_ENABLE_XML": "true",
            "TEST_ENABLE_LIB": "false",
            "TEST_NOFILE": "0",
            "TEST_TWO": "0",
            "TEST_NO_DEVICE": "0",
            "TEST_NO_FRONT": "0",
        })
        return env

    def invoke(self, action, args, extra=None):
        env = self.base_env()
        if extra:
            env.update({k: str(v) for k, v in extra.items()})
        proc = subprocess.run(
            [self.busybox, "sh", self.harness.as_posix(), action] + [str(a) for a in args],
            cwd=self.fx.as_posix(), env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=20,
        )
        raw = proc.stdout.decode("utf-8", errors="replace").replace("\r\n", "\n")
        err = proc.stderr.decode("utf-8", errors="replace")
        self.last_raw = raw + ("\n[stderr] " + err if err else "")
        kv, rows = self.parse(raw)
        return proc.returncode, kv, rows, raw, err

    def night(self, scope=None, **extra):
        args = [] if scope is None else [scope]
        rc, kv, rows, raw, err = self.invoke("night-live", args, extra)
        return rc, kv, raw, err

    def preview(self, target, current="empty", extra=None, missing_arg=False):
        self.state.write_text(current + "\n", encoding="utf-8", newline="\n")
        args = [] if missing_arg else [target]
        return self.invoke("profile-preview", args, extra)

    def expect(self, name, cond, detail=""):
        self.total += 1
        if not cond:
            self.fails.append((name, str(detail) + "\n    raw: " + self.last_raw.strip()[-1600:]))

    def kv_is(self, name, kv, **want):
        bad = {k: (kv.get(k), str(v)) for k, v in want.items() if kv.get(k) != str(v)}
        self.expect(name, not bad, "mismatch: %r" % bad)

    def rows_are(self, name, rows, want):
        self.expect(name, rows == want, "rows=%r\n    want=%r" % (rows, want))

    def snapshot(self):
        out = {}
        for p in sorted(self.fx.rglob("*")):
            if p.is_file():
                out[p.relative_to(self.fx).as_posix()] = p.read_bytes()
        return out


def run_tests(t):
    # ---------- A. night-live ----------
    rc, kv, raw, err = t.night("all")
    t.expect("night-live all 返回 0 且无 stderr", rc == 0 and err == "", "rc=%r err=%r" % (rc, err))
    t.kv_is("all：跨摄像头聚合、忽略注释与 other 机型",
            kv, live_status="ok", live_scope="all", live_cam="all", live_dev="polaris", live_files=1,
            live_m_min=2, live_m_max=4, live_m_count=3, live_y_min=1, live_y_max=3, live_y_count=3)
    t.expect("输出不含已废弃的 live_reason", "live_reason" not in raw, raw)
    t.expect("所有输出行都是 @XKV", all(not l or l.startswith("@XKV\t") for l in raw.split("\n")), raw)

    rc, kv, raw, err = t.night("main")
    t.kv_is("main 别名归一化为主摄并解析 camera id", kv, live_status="ok", live_scope="主摄", live_cam="0",
            live_m_min=2, live_m_max=2, live_m_count=1, live_y_min=1, live_y_max=1, live_y_count=1)

    rc, kv, raw, err = t.night("wide")
    t.kv_is("wide 别名归一化为超广角并统计 camera id 1", kv, live_status="ok", live_scope="超广角", live_cam="1",
            live_m_min=4, live_m_max=4, live_m_count=1, live_y_min=3, live_y_max=3, live_y_count=1)

    rc, kv, raw, err = t.night("2")
    t.kv_is("纯数字作用域直接作为 camera id", kv, live_status="ok", live_scope="2", live_cam="2",
            live_m_min=3, live_m_max=3, live_m_count=1, live_y_min=2, live_y_max=2, live_y_count=1)

    rc, kv, raw, err = t.night("tele")
    t.kv_is("无法解析 camera id 时返回 norole", kv, live_status="norole", live_scope="长焦", live_cam="")
    t.expect("norole 不输出 live_dev/live_files/指标", not any(k in kv for k in ("live_dev", "live_files", "live_m_min")), kv)

    rc, kv, raw, err = t.night("bogus")
    t.kv_is("非数字未知范围返回 badscope", kv, live_status="badscope", live_scope="bogus")
    t.expect("badscope 不回显 live_cam", "live_cam" not in kv, kv)

    rc, kv, raw, err = t.night(None)
    t.kv_is("缺省范围等价 all", kv, live_status="ok", live_scope="all", live_cam="all", live_m_count=3, live_y_count=3)

    rc, kv, raw, err = t.night("all", TEST_NO_DEVICE="1")
    t.kv_is("拿不到机型代号返回 nodevice", kv, live_status="nodevice", live_scope="all", live_cam="all")
    t.expect("nodevice 不输出 live_dev/live_files", not any(k in kv for k in ("live_dev", "live_files", "live_m_min")), kv)

    rc, kv, raw, err = t.night("all", TEST_NOFILE="1")
    t.kv_is("找不到 morpho 配置返回 nofile", kv, live_status="nofile", live_scope="all", live_cam="all", live_dev="polaris")
    t.expect("nofile 不输出 live_files/指标", not any(k in kv for k in ("live_files", "live_m_min")), kv)

    rc, kv, raw, err = t.night("all", TEST_XML_ONE=t.xml_comments.as_posix())
    t.kv_is("只有 XML 注释中的假 label 时返回 notags", kv, live_status="notags", live_scope="all", live_cam="all", live_dev="polaris", live_files=1)
    t.expect("注释中的 9 未进入统计", "live_m_min" not in kv and "live_y_min" not in kv, kv)

    rc, kv, raw, err = t.night("all", TEST_XML_ONE=t.xml_other.as_posix())
    t.kv_is("只有其他机型段时返回 notags", kv, live_status="notags", live_files=1)
    t.expect("other 机型的 99 未进入统计", "live_m_min" not in kv, kv)

    rc, kv, raw, err = t.night("all", TEST_TWO="1")
    t.kv_is("多份 XML 聚合计数与最值", kv, live_status="ok", live_files=2,
            live_m_min=2, live_m_max=5, live_m_count=4, live_y_min=1, live_y_max=3, live_y_count=3)

    # ---------- B. profile-preview：门控与分类 ----------
    rc, kv, rows, raw, err = t.preview("fast", "safe-defaults")
    t.expect("preview safe→fast 返回 0 且无 stderr", rc == 0 and err == "", "rc=%r err=%r" % (rc, err))
    t.kv_is("safe→fast（safe 风险）：目标需要 lib、被风险门控跳过 4 项、可执行部分仅属性",
            kv, pd_from="safe-defaults", pd_to="fast", pd_risk_now="safe", pd_risk_need="lib", pd_risk_ok=0,
            pd_add=1, pd_change=1, pd_remove=1, pd_remove_prop=1, pd_remove_file=0, pd_same=1,
            pd_skip=4, pd_skip_risk=4, pd_skip_switch=0, pd_reboot=0, pd_rows=3, pd_more=0)
    t.rows_are("safe→fast 明细：fast 新增 / old 撤销 / shared 变更（按类型和 id 稳定排序）", rows, [
        ("add", "prop", "ro.cam.fast = 1"),
        ("remove", "prop", "ro.cam.old（将撤销）"),
        ("change", "prop", "ro.cam.shared：1 → 2"),
    ])

    rc, kv, rows, raw, err = t.preview("fast", "safe-defaults", extra={"TEST_RISK_LEVEL": "file"})
    t.kv_is("safe-defaults→fast（file 风险、lib 开关关）：文件/XML/温控新增，lib 因开关关闭跳过，仍因目标包含 lib 判风险不足",
            kv, pd_risk_now="file", pd_risk_need="lib", pd_risk_ok=0,
            pd_add=4, pd_change=1, pd_remove=1, pd_remove_prop=1, pd_remove_file=0, pd_same=1,
            pd_skip=1, pd_skip_risk=0, pd_skip_switch=1, pd_reboot=1, pd_rows=6, pd_more=0)
    t.rows_are("file 风险明细与中文标签（属性→文件→XML→温控，lib 未列出）", rows, [
        ("add", "prop", "ro.cam.fast = 1"),
        ("remove", "prop", "ro.cam.old（将撤销）"),
        ("change", "prop", "ro.cam.shared：1 → 2"),
        ("add", "file", "/cam.xml · feature = off"),
        ("add", "xml", "mergenumber ≥ 3（全部摄像头）"),
        ("add", "thermal", "thermal_node +1（上限 5）"),
    ])

    rc, kv, rows, raw, err = t.preview("fast", "safe-defaults", extra={"TEST_RISK_LEVEL": "file", "TEST_ENABLE_LIB": "true"})
    t.kv_is("safe-defaults→fast（file 风险、lib 开）：现有风险不够 lib，无条目被跳过，新增 5 项、需重启设备",
            kv, pd_risk_now="file", pd_risk_need="lib", pd_risk_ok=0,
            pd_add=5, pd_change=1, pd_remove=1, pd_remove_prop=1, pd_remove_file=0, pd_same=1,
            pd_skip=0, pd_skip_risk=0, pd_skip_switch=0, pd_reboot=2, pd_rows=7, pd_more=0)
    t.rows_are("lib 新增标签与排序（lib 在最后）", rows, [
        ("add", "prop", "ro.cam.fast = 1"),
        ("remove", "prop", "ro.cam.old（将撤销）"),
        ("change", "prop", "ro.cam.shared：1 → 2"),
        ("add", "file", "/cam.xml · feature = off"),
        ("add", "xml", "mergenumber ≥ 3（全部摄像头）"),
        ("add", "thermal", "thermal_node +1（上限 5）"),
        ("add", "lib", "/product/lib/libfast.so → /vendor/lib/libfast.so"),
    ])

    rc, kv, rows, raw, err = t.preview("fast", "safe-defaults", extra={"TEST_RISK_LEVEL": "lib", "TEST_ENABLE_LIB": "true"})
    t.kv_is("safe-defaults→fast（lib 风险、lib 开）：风险通过、零跳过、需重启设备",
            kv, pd_risk_now="lib", pd_risk_need="lib", pd_risk_ok=1,
            pd_add=5, pd_change=1, pd_remove=1, pd_same=1,
            pd_skip=0, pd_skip_risk=0, pd_skip_switch=0, pd_reboot=2, pd_rows=7, pd_more=0)

    rc, kv, rows, raw, err = t.preview("safe-defaults", "fast", extra={"TEST_RISK_LEVEL": "lib", "TEST_ENABLE_LIB": "true"})
    t.kv_is("fast→safe-defaults（lib 风险全开）：属性不再应用与文件/XML/温控/库停用分类计数",
            kv, pd_from="fast", pd_to="safe-defaults", pd_risk_now="lib", pd_risk_need="safe", pd_risk_ok=1,
            pd_add=1, pd_change=1, pd_remove=5, pd_remove_prop=1, pd_remove_file=4, pd_same=1,
            pd_skip=0, pd_skip_risk=0, pd_skip_switch=0, pd_reboot=1, pd_rows=7, pd_more=0)
    t.rows_are("移除明细标签：属性撤销 / 文件 XML 温控库不再应用并提示 rollback", rows, [
        ("remove", "prop", "ro.cam.fast（将撤销）"),
        ("add", "prop", "ro.cam.old = 1"),
        ("change", "prop", "ro.cam.shared：2 → 1"),
        ("remove", "file", "/cam.xml · feature（不再应用；历史改动需 rollback）"),
        ("remove", "xml", "mergenumber（不再应用；XML 改动需 rollback）"),
        ("remove", "thermal", "thermal_node（不再应用；thermal 改动需 rollback）"),
        ("remove", "lib", "/product/lib/libfast.so → /vendor/lib/libfast.so（不再应用；文件需 rollback）"),
    ])

    rc, kv, rows, raw, err = t.preview("fast", "fast", extra={"TEST_RISK_LEVEL": "file"})
    t.kv_is("同档 fast→fast（file 风险、lib 关）：可执行 6 项全同、无差异、lib 项被开关跳过但仍需 lib",
            kv, pd_from="fast", pd_to="fast", pd_risk_now="file", pd_risk_need="lib", pd_risk_ok=0,
            pd_add=0, pd_change=0, pd_remove=0, pd_same=6, pd_skip=1, pd_skip_risk=0, pd_skip_switch=1,
            pd_reboot=0, pd_rows=0, pd_more=0)
    t.rows_are("同档无差异明细", rows, [])

    rc, kv, rows, raw, err = t.preview("safe-defaults", "safe-defaults", extra={"TEST_RISK_LEVEL": "safe", "TEST_ENABLE_PROPS": "false"})
    t.kv_is("属性开关关闭：目标属性门控后为空，仍按目标声明计入跳过开关数",
            kv, pd_risk_now="safe", pd_risk_need="safe", pd_risk_ok=1,
            pd_add=0, pd_change=0, pd_remove=0, pd_same=0, pd_skip=3, pd_skip_risk=0, pd_skip_switch=3,
            pd_reboot=0, pd_rows=0, pd_more=0)

    # ---------- C. 继承 / 循环 / 启用增强档 / 遗留路径 ----------
    rc, kv, rows, raw, err = t.preview("child-prof", "empty")
    t.kv_is("子档继承父档并在同键上覆盖：3 项新增、无跳过",
            kv, pd_add=3, pd_change=0, pd_remove=0, pd_same=0, pd_skip=0, pd_skip_risk=0, pd_skip_switch=0,
            pd_risk_need="safe", pd_risk_ok=1, pd_reboot=0, pd_rows=3, pd_more=0)
    t.rows_are("继承明细：父档 ro.parent 保留，子档覆盖 ro.shared-parent=9 且只出现一次", rows, [
        ("add", "prop", "ro.child = 2"),
        ("add", "prop", "ro.parent = 1"),
        ("add", "prop", "ro.shared-parent = 9"),
    ])
    t.expect("ro.shared-parent 仅一条明细", raw.count("ro.shared-parent") == 1, raw)

    rc, kv, rows, raw, err = t.preview("cycle-a", "empty")
    t.expect("互相 base 引用不会死循环且返回 0", rc == 0 and err == "", "rc=%r err=%r" % (rc, err))
    t.kv_is("循环引用保护：两边各取一次", kv, pd_add=2, pd_rows=2, pd_change=0, pd_remove=0, pd_same=0)
    t.rows_are("循环引用明细", rows, [("add", "prop", "ro.a = 1"), ("add", "prop", "ro.b = 2")])

    rc, kv, rows, raw, err = t.preview("empty", "empty")
    t.kv_is("默认关闭增强档时不展开 fast-camera", kv, pd_add=0, pd_rows=0, pd_same=0)

    rc, kv, rows, raw, err = t.preview("empty", "empty", extra={"TEST_ENABLE_FAST_CAMERA": "true"})
    t.kv_is("ENABLE_FAST_CAMERA=true 时当前/目标两侧都并入 fast-camera 档（同一属性计为保持 1 项）",
            kv, pd_from="empty", pd_to="empty", pd_add=0, pd_rows=0, pd_same=1)
    t.rows_are("两侧同时并入同一增强属性，不产生差异", rows, [])

    rc, kv, rows, raw, err = t.preview("legacy", "empty")
    t.kv_is("config/profiles 下的遗留档位也可预览", kv, pd_add=1, pd_rows=1, pd_to="legacy")
    t.rows_are("遗留档位明细", rows, [("add", "prop", "ro.legacy = 1")])

    t.state.unlink()
    rc, kv, rows, raw, err = t.invoke("profile-preview", ["legacy"])
    t.kv_is("无 modstate 时当前档位回退 xc_best_profile", kv, pd_from="safe-defaults", pd_to="legacy",
            pd_add=1, pd_change=0, pd_remove=3, pd_remove_prop=3, pd_same=0, pd_rows=4)
    t.rows_are("回退当前档 safe-defaults → legacy 的明细", rows, [
        ("remove", "prop", "ro.cam.dropme（将撤销）"),
        ("remove", "prop", "ro.cam.old（将撤销）"),
        ("remove", "prop", "ro.cam.shared（将撤销）"),
        ("add", "prop", "ro.legacy = 1"),
    ])

    # ---------- D. 长标签与明细上限 ----------
    rc, kv, rows, raw, err = t.preview("long-label", "empty")
    t.expect("超长标签预览返回 0 且 stderr 为空", rc == 0 and err == "", "rc=%r err=%r" % (rc, err))
    t.kv_is("超长标签仍只算 1 项新增", kv, pd_add=1, pd_rows=1, pd_more=0)
    got_label = rows[0][2] if rows else ""
    t.expect("单条明细按 180 字节截断", len(got_label.encode("utf-8")) == 180 and got_label == t.long_label[:180],
             "len=%d label=%r" % (len(got_label.encode("utf-8")), got_label[:80]))

    rc, kv, rows, raw, err = t.preview("many-props", "empty")
    t.kv_is("45 条新增：pd_rows=45、pd_more=5", kv, pd_add=45, pd_rows=45, pd_more=5, pd_same=0, pd_skip=0)
    t.expect("最多输出 40 条明细", len(rows) == 40, "len(rows)=%d" % len(rows))
    t.expect("前 40 条按 id 排序且首尾正确",
             len(rows) == 40 and rows[0] == ("add", "prop", "ro.m.00 = 0") and rows[-1] == ("add", "prop", "ro.m.39 = 39"),
             "first=%r last=%r" % (rows[0] if rows else None, rows[-1] if rows else None))

    # ---------- E. 错误输入 ----------
    rc, kv, rows, raw, err = t.preview("", "empty", missing_arg=True)
    t.expect("缺少目标档位：rc=1 且只输出 @XERR", rc == 1 and raw == "@XERR\t缺少目标档位\n", "rc=%r raw=%r" % (rc, raw))

    for bad in ("../evil", "a/b", "a\\b", "a..b"):
        rc, kv, rows, raw, err = t.preview(bad, "empty")
        t.expect("非法档位名被拒: %s" % bad, rc == 1 and raw == "@XERR\t非法档位名\n", "rc=%r raw=%r" % (rc, raw))

    rc, kv, rows, raw, err = t.preview("no-such-profile", "empty")
    t.expect("缺失档位：rc=1、报档位不存在且无任何 pd_ 输出",
             rc == 1 and raw == "@XERR\t档位不存在: no-such-profile\n", "rc=%r raw=%r" % (rc, raw))

    # ---------- F. 只读与临时文件清理 ----------
    t.state.write_text("empty\n", encoding="utf-8", newline="\n")
    before = t.snapshot()
    rc, kv, rows, raw, err = t.invoke("profile-preview", ["fast"], extra={"TEST_RISK_LEVEL": "lib", "TEST_ENABLE_LIB": "true"})
    after = t.snapshot()
    t.expect("预览前后 fixture 文件集合与内容完全一致（无状态/备份/残留临时文件）", before == after,
             "added=%r removed=%r changed=%r" % (sorted(set(after) - set(before)), sorted(set(before) - set(after)),
                                                  sorted(k for k in set(before) & set(after) if before[k] != after[k])))
    t.expect("预览调用后 run 目录没有 .profile-preview.* 残留",
             not list(t.run_dir.glob(".profile-preview.*")), list(t.run_dir.iterdir()))


def main():
    if not BUSYBOX.is_file():
        print("FAIL 缺少 tmp/busybox64.exe", file=sys.stderr)
        return 2
    # BusyBox-w32 的写权限只对工作区可靠，fixture 必须落在仓内 tmp/。
    # 另：它的 argv/env 走 Windows ANSI 代码页，所以命令行参数只使用 ASCII 别名
    # （main/wide/tele、数字 camera id）；脚本内部的中文角色名是 UTF-8 常量。
    with tempfile.TemporaryDirectory(prefix="xcam-batch3-backend-", dir=str(ROOT / "tmp")) as td:
        t = BackendTest(td)
        run_tests(t)
    if t.fails:
        print("FAIL WebUI 第三批后端：%d/%d 项断言失败" % (len(t.fails), t.total))
        for name, detail in t.fails:
            print("  FAIL " + name + " :: " + detail)
        return 1
    print("  ok   WebUI 第三批后端 %d 项断言" % t.total)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
