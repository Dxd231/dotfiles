.pragma library
.import "GraphicsShapes.js" as G

// Port of Material 3 Expressive wavy progress indicators from androidx.compose.material3:
//   - WavyProgressIndicator.kt
//   - internal/LinearWavyProgressModifiers.kt
//   - internal/CircularWavyProgressModifiers.kt
//   - ProgressIndicator.kt (indeterminate animation specs & constants)
//   - tokens/{Linear,Circular}ProgressIndicatorTokens.kt, MotionTokens.kt
//
// Copyright 2024-2025 The Android Open Source Project, Apache License 2.0
// (http://www.apache.org/licenses/LICENSE-2.0); ported to JavaScript for this shell.

// --- Tokens (androidx .../tokens/{Linear,Circular}ProgressIndicatorTokens.kt & MotionTokens.kt) ---

var Tokens = {
    // LinearProgressIndicatorTokens.kt
    LinearActiveThickness: 4,
    LinearTrackThickness: 4,
    LinearWaveAmplitude: 3,
    LinearDeterminateWavelength: 40,
    LinearIndeterminateWavelength: 20,
    LinearStopSize: 4,
    LinearTrackActiveSpace: 4,
    LinearWaveHeight: 10,
    LinearContainerWidth: 240,

    // CircularProgressIndicatorTokens.kt
    CircularActiveThickness: 4,
    CircularTrackThickness: 4,
    CircularWaveAmplitude: 1.6,
    CircularWavelength: 15,
    CircularSize: 40,
    CircularWaveSize: 48,
    CircularTrackActiveSpace: 4,
    MinCircularVertexCount: 5,

    // ProgressIndicator.kt — linear indeterminate (1750 ms)
    LinearAnimationDuration: 1750,
    FirstLineHeadDuration: 1000,
    FirstLineTailDuration: 1000,
    SecondLineHeadDuration: 850,
    SecondLineTailDuration: 850,
    FirstLineHeadDelay: 0,
    FirstLineTailDelay: 250,
    SecondLineHeadDelay: 650,
    SecondLineTailDelay: 900,
    FirstLineExitMillis: 1250, // FirstLineTailDelay + FirstLineTailDuration
    HandoffMaxPlaybackSpeed: 2.5,
    HandoffPlaybackRampMillis: 150,

    // ProgressIndicator.kt — circular indeterminate (6000 ms)
    CircularIndeterminateMinProgress: 0.1,
    CircularIndeterminateMaxProgress: 0.87,
    CircularAnimationProgressDuration: 6000,
    CircularAnimationAdditionalRotationDelay: 1500,
    CircularAnimationAdditionalRotationDuration: 300,
    CircularAdditionalRotationDegreesTarget: 360,
    CircularGlobalRotationDegreesTarget: 1080,
    CircularIndeterminateBaseRotation: 90,

    // MotionTokens.kt
    DurationMedium2: 300,
    DurationLong2: 500,
    DurationLong4: 600,
    MinAnimationDuration: 50
};

var _handoffAccel = (Tokens.HandoffMaxPlaybackSpeed - 1) / Tokens.HandoffPlaybackRampMillis;
var _handoffRampDist = (1 + Tokens.HandoffMaxPlaybackSpeed) / 2 * Tokens.HandoffPlaybackRampMillis;

// --- Cubic Bezier Easing (MotionTokens.kt) ---

function _bezierCoord(a, b, t) {
    const u = 1 - t;
    return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t;
}

function _bezierSlope(a, b, t) {
    const u = 1 - t;
    return 3 * u * u * a + 6 * u * t * (b - a) + 3 * t * t * (1 - b);
}

