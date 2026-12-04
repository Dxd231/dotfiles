pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Services

// Ephemeral M3 Expressive milestone celebration burst: emits 5 small MaterialShape tokens
// (sunny, cookie9, clover4, star4, flower) along graceful arcs driven by a single 100 Hz SpringValue.
// Strictly CPU-gated (`visible: active`, auto-stops after `holdMs`): 0% CPU when idle.
// Visibility-gated via `seen`: if triggered while obscured (e.g. fullscreen/TV/lock), defers both
// the animation and the celebrate sound effect until `seen` becomes true again (within `deferMaxMs`).
Item {
    id: root

    property bool active: false
    property bool _fading: false
    property bool seen: true
    property bool playSound: true
    property int deferMaxMs: 600000
    property int deferDelayMs: 250
    property var _pending: null
    property real originX: width / 2
    property real originY: height / 2
    property real spreadX: 74
    property real spreadY: 28
    // 1 = burst downward (e.g. from top bar), -1 = burst upward
    property real directionY: 1
    property int holdMs: 1100

    visible: active
    clip: false

    function _fire(x, y, wantSound) {
        if (typeof x === "number" && !isNaN(x))
            originX = x;
        if (typeof y === "number" && !isNaN(y))
            originY = y;
        active = true;
        _fading = false;
        progS.jump(0);
        progS.target = 1;
        fadeS.jump(1);
        fadeS.target = 1;
        fadeTimer.restart();
        stopTimer.restart();
        if (wantSound)
            UiCues.play("celebrate");
    }

    function burst(x, y, sound) {
        const wantSound = sound === undefined ? root.playSound : !!sound;
        if (!root.seen) {
            root._pending = { x: x, y: y, sound: wantSound, at: Date.now() };
            return;
        }
        root._pending = null;
        deferTimer.stop();
        _fire(x, y, wantSound);
    }

    onSeenChanged: {
        if (seen && _pending) {
            if ((Date.now() - _pending.at) <= deferMaxMs)
                deferTimer.restart();
            else
                _pending = null;
        } else if (!seen) {
            deferTimer.stop();
        }
    }

    Timer {
        id: deferTimer
        interval: root.deferDelayMs
        repeat: false
        onTriggered: {
            if (!root.seen || !root._pending)
                return;
            const p = root._pending;
            root._pending = null;
            if ((Date.now() - p.at) <= root.deferMaxMs)
                root._fire(p.x, p.y, p.sound);
        }
    }

    SpringValue {
        id: progS
        target: root.active ? 1 : 0
        stiffness: 180
        ratio: 0.72
    }

    SpringValue {
        id: fadeS
        target: root._fading ? 0 : 1
        stiffness: 220
        ratio: 1.0
    }

    Timer {
        id: fadeTimer
        interval: Math.max(250, root.holdMs - 340)
        repeat: false
        onTriggered: {
            root._fading = true;
            fadeS.target = 0;
        }
    }

    Timer {
        id: stopTimer
        interval: root.holdMs
        repeat: false
        onTriggered: {
            root.active = false;
            root._fading = false;
            progS.jump(0);
            fadeS.jump(1);
        }
    }

    readonly property var _particles: [
        { shape: "sunny",   size: 20, dx: -1.00, dy: 0.55, spin: -110, role: "primary" },
        { shape: "cookie9", size: 17, dx: -0.52, dy: 0.95, spin:   85, role: "tertiary" },
        { shape: "flower",  size: 22, dx:  0.04, dy: 1.08, spin:  140, role: "primary_fixed" },
        { shape: "clover4", size: 18, dx:  0.56, dy: 0.90, spin:  -95, role: "tertiary_fixed" },
        { shape: "star4",   size: 19, dx:  1.00, dy: 0.50, spin:  125, role: "secondary" }
    ]

    function _roleColor(role) {
        switch (role) {
        case "primary": return Colors.primary;
        case "tertiary": return Colors.tertiary;
        case "primary_fixed": return Colors.primary_fixed;
        case "tertiary_fixed": return Colors.tertiary_fixed;
        default: return Colors.secondary;
        }
    }

    Repeater {
        model: root._particles

        delegate: MaterialShape {
            required property var modelData
            required property int index

            readonly property real p: Math.max(0, progS.value)
            readonly property real alpha: !root.active ? 0
                : Math.min(1, p / 0.14) * Math.max(0, Math.min(1, fadeS.value))

            shape: modelData.shape
            color: root._roleColor(modelData.role)
            width: modelData.size
            height: modelData.size
            x: root.originX + modelData.dx * root.spreadX * p - width / 2
            y: root.originY + modelData.dy * root.spreadY * root.directionY * p - height / 2
            spin: modelData.spin * p
            scale: (0.45 + 0.62 * Math.min(1.08, p)) * (0.72 + 0.28 * Math.max(0, fadeS.value))
            opacity: alpha
        }
    }
}
