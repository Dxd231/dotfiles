pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// Upcoming card seated under the month grid in CalendarPopupView: shows the nearest Vietnam holiday
// countdown (cookie9 -> sunny ShapeBadge, click to jump) and up to two upcoming non-holiday events
// in a connected M3E list, balancing the left and right panes.
Item {
    id: root

    property var today: new Date()
    property var selectedDate: new Date()
    property bool active: false

    signal dayPicked(string key)

    readonly property string selectedKey: Calendar.keyOf(selectedDate)
    readonly property var holiday: Calendar.nextHoliday(today)
    readonly property var items: Calendar.upcomingEvents(today, 60, 2)

    implicitHeight: card.implicitHeight

    function awayLabel(days) {
        return days === 0 ? "Today" : days === 1 ? "Tomorrow" : "In " + days + "d";
    }

    Rectangle {
        id: card
        width: parent.width
        implicitHeight: col.implicitHeight + 24
        radius: Motion.shapeLargeIncreased
        color: Colors.surface_container_high
        Behavior on color { ColorFade {} }
        clip: true

        Column {
            id: col
            x: 12
            y: 12
            width: parent.width - 24
            spacing: 8

            // ---- nearest holiday spotlight ----
            Clickable {
                id: holBtn
                readonly property var h: root.holiday
                readonly property bool picked: h !== null && root.selectedKey === h.key
                visible: h !== null
                width: parent.width
                height: 52
                restRadius: Motion.shapeLarge
                pressedRadius: Motion.shapeSmall
                color: picked ? Colors.tertiary : Colors.tertiary_container
                Behavior on color { ColorFade {} }
                contentColor: picked ? Colors.on_tertiary : Colors.on_tertiary_container
                onClicked: if (h) root.dayPicked(h.key)

                Appear { shown: root.active && holBtn.visible; delay: 40; lift: 8 }

                ShapeBadge {
                    id: holBadge
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 36
                    height: 36
                    shapeRest: "cookie9"
                    shapeActive: "sunny"
                    active: holBtn.hovered || holBtn.pressed || holBtn.picked
                    color: holBtn.picked ? Colors.tertiary_container : Colors.tertiary
                    Icon {
                        anchors.centerIn: parent
                        name: "celebration"
                        size: 18
                        color: holBtn.picked ? Colors.on_tertiary_container : Colors.on_tertiary
                    }
                }

                Column {
                    anchors {
                        left: holBadge.right
                        leftMargin: 10
                        right: holCount.left
                        rightMargin: 8
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: 1
                    StyledText {
                        width: parent.width
                        role: "labelLarge"
                        emphasized: true
                        color: holBtn.contentColor
                        elide: Text.ElideRight
                        text: holBtn.h ? holBtn.h.name : ""
                    }
                    StyledText {
                        width: parent.width
                        role: "bodySmall"
                        color: Qt.alpha(holBtn.contentColor, 0.8)
                        elide: Text.ElideRight
                        text: holBtn.h ? Qt.formatDate(holBtn.h.date, "ddd, MMM d") + (holBtn.h.en ? " · " + holBtn.h.en : "") : ""
                    }
                }

                Rectangle {
                    id: holCount
                    anchors {
                        right: parent.right
                        rightMargin: 10
                        verticalCenter: parent.verticalCenter
                    }
                    height: 26
                    width: holCountText.implicitWidth + 20
                    radius: height / 2
                    color: holBtn.picked ? Colors.tertiary_container : Colors.tertiary
                    Behavior on color { ColorFade {} }

                    StyledText {
                        id: holCountText
                        anchors.centerIn: parent
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        color: holBtn.picked ? Colors.on_tertiary_container : Colors.on_tertiary
                        text: holBtn.h ? root.awayLabel(holBtn.h.daysAway) : ""
                    }
                }
            }

            // ---- upcoming events (connected M3E list) ----
            Column {
                width: parent.width
                visible: root.items.length > 0
                spacing: 3

                Repeater {
                    model: root.items
                    delegate: Clickable {
                        id: evRow
                        required property var modelData
                        required property int index
                        readonly property bool picked: root.selectedKey === modelData.key
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === root.items.length - 1
                        width: parent.width
                        height: 46
                        restRadius: Motion.shapeExtraSmall
                        pressedRadius: Motion.shapeSmall
                        topLeftRadius: pressed ? pressedRadius : isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                        topRightRadius: pressed ? pressedRadius : isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                        bottomLeftRadius: pressed ? pressedRadius : isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                        bottomRightRadius: pressed ? pressedRadius : isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                        color: picked ? Colors.secondary_container : Colors.surface_container_highest
                        Behavior on color { ColorFade {} }
                        contentColor: picked ? Colors.on_secondary_container : Colors.on_surface
                        onClicked: root.dayPicked(modelData.key)

                        Appear { shown: root.active; delay: 75 + evRow.index * 35; lift: 8 }

                        Rectangle {
                            id: datePill
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(48, datePillText.implicitWidth + 14)
                            height: 30
                            radius: Motion.shapeMedium
                            color: Calendar.containerOf(evRow.modelData.color)
                            Behavior on color { ColorFade {} }

                            StyledText {
                                id: datePillText
                                anchors.centerIn: parent
                                role: "labelSmall"
                                emphasized: true
                                preset: "badge"
                                color: Calendar.onContainerOf(evRow.modelData.color)
                                text: Qt.formatDate(evRow.modelData.date, "MMM d")
                            }
                        }

                        Column {
                            anchors {
                                left: datePill.right
                                leftMargin: 10
                                right: awayTag.left
                                rightMargin: 8
                                verticalCenter: parent.verticalCenter
                            }
                            spacing: 0
                            StyledText {
                                width: parent.width
                                role: "labelLarge"
                                emphasized: true
                                color: evRow.contentColor
                                elide: Text.ElideRight
                                text: evRow.modelData.title
                            }
                            StyledText {
                                width: parent.width
                                role: "bodySmall"
                                color: Qt.alpha(evRow.contentColor, 0.72)
                                elide: Text.ElideRight
                                text: evRow.modelData.allDay ? "All day" : evRow.modelData.start + (evRow.modelData.end ? " – " + evRow.modelData.end : "")
                            }
                        }

                        StyledText {
                            id: awayTag
                            anchors {
                                right: parent.right
                                rightMargin: 12
                                verticalCenter: parent.verticalCenter
                            }
                            role: "labelSmall"
                            emphasized: true
                            color: evRow.picked ? evRow.contentColor : Colors.primary
                            text: root.awayLabel(evRow.modelData.daysAway)
                        }
                    }
                }
            }

            // ---- calm empty state when nothing is scheduled ahead ----
            Rectangle {
                id: emptyBox
                visible: root.items.length === 0
                width: parent.width
                height: 44
                radius: Motion.shapeLarge
                color: Colors.surface_container_highest
                Behavior on color { ColorFade {} }

                Appear { shown: root.active && emptyBox.visible; delay: 75; lift: 8 }

                Rectangle {
                    id: calmBadge
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28
                    height: 28
                    radius: width / 2
                    color: Colors.secondary_container
                    Icon {
                        anchors.centerIn: parent
                        name: "event_available"
                        size: 16
                        color: Colors.on_secondary_container
                    }
                }

                StyledText {
                    anchors {
                        left: calmBadge.right
                        leftMargin: 10
                        right: spanLabel.left
                        rightMargin: 8
                        verticalCenter: parent.verticalCenter
                    }
                    role: "labelLarge"
                    emphasized: true
                    color: Colors.on_surface
                    elide: Text.ElideRight
                    text: "No upcoming events"
                }

                StyledText {
                    id: spanLabel
                    anchors {
                        right: parent.right
                        rightMargin: 12
                        verticalCenter: parent.verticalCenter
                    }
                    role: "labelSmall"
                    emphasized: true
                    color: Colors.on_surface_variant
                    text: "Next 60d"
                }
            }
        }
    }
}
