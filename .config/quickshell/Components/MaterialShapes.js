.pragma library
.import "GraphicsShapes.js" as G

// The 35 Material 3 Expressive shapes, ported from Compose Material 3 MaterialShapes.kt (androidx-main,
// 2026-11), plus the shell's own `squircle` and `star4` built the same way. Every polygon is normalized to
// the unit square (0..1) like upstream. Shapes.qml caches and serves them; nothing else should build them.
//
// Copyright 2024-2025 The Android Open Source Project, Apache License 2.0
// (http://www.apache.org/licenses/LICENSE-2.0); ported to JavaScript for this shell.

var R15 = G.CornerRounding(0.15), R20 = G.CornerRounding(0.2), R30 = G.CornerRounding(0.3),
    R50 = G.CornerRounding(0.5), R100 = G.CornerRounding(1);
var rotateNeg45 = G.rotateZ(-45), rotateNeg90 = G.rotateZ(-90), rotateNeg135 = G.rotateZ(-135);

function P(x, y, r, s) {
    return { o: G.pt(x, y), r: r === undefined ? G.Unrounded : G.CornerRounding(r, s) };
}

function doRepeat(points, reps, center, mirroring) {
    const out = [];
    if (mirroring) {
        const angles = points.map(p => Math.atan2(p.o.y - center.y, p.o.x - center.x) * 180 / Math.PI);
        const distances = points.map(p => Math.hypot(p.o.x - center.x, p.o.y - center.y));
        const actualReps = reps * 2, section = 360 / actualReps;
        for (let it = 0; it < actualReps; it++)
            for (let index = 0; index < points.length; index++) {
                const i = it % 2 === 0 ? index : points.length - 1 - index;
                if (i > 0 || it % 2 === 0) {
                    const a = (section * it + (it % 2 === 0 ? angles[i] : section - angles[i] + 2 * angles[0])) / 360 * 2 * Math.PI;
                    out.push({ o: G.pt(Math.cos(a) * distances[i] + center.x, Math.sin(a) * distances[i] + center.y), r: points[i].r });
                }
            }
    } else {
        const np = points.length;
        for (let it = 0; it < np * reps; it++) {
            const a = Math.floor(it / np) * 360 / reps / 360 * 2 * Math.PI;
            const o = points[it % np].o, dx = o.x - center.x, dy = o.y - center.y;
            out.push({ o: G.pt(dx * Math.cos(a) - dy * Math.sin(a) + center.x, dx * Math.sin(a) + dy * Math.cos(a) + center.y), r: points[it % np].r });
        }
    }
    return out;
}

function customPolygon(pnr, reps, mirroring) {
    const center = G.pt(0.5, 0.5);
    const pts = doRepeat(pnr, reps, center, !!mirroring);
    const v = [];
    for (const p of pts)
        v.push(p.o.x, p.o.y);
    return G.fromVertices(v, G.Unrounded, pts.map(p => p.r), center.x, center.y);
}

