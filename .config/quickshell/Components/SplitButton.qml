import QtQuick
import qs

// M3 Expressive split button (androidx SplitButton.kt + SplitButton*Tokens):
// Leading primary action + 2 px gap + trailing chevron toggle. Outer corners are full-round; inner corners
// start at extraSmall (xs/s/m) or small (l) and spring to medium / largeIncreased on hover or press.
// When `checked` is true (e.g. menu open), the trailing segment morphs into a full circle and its chevron
// rotates 180° on the fast spatial SpringValue (800 / 0.6).
Row {
    id: split

    property string text
    property string icon
    property bool iconFilled: false
    property string size: "s"              // xs | s | m | l
    property string style: "filled"        // filled | tonal | elevated
    property bool checked: false
    property string trailingIcon: "keyboard_arrow_down"
    property string trailingTip: "More options"
    property string trailingKeys: ""
    property bool animate: true
    property color color: _bg
    property color contentColor: _fg

    signal clicked()
    signal trailingClicked()

    // [height, leadIcon, leadPadStart, leadPadEnd, trailIcon, trailPad, innerRest, innerActive, typeRole]
    readonly property var _tokens: ({
        xs: [32, 18, 12, 10, 22, 13, Motion.shapeExtraSmall, Motion.shapeSmall, "labelLarge"],
        s:  [40, 20, 16, 12, 22, 13, Motion.shapeExtraSmall, Motion.shapeMedium, "labelLarge"],
        m:  [56, 24, 24, 24, 26, 15, Motion.shapeExtraSmall, Motion.shapeMedium, "titleMedium"],
        l:  [96, 32, 48, 48, 38, 29, Motion.shapeSmall, Motion.shapeLargeIncreased, "headlineSmall"]
    })
    readonly property var _t: {
        const t = _tokens[size] || _tokens.s;
        return {
            height: t[0], leadIcon: t[1], padStart: t[2], padEnd: t[3],
            trailIcon: t[4], trailPad: t[5], innerRest: t[6], innerActive: t[7], role: t[8]
        };
    }

    readonly property color _bg: {
        if (!enabled)
            return Qt.alpha(Colors.on_surface, Motion.disabledContainer);
        if (style === "tonal")
            return Colors.secondary_container;
        if (style === "elevated")
            return Colors.surface_container_low;
        return Colors.primary;
    }
    readonly property color _fg: {
        if (!enabled)
            return Qt.alpha(Colors.on_surface, Motion.disabledContent);
        if (style === "tonal")
            return Colors.on_secondary_container;
        if (style === "elevated")
            return Colors.primary;
        return Colors.on_primary;
    }

    spacing: 2

    Clickable {
        id: leading
        readonly property real _outer: height / 2
        SpringValue {
            id: leadInner
            target: (leading.pressed || leading.hovered) ? split._t.innerActive : split._t.innerRest
            stiffness: 800
            ratio: 0.6
            epsilon: 0.05
            instant: !split.animate
        }
        readonly property real _in: Math.max(0, leadInner.value)

        implicitHeight: split._t.height
        implicitWidth: Math.max(0, leadW.value)
        SpringValue {
            id: leadW
            target: leadRow.implicitWidth + split._t.padStart + split._t.padEnd
            stiffness: 800
            ratio: 0.6
            epsilon: 0.2
            instant: !split.animate
        }
        animate: split.animate
        color: split.color
        contentColor: split.contentColor
        restRadius: _outer
        pressedRadius: _outer
        topLeftRadius: _outer
        bottomLeftRadius: _outer
        topRightRadius: _in
        bottomRightRadius: _in
        onClicked: split.clicked()

        Elevation {
            z: -1
            anchors.fill: parent
            radius: leading._outer
            level: split.style === "elevated" && split.enabled ? (leading.hovered ? 2 : 1) : 0
        }

        Row {
            id: leadRow
            anchors.verticalCenter: parent.verticalCenter
            x: split._t.padStart
            spacing: 8

            Icon {
                visible: split.icon !== ""
                anchors.verticalCenter: parent.verticalCenter
                name: split.icon
                filled: split.iconFilled
                size: split._t.leadIcon
                color: leading.contentColor
                fadeColor: false
            }
            SwapText {
                visible: split.text !== ""
                anchors.verticalCenter: parent.verticalCenter
                role: split._t.role
                active: leading.pressed
                value: split.text
                color: leading.contentColor
                fadeColor: false
            }
        }
    }

    Clickable {
        id: trailing
        readonly property real _outer: height / 2
        SpringValue {
            id: trailInner
            target: split.checked ? trailing._outer : (trailing.pressed || trailing.hovered) ? split._t.innerActive : split._t.innerRest
            stiffness: 800
            ratio: 0.6
            epsilon: 0.05
            instant: !split.animate
        }
        readonly property real _in: Math.max(0, trailInner.value)

        implicitHeight: split._t.height
        implicitWidth: split._t.trailIcon + split._t.trailPad * 2
        animate: split.animate
        color: split.color
        contentColor: split.contentColor
        restRadius: _outer
        pressedRadius: _outer
        topLeftRadius: _in
        bottomLeftRadius: _in
        topRightRadius: _outer
        bottomRightRadius: _outer
        onClicked: split.trailingClicked()

        Elevation {
            z: -1
            anchors.fill: parent
            radius: trailing._outer
            level: split.style === "elevated" && split.enabled ? (trailing.hovered ? 2 : 1) : 0
        }

        SpringValue {
            id: chevRot
            target: split.checked ? 180 : 0
            stiffness: 800
            ratio: 0.6
            epsilon: 0.2
            instant: !split.animate
        }
        Icon {
            anchors.centerIn: parent
            name: split.trailingIcon
            size: split._t.trailIcon
            rotation: chevRot.value
            color: trailing.contentColor
            fadeColor: false
        }
        Tooltip {
            text: split.trailingTip
            keys: split.trailingKeys
        }
    }
}
