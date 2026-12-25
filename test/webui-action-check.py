#!/usr/bin/env python3
"""真实页面里的耗时动作进度回归：档位、风险等级、多帧 / 降噪。

确认点击先显示处理中胶囊与文案，绘制后才调用执行桥；同时检查成功提示、
失败回显、乐观风险预览及静默刷新后的真实值。只在临时 HTML 中替换执行桥。
"""
import argparse
import html
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


MOCK_JS = r"""
<script>
(function(){
  var test = window.__xcamActionTest = { pending: [], calls: [], exec: function(cmd, cb){
    var p = cmd.indexOf(" webui ");
    var tail = p >= 0 ? cmd.slice(p + 7) : "";
    var end = tail.indexOf(" ||");
    var args = (end >= 0 ? tail.slice(0, end) : tail).trim();
    test.calls.push(args);
    test.pending.push({ args: args, cb: cb });
  }};
  window.APatch = { exec: test.exec };
})();
</script>
"""

TEST_JS = r"""
<script>
(async function(){
  var T = window.__xcamActionTest;
  var results = [];
  function pass(name, ok, detail){ results.push((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " :: " + String(detail || ""))); }
  function sleep(ms){ return new Promise(function(resolve){ setTimeout(resolve, ms); }); }
  function el(id){ return document.getElementById(id); }
  function args(){ return T.pending.map(function(x){ return x.args; }); }
  function respond(want, out){
    for (var i = 0; i < T.pending.length; i++) {
      if (T.pending[i].args === want) { T.pending.splice(i, 1)[0].cb(out); return true; }
    }
    return false;
  }
  function pills(){ return document.querySelectorAll("#tasks .task-pill"); }
  function pill(id){ return document.querySelector('#tasks .task-pill[data-task="' + id + '"]'); }
  function actionPill(){ return pills().length === 1 ? pills()[0] : null; }
  function busy(){ return document.documentElement.getAttribute("data-busy") === "1"; }
  function riskButton(lv){ return document.querySelector('#riskseg button[data-risk="' + lv + '"]'); }
  function stateText(profile, risk, nm, nr, ns){
    return [
      "@XKV\tprotocol\t1", "@XKV\tversion\tv1.8.2", "@XKV\tmodel\tTest Phone",
      "@XKV\tplatform\ttest", "@XKV\tchip\ttest-chip", "@XKV\tdevice\ttest",
      "@XKV\tandroid\t15", "@XKV\tmiui\t2", "@XKV\tsoc\t8", "@XKV\tcampkg\tcom.android.camera",
      "@XKV\tcamver\t5.1", "@XKV\thal\theld.so:abc", "@XKV\tenabled\ttrue",
      "@XKV\trisk\t" + risk, "@XKV\tprofile\t" + profile, "@XKV\tbest\tbalanced",
      "@XKV\tnm\t" + nm, "@XKV\tnr\t" + nr, "@XKV\tns\t" + ns,
      "@XKV\tswitch\tENABLE_FAST_CAMERA\ttrue\t快速相机\t立即生效",
      "@XKV\tprofile_item\tbalanced\t均衡方案\tfile", "@XKV\tprofile_item\tquality\t高质量\tlib"
    ].join("\n") + "\n";
  }
  async function main(){
    pass("首屏读取 state", args().length === 1 && T.pending[0].args === "state", JSON.stringify(args()));
    pass("初始 state 回调", respond("state", stateText("balanced", "file", 2, 3, "all")));
    pass("初始档位与风险已渲染", document.querySelector('#chips button[data-name="balanced"]').getAttribute("aria-current") === "true" && riskButton("file").getAttribute("aria-pressed") === "true", el("chips").innerHTML);

    // 档位：先打开只读预览；确认后才乐观选中、显示处理中胶囊，绘制后发桥。
    // 第三批把 pick() 改成预览入口，这里让旧进度回归按真实的两步交互走。
    document.querySelector('#chips button[data-name="quality"]').click();
    pass("点档位先打开只读预览且不进入忙碌态",
         document.documentElement.getAttribute("data-sheet") === "1" && el("sheetTitle").textContent === "切换档位预览" &&
         el("pvConfirm").disabled && document.querySelector('#chips button[data-name="balanced"]').getAttribute("aria-current") === "true" &&
         el("tileProfile").textContent === "balanced" && !actionPill() && !busy(), el("sheetLayer").className + " | " + el("pvHero").textContent);
    await sleep(100);
    pass("预览先请求 profile-preview quality，未发正式档位命令", args().length === 1 && args()[0] === "profile-preview quality" && !actionPill() && !busy(), JSON.stringify(args()));
    var pvOut = "@XKV\tpd_from\tbalanced\n@XKV\tpd_to\tquality\n@XKV\tpd_risk_now\tfile\n@XKV\tpd_risk_need\tlib\n" +
      "@XKV\tpd_risk_ok\t0\n@XKV\tpd_add\t1\n@XKV\tpd_rows\t1\n@XKV\tpd_skip\t1\n@XKV\tpd_skip_risk\t1\n" +
      "@XKV\tpdiff\tadd\tprop\tro.cam.quality = 1\n";
    pass("预览回包渲染差异并启用确认按钮", respond("profile-preview quality", pvOut) && !el("pvConfirm").disabled &&
         el("pvConfirm").textContent === "确认切换" && el("pvBody").textContent.indexOf("新增1") >= 0, el("pvConfirm").textContent + " | " + el("pvBody").textContent.slice(0, 100));
    el("pvConfirm").click();
    var pp = actionPill();
    pass("确认切档立即乐观选中且状态未等回包", document.querySelector('#chips button[data-name="quality"]').getAttribute("aria-current") === "true" && el("tileProfile").textContent === "quality", el("chips").innerHTML);
    pass("确认切档同步显示进度胶囊与忙碌标记", !!pp && pp.getAttribute("data-task") === "action:1" && pp.textContent.indexOf("正在切换档位：quality") >= 0 && busy(), el("tasks").innerHTML + " | " + el("tasks").textContent);
    pass("确认切档绘制前尚未发正式档位命令", args().length === 0, JSON.stringify(args()));
    await sleep(100);
    pass("绘制后才发出档位命令", args().length === 1 && args()[0] === "profile quality", JSON.stringify(args()));
    pass("档位成功后清胶囊并显示完成提示", respond("profile quality", "@XOK\tprofile\tquality\n") && !actionPill() && !busy() && el("toast").textContent === "已切到 quality" && el("tasks").hidden, el("tasks").outerHTML + " | " + el("toast").textContent);
    await sleep(100);
    pass("档位完成后的静默刷新", args().length === 1 && args()[0] === "state", JSON.stringify(args()));
    respond("state", stateText("quality", "file", 2, 3, "all"));

    // 风险等级：先显示新等级预览和进度，失败时保留错误原文，刷新后回真值。
    riskButton("lib").click();
    var rp = actionPill();
    pass("风险等级立即显示预览", riskButton("lib").getAttribute("aria-pressed") === "true" && riskButton("file").getAttribute("aria-pressed") === "false" && el("risknote").textContent.indexOf("lib：") === 0, el("risknote").textContent);
    pass("风险等级同步显示进度胶囊", !!rp && rp.getAttribute("data-task") === "action:2" && rp.textContent.indexOf("正在应用风险等级：lib") >= 0 && busy(), el("tasks").innerHTML);
    pass("风险等级绘制前尚未调用桥", args().length === 0, JSON.stringify(args()));
    await sleep(100);
    pass("绘制后发风险命令", args().length === 1 && args()[0] === "risk lib", JSON.stringify(args()));
    pass("风险失败回包并显示错误", respond("risk lib", "@XERR\t模拟风险应用失败\n") && !actionPill() && !busy() && el("toast").textContent === "模拟风险应用失败", el("toast").textContent);
    await sleep(100);
    pass("风险失败后静默刷新取真值", args().length === 1 && args()[0] === "state", JSON.stringify(args()));
    respond("state", stateText("quality", "file", 2, 3, "all"));
    pass("风险失败刷新后撤掉乐观预览", riskButton("file").getAttribute("aria-pressed") === "true" && el("risknote").textContent.indexOf("file：") === 0, el("risknote").textContent);

    // 多帧 / 降噪：用户输入本身就是即时反馈，长操作期间仍补进度胶囊与最终结果。
    el("nt-m").value = "4"; el("nt-y").value = "5";
    document.querySelector('#nt-scope button[data-scope="主摄"]').click();
    el("nt-apply").click();
    var tp = actionPill();
    pass("夜景调整同步显示进度胶囊", !!tp && tp.getAttribute("data-task") === "action:3" && tp.textContent.indexOf("正在应用多帧 / 降噪") >= 0 && busy(), el("tasks").innerHTML);
    pass("夜景调整绘制前尚未调用桥", args().length === 0, JSON.stringify(args()));
    await sleep(100);
    pass("绘制后按最新输入发调整命令", args().length === 1 && args()[0] === "tune 4 5 主摄", JSON.stringify(args()));
    pass("夜景调整成功有明确完成提示", respond("tune 4 5 主摄", "@XOK\ttune\t4\t5\t主摄\n") && !actionPill() && !busy() && el("toast").textContent === "多帧 / 降噪已应用" && el("tasks").hidden, el("toast").textContent + " | " + el("tasks").outerHTML);
    await sleep(100);
    pass("夜景调整完成后的静默刷新", args().length === 1 && args()[0] === "state", JSON.stringify(args()));
    respond("state", stateText("quality", "file", 4, 5, "主摄"));
    pass("夜景最终状态回填且胶囊无残留", el("nt-scope").querySelector('button[data-scope="主摄"]').getAttribute("aria-pressed") === "true" && !actionPill() && el("tasks").hidden, el("nt-scope").innerHTML);

    var failed = results.filter(function(x){ return x.indexOf("FAIL ") === 0; });
    var pre = document.createElement("pre");
    pre.id = "webui-test-results";
    pre.textContent = JSON.stringify(failed.length ? results : ["PASS ALL " + results.length + " assertions"]);
    document.body.appendChild(pre);
  }
  main().catch(function(e){
    var pre = document.createElement("pre");
    pre.id = "webui-test-results-fatal";
    pre.textContent = "FATAL " + (e && e.stack ? e.stack : String(e));
    document.body.appendChild(pre);
  });
})();
</script>
"""


