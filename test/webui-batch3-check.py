#!/usr/bin/env python3
"""在真实 Edge 中加载 webroot/index.html，验证第三批 WebUI 交互：
夜景当前 XML 值（加载 / 成功 / 范围切换竞态 / 空态 / 错误态 / 调校后刷新）与
切档前差异预览（加载 / 富数据 / 确认 / 同档 / 缺失档位 / 瞬时失败 / 超时 / 关闭后迟到回包 / 竞态 / 取消）。

只使用 Python 标准库。页面假桥与上一份 polish 测试相同：不改动交付页面，不访问设备。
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
  function el(id){ return document.getElementById(id); }
  function text(id){ var n = el(id); return n ? n.textContent : "<missing #" + id + ">"; }
  function q(sel, root){ return (root || document).querySelector(sel); }
  function qa(sel, root){ return Array.prototype.slice.call((root || document).querySelectorAll(sel)); }

  var mock = window.__xcamTestBridge;
  function pending(){ return mock.pending.slice(0); }
  function hasPending(args){ return mock.pending.some(function(x){ return x.args === args; }); }
  function pendingNames(){ return mock.pending.map(function(x){ return x.args; }).join(" | "); }
  function respondWhere(args, out, last){
    if (last) {
      for (var i = mock.pending.length - 1; i >= 0; i--) {
        if (mock.pending[i].args === args) return deliver(i, out);
      }
    } else {
      for (var j = 0; j < mock.pending.length; j++) {
        if (mock.pending[j].args === args) return deliver(j, out);
      }
    }
    return false;
  }
  function deliver(i, out){
    var item = mock.pending.splice(i, 1)[0];
    item.cb(out);
    return true;
  }
  function respond(args, out){ return respondWhere(args, out, false); }
  function respondLast(args, out){ return respondWhere(args, out, true); }
  async function waitPending(args, ms){
    var waited = 0, step = 20;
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
    "@XKV\tprofile_item\tbalanced\t安全均衡\tsafe",
    "@XKV\tprofile_item\tfast\t快速启动\tfile",
    "@XKV\tprofile_item\tlibmax\t极限\tsafe",
    "@XKV\tswitch\tENABLE_FAST_CAMERA\ttrue\t快速启动\t立即生效"
  ].join("\n");
  var STATE_FAST = STATE.replace("@XKV\tprofile\tbalanced", "@XKV\tprofile\tfast").replace("@XKV\tlast\tprofile balanced", "@XKV\tlast\tprofile fast");
  var STATE_MAIN = STATE.replace("@XKV\tns\tall", "@XKV\tns\t主摄");

  var LIVE_ALL = [
    "@XKV\tlive_status\tok",
    "@XKV\tlive_scope\tall",
    "@XKV\tlive_cam\tall",
    "@XKV\tlive_dev\tpolaris",
    "@XKV\tlive_files\t3",
    "@XKV\tlive_m_min\t2", "@XKV\tlive_m_max\t4", "@XKV\tlive_m_count\t3",
    "@XKV\tlive_y_min\t1", "@XKV\tlive_y_max\t3", "@XKV\tlive_y_count\t3"
  ].join("\n");
  var LIVE_OLD = [
    "@XKV\tlive_status\tok",
    "@XKV\tlive_scope\t主摄",
    "@XKV\tlive_cam\t0",
    "@XKV\tlive_dev\tpolaris",
    "@XKV\tlive_files\t3",
    "@XKV\tlive_m_min\t9", "@XKV\tlive_m_max\t9", "@XKV\tlive_m_count\t1",
    "@XKV\tlive_y_min\t9", "@XKV\tlive_y_max\t9", "@XKV\tlive_y_count\t1"
  ].join("\n");
  var LIVE_MAIN = [
    "@XKV\tlive_status\tok",
    "@XKV\tlive_scope\t主摄",
    "@XKV\tlive_cam\t0",
    "@XKV\tlive_dev\tpolaris",
    "@XKV\tlive_files\t3",
    "@XKV\tlive_m_min\t3", "@XKV\tlive_m_max\t3", "@XKV\tlive_m_count\t1",
    "@XKV\tlive_y_min\t2", "@XKV\tlive_y_max\t2", "@XKV\tlive_y_count\t1"
  ].join("\n");
  var LIVE_MAIN_AFTER = [
    "@XKV\tlive_status\tok",
    "@XKV\tlive_scope\t主摄",
    "@XKV\tlive_cam\t0",
    "@XKV\tlive_dev\tpolaris",
    "@XKV\tlive_files\t3",
    "@XKV\tlive_m_min\t2", "@XKV\tlive_m_max\t2", "@XKV\tlive_m_count\t1",
    "@XKV\tlive_y_min\t1", "@XKV\tlive_y_max\t1", "@XKV\tlive_y_count\t1"
  ].join("\n");
  var LIVE_NOTAGS = [
    "@XKV\tlive_status\tnotags",
    "@XKV\tlive_scope\t主摄",
    "@XKV\tlive_cam\t0",
    "@XKV\tlive_dev\tpolaris",
    "@XKV\tlive_files\t3"
  ].join("\n");

  var PREVIEW_FAST = [
    "@XKV\tpd_from\tbalanced",
    "@XKV\tpd_to\tfast",
    "@XKV\tpd_risk_now\tsafe",
    "@XKV\tpd_risk_need\tfile",
    "@XKV\tpd_risk_ok\t0",
    "@XKV\tpd_add\t1",
    "@XKV\tpd_change\t2",
    "@XKV\tpd_remove\t0",
    "@XKV\tpd_same\t4",
    "@XKV\tpd_skip\t2",
    "@XKV\tpd_skip_risk\t1",
    "@XKV\tpd_skip_switch\t1",
    "@XKV\tpd_reboot\t1",
    "@XKV\tpd_rows\t5",
    "@XKV\tpd_more\t2",
    "@XKV\tpd_remove_prop\t0",
    "@XKV\tpd_remove_file\t0",
    "@XKV\tpdiff\tadd\tprop\tro.cam.fast = 1",
    "@XKV\tpdiff\tchange\tprop\tro.cam.shared：1 → 2",
    "@XKV\tpdiff\tchange\tfile\t/system/etc/camera/fast.xml · fast_mode = on"
  ].join("\n");
  var PREVIEW_SAME = [
    "@XKV\tpd_from\tfast",
    "@XKV\tpd_to\tfast",
    "@XKV\tpd_risk_now\tfile",
    "@XKV\tpd_risk_need\tfile",
    "@XKV\tpd_risk_ok\t1",
    "@XKV\tpd_add\t0",
    "@XKV\tpd_change\t0",
    "@XKV\tpd_remove\t0",
    "@XKV\tpd_same\t7",
    "@XKV\tpd_skip\t0",
    "@XKV\tpd_skip_risk\t0",
    "@XKV\tpd_skip_switch\t0",
    "@XKV\tpd_reboot\t0",
    "@XKV\tpd_rows\t0",
    "@XKV\tpd_more\t0",
    "@XKV\tpd_remove_prop\t0",
    "@XKV\tpd_remove_file\t0"
  ].join("\n");
  var PREVIEW_LIBMAX = [
    "@XKV\tpd_from\tbalanced",
    "@XKV\tpd_to\tlibmax",
    "@XKV\tpd_risk_now\tsafe",
    "@XKV\tpd_risk_need\tlib",
    "@XKV\tpd_risk_ok\t0",
    "@XKV\tpd_add\t1",
    "@XKV\tpd_change\t0",
    "@XKV\tpd_remove\t0",
    "@XKV\tpd_same\t0",
    "@XKV\tpd_skip\t0",
    "@XKV\tpd_skip_risk\t0",
    "@XKV\tpd_skip_switch\t0",
    "@XKV\tpd_reboot\t2",
    "@XKV\tpd_rows\t1",
    "@XKV\tpd_more\t0",
    "@XKV\tpd_remove_prop\t0",
    "@XKV\tpd_remove_file\t0",
    "@XKV\tpdiff\tadd\tlib\tlibcam.hal.so"
  ].join("\n");

  async function main(){
    pass("页面启动后请求 state", await waitPending("state", 3000), pendingNames());
    respond("state", STATE);
    await sleep(50);
    pass("三个档位 chip 已渲染且当前为 balanced",
      qa("#chips button.chip").length === 3 && q("#chips .chip[data-name='balanced']").getAttribute("aria-current") === "true",
      qa("#chips button.chip").length + " | " + (q("#chips .chip[data-name='balanced']") || {}).outerHTML);

    // ---------- A. 夜景当前 XML 值 ----------
    el("open-night").click();
    pass("打开夜景弹层即请求当前 XML 值（all）", await waitPending("night-live all", 3000), pendingNames());
    pass("夜景读取中显示加载态与骨架",
      el("nt-live").getAttribute("aria-busy") === "true" && !!q("#nt-live .nt-skel") && text("nt-live").indexOf("正在读取当前 XML 值") >= 0,
      el("nt-live").getAttribute("aria-busy") + " | " + el("nt-live").innerHTML.slice(0, 300));
    pass("夜景弹层标题与范围按钮就绪",
      text("sheetTitle") === "夜景多帧 / 降噪" && text("sheetKicker") === "LOW LIGHT" && !el("sheetLayer").hidden &&
      qa("#nt-scope button[data-scope]").map(function(b){ return b.getAttribute("data-scope"); }).join(",") === "all,主摄,超广角,长焦,前置",
      text("sheetTitle") + " | " + text("sheetKicker") + " | " + qa("#nt-scope button[data-scope]").map(function(b){ return b.getAttribute("data-scope"); }).join(","));

    respond("night-live all", LIVE_ALL);
    await sleep(40);
    var metrics = qa("#nt-live .nt-live-metric").map(function(m){ return m.querySelector("strong").textContent; });
    pass("成功态渲染范围头部、机型与两份指标",
      el("nt-live").getAttribute("data-state") === "ok" && el("nt-live").getAttribute("aria-busy") === "false" &&
      metrics.join(",") === "2 – 4,1 – 3" && qa("#nt-live .nt-live-metric").length === 2 &&
      text("nt-live").indexOf("全部摄像头") >= 0 && text("nt-live").indexOf("polaris") >= 0 && text("nt-live").indexOf("3 个配置") >= 0,
      el("nt-live").getAttribute("data-state") + " | " + metrics.join(",") + " | " + text("nt-live"));
    pass("成功态说明出现次数与指标标签",
      text("nt-live").indexOf("当前值 · 出现 3 次") >= 0 && text("nt-live").indexOf("多帧帧数") >= 0 && text("nt-live").indexOf("亮降噪强度") >= 0 &&
      qa("#nt-live .nt-live-metric code").map(function(c){ return c.textContent; }).join(",") === "mergenumber,y_nr_level",
      text("nt-live"));
    pass("实时值只读，不改写待提交的调校值（仍为 0/0）", el("nt-m").value === "0" && el("nt-y").value === "0", el("nt-m").value + "/" + el("nt-y").value);

    // 切换作用范围后重新读取；刷新按钮复用并递增序号，旧回包不能覆盖新请求。
    q("#nt-scope button[data-scope='主摄']").click();
    pass("切换作用范围后重新请求 night-live 主摄", await waitPending("night-live 主摄", 3000), pendingNames());
    pass("切换作用范围时重新进入加载态", el("nt-live").getAttribute("aria-busy") === "true" && !!q("#nt-live .nt-skel") && q("#nt-scope button[data-scope='主摄']").getAttribute("aria-pressed") === "true", text("nt-live"));
    el("nt-live-refresh").click();
    await sleep(15);
    var mainCount = pending().filter(function(x){ return x.args === "night-live 主摄"; }).length;
    pass("刷新按钮再次请求同一范围（两个在途请求）", mainCount === 2, pendingNames());
    respond("night-live 主摄", LIVE_OLD);
    await sleep(40);
    pass("较早回包（m/y=9）不覆盖较新请求的加载态",
      el("nt-live").getAttribute("aria-busy") === "true" && text("nt-live").indexOf("正在读取当前 XML 值") >= 0 && text("nt-live").indexOf("9") < 0,
      text("nt-live"));
    respondLast("night-live 主摄", LIVE_MAIN);
    await sleep(40);
    var mainMetrics = qa("#nt-live .nt-live-metric").map(function(m){ return m.querySelector("strong").textContent; });
    pass("最新回包落地：主摄 camera id 0 与 3/2 单值",
      el("nt-live").getAttribute("data-state") === "ok" && mainMetrics.join(",") === "3,2" &&
      text("nt-live").indexOf("主摄") >= 0 && text("nt-live").indexOf("camera id 0") >= 0 && text("nt-live").indexOf("当前值 · 出现 1 次") >= 0,
      mainMetrics.join(",") + " | " + text("nt-live"));
    pass("读取当前 XML 值不会改动调校输入框（仍为 0/0）", el("nt-m").value === "0" && el("nt-y").value === "0", el("nt-m").value + "/" + el("nt-y").value);

    // 空态
    el("nt-live-refresh").click();
    await waitPending("night-live 主摄", 1500);
    respondLast("night-live 主摄", LIVE_NOTAGS);
    await sleep(40);
    pass("无匹配标签时给出明确空态而不是空白卡片",
      el("nt-live").getAttribute("data-state") === "notags" && el("nt-live").getAttribute("aria-busy") === "false" &&
      text("nt-live").indexOf("暂无当前值") >= 0 && text("nt-live").indexOf("未找到本机型段") >= 0 && text("nt-live").indexOf("mergenumber") >= 0,
      el("nt-live").getAttribute("data-state") + " | " + text("nt-live"));

    // 错误态：回包 @XERR，且旧数据应被清掉。
    el("nt-live-refresh").click();
    await waitPending("night-live 主摄", 1500);
    respondLast("night-live 主摄", "@XERR\t读取当前 XML 值失败\n");
    await sleep(40);
    pass("读取失败时显示错误态并清除旧指标",
      el("nt-live").getAttribute("data-state") === "error" && el("nt-live").getAttribute("aria-busy") === "false" &&
      text("nt-live").indexOf("读取失败") >= 0 && text("nt-live").indexOf("读取当前 XML 值失败") >= 0 && qa("#nt-live .nt-live-metric").length === 0,
      el("nt-live").getAttribute("data-state") + " | " + text("nt-live"));

    // 调校成功后自动重读当前 XML 值。
    el("nt-m").value = "2"; el("nt-y").value = "1";
    el("nt-apply").click();
    pass("应用调校发送 tune 2 1 主摄", await waitPending("tune 2 1 主摄", 2000), pendingNames());
    respond("tune 2 1 主摄", "@XOK\ttune\t2\t1\t主摄\n");
    await sleep(25);
    pass("tune 成功后自动重新请求 night-live 主摄", await waitPending("night-live 主摄", 2000), pendingNames());
    respondLast("night-live 主摄", LIVE_MAIN_AFTER);
    await sleep(30);
    var afterMetrics = qa("#nt-live .nt-live-metric").map(function(m){ return m.querySelector("strong").textContent; });
    pass("tune 成功后实时卡片刷新为新值 2/1，toast 正确",
      el("nt-live").getAttribute("data-state") === "ok" && afterMetrics.join(",") === "2,1" && text("toast") === "多帧 / 降噪已应用" &&
      el("nt-m").value === "2" && el("nt-y").value === "1",
      afterMetrics.join(",") + " | " + text("toast") + " | " + el("nt-m").value + "/" + el("nt-y").value);
    pass("tune 成功后 80ms 触发静默 state 刷新", await waitPending("state", 1500), pendingNames());
    respond("state", STATE_MAIN);
    await sleep(40);
    pass("state 刷新后夜景仍保持主摄范围且指标不丢",
      q("#nt-scope button[data-scope='主摄']").getAttribute("aria-pressed") === "true" &&
      qa("#nt-live .nt-live-metric").map(function(m){ return m.querySelector("strong").textContent; }).join(",") === "2,1",
      text("nt-live"));

    el("sheetClose").click();
    await sleep(240);
    pass("关闭夜景弹层后隐藏", el("sheetLayer").hidden === true, el("sheetLayer").hidden);

    // ---------- B. 切档前差异预览 ----------
    var chipFast = q("#chips .chip[data-name='fast']");
    var chipLib = q("#chips .chip[data-name='libmax']");
    chipFast.click();
    pass("点击档位 chip 只发 profile-preview，不直接切档", await waitPending("profile-preview fast", 3000) && !hasPending("profile fast"), pendingNames());
    pass("预览打开即显示标题、当前→目标与计算中",
      !el("sheetLayer").hidden && text("sheetTitle") === "切换档位预览" && text("sheetKicker") === "PROFILE PREVIEW" &&
      qa("#sheetLayer [data-sheet-view='profilepreview']").length === 1 && q("#sheetLayer [data-sheet-view='profilepreview']").hidden === false &&
      text("pvHero").indexOf("balanced") >= 0 && text("pvHero").indexOf("fast") >= 0 && text("pvHero").indexOf("正在计算差异") >= 0 &&
      text("pvBody").indexOf("正在比对当前与目标档位的有效条目") >= 0 && !!q("#pvBody .nt-skel"),
      text("pvHero") + " | " + text("pvBody"));
    pass("加载中确认按钮禁用并显示“正在计算…”", el("pvConfirm").disabled === true && text("pvConfirm") === "正在计算…", el("pvConfirm").disabled + " | " + text("pvConfirm"));

    respond("profile-preview fast", PREVIEW_FAST);
    await sleep(40);
    pass("富数据：路由与三枚 badge（风险不足 / 跳过 / 需重开相机）",
      text("pvHero").indexOf("balanced") >= 0 && text("pvHero").indexOf("fast") >= 0 &&
      text("pvHero").indexOf("风险 safe → 需要 file") >= 0 && !!q("#pvHero .pv-badge.warn") &&
      text("pvHero").indexOf("跳过 2 项") >= 0 && text("pvHero").indexOf("需重开相机") >= 0,
      text("pvHero"));
    pass("风险不足信号：准确说明风险/开关各跳过多少项且不会写入",
      !!q("#pvBody .pv-signal.danger") &&
      text("pvBody").indexOf("当前风险等级不足") >= 0 &&
      text("pvBody").indexOf("当前 RISK_LEVEL=safe，目标档位最高要求 file。因风险不足跳过 1 项、因开关关闭跳过 1 项，均不会写入。切档不会自动提高风险等级。") >= 0 &&
      text("pvBody").indexOf("至少需要") < 0,
      q("#pvBody .pv-signal") && q("#pvBody .pv-signal").textContent);
    pass("三项计数与“不再应用”细分正确",
      q("#pvBody .pv-count.add strong").textContent === "1" && q("#pvBody .pv-count.change strong").textContent === "2" &&
      q("#pvBody .pv-count.remove strong").textContent === "0" && q("#pvBody .pv-count.remove em").textContent === "属性 0 · 其他 0",
      qa("#pvBody .pv-count").map(function(n){ return n.textContent; }).join(" | "));
    pass("meta 行展示保持 / 跳过细分 / 比对总数",
      q("#pvBody .pv-meta").textContent === "保持 4 项 · 被跳过 2 项（风险不足 1 · 开关关闭 1） · 共比对 5 条明细",
      q("#pvBody .pv-meta").textContent);
    pass("提示区包含重启与门控两条说明",
      qa("#pvBody .pv-hint").length === 2 && text("pvBody").indexOf("需重开相机（或按模块提示重启）") >= 0 &&
      text("pvBody").indexOf("被跳过的 2 项不会写入") >= 0 && text("pvBody").indexOf("同档") < 0,
      qa("#pvBody .pv-hint").map(function(n){ return n.textContent; }).join(" | "));
    var pvRows = qa("#pvBody .pv-list .pv-row");
    pass("差异明细 3 行（新增 1 / 变更 2），操作与类型中文标注且标签转义显示",
      pvRows.length === 3 && q("#pvBody .pv-list .pv-op.add").textContent === "新增" && qa("#pvBody .pv-list .pv-op.change").length === 2 &&
      q("#pvBody .pv-list .pv-kind").textContent === "属性" &&
      pvRows[0].querySelector(".pv-label").textContent === "ro.cam.fast = 1" &&
      pvRows[1].querySelector(".pv-label").textContent === "ro.cam.shared：1 → 2" &&
      pvRows[2].querySelector(".pv-label").textContent === "/system/etc/camera/fast.xml · fast_mode = on",
      pvRows.map(function(n){ return n.textContent; }).join(" | "));
    pass("超出显示上限提示剩余条数",
      q("#pvBody .pv-more").textContent === "还有 2 条未列出；以上只显示前 3 条。", q("#pvBody .pv-more").textContent);
    pass("固定语义说明：只读估算、文件不回退、门控与不自动提权",
      text("pvBody").indexOf("预览不会写入任何配置") >= 0 && text("pvBody").indexOf("xcamctl rollback") >= 0 &&
      text("pvBody").indexOf("被跳过的条目本次不会生效") >= 0,
      q("#pvBody .pv-notes").textContent);
    pass("富数据后确认按钮启用并显示“确认切换”", el("pvConfirm").disabled === false && text("pvConfirm") === "确认切换", el("pvConfirm").disabled + " | " + text("pvConfirm"));

    el("pvConfirm").click();
    pass("确认后关闭预览并沿用原流程发送 profile fast", await waitPending("profile fast", 2000) && !hasPending("profile-preview fast"), pendingNames());
    respond("profile fast", "@XOK\tprofile\tfast\n");
    await sleep(30);
    pass("profile 成功后 80ms 触发静默 state 刷新", await waitPending("state", 1500), pendingNames());
    respond("state", STATE_FAST);
    await sleep(250);
    pass("切档成功：toast、chip 当前态、首页 tile 同步",
      text("toast") === "已切到 fast" && q("#chips .chip[data-name='fast']").getAttribute("aria-current") === "true" &&
      text("tileProfile") === "fast" && q("#chips .chip[data-name='balanced']").getAttribute("aria-current") === "false",
      text("toast") + " | " + text("tileProfile") + " | " + q("#chips .chip[data-name='fast']").getAttribute("aria-current"));
    pass("切档成功后预览弹层已完全关闭",
      el("sheetLayer").hidden === true && qa('[aria-controls="sheetLayer"]').every(function(b){ return b.getAttribute("aria-expanded") === "false"; }),
      el("sheetLayer").hidden + " | " + el("sheetLayer").className + " | " + qa('[aria-controls="sheetLayer"]').map(function(b){ return (b.id || "") + "=" + b.getAttribute("aria-expanded"); }).join(","));

    // 同档：重新应用、无差异空态、无跳过提示。
    q("#chips .chip[data-name='fast']").click();
    await waitPending("profile-preview fast", 2000);
    respond("profile-preview fast", PREVIEW_SAME);
    await sleep(40);
    pass("同档预览：风险 badge 为 ok、无跳过 badge",
      text("pvHero").indexOf("风险 file → 需要 file") >= 0 && !!q("#pvHero .pv-badge.ok") && text("pvHero").indexOf("跳过 ") < 0,
      text("pvHero"));
    pass("同档预览：风险门控通过信号与空差异说明",
      !!q("#pvBody .pv-signal.ok") && text("pvBody").indexOf("风险门控通过") >= 0 &&
      text("pvBody").indexOf("满足目标最低要求 file") >= 0 &&
      qa("#pvBody .pv-list .pv-row").length === 0 &&
      q("#pvBody .pv-empty").textContent === "当前已在此档位；没有新增、变更或不再应用的条目，可按需重新应用。",
      text("pvBody"));
    pass("同档预览：显示同档说明且确认按钮为“重新应用”",
      qa("#pvBody .pv-hint").length === 2 && q("#pvBody .pv-hint.calm b").textContent === "同档" &&
      text("pvBody").indexOf("确认后会按原流程重新应用一次") >= 0 &&
      el("pvConfirm").disabled === false && text("pvConfirm") === "重新应用",
      qa("#pvBody .pv-hint").map(function(n){ return n.textContent; }).join(" | ") + " | " + text("pvConfirm"));
    el("pvCancel").click();
    await sleep(240);
    pass("取消只关闭弹层，不发送 profile 请求", el("sheetLayer").hidden === true && !pending().some(function(x){ return x.args.indexOf("profile ") === 0; }), pendingNames());

    // 缺失档位：禁止切换。
    chipLib.click();
    await waitPending("profile-preview libmax", 2000);
    respond("profile-preview libmax", "@XERR\t档位不存在: libmax\n");
    await sleep(40);
    pass("缺失档位：预览失败 badge、错误文案与“无法切换”禁用按钮",
      text("pvHero").indexOf("预览失败") >= 0 && !!q("#pvHero .pv-badge.danger") &&
      text("pvBody").indexOf("档位不存在: libmax") >= 0 && text("pvBody").indexOf("目标档位不可用，不能切换") >= 0 &&
      el("pvConfirm").disabled === true && text("pvConfirm") === "无法切换",
      text("pvHero") + " | " + text("pvConfirm") + " | " + el("pvConfirm").disabled);
    el("pvConfirm").click();
    await sleep(30);
    pass("禁用确认按钮点击后不会发送 profile libmax", !hasPending("profile libmax"), pendingNames());
    el("pvCancel").click();
    await sleep(240);

    // 瞬时错误：允许“仍然切换”。
    chipFast.click();
    await waitPending("profile-preview fast", 2000);
    respond("profile-preview fast", "@XERR\t读取当前档位失败\n");
    await sleep(40);
    pass("瞬时错误：启用“仍然切换”并说明可继续原流程",
      text("pvBody").indexOf("读取当前档位失败") >= 0 && text("pvBody").indexOf("预览失败不影响切换") >= 0 &&
      el("pvConfirm").disabled === false && text("pvConfirm") === "仍然切换",
      text("pvBody") + " | " + text("pvConfirm") + " | " + el("pvConfirm").disabled);
    el("pvCancel").click();
    await sleep(240);

    // 15 秒超时：超时后允许仍然切换；迟到的成功回包不能改写超时态。
    chipLib.click();
    await waitPending("profile-preview libmax", 2000);
    await sleep(15100);
    pass("15 秒无回包：显示超时文案并允许“仍然切换”",
      text("pvBody").indexOf("预览请求超时（15 秒）") >= 0 && el("pvConfirm").disabled === false && text("pvConfirm") === "仍然切换",
      text("pvBody") + " | " + text("pvConfirm") + " | " + el("pvConfirm").disabled);
    respond("profile-preview libmax", PREVIEW_LIBMAX);
    await sleep(40);
    pass("超时后的迟到回包不再改写界面", text("pvBody").indexOf("预览请求超时（15 秒）") >= 0 && text("pvBody").indexOf("libcam.hal.so") < 0, text("pvBody"));
    el("pvCancel").click();
    await sleep(240);

    // 预览竞态：先发 fast，再点 libmax；fast 的旧回包不能覆盖 libmax 的加载态。
    chipFast.click();
    await waitPending("profile-preview fast", 2000);
    chipLib.click();
    await waitPending("profile-preview libmax", 2000);
    respond("profile-preview fast", PREVIEW_FAST);
    await sleep(40);
    pass("点击另一个档位后，旧档位回包被丢弃（仍为 libmax 加载态）",
      q("#pvHero .pv-node.target strong").textContent === "libmax" && q("#pvHero .pv-node:not(.target) strong").textContent === "fast" &&
      !!q("#pvBody .pv-loading") && text("pvBody").indexOf("正在比对当前与目标档位的有效条目") >= 0 &&
      el("pvConfirm").disabled === true && text("pvConfirm") === "正在计算…",
      text("pvHero") + " | " + text("pvConfirm"));
    respond("profile-preview libmax", PREVIEW_LIBMAX);
    await sleep(40);
    pass("最新 libmax 回包落地：需重启设备 badge、lib 新增明细、风险/门控精确说明",
      text("pvHero").indexOf("libmax") >= 0 && text("pvHero").indexOf("需重启设备") >= 0 &&
      q("#pvBody .pv-list .pv-kind").textContent === "HAL 库" && q("#pvBody .pv-list .pv-label").textContent === "libcam.hal.so" &&
      text("pvBody").indexOf("目标包含 HAL 库（lib）的新增或变更：写入后需要重启设备才能生效。") >= 0 &&
      text("pvBody").indexOf("当前 RISK_LEVEL=safe，目标档位最高要求 lib。本次没有被门控跳过的条目。切档不会自动提高风险等级。") >= 0 &&
      el("pvConfirm").disabled === false && text("pvConfirm") === "确认切换",
      text("pvHero") + " | " + text("pvBody"));
    el("pvCancel").click();
    await sleep(240);

    // 关闭后的迟到回包：不能改写已关闭的弹层或触发切档。
    chipFast.click();
    await waitPending("profile-preview fast", 2000);
    el("pvCancel").click();
    await sleep(240);
    respond("profile-preview fast", PREVIEW_FAST);
    await sleep(40);
    pass("关闭后才到的预览回包被忽略且不会发送 profile",
      el("sheetLayer").hidden === true && text("pvConfirm") === "正在计算…" && text("pvBody").indexOf("ro.cam.fast") < 0 &&
      !pending().some(function(x){ return x.args === "profile fast"; }),
      text("pvConfirm") + " | " + text("pvBody"));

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
    harness = html_text.replace("<script>", BOOT_JS + "\n<script>", 1)
    harness = harness.replace("</body>", TEST_JS + "\n</body>")
    edge = find_edge(args.edge)
    if not edge:
        print("FAIL 未找到 Edge/Chrome，无法运行真实页面交互检查", file=sys.stderr)
        return 2

    with tempfile.TemporaryDirectory(prefix="xcam-webui-batch3-") as td:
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
        proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=180)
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
            print(f"  ok   WebUI 第三批交互 {count} 项断言（{args.width}x{args.height}）")
            return 0
        for line in lines:
            print("  " + ("ok   " if line.startswith("PASS ") else "FAIL ") + line)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
