#!/usr/bin/env python3
"""真实浏览器里的开关竞态回归：快速连点合并、不同键并行、回包串行与失败回滚。

只在临时 HTML 中替换执行桥；正式页面不被修改。命令回调由测试脚本显式触发。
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
  var test = window.__xcamSwitchTest = { pending: [], calls: [], exec: function(cmd, cb){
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
  var T = window.__xcamSwitchTest;
  var results = [];
  function pass(name, ok, detail){ results.push((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " :: " + String(detail || ""))); }
  function sleep(ms){ return new Promise(function(resolve){ setTimeout(resolve, ms); }); }
  function by(key){ return document.querySelector('#switches button.sw[data-switch="' + key + '"]'); }
  function reco(){ return document.querySelector('#reco button.sw'); }
  function pill(id){ return document.querySelector('#tasks .task-pill[data-task="' + id + '"]'); }
  function args(){ return T.pending.map(function(x){ return x.args; }); }
  function respond(want, out){
    for (var i = 0; i < T.pending.length; i++) {
      if (T.pending[i].args === want) { T.pending.splice(i, 1)[0].cb(out); return true; }
    }
    return false;
  }
  function stateText(a, b, enabled){
    return [
      "@XKV\tprotocol\t1", "@XKV\tversion\tv1.8.1", "@XKV\tmodel\tTest Phone",
      "@XKV\tplatform\ttest", "@XKV\tchip\ttest-chip", "@XKV\tdevice\ttest",
      "@XKV\tandroid\t15", "@XKV\tmiui\t2", "@XKV\tsoc\t8", "@XKV\tcampkg\tcom.android.camera",
      "@XKV\tcamver\t5.1", "@XKV\thal\theld.so:abc", "@XKV\tenabled\t" + (enabled ? "true" : "false"),
      "@XKV\trisk\tfile", "@XKV\tprofile\tbalanced", "@XKV\tbest\tbalanced", "@XKV\tnm\t2", "@XKV\tnr\t3", "@XKV\tns\tall",
      "@XKV\tswitch\tENABLE_FAST_CAMERA\t" + (a ? "true" : "false") + "\t快速相机\t立即生效",
      "@XKV\tswitch\tENABLE_HDR\t" + (b ? "true" : "false") + "\tHDR 增强\t重启后生效",
      "@XKV\tprofile_item\tbalanced\t均衡方案\tfile", "@XKV\tprofile_item\tquality\t高质量\tlib"
    ].join("\n") + "\n";
  }
  async function main(){
    pass("首屏读取 state", args().length === 1 && T.pending[0].args === "state", JSON.stringify(args()));
    pass("初始 state 回调", respond("state", stateText(true, false, false)));
    pass("两个开关按协议渲染", !!by("ENABLE_FAST_CAMERA") && !!by("ENABLE_HDR") && by("ENABLE_FAST_CAMERA").getAttribute("aria-checked") === "true" && by("ENABLE_HDR").getAttribute("aria-checked") === "false", document.getElementById("switches").innerHTML);
    pass("初始推荐开关开启", reco().getAttribute("aria-checked") === "true", reco().outerHTML);

    // 模块未启用：快速三连点只保留最终 false，并且只发一次 enable。
    by("ENABLE_FAST_CAMERA").click();
    by("ENABLE_FAST_CAMERA").click();
    by("ENABLE_FAST_CAMERA").click();
    pass("连点立即显示乐观值", by("ENABLE_FAST_CAMERA").getAttribute("aria-checked") === "false" && by("ENABLE_FAST_CAMERA").style.opacity === "0.55", by("ENABLE_FAST_CAMERA").outerHTML);
    pass("点击开关立即出现对应进度胶囊", !!pill("sw:ENABLE_FAST_CAMERA") && pill("sw:ENABLE_FAST_CAMERA").textContent.indexOf("正在保存：快速相机") >= 0, document.getElementById("tasks").innerHTML);
    await sleep(220);
    pass("去抖后只请求自动启用", args().length === 1 && args()[0] === "enable", JSON.stringify(args()));
    pass("等待自动启用时有启用进度提示", !!pill("enable") && pill("enable").textContent.indexOf("正在启用模块") >= 0, document.getElementById("tasks").innerHTML);
    by("ENABLE_HDR").click();
    await sleep(220);
    pass("不同开关复用同一轮启用", args().length === 1 && args()[0] === "enable" && by("ENABLE_HDR").getAttribute("aria-checked") === "true", JSON.stringify(args()));
    pass("启用成功回包", respond("enable", "@XOK\tenable\n"));
    pass("启用完成后只留仍在处理的开关胶囊", !pill("enable") && !!pill("sw:ENABLE_FAST_CAMERA") && !!pill("sw:ENABLE_HDR"), document.getElementById("tasks").innerHTML);
    pass("启用后两键各发最终值且无中间值", args().length === 2 && args().indexOf("toggle ENABLE_FAST_CAMERA off") >= 0 && args().indexOf("toggle ENABLE_HDR on") >= 0, JSON.stringify(args()));
    pass("HDR 先完成不解除快速相机的等待", respond("toggle ENABLE_HDR on", "@XOK\ttoggle\n") && by("ENABLE_HDR").style.opacity === "" && by("ENABLE_HDR").getAttribute("aria-checked") === "true" && by("ENABLE_FAST_CAMERA").style.opacity === "0.55", by("ENABLE_HDR").outerHTML + " | " + by("ENABLE_FAST_CAMERA").outerHTML);
    pass("先完成的开关移除自己的胶囊", !pill("sw:ENABLE_HDR") && !!pill("sw:ENABLE_FAST_CAMERA"), document.getElementById("tasks").innerHTML);
    pass("HDR 独立完成不回跳仍在途的快速相机", by("ENABLE_FAST_CAMERA").getAttribute("aria-checked") === "false" && args().length === 1, JSON.stringify(args()) + " | " + by("ENABLE_FAST_CAMERA").outerHTML);
    pass("快速相机完成回包", respond("toggle ENABLE_FAST_CAMERA off", "@XOK\ttoggle\n") && by("ENABLE_FAST_CAMERA").style.opacity === "" && by("ENABLE_FAST_CAMERA").getAttribute("aria-checked") === "false", by("ENABLE_FAST_CAMERA").outerHTML);
    await sleep(600);
    pass("成功后静默刷新 state", args().length === 1 && args()[0] === "state", JSON.stringify(args()));
    respond("state", stateText(false, true, true));
    pass("刷新真实值不打回已成功开关", by("ENABLE_FAST_CAMERA").getAttribute("aria-checked") === "false" && by("ENABLE_HDR").getAttribute("aria-checked") === "true", document.getElementById("switches").innerHTML);

    // 同键已有请求在途：新目标不同则等旧回包后只补发最新值。
    by("ENABLE_FAST_CAMERA").click();
    await sleep(220);
    pass("在途请求只发一次", args().length === 1 && args()[0] === "toggle ENABLE_FAST_CAMERA on", JSON.stringify(args()));
    by("ENABLE_FAST_CAMERA").click();
    await sleep(220);
    pass("在途期间再点不并发、不回退界面", by("ENABLE_FAST_CAMERA").getAttribute("aria-checked") === "false" && args().length === 1, JSON.stringify(args()) + " | " + by("ENABLE_FAST_CAMERA").outerHTML);
    pass("旧请求成功回调", respond("toggle ENABLE_FAST_CAMERA on", "@XOK\ttoggle\n"));
    pass("旧回包不确认过时目标，立即补发最新值", args().length === 1 && args()[0] === "toggle ENABLE_FAST_CAMERA off" && by("ENABLE_FAST_CAMERA").getAttribute("aria-checked") === "false" && by("ENABLE_FAST_CAMERA").style.opacity === "0.55", JSON.stringify(args()) + " | " + by("ENABLE_FAST_CAMERA").outerHTML);
    pass("最新请求成功并落定", respond("toggle ENABLE_FAST_CAMERA off", "@XOK\ttoggle\n") && by("ENABLE_FAST_CAMERA").style.opacity === "" && by("ENABLE_FAST_CAMERA").getAttribute("aria-checked") === "false", by("ENABLE_FAST_CAMERA").outerHTML);

    // 后端失败：只撤回仍是最新目标的键到上次确认值，并透传错误原文。
    by("ENABLE_HDR").click();
    await sleep(220);
    pass("失败场景请求已发", args().length === 1 && args()[0] === "toggle ENABLE_HDR off", JSON.stringify(args()));
    pass("错误回包可触发", respond("toggle ENABLE_HDR off", "@XERR\t模拟写入失败\n"));
    pass("失败回滚到服务端确认值并解除等待", by("ENABLE_HDR").getAttribute("aria-checked") === "true" && by("ENABLE_HDR").style.opacity === "" && document.getElementById("toast").textContent.indexOf("模拟写入失败") >= 0, by("ENABLE_HDR").outerHTML + " | " + document.getElementById("toast").textContent);
    pass("失败同时移除对应开关胶囊", !pill("sw:ENABLE_HDR"), document.getElementById("tasks").innerHTML);

    reco().click();
    await sleep(220);
    pass("推荐开关使用同一串行队列", args().length === 1 && args()[0] === "recommend off", JSON.stringify(args()));
    pass("推荐开关成功落定", respond("recommend off", "@XOK\trecommend\n") && reco().getAttribute("aria-checked") === "false" && reco().style.opacity === "", reco().outerHTML);
    pass("全部开关落定后无残留胶囊", document.querySelectorAll("#tasks .task-pill").length === 0 && document.getElementById("tasks").hidden, document.getElementById("tasks").outerHTML);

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
    candidates = [explicit, shutil.which("msedge"), shutil.which("microsoft-edge"), shutil.which("chrome"),
                  r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
                  r"C:\Program Files\Microsoft\Edge\Application\msedge.exe", shutil.which("chromium")]
    return next((x for x in candidates if x and Path(x).is_file()), None)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--edge")
    args = ap.parse_args()
    root = Path(__file__).resolve().parent.parent
    text = (root / "webroot" / "index.html").read_text(encoding="utf-8")
    if text.count("<script>") < 1 or "</body>" not in text:
        print("FAIL 页面缺少脚本或 body 结束标记", file=sys.stderr)
        return 1
    harness = text.replace("<script>", MOCK_JS + "<script>", 1).replace("</body>", TEST_JS + "\n</body>", 1)
    edge = find_edge(args.edge)
    if not edge:
        print("FAIL 未找到 Edge/Chrome", file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory(prefix="xcam-webui-switch-") as td:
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
            print(f"  ok   WebUI 开关竞态 {lines[0].split()[2]} 项断言")
            return 0
        for line in lines:
            print("  " + ("ok   " if line.startswith("PASS ") else "FAIL ") + line)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
