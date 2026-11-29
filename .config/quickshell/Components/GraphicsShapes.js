.pragma library

// A port of androidx.graphics.shapes (graphics/graphics-shapes, androidx-main, 2026-11): rounded polygons
// built from vertices + per-vertex CornerRounding, and Morph, which matches the corners of two polygons and
// interpolates their cubics. MaterialShapes.js builds the M3 Expressive shapes on top of it.
// Kept close to the Kotlin (same names, same steps) so upstream fixes can be carried over; points are
// plain {x, y}, a cubic is an 8-number array [a0x, a0y, c0x, c0y, c1x, c1y, a1x, a1y].
//
// Copyright 2022-2025 The Android Open Source Project, Apache License 2.0
// (http://www.apache.org/licenses/LICENSE-2.0); ported to JavaScript for this shell.

var DistanceEpsilon = 1e-4;
var AngleEpsilon = 1e-6;
var RelaxedDistanceEpsilon = 5e-3;
var FloatMinValue = 1.4e-45;   // Kotlin Float.MIN_VALUE, used as a sentinel / start value upstream
var FloatMaxValue = 3.4028235e38;

// --- Point / Utils ---

function pt(x, y) { return { x: x, y: y }; }
function distance(x, y) { return Math.sqrt(x * x + y * y); }
function distanceSquared(x, y) { return x * x + y * y; }
function ptSub(a, b) { return pt(a.x - b.x, a.y - b.y); }
function ptAdd(a, b) { return pt(a.x + b.x, a.y + b.y); }
function ptMul(a, k) { return pt(a.x * k, a.y * k); }
function ptDiv(a, k) { return pt(a.x / k, a.y / k); }
function ptDist(a) { return Math.sqrt(a.x * a.x + a.y * a.y); }
function ptDot(a, b) { return a.x * b.x + a.y * b.y; }
function ptRotate90(a) { return pt(-a.y, a.x); }
function ptClockwise(a, b) { return a.x * b.y - a.y * b.x > 0; }
function ptDirection(a) {
    const d = ptDist(a);
    if (!(d > 0))
        throw new Error("Can't get the direction of a 0-length vector");
    return ptDiv(a, d);
}
function directionVector(x, y) {
    const d = distance(x, y);
    if (!(d > 0))
        throw new Error("Required distance greater than zero");
    return pt(x / d, y / d);
}
function directionVectorAngle(a) { return pt(Math.cos(a), Math.sin(a)); }
function radialToCartesian(radius, angle, center) {
    const d = directionVectorAngle(angle);
    return pt(d.x * radius + (center ? center.x : 0), d.y * radius + (center ? center.y : 0));
}
function interpolate(start, stop, f) { return (1 - f) * start + f * stop; }
function interpolatePt(a, b, f) { return pt(interpolate(a.x, b.x, f), interpolate(a.y, b.y, f)); }
function positiveModulo(num, mod) { return (num % mod + mod) % mod; }
function square(x) { return x * x; }
function convex(previous, current, next) {
    return ptClockwise(ptSub(current, previous), ptSub(next, current));
}
function collinearIsh(aX, aY, bX, bY, cX, cY, tolerance) {
    if (tolerance === undefined)
        tolerance = DistanceEpsilon;
    const ab = ptRotate90(pt(bX - aX, bY - aY));
    const ac = pt(cX - aX, cY - aY);
    const dot = Math.abs(ptDot(ab, ac));
    const rel = tolerance * ptDist(ab) * ptDist(ac);
    return dot < tolerance || dot < rel;
}

// --- Cubic ---

function cubic(a0x, a0y, c0x, c0y, c1x, c1y, a1x, a1y) { return [a0x, a0y, c0x, c0y, c1x, c1y, a1x, a1y]; }
function cubicPts(a0, c0, c1, a1) { return [a0.x, a0.y, c0.x, c0.y, c1.x, c1.y, a1.x, a1.y]; }

function pointOnCurve(c, t) {
    const u = 1 - t;
    return pt(c[0] * (u * u * u) + c[2] * (3 * t * u * u) + c[4] * (3 * t * t * u) + c[6] * (t * t * t),
              c[1] * (u * u * u) + c[3] * (3 * t * u * u) + c[5] * (3 * t * t * u) + c[7] * (t * t * t));
}
function zeroLength(c) {
    return Math.abs(c[0] - c[6]) < DistanceEpsilon && Math.abs(c[1] - c[7]) < DistanceEpsilon;
}
function convexTo(c, next) {
    return convex(pt(c[0], c[1]), pt(c[6], c[7]), pt(next[6], next[7]));
}
function zeroIsh(v) { return Math.abs(v) < DistanceEpsilon; }

