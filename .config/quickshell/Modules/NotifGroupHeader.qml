import QtQuick
import qs
import qs.Components

// The head of a notification group (U9, user pick 2026-11-22: 2+ from one app fold together), Android 16's
// group header (notification_2025_template_header.xml, NotificationChildrenContainer): 72 high
// (notification_2025_header_height), the app's 40 icon circle 16 in, "app · time" from 72 in the top-line Info
// style, and the expand pill top right carrying the group's count (expand_button_number, Notification.Label).
// Desktop additions: hover-revealed ⋮ / × cluster beside the expand pill (no layout shift on hover), right-click
// or ⋮ inline M3E menu (Open app, Mute/Unmute, Dismiss all), 100 Hz SpringValue height glide.
Item {
    id: root

    property string appName: ""
    property string iconSource: ""
    property bool iconIsImage: false
    property string appIcon: ""
    property bool critical: false
    property string timeText: ""
    property int count: 0
    property bool expanded: false
    property bool appMuted: false
    property bool menuOpen: false
    property bool heightAnimated: false
    // the top corners: 20 when it opens its section (nested inside the 28 px shade card), 4 under another card
    property real topRadius: Motion.shapeExtraSmall

    readonly property bool hovered: surface.hovered || actionClusterHover.hovered
    readonly property real swipeOffset: swipe.offset
    readonly property real swipeProgress: swipe.progress
    readonly property bool swiping: swipe.dragging || swipe.dismissing || Math.abs(swipe.offset) > 0.5

    signal toggled
    signal dismissed
    signal muteToggled
    signal openAppRequested

    Component.onCompleted: heightAnimated = true
    onSwipingChanged: if (swiping && menuOpen) menuOpen = false

    implicitHeight: surface.implicitHeight

    Clickable {
        id: surface
        width: parent.width
        readonly property real targetHeight: root.menuOpen ? 60 + contextMenu.implicitHeight + 14 : 60
        SpringValue {
            id: heightSpring
            target: surface.targetHeight
            instant: !root.heightAnimated
            stiffness: 700
            ratio: 0.9
            epsilon: 0.5
        }
        implicitHeight: Math.max(60, heightSpring.value)
        clip: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        color: Colors.surface_container_high
        contentColor: Colors.on_surface
        restRadius: 0
        SpringValue { id: topRadS; target: root.topRadius; stiffness: 380; ratio: 0.8; epsilon: 0.1 }
        topLeftRadius: Math.max(0, topRadS.value)
        topRightRadius: topLeftRadius
        bottomLeftRadius: 0
        bottomRightRadius: 0
        opacity: 1 - root.swipeProgress
        transform: Translate { x: root.swipeOffset }
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                root.menuOpen = !root.menuOpen;
            } else if (root.menuOpen) {
                root.menuOpen = false;
            } else {
                root.toggled();
            }
        }

        NotifIcon {
            x: 16
            y: 10
            appName: root.appName
            iconSource: root.iconSource
            iconIsImage: root.iconIsImage
            appIcon: root.appIcon
            critical: root.critical
        }

        StyledText {
            x: 72
            width: Math.max(40, parent.width - 72 - actionCluster.width - 18)
            y: 10 + (40 - height) / 2
            role: "bodySmall"
            color: Colors.on_surface_variant
            elide: Text.ElideRight
            text: root.appName + (root.timeText ? " · " + root.timeText : "")
        }

        // top-right desktop action cluster: hover-revealed ⋮ and × flank the always-visible expand pill;
        // both icon buttons reserve their slots so nothing shifts layout on mouse hover.
        Item {
            id: actionCluster
            anchors.right: parent.right
            anchors.rightMargin: 10
            y: 10 + (40 - height) / 2
            z: 2
            width: actionRow.implicitWidth + 8
            height: 30

            HoverHandler { id: actionClusterHover }

            Rectangle {
                anchors.fill: parent
                radius: Motion.shapeFull
                color: Colors.surface_container_highest
                opacity: (root.hovered || root.menuOpen) ? 0.96 : 0
                Behavior on opacity { Fade { speed: "fast" } }
            }

            Row {
                id: actionRow
                anchors.centerIn: parent
                spacing: 2

                IconButton {
                    id: moreBtn
                    size: "xs"
                    widthMode: "narrow"
                    icon: "more_vert"
                    iconSize: 16
                    implicitWidth: 26
                    implicitHeight: 26
                    style: root.menuOpen ? "tonal" : "standard"
                    checkable: true
                    checked: root.menuOpen
                    opacity: (root.hovered || root.menuOpen) ? 1 : 0
                    enabled: opacity > 0.1
                    SpringValue { id: moreS; target: (root.hovered || root.menuOpen) ? 1 : 0.85; stiffness: 800; ratio: 0.6; epsilon: 0.002 }
                    scale: moreS.value
                    Behavior on opacity { Fade { speed: "fast" } }
                    onClicked: root.menuOpen = !root.menuOpen
                    Tooltip { text: "More actions" }
                }

                // expand pill: 22 high, at least 30 wide, 6 / 6 padding, count before the chevron
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    SpringValue { id: pillW; target: Math.max(30, pillRow.implicitWidth + 12); stiffness: 800; ratio: 0.6; epsilon: 0.1 }
                    width: pillW.value
                    height: 22

                    Clickable {
                        anchors.fill: parent
                        restRadius: height / 2
                        pressedRadius: Motion.shapeSmall
                        color: (root.hovered || root.menuOpen) ? Colors.surface_container_high : Colors.surface_container_highest
                        contentColor: Colors.on_surface
                        onClicked: {
                            if (root.menuOpen)
                                root.menuOpen = false;
                            root.toggled();
                        }

                        Row {
                            id: pillRow
                            anchors.centerIn: parent
                            spacing: 2
                            RollingDigits {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelSmall"
                                emphasized: false
                                preset: "clock"
                                color: Colors.on_surface
                                text: String(root.count)
                            }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "expand_more"
                                size: 16
                                color: Colors.on_surface
                                SpringValue { id: chevRot; target: root.expanded ? 180 : 0; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
                                rotation: chevRot.value
                            }
                        }
                    }
                    Tooltip { text: root.expanded ? "Collapse group" : "Expand group" }
                }

                IconButton {
                    id: closeBtn
                    size: "xs"
                    widthMode: "narrow"
                    icon: "close"
                    iconSize: 16
                    implicitWidth: 26
                    implicitHeight: 26
                    style: "standard"
                    opacity: (root.hovered || root.menuOpen) ? 1 : 0
                    enabled: opacity > 0.1
                    SpringValue { id: closeS; target: (root.hovered || root.menuOpen) ? 1 : 0.85; stiffness: 800; ratio: 0.6; epsilon: 0.002 }
                    scale: closeS.value
                    Behavior on opacity { Fade { speed: "fast" } }
                    onClicked: root.dismissed()
                    Tooltip { text: "Dismiss group" }
                }
            }
        }

        // inline M3E group overflow / context menu (surface's 100 Hz heightSpring glides the header)
        Item {
            id: contextMenuWrap
            x: 72
            y: 60
            width: parent.width - 72 - 16
            height: contextMenu.implicitHeight
            opacity: root.menuOpen ? 1 : 0
            visible: root.menuOpen || opacity > 0.01
            enabled: root.menuOpen
            Behavior on opacity { Fade { speed: "fast" } }

            MenuGroup {
                id: contextMenu
                width: parent.width
                position: "only"
                containerColor: Colors.surface_container_highest

                MenuItem {
                    width: parent.width
                    visible: root.appName !== ""
                    grouped: true
                    position: "first"
                    icon: "open_in_new"
                    text: "Open " + root.appName
                    onClicked: {
                        root.openAppRequested();
                        root.menuOpen = false;
                    }
                }
                MenuItem {
                    width: parent.width
                    visible: root.appName !== ""
                    grouped: true
                    position: "middle"
                    icon: root.appMuted ? "notifications" : "notifications_off"
                    text: (root.appMuted ? "Unmute " : "Mute ") + root.appName
                    onClicked: {
                        root.muteToggled();
                        root.menuOpen = false;
                    }
                }
                MenuItem {
                    width: parent.width
                    grouped: true
                    position: root.appName !== "" ? "last" : "only"
                    tone: "error"
                    icon: "clear_all"
                    text: "Dismiss all (" + root.count + ")"
                    onClicked: {
                        root.dismissed();
                        root.menuOpen = false;
                    }
                }
            }
        }
    }

    NotifSwipe {
        id: swipe
        area: surface
        onDismissed: root.dismissed()
    }
}
