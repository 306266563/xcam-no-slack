#!/usr/bin/env python3
"""真实无头 Edge 的预检卡 / 最近应用卡 / 脱敏导出回归。

只向临时副本注入内存桥，不改正式页面，不连接设备、不联网、不写 /sdcard。
覆盖：预检加载与成功、预检失败不阻断确认、最近应用渲染、导出成功与失败恢复、损坏账本不展示坏行。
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
  var test = window.__xcamPlanTest = { calls: [], pending: [], exec: function(cmd, cb){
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
  "use strict";
  var T = window.__xcamPlanTest, results = [];
  function pass(name, ok, detail){ results.push((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " :: " + String(detail || ""))); }
  function sleep(ms){ return new Promise(function(resolve){ setTimeout(resolve, ms); }); }
  function el(id){ return document.getElementById(id); }
  function norm(node){ return String(node && node.textContent || "").replace(/\s+/g, " ").trim(); }
  function hasPending(args){ return T.pending.some(function(x){ return x.args === args; }); }
  function names(){ return T.pending.map(function(x){ return x.args; }).join(" | "); }
  function respond(args, out){
    var matched = T.pending.filter(function(x){ return x.args === args; });
    T.pending = T.pending.filter(function(x){ return x.args !== args; });
    for (var i = 0; i < matched.length; i++) {
      matched[i].cb(out);
    }
    return matched.length > 0;
  }
  async function waitPending(args, ms){
    var waited = 0;
    while (!hasPending(args) && waited < (ms || 3000)) { await sleep(20); waited += 20; }
    return hasPending(args);
  }
  var STATE = [
    "@XKV\tversion\tv1.8.10", "@XKV\tmodel\tXiaomi 15", "@XKV\tdevice\tpolaris",
    "@XKV\tplatform\txaga", "@XKV\tchip\tsm8650", "@XKV\tandroid\t15",
    "@XKV\tmiui\tOS2.0.1", "@XKV\tcampkg\tcom.android.camera", "@XKV\tcamver\t5.3.0",
    "@XKV\thal\tlibcam.hal.so", "@XKV\tenabled\ttrue", "@XKV\trisk\tsafe",
    "@XKV\tprofile\tbalanced", "@XKV\tbest\tbalanced", "@XKV\tnm\t0", "@XKV\tnr\t0",
    "@XKV\tns\tall", "@XKV\tlast\tprofile balanced",
    "@XKV\tprofile_item\tbalanced\t平衡\tfile", "@XKV\tprofile_item\tmax\t极限\tlib",
    "@XKV\tswitch\tENABLE_FAST_CAMERA\ttrue\t快速启动\t立即生效"
  ].join("\n");
  var PREVIEW = [
    "@XKV\tpd_from\tbalanced", "@XKV\tpd_to\tmax", "@XKV\tpd_risk_now\tsafe",
    "@XKV\tpd_risk_need\tlib", "@XKV\tpd_risk_ok\t0", "@XKV\tpd_add\t1",
    "@XKV\tpd_change\t1", "@XKV\tpd_remove\t0", "@XKV\tpd_remove_prop\t0",
    "@XKV\tpd_remove_file\t0", "@XKV\tpd_same\t1", "@XKV\tpd_skip\t1",
    "@XKV\tpd_skip_risk\t1", "@XKV\tpd_skip_switch\t0", "@XKV\tpd_reboot\t1",
    "@XKV\tpd_rows\t2", "@XKV\tpd_more\t0", "@XKV\tpdiff\tadd\tprop\t新增属性",
    "@XKV\tpdiff\tchange\tfile\t改写温控"
  ].join("\n");
  var PLAN_OK = [
    "@XKV\tplrow\tchanged\tprop\tprimary\tmax\t-\tpersist.vendor.camera.enable\tcamera.enable\tv:1\tv:0\tv:1\t预计可写",
    "@XKV\tplrow\tblocked\tprop\tenhance\tmax\tenable_fast\tpersist.vendor.camera.fast\tfast\tv:1\tv:0\tv:0\t风险等级不足",
    "@XKV\tplrow\tpending\tthermal\tprimary\tmax\t-\tthermal.xml\ttrip_point\tv:80\tv:0\tv:0\t待合并",
    "@XKV\tpl_total\t1\t1\t1\t1\t1\t1\t3\t0"
  ].join("\n");
  var REPORT_OK = [
    "@XKV\tar_run\t2026-12-25 17:00:01\tapply",
    "@XKV\tar_scope\tprimary\tmax\t-\t1\t1\t1\t1\t1\t1",
    "@XKV\tar_row\t3\t2026-12-25 17:00:01\t3\tprimary\tmax\t-\tprop\tpersist.vendor.camera.enable\tcamera.enable\tv:1\tv:0\tv:1\tchanged\t写入并回读一致",
    "@XKV\tar_state\tok", "@XKV\tar_more\t0"
  ].join("\n");

  async function main(){
    pass("页面启动后请求 state", await waitPending("state"), names());
    respond("state", STATE);
    await sleep(50);
    var chip = document.querySelector('#chips button[data-name="max"]');
    pass("目标档位按钮已渲染", !!chip, el("chips") && el("chips").innerHTML.slice(0, 160));
    if (!chip) throw new Error("找不到 max 档位按钮");

    // ---------- A. 预检成功 ----------
    chip.click();
    pass("点击档位先请求只读预览", await waitPending("profile-preview max"), names());
    pass("预览回包前不会提前请求预检", !hasPending("profile-plan max"), names());
    respond("profile-preview max", PREVIEW);
    pass("预览完成后立即异步请求预检", await waitPending("profile-plan max"), names());
    var plan = el("pvPlan");
    pass("预检卡已插入并显示读取中状态", !!plan && norm(plan).indexOf("本机只读预检") >= 0 && norm(plan).indexOf("不会写入") >= 0, norm(plan));
    pass("预检等待时不阻断档位确认", el("pvConfirm").disabled === false && el("pvConfirm").textContent === "确认切换", el("pvConfirm").disabled + " | " + el("pvConfirm").textContent);
    pass("未回包时没有伪造预检数字", !!plan && !plan.querySelector(".pv-plan-counts") && !plan.querySelector(".pv-row"), plan && plan.innerHTML);
    respond("profile-plan max", PLAN_OK);
    await sleep(40);
    var counts = norm(plan.querySelector(".pv-plan-counts"));
    var wantCounts = "预计改值1同值1拦截1缺项1失败1待合并1";
    pass("预检六类计数逐项展示", plan.querySelectorAll(".pv-count").length === 6 && counts === wantCounts, counts);
    var planRows = Array.prototype.slice.call(plan.querySelectorAll(".pv-row"));
    pass("预检逐条列出三类样例", planRows.length === 3 && norm(planRows[0]).indexOf("预计改值") === 0 && norm(planRows[1]).indexOf("拦截") === 0 && norm(planRows[2]).indexOf("待合并") === 0, planRows.map(norm).join(" || "));
    pass("预检行显示对象、期望值与真实当前值", norm(planRows[0]).indexOf("persist.vendor.camera.enable") >= 0 && norm(planRows[0]).indexOf("camera.enable") >= 0 && norm(planRows[0]).indexOf("→ 1（当前 0）") >= 0 && norm(planRows[0]).indexOf("预计可写") >= 0, norm(planRows[0]));
    pass("增强档行保留触发开关与拦截原因", norm(planRows[1]).indexOf("max / enable_fast") >= 0 && norm(planRows[1]).indexOf("风险等级不足") >= 0, norm(planRows[1]));
    pass("预检说明强调只读且不保证写成功", norm(plan).indexOf("没有写入任何属性或文件") >= 0 && norm(plan).indexOf("以实际应用为准") >= 0, norm(plan));
    pass("预检成功仍保持确认可用且没有偷偷应用", el("pvConfirm").disabled === false && T.calls.indexOf("profile max") < 0 && !hasPending("profile max"), T.calls.join(" | "));

    // ---------- B. 预检失败隔离 ----------
    el("pvCancel").click();
    await sleep(300);
    chip.click();
    pass("再次打开重新请求预览", await waitPending("profile-preview max"), names());
    respond("profile-preview max", PREVIEW);
    pass("再次进入请求新的预检", await waitPending("profile-plan max"), names());
    respond("profile-plan max", "@XERR\t预检后端暂不可用");
    await sleep(40);
    plan = el("pvPlan");
    pass("预检失败只替换预检卡并保留原因", !!plan && norm(plan).indexOf("预检暂不可用（预检后端暂不可用）") >= 0 && norm(plan).indexOf("不影响切换") >= 0 && !plan.querySelector(".pv-plan-counts"), norm(plan));
    pass("预检失败不阻断档位确认", el("pvConfirm").disabled === false && el("pvConfirm").textContent === "确认切换" && norm(el("pvBody")).indexOf("当前风险等级不足") >= 0 && norm(el("pvBody")).indexOf("新增") >= 0, el("pvConfirm").disabled + " | " + el("pvConfirm").textContent + " | " + norm(el("pvBody")).slice(0, 100));

    // ---------- C. 最近应用与导出 ----------
    el("pvCancel").click();
    await sleep(300);
    el("open-diag").click();
    pass("打开诊断弹层自动请求最近应用", await waitPending("apply-report"), names());
    pass("回包前显示读取中且不伪造结果", norm(el("arBody")) === "正在读取最近一轮应用事实…" && !el("arBody").querySelector(".pv-row"), norm(el("arBody")));
    respond("apply-report", REPORT_OK);
    await sleep(40);
    var ar = el("arBody"), at = norm(ar);
    pass("最近应用显示轮次、阶段与主档六类计数", at.indexOf("最近一轮：2026-12-25 17:00:01 · 阶段 apply") >= 0 && at.indexOf("primary · max") >= 0 && at.indexOf("改值 1 · 同值 1 · 拦截 1 · 缺项 1 · 失败 1 · 待合并 1") >= 0, at);
    var arRows = Array.prototype.slice.call(ar.querySelectorAll(".pv-row"));
    pass("最近应用逐条显示目标、回读变化与原因", arRows.length === 1 && norm(arRows[0]).indexOf("#3 primary") >= 0 && norm(arRows[0]).indexOf("persist.vendor.camera.enable · camera.enable") >= 0 && norm(arRows[0]).indexOf("期望 1 · 0 → 1 · 写入并回读一致") >= 0, arRows.map(norm).join(" || "));
    pass("完整账本不显示损坏或不完整提示", at.indexOf("不完整") < 0 && at.indexOf("损坏") < 0 && at.indexOf("尚未") < 0, at);

    el("arExport").click();
    pass("点击导出立即禁用按钮并显示进行中", el("arExport").disabled === true && norm(el("arNote")) === "正在导出最近应用报告…", el("arExport").disabled + " | " + norm(el("arNote")));
    pass("导出请求发往 apply-export", await waitPending("apply-export"), names());
    respond("apply-export", "@XOK\tapply-export\t/sdcard/xcam-apply-report-test.txt");
    await sleep(30);
    pass("导出成功恢复按钮并显示实际路径", el("arExport").disabled === false && norm(el("arNote")) === "已导出脱敏应用报告：/sdcard/xcam-apply-report-test.txt", el("arExport").disabled + " | " + norm(el("arNote")));

    el("arExport").click();
    pass("再次导出发出新请求", await waitPending("apply-export"), names());
    respond("apply-export", "@XERR\t存储不可写");
    await sleep(30);
    pass("导出失败显示原因并恢复按钮", el("arExport").disabled === false && norm(el("arNote")) === "导出失败：存储不可写", el("arExport").disabled + " | " + norm(el("arNote")));

    // ---------- D. 损坏账本整份降级 ----------
    document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true }));
    await sleep(300);
    pass("导出后 Esc 关闭诊断弹层", el("sheetLayer").hidden === true, el("sheetLayer").className + " | " + el("app").inert);
    el("open-diag").click();
    var reopened = await waitPending("apply-report", 800);
    if (!reopened) { await sleep(80); el("open-diag").click(); reopened = await waitPending("apply-report", 800); }
    pass("重新打开诊断再次请求最近应用", reopened, "pending=[" + names() + "] hidden=" + el("sheetLayer").hidden + " inert=" + el("app").inert);
    respond("apply-report", [
      "@XKV\tar_run\t2026-12-25 17:05:00\tapply",
      "@XKV\tar_scope\tprimary\tmax\t-\t1\t1\t0\t0\t0\t0",
      "@XKV\tar_state\tcorrupt\t含坏行 1", "@XKV\tar_more\t0"
    ].join("\n"));
    await sleep(40);
    ar = el("arBody");
    pass("损坏账本显示整份降级提示", norm(ar).indexOf("损坏或不识别") >= 0 && norm(ar).indexOf("不展示坏行") >= 0 && norm(ar).indexOf("不猜测") >= 0, norm(ar));
    pass("损坏账本不渲染任何逐条坏行", ar.querySelectorAll(".pv-row").length === 0 && !ar.querySelector(".pv-list"), ar.innerHTML);

    var fail = results.filter(function(x){ return x.indexOf("FAIL ") === 0; });
    var pre = document.createElement("pre");
    pre.id = "webui-test-results";
    pre.textContent = JSON.stringify(fail.length ? results : ["PASS ALL " + results.length + " assertions"]);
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
    assets = root / "webroot" / "assets"
    text = (root / "webroot" / "index.html").read_text(encoding="utf-8")
    if text.count("<script>") < 1 or "</body>" not in text:
        print("FAIL 页面缺少脚本或 body 结束标记", file=sys.stderr)
        return 2
    harness = text.replace("<script>", MOCK_JS + "<script>", 1).replace("</body>", TEST_JS + "\n</body>", 1)
    edge = find_edge(args.edge)
    if not edge:
        print("FAIL 未找到 Edge/Chrome", file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory(prefix="xcam-webui-plan-detail-") as td:
        if assets.is_dir():
            shutil.copytree(assets, Path(td) / "assets")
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
            print(f"  ok   WebUI 预检与应用明细 {lines[0].split()[2]} 项断言")
            return 0
        for line in lines:
            print("  " + ("ok   " if line.startswith("PASS ") else "FAIL ") + line)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
