#!/usr/bin/env python3
"""在真实 Edge 中加载 webroot/index.html，验证 WebUI 打磨四件套：
最近操作记录（成功/失败/耗时/持久化/清空二次确认）、选项开关搜索过滤（含重建后保留）、
诊断摘要一键复制、检查更新（新版/同版/旧版/HTTP 失败/网络失败）。

只使用 Python 标准库。测试脚本注入临时副本，不修改交付的页面；APatch 桥与 fetch 由
页面内的假对象代替，命令回调由测试主动触发。虚拟时间只用于加快 toast / 耗时显示。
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


BOOT_JS = r"""
<script>
window.__xcamTestBridge = {
  pending: [],
  calls: [],
  exec: function(cmd, cb){
    var p = cmd.indexOf(" webui ");
    var tail = p >= 0 ? cmd.slice(p + 7) : "";
    var end = tail.indexOf(" ||");
    var args = (end >= 0 ? tail.slice(0, end) : tail).trim();
    window.__xcamTestBridge.calls.push(args);
    window.__xcamTestBridge.pending.push({ args: args, cb: cb });
  }
};
window.APatch = { exec: window.__xcamTestBridge.exec };
</script>
"""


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
  function text(id){ return el(id) ? el(id).textContent : "<missing #" + id + ">"; }
  function cls(node){ return String(node && node.className || ""); }
  function by(key){ return document.querySelector('#switches button.sw[data-switch="' + key + '"]'); }
  function rows(){ return Array.prototype.slice.call(document.querySelectorAll("#switches .row")); }
  function visibleRows(){ return rows().filter(function(r){ return r.style.display !== "none"; }); }
  function groups(){ return Array.prototype.slice.call(document.querySelectorAll("#switches .sw-group")); }
  function histRows(){ return Array.prototype.slice.call(document.querySelectorAll("#histlist .hist-row")); }
  function histAllRows(){ return Array.prototype.slice.call(document.querySelectorAll("#histAllList .hist-row")); }
  function histTop(){ var a = histRows(); return a.length ? a[0].textContent : ""; }
  function search(q){ var inp = el("sw-search"); inp.value = q; inp.dispatchEvent(new Event("input", { bubbles: true })); }
  function fmtLocal(t, withSec){
    var d = new Date(t);
    function p2(n){ return (n < 10 ? "0" : "") + n; }
    var s = d.getFullYear() + "-" + p2(d.getMonth() + 1) + "-" + p2(d.getDate()) + " " + p2(d.getHours()) + ":" + p2(d.getMinutes());
    return withSec ? (s + ":" + p2(d.getSeconds())) : s;
  }

  var mock = window.__xcamTestBridge;
  function pending(){ return mock.pending.slice(0); }
  function hasPending(args){ return mock.pending.some(function(x){ return x.args === args; }); }
  function pendingNames(){ return mock.pending.map(function(x){ return x.args; }).join(" | "); }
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
  async function waitPending(args, ms){
    var waited = 0, step = 30;
    while (!hasPending(args) && waited < (ms || 2000)) { await sleep(step); waited += step; }
    return hasPending(args);
  }

  var STATE = [
    "@XKV\tversion\tv1.8.10",
    "@XKV\tmodel\tXiaomi 15",
    "@XKV\tdevice\tpolaris",
    "@XKV\tplatform\txaga",
    "@XKV\tchip\tsm8650",
    "@XKV\tandroid\t15",
    "@XKV\tmiui\tOS2.0.1",
    "@XKV\tcampkg\tcom.android.camera",
    "@XKV\tcamver\t5.3.0",
    "@XKV\thal\tlibcam.hal.so",
    "@XKV\tenabled\ttrue",
    "@XKV\trisk\tsafe",
    "@XKV\tprofile\tbalanced",
    "@XKV\tbest\tbalanced",
    "@XKV\tnm\t0",
    "@XKV\tnr\t0",
    "@XKV\tns\tall",
    "@XKV\tlast\tprofile balanced",
    "@XKV\tprofile_item\tbalanced\t平衡\tfile",
    "@XKV\tprofile_item\tmax\t极限\tlib",
    "@XKV\tswitch\tENABLE_FAST_CAMERA\ttrue\t快速启动\t立即生效",
    "@XKV\tswitch\tENABLE_HDR\ttrue\tHDR 增强\t立即生效",
    "@XKV\tswitch\tENABLE_LEICA_THEME\tfalse\t写入徕卡主题环境\t重启后生效"
  ].join("\n");
  var STATE_MOD = STATE.replace("HDR 增强", "HDR 增强+");
  var STATE_AFTER_HDR = STATE_MOD.replace("@XKV\tswitch\tENABLE_HDR\ttrue", "@XKV\tswitch\tENABLE_HDR\tfalse");

  async function main(){
    // ---------- A. 初始渲染 ----------
    pass("页面启动后请求 state", await waitPending("state", 3000), pendingNames());
    respond("state", STATE);
    await sleep(40);
    pass("开关 3 项渲染并显示已开数与总数", rows().length === 3 && text("sw-count") === "已开 2 / 共 3 项", rows().length + " | " + text("sw-count"));
    pass("更新提示带当前版本", text("updnote") === "当前版本 v1.8.10 · 联网检查 GitHub 上的最新版本。", text("updnote"));
    pass("操作记录初始为空态", histRows().length === 0 && !!document.querySelector("#histlist .hist-empty") && !!document.querySelector("#histAllList .hist-empty") && el("hist-clear").textContent === "清空", el("histlist").innerHTML);
    pass("空记录时查看全部与导出均禁用", el("open-history").disabled && el("hist-export").disabled && el("hist-clear").disabled === false, [el("open-history").disabled, el("hist-export").disabled, el("hist-clear").disabled].join("/"));
    pass("更新日志摘要初始隐藏", el("updlog").hidden && text("updlog") === "", el("updlog").hidden + " | " + text("updlog"));
    pass("最近操作卡存在于首页 DOM", !!el("histcard") && !!el("histlist") && getComputedStyle(el("histcard")).display !== "none", el("histcard") && el("histcard").outerHTML.slice(0, 200));
var homeKids = Array.prototype.slice.call(document.querySelectorAll("#page-home > *"));
pass("最近操作卡排在首页末尾（工具与档案之后）", homeKids.indexOf(el("histcard")) === homeKids.length - 1 && homeKids.indexOf(document.querySelector("#page-home .menu-card")) >= 0 && homeKids.indexOf(document.querySelector("#page-home .menu-card")) < homeKids.indexOf(el("histcard")), homeKids.map(function(n){return n.className;}).join(" | "));
    pass("诊断弹层有复制摘要按钮", !!el("diagcopy") && el("diagcopy").textContent === "复制诊断摘要", "");
    pass("关于卡有检查更新按钮", !!el("updcheck") && text("updcheck").indexOf("检查更新") >= 0, "");

    // ---------- A2. 夜景多帧 / 降噪：默认 0 = 不改；刻度只数能开的档 ----------
    function ntPips(id){ return Array.prototype.slice.call(el(id).parentNode.parentNode.parentNode.querySelectorAll(".step-track i")); }
    function ntLit(id){ return ntPips(id).filter(function(i){ return i.classList.contains("lit"); }).length; }
    function ntCur(id){ var a = ntPips(id); for (var i = 0; i < a.length; i++) if (a[i].classList.contains("current")) return i; return -1; }
    var ntM = el("nt-m"), ntY = el("nt-y");
    pass("夜景多帧与降噪默认值都是 0", ntM.value === "0" && ntY.value === "0", ntM.value + " | " + ntY.value);
    pass("默认 0 时两条轨道一格都不亮", ntLit("nt-m") === 0 && ntCur("nt-m") === -1 && ntLit("nt-y") === 0 && ntCur("nt-y") === -1, [ntLit("nt-m"), ntCur("nt-m"), ntLit("nt-y"), ntCur("nt-y")].join("/"));
    pass("多帧轨道 4 格（1~4 帧）、降噪轨道 5 格（1~5 级）", ntPips("nt-m").length === 4 && ntPips("nt-y").length === 5, ntPips("nt-m").length + " | " + ntPips("nt-y").length);
    pass("夜景摘要默认显示 0", text("nightSummary") === "多帧 0 帧 · 降噪 0 · 全部", text("nightSummary"));
    ntM.parentNode.querySelector('.step-btn[data-dir="1"]').click();
    pass("多帧 + 从 0 到 1 且只亮第 1 格", ntM.value === "1" && ntLit("nt-m") === 1 && ntCur("nt-m") === 0, ntM.value + " | " + ntLit("nt-m") + "/" + ntCur("nt-m"));
    ntM.parentNode.querySelector('.step-btn[data-dir="-1"]').click();
    pass("多帧 − 从 1 回到 0 且全灭", ntM.value === "0" && ntLit("nt-m") === 0 && ntCur("nt-m") === -1, ntM.value + " | " + ntLit("nt-m") + "/" + ntCur("nt-m"));
    ntY.value = "5"; ntY.dispatchEvent(new Event("input", { bubbles: true }));
    pass("降噪最高 5 级时 5 格全亮不越界", ntLit("nt-y") === 5 && ntCur("nt-y") === 4 && text("nightSummary") === "多帧 0 帧 · 降噪 5 · 全部", ntLit("nt-y") + "/" + ntCur("nt-y") + " | " + text("nightSummary"));
    ntY.value = "0"; ntY.dispatchEvent(new Event("input", { bubbles: true }));
    ntM.value = "0"; ntM.dispatchEvent(new Event("input", { bubbles: true }));
    pass("夜景改回 0 后轨道与摘要恢复默认", ntLit("nt-m") === 0 && ntLit("nt-y") === 0 && text("nightSummary") === "多帧 0 帧 · 降噪 0 · 全部", text("nightSummary"));

    // ---------- A3. 只看已开 / 统计 / 与搜索叠加 ----------
    pass("只看已开按钮默认未按下", !!el("sw-only") && el("sw-only").getAttribute("aria-pressed") === "false" && el("sw-only").textContent === "只看已开", el("sw-only") && el("sw-only").outerHTML);
    el("sw-only").click();
    pass("只看已开只显示已开启的开关", el("sw-only").getAttribute("aria-pressed") === "true" && visibleRows().length === 2 && visibleRows().every(function(r){ return r.querySelector(".sw").getAttribute("aria-checked") === "true"; }), visibleRows().map(function(r){ return r.textContent; }).join(" || "));
    pass("只看已开统计与分组计数", text("sw-count") === "已开 2 / 共 3 项 · 显示 2 项" && groups()[0].querySelector(".group-label .count").textContent === "2 / 2 项" && groups()[1].style.display === "none" && el("sw-empty").hidden, text("sw-count") + " | " + groups()[0].querySelector(".group-label .count").textContent);
    search("重启");
    pass("只看已开与搜索叠加时给组合空态", visibleRows().length === 0 && !el("sw-empty").hidden && el("sw-empty").textContent.indexOf("既匹配又已开启") >= 0 && text("sw-count") === "已开 2 / 共 3 项 · 显示 0 项" && groups().every(function(g){ return g.style.display === "none"; }), el("sw-empty").textContent + " | " + text("sw-count"));
    search("快速");
    pass("只看已开内搜索可命中已开项", visibleRows().length === 1 && visibleRows()[0].textContent.indexOf("快速启动") >= 0 && text("sw-count") === "已开 2 / 共 3 项 · 显示 1 项" && cls(el("sw-clear")).indexOf("on") >= 0, text("sw-count"));
    el("sw-clear").click();
    pass("清空搜索保留只看已开", el("sw-search").value === "" && visibleRows().length === 2 && el("sw-only").getAttribute("aria-pressed") === "true" && text("sw-count") === "已开 2 / 共 3 项 · 显示 2 项" && cls(el("sw-clear")) === "sw-clear", text("sw-count") + " | " + el("sw-only").getAttribute("aria-pressed"));
    el("sw-only").click();
    pass("关闭只看已开恢复全部开关与统计", el("sw-only").getAttribute("aria-pressed") === "false" && visibleRows().length === 3 && text("sw-count") === "已开 2 / 共 3 项" && el("sw-empty").hidden && groups()[0].querySelector(".group-label .count").textContent === "2 项" && groups()[1].querySelector(".group-label .count").textContent === "1 项", text("sw-count"));

    // ---------- B. 开关搜索 ----------
    search("徕卡");
    pass("按名称搜索只剩徕卡开关", visibleRows().length === 1 && visibleRows()[0].textContent.indexOf("徕卡") >= 0 && text("sw-count") === "已开 2 / 共 3 项 · 显示 1 项" && el("sw-empty").hidden, visibleRows().map(function(r){ return r.textContent; }).join(" || ") + " :: " + text("sw-count"));
    pass("无匹配分组隐藏、有匹配分组保留", groups().length === 2 && groups()[0].style.display === "none" && groups()[1].style.display === "", groups().map(function(g){ return g.style.display || "(show)"; }).join(","));
    pass("分组计数显示 any / rows", groups()[1].querySelector(".group-label .count").textContent === "1 / 1 项", groups()[1].querySelector(".group-label .count").textContent);
    pass("有搜索词时清空按钮出现", cls(el("sw-clear")).indexOf("on") >= 0, cls(el("sw-clear")));
    search("ENABLE_HDR");
    pass("按键名搜索不区分大小写", visibleRows().length === 1 && visibleRows()[0].getAttribute("data-search").indexOf("ENABLE_HDR") >= 0 && text("sw-count") === "已开 2 / 共 3 项 · 显示 1 项", text("sw-count"));
    search("重启");
    pass("按生效时机搜索", visibleRows().length === 1 && visibleRows()[0].getAttribute("data-search").indexOf("ENABLE_LEICA_THEME") >= 0 && text("sw-count") === "已开 2 / 共 3 项 · 显示 1 项", text("sw-count"));
    search("zzz没有这种开关");
    pass("无匹配显示空态与 0 计数", visibleRows().length === 0 && !el("sw-empty").hidden && text("sw-count") === "已开 2 / 共 3 项 · 显示 0 项" && el("sw-empty").textContent.indexOf("没有匹配的开关") >= 0 && groups().every(function(g){ return g.style.display === "none"; }), text("sw-count") + " | " + el("sw-empty").hidden + " | " + el("sw-empty").textContent);
    search("   ");
    pass("纯空格视为未过滤", visibleRows().length === 3 && el("sw-empty").hidden && text("sw-count") === "已开 2 / 共 3 项", text("sw-count"));
    search("徕卡");
    el("sw-clear").click();
    pass("清空按钮恢复全部开关", el("sw-search").value === "" && visibleRows().length === 3 && el("sw-empty").hidden && text("sw-count") === "已开 2 / 共 3 项" && cls(el("sw-clear")) === "sw-clear", text("sw-count") + " | " + cls(el("sw-clear")));

    // ---------- C. 切档成功 → 操作记录 + 重建后保留搜索条件 ----------
    search("徕卡");
    var chipMax = document.querySelector('#chips button[data-name="max"]');
    pass("档位按钮已渲染", !!chipMax, el("chips").innerHTML.slice(0, 200));
    chipMax.click();
    pass("点击档位先请求只读差异预览 profile-preview max", await waitPending("profile-preview max", 2000), pendingNames());
    var pvProbe = "@XKV\tpd_from\tbalanced\n@XKV\tpd_to\tmax\n@XKV\tpd_risk_now\tsafe\n@XKV\tpd_risk_need\tlib\n" +
      "@XKV\tpd_risk_ok\t0\n@XKV\tpd_add\t1\n@XKV\tpd_change\t0\n@XKV\tpd_remove\t0\n@XKV\tpd_same\t0\n" +
      "@XKV\tpd_skip\t0\n@XKV\tpd_skip_risk\t0\n@XKV\tpd_skip_switch\t0\n@XKV\tpd_reboot\t0\n" +
      "@XKV\tpd_rows\t1\n@XKV\tpd_more\t0\n@XKV\tpdiff\tadd\tprop\tro.cam.max = 1\n";
    pass("预览回包渲染差异并启用确认按钮", respond("profile-preview max", pvProbe) && !el("pvConfirm").disabled &&
         el("pvConfirm").textContent === "确认切换" && el("pvBody").textContent.indexOf("新增1") >= 0,
         el("pvConfirm").disabled + " | " + el("pvConfirm").textContent + " | " + el("pvBody").textContent.slice(0, 90));
    el("pvConfirm").click();
    pass("点击档位后请求 profile max", await waitPending("profile max", 2000), pendingNames());
    advance(2000);
    pass("profile max 回调可触发", respond("profile max", "@XOK\tprofile\tmax"));
    await sleep(30);
    pass("切档成功写入一条成功记录", histRows().length === 1 && histTop().indexOf("成功") >= 0 && histTop().indexOf("切换档位：max") >= 0 && histTop().indexOf("· 2s") >= 0, histTop());
    pass("成功记录带 HH:MM 时间", /\d\d:\d\d · 2s/.test(histTop()), histTop());
    pass("有记录后查看全部与导出启用", !el("open-history").disabled && !el("hist-export").disabled, [el("open-history").disabled, el("hist-export").disabled].join("/"));
    pass("查看全部列表带完整日期与秒", histAllRows().length === 1 && histAllRows()[0].textContent.indexOf(fmtLocal(clock, true) + " · 2s") >= 0 && histAllRows()[0].textContent.indexOf("切换档位：max") >= 0, histAllRows()[0] && histAllRows()[0].textContent);
    el("open-history").click();
    await sleep(20);
    var histView = document.querySelector('#sheetLayer [data-sheet-view="history"]');
    pass("首页查看全部打开操作记录弹层", !el("sheetLayer").hidden && text("sheetTitle") === "全部操作记录" && text("sheetKicker") === "HISTORY" && histView && !histView.hidden && el("open-history").getAttribute("aria-expanded") === "true", text("sheetTitle") + " | " + text("sheetKicker"));
    pass("弹层内全部记录与首页记录一致", histAllRows().length === 1 && histAllRows()[0].textContent.indexOf("切换档位：max") >= 0, histAllRows()[0] && histAllRows()[0].textContent);
    el("sheetClose").click();
    await sleep(320);
    pass("关闭弹层后返还触发按钮", el("sheetLayer").hidden && el("open-history").getAttribute("aria-expanded") === "false", el("sheetLayer").hidden + " | " + el("open-history").getAttribute("aria-expanded"));
    var stored = JSON.parse(localStorage.getItem("xcam.history") || "[]");
    pass("记录写入 localStorage", stored.length === 1 && stored[0].ok === true && stored[0].label === "切换档位：max" && stored[0].sec === 2 && stored[0].msg === "", JSON.stringify(stored));
    pass("切档成功 toast 不变", text("toast") === "已切到 max", text("toast"));

    pass("切档完成后自动静默刷新", await waitPending("state", 2000), pendingNames());
    respond("state", STATE_MOD);
    await sleep(40);
    pass("开关重建后搜索条件仍生效", visibleRows().length === 1 && visibleRows()[0].getAttribute("data-search").indexOf("ENABLE_LEICA_THEME") >= 0 && text("sw-count") === "已开 2 / 共 3 项 · 显示 1 项", text("sw-count") + " | " + visibleRows().map(function(r){ return r.getAttribute("data-search"); }).join(" || "));
    pass("重建后行携带新的搜索字段", rows().length === 3 && rows().some(function(r){ return r.getAttribute("data-search").indexOf("HDR 增强+") >= 0; }) && !rows().some(function(r){ return r.getAttribute("data-search").indexOf("HDR 增强 ") >= 0; }), rows().map(function(r){ return r.getAttribute("data-search"); }).join(" || "));
    search("");
    pass("清空搜索恢复 3 项", visibleRows().length === 3 && text("sw-count") === "已开 2 / 共 3 项", text("sw-count"));

    // ---------- D. 开关关闭成功 ----------
    // 清掉前面操作留下的旧静默刷新请求，保证下面等到的是本次关开关触发的 state。
    while (respond("state", STATE_MOD)) { await sleep(5); }
    await sleep(10);
    var bHdr = by("ENABLE_HDR");
    pass("HDR 开关初始为开", !!bHdr && bHdr.getAttribute("aria-checked") === "true", bHdr && bHdr.outerHTML.slice(0, 160));
    bHdr.click();
    pass("关闭开关请求 toggle ENABLE_HDR off", await waitPending("toggle ENABLE_HDR off", 2000), pendingNames());
    advance(1000);
    pass("toggle 成功回调可触发", respond("toggle ENABLE_HDR off", "@XOK\ttoggle"));
    await sleep(30);
    pass("开关成功记录成功与已关闭", histRows().length === 2 && histTop().indexOf("成功") >= 0 && histTop().indexOf("HDR 增强+") >= 0 && histTop().indexOf("已关闭") >= 0 && histTop().indexOf("· 1s") >= 0, histTop());
    pass("开关成功 toast 使用最新描述", text("toast") === "HDR 增强+ 已关" && cls(el("toast")).indexOf("err") < 0, cls(el("toast")) + " | " + text("toast"));
    pass("开关落定为关", by("ENABLE_HDR").getAttribute("aria-checked") === "false", by("ENABLE_HDR").outerHTML.slice(0, 160));
    pass("开关落定后统计按确认值更新", text("sw-count") === "已开 1 / 共 3 项", text("sw-count"));
    el("sw-only").click();
    pass("只看已开下关闭的开关立即隐藏", visibleRows().length === 1 && visibleRows()[0].querySelector(".sw").getAttribute("data-switch") === "ENABLE_FAST_CAMERA" && text("sw-count") === "已开 1 / 共 3 项 · 显示 1 项" && groups()[0].querySelector(".group-label .count").textContent === "1 / 2 项", text("sw-count") + " | " + visibleRows().map(function(r){ return r.querySelector(".sw").getAttribute("data-switch"); }).join(","));
    el("sw-only").click();
    pass("关闭只看已开后恢复全部", visibleRows().length === 3 && el("sw-only").getAttribute("aria-pressed") === "false", text("sw-count"));

    pass("开关落定后静默刷新", await waitPending("state", 1500), pendingNames());
    respond("state", STATE_AFTER_HDR);
    await sleep(30);

    // ---------- E. 开关失败 ----------
    var bFast = by("ENABLE_FAST_CAMERA");
    bFast.click();
    pass("关闭开关请求 toggle ENABLE_FAST_CAMERA off", await waitPending("toggle ENABLE_FAST_CAMERA off", 2000), pendingNames());
    pass("toggle 失败回调可触发", respond("toggle ENABLE_FAST_CAMERA off", "@XERR\t开关写入失败：权限不足"));
    await sleep(30);
    pass("开关失败记录失败与错误原文", histRows().length === 3 && histTop().indexOf("失败") >= 0 && histTop().indexOf("快速启动") >= 0 && histTop().indexOf("开关写入失败：权限不足") >= 0, histTop());
    pass("开关失败 toast 透传原文", text("toast") === "开关写入失败：权限不足" && cls(el("toast")).indexOf("err") >= 0, cls(el("toast")) + " | " + text("toast"));
    pass("开关失败回滚为开", by("ENABLE_FAST_CAMERA").getAttribute("aria-checked") === "true", by("ENABLE_FAST_CAMERA").outerHTML.slice(0, 160));
    pass("开关失败后统计从乐观的 0 项回滚到已开 1 项", text("sw-count") === "已开 1 / 共 3 项", text("sw-count") + " | " + rows().map(function(r){ return r.querySelector(".sw").getAttribute("data-switch") + "=" + r.querySelector(".sw").getAttribute("aria-checked"); }).join(", "));
    var stored3 = JSON.parse(localStorage.getItem("xcam.history") || "[]");
    pass("三条记录按新到旧排列且持久化", stored3.length === 3 && stored3[0].ok === false && stored3[1].ok === true && stored3[2].label === "切换档位：max" && stored3[0].msg === "开关写入失败：权限不足", JSON.stringify(stored3));

    // ---------- F. 清空需二次确认 ----------
    el("hist-clear").click();
    pass("首次点清空只进入确认态", el("hist-clear").textContent === "再点一次清空" && histRows().length === 3 && (localStorage.getItem("xcam.history") || "").length > 2, el("hist-clear").textContent);
    el("hist-clear").click();
    pass("二次点清空清掉记录与存储", el("hist-clear").textContent === "清空" && histRows().length === 0 && !!document.querySelector("#histlist .hist-empty") && localStorage.getItem("xcam.history") === null, el("histlist").innerHTML);
    pass("清空给出提示", text("toast") === "操作记录已清空", text("toast"));
    pass("清空后全部列表同步为空且操作按钮禁用", histAllRows().length === 0 && !!document.querySelector("#histAllList .hist-empty") && el("open-history").disabled && el("hist-export").disabled, histAllRows().length + " | " + [el("open-history").disabled, el("hist-export").disabled].join("/"));
    el("hist-clear").click();
    pass("空记录再点清空不弹确认态", el("hist-clear").textContent === "清空" && text("toast") === "还没有操作记录", text("toast"));

    // ---------- G. 诊断摘要复制 ----------
    el("diag").click();
    pass("点击诊断发出 diag 请求", await waitPending("diag", 2000), pendingNames());
    advance(3000);
    pass("诊断成功回调可触发", respond("diag", "@XOK\tdiag\t/sdcard/xcam-diag-20261225.txt"));
    await sleep(30);
    pass("诊断成功记录一条成功", histRows().length === 1 && histTop().indexOf("成功") >= 0 && histTop().indexOf("生成诊断包") >= 0 && histTop().indexOf("/sdcard/xcam-diag-20261225.txt") >= 0, histTop());
    var copied = null;
    try {
      Object.defineProperty(navigator, "clipboard", { value: { writeText: function(t){ copied = t; return Promise.resolve(); } }, configurable: true });
    } catch (e) { copied = "STUB_FAILED " + e; }
    el("diagcopy").click();
    await sleep(30);
    var wantLines = [
      "相机不摆烂 · 诊断摘要",
      "模块版本：v1.8.10",
      "机型：Xiaomi 15（polaris）",
      "平台：xaga · sm8650",
      "Android：15 · OS2.0.1",
      "相机：com.android.camera · 5.3.0",
      "HAL 指纹：libcam.hal.so",
      "档位：balanced · 风险：safe · 运行：已启用",
      "诊断包：/sdcard/xcam-diag-20261225.txt"
    ].join("\n");
    pass("复制按钮把诊断摘要写进剪贴板", copied === wantLines, JSON.stringify(copied));
    pass("复制成功 toast", text("toast") === "已复制诊断摘要", text("toast"));
    el("diagcopy").click();
    await sleep(10);
    pass("再次复制仍为同一份摘要", copied === wantLines, JSON.stringify(copied));

    // ---------- G2. 全部记录（超过 8 条、上限 30 条）与导出 ----------
    for (var hi = 0; hi < 11; hi++) {
      el("diag").click();
      if (!(await waitPending("diag", 2000))) { pass("连续诊断 #" + hi + " 发出 diag", false, pendingNames()); break; }
      advance(1000);
      respond("diag", "@XOK\tdiag\t/sdcard/xcam-diag-extra-" + hi + ".txt");
      await sleep(20);
    }
    var storedHist = JSON.parse(localStorage.getItem("xcam.history") || "[]");
    pass("操作记录累计 12 条并持久化", storedHist.length === 12 && histAllRows().length === 12 && histRows().length === 8, storedHist.length + " | all " + histAllRows().length + " | home " + histRows().length);
    pass("首页只显示最近 8 条、最新在最前", histRows().length === 8 && histTop().indexOf("/sdcard/xcam-diag-extra-10.txt") >= 0 && histTop().indexOf("成功") >= 0, histTop());
    pass("查看全部保留最早记录", histAllRows()[11].textContent.indexOf("/sdcard/xcam-diag-20261225.txt") >= 0 && histAllRows()[0].textContent !== histAllRows()[11].textContent, histAllRows()[11] && histAllRows()[11].textContent);
    el("hist-export").click();
    await sleep(30);
    var expText = String(copied || "");
    var expEntries = expText.match(/^\[\d+\] \d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} · (成功|失败) · \d+s$/gm) || [];
    pass("导出复制为纯文本并带标题与条数", expText.indexOf("相机不摆烂 · 操作记录（共 12 条）\n") === 0 && /导出时间：\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}/.test(expText) && expEntries.length === 12, expText.slice(0, 220));
    pass("导出包含全部 12 条而非首页 8 条", (expText.match(/^操作：生成诊断包$/gm) || []).length === 12 && expText.indexOf("/sdcard/xcam-diag-20261225.txt") >= 0 && expText.indexOf("/sdcard/xcam-diag-extra-10.txt") >= 0 && expText.indexOf("/sdcard/xcam-diag-extra-0.txt") >= 0, (expText.match(/^操作：.*$/gm) || []).join(" | ") + " :: " + expText.slice(-160));
    pass("导出成功 toast 提示条数", text("toast") === "已导出 12 条记录（复制为纯文本）", text("toast"));
    for (var hj = 0; hj < 20; hj++) {
      el("diag").click();
      if (!(await waitPending("diag", 2000))) { pass("上限诊断 #" + hj + " 发出 diag", false, pendingNames()); break; }
      advance(1000);
      respond("diag", "@XOK\tdiag\t/sdcard/xcam-diag-more-" + hj + ".txt");
      await sleep(20);
    }
    var stored30 = JSON.parse(localStorage.getItem("xcam.history") || "[]");
    pass("操作记录最多保留最近 30 条", stored30.length === 30 && histAllRows().length === 30 && histRows().length === 8, stored30.length + " | all " + histAllRows().length + " | home " + histRows().length);
    pass("30 条上限时丢弃最旧两条、最新与第 30 条保留", histTop().indexOf("/sdcard/xcam-diag-more-19.txt") >= 0 && histAllRows()[29].textContent.indexOf("/sdcard/xcam-diag-extra-1.txt") >= 0 && histAllRows().every(function(r){ return r.textContent.indexOf("/sdcard/xcam-diag-extra-0.txt") < 0 && r.textContent.indexOf("/sdcard/xcam-diag-20261225.txt") < 0; }), (histTop() + " || " + (histAllRows()[29] && histAllRows()[29].textContent)).slice(0, 280));
    el("hist-export").click();
    await sleep(30);
    var exp30 = String(copied || "");
    pass("导出全部 30 条且带截断说明", exp30.indexOf("相机不摆烂 · 操作记录（共 30 条）\n") === 0 && (exp30.match(/^\[\d+\] /gm) || []).length === 30 && exp30.indexOf("最多保留最近 30 条") >= 0 && exp30.indexOf("/sdcard/xcam-diag-more-19.txt") >= 0 && exp30.indexOf("/sdcard/xcam-diag-extra-1.txt") >= 0 && exp30.indexOf("/sdcard/xcam-diag-extra-0.txt") < 0, exp30.slice(0, 260));
    pass("30 条导出成功 toast", text("toast") === "已导出 30 条记录（复制为纯文本）", text("toast"));
    var okClip = navigator.clipboard;
    var oldExec = document.execCommand;
    try {
      Object.defineProperty(navigator, "clipboard", { value: { writeText: function(){ return Promise.reject(new Error("denied")); } }, configurable: true });
      document.execCommand = function(){ return false; };
      el("hist-export").click();
      await sleep(40);
      pass("剪贴板不可用时导出给出失败提示", text("toast") === "导出失败：剪贴板不可用" && cls(el("toast")).indexOf("warn") >= 0, text("toast") + " | " + cls(el("toast")));
    } finally {
      document.execCommand = oldExec;
      Object.defineProperty(navigator, "clipboard", { value: okClip, configurable: true });
    }
    el("hist-clear").click();
    el("hist-clear").click();
    pass("清空 30 条后首页与全部视图同步为空且按钮禁用", histRows().length === 0 && histAllRows().length === 0 && !!document.querySelector("#histlist .hist-empty") && !!document.querySelector("#histAllList .hist-empty") && el("open-history").disabled && el("hist-export").disabled && localStorage.getItem("xcam.history") === null, histRows().length + " | " + histAllRows().length);
    el("hist-clear").click();
    pass("全部清空后再点清空不弹确认态", el("hist-clear").textContent === "清空" && text("toast") === "还没有操作记录", text("toast"));

    // ---------- H. 检查更新与更新日志摘要 ----------
    var UPD_BASE = "https://raw.githubusercontent.com/306266563/xcam-no-slack/master/update.json";
    var LOG_URL = "https://raw.githubusercontent.com/306266563/xcam-no-slack/master/docs/changelog.md";
    var fetchCalls = [];
    function stubFetch(impl){
      fetchCalls = [];
      window.fetch = function(url, opt){
        var u = String(url);
        fetchCalls.push({ url: u, opt: opt || {} });
        try { return Promise.resolve(impl(u, opt || {})); }
        catch (e) { return Promise.reject(e); }
      };
    }
    function jsonRes(body){ return { ok: true, status: 200, json: function(){ return Promise.resolve(body); } }; }
    function mdRes(md){ return { ok: true, status: 200, text: function(){ return Promise.resolve(md); } }; }
    var mdSample = [
      "# 更新日志", "## v1.9.0", "",
      "### 新增",
      "- 操作记录可以查看全部",
      "  并导出为纯文本",
      "- 只看已开支持搜索叠加",
      "- **检查更新** 显示 `更新日志摘要`",
      "",
      "### 修复",
      "- 修复 [一个问题](https://example.invalid/x)",
      "- 第五条不会显示",
      "- 第六条不会显示",
      ""
    ].join("\n");
    var wantSummary = [
      "新增",
      "• 操作记录可以查看全部 并导出为纯文本",
      "• 只看已开支持搜索叠加",
      "• 检查更新 显示 更新日志摘要",
      "修复",
      "• 修复 一个问题"
    ].join("\n");
    var releaseNote = "发现新版本 v1.9.0（当前 v1.8.10），";
    var releaseDone = releaseNote + "请到 GitHub Releases 下载。";
    var logFailNote = releaseNote + "更新日志读取失败，请到 GitHub Releases 查看。";
    var logTimeoutNote = releaseNote + "更新日志读取超时，请到 GitHub Releases 查看。";
    var logEmptyNote = releaseNote + "更新日志为空，请到 GitHub Releases 查看。";
    var metaFailNote = "检查更新失败：网络不可用或访问不了 GitHub，可到 GitHub 手动查看。";

    stubFetch(function(url){
      if (url.indexOf(UPD_BASE + "?t=") === 0) return jsonRes({ version: "v1.9.0", changelog: LOG_URL });
      if (url === LOG_URL) return mdRes(mdSample);
      return Promise.reject(new Error("unexpected " + url));
    });
    el("updcheck").click();
    pass("检查更新期间按钮禁用", el("updcheck").disabled === true, el("updcheck").disabled);
    await sleep(50);
    pass("新版先读 update.json 再读其中指向的 changelog", fetchCalls.length === 2 && fetchCalls[0].url.indexOf(UPD_BASE + "?t=") === 0 && fetchCalls[1].url === LOG_URL, JSON.stringify(fetchCalls.map(function(c){ return c.url; })));
    pass("两次请求都不使用缓存、不带凭据且可中止", fetchCalls.every(function(c){ return c.opt.cache === "no-store" && c.opt.credentials === "omit" && !!c.opt.signal; }), JSON.stringify(fetchCalls.map(function(c){ return { cache: c.opt.cache, credentials: c.opt.credentials, signal: !!c.opt.signal }; })));
    pass("发现新版本给出下载指引并恢复按钮", text("updnote") === releaseDone && !el("updcheck").disabled, text("updnote"));
    pass("更新日志摘要取标题与前 4 条并合并折行", !el("updlog").hidden && !!el("updlog").querySelector(".upd-log-title") && el("updlog").querySelector(".upd-log-title").textContent === "更新日志摘要 · v1.9.0" && !!el("updlog").querySelector(".upd-log-body") && el("updlog").querySelector(".upd-log-body").textContent === wantSummary, JSON.stringify(text("updlog")));
    pass("日志摘要清理 Markdown 且不收录第 5 条以后", text("updlog").indexOf("**") < 0 && text("updlog").indexOf("](") < 0 && text("updlog").indexOf("`") < 0 && text("updlog").indexOf("第五条") < 0 && text("updlog").indexOf("第六条") < 0, text("updlog"));

    stubFetch(function(){ return jsonRes({ version: "v1.8.10", changelog: LOG_URL }); });
    el("updcheck").click();
    await sleep(40);
    pass("远端同版本显示已是最新且不读日志", fetchCalls.length === 1 && text("updnote") === "已是最新版本 v1.8.10。" && !el("updcheck").disabled && el("updlog").hidden && text("updlog") === "", text("updnote") + " | " + fetchCalls.length + " | " + el("updlog").hidden);
    stubFetch(function(){ return jsonRes({ version: "v1.8.2", changelog: LOG_URL }); });
    el("updcheck").click();
    await sleep(40);
    pass("远端旧版本不误报新版也不读日志", fetchCalls.length === 1 && text("updnote") === "已是最新版本 v1.8.10。" && el("updlog").hidden, text("updnote") + " | " + fetchCalls.length);

    stubFetch(function(url){
      if (url.indexOf(UPD_BASE + "?t=") === 0) return jsonRes({ version: "v1.9.0", changelog: LOG_URL });
      return mdRes("# 更新日志\n\n## v1.9.0\n\n");
    });
    el("updcheck").click();
    await sleep(50);
    pass("更新日志只有标题没有条目时提示为空", fetchCalls.length === 2 && text("updnote") === logEmptyNote && !el("updcheck").disabled && el("updlog").hidden, text("updnote") + " | " + el("updlog").hidden);

    stubFetch(function(url){
      if (url.indexOf(UPD_BASE + "?t=") === 0) return jsonRes({ version: "v1.9.0", changelog: LOG_URL });
      return { ok: false, status: 500, text: function(){ return Promise.resolve("err"); } };
    });
    el("updcheck").click();
    await sleep(50);
    pass("更新日志 HTTP 失败仍保留新版下载指引", fetchCalls.length === 2 && text("updnote") === logFailNote && !el("updcheck").disabled && el("updlog").hidden, text("updnote") + " | " + el("updlog").hidden);

    stubFetch(function(url){
      if (url.indexOf(UPD_BASE + "?t=") === 0) return jsonRes({ version: "v1.9.0", changelog: LOG_URL });
      return Promise.reject(new Error("log offline"));
    });
    el("updcheck").click();
    await sleep(50);
    pass("更新日志网络失败仍保留新版下载指引", fetchCalls.length === 2 && text("updnote") === logFailNote && !el("updcheck").disabled && el("updlog").hidden, text("updnote") + " | " + el("updlog").hidden);

    stubFetch(function(){ return jsonRes({ version: "v1.9.0" }); });
    el("updcheck").click();
    await sleep(50);
    pass("新版未提供日志地址时只读一次并给下载指引", fetchCalls.length === 1 && text("updnote") === releaseDone && el("updlog").hidden, text("updnote") + " | " + fetchCalls.length);

    stubFetch(function(){ return { ok: false, status: 404, json: function(){ return Promise.resolve({}); } }; });
    el("updcheck").click();
    await sleep(40);
    pass("HTTP 404 显示检查失败并恢复按钮", text("updnote") === metaFailNote && !el("updcheck").disabled && cls(el("toast")).indexOf("warn") >= 0, text("updnote") + " | " + cls(el("toast")));
    stubFetch(function(){ return Promise.reject(new Error("offline")); });
    el("updcheck").click();
    await sleep(40);
    pass("网络失败显示检查失败", text("updnote") === metaFailNote && !el("updcheck").disabled, text("updnote"));
    stubFetch(function(){ return jsonRes({}); });
    el("updcheck").click();
    await sleep(40);
    pass("update.json 缺版本字段按失败处理", text("updnote") === metaFailNote && !el("updcheck").disabled, text("updnote"));

    var lateMeta = null;
    stubFetch(function(){ return new Promise(function(resolve){ lateMeta = resolve; }); });
    el("updcheck").click();
    await sleep(8100);
    var metaTimeoutNote = "检查更新超时：网络不可用或访问不了 GitHub，可到 GitHub 手动查看。";
    pass("update.json 8 秒超时后恢复按钮并提示", text("updnote") === metaTimeoutNote && !el("updcheck").disabled && fetchCalls.length === 1 && el("updlog").hidden, text("updnote") + " | " + el("updcheck").disabled);
    if (lateMeta) lateMeta(jsonRes({ version: "v1.9.0", changelog: LOG_URL }));
    await sleep(60);
    pass("超时后迟到的 update.json 不覆盖结果也不请求日志", text("updnote") === metaTimeoutNote && fetchCalls.length === 1 && el("updlog").hidden, text("updnote") + " | " + fetchCalls.length);

    var lateLog = null;
    stubFetch(function(url){
      if (url.indexOf(UPD_BASE + "?t=") === 0) return jsonRes({ version: "v1.9.0", changelog: LOG_URL });
      return new Promise(function(resolve){ lateLog = resolve; });
    });
    el("updcheck").click();
    await sleep(50);
    pass("新版确认后先提示正在读取更新日志", fetchCalls.length === 2 && text("updnote") === releaseNote + "正在读取更新日志…" && el("updcheck").disabled, text("updnote") + " | " + el("updcheck").disabled);
    await sleep(6100);
    pass("更新日志 6 秒超时后恢复按钮并保留下载指引", text("updnote") === logTimeoutNote && !el("updcheck").disabled && el("updlog").hidden, text("updnote") + " | " + el("updcheck").disabled);
    if (lateLog) lateLog(mdRes(mdSample));
    await sleep(60);
    pass("日志超时后迟到的内容不显示", text("updnote") === logTimeoutNote && el("updlog").hidden && text("updlog") === "", text("updnote") + " | " + el("updlog").hidden);

    // ---------- I. 布局 ----------
    pass("390 宽无横向溢出", document.documentElement.scrollWidth <= window.innerWidth + 1, document.documentElement.scrollWidth + " > " + window.innerWidth);

    // ---------- J. 夜景默认 0/0 也能提交（0 = 不改） ----------
    el("nt-apply").click();
    pass("默认 0/0 提交 tune 0 0 all", await waitPending("tune 0 0 all", 2000), pendingNames());
    respond("tune 0 0 all", "@XOK\ttune\t0\t0\tall\n");
    await sleep(40);
    pass("默认 0/0 提交成功且数值保持 0", text("toast") === "多帧 / 降噪已应用" && ntM.value === "0" && ntY.value === "0", text("toast") + " | " + ntM.value + "/" + ntY.value);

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
    if "<script>" not in html_text:
        print("FAIL 页面缺少主脚本 <script>", file=sys.stderr)
        return 1
    # 桥必须先装好：页面初始化时就会同步发 state 请求，晚装的 mock 根本收不到。
    harness = html_text.replace("<script>", BOOT_JS + "\n<script>", 1)
    harness = harness.replace("</body>", TEST_JS + "\n</body>")
    edge = find_edge(args.edge)
    if not edge:
        print("FAIL 未找到 Edge/Chrome，无法运行真实页面交互检查", file=sys.stderr)
        return 2

    with tempfile.TemporaryDirectory(prefix="xcam-webui-polish-") as td:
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
            print(f"  ok   WebUI 打磨四件套 {count} 项断言（{args.width}x{args.height}）")
            return 0
        for line in lines:
            print("  " + ("ok   " if line.startswith("PASS ") else "FAIL ") + line)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
