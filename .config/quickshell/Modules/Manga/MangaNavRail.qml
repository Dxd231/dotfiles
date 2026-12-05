pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Collapsible Material 3 Expressive Navigation Rail (96 px <-> 248 px) for MangaLibrary.
// Matches MusicNavRail: flat `surface` container, gliding 100 Hz dual-spring SelectionFill pill,
// quick-jump series list when expanded, and bottom utility controls (OCR status, rescan, close).
Item {
    id: rail

    property bool expanded: false
    property string currentPage: "home"    // home | series | reading | finished
    property var activeSeries: null        // non-null when Series Detail is open
    property var quickSeries: []           // [{ id, title, cover, active }]

    signal toggleExpanded()
    signal selectPage(string pageId)
    signal openSeries(var ser)
    signal rescanRequested()
    signal closeRequested()

    SpringValue {
        id: widthSpring
        target: rail.expanded ? 248 : 96
        stiffness: 380
        ratio: 0.82
        epsilon: 0.2
        Component.onCompleted: value = target
    }
    SpringValue {
        id: expandT
        target: rail.expanded ? 1 : 0
        stiffness: 420
        ratio: 0.85
        epsilon: 0.005
        Component.onCompleted: value = target
    }

    implicitWidth: Math.round(widthSpring.value)
    width: implicitWidth

    readonly property var destinations: [
        { id: "home",     label: "Home",     icon: "home",          key: "1" },
        { id: "series",   label: "Series",   icon: "library_books", key: "2" },
        { id: "reading",  label: "Reading",  icon: "auto_stories",  key: "3" },
        { id: "finished", label: "Finished", icon: "task_alt",      key: "4" }
    ]

    Rectangle {
        anchors.fill: parent
        color: Colors.surface
        radius: Motion.shapeExtraLarge
        clip: true

        // ---- Top Header: Rail Toggle + Editorial Wordmark ----
        Item {
            id: topHeader
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 12 }
            height: 48

            Clickable {
                id: railToggle
                anchors.verticalCenter: parent.verticalCenter
                x: Math.round((parent.width - width) / 2 * (1 - expandT.value) + 4 * expandT.value)
                width: 40
                height: 40
                restRadius: Motion.shapeFull
                pressedRadius: Motion.shapeSmall
                color: "transparent"
                contentColor: Colors.on_surface_variant
                onClicked: rail.toggleExpanded()

                Icon {
                    anchors.centerIn: parent
                    name: rail.expanded ? "menu_open" : "menu"
                    size: 24
                    color: Colors.on_surface
                }
                Tooltip {
                    text: rail.expanded ? "Collapse navigation" : "Expand navigation"
                    keys: "["
                    below: true
                }
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                x: 52
                text: "Manga"
                role: "titleLarge"
                preset: "editorial"
                emphasized: true
                color: Colors.on_surface
                opacity: expandT.value
                visible: expandT.value > 0.05
            }
        }

        // ---- Primary Destinations with Gliding SelectionFill Pill ----
        Item {
            id: navHost
            anchors { top: topHeader.bottom; topMargin: 8; left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 12 }
            height: navCol.implicitHeight

            readonly property int activeIdx: {
                if (rail.activeSeries !== null)
                    return -1;
                for (let i = 0; i < rail.destinations.length; i++) {
                    if (rail.destinations[i].id === rail.currentPage)
                        return i;
                }
                return -1;
            }
            property int _lastIdx: 0
            property bool _goingDown: true
            onActiveIdxChanged: {
                if (activeIdx >= 0) {
                    _goingDown = activeIdx >= _lastIdx;
                    _lastIdx = activeIdx;
                }
            }

            readonly property real _t: expandT.value
            function _mix(a, b) { return Math.round(a + (b - a) * _t); }
            readonly property real _rowH: _mix(58, 48)
            readonly property real _pillH: _mix(32, _rowH)
            readonly property real _targetTop: _lastIdx * (_rowH + 4) + _mix(4, 0)
            readonly property real _targetBot: _targetTop + _pillH

            SpringValue {
                id: pillTopS
                target: navHost._targetTop
                stiffness: navHost._goingDown ? 380 : 620
                ratio: navHost._goingDown ? 0.82 : 0.78
                epsilon: 0.2
                Component.onCompleted: value = target
            }
            SpringValue {
                id: pillBotS
                target: navHost._targetBot
                stiffness: navHost._goingDown ? 620 : 380
                ratio: navHost._goingDown ? 0.78 : 0.82
                epsilon: 0.2
                Component.onCompleted: value = target
            }

            // Gliding indicator pill
            Rectangle {
                x: Math.round((navHost.width - width) / 2)
                y: Math.round(pillTopS.value)
                width: Math.round(56 * (1 - expandT.value) + navHost.width * expandT.value)
                height: Math.max(24, Math.round(pillBotS.value - pillTopS.value))
                radius: Motion.shapeFull
                color: Colors.secondary_container
                opacity: navHost.activeIdx >= 0 ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "fast" } }
            }

            Column {
                id: navCol
                width: parent.width
                spacing: 4

                Repeater {
                    model: rail.destinations

                    Clickable {
                        id: navBtn
                        required property var modelData
                        required property int index
                        readonly property bool selected: navHost.activeIdx === index

                        width: navCol.width
                        height: navHost._rowH
                        restRadius: Motion.shapeFull
                        pressedRadius: Motion.shapeMedium
                        color: "transparent"
                        contentColor: selected ? Colors.on_secondary_container : Colors.on_surface_variant
                        onClicked: rail.selectPage(modelData.id)

                        // Collapsed stacked icon + label
                        Column {
                            anchors.centerIn: parent
                            spacing: 4
                            opacity: 1 - expandT.value
                            visible: opacity > 0.05

                            Icon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                name: navBtn.modelData.icon
                                filled: navBtn.selected
                                size: 22
                                color: navBtn.selected ? Colors.on_secondary_container : Colors.on_surface_variant
                            }
                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: navBtn.modelData.label
                                role: "labelMedium"
                                emphasized: navBtn.selected
                                color: navBtn.selected ? Colors.on_surface : Colors.on_surface_variant
                            }
                        }

                        // Expanded horizontal icon + label
                        RowLayout {
                            anchors { fill: parent; leftMargin: 16; rightMargin: 14 }
                            spacing: 12
                            opacity: expandT.value
                            visible: opacity > 0.05

                            Icon {
                                name: navBtn.modelData.icon
                                filled: navBtn.selected
                                size: 22
                                color: navBtn.selected ? Colors.on_secondary_container : Colors.on_surface_variant
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: navBtn.modelData.label
                                role: "labelLarge"
                                emphasized: navBtn.selected
                                color: navBtn.selected ? Colors.on_secondary_container : Colors.on_surface
                                elide: Text.ElideRight
                            }
                        }

                        Tooltip {
                            text: navBtn.modelData.label
                            keys: navBtn.modelData.key
                        }
                    }
                }
            }
        }

        // ---- Expanded Quick-Jump Series List ----
        Column {
            id: quickBlock
            anchors {
                top: navHost.bottom
                topMargin: 20
                left: parent.left
                right: parent.right
                leftMargin: 12
                rightMargin: 12
            }
            spacing: 4
            opacity: expandT.value
            visible: expandT.value > 0.08 && rail.quickSeries.length > 0

            StyledText {
                leftPadding: 14
                bottomPadding: 4
                text: "SERIES"
                role: "labelSmall"
                preset: "eyebrow"
                emphasized: true
                color: Colors.on_surface_variant
            }

            Repeater {
                model: rail.quickSeries

                Clickable {
                    id: qItem
                    required property var modelData
                    readonly property bool isCurrent: rail.activeSeries !== null && rail.activeSeries.id === modelData.id

                    width: quickBlock.width
                    height: 44
                    restRadius: Motion.shapeFull
                    pressedRadius: Motion.shapeMedium
                    color: isCurrent ? Colors.primary_container : "transparent"
                    contentColor: isCurrent ? Colors.on_primary_container : Colors.on_surface
                    Behavior on color { ColorFade { speed: "fast" } }
                    onClicked: rail.openSeries(modelData)

                    RowLayout {
                        anchors { fill: parent; leftMargin: 8; rightMargin: 12 }
                        spacing: 10

                        ClippingRectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 34
                            radius: Motion.shapeExtraSmall
                            color: Colors.surface_container_highest

                            Image {
                                anchors.fill: parent
                                source: qItem.modelData.cover ? Manga.cover(qItem.modelData.cover) : ""
                                sourceSize.width: 64
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qItem.modelData.title
                            role: "labelLarge"
                            emphasized: qItem.isCurrent
                            jp: true
                            elide: Text.ElideRight
                            color: qItem.contentColor
                        }
                    }
                }
            }
        }

        // ---- Bottom Utility Cluster (Rescan, Close) ----
        Flow {
            id: bottomTools
            anchors {
                bottom: parent.bottom
                bottomMargin: 16
                horizontalCenter: parent.horizontalCenter
            }
            width: rail.expanded ? 92 : 40
            spacing: 12

            IconButton {
                icon: "refresh"
                size: "s"
                style: "tonal"
                onClicked: rail.rescanRequested()
                Tooltip { text: "Rescan library" }
            }
            IconButton {
                icon: "close"
                size: "s"
                style: "standard"
                onClicked: rail.closeRequested()
                Tooltip { text: "Close"; keys: "Esc" }
            }
        }
    }
}