function cubicBezier(x1, y1, x2, y2, x) {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    let t = x;
    for (let i = 0; i < 6; i++) {
        const err = _bezierCoord(x1, x2, t) - x;
        if (Math.abs(err) < 1e-6) return _bezierCoord(y1, y2, t);
        const d = _bezierSlope(x1, x2, t);
        if (Math.abs(d) < 1e-6) break;
        t = Math.max(0, Math.min(1, t - err / d));
    }
    // Bisection fallback for steep curves
    let lo = 0, hi = 1;
    for (let i = 0; i < 14; i++) {
        const mid = (lo + hi) * 0.5;
        if (_bezierCoord(x1, x2, mid) < x) lo = mid;
        else hi = mid;
    }
    return _bezierCoord(y1, y2, (lo + hi) * 0.5);
}

// MotionTokens.EasingStandardCubicBezier (0.2, 0.0, 0.0, 1.0)
function easeStandard(t) { return cubicBezier(0.2, 0.0, 0.0, 1.0, t); }
// MotionTokens.EasingEmphasizedAccelerateCubicBezier (0.3, 0.0, 0.8, 0.15)
function easeEmphasizedAccelerate(t) { return cubicBezier(0.3, 0.0, 0.8, 0.15, t); }
// MotionTokens.EasingEmphasizedDecelerateCubicBezier (0.05, 0.7, 0.1, 1.0)
function easeEmphasizedDecelerate(t) { return cubicBezier(0.05, 0.7, 0.1, 1.0, t); }

// WavyProgressIndicatorDefaults.indicatorAmplitude
function defaultIndicatorAmplitude(progress) {
    if (!Number.isFinite(progress)) return 1;
    return (progress <= 0.1 || progress >= 0.95) ? 0 : 1;
}

// --- Indeterminate Animation Evaluators (ProgressIndicator.kt & *WavyProgressModifiers.kt) ---

function _windowedEase(tMs, delayMs, durMs, easeFn) {
    if (tMs <= delayMs) return 0;
    if (tMs >= delayMs + durMs) return 1;
    return easeFn((tMs - delayMs) / durMs);
}

function linearIndeterminateFractions(playTimeMs, drawSecondLine) {
    const t = ((playTimeMs % Tokens.LinearAnimationDuration) + Tokens.LinearAnimationDuration) % Tokens.LinearAnimationDuration;
    const h1 = _windowedEase(t, Tokens.FirstLineHeadDelay, Tokens.FirstLineHeadDuration, easeEmphasizedAccelerate);
    const t1 = _windowedEase(t, Tokens.FirstLineTailDelay, Tokens.FirstLineTailDuration, easeEmphasizedAccelerate);
    const h2 = drawSecondLine
        ? _windowedEase(t, Tokens.SecondLineHeadDelay, Tokens.SecondLineHeadDuration, easeEmphasizedAccelerate)
        : 0;
    const t2 = drawSecondLine
        ? _windowedEase(t, Tokens.SecondLineTailDelay, Tokens.SecondLineTailDuration, easeEmphasizedAccelerate)
        : 0;
    return [t1, h1, t2, h2];
}

// LinearWavyProgressModifiers.kt handoffExitAnimationSpec
function linearHandoffDurationMs(distanceMs) {
    if (distanceMs <= 0) return 1;
    if (distanceMs <= _handoffRampDist) {
        return Math.max(1, (Math.sqrt(1 + 2 * _handoffAccel * distanceMs) - 1) / _handoffAccel);
    }
    return Math.max(1, Tokens.HandoffPlaybackRampMillis + (distanceMs - _handoffRampDist) / Tokens.HandoffMaxPlaybackSpeed);
}

function linearHandoffDistanceMs(timeMs) {
    if (timeMs <= Tokens.HandoffPlaybackRampMillis) {
        return timeMs + 0.5 * _handoffAccel * timeMs * timeMs;
    }
    return _handoffRampDist + Tokens.HandoffMaxPlaybackSpeed * (timeMs - Tokens.HandoffPlaybackRampMillis);
}

// ProgressIndicator.kt circularIndeterminateProgressAnimationSpec
function circularIndeterminateSweep(playTimeMs) {
    const dur = Tokens.CircularAnimationProgressDuration;
    const t = ((playTimeMs % dur) + dur) % dur;
    const half = dur * 0.5;
    const lo = Tokens.CircularIndeterminateMinProgress;
    const hi = Tokens.CircularIndeterminateMaxProgress;
    if (t <= half) {
        return lo + (hi - lo) * easeStandard(t / half);
    }
    return hi + (lo - hi) * ((t - half) / half);
}

