# Renders one CSS-animated Clawd SVG (github.com/KebeliSamet0/clawd assets/svg) into seamless loop frames:
#   QT_QPA_PLATFORM=offscreen python3 -I scripts/clawd_render.py <svg> <outdir> 20
# then: magick -delay 5 <outdir>/f*.png -crop 232x232+35+48 +repage -set dispose Background -loop 0 -define webp:lossless=true clawd-<name>.webp
import sys, json, math
from PyQt6.QtCore import Qt, QTimer
from PyQt6.QtGui import QColor
from PyQt6.QtWidgets import QApplication
from PyQt6.QtWebEngineWidgets import QWebEngineView

svg, outdir, fps = sys.argv[1], sys.argv[2], int(sys.argv[3])
W, H = 302, 300
app = QApplication(sys.argv)
v = QWebEngineView()
v.page().setBackgroundColor(QColor(0, 0, 0, 0))
v.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)
v.resize(W, H)
src = open(svg).read().replace('width="500" height="500"', f'width="{W}" height="{H}"', 1)
v.setHtml(f'<html><body style="margin:0;background:transparent;overflow:hidden"><div style="width:{W}px;height:{H}px">{src}</div></body></html>')
state = {"i": 0, "n": 0, "loop": 0, "t0": 0}
CAP = 16000

def lcm_ms(ds):
    units = [max(1, round(d / 50)) for d in ds]  # 50ms grid
    l = 1
    for u in units:
        l = l * u // math.gcd(l, u)
    return l * 50

def got_timing(js):
    ts = json.loads(js)
    durs = [t["d"] for t in ts if t["d"] > 0 and t["inf"]]
    once = [t["delay"] + t["d"] * t["it"] for t in ts if not t["inf"]]
    loop = lcm_ms(durs) if durs else 0
    if loop > CAP or loop == 0:
        loop = max(durs + once + [1000])
        loop = min(loop, CAP)
    maxDelay = max([t["delay"] for t in ts] + [0])
    t0 = math.ceil(maxDelay / loop) * loop if loop else 0
    state.update(loop=loop, t0=t0, n=round(loop * fps / 1000))
    print(json.dumps({"svg": svg, "loop": loop, "t0": t0, "frames": state["n"], "durs": sorted(set(durs)), "once": once}), flush=True)
    seek()

def seek():
    t = state["t0"] + state["i"] * 1000 / fps
    v.page().runJavaScript(f"document.getAnimations().forEach(a=>{{a.pause();a.currentTime={t};}});1", lambda _: QTimer.singleShot(60, grab))

def grab():
    v.grab().save(f"{outdir}/f{state['i']:04d}.png")
    state["i"] += 1
    if state["i"] >= state["n"]:
        app.quit()
    else:
        seek()

timing_js = """JSON.stringify(document.getAnimations().map(a=>{const t=a.effect.getComputedTiming();
return {d:t.duration, delay:t.delay, it:(t.iterations===Infinity?1:t.iterations), inf:t.iterations===Infinity};}))"""
v.loadFinished.connect(lambda ok: QTimer.singleShot(500, lambda: v.page().runJavaScript(timing_js, got_timing)))
v.show()
app.exec()