// bounds = [minX, minY, maxX, maxY]
function cubicBounds(c, approximate) {
    if (zeroLength(c))
        return [c[0], c[1], c[0], c[1]];
    let minX = Math.min(c[0], c[6]), minY = Math.min(c[1], c[7]);
    let maxX = Math.max(c[0], c[6]), maxY = Math.max(c[1], c[7]);
    if (approximate)
        return [Math.min(minX, Math.min(c[2], c[4])), Math.min(minY, Math.min(c[3], c[5])),
                Math.max(maxX, Math.max(c[2], c[4])), Math.max(maxY, Math.max(c[3], c[5]))];
    function axis(o) {
        let lo = o === 0 ? minX : minY, hi = o === 0 ? maxX : maxY;
        const a = -c[o] + 3 * c[o + 2] - 3 * c[o + 4] + c[o + 6];
        const b = 2 * c[o] - 4 * c[o + 2] + 2 * c[o + 4];
        const cc = -c[o] + c[o + 2];
        const take = t => {
            if (t >= 0 && t <= 1) {
                const p = pointOnCurve(c, t), v = o === 0 ? p.x : p.y;
                if (v < lo) lo = v;
                if (v > hi) hi = v;
            }
        };
        if (zeroIsh(a)) {
            if (b !== 0)
                take(2 * cc / (-2 * b));
        } else {
            const s = b * b - 4 * a * cc;
            if (s >= 0) {
                take((-b + Math.sqrt(s)) / (2 * a));
                take((-b - Math.sqrt(s)) / (2 * a));
            }
        }
        return [lo, hi];
    }
    const xs = axis(0), ys = axis(1);
    return [xs[0], ys[0], xs[1], ys[1]];
}

function split(c, t) {
    const u = 1 - t, p = pointOnCurve(c, t);
    return [
        cubic(c[0], c[1],
              c[0] * u + c[2] * t, c[1] * u + c[3] * t,
              c[0] * (u * u) + c[2] * (2 * u * t) + c[4] * (t * t), c[1] * (u * u) + c[3] * (2 * u * t) + c[5] * (t * t),
              p.x, p.y),
        cubic(p.x, p.y,
              c[2] * (u * u) + c[4] * (2 * u * t) + c[6] * (t * t), c[3] * (u * u) + c[5] * (2 * u * t) + c[7] * (t * t),
              c[4] * u + c[6] * t, c[5] * u + c[7] * t,
              c[6], c[7])
    ];
}
function reverse(c) { return cubic(c[6], c[7], c[4], c[5], c[2], c[3], c[0], c[1]); }
// f(x, y) -> {x, y}
function cubicTransformed(c, f) {
    const out = new Array(8);
    for (let i = 0; i < 8; i += 2) {
        const r = f(c[i], c[i + 1]);
        out[i] = r.x;
        out[i + 1] = r.y;
    }
    return out;
}
function straightLine(x0, y0, x1, y1) {
    return cubic(x0, y0, interpolate(x0, x1, 1 / 3), interpolate(y0, y1, 1 / 3),
                 interpolate(x0, x1, 2 / 3), interpolate(y0, y1, 2 / 3), x1, y1);
}
function circularArc(centerX, centerY, x0, y0, x1, y1) {
    const p0d = directionVector(x0 - centerX, y0 - centerY);
    const p1d = directionVector(x1 - centerX, y1 - centerY);
    const r0 = ptRotate90(p0d), r1 = ptRotate90(p1d);
    const clockwise = ptDot(r0, pt(x1 - centerX, y1 - centerY)) >= 0;
    const cosa = ptDot(p0d, p1d);
    if (cosa > 0.999)
        return straightLine(x0, y0, x1, y1);
    const k = distance(x0 - centerX, y0 - centerY) * 4 / 3
        * (Math.sqrt(2 * (1 - cosa)) - Math.sqrt(1 - cosa * cosa)) / (1 - cosa) * (clockwise ? 1 : -1);
    return cubic(x0, y0, x0 + r0.x * k, y0 + r0.y * k, x1 - r1.x * k, y1 - r1.y * k, x1, y1);
}
function emptyCubic(x0, y0) { return cubic(x0, y0, x0, y0, x0, y0, x0, y0); }

// --- Features ---
// { cubics: [...], kind: "edge" | "corner", convex: bool }

function edge(cubics) { return { cubics: cubics, kind: "edge", convex: false }; }
function corner(cubics, isConvex) { return { cubics: cubics, kind: "corner", convex: isConvex !== false }; }
function featureTransformed(f, fn) {
    const cs = f.cubics.map(c => cubicTransformed(c, fn));
    return f.kind === "edge" ? edge(cs) : corner(cs, f.convex);
}

// --- RoundedCorner (private upstream) ---

