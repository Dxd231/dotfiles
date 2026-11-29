pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// Floating M3 Expressive top-bar island (46 px tall, full pill corners, surface_container, Elevation level 3).
// Tracks its inner Row's implicitWidth directly ("one spring per size change" — children own their own 100 Hz
// SpringValue widths so the capsule never lags behind or clips a springing child).
Item {
    id: island

    property int islandHeight: 46
    property int pad: 5
    property real spacing: 6
    property int elevationLevel: 3
    property color surfaceColor: Colors.surface_container
    default property alias content: row.data

    readonly property bool hasContent: row.implicitWidth > 0.5
    implicitHeight: islandHeight
    height: islandHeight
    implicitWidth: hasContent ? row.implicitWidth + pad * 2 : 0
    width: implicitWidth
    visible: implicitWidth > 0.5

    Elevation {
        anchors.fill: surface
        radius: surface.radius
        level: island.elevationLevel
        visible: island.hasContent
    }

    Rectangle {
        id: surface
        anchors.fill: parent
        radius: height / 2
        color: island.surfaceColor
        antialiasing: true
        Behavior on color { ColorFade {} }

        // gaps open and close with the pills that spring in and out (a Row snapped them)
        GapRow {
            id: row
            x: island.pad
            anchors.verticalCenter: parent.verticalCenter
            spacing: island.spacing
        }
    }
}