// ProgressIndicator.kt circularIndeterminateRotationAnimationSpec + global rotation
function circularIndeterminateRotation(playTimeMs) {
    const dur = Tokens.CircularAnimationProgressDuration;
    const t = ((playTimeMs % dur) + dur) % dur;
    const globalRot = Tokens.CircularGlobalRotationDegreesTarget * t / dur;
    const stepDelay = Tokens.CircularAnimationAdditionalRotationDelay;     // 1500 ms
    const stepDur = Tokens.CircularAnimationAdditionalRotationDuration;    // 300 ms
    const q = Math.min(3, Math.floor(t / stepDelay));
    const local = t - q * stepDelay;
    const burst = local < stepDur ? easeEmphasizedDecelerate(local / stepDur) : 1;
    const addRot = (q + burst) * 90;
    return globalRot + addRot;
}

function circularHandoffDurationMs(remainingRotationFrac) {
    const f = Math.max(0, Math.min(1, remainingRotationFrac));
    return Tokens.DurationMedium2 + (Tokens.DurationLong4 - Tokens.DurationMedium2) * f;
}

// --- CubicPathMeasure (arc-length measurement & De Casteljau segment slicing) ---

var _LUT_STEPS = 8;

function CubicPathMeasure(cubics) {
    this.cubics = cubics || [];
    const n = this.cubics.length;
    this.cumLen = new Float64Array(n + 1);
    this.segLuts = new Array(n);
    let total = 0;
    for (let i = 0; i < n; i++) {
        const c = this.cubics[i];
        const lut = new Float64Array(_LUT_STEPS + 1);
        let px = c[0], py = c[1], acc = 0;
        for (let s = 1; s <= _LUT_STEPS; s++) {
            const p = G.pointOnCurve(c, s / _LUT_STEPS);
            acc += Math.hypot(p.x - px, p.y - py);
            lut[s] = acc;
            px = p.x;
            py = p.y;
        }
        this.segLuts[i] = lut;
        total += acc;
        this.cumLen[i + 1] = total;
    }
    this.totalLength = total;
}

CubicPathMeasure.prototype._locate = function (dist) {
    const n = this.cubics.length;
    if (n === 0 || dist <= 0) return { idx: 0, t: 0 };
    if (dist >= this.totalLength) return { idx: n - 1, t: 1 };
    let lo = 0, hi = n - 1;
    while (lo < hi) {
        const mid = (lo + hi) >> 1;
        if (this.cumLen[mid + 1] < dist) lo = mid + 1;
        else hi = mid;
    }
    const localDist = dist - this.cumLen[lo];
    const lut = this.segLuts[lo];
    const segLen = lut[_LUT_STEPS];
    if (segLen <= 1e-8) return { idx: lo, t: 0 };
    let s = 1;
    while (s < _LUT_STEPS && lut[s] < localDist) s++;
    const d0 = lut[s - 1], d1 = lut[s];
    const frac = d1 > d0 ? (localDist - d0) / (d1 - d0) : 0;
    const t = ((s - 1) + Math.max(0, Math.min(1, frac))) / _LUT_STEPS;
    return { idx: lo, t: t };
};

CubicPathMeasure.prototype.getSegment = function (startDist, stopDist) {
    if (this.cubics.length === 0 || this.totalLength <= 1e-6) return [];
    const s0 = Math.max(0, Math.min(this.totalLength, startDist));
    const s1 = Math.max(0, Math.min(this.totalLength, stopDist));
    if (s1 - s0 <= 1e-4) return [];

    const a = this._locate(s0);
    const b = this._locate(s1);
    if (a.idx === b.idx) {
        if (b.t - a.t <= 1e-6) return [];
        const left = G.split(this.cubics[a.idx], b.t)[0];
        if (a.t <= 1e-6) return [left];
        return [G.split(left, a.t / b.t)[1]];
    }

    const out = [];
    if (a.t < 1 - 1e-6) {
        out.push(a.t <= 1e-6 ? this.cubics[a.idx] : G.split(this.cubics[a.idx], a.t)[1]);
    }
    for (let i = a.idx + 1; i < b.idx; i++) {
        out.push(this.cubics[i]);
    }
    if (b.t > 1e-6) {
        out.push(b.t >= 1 - 1e-6 ? this.cubics[b.idx] : G.split(this.cubics[b.idx], b.t)[0]);
    }
    return out;
};

