import QtQuick
import qs
import qs.Components
import qs.Services

// L3: Floating bottom-center M3E return pill card shown when returning to TV from a finished game session.
// Displays game icon in TvShapeArt + "Played 34 min · 4.2 h total", auto-fades after 12 s or on click.
Item {
    id: root
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 48
    width: pill.width
    height: pill.height

    readonly property var sess: TvState.lastGameSession
    readonly property bool shown: !!sess && TvState.shown && TvState.live && !TvState.away && !TvState.playerOpen && !TvState.idleAmbient

    SpringValue {
        id: popK
        target: root.shown ? 1 : 0
        stiffness: root.shown ? 380 : 600
        ratio: 0.78
        epsilon: 0.002
    }

    opacity: popK.value
    visible: popK.value > 0.002
    transform: Translate { y: (1 - popK.value) * 44 }

    function _fmtSess(sec) {
        const m = Math.max(1, Math.round(sec / 60));
        if (m < 60) return m + " min";
        const h = Math.floor(m / 60);
        const rem = m % 60;
        return rem > 0 ? (h + "h " + rem + "m") : (h + "h");
    }
    function _fmtTotal(sec) {
        const h = sec / 3600;
        return h < 1 ? Math.max(1, Math.round(sec / 60)) + " min total" : (Math.round(h * 10) / 10) + " h total";
    }

    Elevation {
        anchors.fill: pill
        radius: pill.radius
        level: 3
    }

    Rectangle {
        id: pill
        height: 76
        width: row.implicitWidth + 44
        radius: height / 2
        color: Colors.surface_container_high

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 16

            TvShapeArt {
                anchors.verticalCenter: parent.verticalCenter
                width: 48
                height: 48
                restShape: "cookie9"
                focusShape: "cookie9"
                source: root.sess && root.sess.item ? (root.sess.item.icon || root.sess.item.poster || root.sess.item.thumb || "") : ""
                glyph: "sports_esports"
                sourceSize: 96
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                StyledText {
                    role: "titleMedium"
                    emphasized: true
                    color: Colors.on_surface
                    text: root.sess && root.sess.item ? root.sess.item.title : ""
                }
                StyledText {
                    role: "bodyMedium"
                    color: TvState.accent
                    text: root.sess ? ("Played " + root._fmtSess(root.sess.seconds) + " · " + root._fmtTotal(root.sess.totalSeconds)) : ""
                }
            }

            Item {
                width: 36; height: 36
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: Qt.alpha(Colors.on_surface, 0.08)
                    Icon {
                        anchors.centerIn: parent
                        name: "close"
                        size: 20
                        color: Colors.on_surface_variant
                    }
                }
            }
        }

        StateLayer {
            tint: Colors.on_surface
            hovered: h.hovered
            radius: parent.radius
        }

        HoverHandler { id: h }
        TapHandler {
            gesturePolicy: TapHandler.WithinBounds
            onTapped: TvState.dismissSessionCard()
        }
    }
}
