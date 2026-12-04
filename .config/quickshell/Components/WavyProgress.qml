import QtQuick
import QtQuick.Shapes
import qs
import "WavyProgressMath.js" as WavyMath

// Material 3 Expressive linear wavy progress indicator, ported from androidx.compose.material3
// (WavyProgressIndicator.kt, internal/LinearWavyProgressModifiers.kt, ProgressIndicator.kt,
// tokens/LinearProgressIndicatorTokens.kt).
//
// Features true quadratic-to-cubic Bézier waves sliced by arc-length PathMeasure, 500 ms
// standard/emphasized-accelerate amplitude easing, optional end-flattening (<=10% / >=95% on
// progress bars, off on media scrubbers with `handle: true`), authentic 2-line 1750 ms
// indeterminate cycle with 2.5x accelerated handoff to determinate, shrinking stop dot, and the
// M3E media-player seek `handle`.
Item {
    id: bar

    property real value: 0                                                  // 0..1
    property real thickness: 6                                              // stroke width (M3E token default: 4, thick: 8)
    property real trackThickness: thickness
    property real amplitude: 2.5                                            // wave peak amplitude in px (M3E token: 3)
    property real wavelength: WavyMath.Tokens.LinearDeterminateWavelength   // 40 px (LinearProgressIndicatorTokens)
    property real indeterminateWavelength: WavyMath.Tokens.LinearIndeterminateWavelength // 20 px
    property real waveSpeed: -1                                             // px/s; <= 0 matches 1 wavelength/sec (upstream default)
    property real gapSize: WavyMath.Tokens.LinearTrackActiveSpace           // 4 px
    property real stopSize: WavyMath.Tokens.LinearStopSize                  // 4 px
    property bool waving: false
    property bool indeterminate: false
    property bool flattenEnds: !handle                                      // flatten wave at <=10% / >=95% (upstream indicatorAmplitude)
    property color activeColor: Colors.primary
    property color trackColor: Colors.secondary_container
    property bool showStop: true
    property bool handle: false
    property bool handlePressed: false
    property real handleHeight: thickness + Math.max(0, amplitude) * 2 + 10

    readonly property bool _onScreen: visible && !!Window.window && Window.window.visible

    // Smooth determinate progress spring (100 Hz)
    readonly property real _visual: Math.max(0, Math.min(1, visualSpring.value))
    SpringValue {
        id: visualSpring
        target: Math.max(0, Math.min(1, bar.value))
        instant: !bar._onScreen
        stiffness: 380
        ratio: 1.0
        epsilon: 0.0005
    }

    // Handle width spring (narrows while pressed/dragging)
    readonly property real _hw: Math.max(1, hwSpring.value)
    SpringValue {
        id: hwSpring
        target: bar.handlePressed ? 2 : 4
        instant: !bar._onScreen
        stiffness: 800
        ratio: 0.65
        epsilon: 0.02
    }
    readonly property real _handleGap: handle && !_indActive ? _hw * 0.5 + gapSize : 0

    // Indeterminate + handoff state machine (LinearWavyProgressModifiers.kt lines 452-506)
    property bool _indActive: indeterminate
    property bool _handoffExiting: false
    property real _cycleMs: 0
    property bool _drawSecondLine: true
    property real _exitStartCycleMs: 0
    property real _exitTargetMs: 1750
    property real _exitElapsedMs: 0
    property real _handoffGrow: 1
    property bool _handoffGrowing: false
    property real _handoffGrowElapsedMs: 0

    onIndeterminateChanged: {
        if (indeterminate) {
            _indActive = true;
            _handoffExiting = false;
            _handoffGrowing = false;
            _handoffGrow = 1;
            _cycleMs = 0;
            _drawSecondLine = true;
        } else if (_indActive && _onScreen) {
            // Accelerate active indeterminate line(s) off the track, then grow determinate bar in
            _drawSecondLine = _drawSecondLine && _cycleMs > WavyMath.Tokens.SecondLineHeadDelay;
            _exitStartCycleMs = _cycleMs;
            _exitTargetMs = _drawSecondLine
                ? WavyMath.Tokens.LinearAnimationDuration
                : WavyMath.Tokens.FirstLineExitMillis;
            _exitElapsedMs = 0;
            _handoffExiting = true;
        } else {
            _indActive = false;
            _handoffExiting = false;
            _handoffGrowing = false;
            _handoffGrow = 1;
        }
    }

    // Upstream amplitude target (0..1 fraction): 0 at <=0.1 / >=0.95 when flattenEnds, else 1 when amplitude > 0
    readonly property real _targetAmpFrac: {
        if (bar.amplitude <= 0.01) return 0;
        if (bar._indActive) return 1;
        if (bar.flattenEnds) return WavyMath.defaultIndicatorAmplitude(bar._visual);
        return bar._visual > 0.02 ? 1 : 0;
    }

    // Track last positive amplitude so flattening to 0 scales smoothly rather than snapping the cached wave
    property real _maxAmpPx: Math.max(0, amplitude)
    onAmplitudeChanged: {
        if (amplitude > 0.01) _maxAmpPx = amplitude;
    }

    // Upstream amplitude easing: 500 ms Standard (increasing) / EmphasizedAccelerate (decreasing)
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

    // Wave drift offset (0..1 per wavelength)
    property real _waveOffset: 0
    readonly property real _activeWavelength: _indActive ? indeterminateWavelength : wavelength
    readonly property real _activeWaveSpeed: waveSpeed > 0 ? waveSpeed : _activeWavelength

    // Single 100 Hz FrameAnimation driving wave drift, indeterminate cycle, handoff, and amplitude ease
    readonly property bool _needsTick: _onScreen && (
        _indActive ||
        _handoffExiting ||
        _handoffGrowing ||
        _ampAnimating ||
        (waving && _ampFrac > 0.001 && _maxAmpPx > 0.01 && _activeWaveSpeed > 0 && _activeWavelength > 0)
    )

    FrameAnimation {
        running: bar._needsTick
        onTriggered: {
            const dtSec = Math.min(0.05, frameTime);
            const dtMs = dtSec * 1000;

            // 1. Amplitude easing (500 ms Standard up / EmphasizedAccelerate down)
            if (bar._ampAnimating) {
                bar._ampAnimElapsedMs += dtMs;
                const p = Math.min(1, bar._ampAnimElapsedMs / WavyMath.Tokens.DurationLong2);
                const eased = bar._ampAnimTarget > bar._ampAnimStart
                    ? WavyMath.easeStandard(p)
                    : WavyMath.easeEmphasizedAccelerate(p);
                bar._ampFrac = bar._ampAnimStart + (bar._ampAnimTarget - bar._ampAnimStart) * eased;
                if (p >= 1) {
                    bar._ampFrac = bar._ampAnimTarget;
                    bar._ampAnimating = false;
                }
            }

            // 2. Indeterminate cycle & 2.5x accelerated handoff exit
            if (bar._indActive) {
                if (bar._handoffExiting) {
                    bar._exitElapsedMs += dtMs;
                    const dist = WavyMath.linearHandoffDistanceMs(bar._exitElapsedMs);
                    const nextCycle = bar._exitStartCycleMs + dist;
                    if (nextCycle >= bar._exitTargetMs) {
                        bar._indActive = false;
                        bar._handoffExiting = false;
                        bar._cycleMs = 0;
                        bar._handoffGrow = 0;
                        bar._handoffGrowElapsedMs = 0;
                        bar._handoffGrowing = true;
                        bar._ampFrac = bar._targetAmpFrac;
                        bar._ampAnimTarget = bar._targetAmpFrac;
                        bar._ampAnimating = false;
                    } else {
                        bar._cycleMs = nextCycle;
                    }
                } else {
                    const prev = bar._cycleMs;
                    const next = (prev + dtMs) % WavyMath.Tokens.LinearAnimationDuration;
                    if (next < prev) bar._drawSecondLine = true;
                    bar._cycleMs = next;
                }
            } else if (bar._handoffGrowing) {
                bar._handoffGrowElapsedMs += dtMs;
                const p = Math.min(1, bar._handoffGrowElapsedMs / WavyMath.Tokens.DurationLong2);
                bar._handoffGrow = p;
                if (p >= 1) {
                    bar._handoffGrow = 1;
                    bar._handoffGrowing = false;
                }
            }

            // 3. Wave phase drift (1 wavelength/sec by default)
            if ((bar.waving || bar._indActive) && bar._ampFrac > 0.001 && bar._activeWavelength > 0 && bar._activeWaveSpeed > 0) {
                bar._waveOffset = (bar._waveOffset + dtSec * (bar._activeWaveSpeed / bar._activeWavelength)) % 1;
            }
        }
    }

    implicitWidth: WavyMath.Tokens.LinearContainerWidth
    implicitHeight: Math.max(thickness + Math.max(0, amplitude) * 2 + 2, handle ? handleHeight : 0)

    property var _cache: WavyMath.createLinearCache()

    readonly property var _frame: {
        if (!_onScreen || width <= 0 || height <= 0) {
            return { active0: "", active1: "", track: "", stop: { visible: false, x: 0, y: 0, size: 0 } };
        }
        WavyMath.linearUpdateFull(
            _cache,
            width,
            height,
            _activeWavelength,
            _maxAmpPx,
            thickness,
            trackThickness,
            gapSize
        );
        const fracs = _indActive
            ? WavyMath.linearIndeterminateFractions(_cycleMs, _drawSecondLine)
            : [0, _visual * _handoffGrow];
        const draw = WavyMath.linearBuildDraw(_cache, fracs, _ampFrac, _waveOffset, _handleGap);
        const stop = (showStop && !_indActive && !handle)
            ? WavyMath.linearStopIndicator(
                fracs[1],
                width,
                height,
                stopSize * _handoffGrow,
                draw.capWidth,
                trackThickness
            )
            : { visible: false, x: 0, y: 0, size: 0 };
        return {
            active0: draw.activePaths.length > 0 ? draw.activePaths[0] : "",
            active1: draw.activePaths.length > 1 ? draw.activePaths[1] : "",
            track: draw.trackPath,
            stop: stop
        };
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: bar._frame.track.length > 0 ? bar.trackColor : "transparent"
            strokeWidth: bar.trackThickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathSvg { path: bar._frame.track }
        }
        ShapePath {
            strokeColor: bar._frame.active0.length > 0 ? bar.activeColor : "transparent"
            strokeWidth: bar.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: bar._frame.active0 }
        }
        ShapePath {
            strokeColor: bar._frame.active1.length > 0 ? bar.activeColor : "transparent"
            strokeWidth: bar.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: bar._frame.active1 }
        }
    }

    // Shrinking stop indicator (LinearWavyProgressModifiers.kt drawStopIndicator)
    Rectangle {
        visible: bar._frame.stop.visible
        x: bar._frame.stop.x
        y: bar._frame.stop.y
        width: bar._frame.stop.size
        height: bar._frame.stop.size
        radius: Motion.shapeFull
        color: bar.activeColor
    }

    // M3E media player seek handle (with gap on both sides)
    Rectangle {
        id: knob
        visible: bar.handle && !bar._indActive
        x: bar && bar.handle ? Math.max(0, Math.min(bar.width - bar._hw, bar._visual * bar.width - bar._hw * 0.5)) : 0
        anchors.verticalCenter: parent.verticalCenter
        width: bar._hw
        height: bar.handleHeight
        radius: width * 0.5
        color: bar.activeColor
    }
}