// --- SVG serialization helpers ---

function _f(v) { return Math.round(v * 100) / 100; }

function cubicsToSvg(cubics) {
    if (!cubics || cubics.length === 0) return "";
    let d = "M " + _f(cubics[0][0]) + " " + _f(cubics[0][1]);
    for (let i = 0; i < cubics.length; i++) {
        const c = cubics[i];
        d += " C " + _f(c[2]) + " " + _f(c[3]) + " " + _f(c[4]) + " " + _f(c[5]) + " " + _f(c[6]) + " " + _f(c[7]);
    }
    return d;
}

function transformCubics(cubics, fn) {
    const out = new Array(cubics.length);
    for (let i = 0; i < cubics.length; i++) {
        const c = cubics[i];
        const p0 = fn(c[0], c[1]);
        const p1 = fn(c[2], c[3]);
        const p2 = fn(c[4], c[5]);
        const p3 = fn(c[6], c[7]);
        out[i] = [p0.x, p0.y, p1.x, p1.y, p2.x, p2.y, p3.x, p3.y];
    }
    return out;
}

function _quadToCubic(x0, y0, qx, qy, x1, y1) {
    return [
        x0, y0,
        x0 + (2 / 3) * (qx - x0), y0 + (2 / 3) * (qy - y0),
        x1 + (2 / 3) * (qx - x1), y1 + (2 / 3) * (qy - y1),
        x1, y1
    ];
}

// --- Linear Wavy Engine (LinearWavyProgressModifiers.kt) ---

function createLinearCache() {
    return {
        width: -1,
        height: -1,
        wavelength: -1,
        maxAmpPx: -1,
        strokeWidth: -1,
        trackStrokeWidth: -1,
        gapSize: -1,
        capWidth: 0,
        pathScale: 1,
        measure: null,
        flat: true
    };
}

function linearUpdateFull(cache, width, height, wavelength, maxAmpPx, strokeWidth, trackStrokeWidth, gapSize) {
    const isFlat = maxAmpPx <= 0.01 || wavelength <= 0.01;
    if (
        cache.width === width &&
        cache.height === height &&
        cache.wavelength === wavelength &&
        cache.maxAmpPx === maxAmpPx &&
        cache.strokeWidth === strokeWidth &&
        cache.trackStrokeWidth === trackStrokeWidth &&
        cache.gapSize === gapSize &&
        cache.flat === isFlat
    ) {
        return false;
    }

    cache.width = width;
    cache.height = height;
    cache.wavelength = wavelength;
    cache.maxAmpPx = maxAmpPx;
    cache.strokeWidth = strokeWidth;
    cache.trackStrokeWidth = trackStrokeWidth;
    cache.gapSize = gapSize;
    cache.flat = isFlat;
    cache.capWidth = height > width ? 0 : Math.max(strokeWidth * 0.5, trackStrokeWidth * 0.5);

    if (width <= 0 || height <= 0) {
        cache.measure = new CubicPathMeasure([]);
        cache.pathScale = 1;
        return true;
    }

    const halfH = height * 0.5;
    const cubics = [];

    if (isFlat) {
        cubics.push(_quadToCubic(0, halfH, width * 0.5, halfH, width, halfH));
        cache.measure = new CubicPathMeasure(cubics);
        cache.pathScale = 1;
    } else {
        // Exact upstream quadratic wave: peaks at controlY / 2.
        // Control point height is min(height - strokeWidth, maxAmpPx * 2) so the curve never clips.
        const halfWave = wavelength * 0.5;
        let prevX = 0;
        let anchorX = halfWave;
        let controlX = halfWave * 0.5;
        let controlY = Math.min(Math.max(0, height - strokeWidth), maxAmpPx * 2);
        const widthWithExtra = width + wavelength * 2;
        while (anchorX <= widthWithExtra) {
            cubics.push(_quadToCubic(prevX, halfH, controlX, halfH + controlY, anchorX, halfH));
            prevX = anchorX;
            anchorX += halfWave;
            controlX += halfWave;
            controlY = -controlY;
        }
        cache.measure = new CubicPathMeasure(cubics);
        cache.pathScale = cache.measure.totalLength / (prevX + 1e-8);
    }
    return true;
}