function RoundedCorner(p0, p1, p2, rounding) {
    this.p0 = p0;
    this.p1 = p1;
    this.p2 = p2;
    const v01 = ptSub(p0, p1), v21 = ptSub(p2, p1);
    const d01 = ptDist(v01), d21 = ptDist(v21);
    if (d01 > 0 && d21 > 0) {
        this.d1 = ptDiv(v01, d01);
        this.d2 = ptDiv(v21, d21);
        this.cornerRadius = rounding ? rounding.radius : 0;
        this.smoothing = rounding ? rounding.smoothing : 0;
        this.cosAngle = ptDot(this.d1, this.d2);
        this.sinAngle = Math.sqrt(1 - square(this.cosAngle));
        this.expectedRoundCut = this.sinAngle > 1e-3 ? this.cornerRadius * (this.cosAngle + 1) / this.sinAngle : 0;
    } else {
        this.d1 = pt(0, 0);
        this.d2 = pt(0, 0);
        this.cornerRadius = 0;
        this.smoothing = 0;
        this.cosAngle = 0;
        this.sinAngle = 0;
        this.expectedRoundCut = 0;
    }
    this.expectedCut = (1 + this.smoothing) * this.expectedRoundCut;
    this.center = pt(0, 0);
}
RoundedCorner.prototype.getCubics = function (allowedCut0, allowedCut1) {
    if (allowedCut1 === undefined)
        allowedCut1 = allowedCut0;
    const allowedCut = Math.min(allowedCut0, allowedCut1);
    if (this.expectedRoundCut < DistanceEpsilon || allowedCut < DistanceEpsilon || this.cornerRadius < DistanceEpsilon) {
        this.center = this.p1;
        return [straightLine(this.p1.x, this.p1.y, this.p1.x, this.p1.y)];
    }
    const actualRoundCut = Math.min(allowedCut, this.expectedRoundCut);
    const s0 = this._actualSmoothing(allowedCut0), s1 = this._actualSmoothing(allowedCut1);
    const actualR = this.cornerRadius * actualRoundCut / this.expectedRoundCut;
    const centerDistance = Math.sqrt(square(actualR) + square(actualRoundCut));
    this.center = ptAdd(this.p1, ptMul(ptDirection(ptDiv(ptAdd(this.d1, this.d2), 2)), centerDistance));
    const ci0 = ptAdd(this.p1, ptMul(this.d1, actualRoundCut));
    const ci2 = ptAdd(this.p1, ptMul(this.d2, actualRoundCut));
    const flanking0 = this._flanking(actualRoundCut, s0, this.p1, this.p0, ci0, ci2, this.center, actualR);
    const flanking2 = reverse(this._flanking(actualRoundCut, s1, this.p1, this.p2, ci2, ci0, this.center, actualR));
    return [flanking0, circularArc(this.center.x, this.center.y, flanking0[6], flanking0[7], flanking2[0], flanking2[1]), flanking2];
};
RoundedCorner.prototype._actualSmoothing = function (allowedCut) {
    if (allowedCut > this.expectedCut)
        return this.smoothing;
    if (allowedCut > this.expectedRoundCut)
        return this.smoothing * (allowedCut - this.expectedRoundCut) / (this.expectedCut - this.expectedRoundCut);
    return 0;
};
RoundedCorner.prototype._flanking = function (actualRoundCut, smoothingValue, cornerPt, sideStart, segX, otherSegX, circleCenter, actualR) {
    const sideDirection = ptDirection(ptSub(sideStart, cornerPt));
    const curveStart = ptAdd(cornerPt, ptMul(sideDirection, actualRoundCut * (1 + smoothingValue)));
    const p = interpolatePt(segX, ptDiv(ptAdd(segX, otherSegX), 2), smoothingValue);
    const curveEnd = ptAdd(circleCenter, ptMul(directionVector(p.x - circleCenter.x, p.y - circleCenter.y), actualR));
    const circleTangent = ptRotate90(ptSub(curveEnd, circleCenter));
    const anchorEnd = lineIntersection(sideStart, sideDirection, curveEnd, circleTangent) || segX;
    const anchorStart = ptDiv(ptAdd(curveStart, ptMul(anchorEnd, 2)), 3);
    return cubicPts(curveStart, anchorStart, anchorEnd, curveEnd);
};
function lineIntersection(p0, d0, p1, d1) {
    const rd1 = ptRotate90(d1);
    const den = ptDot(d0, rd1);
    if (Math.abs(den) < DistanceEpsilon)
        return null;
    const num = ptDot(ptSub(p1, p0), rd1);
    if (Math.abs(den) < DistanceEpsilon * Math.abs(num))
        return null;
    return ptAdd(p0, ptMul(d0, num / den));
}

// --- RoundedPolygon ---

