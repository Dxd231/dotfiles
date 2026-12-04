pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// Floating M3 Expressive dock island capsule (64 px tall, full pill corners, surface_container, Elevation 3).
// Elevation sits as a sibling before the Rectangle (never clipped).
Item {
    id: island

    property real islandHeight: 64
    property real padX: 8
    property real contentWidth: 0
    property int elevationLevel: 3
    property color surfaceColor: Colors.surface_container
    default property alias content: inner.data

    readonly property bool hasContent: contentWidth > 0.5
    implicitHeight: islandHeight
    height: islandHeight
    implicitWidth: hasContent ? contentWidth + padX * 2 : 0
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

        Item {
            id: inner
            x: island.padX
            width: Math.max(0, parent.width - island.padX * 2)
            height: parent.height
        }
    }
}
