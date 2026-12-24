from pathlib import Path
import sys
sys.stdout.reconfigure(encoding="utf-8")
root = Path(__file__).resolve().parent

INK = "#271D33"
CORAL = "#FF6B3D"
CREAM = "#FFF0D2"
BUTTER = "#FFD45C"

OUTER = f'<rect x="1.1" y="1.1" width="21.8" height="21.8" rx="7.2" fill="{INK}"/>'

OPTIONS = [
    dict(key="lens", name="镜头章", en="LENS SEAL", tip="本鱼首选",
         desc="把相机镜头压成一枚小印章，和右边的大镜头直接呼应。最稳，也最耐看。",
         inner=f'''{OUTER}
  <rect x="2.85" y="2.85" width="18.3" height="18.3" rx="5.65" fill="{CORAL}"/>
  <circle cx="12" cy="12" r="6.85" fill="{CREAM}"/>
  <circle cx="12" cy="12" r="4.65" fill="{INK}"/>
  <circle cx="12" cy="12" r="2.9" fill="#FF8B57"/>
  <circle cx="12" cy="12" r="2.9" fill="none" stroke="#FFE292" stroke-width=".65"/>
  <circle cx="10.3" cy="10.28" r="1.08" fill="#FFF9EC"/>'''),
    dict(key="shutter", name="快门钮", en="SHUTTER KEY", tip="最简",
         desc="一颗凸起的柿子橙快门键，轮廓最干净，缩到 14px 也一眼能看清。",
         inner=f'''<circle cx="12" cy="12" r="10.35" fill="{INK}"/>
  <circle cx="12" cy="12" r="7.6" fill="{CORAL}"/>
  <circle cx="12" cy="12" r="4.35" fill="none" stroke="#FFE7C9" stroke-opacity=".82" stroke-width="1.05"/>
  <path d="M8.1 12 A4.6 4.6 0 0 1 11.75 7.42" fill="none" stroke="{BUTTER}" stroke-width="1.55" stroke-linecap="round"/>
  <circle cx="15.05" cy="13.85" r=".85" fill="#D94B27" opacity=".7"/>'''),
    dict(key="flash", name="闪光星", en="FLASH STAR", tip="最跳",
         desc="同款黄油色四角星，呼应大图右上角的闪光。最有波普味，也最活泼。",
         inner=f'''{OUTER}
  <rect x="2.65" y="2.65" width="18.7" height="18.7" rx="5.85" fill="#342744"/>
  <path d="M12 3.2 C12.82 8.2 14.75 10.3 20.8 12 C14.75 13.7 12.82 15.8 12 20.8 C11.18 15.8 9.25 13.7 3.2 12 C9.25 10.3 11.18 8.2 12 3.2 Z" fill="{BUTTER}"/>
  <path d="M12 5.3 C12.58 8.8 13.8 10.35 17.7 11.6 C13.8 12.55 12.58 13.65 12 15.75 C11.42 13.65 10.2 12.55 6.3 11.6 C10.2 10.35 11.42 8.8 12 5.3 Z" fill="#FFF3B9" opacity=".62"/>'''),
    dict(key="camera", name="小相机", en="MINI CAM", tip="最直白",
         desc="直接缩成一台奶油色小相机，识别最快；14px 下细节会比前三个稍挤。",
         inner=f'''{OUTER}
  <rect x="2.85" y="2.85" width="18.3" height="18.3" rx="5.65" fill="{CORAL}"/>
  <path d="M6.8 8.15h2.05l1.08-1.6h4.14l1.08 1.6h2.05c1.24 0 2.24 1 2.24 2.24v6.36c0 1.24-1 2.24-2.24 2.24H6.8c-1.24 0-2.24-1-2.24-2.24V10.4c0-1.24 1-2.24 2.24-2.24Z" fill="{CREAM}"/>
  <circle cx="12" cy="12.72" r="3.38" fill="{INK}"/>
  <circle cx="12" cy="12.72" r="2.05" fill="#FF8B57"/>
  <circle cx="10.95" cy="11.66" r=".68" fill="#FFF9EC"/>
  <circle cx="16.52" cy="9.52" r=".8" fill="{BUTTER}"/>'''),
]


def svg(inner, cls="", width=14, height=14):
    return (f'<svg class="{cls}" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
            f'width="{width}" height="{height}" aria-hidden="true" focusable="false">{inner}</svg>')


