#!/usr/bin/env python3
"""Pipe tests for scripts/annotate.py: python3 scripts/test_annotate.py [--keep <dir>]"""
import json
import os
import subprocess
import sys
import tempfile

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "annotate.py")

keep = sys.argv[sys.argv.index("--keep") + 1] if "--keep" in sys.argv else None
tmp = keep or tempfile.mkdtemp(prefix="annotate-test-")
os.makedirs(tmp, exist_ok=True)
fails = 0


def run(name, doc):
    dp, op = os.path.join(tmp, name + ".json"), os.path.join(tmp, name + ".png")
    with open(dp, "w") as f:
        json.dump(doc, f)
    r = subprocess.run([sys.executable, "-I", SCRIPT, dp, op], capture_output=True, text=True)
    res = json.loads(r.stdout.strip().splitlines()[-1]) if r.stdout.strip() else {"ok": False, "error": r.stderr}
    return res, (Image.open(op).convert("RGBA") if res.get("ok") else None)


def check(name, cond, detail=""):
    global fails
    print(("ok   " if cond else "FAIL ") + name + ("" if cond else "  " + str(detail)))
    if not cond:
        fails += 1


def near(px, want, tol=12):
    return all(abs(a - b) <= tol for a, b in zip(px, want))


# a base picture: left half white, right half a checkerboard (so blur visibly changes it)
base = Image.new("RGBA", (300, 200), (255, 255, 255, 255))
for y in range(200):
    for x in range(150, 300):
        if (x // 4 + y // 4) % 2:
            base.putpixel((x, y), (0, 0, 0, 255))
basep = os.path.join(tmp, "base.png")
base.save(basep)

# pen on base, scale 1
res, img = run("pen", {"base": basep, "scale": 1, "items": [
    {"kind": "pen", "p": [10, 20, 100, 20], "w": 6, "c": "#ff0000"}]})
check("pen ok", res.get("ok") and res["w"] == 300 and res["h"] == 200, res)
check("pen on path", img and near(img.getpixel((50, 20)), (255, 0, 0, 255)), img and img.getpixel((50, 20)))
check("pen not off path", img and near(img.getpixel((50, 40)), (255, 255, 255, 255)))

# Qt #aarrggbb: half-transparent blue on white
res, img = run("alpha", {"base": basep, "items": [
    {"kind": "rect", "r": [10, 10, 40, 40], "w": 0, "fill": "#800000ff"}]})
check("aarrggbb alpha first", img and near(img.getpixel((30, 30)), (127, 127, 255, 255)), img and img.getpixel((30, 30)))

# highlighter multiplies: yellow over black stays black, over white turns pale yellow
res, img = run("hl", {"base": basep, "items": [
    {"kind": "highlight", "p": [10, 100, 290, 100], "w": 20, "c": "#ffff00"}]})
px = img.getpixel((50, 100)) if img else None
check("highlight tints white", px and px[2] < 200 and px[0] > 240, px)
dark = [img.getpixel((x, 100)) for x in range(150, 300)] if img else []
check("highlight keeps black black", any(p[0] < 10 for p in dark))

# crossing translucent pen: same alpha where it overlaps itself
res, img = run("cross", {"base": basep, "items": [
    {"kind": "pen", "p": [20, 150, 120, 150, 70, 130, 70, 190], "w": 10, "c": "#80ff0000"}]})
check("self-overlap not darker", img and near(img.getpixel((70, 150)), img.getpixel((40, 150)), 3),
      img and (img.getpixel((70, 150)), img.getpixel((40, 150))))

# arrow head is filled near b
res, img = run("arrow", {"base": basep, "items": [
    {"kind": "arrow", "a": [10, 50], "b": [140, 50], "w": 4, "c": "#00aa00"}]})
check("arrow shaft", img and near(img.getpixel((60, 50)), (0, 170, 0, 255)))
check("arrow head wider than shaft", img and near(img.getpixel((128, 55)), (0, 170, 0, 255)), img and img.getpixel((128, 55)))

# blur changes only its region
res, img = run("blur", {"base": basep, "items": [{"kind": "blur", "r": [160, 20, 100, 60], "k": 6}]})
inside = img.getpixel((200, 50)) if img else None
check("blur greys the checkerboard", inside and 60 < inside[0] < 200, inside)
check("blur leaves outside", img and img.getpixel((200, 120)) == base.getpixel((200, 120)))

# pixelate: one block is one colour
res, img = run("pix", {"base": basep, "items": [{"kind": "pixelate", "r": [150, 100, 60, 60], "k": 20}]})
blk = {img.getpixel((150 + dx, 100 + dy)) for dx in range(20) for dy in range(20)} if img else set()
check("pixelate block uniform", len(blk) == 1, len(blk))

# blur covers a drawing below it (order matters)
res, img = run("order", {"base": basep, "items": [
    {"kind": "pen", "p": [10, 30, 100, 30], "w": 8, "c": "#0000ff"},
    {"kind": "pixelate", "r": [0, 0, 120, 60], "k": 30}]})
check("region applies to drawings below", img and not near(img.getpixel((50, 30)), (0, 0, 255, 255)), img and img.getpixel((50, 30)))

# scale 1.5 + crop: logical coords map to image px
base15 = os.path.join(tmp, "base15.png")
Image.new("RGBA", (450, 300), (255, 255, 255, 255)).save(base15)
res, img = run("scale", {"base": base15, "scale": 1.5, "crop": [100, 100, 100, 60], "items": [
    {"kind": "pen", "p": [100, 120, 200, 120], "w": 4, "c": "#ff0000"}]})
check("crop size in image px", res.get("ok") and res["w"] == 150 and res["h"] == 90, res)
check("scaled stroke lands", img and near(img.getpixel((75, 30)), (255, 0, 0, 255)), img and img.getpixel((75, 30)))

# no base: transparent canvas (live mode without a frame)
res, img = run("nobase", {"w": 100, "h": 50, "scale": 2, "items": [
    {"kind": "ellipse", "r": [10, 10, 30, 30], "w": 2, "c": "#ff0000", "fill": "#00ff00"}]})
check("no base size", res.get("ok") and res["w"] == 200 and res["h"] == 100, res)
check("no base transparent", img and img.getpixel((190, 90))[3] == 0)
check("ellipse fill", img and near(img.getpixel((50, 50)), (0, 255, 0, 255)))

# text: Japanese renders ink (not tofu-empty), chip drawn behind
res, img = run("text", {"base": basep, "items": [
    {"kind": "text", "x": 10, "y": 120, "t": "日本語テスト", "size": 28, "c": "#000000", "bg": "#ffd0d0"}]})
ink = sum(1 for x in range(10, 150) for y in range(120, 180) if img and img.getpixel((x, y))[0] < 80) if img else 0
check("jp text ink", ink > 150, ink)
check("text chip", img and near(img.getpixel((14, 140)), (255, 208, 208, 255)), img and img.getpixel((14, 140)))

# step badge: contrast text picked
res, img = run("step", {"base": basep, "items": [{"kind": "step", "x": 60, "y": 60, "n": 3, "c": "#1a237e", "size": 40}]})
ring = img.getpixel((60 - 16, 60)) if img else None
check("step disc", ring and near(ring, (26, 35, 126, 255)), ring)
whites = sum(1 for x in range(45, 75) for y in range(45, 75) if img and img.getpixel((x, y))[0] > 200) if img else 0
check("step number in white", whites > 20, whites)

# errors
res, _ = run("badkind", {"w": 10, "h": 10, "items": [{"kind": "nope"}]})
check("unknown kind fails", not res.get("ok") and "unknown kind" in res.get("error", ""), res)
res, _ = run("badcol", {"w": 10, "h": 10, "items": [{"kind": "pen", "p": [0, 0], "w": 2, "c": "red"}]})
check("bad colour fails", not res.get("ok"), res)
res, _ = run("badbase", {"base": "/nonexistent.png", "items": []})
check("missing base fails", not res.get("ok"), res)

print(f"\n{fails} failed" if fails else "\nall passed", "(" + tmp + ")" if keep else "")
if not keep:
    import shutil
    shutil.rmtree(tmp, ignore_errors=True)
sys.exit(1 if fails else 0)
