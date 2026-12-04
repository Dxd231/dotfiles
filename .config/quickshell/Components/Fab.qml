import QtQuick
import qs

// M3 floating action button (docs/m3e/layout.md "Toolbar + FAB"; androidx Fab*Tokens): the screen's one main action,
// a plain rounded square beside a floating toolbar. Sizes: s 56 @ shapeLarge, icon 24 (the baseline FAB);
// m 80 @ shapeLargeIncreased, icon 28; l 96 @ shapeExtraLarge, icon 36. Pressing squeezes the corners one
// step. Colour roles: primary (primary_container, beside a standard toolbar), tertiary (tertiary_container,
// beside a vibrant one), secondary, error (a live or destructive action: stop recording, hang up).
// Elevation level 2, 3 on hover. `shown` scales it in from its centre and out again; size, colour and icon
// changes spring / fade / pop. Put a Tooltip inside like any other button.
// Toggle (androidx ToggleFloatingActionButton): `checked` drives one progress value on the expressive fast
// spatial spring (800 / 0.6); the corners grow from the size's corner to a full circle, the colour blends to
// `checkedRole` (primary → primary / on_primary, error → error / on_error), the icon shrinks to 20 and swaps to
// `checkedIcon` at half way. Pressing a checked FAB keeps it round. Any icon change crossfades (old out, new in).
Item {
    id: fab

    property string icon
    property string size: "s"          // s | m | l
    property string role: "primary"    // primary | secondary | tertiary | error
    property bool shown: true
    property real iconSize: _t.icon
    property bool iconFilled: true
    property bool checked: false
    property string checkedIcon: icon
    property string checkedRole: "primary" // primary | error
    readonly property real progress: Math.max(0, Math.min(1, ck.value))
    readonly property alias hovered: body.hovered
    readonly property alias pressed: body.pressed
    readonly property alias moving: sz.moving
    property alias acceptedButtons: body.acceptedButtons
    signal clicked(var mouse)

    // [side, icon, corner, pressedCorner]
    readonly property var _tokens: ({
        s: [56, 24, Motion.shapeLarge, Motion.shapeMedium],
        m: [80, 28, Motion.shapeLargeIncreased, Motion.shapeLarge],
        l: [96, 36, Motion.shapeExtraLarge, Motion.shapeLargeIncreased]
    })
    readonly property var _t: {
        const t = _tokens[size] || _tokens.s;
        return { side: t[0], icon: t[1], corner: t[2], pressed: t[3] };
    }
    readonly property color _fill: role === "error" ? Colors.error
        : role === "tertiary" ? Colors.tertiary_container
        : role === "secondary" ? Colors.secondary_container : Colors.primary_container
    readonly property color _on: role === "error" ? Colors.on_error
        : role === "tertiary" ? Colors.on_tertiary_container
        : role === "secondary" ? Colors.on_secondary_container : Colors.on_primary_container

    // the side springs between sizes (the FAB grows when its toolbar collapses)
    SpringValue {
        id: sz
        target: fab._t.side
        stiffness: 500
        ratio: 0.8
        Component.onCompleted: value = target
    }
    SpringValue {
        id: ck
        target: fab.checked ? 1 : 0
        stiffness: 800
        ratio: 0.6
        epsilon: 0.002
        Component.onCompleted: value = target
    }
    function _mix(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t);
    }
    readonly property color _fillOn: checkedRole === "error" ? Colors.error : Colors.primary
    readonly property color _onOn: checkedRole === "error" ? Colors.on_error : Colors.on_primary

    SpringValue {
        id: show
        target: fab.shown ? 1 : 0
        stiffness: fab.shown ? 420 : 900
        ratio: fab.shown ? 0.75 : 1
        epsilon: 0.003
        Component.onCompleted: value = target
    }

    implicitWidth: sz.value
    implicitHeight: sz.value
    visible: show.value > 0.005
    opacity: Math.min(1, show.value * 1.5)
    scale: Math.max(0, show.value)

    Elevation {
        anchors.fill: body
        radius: body.radius
        level: !body.enabled ? 0 : body.hovered && !body.pressed ? 3 : 2
    }
    Clickable {
        id: body
        anchors.fill: parent
        // while the toggle runs, shape and colour follow the progress frame by frame (no extra spring on top)
        animate: !ck.moving
        color: enabled ? fab._mix(fab._fill, fab._fillOn, fab.progress) : Qt.alpha(Colors.on_surface, Motion.disabledContainer)
        contentColor: enabled ? fab._mix(fab._on, fab._onOn, fab.progress) : Qt.alpha(Colors.on_surface, Motion.disabledContent)
        // corners: the size's corner → a full circle (overshoot clamped)
        restRadius: fab._t.corner + (height / 2 - fab._t.corner) * fab.progress
        pressedRadius: fab.checked ? restRadius : fab._t.pressed
        onClicked: m => fab.clicked(m)

        // icon changes crossfade (M3 effects motion, no overshoot): the old glyph fades and shrinks out while
        // the new one fades and grows in; the toggle swaps at half way through the same crossfade
        readonly property string want: fab.progress > 0.5 ? fab.checkedIcon : fab.icon
        property string cur: want
        property string prev: ""
        property real xf: 1
        onWantChanged: {
            prev = cur;
            cur = want;
            xfAnim.restart();
        }
        NumberAnimation {
            id: xfAnim
            target: body
            property: "xf"
            from: 0
            to: 1
            duration: Motion.expressiveDefaultEffectsDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.expressiveDefaultEffects
        }
        SpringValue {
            id: glyphSpring
            target: fab.iconSize + (20 - fab.iconSize) * fab.progress
            stiffness: 800
            ratio: 0.6
            epsilon: 0.05
            instant: ck.moving
        }
        readonly property real glyph: Math.max(0, glyphSpring.value)
        Icon {
            anchors.centerIn: parent
            visible: body.xf < 1 && body.prev !== ""
            name: body.prev
            size: body.glyph
            filled: fab.iconFilled
            color: body.contentColor
            fadeColor: false
            kick: false
            opacity: 1 - body.xf
            scale: 1 - 0.4 * body.xf
        }
        Icon {
            anchors.centerIn: parent
            name: body.cur
            size: body.glyph
            filled: fab.iconFilled
            color: body.contentColor
            fadeColor: false
            kick: false
            opacity: body.xf
            scale: 0.6 + 0.4 * body.xf
        }
    }
}
