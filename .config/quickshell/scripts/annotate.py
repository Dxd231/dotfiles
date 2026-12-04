#!/usr/bin/env python3
"""Flatten a screen-annotate document to a PNG.

    annotate.py <doc.json> <out.png>

Prints one JSON line: {"ok": true, "w": <px>, "h": <px>} or {"ok": false, "error": "..."} (exit 1).

The document (written by Services/Annotate.qml):
    { "base": "/path.png" | null,      picture under the drawings (markup: the screenshot, live: a grim frame)
      "w": 1920, "h": 1080,            logical size; may be left out with a base (= base px / scale)
      "scale": 1.5,                    image px per logical px (HiDPI)
      "crop": [x, y, w, h] | null,     logical, applied last
      "items": [ ... ] }               drawn in order

Coordinates and sizes are logical px. Colours are Qt colour strings, as QML's color.toString() gives them:
"#rgb", "#rrggbb" or "#aarrggbb" (alpha FIRST, Qt's order).

Items (`kind`):
    pen        p:[x,y,x,y,...] w c              polyline, round caps/joins (matches a QML PathPolyline)
    highlight  p w c                            flat caps, multiplied onto what is below at HIGHLIGHT_ALPHA
    line       a:[x,y] b:[x,y] w c
    arrow      a b w c                          filled head at b
    rect       r:[x,y,w,h] w c fill? rad?       w = 0 with a fill draws no outline
    ellipse    r w c fill?
    text       x y t size c bg? width? weight?  x,y = top-left of the chip (or the text without bg);
                                                bg draws a pill chip (pad 16x8), width wraps
    step       x y n c size? tc?                numbered disc centred on x,y (size = diameter, default 32)
    blur       r k?                             gaussian blur of what is below, k = radius (default 12)
    pixelate   r k?                             blocks of k px (default 14)
"""
import json
import math
import sys

import cairo
import gi
import numpy as np
from PIL import Image, ImageFilter

gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Pango, PangoCairo  # noqa: E402

FONT = "Google Sans Flex, Rounded-X Mgen+ 1c"
HIGHLIGHT_ALPHA = 0.4
TEXT_PAD = (16, 8)


class DocError(Exception):
    pass


def color(s, default=None):
    if s is None:
        if default is None:
            raise DocError("missing colour")
        s = default
    if not isinstance(s, str) or not s.startswith("#"):
        raise DocError(f"bad colour {s!r}")
    h = s[1:]
    try:
        if len(h) == 3:
            r, g, b = (int(c * 2, 16) for c in h)
            a = 255
        elif len(h) == 6:
            r, g, b, a = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255
        elif len(h) == 8:
            a, r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), int(h[6:8], 16)
        else:
            raise ValueError
    except ValueError:
        raise DocError(f"bad colour {s!r}")
    return (r / 255, g / 255, b / 255, a / 255)


def num(it, key, default=None):
    v = it.get(key, default)
    if not isinstance(v, (int, float)) or isinstance(v, bool) or not math.isfinite(v):
        raise DocError(f"{it.get('kind')}: bad {key} {v!r}")
    return float(v)


def pts(it, key):
    v = it.get(key)
    if not isinstance(v, list) or len(v) < 2 or len(v) % 2 or not all(isinstance(x, (int, float)) for x in v):
        raise DocError(f"{it.get('kind')}: bad {key}")
    return [(float(v[i]), float(v[i + 1])) for i in range(0, len(v), 2)]


def rect(it, key="r"):
    v = it.get(key)
    if not isinstance(v, list) or len(v) != 4 or not all(isinstance(x, (int, float)) for x in v):
        raise DocError(f"{it.get('kind')}: bad {key}")
    x, y, w, h = (float(n) for n in v)
    # a drag up/left gives a negative size
    if w < 0:
        x, w = x + w, -w
    if h < 0:
        y, h = y + h, -h
    return x, y, w, h


