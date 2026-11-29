import QtQuick
import qs
import qs.Components
import qs.Services

// M3: Top-right translucent M3E notification toast pill below TvTopBar.
// Automatically suppressed during video playback, gaming, DND, or Theater Mode (handled in TvNotifs).
// Click opens the notification inbox; right-click dismisses the toast.
Item {
    id: root
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.topMargin: TvMetrics.safeTop + TvMetrics.barH + 16
    anchors.rightMargin: TvMetrics.safeX
    width: 440
    height: card.height

    readonly property var toast: TvNotifs.activeToast
    readonly property bool shown: !!toast && TvState.shown && TvState.live && !TvState.away && !TvState.idleAmbient && TvState.sheet !== "notifs"

    SpringValue {
        id: slideK
        target: root.shown ? 1 : 0
        stiffness: root.shown ? 380 : 620
        ratio: 0.82
        epsilon: 0.002
    }

    opacity: slideK.value
    visible: slideK.value > 0.002
    transform: Translate { x: (1 - slideK.value) * 90 }

    Elevation {
        anchors.fill: card
        radius: card.radius
        level: 3
    }

    Rectangle {
        id: card
        width: parent.width
        height: Math.max(84, contentRow.implicitHeight + 28)
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_high

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            hoverEnabled: true
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton)
                    TvNotifs.dismissToast();
                else {
                    TvNotifs.dismissToast();
                    TvState.openNotifs();
                }
            }
        }

        Row {
            id: contentRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            spacing: 14

            TvShapeArt {
                width: 48
                height: 48
                anchors.verticalCenter: parent.verticalCenter
                restShape: root.toast && root.toast.hasImage ? "circle" : "cookie9"
                focusShape: "cookie9"
                source: root.toast && root.toast.image ? root.toast.image : ""
                glyph: "notifications"
                sourceSize: 96
            }

            Column {
                width: parent.width - 48 - 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3

                Row {
                    width: parent.width
                    spacing: 8
                    StyledText {
                        role: "labelMedium"
                        preset: "eyebrow"
                        emphasized: true
                        color: TvState.accent
                        text: root.toast ? (root.toast.app || "Notification") : ""
                        elide: Text.ElideRight
                    }
                    StyledText {
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        text: "· Just now"
                    }
                }

                StyledText {
                    width: parent.width
                    role: "titleMedium"
                    emphasized: true
                    color: Colors.on_surface
                    text: root.toast ? (root.toast.title || "") : ""
                    elide: Text.ElideRight
                    visible: text !== ""
                }

                StyledText {
                    width: parent.width
                    role: "bodyMedium"
                    color: Colors.on_surface_variant
                    text: root.toast ? (root.toast.body || "") : ""
                    maximumLineCount: 2
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                    visible: text !== ""
                }
            }
        }
    }
}
