import QtQuick
import qs
import qs.Components
import qs.Services

// A TV top bar button: a 56 px circle with one glyph (`icon`), or a pill of several glyphs (`glyphs`, the status
// pill: 24 px glyphs 12 apart, 20 px pads). Rest: surface_container_high at 85 % (tonal: secondary_container). With
// the keys on it (`focused`) it grows 1.1 on the fast spatial spring with a level-3 lift and the 10 % focus layer,
// like a card; the pointer gets the hover layer. A glyph that changes (Wi-Fi drops, mute) pops in from 0.6.
Item {
    id: btn

    property string icon: ""
    property var glyphs: []
    property bool tonal: false
    property bool focused: false
    // focused = the tab's full accent colour instead of the focus layer (over video, where a 10 % layer can't be seen)
    property bool accentFocus: false
    // the player's play button: a wider, taller pill with a 32 px glyph
    property bool big: false
    // not usable yet: dimmed, no hover, taps ignored (the keys skip it)
    property bool off: false
    // outlined glyphs for a toggle that is off (M3: filled = selected); the glyph pops when this flips too
    property bool filled: true
    signal clicked

    readonly property var _names: glyphs.length > 0 ? glyphs : [icon]
    readonly property int _glyph: big ? 32 : 24
    readonly property bool _lit: accentFocus && focused
    readonly property color _bg: _lit ? TvState.accent : tonal ? TvState.tonal : Qt.alpha(Colors.surface_container_high, 0.85)
    readonly property color _fg: _lit ? TvState.textOnAccent : tonal ? TvState.textOnTonal : Colors.on_surface

    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    width: _names.length > 1 ? _names.length * 24 + (_names.length - 1) * 12 + 2 * 20 : big ? 104 : 56
    height: big ? 72 : 56
    opacity: off ? 0.38 : 1
    Behavior on opacity { Fade {} }

    SpringValue {
        id: grow
        target: btn.focused ? TvMetrics.focusScale : 1
        stiffness: 800
        ratio: 0.6
        epsilon: 0.0005
    }

    Item {
        anchors.fill: parent
        scale: grow.value

        Elevation {
            anchors.fill: parent
            level: btn.focused ? 3 : 0
            radius: height / 2
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: btn._bg
            Behavior on color { ColorFade {} }
            StateLayer {
                tint: btn._fg
                focused: btn.focused && !btn._lit
                hovered: hover.hovered
                pressed: tap.pressed
            }
        }
        Row {
            anchors.centerIn: parent
            spacing: 12
            Repeater {
                model: btn._names.length
                Item {
                    id: g
                    required property int index
                    readonly property string name: btn._names[index] || ""
                    width: btn._glyph
                    height: btn._glyph
                    SpringValue {
                        id: pop
                        target: 1
                        value: 1
                        stiffness: 600
                        ratio: 0.55
                        epsilon: 0.002
                    }
                    readonly property bool filled: btn.filled
                    function kick() {
                        pop.jump(0.6);
                        pop.target = 1;
                    }
                    onNameChanged: kick()
                    onFilledChanged: kick()
                    Icon {
                        anchors.centerIn: parent
                        name: g.name
                        filled: g.filled
                        kick: false
                        size: btn._glyph
                        color: btn._fg
                        scale: pop.value
                    }
                }
            }
        }
    }

    HoverHandler {
        id: hover
        enabled: !btn.off
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        id: tap
        enabled: !btn.off
        gesturePolicy: TapHandler.WithinBounds
        onTapped: btn.clicked()
    }
}
