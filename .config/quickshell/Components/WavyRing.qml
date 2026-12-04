import QtQuick
import QtQuick.Shapes
import qs
import "WavyProgressMath.js" as WavyMath

// Material 3 Expressive circular wavy progress indicator, ported from androidx.compose.material3
// (WavyProgressIndicator.kt, internal/CircularWavyProgressModifiers.kt, ProgressIndicator.kt,
// tokens/CircularProgressIndicatorTokens.kt).
//
// Draws a smooth circular track (`RoundedPolygon.circle`) and a wavy active arc morphed from
// `circle` to `star(innerRadius=0.75, rounding=0.35/0.4, innerRounding=0.5)` via `GraphicsShapes.js`,
// sliced along arc-length by `CubicPathMeasure` with counter-rotated wave drift, full 6000 ms
// indeterminate rotation/sweep + emphasized-decelerate handoff, plus shell extensions (`overdrive`
// second lap + inner breathing wave, `secondValue` 3-way split, `quicken`/`pace` drift).
Item {
    id: ring

    property real value: 1                                              // 0..1
    property real thickness: 8                                          // stroke width (M3E token default: 4, thick: 8)
    property real trackThickness: thickness
    property real amplitude: 3                                          // wave peak amplitude in px (M3E token: 1.6 on 48 px)
    property int waves: 16                                              // explicit wave count; <= 0 auto-computes from `wavelength`
    property real wavelength: WavyMath.Tokens.CircularWavelength        // 15 px (CircularProgressIndicatorTokens)
    property real gapSize: WavyMath.Tokens.CircularTrackActiveSpace     // 4 px (CircularProgressIndicatorTokens)
    property real gap: -1                                               // legacy degrees override; < 0 uses upstream `gapSize` px
    property bool waving: false
    property bool indeterminate: false
    property bool flattenEnds: false                                    // true: flatten wave to circle at <=10% / >=95% (upstream)
    property real idleDrift: 0                                          // rad/s drift when not `waving`; 0 keeps it still
    property bool quicken: false                                        // drift speeds up linearly with `pace`
    property real pace: 0                                               // logged time in goals (only read with `quicken`)
    property bool overdrive: false
    property real overValue: 0                                          // 0..1, second lap when overdrive
    property color overColor: Colors.primary
    property color activeColor: Colors.primary
    property color trackColor: Colors.secondary_container
    property real secondValue: 0                                        // 0..1, second arc after the first
    property color secondColor: Colors.secondary

    readonly property bool _onScreen: visible && !!Window.window && Window.window.visible

    // Smooth value glides (gated on `_onScreen` so closed popups don't rebuild paths)
    property real _visual: value
    Behavior on _visual { enabled: ring._onScreen; NumberAnimation { duration: 280; easing.type: Easing.Linear } }
    property real _secondVisual: secondValue
    Behavior on _secondVisual { enabled: ring._onScreen; NumberAnimation { duration: 280; easing.type: Easing.Linear } }
    property real _overVisual: overValue
    Behavior on _overVisual { enabled: ring._onScreen; NumberAnimation { duration: 280; easing.type: Easing.Linear } }

    // Overdrive swells the wave and speeds its drift up on 100 Hz springs
    SpringValue {
        id: ampSpring
        target: ring.overdrive ? ring.amplitude * 1.5 : ring.amplitude
        instant: !ring._onScreen
        stiffness: 200
        ratio: 0.8
        epsilon: 0.005
    }
    readonly property real _ampPx: Math.max(0, ampSpring.value)

    readonly property real _near: quicken ? Math.max(0, pace) : 0
    SpringValue {
        id: driftSpring
        target: ring.overdrive && !ring.quicken
            ? 4.5
            : (ring.waving || ring._indActive ? (ring.quicken ? 1.8 : 0.9) : ring.idleDrift) * (1 + 1.4 * ring._near)
        instant: !ring._onScreen
        stiffness: 200
        ratio: 0.8
        epsilon: 0.005
    }
    readonly property real _drift: Math.max(0, driftSpring.value)

    // Indeterminate + emphasized-decelerate handoff (CircularWavyProgressModifiers.kt lines 448-488)
    property bool _indActive: indeterminate
    property bool _handoffRunning: false
    property real _cycleMs: 0
    property real _handoffStartSweep: 0.1
    property real _handoffStartRot: 0
    property real _handoffElapsedMs: 0
    property real _handoffDurationMs: WavyMath.Tokens.DurationMedium2
    property real _handoffFrac: 1

    onIndeterminateChanged: {
        if (indeterminate) {
            _indActive = true;
            _handoffRunning = false;
            _handoffFrac = 1;
            _cycleMs = 0;
        } else if (_indActive && _onScreen) {
            _handoffStartSweep = WavyMath.circularIndeterminateSweep(_cycleMs);
            const curRot = ((WavyMath.circularIndeterminateRotation(_cycleMs) % 360) + 360) % 360;
            _handoffStartRot = curRot === 0 ? 360 : curRot;
            const remFrac = (360 - _handoffStartRot) / 360;
            _handoffDurationMs = WavyMath.circularHandoffDurationMs(remFrac);
            _handoffElapsedMs = 0;
            _handoffFrac = 0;
            _indActive = false;
            _handoffRunning = true;
        } else {
            _indActive = false;
            _handoffRunning = false;
            _handoffFrac = 1;
        }
    }

    // Optional upstream end-flattening (500 ms Standard up / EmphasizedAccelerate down)
    readonly property real _targetAmpFrac: {
        if (ring._ampPx <= 0.01) return 0;
        if (ring._indActive || !ring.flattenEnds) return 1;
        return WavyMath.defaultIndicatorAmplitude(ring._visual);
    }
    property real _ampFrac: _targetAmpFrac
    property real _ampAnimStart: _targetAmpFrac
    property real _ampAnimTarget: _targetAmpFrac
    property real _ampAnimElapsedMs: 0
    property bool _ampAnimating: false

    on_TargetAmpFracChanged: {
        if (!_onScreen) {
            _ampFrac = _targetAmpFrac;
            _ampAnimTarget = _targetAmpFrac;
            _ampAnimating = false;
            return;
        }
        if (Math.abs(_targetAmpFrac - _ampAnimTarget) > 1e-4) {
            _ampAnimStart = _ampFrac;
            _ampAnimTarget = _targetAmpFrac;
            _ampAnimElapsedMs = 0;
            _ampAnimating = true;
        }
    }

    // Wave drift offset (0..1 around the full ring)
    property real _waveOffset: 0
    readonly property bool _motionEnabled: waving || overdrive || idleDrift > 0 || _indActive || _handoffRunning

    readonly property bool _needsTick: _onScreen && (
        _indActive ||
        _handoffRunning ||
        _ampAnimating ||
        (_motionEnabled && _drift > 0.001 && _ampPx > 0.01 && _ampFrac > 0.001)
    )

    FrameAnimation {
        running: ring._needsTick
        onTriggered: {
            const dtSec = Math.min(0.05, frameTime);
            const dtMs = dtSec * 1000;

            if (ring._ampAnimating) {
                ring._ampAnimElapsedMs += dtMs;
                const p = Math.min(1, ring._ampAnimElapsedMs / WavyMath.Tokens.DurationLong2);
                const eased = ring._ampAnimTarget > ring._ampAnimStart
                    ? WavyMath.easeStandard(p)
                    : WavyMath.easeEmphasizedAccelerate(p);
                ring._ampFrac = ring._ampAnimStart + (ring._ampAnimTarget - ring._ampAnimStart) * eased;
                if (p >= 1) {
                    ring._ampFrac = ring._ampAnimTarget;
                    ring._ampAnimating = false;
                }
            }

            if (ring._indActive) {
                ring._cycleMs = (ring._cycleMs + dtMs) % WavyMath.Tokens.CircularAnimationProgressDuration;
            } else if (ring._handoffRunning) {
                ring._handoffElapsedMs += dtMs;
                const p = Math.min(1, ring._handoffElapsedMs / Math.max(1, ring._handoffDurationMs));
                ring._handoffFrac = WavyMath.easeEmphasizedDecelerate(p);
                if (p >= 1) {
                    ring._handoffFrac = 1;
                    ring._handoffRunning = false;
                }
            }

            // Convert angular drift speed (rad/s per wave) into full-ring fraction (0..1)
            const nv = Math.max(WavyMath.Tokens.MinCircularVertexCount, ring._numVertices);
            if (ring._motionEnabled && ring._drift > 0.001 && ring._ampPx > 0.01 && ring._ampFrac > 0.001) {
                ring._waveOffset = (ring._waveOffset + dtSec * ring._drift / (Math.PI * 2 * nv)) % 1;
            }
        }
    }

    // Inner overdrive wave breathing (gated on overdrive && _onScreen)
    property real _breath: 0
    SequentialAnimation on _breath {
        running: ring.overdrive && ring._onScreen
        loops: Animation.Infinite
        NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
        NumberAnimation { to: 0; duration: 900; easing.type: Easing.InOutSine }
    }

    implicitWidth: 232
    implicitHeight: 232

    readonly property int _numVertices: WavyMath.circularVertexCount(width, height, thickness, wavelength, waves)
    property var _cache: WavyMath.createCircularCache()

    readonly property var _frame: {
        if (!_onScreen || width <= 0 || height <= 0) {
            return { track: "", second: "", active: "", over: "", inner: "", rot: 0 };
        }
        const nv = _numVertices;
        const shape = WavyMath.circularShapeFor(nv);
        const drawDia = Math.max(1, Math.min(width, height) - thickness);
        const morphAmp = Math.max(0, Math.min(1.4, (_ampPx * _ampFrac) / (shape.maxAmpFrac * drawDia)));

        WavyMath.circularUpdateFull(
            _cache,
            width,
            height,
            nv,
            morphAmp,
            thickness,
            trackThickness,
            _motionEnabled
        );

        // Compute effective progress sweep & rotation
        const detProg = Math.max(0, Math.min(1, _visual));
        let endProg = detProg;
        let rot = 0;
        if (_indActive) {
            endProg = WavyMath.circularIndeterminateSweep(_cycleMs);
            rot = WavyMath.circularIndeterminateRotation(_cycleMs);
        } else if (_handoffRunning) {
            endProg = _handoffStartSweep + (detProg - _handoffStartSweep) * _handoffFrac;
            rot = (_handoffStartRot + (360 - _handoffStartRot) * _handoffFrac) % 360;
        }

        // Resolve gap in pixels (upstream `gapSize` px, or legacy `gap` degrees converted cleanly)
        const effGapPx = gap >= 0
            ? Math.max(0, (gap / 360) * _cache.trackLength - _cache.capWidth * 2)
            : gapSize;

        const hasActive = endProg > 0.0014;
        const activeSvg = hasActive ? WavyMath.circularProgressSvg(_cache, 0, endProg, _waveOffset) : "";

        // Optional second arc (3-way split, e.g. ImmersionChip)
        let secondSvg = "";
        let occupiedEnd = hasActive ? endProg : 0;
        if (!_indActive && !_handoffRunning && _secondVisual > 0.0014) {
            const gapFrac = _cache.trackLength > 1
                ? Math.min(endProg, (effGapPx + _cache.capWidth * 2) / _cache.trackLength)
                : 0;
            const s2Start = hasActive ? endProg + gapFrac : 0;
            const s2End = Math.min(1, s2Start + Math.max(0, Math.min(1, _secondVisual)));
            if (s2End - s2Start > 0.0014) {
                secondSvg = WavyMath.circularProgressSvg(_cache, s2Start, s2End, _waveOffset);
                occupiedEnd = s2End;
            }
        }

        // Smooth circular track (exact upstream CircularProgressDrawingCache)
        const trackSvg = WavyMath.circularTrackSvg(_cache, 0, occupiedEnd, effGapPx);

        // Overdrive second lap + inner counter-drifting wave
        const overProg = overdrive && !_indActive ? Math.max(0, Math.min(1, _overVisual)) : 0;
        const overSvg = overProg > 0.0014 ? WavyMath.circularProgressSvg(_cache, 0, overProg, _waveOffset) : "";
        const innerDia = drawDia - thickness * 2 - 14;
        const innerSvg = overdrive && innerDia > 8
            ? WavyMath.circularInnerWaveSvg(width, height, innerDia, nv, Math.min(1, morphAmp * 0.75), -_waveOffset * Math.PI * 2 * 2)
            : "";

        return {
            track: trackSvg,
            second: secondSvg,
            active: activeSvg,
            over: overSvg,
            inner: innerSvg,
            rot: rot
        };
    }

    Shape {
        anchors.fill: parent
        rotation: ring._frame.rot
        preferredRendererType: Shape.CurveRenderer

        // Smooth circular track
        ShapePath {
            strokeColor: ring._frame.track.length > 0 ? ring.trackColor : "transparent"
            strokeWidth: ring.trackThickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathSvg { path: ring._frame.track }
        }
        // Optional second arc (3-way split)
        ShapePath {
            strokeColor: ring._frame.second.length > 0 ? ring.secondColor : "transparent"
            strokeWidth: ring.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: ring._frame.second }
        }
        // Wavy active arc (Morph circle -> star)
        ShapePath {
            strokeColor: ring._frame.active.length > 0 ? ring.activeColor : "transparent"
            strokeWidth: ring.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: ring._frame.active }
        }
        // Overdrive second lap
        ShapePath {
            strokeColor: ring._frame.over.length > 0 ? ring.overColor : "transparent"
            strokeWidth: ring.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: ring._frame.over }
        }
        // Overdrive inner breathing wave
        ShapePath {
            strokeColor: ring._frame.inner.length > 0 ? Qt.alpha(ring.overColor, 0.18 + 0.22 * ring._breath) : "transparent"
            strokeWidth: 2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: ring._frame.inner }
        }
    }
}
