pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The page slider along the bottom: right to left for right-to-left books, with a full-bleed page preview above the
// handle while it is held.
Item {
    id: sb

    property int volId: -1
    property int total: 0
    property int page: 0
    property bool rtl: true
    property var bookmarks: []
    property int furthest: 0
    signal seek(int page)

    // the page under the handle while it is dragged
    property int _hover: page
    property string _thumb: ""
    readonly property bool dragging: slider.pressed

    implicitHeight: 64

    // right to left books run the slider backwards: it is mirrored, so the read part fills from the right
    function _value(p) { return p; }
    function _page(v) { return Math.round(v); }

    Timer {
        id: thumbSoon
        interval: 90
        onTriggered: {
            const want = sb._hover;
            Manga.request({ op: "thumb", vol: sb.volId, i: want, w: 200 }, r => {
                if (r.path && sb._hover === want)
                    sb._thumb = "file://" + r.path;
            });
        }
    }
    on_HoverChanged: if (dragging) thumbSoon.restart()
    onDraggingChanged: if (dragging) { _hover = page; thumbSoon.restart(); }

    Elevation {
        anchors.fill: bg
        radius: bg.radius
        level: 3
    }

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_high

        RowLayout {
            id: row
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            spacing: 14

            // Live page pill
            Rectangle {
                implicitHeight: 34
                implicitWidth: livePageLbl.implicitWidth + 24
                radius: Motion.shapeFull
                color: Colors.primary_container
                StyledText {
                    id: livePageLbl
                    anchors.centerIn: parent
                    role: "labelLarge"
                    emphasized: true
                    preset: "clock"
                    active: sb.dragging
                    color: Colors.on_primary_container
                    text: ((sb.dragging ? sb._hover : sb.page) + 1) + " / " + Math.max(1, sb.total)
                }
            }

            StyledText {
                role: "labelLarge"
                emphasized: true
                preset: "clock"
                text: (sb.rtl ? sb.total : 1) + ""
                color: Colors.on_surface_variant
                Layout.minimumWidth: 24
            }
            Slider {
                id: slider
                Layout.fillWidth: true
                from: 0
                to: Math.max(1, sb.total - 1)
                value: sb._value(sb.page)
                transform: Scale { origin.x: slider.width / 2; xScale: sb.rtl ? -1 : 1 }
                onMoved: v => {
                    const p = sb._page(v);
                    sb._hover = p;
                    sb.seek(p);
                }
            }
            StyledText {
                role: "labelLarge"
                emphasized: true
                preset: "clock"
                text: (sb.rtl ? 1 : sb.total) + ""
                color: Colors.on_surface_variant
                horizontalAlignment: Text.AlignRight
                Layout.minimumWidth: 24
            }
        }
    }

    function _x(p) {
        const f = p / Math.max(1, sb.total - 1);
        return slider.x + 20 + slider.width * (sb.rtl ? 1 - f : f);
    }

    // bookmark ticks above the track; a click goes to the page
    Repeater {
        model: sb.bookmarks
        delegate: Rectangle {
            id: tick
            required property int modelData
            width: 6
            height: 12
            radius: Motion.shapeFull
            color: Colors.primary
            SpringValue {
                id: tickX
                target: sb._x(tick.modelData) - tick.width / 2
                stiffness: 700
                ratio: 0.90
                epsilon: 0.2
            }
            SpringValue {
                id: tickS
                target: 1
                stiffness: 500
                ratio: 0.72
                epsilon: 0.005
                Component.onCompleted: { value = 0; target = 1; }
            }
            x: tickX.value
            y: 6
            scale: tickS.value
            MouseArea {
                anchors.centerIn: parent
                width: 20
                height: 24
                cursorShape: Qt.PointingHandCursor
                onClicked: sb.seek(tick.modelData)
            }
        }
    }
    // how far this volume has been read
    Rectangle {
        id: furthestDot
        visible: sb.furthest > 0
        width: 6
        height: 6
        radius: Motion.shapeFull
        color: Colors.tertiary
        SpringValue {
            id: furthestX
            target: sb._x(sb.furthest) - furthestDot.width / 2
            stiffness: 700
            ratio: 0.90
            epsilon: 0.2
        }
        x: furthestX.value
        y: sb.height - 12
    }

    // Full-bleed elevated page preview card
    Item {
        id: preview
        readonly property real cx: slider.x + 20 + slider.width * (sb.rtl ? 1 - sb._hover / Math.max(1, sb.total - 1) : sb._hover / Math.max(1, sb.total - 1))
        SpringValue {
            id: prevH
            target: img.status === Image.Ready ? Math.min(300, img.implicitHeight * 200 / Math.max(1, img.implicitWidth)) : 140
            stiffness: 600
            ratio: 0.85
            epsilon: 0.5
        }
        SpringValue {
            id: prevS
            target: sb.dragging ? 1.0 : 0.9
            stiffness: 460
            ratio: 0.80
            epsilon: 0.002
        }
        width: 200
        height: prevH.value
        x: Math.max(0, Math.min(sb.width - width, cx - width / 2))
        y: -height - 14
        opacity: sb.dragging && sb._thumb !== "" ? 1 : 0
        visible: opacity > 0.01
        scale: prevS.value
        Behavior on opacity { Fade {} }

        Elevation {
            anchors.fill: prevClip
            radius: prevClip.radius
            level: 3
        }
        ClippingRectangle {
            id: prevClip
            anchors.fill: parent
            radius: Motion.shapeLarge
            color: Colors.surface_container_highest
            Image {
                id: img
                anchors.fill: parent
                source: sb._thumb
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                implicitHeight: 26
                implicitWidth: prevBadgeLbl.implicitWidth + 20
                radius: Motion.shapeFull
                color: Colors.primary
                StyledText {
                    id: prevBadgeLbl
                    anchors.centerIn: parent
                    role: "labelMedium"
                    emphasized: true
                    preset: "clock"
                    text: (sb._hover + 1) + " / " + sb.total
                    color: Colors.on_primary
                }
            }
        }
    }
}