function RoundedPolygon(features, center) {
    this.features = features;
    this.center = center;
    this.centerX = center.x;
    this.centerY = center.y;
    this.cubics = this._buildCubics();
    // contiguity check, as upstream
    let prev = this.cubics[this.cubics.length - 1];
    for (let i = 0; i < this.cubics.length; i++) {
        const c = this.cubics[i];
        if (Math.abs(c[0] - prev[6]) > DistanceEpsilon || Math.abs(c[1] - prev[7]) > DistanceEpsilon)
            throw new Error("RoundedPolygon must be contiguous");
        prev = c;
    }
}
RoundedPolygon.prototype._buildCubics = function () {
    const out = [];
    const features = this.features;
    let firstCubic = null, lastCubic = null, splitStart = null, splitEnd = null;
    if (features.length > 0 && features[0].cubics.length === 3) {
        const halves = split(features[0].cubics[1], 0.5);
        splitStart = [features[0].cubics[0], halves[0]];
        splitEnd = [halves[1], features[0].cubics[2]];
    }
    for (let i = 0; i <= features.length; i++) {
        let fc;
        if (i === 0 && splitEnd !== null)
            fc = splitEnd;
        else if (i === features.length) {
            if (splitStart !== null)
                fc = splitStart;
            else
                break;
        } else
            fc = features[i].cubics;
        for (let j = 0; j < fc.length; j++) {
            const c = fc[j];
            if (!zeroLength(c)) {
                if (lastCubic !== null)
                    out.push(lastCubic);
                lastCubic = c;
                if (firstCubic === null)
                    firstCubic = c;
            } else if (lastCubic !== null) {
                lastCubic = lastCubic.slice();
                lastCubic[6] = c[6];
                lastCubic[7] = c[7];
            }
        }
    }
    if (lastCubic !== null && firstCubic !== null)
        out.push(cubic(lastCubic[0], lastCubic[1], lastCubic[2], lastCubic[3], lastCubic[4], lastCubic[5], firstCubic[0], firstCubic[1]));
    else
        out.push(cubic(this.centerX, this.centerY, this.centerX, this.centerY, this.centerX, this.centerY, this.centerX, this.centerY));
    return out;
};
RoundedPolygon.prototype.transformed = function (f) {
    const c = f(this.center.x, this.center.y);
    return new RoundedPolygon(this.features.map(ft => featureTransformed(ft, f)), pt(c.x, c.y));
};
RoundedPolygon.prototype.normalized = function () {
    const b = this.calculateBounds();
    const w = b[2] - b[0], h = b[3] - b[1];
    const side = Math.max(w, h);
    const ox = (side - w) / 2 - b[0], oy = (side - h) / 2 - b[1];
    return this.transformed((x, y) => pt((x + ox) / side, (y + oy) / side));
};
RoundedPolygon.prototype.calculateMaxBounds = function () {
    let maxD = 0;
    for (let i = 0; i < this.cubics.length; i++) {
        const c = this.cubics[i];
        const ad = distanceSquared(c[0] - this.centerX, c[1] - this.centerY);
        const m = pointOnCurve(c, 0.5);
        const md = distanceSquared(m.x - this.centerX, m.y - this.centerY);
        maxD = Math.max(maxD, Math.max(ad, md));
    }
    const d = Math.sqrt(maxD);
    return [this.centerX - d, this.centerY - d, this.centerX + d, this.centerY + d];
};
RoundedPolygon.prototype.calculateBounds = function (approximate) {
    if (approximate === undefined)
        approximate = true;
    let minX = FloatMaxValue, minY = FloatMaxValue, maxX = FloatMinValue, maxY = FloatMinValue;
    for (let i = 0; i < this.cubics.length; i++) {
        const b = cubicBounds(this.cubics[i], approximate);
        minX = Math.min(minX, b[0]);
        minY = Math.min(minY, b[1]);
        maxX = Math.max(maxX, b[2]);
        maxY = Math.max(maxY, b[3]);
    }
    return [minX, minY, maxX, maxY];
};

function calculateCenter(vertices) {
    let cx = 0, cy = 0;
    for (let i = 0; i < vertices.length; i += 2) {
        cx += vertices[i];
        cy += vertices[i + 1];
    }
    return pt(cx / (vertices.length / 2), cy / (vertices.length / 2));
}

// CornerRounding: { radius, smoothing }
function CornerRounding(radius, smoothing) {
    return { radius: radius || 0, smoothing: smoothing || 0 };
}
var Unrounded = CornerRounding(0, 0);

// RoundedPolygon(vertices, rounding, perVertexRounding, centerX, centerY) upstream
function fromVertices(vertices, rounding, perVertexRounding, centerX, centerY) {
    if (!rounding)
        rounding = Unrounded;
    if (vertices.length < 6)
        throw new Error("Polygons must have at least 3 vertices");
    if (vertices.length % 2 === 1)
        throw new Error("The vertices array should have even size");
    if (perVertexRounding && perVertexRounding.length * 2 !== vertices.length)
        throw new Error("perVertexRounding list should be either null or the same size as the number of vertices");
    const n = vertices.length / 2;
    const V = i => pt(vertices[i * 2], vertices[i * 2 + 1]);
    const rc = [];
    for (let i = 0; i < n; i++)
        rc.push(new RoundedCorner(V((i + n - 1) % n), V(i), V((i + 1) % n), (perVertexRounding && perVertexRounding[i]) || rounding));
    const cutAdjusts = [];
    for (let ix = 0; ix < n; ix++) {
        const nx = (ix + 1) % n;
        const expectedRoundCut = rc[ix].expectedRoundCut + rc[nx].expectedRoundCut;
        const expectedCut = rc[ix].expectedCut + rc[nx].expectedCut;
        const sideSize = distance(vertices[ix * 2] - vertices[nx * 2], vertices[ix * 2 + 1] - vertices[nx * 2 + 1]);
        if (expectedRoundCut > sideSize)
            cutAdjusts.push([sideSize / expectedRoundCut, 0]);
        else if (expectedCut > sideSize)
            cutAdjusts.push([1, (sideSize - expectedRoundCut) / (expectedCut - expectedRoundCut)]);
        else
            cutAdjusts.push([1, 1]);
    }
    const corners = [];
    for (let i = 0; i < n; i++) {
        const allowed = [];
        for (let delta = 0; delta <= 1; delta++) {
            const ca = cutAdjusts[(i + n - 1 + delta) % n];
            allowed.push(rc[i].expectedRoundCut * ca[0] + (rc[i].expectedCut - rc[i].expectedRoundCut) * ca[1]);
        }
        corners.push(rc[i].getCubics(allowed[0], allowed[1]));
    }
    const features = [];
    for (let i = 0; i < n; i++) {
        const isConvex = convex(V((i + n - 1) % n), V(i), V((i + 1) % n));
        features.push(corner(corners[i], isConvex));
        const last = corners[i][corners[i].length - 1], first = corners[(i + 1) % n][0];
        features.push(edge([straightLine(last[6], last[7], first[0], first[1])]));
    }
    const c = (centerX === undefined || centerY === undefined || centerX === null || centerY === null)
        ? calculateCenter(vertices) : pt(centerX, centerY);
    return new RoundedPolygon(features, c);
}

