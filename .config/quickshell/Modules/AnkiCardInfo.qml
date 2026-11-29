pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// Modal M3E sheet showing scheduling, FSRS memory state, and revlog statistics for the current card (opened via I).
Item {
    id: sheet

    property bool open: false
    property var info: null
    property bool loading: false
    signal closeRequested()

    function fmtDate(ms) {
        if (!ms)
            return "—";
        return Qt.formatDate(new Date(ms), "yyyy-MM-dd");
    }
    function fmtDuration(ms) {
        if (!ms || ms <= 0)
            return "—";
        const s = ms / 1000;
        if (s < 60)
            return s.toFixed(1) + " s";
        const m = Math.floor(s / 60);
        const rem = Math.round(s % 60);
        return m + "m " + rem + "s";
    }

    SpringValue {
        id: anim
        target: sheet.open ? 1 : 0
        stiffness: sheet.open ? 440 : 720
        ratio: sheet.open ? 0.8 : 1
        epsilon: 0.002
        Component.onCompleted: value = target
    }

    implicitWidth: 540
    implicitHeight: Math.min(680, col.implicitHeight + 56)
    visible: anim.value > 0.005
    opacity: Math.min(1, anim.value * 1.4)
    scale: 0.94 + 0.06 * anim.value

    Elevation {
        anchors.fill: card
        radius: card.radius
        level: 3
    }

    Rectangle {
        id: card
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_high
        clip: true

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: w => w.accepted = true
        }

        Column {
            id: col
            x: 28
            y: 28
            width: parent.width - 56
            spacing: 18

            // Header
            Item {
                width: parent.width
                height: 40

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12

                    Rectangle {
                        width: 36
                        height: 36
                        radius: height / 2
                        color: Colors.primary_container
                        Icon {
                            anchors.centerIn: parent
                            name: "info"
                            size: 20
                            color: Colors.on_primary_container
                            fadeColor: false
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleLarge"
                        emphasized: true
                        text: "Card info"
                        color: Colors.on_surface
                    }
                }

                IconButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "close"
                    size: "s"
                    onClicked: sheet.closeRequested()
                    Tooltip { text: "Close"; keys: "Esc" }
                }
            }

            // Loading state
            Item {
                visible: sheet.loading && !sheet.info
                width: parent.width
                height: 160
                LoadingIndicator {
                    anchors.centerIn: parent
                    width: 44
                    height: 44
                    contained: true
                }
            }

            // Stat tiles (3x2 grid)
            Grid {
                visible: !!sheet.info
                width: parent.width
                columns: 3
                spacing: 8

                readonly property real tileW: Math.floor((width - spacing * 2) / 3)

                StatTile {
                    width: parent.tileW
                    label: "Interval"
                    value: sheet.info ? (sheet.info.ivl > 0 ? sheet.info.ivl + " d" : (sheet.info.dueText || "new")) : "—"
                    accent: Colors.primary
                }
                StatTile {
                    width: parent.tileW
                    label: "Reviews"
                    value: sheet.info ? String(sheet.info.reps) : "—"
                    accent: Colors.on_surface
                }
                StatTile {
                    width: parent.tileW
                    label: "Lapses"
                    value: sheet.info ? String(sheet.info.lapses) : "—"
                    accent: sheet.info && sheet.info.lapses > 0 ? Colors.error : Colors.on_surface
                }
                StatTile {
                    width: parent.tileW
                    label: sheet.info && sheet.info.stability !== null && sheet.info.stability !== undefined ? "Stability" : "Ease"
                    value: sheet.info
                        ? (sheet.info.stability !== null && sheet.info.stability !== undefined
                           ? sheet.info.stability + " d"
                           : (sheet.info.ease > 0 ? sheet.info.ease + "%" : "—"))
                        : "—"
                    accent: Colors.tertiary
                }
                StatTile {
                    width: parent.tileW
                    label: sheet.info && sheet.info.difficulty !== null && sheet.info.difficulty !== undefined ? "Difficulty" : "State"
                    value: sheet.info
                        ? (sheet.info.difficulty !== null && sheet.info.difficulty !== undefined
                           ? sheet.info.difficulty + " / 10"
                           : (sheet.info.state || "—"))
                        : "—"
                    accent: Colors.on_surface
                }
                StatTile {
                    width: parent.tileW
                    label: "Avg time"
                    value: sheet.info ? sheet.fmtDuration(sheet.info.avgTimeMs) : "—"
                    accent: Colors.on_surface
                }
            }

            // Metadata details card
            Rectangle {
                visible: !!sheet.info
                width: parent.width
                implicitHeight: detailCol.implicitHeight + 24
                radius: Motion.shapeLarge
                color: Colors.surface_container

                Column {
                    id: detailCol
                    x: 18
                    y: 12
                    width: parent.width - 36
                    spacing: 8

                    DetailRow { label: "Deck"; value: sheet.info ? (sheet.info.deck || "—") : "—" }
                    DetailRow { label: "Notetype"; value: sheet.info ? (sheet.info.model + (sheet.info.template ? " · " + sheet.info.template : "")) : "—" }
                    DetailRow { label: "Due"; value: sheet.info ? (sheet.info.dueText || "—") : "—" }
                    DetailRow { label: "Added"; value: sheet.info ? sheet.fmtDate(sheet.info.added) : "—" }
                    DetailRow { label: "Total time"; value: sheet.info ? sheet.fmtDuration(sheet.info.totalTimeMs) : "—" }
                }
            }

            // Tags
            Flow {
                visible: !!sheet.info && sheet.info.tags && sheet.info.tags.length > 0
                width: parent.width
                spacing: 6
                Repeater {
                    model: sheet.info && sheet.info.tags ? sheet.info.tags : []
                    InfoPill {
                        required property string modelData
                        text: modelData
                    }
                }
            }
        }
    }

    component StatTile: Rectangle {
        id: st
        property string label
        property string value
        property color accent: Colors.on_surface

        implicitHeight: 74
        radius: Motion.shapeLarge
        color: Colors.surface_container_highest

        Column {
            anchors.centerIn: parent
            spacing: 2
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "titleLarge"
                emphasized: true
                text: st.value
                color: st.accent
                fadeColor: false
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "labelSmall"
                text: st.label
                color: Colors.on_surface_variant
            }
        }
    }

    component DetailRow: Item {
        id: dr
        property string label
        property string value

        width: parent.width
        implicitHeight: 22

        StyledText {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            text: dr.label
            color: Colors.on_surface_variant
        }
        StyledText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 110
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideMiddle
            role: "bodyMedium"
            emphasized: true
            jp: true
            text: dr.value
            color: Colors.on_surface
        }
    }
}
