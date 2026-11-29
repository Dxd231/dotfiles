pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Right-click menu of the task chip: today's tasks in expressive connected rows with a morphing
// cookie9 check medallion, so a day can be ticked without opening the full panel.
BarPopup {
    id: menu

    WlrLayershell.namespace: "quickshell:calendar_popup"
    panelWidth: 320
    padding: 12
    spacing: 8

    readonly property bool allDone: Tasks.dueCount > 0 && Tasks.pendingCount === 0

    // Header + solid progress pill
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        spacing: 8

        StyledText {
            Layout.fillWidth: true
            role: "titleMedium"
            emphasized: true
            text: "Today's tasks"
        }

        Rectangle {
            implicitWidth: summaryRow.implicitWidth + 18
            implicitHeight: 26
            radius: height / 2
            color: Tasks.dueCount === 0 ? Colors.surface_container_highest
                : menu.allDone ? Colors.tertiary_container : Colors.primary_container
            Behavior on color { ColorFade {} }

            Row {
                id: summaryRow
                anchors.centerIn: parent
                spacing: 5
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 14
                    name: Tasks.dueCount === 0 ? "event_available" : menu.allDone ? "verified" : "task_alt"
                    color: Tasks.dueCount === 0 ? Colors.on_surface_variant
                        : menu.allDone ? Colors.on_tertiary_container : Colors.on_primary_container
                }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelMedium"
                    emphasized: true
                    color: Tasks.dueCount === 0 ? Colors.on_surface_variant
                        : menu.allDone ? Colors.on_tertiary_container : Colors.on_primary_container
                    value: Tasks.dueCount === 0 ? "None due" : (Tasks.dueCount - Tasks.pendingCount) + " / " + Tasks.dueCount
                }
            }
        }
    }

    // Empty state
    Rectangle {
        visible: Tasks.dueToday.length === 0
        Layout.fillWidth: true
        implicitHeight: 56
        radius: Motion.shapeLargeIncreased
        color: Colors.surface
        StyledText {
            anchors.centerIn: parent
            role: "bodyMedium"
            color: Colors.on_surface_variant
            text: "Nothing due today"
        }
    }

    // Connected M3E task rows (MenuGroup-style 2 px gap, outer large / inner extra-small corners)
    ColumnLayout {
        visible: Tasks.dueToday.length > 0
        Layout.fillWidth: true
        spacing: 2

        Repeater {
            // a row count, not the tasks: rows keep their state while the data changes
            model: Tasks.dueToday.length
            delegate: Item {
                id: row
                required property int index
                readonly property var t: Tasks.dueToday[index]
                readonly property bool isDone: !!t && Tasks.isDone(t, Tasks.todayKey)
                readonly property bool isFirst: index === 0
                readonly property bool isLast: index === Tasks.dueToday.length - 1
                readonly property color accent: t ? Tasks.accentFor(t) : Colors.primary
                readonly property color onAccent: t ? Tasks.onAccentFor(t) : Colors.on_primary

                Layout.fillWidth: true
                implicitHeight: 58

                Appear { shown: menu.isOpen; delay: 30 + row.index * 40; lift: 10; frameSpring: true }

                SpringValue {
                    id: pressSv
                    target: rowArea.pressed ? 0.97 : 1.0
                    stiffness: 600
                    ratio: 0.78
                }
                scale: pressSv.value

                SegmentedItem {
                    anchors.fill: parent
                    first: row.isFirst
                    last: row.isLast
                    hovered: rowArea.containsMouse
                    pressed: rowArea.pressed
                    selected: row.isDone
                    color: row.isDone ? Colors.secondary_container : Colors.surface

                    StateLayer {
                        hovered: rowArea.containsMouse
                        pressed: rowArea.pressed
                        tint: row.isDone ? Colors.on_secondary_container : Colors.on_surface
                    }
                }

                MouseArea {
                    id: rowArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (row.t) {
                            UiCues.play(row.isDone ? "toggle_off" : "toggle_on");
                            Tasks.toggleDone(row.t.id, Tasks.todayKey);
                        }
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 12

                    TaskAvatar {
                        Layout.preferredWidth: 38
                        Layout.preferredHeight: 38
                        task: row.t
                        done: row.isDone
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            role: "bodyLarge"
                            emphasized: true
                            color: row.isDone ? Colors.on_secondary_container : Colors.on_surface
                            elide: Text.ElideRight
                            text: row.t ? row.t.name : ""
                        }
                        SwapText {
                            role: "bodySmall"
                            color: row.isDone ? Colors.on_secondary_container : Colors.on_surface_variant
                            value: !row.t ? "" : Tasks.targetOf(row.t) > 1
                                ? Tasks.countOf(row.t, Tasks.todayKey) + " of " + Tasks.targetOf(row.t) + " today"
                                : Tasks.streak(row.t) > 0 ? Tasks.streak(row.t) + "-day streak" : "No streak yet"
                        }
                    }

                    // Expressive cookie9 done-today check medallion
                    ShapeBadge {
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 34
                        shapeRest: "circle"
                        shapeActive: "cookie9"
                        active: row.isDone
                        calmRest: true
                        color: row.isDone ? row.accent : Colors.surface_container_highest
                        Icon {
                            anchors.centerIn: parent
                            size: 18
                            name: "check"
                            color: row.isDone ? row.onAccent : Colors.on_surface_variant
                        }
                    }
                }
            }
        }
    }
}