// RoundedPolygon(features, centerX, centerY) upstream
function fromFeatures(features, centerX, centerY) {
    if (features.length < 2)
        throw new Error("Polygons must have at least 2 features");
    const verts = [];
    for (const f of features)
        for (const c of f.cubics)
            verts.push(c[0], c[1]);
    const cc = calculateCenter(verts);
    return new RoundedPolygon(features, pt(centerX === undefined || isNaN(centerX) ? cc.x : centerX,
                                           centerY === undefined || isNaN(centerY) ? cc.y : centerY));
}

function verticesFromNumVerts(numVertices, radius, centerX, centerY) {
    const out = [];
    for (let i = 0; i < numVertices; i++) {
        const v = radialToCartesian(radius, Math.PI / numVertices * 2 * i);
        out.push(v.x + centerX, v.y + centerY);
    }
    return out;
}

// RoundedPolygon(numVertices, radius, centerX, centerY, rounding, perVertexRounding) upstream
function regular(numVertices, radius, centerX, centerY, rounding, perVertexRounding) {
    if (radius === undefined) radius = 1;
    centerX = centerX || 0;
    centerY = centerY || 0;
    return fromVertices(verticesFromNumVerts(numVertices, radius, centerX, centerY), rounding, perVertexRounding, centerX, centerY);
}

// --- Shapes.kt ---

function circle(numVertices, radius, centerX, centerY) {
    if (numVertices === undefined) numVertices = 8;
    if (radius === undefined) radius = 1;
    if (numVertices < 3)
        throw new Error("Circle must have at least three vertices");
    const theta = Math.PI / numVertices;
    return regular(numVertices, radius / Math.cos(theta), centerX || 0, centerY || 0, CornerRounding(radius));
}

function rectangle(width, height, rounding, perVertexRounding, centerX, centerY) {
    if (width === undefined) width = 2;
    if (height === undefined) height = 2;
    centerX = centerX || 0;
    centerY = centerY || 0;
    const l = centerX - width / 2, t = centerY - height / 2, r = centerX + width / 2, b = centerY + height / 2;
    return fromVertices([r, b, l, b, l, t, r, t], rounding, perVertexRounding, centerX, centerY);
}

function star(numVerticesPerRadius, radius, innerRadius, rounding, innerRounding, perVertexRounding, centerX, centerY) {
    if (radius === undefined) radius = 1;
    if (innerRadius === undefined) innerRadius = 0.5;
    centerX = centerX || 0;
    centerY = centerY || 0;
    if (radius <= 0 || innerRadius <= 0)
        throw new Error("Star radii must both be greater than 0");
    if (innerRadius >= radius)
        throw new Error("innerRadius must be less than radius");
    let pv = perVertexRounding;
    if (!pv && innerRounding) {
        pv = [];
        for (let i = 0; i < numVerticesPerRadius; i++)
            pv.push(rounding || Unrounded, innerRounding);
    }
    const v = [];
    for (let i = 0; i < numVerticesPerRadius; i++) {
        let p = radialToCartesian(radius, Math.PI / numVerticesPerRadius * 2 * i);
        v.push(p.x + centerX, p.y + centerY);
        p = radialToCartesian(innerRadius, Math.PI / numVerticesPerRadius * (2 * i + 1));
        v.push(p.x + centerX, p.y + centerY);
    }
    return fromVertices(v, rounding, pv, centerX, centerY);
}

// --- FloatMapping.kt ---

