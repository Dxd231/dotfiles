pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// Leading Control Center / Notifications pill (36 px):
// Idle: round bell button (surface_container_high).
// Unread > 0: springs open into a primary_container pill with Wiggle bell + popping count Badge.
// DND: tertiary_container with paused bell. Open: primary + shapeMedium corners.
// Left-click toggles shade, right-click toggles DND.
TopBarPill {
    id: notif

    property var notifications: null
    readonly property bool showCount: !!notifications && notifications.unread > 0 && !notifications.dnd
    readonly property bool isDnd: !!notifications && notifications.dnd
    readonly property int unreadCount: notifications ? notifications.unread : 0
    property int lastUnread: 0
    property int shownCount: unreadCount

    checked: !!notifications && notifications.centerOpen
    color: checked ? Colors.primary
        : isDnd ? Colors.tertiary_container
        : showCount ? Colors.primary_container
        : Colors.surface_container_high
    contentColor: checked ? Colors.on_primary
        : isDnd ? Colors.on_tertiary_container
        : showCount ? Colors.on_primary_container
        : Colors.on_surface_variant

    tip: isDnd ? "Do not disturb" : "Control center"
    tipKeys: "Super+C"
    forceTip: true

    SpringValue {
        id: notifW
        target: notif.showCount ? 10 + bell.width + 6 + countBadge.implicitWidth + 10 : notif.pillHeight
        stiffness: 420
        ratio: 0.78
    }
    implicitWidth: Math.max(pillHeight, notifW.value)

    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: mouse => {
        if (!notifications)
            return;
        if (mouse.button === Qt.RightButton)
            notifications.dnd = !notifications.dnd;
        else
            notifications.toggleCenter();
    }

    SpringValue {
        id: popSpring
        target: 1
        stiffness: 800
        ratio: 0.6
    }
    onUnreadCountChanged: {
        if (unreadCount > lastUnread && notifications && !notifications.dnd) {
            ring.kick();
            popSpring.jump(0.3);
            popSpring.target = 1;
        }
        lastUnread = unreadCount;
        if (unreadCount > 0)
            shownCount = unreadCount;
    }

    Wiggle {
        id: ring
        amplitude: 22
    }

    Icon {
        id: bell
        x: notif.showCount ? 10 : Math.round((notif.pillHeight - width) / 2)
        anchors.verticalCenter: parent.verticalCenter
        transformOrigin: Item.Top
        rotation: ring.value
        size: 19
        name: notif.isDnd ? "notifications_paused"
            : notif.notifications && notif.notifications.hasNotifications && !notif.showCount ? "notifications_unread"
            : "notifications"
        filled: true
        color: notif.contentColor
    }

    Badge {
        id: countBadge
        x: bell.x + bell.width + 6
        anchors.verticalCenter: parent.verticalCenter
        text: notif.shownCount > 999 ? "999+" : String(notif.shownCount)
        color: notif.checked ? Colors.on_primary : Colors.primary
        textColor: notif.checked ? Colors.primary : Colors.on_primary
        transformOrigin: Item.Center
        scale: notif.showCount ? popSpring.value * showSv.value : showSv.value
        visible: showSv.value > 0.01
        SpringValue {
            id: showSv
            target: notif.showCount ? 1 : 0
            stiffness: 800
            ratio: 0.6
        }
    }
}
