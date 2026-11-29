import QtQuick
import QtQuick.Layouts
import qs
import qs.Components

// One system metric, a sculpted M3E card: a morphing ShapeBadge icon and title, a wavy dial around
// rolling percentage digits (calm when idle, rippling as the load climbs, kicking on a severity change)
// and structured label / value rows with severity pills.
Rectangle {
    id: card

    property string icon
    property string title
    property string subtitle
    property real percent
    property int level                    // 0 normal, 1 warning, 2 critical
    property bool waving: false
    property var details: []              // [label, value, severity]
    property var severityColors: (lvl, normal) => normal
    readonly property var tone: severityColors(level, [Colors.primary_container, Colors.on_primary_container, Colors.primary])
    readonly property bool isCritical: level >= 2
    readonly property color cardFg: isCritical ? Colors.on_error_container : Colors.on_surface
    readonly property color cardSubFg: isCritical ? Qt.alpha(Colors.on_error_container, 0.8) : Colors.on_surface_variant

    // wave height follows the load; a severity change adds a spring kick on top
    readonly property real kick: kickSpring.value
    SpringValue {
        id: kickSpring
        target: 0
        stiffness: Motion.landingStiffness
        ratio: Motion.landingRatio
    }
    onLevelChanged: {
        kickSpring.jump(7);
        kickSpring.target = 0;
    }
    readonly property real baseAmp: ampSpring.value
    SpringValue {
        id: ampSpring
        target: 1.5 + 4.5 * Math.max(0, Math.min(1, card.percent / 100))
        stiffness: 200
        ratio: 0.8
    }

    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 28
    radius: Motion.shapeLargeIncreased
    color: isCritical ? Colors.error_container : Colors.surface_container_highest
    Behavior on color { ColorFade {} }

    ColumnLayout {
        id: col
        x: 14
        y: 14
        width: parent.width - 28
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            ShapeBadge {
                Layout.preferredWidth: 42
                Layout.preferredHeight: 42
                shapeRest: "cookie4"
                shapeActive: card.isCritical ? "boom" : "clover4"
                calmRest: false
                active: card.level > 0
                spinning: card.level > 0 && card.waving
                spinSpeed: card.isCritical ? 48 : 18
                color: card.isCritical ? Colors.error : card.tone[0]
                Behavior on color { ColorFade {} }
                Icon {
                    anchors.centerIn: parent
                    name: card.icon
                    size: 20
                    color: card.isCritical ? Colors.on_error : card.tone[1]
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    role: "titleMedium"
                    emphasized: true
                    preset: "editorial"
                    color: card.cardFg
                    text: card.title
                }
                StyledText {
                    Layout.fillWidth: true
                    role: "bodySmall"
                    color: card.cardSubFg
                    elide: Text.ElideRight
                    text: card.subtitle
                }
            }
        }

        // ---- the dial ----
        Item {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: 136
            implicitHeight: 136

            WavyRing {
                anchors.fill: parent
                thickness: 8
                amplitude: card.baseAmp + card.kick
                waves: 14
                waving: card.waving
                value: card.percent / 100
                activeColor: card.tone[2]
                trackColor: card.isCritical ? Qt.alpha(Colors.on_error_container, 0.2) : Colors.secondary_container
                Behavior on activeColor { ColorFade {} }
                Behavior on trackColor { ColorFade {} }
            }
            Row {
                anchors.centerIn: parent
                spacing: 2
                RollingDigits {
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(Math.round(card.percent))
                    role: Math.round(card.percent) >= 100 ? "headlineMedium" : "displaySmall"
                    preset: "hero"
                    active: card.level > 0
                    color: card.level ? card.tone[2] : card.cardFg
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: 6
                    role: "titleMedium"
                    emphasized: true
                    preset: "badge"
                    color: card.cardSubFg
                    text: "%"
                }
            }
        }

        // ---- details: label on the left, value (or severity pill) on the right ----
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                // a count, not the array: the array is rebuilt on every stat tick, which would recreate
                // every row (replaying Appear) instead of just updating its text
                model: card.details.length
                delegate: RowLayout {
                    id: detailRow
                    required property int index
                    readonly property var row: card.details[index] || ["", "", 0]
                    readonly property int sev: row[2] || 0
                    Layout.fillWidth: true
                    spacing: 8
                    Appear { delay: 100 + detailRow.index * 40; lift: 6; frameSpring: true }
                    StyledText {
                        Layout.fillWidth: true
                        role: "bodyMedium"
                        color: card.cardSubFg
                        text: detailRow.row[0]
                    }
                    Rectangle {
                        implicitHeight: 22
                        Layout.preferredWidth: valLabel.implicitWidth + (detailRow.sev > 0 ? 14 : 0)
                        radius: height / 2
                        color: detailRow.sev > 0 ? card.severityColors(detailRow.sev)[0] : "transparent"
                        Behavior on color { ColorFade {} }
                        StyledText {
                            id: valLabel
                            anchors.centerIn: parent
                            role: "labelLarge"
                            emphasized: true
                            preset: detailRow.sev > 0 ? "badge" : ""
                            active: detailRow.sev > 0
                            color: detailRow.sev > 0 ? card.severityColors(detailRow.sev)[1] : card.cardFg
                            Behavior on color { ColorFade {} }
                            text: detailRow.row[1]
                        }
                    }
                }
            }
        }
    }
}