function progressInRange(p, from, to) {
    return to >= from ? (p >= from && p <= to) : (p >= from || p <= to);
}
function progressDistance(p1, p2) {
    const d = Math.abs(p1 - p2);
    return Math.min(d, 1 - d);
}
function linearMap(xs, ys, x) {
    if (!(x >= 0 && x <= 1))
        throw new Error("Invalid progress: " + x);
    let s = -1;
    for (let i = 0; i < xs.length; i++)
        if (progressInRange(x, xs[i], xs[(i + 1) % xs.length])) {
            s = i;
            break;
        }
    const e = (s + 1) % xs.length;
    const sx = positiveModulo(xs[e] - xs[s], 1), sy = positiveModulo(ys[e] - ys[s], 1);
    const pos = sx < 0.001 ? 0.5 : positiveModulo(x - xs[s], 1) / sx;
    return positiveModulo(ys[s] + sy * pos, 1);
}
function validateProgress(p) {
    let prev = p[p.length - 1], wraps = 0;
    for (let i = 0; i < p.length; i++) {
        const curr = p[i];
        if (!(curr >= 0 && curr < 1))
            throw new Error("FloatMapping - Progress outside of range: " + p.join());
        if (!(progressDistance(curr, prev) > DistanceEpsilon))
            throw new Error("FloatMapping - Progress repeats a value: " + p.join());
        if (curr < prev && ++wraps > 1)
            throw new Error("FloatMapping - Progress wraps more than once: " + p.join());
        prev = curr;
    }
}
function DoubleMapper(mappings) {
    this.src = mappings.map(m => m[0]);
    this.dst = mappings.map(m => m[1]);
    validateProgress(this.src);
    validateProgress(this.dst);
}
DoubleMapper.prototype.map = function (x) { return linearMap(this.src, this.dst, x); };
DoubleMapper.prototype.mapBack = function (x) { return linearMap(this.dst, this.src, x); };

// --- FeatureMapping.kt ---
// a measured feature: { progress, feature }

function featureRepresentativePoint(f) {
    const a = f.cubics[0], b = f.cubics[f.cubics.length - 1];
    return pt((a[0] + b[6]) / 2, (a[1] + b[7]) / 2);
}
function featureDistSquared(f1, f2) {
    if (f1.kind === "corner" && f2.kind === "corner" && f1.convex !== f2.convex)
        return FloatMaxValue;
    const d = ptSub(featureRepresentativePoint(f1), featureRepresentativePoint(f2));
    return d.x * d.x + d.y * d.y;
}
function doMapping(features1, features2) {
    const list = [];
    for (const f1 of features1)
        for (const f2 of features2) {
            const d = featureDistSquared(f1.feature, f2.feature);
            if (d !== FloatMaxValue)
                list.push({ distance: d, f1: f1, f2: f2 });
        }
    list.sort((a, b) => a.distance - b.distance);   // stable, like sortedBy
    if (list.length === 0)
        return [[0, 0], [0.5, 0.5]];
    if (list.length === 1) {
        const p1 = list[0].f1.progress, p2 = list[0].f2.progress;
        return [[p1, p2], [(p1 + 0.5) % 1, (p2 + 0.5) % 1]];
    }
    const mapping = [], used1 = new Set(), used2 = new Set();
    for (const v of list) {
        const f1 = v.f1, f2 = v.f2;
        if (used1.has(f1) || used2.has(f2))
            continue;
        // binarySearchBy(f1.progress) { it.first }
        let lo = 0, hi = mapping.length - 1, found = false;
        while (lo <= hi) {
            const mid = (lo + hi) >>> 1, mv = mapping[mid][0];
            if (mv < f1.progress)
                lo = mid + 1;
            else if (mv > f1.progress)
                hi = mid - 1;
            else {
                found = true;
                break;
            }
        }
        if (found)
            throw new Error("There can't be two features with the same progress");
        const ins = lo, n = mapping.length;
        if (n >= 1) {
            const before = mapping[(ins + n - 1) % n], after = mapping[ins % n];
            if (progressDistance(f1.progress, before[0]) < DistanceEpsilon
                    || progressDistance(f1.progress, after[0]) < DistanceEpsilon
                    || progressDistance(f2.progress, before[1]) < DistanceEpsilon
                    || progressDistance(f2.progress, after[1]) < DistanceEpsilon)
                continue;
            if (n > 1 && !progressInRange(f2.progress, before[1], after[1]))
                continue;
        }
        mapping.splice(ins, 0, [f1.progress, f2.progress]);
        used1.add(f1);
        used2.add(f2);
    }
    return mapping;
}
function featureMapper(features1, features2) {
    const c1 = features1.filter(f => f.feature.kind === "corner");
    const c2 = features2.filter(f => f.feature.kind === "corner");
    return new DoubleMapper(doMapping(c1, c2));
}

// --- PolygonMeasure.kt (LengthMeasurer) ---

var Segments = 3;
function closestProgressTo(c, threshold) {
    let total = 0, remainder = threshold, prev = pt(c[0], c[1]);
    for (let i = 1; i <= Segments; i++) {
        const progress = i / Segments;
        const p = pointOnCurve(c, progress);
        const seg = ptDist(ptSub(p, prev));
        if (seg >= remainder)
            return [progress - (1 - remainder / seg) / Segments, threshold];
        remainder -= seg;
        total += seg;
        prev = p;
    }
    return [1, total];
}
function measureCubic(c) { return closestProgressTo(c, Infinity)[1]; }
function findCubicCutPoint(c, m) { return closestProgressTo(c, m)[0]; }