// Returns { activePaths: [svg, ...], trackPath: svg, capWidth: number }
function linearBuildDraw(cache, progressFractions, ampFrac, waveOffset, handleGap) {
    const width = cache.width;
    const height = cache.height;
    if (width <= 0 || height <= 0 || !cache.measure) {
        return { activePaths: [], trackPath: "", capWidth: 0 };
    }

    const halfH = height * 0.5;
    const capW = cache.capWidth;
    const gap = cache.gapSize;
    const hGap = handleGap > 0 ? handleGap : 0;
    const pairCount = Math.floor(progressFractions.length / 2);
    const activePaths = [];

    let adjustedTrackGapSize = gap;
    let activeIndicatorVisible = false;
    let nextEndTrackOffset = width - capW;
    const trackSegs = [];

    for (let i = 0; i < pairCount; i++) {
        const startFrac = progressFractions[i * 2];
        const endFrac = progressFractions[i * 2 + 1];
        const barTail = startFrac * width;
        const barHead = endFrac * width;

        if (i === 0) {
            if (barHead < capW) {
                adjustedTrackGapSize = 0;
            } else {
                adjustedTrackGapSize = Math.min(barHead - capW, gap);
            }
            activeIndicatorVisible = barHead >= capW;
        }

        const rawHead = hGap > 0 ? barHead - hGap - capW : barHead;
        const adjustedBarHead = Math.max(capW, Math.min(width - capW, rawHead));
        const adjustedBarTail = Math.max(capW, Math.min(width - capW, barTail));

        if (Math.abs(endFrac - startFrac) > 0 && adjustedBarHead > adjustedBarTail + 0.25) {
            const waveShift = (!cache.flat && ampFrac > 0.001) ? waveOffset * cache.wavelength : 0;
            const seg = cache.measure.getSegment(
                (adjustedBarTail + waveShift) * cache.pathScale,
                (adjustedBarHead + waveShift) * cache.pathScale
            );
            if (seg.length > 0) {
                const needTransform = waveShift > 0 || ampFrac !== 1;
                const drawSeg = needTransform
                    ? transformCubics(seg, function (x, y) {
                        return { x: x - waveShift, y: halfH + (y - halfH) * ampFrac };
                    })
                    : seg;
                activePaths.push(cubicsToSvg(drawSeg));
            }
        }

        // Track segments (right-to-left, matching upstream LinearWavyProgressModifiers.kt lines 1021-1046)
        if (hGap > 0) {
            // Media seek handle: track starts to the right of the handle + gap
            const trackRightStart = Math.max(capW, barHead + hGap + capW);
            if (nextEndTrackOffset > trackRightStart) {
                trackSegs.push([nextEndTrackOffset, trackRightStart]);
            }
            nextEndTrackOffset = capW; // determinate single bar with handle has no left track
        } else {
            const adaptiveTrackSpacing = activeIndicatorVisible
                ? adjustedTrackGapSize + capW * 2
                : adjustedTrackGapSize;
            const rightStart = Math.max(capW, adjustedBarHead + adaptiveTrackSpacing);
            if (nextEndTrackOffset > rightStart) {
                trackSegs.push([nextEndTrackOffset, rightStart]);
            }
            if (barHead > barTail) {
                nextEndTrackOffset = Math.max(capW, adjustedBarTail - adaptiveTrackSpacing);
            }
        }
    }

    if (nextEndTrackOffset > capW) {
        trackSegs.push([nextEndTrackOffset, capW]);
    }

    let trackPath = "";
    for (let i = 0; i < trackSegs.length; i++) {
        const s = trackSegs[i];
        trackPath += (i > 0 ? " " : "") + "M " + _f(s[0]) + " " + _f(halfH) + " L " + _f(s[1]) + " " + _f(halfH);
    }

    return { activePaths: activePaths, trackPath: trackPath, capWidth: capW };
}