// raw builders (before normalized()), named as in the shell (camelCase of the Compose names)
var builders = {
    circle: () => G.circle(10),
    square: () => G.rectangle(1, 1, R30),
    slanted: () => customPolygon([P(0.926, 0.970, 0.189, 0.811), P(-0.021, 0.967, 0.187, 0.057)], 2),
    arch: () => G.regular(4, 1, 0, 0, G.Unrounded, [R100, R100, R20, R20]).transformed(rotateNeg135),
    fan: () => customPolygon([P(1.004, 1.000, 0.148, 0.417), P(0.000, 1.000, 0.151), P(0.000, -0.003, 0.148), P(0.978, 0.020, 0.803)], 1),
    arrow: () => customPolygon([P(0.500, 0.892, 0.313), P(-0.216, 1.050, 0.207), P(0.499, -0.160, 0.215, 1.000), P(1.225, 1.060, 0.211)], 1),
    semiCircle: () => G.rectangle(1.6, 1, G.Unrounded, [R20, R20, R100, R100]),
    oval: () => G.circle().transformed(G.scaleXY(1, 0.64)).transformed(rotateNeg45),
    pill: () => customPolygon([P(0.961, 0.039, 0.426), P(1.001, 0.428), P(1.000, 0.609, 1.000)], 2, true),
    triangle: () => G.regular(3, 1, 0, 0, R20).transformed(rotateNeg90),
    diamond: () => customPolygon([P(0.500, 1.096, 0.151, 0.524), P(0.040, 0.500, 0.159)], 2),
    clamShell: () => customPolygon([P(0.171, 0.841, 0.159), P(-0.020, 0.500, 0.140), P(0.170, 0.159, 0.159)], 2),
    pentagon: () => customPolygon([P(0.500, -0.009, 0.172), P(1.030, 0.365, 0.164), P(0.828, 0.970, 0.169)], 1, true),
    gem: () => customPolygon([P(0.499, 1.023, 0.241, 0.778), P(-0.005, 0.792, 0.208), P(0.073, 0.258, 0.228), P(0.433, -0.000, 0.491)], 1, true),
    sunny: () => G.star(8, 1, 0.8, R15),
    verySunny: () => customPolygon([P(0.500, 1.080, 0.085), P(0.358, 0.843, 0.085)], 8),
    cookie4: () => customPolygon([P(1.237, 1.236, 0.258), P(0.500, 0.918, 0.233)], 4),
    cookie6: () => customPolygon([P(0.723, 0.884, 0.394), P(0.500, 1.099, 0.398)], 6),
    cookie7: () => G.star(7, 1, 0.75, R50).transformed(rotateNeg90),
    cookie9: () => G.star(9, 1, 0.8, R50).transformed(rotateNeg90),
    cookie12: () => G.star(12, 1, 0.8, R50).transformed(rotateNeg90),
    ghostish: () => customPolygon([P(0.500, 0, 1.000), P(1, 0, 1.000), P(1, 1.140, 0.254, 0.106), P(0.575, 0.906, 0.253)], 1, true),
    clover4: () => customPolygon([P(0.500, 0.074), P(0.725, -0.099, 0.476)], 4, true),
    clover8: () => customPolygon([P(0.500, 0.036), P(0.758, -0.101, 0.209)], 8),
    burst: () => customPolygon([P(0.500, -0.006, 0.006), P(0.592, 0.158, 0.006)], 12),
    softBurst: () => customPolygon([P(0.193, 0.277, 0.053), P(0.176, 0.055, 0.053)], 10),
    boom: () => customPolygon([P(0.457, 0.296, 0.007), P(0.500, -0.051, 0.007)], 15),
    softBoom: () => customPolygon([P(0.733, 0.454), P(0.839, 0.437, 0.532), P(0.949, 0.449, 0.439, 1.000), P(0.998, 0.478, 0.174)], 16, true),
    flower: () => customPolygon([P(0.370, 0.187), P(0.416, 0.049, 0.381), P(0.479, 0.001, 0.095)], 8, true),
    puffy: () => customPolygon([
        P(0.500, 0.053), P(0.545, -0.040, 0.405), P(0.670, -0.035, 0.426), P(0.717, 0.066, 0.574), P(0.722, 0.128),
        P(0.777, 0.002, 0.360), P(0.914, 0.149, 0.660), P(0.926, 0.289, 0.660), P(0.881, 0.346), P(0.940, 0.344, 0.126),
        P(1.003, 0.437, 0.255)
    ], 2, true).transformed(G.scaleXY(1, 0.742)),
    puffyDiamond: () => customPolygon([P(0.870, 0.130, 0.146), P(0.818, 0.357), P(1.000, 0.332, 0.853)], 4, true),
    pixelCircle: () => customPolygon([
        P(0.500, 0.000), P(0.704, 0.000), P(0.704, 0.065), P(0.843, 0.065), P(0.843, 0.148), P(0.926, 0.148),
        P(0.926, 0.296), P(1.000, 0.296)
    ], 2, true),
    pixelTriangle: () => customPolygon([
        P(0.110, 0.500), P(0.113, 0.000), P(0.287, 0.000), P(0.287, 0.087), P(0.421, 0.087), P(0.421, 0.170),
        P(0.560, 0.170), P(0.560, 0.265), P(0.674, 0.265), P(0.675, 0.344), P(0.789, 0.344), P(0.789, 0.439),
        P(0.888, 0.439)
    ], 1, true),
    bun: () => customPolygon([P(0.796, 0.500), P(0.853, 0.518, 1), P(0.992, 0.631, 1), P(0.968, 1.000, 1)], 2, true),
    heart: () => customPolygon([P(0.500, 0.268, 0.016), P(0.792, -0.066, 0.958), P(1.064, 0.276, 1.000), P(0.501, 0.946, 0.129)], 1, true),

    // the shell's extras, not in MaterialShapes
    squircle: () => G.rectangle(1, 1, G.CornerRounding(0.25, 1)),
    star4: () => G.star(4, 1, 0.5, G.CornerRounding(0.16), G.CornerRounding(0.08))
};

// the order of the M3 shape chart (m3.material.io, Shape > Shape library), then the shell's extras
var names = ["circle", "square", "slanted", "arch", "fan", "arrow", "semiCircle", "oval", "pill", "triangle",
             "diamond", "clamShell", "pentagon", "gem", "sunny", "verySunny", "cookie4", "cookie6", "cookie7",
             "cookie9", "cookie12", "ghostish", "clover4", "clover8", "burst", "softBurst", "boom", "softBoom",
             "flower", "puffy", "puffyDiamond", "pixelCircle", "pixelTriangle", "bun", "heart",
             "squircle", "star4"];
var extras = ["squircle", "star4"];

// a normalized polygon, or null for an unknown name
function build(name) {
    const b = builders[name];
    return b ? b().normalized() : null;
}

if (typeof module !== "undefined")
    module.exports = { build, names, extras, builders };