function MeasuredCubic(c, start, end) {
    if (!(end >= start))
        throw new Error("endOutlineProgress is expected to be equal or greater than startOutlineProgress");
    this.cubic = c;
    this.measuredSize = measureCubic(c);
    this.startOutlineProgress = start;
    this.endOutlineProgress = end;
}
MeasuredCubic.prototype.cutAtProgress = function (cut) {
    const b = Math.min(Math.max(cut, this.startOutlineProgress), this.endOutlineProgress);
    const size = this.endOutlineProgress - this.startOutlineProgress;
    const rel = (b - this.startOutlineProgress) / size;
    const t = findCubicCutPoint(this.cubic, rel * this.measuredSize);
    if (!(t >= 0 && t <= 1))
        throw new Error("Cubic cut point is expected to be between 0 and 1");
    const halves = split(this.cubic, t);
    return [new MeasuredCubic(halves[0], this.startOutlineProgress, b), new MeasuredCubic(halves[1], b, this.endOutlineProgress)];
};

function MeasuredPolygon(features, cubics, outlineProgress) {
    if (outlineProgress.length !== cubics.length + 1)
        throw new Error("Outline progress size is expected to be the cubics size + 1");
    if (outlineProgress[0] !== 0)
        throw new Error("First outline progress value is expected to be zero");
    if (outlineProgress[outlineProgress.length - 1] !== 1)
        throw new Error("Last outline progress value is expected to be one");
    this.features = features;
    const mc = [];
    let start = 0;
    for (let i = 0; i < cubics.length; i++) {
        if (outlineProgress[i + 1] - outlineProgress[i] > DistanceEpsilon) {
            mc.push(new MeasuredCubic(cubics[i], start, outlineProgress[i + 1]));
            start = outlineProgress[i + 1];
        }
    }
    mc[mc.length - 1].endOutlineProgress = 1;
    this.cubics = mc;
}
MeasuredPolygon.prototype.cutAndShift = function (cuttingPoint) {
    if (!(cuttingPoint >= 0 && cuttingPoint <= 1))
        throw new Error("Cutting point is expected to be between 0 and 1");
    if (cuttingPoint < DistanceEpsilon)
        return this;
    const cs = this.cubics;
    let ti = -1;
    for (let i = 0; i < cs.length; i++)
        if (cuttingPoint >= cs[i].startOutlineProgress && cuttingPoint <= cs[i].endOutlineProgress) {
            ti = i;
            break;
        }
    const parts = cs[ti].cutAtProgress(cuttingPoint);
    const ret = [parts[1].cubic];
    for (let i = 1; i < cs.length; i++)
        ret.push(cs[(i + ti) % cs.length].cubic);
    ret.push(parts[0].cubic);
    const op = [];
    for (let index = 0; index < cs.length + 2; index++) {
        if (index === 0)
            op.push(0);
        else if (index === cs.length + 1)
            op.push(1);
        else
            op.push(positiveModulo(cs[(ti + index - 1) % cs.length].endOutlineProgress - cuttingPoint, 1));
    }
    const nf = this.features.map(f => ({ progress: positiveModulo(f.progress - cuttingPoint, 1), feature: f.feature }));
    return new MeasuredPolygon(nf, ret, op);
};
function measurePolygon(polygon) {
    const cubics = [], featureToCubic = [];
    for (const f of polygon.features)
        for (let ci = 0; ci < f.cubics.length; ci++) {
            if (f.kind === "corner" && ci === Math.floor(f.cubics.length / 2))
                featureToCubic.push([f, cubics.length]);
            cubics.push(f.cubics[ci]);
        }
    const measures = [0];
    for (const c of cubics) {
        const m = measureCubic(c);
        if (m < 0)
            throw new Error("Measured cubic is expected to be greater or equal to zero");
        measures.push(measures[measures.length - 1] + m);
    }
    const total = measures[measures.length - 1];
    const op = measures.map(m => m / total);
    const features = featureToCubic.map(fc => ({
        progress: positiveModulo((op[fc[1]] + op[fc[1] + 1]) / 2, 1), feature: fc[0]
    }));
    return new MeasuredPolygon(features, cubics, op);
}

// --- Morph.kt ---

