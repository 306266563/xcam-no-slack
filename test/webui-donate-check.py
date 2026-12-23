#!/usr/bin/env python3
"""真实无头 Edge 的「关于 · 捐赠」回归：主题、两图顺序、焦点与退出路径。

测试只把执行桥注入临时副本，不改正式页面，也不会发出真实网络请求。
原赞赏码/插画从 webroot/assets 原样复制进临时目录，与发布包中的相对路径一致。
"""
import argparse
import hashlib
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
  var test = window.__xcamDonateTest = { calls: [], pending: [], exec: function(cmd, cb){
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
  var T = window.__xcamDonateTest;
  var results = [];
  function pass(name, ok, detail){ results.push((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " :: " + String(detail || ""))); }
  function sleep(ms){ return new Promise(function(resolve){ setTimeout(resolve, ms); }); }
  function by(id){ return document.getElementById(id); }
  function css(el, prop){ return getComputedStyle(el).getPropertyValue(prop).trim(); }
  function hexRgb(hex){
    return "rgb(" + hex.replace("#", "").match(/../g).map(function(x){ return parseInt(x, 16); }).join(", ") + ")";
  }
  function key(k, shift){
    document.dispatchEvent(new KeyboardEvent("keydown", { key: k, shiftKey: !!shift, bubbles: true, cancelable: true }));
  }
  function imageReady(img){
    return new Promise(function(resolve){
      if (img.complete && img.naturalWidth) { resolve(); return; }
      var done = false;
      function finish(){ if (done) return; done = true; resolve(); }
      img.addEventListener("load", finish, { once: true });
      img.addEventListener("error", finish, { once: true });
      setTimeout(finish, 2000);
    });
  }
  function stateText(){
    return [
      "@XKV\tprotocol\t1", "@XKV\tversion\tv1.8.1", "@XKV\tmodel\tTest Phone",
      "@XKV\tplatform\ttest", "@XKV\tchip\ttest-chip", "@XKV\tdevice\ttest",
      "@XKV\tandroid\t15", "@XKV\tmiui\t2", "@XKV\tsoc\t8", "@XKV\tcampkg\tcom.android.camera",
      "@XKV\tcamver\t5.1", "@XKV\thal\theld.so:abc", "@XKV\tenabled\ttrue",
      "@XKV\trisk\tfile", "@XKV\tprofile\tbalanced", "@XKV\tbest\tbalanced", "@XKV\tnm\t2", "@XKV\tnr\t3", "@XKV\tns\tall",
      "@XKV\tswitch\tENABLE_FAST_CAMERA\ttrue\t快速相机\t立即生效",
      "@XKV\tprofile_item\tbalanced\t均衡方案\tfile"
    ].join("\n") + "\n";
  }
  function respond(want, out){
    for (var i = 0; i < T.pending.length; i++) {
      if (T.pending[i].args === want) { T.pending.splice(i, 1)[0].cb(out); return true; }
    }
    return false;
  }
  async function main(){
    var trigger = by("donate"), layer = by("donateLayer"), sheet = layer && layer.querySelector(".donate-sheet");
    var closeBtn = by("donateClose"), title = by("donateTitle"), desc = by("donateDesc");
    var qrFig = layer && layer.querySelector(".donate-qr"), artFig = layer && layer.querySelector(".donate-art");
    var qr = qrFig && qrFig.querySelector("img"), art = artFig && artFig.querySelector("img");
    var settings = by("page-settings"), about = trigger && trigger.closest(".card");

    pass("初始加载仅读取一次 state", T.calls.length === 1 && T.calls[0] === "state", JSON.stringify(T.calls));
    respond("state", stateText());
    await sleep(20);
    document.querySelector('#tabbar button[data-tab="settings"]').click();
    await sleep(20);
    pass("关于卡片包含捐赠入口且为设置页最后一张卡",
      !!trigger && !!about && about.parentElement === settings && settings.querySelectorAll(".card")[settings.querySelectorAll(".card").length - 1] === about,
      trigger ? trigger.outerHTML : "missing trigger");
    pass("入口文案、语义和初始态",
      trigger.tagName === "BUTTON" && trigger.textContent.trim() === "捐赠作者" &&
      trigger.getAttribute("aria-haspopup") === "dialog" && trigger.getAttribute("aria-controls") === "donateLayer" &&
      trigger.getAttribute("aria-expanded") === "false" && !!trigger.querySelector("svg[aria-hidden=true]"),
      trigger.outerHTML);
    pass("入口沿用可读对比度的 primary 主题变量",
      css(trigger, "background-color") === css(document.documentElement, "--primary").replace(/^#(..)(..)(..)$/, function(_, r, g, b){
        return "rgb(" + parseInt(r, 16) + ", " + parseInt(g, 16) + ", " + parseInt(b, 16) + ")";
      }) && css(trigger, "display") === "flex",
      css(trigger, "background-color") + " vs " + css(document.documentElement, "--primary"));
    pass("弹层初始隐藏且带完整对话框语义",
      !!sheet && layer.hidden === true && layer.tagName === "DIV" &&
      sheet.getAttribute("role") === "dialog" && sheet.getAttribute("aria-modal") === "true" &&
      sheet.getAttribute("aria-labelledby") === "donateTitle" && sheet.getAttribute("aria-describedby") === "donateDesc",
      layer ? layer.outerHTML.slice(0, 500) : "missing layer");
    pass("两图使用本地相对资产且二维码在上插画在下",
      !!qr && !!art && qr.getAttribute("src") === "assets/donate-code.jpg" && art.getAttribute("src") === "assets/donate-art.jpg" &&
      qrFig.compareDocumentPosition(artFig) & Node.DOCUMENT_POSITION_FOLLOWING && !/^https?:/i.test(qr.src) && !/^https?:/i.test(art.src),
      qr ? qr.outerHTML + " | " + art.outerHTML : "missing images");
    pass("两图 alt 与原图尺寸属性正确",
      qr.alt === "weary 的赞赏码" && qr.width === 1037 && qr.height === 1037 &&
      art.alt === "开源开发者：用收到的捐赠，买一杯续命咖啡（插画）" && art.width === 1000 && art.height === 815,
      qr.alt + " " + art.alt);

    trigger.click();
    await sleep(30);
    pass("点击入口打开弹层并更新展开态",
      layer.hidden === false && !layer.hasAttribute("hidden") && trigger.getAttribute("aria-expanded") === "true" &&
      document.documentElement.classList.contains("donate-open") && document.body.contains(layer),
      layer.outerHTML.slice(0, 240));
    pass("打开后焦点进入关闭按钮", document.activeElement === closeBtn, document.activeElement && (document.activeElement.id || document.activeElement.tagName));
    pass("标题与文案准确",
      title.textContent === "做这个模块纯属为爱发电" && desc.textContent === "如果有帮助到你，可以请作者喝瓶水。",
      title.textContent + " | " + desc.textContent);
    pass("打开时锁住页面滚动", css(document.documentElement, "overflow-y") === "hidden" && css(document.body, "overflow-y") === "hidden",
      css(document.documentElement, "overflow-y") + " | " + css(document.body, "overflow-y"));
    await Promise.all([imageReady(qr), imageReady(art)]);
    pass("两张本地图片实际解码且原始尺寸匹配",
      qr.complete && art.complete && qr.naturalWidth === 1037 && qr.naturalHeight === 1037 &&
      art.naturalWidth === 1000 && art.naturalHeight === 815,
      qr.naturalWidth + "x" + qr.naturalHeight + " | " + art.naturalWidth + "x" + art.naturalHeight);
    var qrRect = qrFig.getBoundingClientRect(), artRect = artFig.getBoundingClientRect();
    var qrImgRect = qr.getBoundingClientRect(), artImgRect = art.getBoundingClientRect();
    var sheetRect = sheet.getBoundingClientRect(), layerRect = layer.getBoundingClientRect();
    pass("实际排版中赞赏码位于插画上方",
      qrRect.width > 0 && artRect.width > 0 && qrRect.top < artRect.top &&
      artRect.top >= qrRect.bottom - 1 && qrRect.width <= 300.5 && artRect.width > qrRect.width,
      JSON.stringify({qr: qrRect.toJSON(), art: artRect.toJSON()}));
    pass("二维码与插画完整等比显示、不裁切",
      Math.abs(qrImgRect.width / qrImgRect.height - 1) < 0.01 &&
      Math.abs(artImgRect.width / artImgRect.height - 1000 / 815) < 0.01 &&
      qrImgRect.width > qrRect.width - 3 && artImgRect.width > artRect.width - 3,
      qrImgRect.width + "x" + qrImgRect.height + " | " + artImgRect.width + "x" + artImgRect.height);
    pass("弹层不溢出视口并保留底部边距",
      sheetRect.left >= 0 && sheetRect.right <= innerWidth + 0.5 && sheetRect.bottom <= innerHeight + 0.5 &&
      layerRect.bottom <= innerHeight + 0.5 && sheetRect.height <= innerHeight && sheetRect.bottom >= innerHeight - 32,
      "viewport=" + innerWidth + "x" + innerHeight + " sheet=" + JSON.stringify(sheetRect.toJSON()));

    var noneCalls = T.calls.length;
    sheet.click();
    await sleep(10);
    pass("点弹层内部不会关闭", layer.hidden === false && T.calls.length === noneCalls, "hidden=" + layer.hidden);
    key("Tab", false);
    pass("Tab 将焦点锁在弹层内", document.activeElement === closeBtn && sheet.contains(document.activeElement), document.activeElement && document.activeElement.id);
    key("Tab", true);
    pass("Shift+Tab 同样不会逃出弹层", document.activeElement === closeBtn && sheet.contains(document.activeElement), document.activeElement && document.activeElement.id);

    key("Escape", false);
    await sleep(10);
    pass("Esc 关闭并移除滚动锁",
      layer.hidden === true && trigger.getAttribute("aria-expanded") === "false" &&
      !document.documentElement.classList.contains("donate-open") && css(document.body, "overflow-y") !== "hidden",
      "hidden=" + layer.hidden);
    pass("Esc 关闭后焦点返回入口", document.activeElement === trigger, document.activeElement && (document.activeElement.id || document.activeElement.tagName));
    pass("打开、浏览、关闭全程没有额外后端命令", T.calls.length === noneCalls, JSON.stringify(T.calls));

    trigger.click();
    layer.click();
    await sleep(10);
    pass("点击遮罩关闭并返还焦点",
      layer.hidden === true && document.activeElement === trigger && trigger.getAttribute("aria-expanded") === "false",
      "hidden=" + layer.hidden + " active=" + (document.activeElement && document.activeElement.id));

    trigger.click();
    closeBtn.click();
    await sleep(10);
    pass("关闭按钮可退出", layer.hidden === true && document.activeElement === trigger, document.activeElement && document.activeElement.id);

    trigger.click();
    var sheetCss = {radius: css(sheet, "border-radius"), bg: css(sheet, "background-color"), fg: css(sheet, "color")};
    key("Escape", false);
    pass("浅色主题下弹层沿用现有卡片与正文配色",
      sheetCss.bg === hexRgb(css(document.documentElement, "--card")) && sheetCss.fg === hexRgb(css(document.documentElement, "--fg")) &&
      parseFloat(sheetCss.radius) >= 30 && sheetCss.bg !== "rgb(239, 240, 245)",
      JSON.stringify(sheetCss) + " card=" + css(document.documentElement, "--card"));
    document.querySelector('#themeseg button[data-theme-opt="dark"]').click();
    await sleep(20);
    trigger.click();
    pass("深色主题下弹层自动切到深色变量",
      document.documentElement.getAttribute("data-theme") === "dark" &&
      css(sheet, "background-color") === hexRgb(css(document.documentElement, "--card")) &&
      css(sheet, "color") === hexRgb(css(document.documentElement, "--fg")) &&
      css(sheet, "background-color") === "rgb(24, 27, 34)",
      css(sheet, "background-color") + " / " + css(sheet, "color") + " card=" + css(document.documentElement, "--card"));
    key("Escape", false);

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
    expected_assets = {
        "donate-code.jpg": (51401, "e79de97fa1e8f9a725c6df3441c8a2060bbc40805255367230d3de669014b16d"),
        "donate-art.jpg": (57904, "40f522e038f6767ae53660915759ba4bf8a07405d1f7a66a315d1e3bcbd62003"),
    }
    for name, (size, digest) in expected_assets.items():
        asset = assets / name
        if not asset.is_file():
            print(f"FAIL 缺少离线资产 webroot/assets/{name}", file=sys.stderr)
            return 2
        payload = asset.read_bytes()
        if len(payload) != size or hashlib.sha256(payload).hexdigest() != digest:
            print(f"FAIL 离线资产 webroot/assets/{name} 与用户原件不一致", file=sys.stderr)
            return 2
    text = (root / "webroot" / "index.html").read_text(encoding="utf-8")
    if text.count("<script>") < 1 or "</body>" not in text:
        print("FAIL 页面缺少脚本或 body 结束标记", file=sys.stderr)
        return 2
    harness = text.replace("<script>", MOCK_JS + "<script>", 1).replace("</body>", TEST_JS + "\n</body>", 1)
    edge = find_edge(args.edge)
    if not edge:
        print("FAIL 未找到 Edge/Chrome", file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory(prefix="xcam-webui-donate-") as td:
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
            print(f"  ok   WebUI 捐赠弹层 {lines[0].split()[2]} 项断言")
            return 0
        for line in lines:
            print("  " + ("ok   " if line.startswith("PASS ") else "FAIL ") + line)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
