import QtQuick
import qs
import qs.Components
import qs.Services

// A TV action pill (56 high, titleMedium): `filled` primary or tonal. Focus works like the cards: scale 1.1 on
// the fast spatial spring and a level-3 lift; OK held squeezes it to 1.04.
Item {
    id: pill

    property string text
    property string icon
    property bool filled: true
    property bool focused: false
    property bool pressed: false
    // 0..1: a wavy ring fills around the glyph (a countdown); -1 = none
    property real ring: -1
    // a toggle's glyph: outlined while off, filled (it pops) once on
    property bool iconFilled: true
    // not usable yet (e.g. Like before the account's state is read): dimmed; the caller ignores its signals
    property bool off: false
    opacity: off ? 0.38 : 1
    Behavior on opacity { Fade {} }
    signal hovered
    signal clicked

    // a tonal pill takes the accent fill when focused (over video, where the 10 % focus layer can't be seen)
    property bool accentFocus: false
    // a toggled-on state (e.g. Favorited): vivid tertiary_container + M3E ToggleButton checked corner morph
    property bool active: false
    // a destructive confirm (Unsubscribe): error colours, filled
    property bool danger: false
    readonly property bool _accent: filled || accentFocus && focused
    readonly property color _fg: danger ? Colors.on_error : _accent ? TvState.textOnAccent : active ? Colors.on_tertiary_container : TvState.textOnTonal
    implicitWidth: row.implicitWidth + 2 * 28
    implicitHeight: 56

    // Cap horizontal growth at +24 px (+12 px per side) so wide pills in a 24 px Row never touch their neighbours.
    readonly property real _focusScale: Math.min(TvMetrics.focusScale, 1 + 24 / Math.max(1, width))
    readonly property real _pressScale: 1 + (_focusScale - 1) * ((TvMetrics.pressScale - 1) / Math.max(0.001, TvMetrics.focusScale - 1))

    SpringValue {
        id: grow
        target: pill.focused ? (pill.pressed ? pill._pressScale : pill._focusScale) : 1
        stiffness: 800
        ratio: 0.6
        epsilon: 0.0005
    }
    SpringValue {
        id: pillRadius
        target: pill.active && !pill.filled ? Motion.shapeLarge : pill.height / 2
        stiffness: 680
        ratio: 0.72
        epsilon: 0.05
    }

    Item {
        anchors.fill: parent
        scale: grow.value

        Elevation {
            anchors.fill: parent
            level: pill.focused ? 3 : 0
            radius: pillRadius.value
        }
        Rectangle {
            anchors.fill: parent
            radius: pillRadius.value
            color: pill.danger ? Colors.error : pill._accent ? TvState.accent : pill.active ? Colors.tertiary_container : TvState.tonal
            Behavior on color { ColorFade {} }
            StateLayer {
                tint: pill._fg
                focused: pill.focused
                radius: pillRadius.value
            }
        }
        Row {
            id: row
            anchors.verticalCenter: parent.verticalCenter
            x: 28
            spacing: 10
            Item {
                visible: pill.icon !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: 24 + 12 * ringIn.value
                height: 36
                SpringValue {
                    id: ringIn
                    target: pill.ring >= 0 ? 1 : 0
                    stiffness: 600
                    ratio: 0.8
                    epsilon: 0.005
                }
                WavyRing {
                    anchors.centerIn: parent
                    width: 36
                    height: 36
                    visible: ringIn.value > 0.01
                    opacity: ringIn.value
                    scale: 0.6 + 0.4 * ringIn.value
                    value: Math.max(0, pill.ring)
                    thickness: 3
                    amplitude: 1.2
                    waves: 8
                    gap: 18
                    activeColor: pill._fg
                    trackColor: Qt.alpha(pill._fg, 0.3)
                }
                // a new glyph (a toggle flipping) pops
                SpringValue {
                    id: pop
                    target: 1
                    value: 1
                    stiffness: 700
                    ratio: 0.45
                    epsilon: 0.002
                }
                Connections {
                    target: pill
                    function onIconChanged() { pop.jump(0.6); pop.target = 1; }
                    function onIconFilledChanged() { pop.jump(0.6); pop.target = 1; }
                }
                Icon {
                    anchors.centerIn: parent
                    scale: pop.value
                    name: pill.icon
                    filled: pill.iconFilled
                    size: 24 - 6 * ringIn.value
                    color: pill._fg
                }
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "titleMedium"
                emphasized: pill.filled
                active: pill.focused
                text: pill.text
                color: pill._fg
            }
        }
    }

    HoverHandler { onPointChanged: if (hovered && !pill.focused) pill.hovered() }
    TapHandler {
        gesturePolicy: TapHandler.WithinBounds
        onTapped: pill.clicked()
    }
}