# ---- surface <-> PIL (cairo ARGB32 is premultiplied BGRA on little-endian) ----
def surface_from_pil(img):
    a = np.asarray(img.convert("RGBA"), dtype=np.uint16)
    al = a[..., 3:4]
    pre = (a[..., :3] * al + 127) // 255
    bgra = np.concatenate([pre[..., 2:3], pre[..., 1:2], pre[..., 0:1], al], axis=2).astype(np.uint8)
    h, w = bgra.shape[:2]
    stride = cairo.ImageSurface.format_stride_for_width(cairo.FORMAT_ARGB32, w)
    buf = np.zeros((h, stride), dtype=np.uint8)
    buf[:, : w * 4] = bgra.reshape(h, w * 4)
    return cairo.ImageSurface.create_for_data(bytearray(buf.tobytes()), cairo.FORMAT_ARGB32, w, h, stride)


def pil_from_surface(surf, box):
    surf.flush()
    w, h, stride = surf.get_width(), surf.get_height(), surf.get_stride()
    arr = np.ndarray((h, stride), dtype=np.uint8, buffer=surf.get_data())[:, : w * 4].reshape(h, w, 4)
    x0, y0, x1, y1 = box
    sub = arr[y0:y1, x0:x1].astype(np.uint16)
    al = sub[..., 3:4]
    safe = np.where(al == 0, 1, al)
    rgb = np.where(al == 0, 0, (sub[..., [2, 1, 0]] * 255 + safe // 2) // safe)
    return Image.fromarray(np.concatenate([rgb, al], axis=2).clip(0, 255).astype(np.uint8), "RGBA")


def put_pil(surf, img, box):
    patch = surface_from_pil(img)
    cr = cairo.Context(surf)
    cr.set_operator(cairo.OPERATOR_SOURCE)
    cr.set_source_surface(patch, box[0], box[1])
    cr.rectangle(box[0], box[1], box[2] - box[0], box[3] - box[1])
    cr.fill()
    surf.mark_dirty()


# ---- items ----
def polyline(cr, p):
    cr.move_to(*p[0])
    if len(p) == 1:
        cr.line_to(p[0][0] + 0.1, p[0][1])
    for q in p[1:]:
        cr.line_to(*q)


def stroke_group(cr, draw, rgba, op=cairo.OPERATOR_OVER, alpha=1.0):
    # a translucent stroke that crosses itself must not get darker where it overlaps
    cr.push_group()
    cr.set_source_rgba(rgba[0], rgba[1], rgba[2], 1)
    draw()
    cr.pop_group_to_source()
    cr.set_operator(op)
    cr.paint_with_alpha(rgba[3] * alpha)
    cr.set_operator(cairo.OPERATOR_OVER)


def d_pen(cr, it, highlight=False):
    p = pts(it, "p")
    w = num(it, "w", 4)
    rgba = color(it.get("c"))

    def draw():
        cr.set_line_width(w)
        cr.set_line_cap(cairo.LINE_CAP_BUTT if highlight else cairo.LINE_CAP_ROUND)
        cr.set_line_join(cairo.LINE_JOIN_ROUND)
        polyline(cr, p)
        cr.stroke()

    if highlight:
        stroke_group(cr, draw, rgba, cairo.OPERATOR_MULTIPLY, HIGHLIGHT_ALPHA)
    else:
        stroke_group(cr, draw, rgba)


def d_line(cr, it, arrow=False):
    (ax, ay), (bx, by) = pts(it, "a")[0], pts(it, "b")[0]
    w = num(it, "w", 4)
    rgba = color(it.get("c"))
    L = math.hypot(bx - ax, by - ay)
    head = min(max(4 * w, 14), L * 0.6) if arrow else 0

    def draw():
        cr.set_line_width(w)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        if L == 0:
            cr.move_to(ax, ay)
            cr.line_to(ax + 0.1, ay)
            cr.stroke()
            return
        ux, uy = (bx - ax) / L, (by - ay) / L
        ex, ey = bx - ux * head * 0.8, by - uy * head * 0.8
        cr.move_to(ax, ay)
        cr.line_to(ex if arrow else bx, ey if arrow else by)
        cr.stroke()
        if arrow:
            half = head * 0.55
            nx, ny = -uy, ux
            bx0, by0 = bx - ux * head, by - uy * head
            cr.set_line_join(cairo.LINE_JOIN_ROUND)
            cr.set_line_width(max(1.0, w * 0.5))
            cr.move_to(bx, by)
            cr.line_to(bx0 + nx * half, by0 + ny * half)
            cr.line_to(bx0 - nx * half, by0 - ny * half)
            cr.close_path()
            cr.fill_preserve()
            cr.stroke()

    stroke_group(cr, draw, rgba)


def rounded(cr, x, y, w, h, r):
    r = max(0.0, min(r, w / 2, h / 2))
    if r == 0:
        cr.rectangle(x, y, w, h)
        return
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def d_shape(cr, it, ellipse=False):
    x, y, w, h = rect(it)
    sw = num(it, "w", 4)
    fill = color(it["fill"]) if it.get("fill") else None
    rad = num(it, "rad", 0)

    def path():
        if ellipse:
            if w == 0 or h == 0:
                cr.rectangle(x, y, max(w, 0.1), max(h, 0.1))
                return
            cr.save()
            cr.translate(x + w / 2, y + h / 2)
            cr.scale(w / 2, h / 2)
            cr.arc(0, 0, 1, 0, 2 * math.pi)
            cr.restore()
        else:
            rounded(cr, x, y, w, h, rad)

    if fill:
        cr.set_source_rgba(*fill)
        path()
        cr.fill()
    if sw > 0:
        rgba = color(it.get("c"))

        def draw():
            cr.set_line_width(sw)
            cr.set_line_join(cairo.LINE_JOIN_ROUND)
            path()
            cr.stroke()

        stroke_group(cr, draw, rgba)


def text_layout(cr, it):
    # greyscale antialiasing: subpixel (fontconfig's default here) leaves colour fringes in a saved picture
    fo = cairo.FontOptions()
    fo.set_antialias(cairo.ANTIALIAS_GRAY)
    fo.set_hint_style(cairo.HINT_STYLE_NONE)
    fo.set_hint_metrics(cairo.HINT_METRICS_OFF)
    cr.set_font_options(fo)
    lay = PangoCairo.create_layout(cr)
    PangoCairo.context_set_font_options(lay.get_context(), fo)
    lay.context_changed()
    fd =Pango.FontDescription.from_string(FONT)
    fd.set_absolute_size(num(it, "size", 24) * Pango.SCALE)
    fd.set_weight(Pango.Weight(int(num(it, "weight", 500))))
    lay.set_font_description(fd)
    if it.get("width"):
        lay.set_width(int(num(it, "width") * Pango.SCALE))
        lay.set_wrap(Pango.WrapMode.WORD_CHAR)
    t = it.get("t")
    if not isinstance(t, str):
        raise DocError("text: bad t")
    lay.set_text(t, -1)
    return lay


def d_text(cr, it):
    x, y = num(it, "x"), num(it, "y")
    lay = text_layout(cr, it)
    _, log = lay.get_pixel_extents()
    if it.get("bg"):
        px, py = TEXT_PAD
        bw, bh = log.width + 2 * px, log.height + 2 * py
        cr.set_source_rgba(*color(it["bg"]))
        rounded(cr, x, y, bw, bh, num(it, "rad", bh / 2))
        cr.fill()
        x, y = x + px, y + py
    cr.set_source_rgba(*color(it.get("c")))
    cr.move_to(x - log.x, y)
    PangoCairo.show_layout(cr, lay)


def d_step(cr, it):
    x, y = num(it, "x"), num(it, "y")
    d = num(it, "size", 32)
    rgba = color(it.get("c"))
    n = it.get("n")
    if not isinstance(n, (int, str)):
        raise DocError("step: bad n")
    cr.set_source_rgba(*rgba)
    cr.arc(x, y, d / 2, 0, 2 * math.pi)
    cr.fill()
    if it.get("tc"):
        tc = color(it["tc"])
    else:
        lum = 0.2126 * rgba[0] + 0.7152 * rgba[1] + 0.0722 * rgba[2]
        tc = (0, 0, 0, 1) if lum > 0.55 else (1, 1, 1, 1)
    lay = text_layout(cr, {"kind": "step", "t": str(n), "size": d * 0.55, "weight": 700})
    _, ink = lay.get_pixel_extents()
    cr.set_source_rgba(*tc)
    cr.move_to(x - ink.width / 2 - ink.x, y - ink.height / 2 - ink.y)
    PangoCairo.show_layout(cr, lay)


def d_region(surf, it, scale, kind):
    x, y, w, h = rect(it)
    W, H = surf.get_width(), surf.get_height()
    box = (max(0, int(math.floor(x * scale))), max(0, int(math.floor(y * scale))),
           min(W, int(math.ceil((x + w) * scale))), min(H, int(math.ceil((y + h) * scale))))
    if box[2] <= box[0] or box[3] <= box[1]:
        return
    img = pil_from_surface(surf, box)
    if kind == "blur":
        k = num(it, "k", 12) * scale
        # blur with a margin of the picture around it, so the edge does not fade to the clipped border
        m = int(k * 2)
        big = (max(0, box[0] - m), max(0, box[1] - m), min(W, box[2] + m), min(H, box[3] + m))
        src = pil_from_surface(surf, big).filter(ImageFilter.GaussianBlur(k))
        img = src.crop((box[0] - big[0], box[1] - big[1], box[2] - big[0], box[3] - big[1]))
    else:
        k = max(2, int(round(num(it, "k", 14) * scale)))
        sw, sh = max(1, math.ceil(img.width / k)), max(1, math.ceil(img.height / k))
        img = img.resize((sw, sh), Image.BOX).resize((sw * k, sh * k), Image.NEAREST).crop((0, 0, img.width, img.height))
    put_pil(surf, img, box)


def render(doc):
    if not isinstance(doc, dict):
        raise DocError("doc is not an object")
    scale = num(doc, "scale", 1)
    if scale <= 0:
        raise DocError("bad scale")
    base = doc.get("base")
    if base:
        try:
            img = Image.open(base)
            img.load()
        except OSError as e:
            raise DocError(f"base: {e}")
        surf = surface_from_pil(img)
    else:
        w, h = num(doc, "w"), num(doc, "h")
        if w <= 0 or h <= 0:
            raise DocError("bad size")
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, round(w * scale), round(h * scale))
    items = doc.get("items", [])
    if not isinstance(items, list):
        raise DocError("items is not a list")
    for i, it in enumerate(items):
        if not isinstance(it, dict):
            raise DocError(f"item {i} is not an object")
        k = it.get("kind")
        if k in ("blur", "pixelate"):
            d_region(surf, it, scale, k)
            continue
        cr = cairo.Context(surf)
        cr.scale(scale, scale)
        if k == "pen":
            d_pen(cr, it)
        elif k == "highlight":
            d_pen(cr, it, highlight=True)
        elif k == "line":
            d_line(cr, it)
        elif k == "arrow":
            d_line(cr, it, arrow=True)
        elif k == "rect":
            d_shape(cr, it)
        elif k == "ellipse":
            d_shape(cr, it, ellipse=True)
        elif k == "text":
            d_text(cr, it)
        elif k == "step":
            d_step(cr, it)
        else:
            raise DocError(f"item {i}: unknown kind {k!r}")
        surf.flush()
    if doc.get("crop"):
        x, y, w, h = rect(doc, "crop")
        W, H = surf.get_width(), surf.get_height()
        x0, y0 = max(0, round(x * scale)), max(0, round(y * scale))
        x1, y1 = min(W, round((x + w) * scale)), min(H, round((y + h) * scale))
        if x1 - x0 < 1 or y1 - y0 < 1:
            raise DocError("crop is empty")
        out = cairo.ImageSurface(cairo.FORMAT_ARGB32, x1 - x0, y1 - y0)
        cr = cairo.Context(out)
        cr.set_source_surface(surf, -x0, -y0)
        cr.paint()
        surf = out
    return surf


def main(argv):
    if len(argv) != 3:
        print(json.dumps({"ok": False, "error": "usage: annotate.py <doc.json> <out.png>"}))
        return 2
    try:
        with open(argv[1], encoding="utf-8") as f:
            doc = json.load(f)
        surf = render(doc)
        surf.write_to_png(argv[2])
    except (DocError, OSError, ValueError) as e:
        print(json.dumps({"ok": False, "error": str(e)}))
        return 1
    print(json.dumps({"ok": True, "w": surf.get_width(), "h": surf.get_height()}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