function match(p1, p2) {
    const m1 = measurePolygon(p1), m2 = measurePolygon(p2);
    const mapper = featureMapper(m1.features, m2.features);
    const cut = mapper.map(0);
    const bs1 = m1.cubics, bs2 = m2.cutAndShift(cut).cubics;
    const ret = [];
    let i1 = 0, i2 = 0;
    let b1 = bs1[i1++], b2 = bs2[i2++];
    while (b1 !== undefined && b2 !== undefined) {
        const b1a = i1 === bs1.length ? 1 : b1.endOutlineProgress;
        const b2a = i2 === bs2.length ? 1 : mapper.mapBack(positiveModulo(b2.endOutlineProgress + cut, 1));
        const minb = Math.min(b1a, b2a);
        let seg1, nb1, seg2, nb2;
        if (b1a > minb + AngleEpsilon) {
            const p = b1.cutAtProgress(minb);
            seg1 = p[0];
            nb1 = p[1];
        } else {
            seg1 = b1;
            nb1 = bs1[i1++];
        }
        if (b2a > minb + AngleEpsilon) {
            const p = b2.cutAtProgress(positiveModulo(mapper.map(minb) - cut, 1));
            seg2 = p[0];
            nb2 = p[1];
        } else {
            seg2 = b2;
            nb2 = bs2[i2++];
        }
        ret.push([seg1.cubic, seg2.cubic]);
        b1 = nb1;
        b2 = nb2;
    }
    if (b1 !== undefined || b2 !== undefined)
        throw new Error("Expected both Polygon's Cubic to be fully matched");
    return ret;
}

function Morph(start, end) {
    this.start = start;
    this.end = end;
    this.morphMatch = match(start, end);
}
Morph.prototype.asCubics = function (progress) {
    const out = [], mm = this.morphMatch;
    let first = null, last = null;
    for (let i = 0; i < mm.length; i++) {
        const a = mm[i][0], b = mm[i][1], c = new Array(8);
        for (let k = 0; k < 8; k++)
            c[k] = interpolate(a[k], b[k], progress);
        if (first === null)
            first = c;
        if (last !== null)
            out.push(last);
        last = c;
    }
    if (last !== null && first !== null)
        out.push(cubic(last[0], last[1], last[2], last[3], last[4], last[5], first[0], first[1]));
    return out;
};
Morph.prototype.calculateBounds = function (approximate) {
    const a = this.start.calculateBounds(approximate), b = this.end.calculateBounds(approximate);
    return [Math.min(a[0], b[0]), Math.min(a[1], b[1]), Math.max(a[2], b[2]), Math.max(a[3], b[3])];
};
Morph.prototype.calculateMaxBounds = function () {
    const a = this.start.calculateMaxBounds(), b = this.end.calculateMaxBounds();
    return [Math.min(a[0], b[0]), Math.min(a[1], b[1]), Math.max(a[2], b[2]), Math.max(a[3], b[3])];
};

// --- FeatureDetector.kt: a polygon from loose cubics (used to morph on from a shape caught mid-morph) ---

function straightIsh(c) {
    return !zeroLength(c)
        && collinearIsh(c[0], c[1], c[6], c[7], c[2], c[3], RelaxedDistanceEpsilon)
        && collinearIsh(c[0], c[1], c[6], c[7], c[4], c[5], RelaxedDistanceEpsilon);
}
function smoothesIntoIsh(c, next) {
    return collinearIsh(c[4], c[5], next[2], next[3], c[6], c[7], RelaxedDistanceEpsilon);
}
function alignsIshWith(c, next) {
    return (straightIsh(c) && straightIsh(next) && smoothesIntoIsh(c, next)) || zeroLength(c) || zeroLength(next);
}
function extend(a, b) {
    return zeroLength(a) ? cubic(a[0], a[1], b[2], b[3], b[4], b[5], b[6], b[7])
                         : cubic(a[0], a[1], a[2], a[3], a[4], a[5], b[6], b[7]);
}
function asFeature(c, next) {
    return straightIsh(c) ? edge([c]) : corner([c], convexTo(c, next));
}
function detectFeatures(cubics) {
    if (cubics.length === 0)
        return [];
    const out = [];
    let current = cubics[0];
    for (let i = 0; i < cubics.length; i++) {
        const next = cubics[(i + 1) % cubics.length];
        if (i < cubics.length - 1 && alignsIshWith(current, next)) {
            current = extend(current, next);
            continue;
        }
        out.push(asFeature(current, next));
        if (!smoothesIntoIsh(current, next))
            out.push(asFeature(emptyCubic(current[6], current[7]), next));
        current = next;
    }
    return out;
}
function fromCubics(cubics, centerX, centerY) {
    return fromFeatures(detectFeatures(cubics), centerX, centerY);
}

// --- Matrix helpers (Compose Matrix.rotateZ / scale as used by MaterialShapes) ---

function rotateZ(deg) {
    const r = deg * Math.PI / 180, s = Math.sin(r), c = Math.cos(r);
    return (x, y) => pt(c * x - s * y, s * x + c * y);
}
function scaleXY(sx, sy) {
    return (x, y) => pt(x * sx, y * sy);
}

if (typeof module !== "undefined")
    module.exports = {
        pt, cubic, pointOnCurve, split, reverse, cubicBounds, straightLine, circularArc,
        CornerRounding, Unrounded, RoundedPolygon, fromVertices, fromFeatures, fromCubics, regular,
        circle, rectangle, star, Morph, detectFeatures, rotateZ, scaleXY, measurePolygon
    };