// LinearWavyProgressModifiers.kt drawStopIndicator
function linearStopIndicator(progressEnd, width, height, maxStopSize, capW, trackStrokeWidth) {
    if (width <= 0 || height <= 0 || maxStopSize <= 0) {
        return { visible: false, x: 0, y: 0, size: 0 };
    }
    let stopSize = Math.min(trackStrokeWidth, maxStopSize);
    const indicatorXOffset = stopSize === trackStrokeWidth ? 0 : trackStrokeWidth * 0.25;
    let indicatorX = width - stopSize - indicatorXOffset;
    const progressX = width * progressEnd + capW;
    if (indicatorX <= progressX) {
        stopSize = Math.max(0, stopSize - (progressX - indicatorX));
        indicatorX = progressX;
    }
    if (stopSize <= 0.2) {
        return { visible: false, x: 0, y: 0, size: 0 };
    }
    return {
        visible: true,
        x: indicatorX,
        y: (height - stopSize) * 0.5,
        size: stopSize
    };
}

// --- Circular Wavy Engine (CircularWavyProgressModifiers.kt) ---

var _circularShapeCache = {};

function _rotateCubicsAround(cubics, cx, cy, rad) {
    const cos = Math.cos(rad), sin = Math.sin(rad);
    return transformCubics(cubics, function (x, y) {
        const dx = x - cx, dy = y - cy;
        return { x: cx + dx * cos - dy * sin, y: cy + dx * sin + dy * cos };
    });
}

function circularShapeFor(numVertices) {
    const n = Math.max(Tokens.MinCircularVertexCount, Math.round(numVertices));
    if (_circularShapeCache[n]) return _circularShapeCache[n];

    // Exact upstream CircularShapes.update():
    //   trackPolygon = RoundedPolygon.circle(numVertices).normalized()
    //   activeIndicatorPolygon = RoundedPolygon.star(
    //       numVerticesPerRadius = numVertices,
    //       innerRadius = 0.75f,
    //       rounding = CornerRounding(0.35f, 0.4f),
    //       innerRounding = CornerRounding(0.5f)
    //   ).normalized()
    //   activeIndicatorMorph = Morph(trackPolygon, activeIndicatorPolygon)
    const trackPoly = G.circle(n).normalized();
    const starPoly = G.star(n, 1, 0.75, G.CornerRounding(0.35, 0.4), G.CornerRounding(0.5)).normalized();
    const morph = new G.Morph(trackPoly, starPoly);

    // Measure radial amplitude fraction at morph = 1 and starting angle so 0 progress sits at 12 o'clock
    const starCubics = morph.asCubics(1);
    const trackCubics = morph.asCubics(0);
    let minR = 99, maxR = 0;
    for (let i = 0; i < starCubics.length; i++) {
        const c = starCubics[i];
        for (let k = 0; k <= 4; k++) {
            const p = G.pointOnCurve(c, k * 0.25);
            const r = Math.hypot(p.x - 0.5, p.y - 0.5);
            if (r < minR) minR = r;
            if (r > maxR) maxR = r;
        }
    }
    const p0 = trackCubics[0];
    const startAngle = Math.atan2(p0[1] - 0.5, p0[0] - 0.5);
    const alignRad = -Math.PI * 0.5 - startAngle;

    const entry = {
        numVertices: n,
        morph: morph,
        alignRad: alignRad,
        maxAmpFrac: Math.max(1e-4, (maxR - minR) * 0.5)
    };
    _circularShapeCache[n] = entry;
    return entry;
}

