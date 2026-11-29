pragma Singleton
import QtQuick
import "Components/GraphicsShapes.js" as GS
import "Components/MaterialShapes.js" as MS

// The shell's shapes: the real M3 Expressive set (Components/MaterialShapes.js, a port of androidx
// graphics-shapes), addressed by name ("cookie4", "sunny"). Polygons are cubic outlines in the unit
// square, and a Morph matches two of them corner to corner, as on Android. MorphShape, ShapeBadge,
// ShapeMask, LoadingIndicator and MaterialShape all draw from poly() / morph() / svg().
//
// Rules
//  - A shape means the same thing everywhere. Families: calm, count, festive, playful, special, loud.
//    `boom` is for error / recording / ringing only.
//  - Morph = a state change. Spin = something is running. At most one spinner per surface; continuous
//    cycling only on decorative surfaces (lock screen, idle).
//  - Check each morph pair you use at 0.5.
//  - Detailed shapes need their `minSize`; below it forSize() draws the entry's `small` instead.
//  - Small stuff never gets thin shapes: a shape whose valleys pinch in (fitted inset <= 0.7 with more
//    than two lobes; today flower, star4, boom, softBoom, puffyDiamond) is drawn only at >= 36 px, else its
//    `small`, which must be a full shape. Measured, so a new thin shape follows on its own. A spot that
//    asked for its thin shape on purpose (the bar's power star) opts out with `allowThin`.
//  - Image masks (ShapeMask) use calm / festive shapes only and never spin.
//  - Lopsided shapes (info().lopsided) are placed only where their direction says something (picked with the user
//    2026-11-13): `fan` = grows out of a corner (its square corner sits in it: hot corners, the dock's Downloads
//    stack); `heart` = liked (a Like toggle morphs circle -> heart); `ghostish` = nothing here (empty states).
//    They never spin, sit at 40 px or more, carry their icon on the shape's centroid (ShapeIcon), one per surface.
//    Tried and refused: `arch` crops on cover art, `arrow`/`slanted` behind Up next.
//
// Size convention: a shape that turns (MorphShape, ShapeBadge, LoadingIndicator) is drawn at spinFit(),
// so its farthest point touches the box's inscribed circle and no rotation leaves the box (the old polar
// shapes had the same convention). Still shapes (MaterialShape at fit 1, ShapeMask) fill the box.
//
// Old code addressed shapes by number; `resolve()` still accepts those until every call site is on names.
QtObject {
    id: shapes

    readonly property var legacy: ["softBurst", "cookie9", "pentagon", "pill", "sunny", "cookie4", "oval", "star4"]

    // what the outlines can't say: meaning, the smallest size for the detail, and the stand-in below it.
    // A name missing here (any other M3 shape) has no family, no minimum and falls back to cookie4.
    readonly property var table: ({
        softBurst: { family: "festive", minSize: 14, small: "cookie9" },
        cookie9:   { family: "count", minSize: 0, small: "cookie9" },
        pentagon:  { family: "count", minSize: 0, small: "pentagon" },
        pill:      { family: "calm", minSize: 0, small: "pill" },
        sunny:     { family: "festive", minSize: 14, small: "cookie4" },
        cookie4:   { family: "calm", minSize: 0, small: "cookie4" },
        circle:    { family: "calm", minSize: 0, small: "circle" },
        oval:      { family: "calm", minSize: 0, small: "oval" },
        star4:     { family: "special", minSize: 20, small: "cookie4" },
        squircle:  { family: "calm", minSize: 0, small: "squircle" },
        flower:    { family: "festive", minSize: 20, small: "sunny" },
        clover4:   { family: "playful", minSize: 16, small: "cookie4" },
        clover8:   { family: "playful", minSize: 24, small: "sunny" },
        boom:      { family: "loud", minSize: 24, small: "burst" },
        burst:     { family: "loud", minSize: 16, small: "sunny" }
    })
    readonly property var _noRules: ({ family: "", minSize: 0, small: "cookie4" })
    function rules(shape) {
        const e = table[resolve(shape)];
        return e === undefined ? _noRules : e;
    }

    property var _warned: []

    // name (or an old number) -> a name that exists; an unknown name warns once per distinct value and becomes oval
    function resolve(shape) {
        if (typeof shape === "string" && hasPoly(shape))
            return shape;
        if (typeof shape === "number" && Number.isFinite(shape))
            return legacy[shape] !== undefined ? legacy[shape] : "oval";
        if (_warned.indexOf(String(shape)) < 0) {
            _warned.push(String(shape));
            console.warn("Shapes: unknown shape", shape);
            console.trace();   // names the caller; this used to repeat ~3000 times
        }
        return "oval";
    }

    // the share of the box's half-side free of outline all round, for a shape drawn at spinFit (the old
    // table's `inner`)
    function inner(shape) {
        const n = resolve(shape);
        return info(n).inset * spinFit([n]);
    }

    // the largest glyph that fits inside the shape at `size` px, with a little slack
    function glyphMax(shape, size) {
        return 1.2 * inner(shape) * size / 2;
    }

    // below this many px, thin shapes fall back to their `small`
    readonly property int thinMinSize: 36
    function isThin(shape) {
        const n = resolve(shape), s = info(n).sym;
        return inner(n) <= 0.7 && (s === 1 || s > 2);
    }

    // what to actually draw at `size` px
    function forSize(shape, size, allowThin) {
        const n = resolve(shape), e = rules(n);
        return size < e.minSize || (!allowThin && size < thinMinSize && isThin(n)) ? e.small : n;
    }

    // ---- Polygons, morphs and paths ----

    readonly property var m3Names: MS.names
    readonly property var m3Extras: MS.extras

    property var _polys: ({})
    property var _morphs: ({})
    property var _morphKeys: []
    property var _info: ({})

    function hasPoly(name) {
        return MS.builders[name] !== undefined;
    }

    // a cached normalized polygon; an unknown name warns once and gives the circle
    function poly(name) {
        let p = _polys[name];
        if (p)
            return p;
        if (!hasPoly(name)) {
            if (_warned.indexOf("m3:" + name) < 0) {
                _warned.push("m3:" + name);
                console.warn("Shapes: unknown M3 shape", name);
            }
            return poly("circle");
        }
        p = MS.build(name);
        _polys[name] = p;
        return p;
    }

    // a cached Morph between two named shapes (the last 48 pairs are kept)
    function morph(from, to) {
        const key = from + ">" + to;
        let m = _morphs[key];
        if (m) {
            const i = _morphKeys.indexOf(key);
            _morphKeys.splice(i, 1);
            _morphKeys.push(key);
            return m;
        }
        m = new GS.Morph(poly(from), poly(to));
        _morphs[key] = m;
        _morphKeys.push(key);
        if (_morphKeys.length > 48)
            delete _morphs[_morphKeys.shift()];
        return m;
    }

    // a Morph from loose cubics (an outline caught mid-morph) to a named shape; not cached
    function morphFromCubics(cubics, to) {
        return new GS.Morph(GS.fromCubics(cubics), poly(to));
    }

    // cubics -> an SVG path for PathSvg: scaled into w x h by `k` (1 = the unit square fills the smaller
    // side) and centred by the outline's control-point bounds, like Compose's processPath
    function svg(cubics, w, h, k) {
        if (!cubics.length)
            return "";
        const s = Math.min(w, h) * (k === undefined ? 1 : k);
        let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
        for (let i = 0; i < cubics.length; i++) {
            const c = cubics[i];
            for (let j = 0; j < 8; j += 2) {
                if (c[j] < minX) minX = c[j];
                if (c[j] > maxX) maxX = c[j];
                if (c[j + 1] < minY) minY = c[j + 1];
                if (c[j + 1] > maxY) maxY = c[j + 1];
            }
        }
        const ox = w / 2 - (minX + maxX) / 2 * s, oy = h / 2 - (minY + maxY) / 2 * s;
        const f = v => Math.round(v * 100) / 100;
        const c0 = cubics[0];
        let d = "M" + f(ox + c0[0] * s) + " " + f(oy + c0[1] * s);
        for (let i = 0; i < cubics.length; i++) {
            const c = cubics[i];
            d += "C" + f(ox + c[2] * s) + " " + f(oy + c[3] * s) + " " + f(ox + c[4] * s) + " " + f(oy + c[5] * s)
                + " " + f(ox + c[6] * s) + " " + f(oy + c[7] * s);
        }
        return d + "Z";
    }

    // measured facts about a shape: inset = smallest distance from the box centre (where a glyph goes; 1 =
    // touches the unit square's inscribed circle everywhere, like the polar table's `inner`), reach = the
    // largest (how far it sweeps when it spins), sym = order of rotational symmetry about the shape's own
    // centre (1 = lopsided, 0 = round), cx/cy = the area centroid as an offset from the middle of the control-point
    // bounds (the point svg() centres in the box), in unit-square units: a lopsided shape's visual middle
    function info(name) {
        let e = _info[name];
        if (e)
            return e;
        const p = poly(name), cubics = p.cubics, bins = 5040, far = new Array(bins).fill(0);
        let lo = Infinity, hi = 0, area = 0, ax = 0, ay = 0, prev = null;
        let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
        for (let i = 0; i < cubics.length; i++)
            for (let j = 0; j < 8; j += 2) {
                minX = Math.min(minX, cubics[i][j]);
                maxX = Math.max(maxX, cubics[i][j]);
                minY = Math.min(minY, cubics[i][j + 1]);
                maxY = Math.max(maxY, cubics[i][j + 1]);
            }
        for (let i = 0; i < cubics.length; i++)
            for (let k = 0; k < 48; k++) {
                const q = GS.pointOnCurve(cubics[i], k / 48);
                if (prev) {
                    const cr = prev.x * q.y - q.x * prev.y;
                    area += cr;
                    ax += (prev.x + q.x) * cr;
                    ay += (prev.y + q.y) * cr;
                }
                prev = q;
                const r = Math.sqrt((q.x - 0.5) * (q.x - 0.5) + (q.y - 0.5) * (q.y - 0.5)) * 2;
                lo = Math.min(lo, r);
                hi = Math.max(hi, r);
                const dx = q.x - p.centerX, dy = q.y - p.centerY;
                const b = Math.floor((Math.atan2(dy, dx) / (2 * Math.PI) + 1) * bins) % bins;
                far[b] = Math.max(far[b], Math.sqrt(dx * dx + dy * dy) * 2);
            }
        const turns = n => {
            const step = bins / n;
            for (let b = 0; b < bins; b++) {
                const o = (b + step) % bins;
                if (far[b] > 0 && far[o] > 0 && Math.abs(far[b] - far[o]) > 0.03)
                    return false;
            }
            return true;
        };
        let sym = 1;
        if (turns(16) && turns(15) && turns(7))
            sym = 0;
        else
            for (let n = 16; n > 1; n--)
                if (bins % n === 0 && turns(n)) {
                    sym = n;
                    break;
                }
        const q0 = GS.pointOnCurve(cubics[0], 0), cr = prev.x * q0.y - q0.x * prev.y;
        area += cr;
        ax += (prev.x + q0.x) * cr;
        ay += (prev.y + q0.y) * cr;
        e = { inset: lo, reach: hi, sym: sym, lopsided: sym === 1, cx: ax / (3 * area) - (minX + maxX) / 2, cy: ay / (3 * area) - (minY + maxY) / 2 };
        _info[name] = e;
        return e;
    }

    // the scale that keeps every shape in `names` inside its box while it spins (Compose's
    // calculateScaleFactor for the loading indicator); cached per shape, since turning shapes ask every frame
    property var _fits: ({})
    function spinFit(names) {
        let k = 1;
        for (let i = 0; i < names.length; i++) {
            const n = names[i];
            let f = _fits[n];
            if (f === undefined) {
                const p = poly(n), b = p.calculateBounds(), mb = p.calculateMaxBounds();
                f = Math.min(1, Math.max((b[2] - b[0]) / (mb[2] - mb[0]), (b[3] - b[1]) / (mb[3] - mb[1])));
                _fits[n] = f;
            }
            k = Math.min(k, f);
        }
        return k;
    }

    // cubics -> an SVG path stretched to fill w x h (each axis on its own), for image masks on covers
    // that aren't square; centred by the outline's control-point bounds like svg()
    function svgStretch(cubics, w, h) {
        if (!cubics.length)
            return "";
        let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
        for (let i = 0; i < cubics.length; i++) {
            const c = cubics[i];
            for (let j = 0; j < 8; j += 2) {
                if (c[j] < minX) minX = c[j];
                if (c[j] > maxX) maxX = c[j];
                if (c[j + 1] < minY) minY = c[j + 1];
                if (c[j + 1] > maxY) maxY = c[j + 1];
            }
        }
        const sx = w / Math.max(1e-6, maxX - minX), sy = h / Math.max(1e-6, maxY - minY);
        const f = v => Math.round(v * 100) / 100;
        const X = v => f((v - minX) * sx), Y = v => f((v - minY) * sy);
        const c0 = cubics[0];
        let d = "M" + X(c0[0]) + " " + Y(c0[1]);
        for (let i = 0; i < cubics.length; i++) {
            const c = cubics[i];
            d += "C" + X(c[2]) + " " + Y(c[3]) + " " + X(c[4]) + " " + Y(c[5]) + " " + X(c[6]) + " " + Y(c[7]);
        }
        return d + "Z";
    }
}
