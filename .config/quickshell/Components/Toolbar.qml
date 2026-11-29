import QtQuick
import qs

// M3 floating toolbar (docs/m3e/components.md "Floating toolbar"; androidx FloatingToolbarTokens): a 64 px full-round pill,
// 8 px padding, items 4 px apart. Put small (40) icon buttons inside, each with a Tooltip; split groups with
// `ToolbarGap`-style spacing (an `Item { width: 8 }`), never dividers. One kind of control per pill.
// standard = surface_container, vibrant = primary_container. Elevation 1 beside a FAB (`withFab`), else 0
// unless `elevation` says otherwise. The width springs to its content; the content is pinned to the leading
// pad and the pill clips, so a growing pill reveals new items rather than sliding them. `shown` lifts it in
// from below and drops it out again.
Item {
    id: bar

    default property alias content: row.data
    property bool vibrant: false
    property bool withFab: false
    property int elevation: withFab ? 1 : 0
    property bool shown: true
    property real spacing: 4
    readonly property color containerColor: vibrant ? Colors.primary_container : Colors.surface_container
    // what icons on this toolbar should be tinted (hand to IconButtons that don't follow on their own)
    readonly property color contentColor: vibrant ? Colors.on_primary_container : Colors.on_surface_variant

    SpringValue {
        id: w
        target: row.implicitWidth + 16
        stiffness: 500
        ratio: 0.85
        Component.onCompleted: value = target
    }
    SpringValue {
        id: show
        target: bar.shown ? 1 : 0
        stiffness: bar.shown ? 420 : 800
        ratio: bar.shown ? 0.8 : 1
        epsilon: 0.003
        Component.onCompleted: value = target
    }

    implicitWidth: w.value
    implicitHeight: 64
    visible: show.value > 0.005
    opacity: Math.min(1, show.value * 1.5)
    transform: Translate { y: (1 - show.value) * 24 }

    Elevation {
        anchors.fill: pill
        radius: pill.radius
        level: bar.elevation
    }
    Rectangle {
        id: pill
        anchors.fill: parent
        radius: height / 2
        color: bar.containerColor
        clip: true
        Behavior on color { ColorFade {} }
        MouseArea { anchors.fill: parent; z: -1 }

        Row {
            id: row
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: bar.spacing
        }
    }
}