function createCircularCache() {
    return {
        width: -1,
        height: -1,
        numVertices: -1,
        morphAmp: -1,
        strokeWidth: -1,
        trackStrokeWidth: -1,
        motionEnabled: false,
        capWidth: 0,
        centerX: 0,
        centerY: 0,
        progressMeasure: null,
        progressLength: 0,
        trackMeasure: null,
        trackLength: 0,
        maxAmpFrac: 0.03
    };
}

function circularVertexCount(width, height, strokeWidth, wavelength, wavesOverride) {
    if (wavesOverride > 0) return Math.max(Tokens.MinCircularVertexCount, Math.round(wavesOverride));
    const r = Math.max(1, Math.min(width, height) * 0.5 - strokeWidth * 0.5);
    const wl = Math.max(1, wavelength);
    return Math.max(Tokens.MinCircularVertexCount, Math.round(2 * Math.PI * r / wl));
}

function _processCircularCubics(cubics, width, height, strokeWidth, alignRad) {
    const sx = Math.max(1, width - strokeWidth);
    const sy = Math.max(1, height - strokeWidth);
    const aligned = _rotateCubicsAround(cubics, 0.5, 0.5, alignRad);

    // Scale to (width - strokeWidth, height - strokeWidth) and center in (width, height)
    let minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9;
    const scaled = transformCubics(aligned, function (x, y) {
        const px = x * sx, py = y * sy;
        if (px < minX) minX = px;
        if (py < minY) minY = py;
        if (px > maxX) maxX = px;
        if (py > maxY) maxY = py;
        return { x: px, y: py };
    });
    const dx = width * 0.5 - (minX + maxX) * 0.5;
    const dy = height * 0.5 - (minY + maxY) * 0.5;
    return transformCubics(scaled, function (x, y) {
        return { x: x + dx, y: y + dy };
    });
}

function circularUpdateFull(cache, width, height, numVertices, morphAmp, strokeWidth, trackStrokeWidth, motionEnabled) {
    const qAmp = Math.round(morphAmp * 500) / 500;
    if (
        cache.width === width &&
        cache.height === height &&
        cache.numVertices === numVertices &&
        cache.morphAmp === qAmp &&
        cache.strokeWidth === strokeWidth &&
        cache.trackStrokeWidth === trackStrokeWidth &&
        cache.motionEnabled === motionEnabled
    ) {
        return false;
    }

    cache.width = width;
    cache.height = height;
    cache.numVertices = numVertices;
    cache.morphAmp = qAmp;
    cache.strokeWidth = strokeWidth;
    cache.trackStrokeWidth = trackStrokeWidth;
    cache.motionEnabled = motionEnabled;
    cache.centerX = width * 0.5;
    cache.centerY = height * 0.5;
    cache.capWidth = height > width ? 0 : Math.max(strokeWidth * 0.5, trackStrokeWidth * 0.5);

    if (width <= 0 || height <= 0) {
        cache.progressMeasure = new CubicPathMeasure([]);
        cache.progressLength = 0;
        cache.trackMeasure = new CubicPathMeasure([]);
        cache.trackLength = 0;
        return true;
    }

    const shape = circularShapeFor(numVertices);
    cache.maxAmpFrac = shape.maxAmpFrac;

    const rawProg = shape.morph.asCubics(qAmp);
    const progOneLap = _processCircularCubics(rawProg, width, height, strokeWidth, shape.alignRad);
    const progCubics = motionEnabled ? progOneLap.concat(progOneLap) : progOneLap;
    cache.progressMeasure = new CubicPathMeasure(progCubics);
    cache.progressLength = motionEnabled ? cache.progressMeasure.totalLength * 0.5 : cache.progressMeasure.totalLength;

    const rawTrack = shape.morph.asCubics(0);
    const trackCubics = _processCircularCubics(rawTrack, width, height, trackStrokeWidth, shape.alignRad);
    cache.trackMeasure = new CubicPathMeasure(trackCubics);
    cache.trackLength = cache.trackMeasure.totalLength;

    return true;
}