def find_edge(explicit):
    candidates = [explicit] if explicit else []
    candidates += [
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        shutil.which("msedge"), shutil.which("microsoft-edge"),
        shutil.which("chrome"), shutil.which("chromium"),
    ]
    return next((x for x in candidates if x and Path(x).is_file()), None)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--edge")
    args = ap.parse_args()
    root = Path(__file__).resolve().parent.parent
    text = (root / "webroot" / "index.html").read_text(encoding="utf-8")
    if "<script>" not in text or "</body>" not in text:
        print("FAIL 页面缺少脚本或 body 结束标记", file=sys.stderr)
        return 1
    harness = text.replace("<script>", MOCK_JS + "<script>", 1).replace("</body>", TEST_JS + "\n</body>", 1)
    edge = find_edge(args.edge)
    if not edge:
        print("FAIL 未找到 Edge/Chrome", file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory(prefix="xcam-webui-action-") as td:
        page = Path(td) / "index-test.html"
        page.write_text(harness, encoding="utf-8")
        profile = Path(td) / "profile"
        profile.mkdir()
        proc = subprocess.run([edge, "--headless=new", "--no-sandbox", "--disable-gpu", "--no-first-run",
                               "--disable-background-networking", "--disable-component-update", "--disable-sync",
                               f"--user-data-dir={profile}", "--window-size=390,844", "--virtual-time-budget=60000",
                               "--dump-dom", page.as_uri()], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120)
        dom = proc.stdout.decode("utf-8", errors="replace")
        fatal = re.search(r'<pre id="webui-test-results-fatal">(.*?)</pre>', dom, re.S)
        if fatal:
            print("FAIL 测试脚本异常\n" + html.unescape(fatal.group(1)), file=sys.stderr)
            return 1
        found = re.search(r'<pre id="webui-test-results">(.*?)</pre>', dom, re.S)
        if not found:
            print("FAIL 未取得页面结果", file=sys.stderr)
            return 1
        lines = json.loads(html.unescape(found.group(1)))
        if len(lines) == 1 and lines[0].startswith("PASS ALL "):
            print(f"  ok   WebUI 耗时动作 {lines[0].split()[2]} 项断言")
            return 0
        for line in lines:
            print("  " + ("ok   " if line.startswith("PASS ") else "FAIL ") + line)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