def board_html():
    cards = []
    for i, o in enumerate(OPTIONS):
        ic = svg(o["inner"], f"opt-icon opt-{o['key']}", 128, 128)
        small = svg(o["inner"], f"mini-icon mini-{o['key']}", 14, 14)
        cards.append(f'''<article class="card">
      <div class="stage">{ic}</div>
      <div class="headline"><span class="letter">{'ABCD'[i]}</span><span class="tip">{o["tip"]}</span></div>
      <h2>{o["name"]}</h2><div class="en">{o["en"]}</div>
      <p>{o["desc"]}</p>
      <div class="ctx"><span class="real">{small}<b>Xiaomi HyperOS</b></span><span class="ctxlabel">实际 14px</span></div>
    </article>''')
    return f'''<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><style>
*{{box-sizing:border-box}} html,body{{margin:0;width:1280px;height:760px;overflow:hidden}}
body{{font-family:"Microsoft YaHei","Noto Sans SC",sans-serif;color:#1B2A44;background:#F2F0EB;position:relative}}
body:before{{content:"";position:absolute;inset:0;background:radial-gradient(850px 380px at 90% 0%,rgba(255,171,107,.18),transparent 68%)}}
header{{position:relative;padding:34px 48px 17px}}
h1{{font-size:34px;line-height:1.25;margin:0;font-weight:800;letter-spacing:-.035em}}
.sub{{margin:9px 0 0;color:#586273;font-size:16px;line-height:1.55}}
.pill{{float:right;margin-top:7px;background:#172033;color:white;border-radius:18px;padding:8px 15px;font-size:14px;font-weight:600}}
main{{position:relative;display:grid;grid-template-columns:repeat(4,1fr);gap:17px;padding:0 48px}}
.card{{position:relative;background:#fff;border:1px solid #E2DED7;border-radius:27px;padding:22px;height:518px;box-shadow:0 12px 30px rgba(26,36,53,.06)}}
.stage{{height:175px;border-radius:21px;background:linear-gradient(135deg,#EFF8FF 0%,#DFF0FF 47%,#4EBBFA 100%);display:flex;align-items:center;justify-content:center;position:relative}}
.opt-icon{{display:block;width:120px;height:120px;filter:drop-shadow(0 9px 8px rgba(8,42,105,.19))}}
.headline{{display:flex;align-items:center;gap:8px;margin-top:16px}}
.letter{{display:inline-flex;align-items:center;justify-content:center;width:23px;height:23px;border-radius:7px;background:#FF6B3D;color:white;font-size:13px;font-weight:800}}
.tip{{font-size:12px;font-weight:700;color:#B44623;background:#FFF1E8;border-radius:11px;padding:4px 9px}}
h2{{font-size:29px;line-height:1.22;margin:11px 0 0;font-weight:800;letter-spacing:-.02em}}
.en{{font-size:11px;font-weight:700;letter-spacing:.18em;color:#7C8698;margin-top:4px}}
p{{margin:12px 0 0;font-size:15px;line-height:1.72;color:#4B576B;min-height:77px}}
.ctx{{margin-top:14px;border-top:1px solid #ECE8E1;padding-top:14px;display:flex;align-items:center;justify-content:space-between}}
.real{{display:flex;align-items:center;gap:7px;height:32px;padding:0 12px;border-radius:16px;background:#EAF3FF;color:#173453;font-size:13px;letter-spacing:-.01em}}
.real svg{{display:block;width:14px;height:14px;flex:none}}
.real b{{white-space:nowrap}}
.ctxlabel{{font-size:11px;color:#8A92A0;white-space:nowrap}}
footer{{position:relative;padding:17px 48px 0;color:#5D6676;font-size:14px;display:flex;justify-content:space-between}}
footer b{{color:#27344C}}
</style></head><body>
<header><span class="pill">只换顶栏 14px 徽记 · 大相机不动</span><h1>那个 <span style="color:#E4552C">x</span> 换成什么更好？</h1><p class="sub">沿着已确认的复古波普小相机往下做：四个候选都沿用同一套奶油、柿子橙、黄油黄和茄紫墨线。先看大样，再看右边实际 14px 顶栏尺寸。</p></header>
<main>{''.join(cards)}</main>
<footer><span><b>本鱼的第一选择是 A 镜头章</b>：大镜头是相机本体，小徽记是镜头记号，最成套；D 小相机最直白，C 闪光星最活泼。</span><span>生产页未动</span></footer>
</body></html>'''


if __name__ == "__main__":
    for o in OPTIONS:
        (root / f"stamp-{o['key']}.svg").write_text(svg(o["inner"], f"top-retro-stamp stamp-{o['key']}"), encoding="utf-8")
    (root / "stamp-options.html").write_text(board_html(), encoding="utf-8")
    print("wrote four stamp options and stamp-options.html")