// Slices a circular wavy arc [startFrac, endFrac] with wave drift `waveOffset` (0..1)
function circularProgressSvg(cache, startFrac, endFrac, waveOffset) {
    if (!cache.progressMeasure || cache.progressLength <= 1e-4) return "";
    const s = Math.max(0, Math.min(1, startFrac));
    const e = Math.max(0, Math.min(1, endFrac));
    if (e - s <= 1e-4) return "";

    const pStart = s * cache.progressLength;
    const pStop = e * cache.progressLength;

    if (cache.motionEnabled) {
        const w = ((waveOffset % 1) + 1) % 1;
        const shift = w * cache.progressLength;
        const seg = cache.progressMeasure.getSegment(pStart + shift, pStop + shift);
        if (seg.length === 0) return "";
        const offsetRad = -w * Math.PI * 2;
        const drawSeg = Math.abs(offsetRad) > 1e-5
            ? _rotateCubicsAround(seg, cache.centerX, cache.centerY, offsetRad)
            : seg;
        return cubicsToSvg(drawSeg);
    }
    return cubicsToSvg(cache.progressMeasure.getSegment(pStart, pStop));
}

// Slices the smooth circular track arc, respecting upstream gap spacing:
//   trackSpacing = min(pStop, capWidth) * 2 + min(pStop, gapPx)
function circularTrackSvg(cache, occupiedStartFrac, occupiedEndFrac, gapPx) {
    if (!cache.trackMeasure || cache.trackLength <= 1e-4) return "";
    const pStop = Math.max(0, Math.min(1, occupiedEndFrac)) * cache.trackLength;
    if (pStop <= 1e-4) {
        // Full circle track when progress is 0
        return cubicsToSvg(cache.trackMeasure.cubics);
    }
    const trackGapSize = Math.min(pStop, Math.max(0, gapPx));
    const horizontalInsets = Math.min(pStop, cache.capWidth);
    const trackSpacing = horizontalInsets * 2 + trackGapSize;
    const tStart = pStop + trackSpacing;
    const tStop = cache.trackLength - trackSpacing + Math.max(0, occupiedStartFrac) * cache.trackLength;
    if (tStop <= tStart + 0.5) return "";
    return cubicsToSvg(cache.trackMeasure.getSegment(tStart, Math.min(cache.trackLength, tStop)));
}

// Inner overdrive breathing wave: same Morph(circle, star) shrunk to innerDiameter
function circularInnerWaveSvg(width, height, innerDiameter, numVertices, morphAmp, phaseRad) {
    if (innerDiameter <= 4) return "";
    const shape = circularShapeFor(numVertices);
    const raw = shape.morph.asCubics(morphAmp);
    const rotated = _rotateCubicsAround(raw, 0.5, 0.5, shape.alignRad + phaseRad);
    const ox = (width - innerDiameter) * 0.5;
    const oy = (height - innerDiameter) * 0.5;
    const placed = transformCubics(rotated, function (x, y) {
        return { x: ox + x * innerDiameter, y: oy + y * innerDiameter };
    });
    return cubicsToSvg(placed);
}

if (typeof module !== "undefined") {
    module.exports = {
        Tokens,
        cubicBezier,
        easeStandard,
        easeEmphasizedAccelerate,
        easeEmphasizedDecelerate,
        defaultIndicatorAmplitude,
        linearIndeterminateFractions,
        linearHandoffDurationMs,
        linearHandoffDistanceMs,
        circularIndeterminateSweep,
        circularIndeterminateRotation,
        circularHandoffDurationMs,
        CubicPathMeasure,
        cubicsToSvg,
        transformCubics,
        createLinearCache,
        linearUpdateFull,
        linearBuildDraw,
        linearStopIndicator,
        circularShapeFor,
        createCircularCache,
        circularVertexCount,
        circularUpdateFull,
        circularProgressSvg,
        circularTrackSvg,
        circularInnerWaveSvg
    };
}
