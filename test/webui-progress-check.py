#!/usr/bin/env python3
"""在真实 Edge 中加载 webroot/index.html，验证底部进度胶囊的 DOM 交互。

只使用 Python 标准库。测试脚本注入临时副本，不修改交付的页面；APatch 桥由页面内的
假对象代替，命令回调由测试主动触发。虚拟时间只用于加快 toast / 超时，不参与业务判断。
"""
import argparse
import html
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


TEST_JS = r"""
<script>
(function(){
  "use strict";
  var results = [];
  var clock = 1700000000000;
  Date.now = function(){ return clock; };
  function pass(name, ok, detail){ results.push((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " :: " + String(detail || ""))); }
  function sleep(ms){ return new Promise(function(resolve){ setTimeout(resolve, ms); }); }
  function advance(ms){ clock += ms; }
  function el(id){ return document.getElementById(id); }
  function text(id){ return el(id).textContent; }
  function cls(node){ return String(node.className || ""); }
  function pills(){ return Array.prototype.slice.call(document.querySelectorAll("#tasks .task-pill")); }
  function pill(id){
    return pills().filter(function(p){ return p.getAttribute("data-task") === id; })[0] || null;
  }
  function pending(){
    var out = mock.pending.slice(0);
    return out;
  }
  function respond(args, out){
    for (var i = 0; i < mock.pending.length; i++) {
      if (mock.pending[i].args === args) {
        var item = mock.pending.splice(i, 1)[0];
        item.cb(out);
        return true;
      }
    }
    return false;
  }
  var mock = window.__xcamTestBridge = {
    pending: [],
    calls: [],
    exec: function(cmd, cb){
      var p = cmd.indexOf(" webui ");
      var tail = p >= 0 ? cmd.slice(p + 7) : "";
      var end = tail.indexOf(" ||");
      var args = (end >= 0 ? tail.slice(0, end) : tail).trim();
      mock.calls.push(args);
      mock.pending.push({ args: args, cb: cb });
    }
  };
  window.APatch = { exec: mock.exec };

  async function main(){
    pass("初始任务容器隐藏", el("tasks").hidden && pills().length === 0, el("tasks").outerHTML);
    pass("进度与普通 toast 均不拦截指针", getComputedStyle(el("tasks")).pointerEvents === "none" && getComputedStyle(el("toast")).pointerEvents === "none", "pointer-events");
    pass("进度容器有无障碍状态语义", el("tasks").getAttribute("role") === "status" && el("tasks").getAttribute("aria-live") === "polite", el("tasks").outerHTML);
    pass("页面有内联 data URI favicon", /<link rel="icon" href="data:image\/svg\+xml,/.test(document.head.innerHTML), document.head.innerHTML.slice(0, 500));

    // A：LUT 与诊断同时运行；先结束诊断，LUT 继续逐秒计时。
    el("lut-m9").click();
    pass("M9 点击的同步阶段先画提示、不调用阻塞桥", pending().length === 0 && !el("tasks").hidden && !!pill("lut"), JSON.stringify(mock.pending.map(function(x){ return x.args; })) + " | " + el("tasks").outerHTML);
    pass("LUT 运行显示独立胶囊", !el("tasks").hidden && !!pill("lut") && pill("lut").querySelector(".task-label").textContent === "正在生成 M9 成片", el("tasks").innerHTML);
    pass("LUT 初始耗时为零", pill("lut").querySelector(".task-time").textContent === "已用 0s", pill("lut").textContent);
    pass("LUT 胶囊含旋转指示器", !!pill("lut").querySelector(".spinner"), pill("lut").innerHTML);
    var wheels = pill("lut").querySelectorAll(".task-clock .task-wheel");
    var wheelOk = wheels.length === 4;
    var durs = ["10000s", "1000s", "100s", "10s"];
    for (var wi = 0; wheelOk && wi < wheels.length; wi++) {
      if (wheels[wi].querySelectorAll(".task-wheel-track .task-glyph").length !== 10) wheelOk = false;
      if (wheels[wi].getAttribute("style").indexOf("--task-dur:" + durs[wi]) < 0) wheelOk = false;
      if (getComputedStyle(wheels[wi].querySelector(".task-wheel-track")).animationName !== "task-roll") wheelOk = false;
    }
    pass("LUT 胶囊含四位 CSS 字轮（各 10 个数字、按秒走字）", wheelOk, pill("lut").querySelector(".task-clock") ? pill("lut").querySelector(".task-clock").outerHTML.slice(0, 400) : "无 .task-clock");
    pass("M9 忙碌标签与两按钮互斥禁用", el("lut-m9").disabled && el("lut-m3").disabled && el("lut-m9").textContent === "正在生成 M9…" && el("lut-m3").textContent === "M3 调色最近一张照片", el("lut-m9").textContent + " | " + el("lut-m3").textContent);
    pass("LUT 开始立即给普通 toast", cls(el("toast")).indexOf("show") >= 0 && text("toast").indexOf("正在生成 M9 成片") >= 0, cls(el("toast")) + " | " + text("toast"));
    requestAnimationFrame(function(){
      pass("绘制帧中仍是处理中，执行桥等到帧后再启动", pending().length === 0 && !!pill("lut") && el("lut-m9").disabled, el("tasks").outerHTML);
    });
    await sleep(80);
    pass("M9 跨过绘制帧后只启动一次对应命令", pending().length === 1 && mock.pending[0].args === "lut m9", JSON.stringify(mock.pending.map(function(x){ return x.args; })));

    advance(300);
    await sleep(350);
    var tr = el("tasks").getBoundingClientRect(), sr = el("toast").getBoundingClientRect(), br = el("tabbar").getBoundingClientRect();
    pass("toast 与进度同时可见且不重叠", cls(el("toast")).indexOf("show") >= 0 && sr.bottom <= tr.top + 0.5, JSON.stringify({ toastBottom: sr.bottom, tasksTop: tr.top }));
    pass("进度胶囊不覆盖底栏", tr.bottom <= br.top + 0.5, JSON.stringify({ tasksBottom: tr.bottom, tabbarTop: br.top }));
    var tab = el("tabbar").querySelector("button");
    var tabRect = tab.getBoundingClientRect();
    var hit = document.elementFromPoint(tabRect.left + tabRect.width / 2, tabRect.top + tabRect.height / 2);
    pass("底栏按钮中心仍可被命中", !!hit && (hit === tab || tab.contains(hit)), hit ? hit.outerHTML.slice(0, 120) : "null");

    advance(2000);
    await sleep(1100);
    pass("LUT 已用时间逐秒更新", pill("lut").querySelector(".task-time").textContent === "已用 2s", pill("lut").textContent);
    var ones = pill("lut").querySelectorAll(".task-wheel-track")[3];
    var onesAnim = ones && ones.getAnimations ? ones.getAnimations() : [];
    pass("个位字轮相位已校准到已用毫秒数", onesAnim.length === 1 && onesAnim[0].currentTime >= 2000, onesAnim.length ? String(onesAnim[0].currentTime) : "无动画");

    el("diag").click();
    pass("诊断点击先显示处理中胶囊而不立即占用桥", pending().every(function(x){ return x.args !== "diag"; }) && !!pill("diag") && el("diag").disabled, JSON.stringify(mock.pending.map(function(x){ return x.args; })) + " | " + el("tasks").innerHTML);
    await sleep(80);
    pass("诊断点击发出后端命令", mock.pending.some(function(x){ return x.args === "diag"; }), JSON.stringify(mock.pending.map(function(x){ return x.args; })));
    pass("两任务并存为两颗可辨认胶囊", pills().length === 2 && !!pill("lut") && !!pill("diag") && pill("diag").querySelector(".task-label").textContent === "正在生成诊断包", el("tasks").innerHTML);
    pass("诊断按钮忙碌禁用并改标签", el("diag").disabled && el("diag").textContent === "正在生成诊断包…", el("diag").textContent);
    pass("诊断启动不清掉 LUT 的忙碌状态", el("lut-m9").disabled && el("lut-m3").disabled && el("lut-m9").textContent === "正在生成 M9…", el("lut-m9").textContent);
    advance(1700);
    await sleep(1100);
    pass("并发任务各算各的耗时", pill("lut").querySelector(".task-time").textContent === "已用 4s" && pill("diag").querySelector(".task-time").textContent === "已用 1s", (pill("lut") || {}).textContent + " | " + (pill("diag") || {}).textContent);
    tr = el("tasks").getBoundingClientRect(); sr = el("toast").getBoundingClientRect();
    pass("两颗胶囊时 toast 仍自动抬高不重叠", sr.bottom <= tr.top + 0.5, JSON.stringify({ toastBottom: sr.bottom, tasksTop: tr.top }));

    pass("诊断成功回调可触发", respond("diag", "@XOK\tdiag\t/sdcard/xcam-diag-20261222.txt"));
    pass("诊断完成只撤自己的胶囊", !pill("diag") && !!pill("lut") && pills().length === 1, el("tasks").innerHTML);
    pass("诊断完成恢复按钮和标签", !el("diag").disabled && el("diag").textContent === "生成诊断包", el("diag").textContent + " | " + el("diag").disabled);
    pass("诊断路径与耗时保留在卡片", text("diagnote") === "诊断包已生成：/sdcard/xcam-diag-20261222.txt（耗时 1s）", text("diagnote"));
    pass("诊断成功用普通完成 toast", text("toast") === "诊断包已生成" && cls(el("toast")).indexOf("err") < 0 && cls(el("toast")).indexOf("warn") < 0, cls(el("toast")) + " | " + text("toast"));
    pass("诊断先结束不解除 LUT 忙碌互斥", el("lut-m9").disabled && el("lut-m3").disabled && el("lut-m9").textContent === "正在生成 M9…", el("lut-m9").textContent);

    advance(1000);
    await sleep(1100);
    pass("对端任务结束后本任务继续计时", pill("lut").querySelector(".task-time").textContent === "已用 5s", pill("lut").textContent);
    pass("LUT indexed 回调可触发", respond("lut m9", "@XOK\tlut\t/storage/emulated/0/DCIM/Camera/IMG_m9.jpg\tindexed"));
    pass("LUT indexed 完成隐藏进度容器", el("tasks").hidden && pills().length === 0, el("tasks").outerHTML);
    pass("LUT 完成恢复两按钮原标签与可点", !el("lut-m9").disabled && !el("lut-m3").disabled && el("lut-m9").textContent === "M9 调色最近一张照片" && el("lut-m3").textContent === "M3 调色最近一张照片", el("lut-m9").textContent + " | " + el("lut-m3").textContent);
    pass("indexed 卡片留路径、已确认和耗时", text("lutnote").indexOf("IMG_m9.jpg") >= 0 && text("lutnote").indexOf("已加入媒体库（入库已确认）") >= 0 && text("lutnote").indexOf("耗时 5s") >= 0, text("lutnote"));
    pass("indexed toast 明确调色完成且只夸已确认入库", text("toast") === "M9 调色完成，已加入媒体库" && cls(el("toast")).indexOf("err") < 0 && cls(el("toast")).indexOf("warn") < 0, cls(el("toast")) + " | " + text("toast"));

    // B：诊断先开始，M3 后开始但先结束；M3 submitted 不冒充已入库，诊断错误原文透传。
    el("diag").click();
    restyle("diag");
    advance(1000);
    await sleep(50);
    el("lut-m3").click();
    pass("M3 忙碌标签且只锁两个 LUT 按钮", el("lut-m3").textContent === "正在生成 M3…" && el("lut-m9").disabled && el("lut-m3").disabled && el("diag").disabled, el("lut-m3").textContent);
    advance(1000);
    await sleep(1100);
    pass("诊断在前、M3 在后各自计时", pill("diag").querySelector(".task-time").textContent === "已用 2s" && pill("lut").querySelector(".task-time").textContent === "已用 1s", (pill("diag") || {}).textContent + " | " + (pill("lut") || {}).textContent);
    var special = "/sdcard/DCIM/Camera/相册 O'Brien (M3).jpg";
    pass("M3 submitted 回调可触发", respond("lut m3", "@XOK\tlut\t" + special + "\tsubmitted"));
    pass("M3 先结束不撤掉诊断胶囊", !pill("lut") && !!pill("diag") && el("tasks").hidden === false && el("diag").disabled, el("tasks").innerHTML);
    pass("M3 结束恢复两按钮，诊断保持忙碌", !el("lut-m9").disabled && !el("lut-m3").disabled && el("lut-m9").textContent === "M9 调色最近一张照片" && el("lut-m3").textContent === "M3 调色最近一张照片" && el("diag").disabled, el("diag").textContent);
    pass("submitted 卡片保留特殊路径并注明待确认", text("lutnote").indexOf(special) >= 0 && text("lutnote").indexOf("已通知媒体库，等待系统确认") >= 0 && text("lutnote").indexOf("耗时 1s") >= 0, text("lutnote"));
    pass("submitted 用告警色且不声称入库", text("toast") === "成片已生成，已通知媒体库" && cls(el("toast")).indexOf("warn") >= 0 && cls(el("toast")).indexOf("err") < 0, cls(el("toast")) + " | " + text("toast"));
    advance(1000);
    await sleep(1100);
    var rawErr = "保存诊断包失败：/sdcard 空间不足";
    pass("诊断普通错误回调可触发", respond("diag", "@XERR\t" + rawErr));
    pass("诊断错误原文与耗时不丢失", text("diagnote") === "生成失败：" + rawErr + "（耗时 3s）", text("diagnote"));
    pass("诊断错误 toast 为错误色并透传原文", text("toast") === rawErr && cls(el("toast")).indexOf("err") >= 0, cls(el("toast")) + " | " + text("toast"));
    pass("诊断错误后仍清理干净", el("tasks").hidden && !el("diag").disabled && el("diag").textContent === "生成诊断包", el("tasks").outerHTML + " | " + el("diag").textContent);

    // C：failed、原生失败、未知状态、桥不可用均在 finally 中恢复，不残留计时器。
    el("lut-m9").click();
    await sleep(100);
    pass("LUT failed 回调可触发", respond("lut m9", "@XOK\tlut\t/sdcard/DCIM/Camera/BAD_m9.jpg\tfailed"));
    pass("failed 卡片保留成片路径与重试说明", text("lutnote").indexOf("BAD_m9.jpg") >= 0 && text("lutnote").indexOf("媒体库登记失败") >= 0 && text("lutnote").indexOf("相册刷新媒体库后重试") >= 0 && text("lutnote").indexOf("耗时 0s") >= 0, text("lutnote"));
    pass("failed toast 明说登记失败且为错误色", text("toast") === "M9 成片已生成，但媒体库登记失败" && cls(el("toast")).indexOf("err") >= 0, cls(el("toast")) + " | " + text("toast"));
    pass("failed 也恢复按钮并隐藏胶囊", el("tasks").hidden && !el("lut-m9").disabled && !el("lut-m3").disabled && !el("diag").disabled, el("tasks").outerHTML);

    el("lut-m3").click();
    await sleep(100);
    var nativeErr = "输入不是有效 JPEG";
    pass("LUT native 错误回调可触发", respond("lut m3", "@XERR\t" + nativeErr));
    pass("原生失败原文进入卡片并恢复", text("lutnote") === "调色失败：" + nativeErr + "（耗时 0s）" && text("toast") === nativeErr && cls(el("toast")).indexOf("err") >= 0 && el("tasks").hidden && !el("lut-m9").disabled && el("lut-m3").textContent === "M3 调色最近一张照片", text("lutnote") + " | " + text("toast"));
    pass("原生失败不产生任何额外扫描请求", !mock.pending.some(function(x){ return x.args === "lut m3"; }), JSON.stringify(mock.pending.map(function(x){ return x.args; })));

    el("lut-m9").click();
    await sleep(100);
    respond("lut m9", "@XOK\tlut\t/sdcard/DCIM/Camera/OLD_m9.jpg");
    pass("旧三列协议不冒充三态，状态未知诚实提示", text("lutnote").indexOf("未收到媒体库登记状态") >= 0 && text("toast") === "M9 成片已生成，媒体库状态未知" && cls(el("toast")).indexOf("warn") >= 0 && el("tasks").hidden, text("lutnote") + " | " + cls(el("toast")));

    var saved = window.APatch;
    window.APatch = null;
    el("lut-m3").click();
    await sleep(80);
    pass("无执行桥时 LUT 立即清理，不残留 300 秒计时器", el("tasks").hidden && !el("lut-m9").disabled && !el("lut-m3").disabled && text("lutnote") === "调色失败：WebUI 桥不可用（耗时 0s）" && text("toast") === "WebUI 桥不可用", text("lutnote") + " | " + text("toast"));
    el("diag").click();
    pass("无执行桥时诊断先留下处理中提示", !!pill("diag") && el("diag").disabled, el("tasks").outerHTML);
    await sleep(80);
    pass("无执行桥时诊断立即清理并恢复", el("tasks").hidden && !el("diag").disabled && text("diagnote") === "生成失败：WebUI 桥不可用（耗时 0s）" && text("toast") === "WebUI 桥不可用" && el("diag").textContent === "生成诊断包", text("diagnote"));
    window.APatch = saved;

    // D：真实计时器到点。诊断 120 秒、LUT 300 秒；迟到的桥回调不得改结果或再次清任务。
    mock.pending.length = 0;
    el("diag").click();
    advance(120000);
    await sleep(120100);
    var diagTimeout = "等待超过 2 分钟；诊断包可能仍在后台生成，请稍后检查";
    pass("诊断到 120 秒超时并给出可读说明", text("diagnote") === "生成失败：" + diagTimeout + "（耗时 120s）" && text("toast") === diagTimeout && cls(el("toast")).indexOf("err") >= 0, text("diagnote") + " | " + text("toast"));
    pass("诊断超时撤胶囊且按钮恢复", el("tasks").hidden && !el("diag").disabled && el("diag").textContent === "生成诊断包", el("tasks").outerHTML + " | " + el("diag").textContent);
    respond("diag", "@XOK\tdiag\t/sdcard/late.txt");
    pass("诊断迟到回调被忽略", text("diagnote").indexOf(diagTimeout) >= 0 && el("tasks").hidden && !el("diag").disabled, text("diagnote"));

    mock.pending.length = 0;
    el("lut-m9").click();
    advance(300000);
    await sleep(300100);
    var lutTimeout = "等待超过 5 分钟；处理可能仍在手机后台继续，请稍后检查输出文件。";
    pass("LUT 到 300 秒超时并给出可读说明", text("lutnote") === "调色失败：" + lutTimeout + "（耗时 300s）" && text("toast") === lutTimeout && cls(el("toast")).indexOf("err") >= 0, text("lutnote") + " | " + text("toast"));
    pass("LUT 超时撤胶囊且两按钮恢复", el("tasks").hidden && !el("lut-m9").disabled && !el("lut-m3").disabled && el("lut-m9").textContent === "M9 调色最近一张照片" && el("lut-m3").textContent === "M3 调色最近一张照片", el("tasks").outerHTML + " | " + el("lut-m9").textContent);
    respond("lut m9", "@XOK\tlut\t/sdcard/late_m9.jpg\tindexed");
    pass("LUT 迟到回调被忽略", text("lutnote").indexOf(lutTimeout) >= 0 && el("tasks").hidden && !el("lut-m9").disabled, text("lutnote"));

    // 两任务全部结束后再启动一次，确认共享 interval 可重新建立并正常计时。
    clock += 1000;
    el("lut-m3").click();
    advance(1500);
    await sleep(1100);
    pass("全部结束后的下一次任务重新建立计时", pills().length === 1 && pill("lut").querySelector(".task-time").textContent === "已用 1s", el("tasks").innerHTML);
    respond("lut m3", "@XOK\tlut\t/sdcard/final_m3.jpg\tindexed");
    pass("最终收尾无残留", el("tasks").hidden && pills().length === 0 && !el("lut-m9").disabled && !el("lut-m3").disabled && !el("diag").disabled, el("tasks").outerHTML);

    var failed = results.filter(function(x){ return x.indexOf("FAIL ") === 0; });
    var pre = document.createElement("pre");
    pre.id = "webui-test-results";
    pre.textContent = JSON.stringify(failed.length ? results : ["PASS ALL " + results.length + " assertions"]);
    document.body.appendChild(pre);
  }
  // 场景 B 开始前把上一个场景留下的 toast 收掉，避免把 A 的文案当成 B 的初始状态。
  function restyle(){ /* 只等待现有 toast 计时即可，无需改文案 */ }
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
        shutil.which("msedge"),
        shutil.which("microsoft-edge"),
        shutil.which("google-chrome"),
        shutil.which("chromium"),
    ]
    for item in candidates:
        if item and Path(item).is_file():
            return item
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--edge", help="Edge/Chrome 可执行文件路径")
    ap.add_argument("--width", type=int, default=390)
    ap.add_argument("--height", type=int, default=844)
    ap.add_argument("--keep-html", help="保留注入后的测试页到指定路径")
    args = ap.parse_args()

    root = Path(__file__).resolve().parent.parent
    source = root / "webroot" / "index.html"
    html_text = source.read_text(encoding="utf-8")
    if "</body>" not in html_text:
        print("FAIL 页面缺少 </body>", file=sys.stderr)
        return 1
    harness = html_text.replace("</body>", TEST_JS + "\n</body>")
    edge = find_edge(args.edge)
    if not edge:
        print("FAIL 未找到 Edge/Chrome，无法运行真实页面交互检查", file=sys.stderr)
        return 2

    with tempfile.TemporaryDirectory(prefix="xcam-webui-progress-") as td:
        td_path = Path(td)
        page = td_path / "index-test.html"
        page.write_text(harness, encoding="utf-8")
        if args.keep_html:
            Path(args.keep_html).write_text(harness, encoding="utf-8")
        profile = td_path / "edge-profile"
        profile.mkdir()
        cmd = [
            edge, "--headless=new", "--no-sandbox", "--disable-gpu", "--no-first-run",
            "--disable-background-networking", "--disable-component-update", "--disable-sync",
            f"--user-data-dir={profile}", f"--window-size={args.width},{args.height}",
            "--virtual-time-budget=600000", "--dump-dom", page.as_uri(),
        ]
        proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120)
        dom = proc.stdout.decode("utf-8", errors="replace")
        fatal = re.search(r'<pre id="webui-test-results-fatal">(.*?)</pre>', dom, re.S)
        if fatal:
            print("FAIL 测试脚本异常\n" + html.unescape(fatal.group(1)), file=sys.stderr)
            return 1
        found = re.search(r'<pre id="webui-test-results">(.*?)</pre>', dom, re.S)
        if not found:
            tail = proc.stderr.decode("utf-8", errors="replace")[-1000:]
            print(f"FAIL 未取得页面结果（exit={proc.returncode}, dom={len(dom)} bytes）\n{tail}", file=sys.stderr)
            return 1
        lines = json.loads(html.unescape(found.group(1)))
        if len(lines) == 1 and lines[0].startswith("PASS ALL "):
            count = int(lines[0].split()[2])
            print(f"  ok   真实页面交互 {count} 项断言（{args.width}x{args.height}）")
            return 0
        for line in lines:
            print("  " + ("ok   " if line.startswith("PASS ") else "FAIL ") + line)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
