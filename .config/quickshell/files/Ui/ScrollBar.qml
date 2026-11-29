import QtQuick
import qs
import qs.Components

// Expressive M3E overlay pill scrollbar for any Flickable / ListView / GridView.
// Auto-hides when idle, reveals on scroll or right-edge hover, thickens 4 -> 8 px on hover/drag,
// tints primary while dragging, and supports both smooth thumb drag and track-click jump.
Item {
    id: bar

    required property Flickable view
    property real topInset: 8
    property real bottomInset: 8
    property real rightInset: 4

    readonly property real minY: view.originY - view.topMargin
    readonly property real totalH: view.contentHeight + view.topMargin + view.bottomMargin
    readonly property real maxY: Math.max(minY, minY + totalH - view.height)
    readonly property real span: maxY - minY
    readonly property bool needed: span > 4 && view.height > 24

    readonly property real trackH: Math.max(1, height - topInset - bottomInset)
    readonly property real thumbH: needed ? Math.max(36, Math.min(trackH, trackH * (view.height / Math.max(1, totalH)))) : 0
    readonly property real progress: needed ? Math.max(0, Math.min(1, (view.contentY - minY) / span)) : 0
    readonly property real thumbY: topInset + progress * Math.max(0, trackH - thumbH)

    property bool _scrolling: false
    readonly property bool _hovered: hit.containsMouse
    readonly property bool _dragging: hit.pressed
    readonly property bool active: needed && (_scrolling || _hovered || _dragging)

    parent: view
    visible: needed
    z: 50
    width: 18
    x: view.width - width
    y: 0
    height: view.height

    Connections {
        target: bar.view
        function onContentYChanged() {
            if (!bar.needed)
                return;
            bar._scrolling = true;
            hideTimer.restart();
        }
    }

    Timer {
        id: hideTimer
        interval: 1100
        onTriggered: bar._scrolling = false
    }

    SpringValue {
        id: thick
        stiffness: 600
        ratio: 0.75
        epsilon: 0.05
        target: bar._dragging || bar._hovered ? 8 : 4
    }

    Rectangle {
        id: thumb

        anchors.right: parent.right
        anchors.rightMargin: bar.rightInset
        y: bar.thumbY
        width: thick.value
        height: bar.thumbH
        radius: width / 2
        color: bar._dragging ? Colors.primary
             : bar._hovered ? Qt.alpha(Colors.on_surface_variant, 0.72)
             : Qt.alpha(Colors.on_surface_variant, 0.45)
        Behavior on color { ColorFade {} }

        opacity: bar.active ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }
    }

    MouseArea {
        id: hit

        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        cursorShape: bar.needed ? Qt.PointingHandCursor : Qt.ArrowCursor

        property real dragOffset: 0

        function jumpTo(my) {
            const avail = Math.max(1, bar.trackH - bar.thumbH);
            const ny = Math.max(0, Math.min(avail, my - bar.topInset - dragOffset));
            bar.view.contentY = bar.minY + (ny / avail) * bar.span;
        }

        onPressed: m => {
            if (!bar.needed)
                return;
            if (m.y >= bar.thumbY && m.y <= bar.thumbY + bar.thumbH) {
                dragOffset = m.y - bar.thumbY;
            } else {
                dragOffset = bar.thumbH / 2;
                jumpTo(m.y);
            }
        }
        onPositionChanged: m => {
            if (pressed && bar.needed)
                jumpTo(m.y);
        }
    }
}
