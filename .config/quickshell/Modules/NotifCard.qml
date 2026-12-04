pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Notifications
import Quickshell.Widgets
import qs
import qs.Components

// One notification, used for popups (heads-up) and for the history list.
// History cards stack as an M3 Expressive segmented group (`first` / `last` get the outer
// corners); popups stand alone with level-3 elevation, slide in from the left edge and exit
// back to the left. Optional auto-dismiss (timeoutMs > 0) pauses while hovered, expanded, or
// with its menu open. Popups: sideways swipe = `swipedAway` (dismiss); close / timeout = hide
// (`closeRequested`, stays in history).
Item {
    id: card

    property string summary: ""
    property string body: ""
    property string appName: ""
    property string timeText: ""
    property string iconSource: ""
    // the notification's own picture (screenshot, cover art), not a theme icon: it shows as the right icon
    property bool iconIsImage: false
    property string desktopEntry: ""
    property string appIcon: ""
    property string url: ""
    property int urgency: NotificationUrgency.Normal
    property var actions: []
    property int progress: -1
    property bool appMuted: false
    property int timeoutMs: 0
    property bool slideIn: false
    property bool isPopup: false
    property bool first: true
    property bool last: true
    // U9 groups: a child card meets the header / its neighbour with no gap and square corners there
    property bool joinedTop: false
    property bool joinedBottom: false
    // a collapsed group's child: one line, "title · body", no icon, pill, picture or actions
    property bool compact: false
    // swipe-to-dismiss; a group header's swipe moves its children too
    property bool swipeEnabled: true
    property real groupOffset: 0
    property real groupProgress: 0
    readonly property real swipeOffset: swipe.offset + groupOffset
    readonly property real swipeProgress: Math.max(swipe.progress, groupProgress)

    // history cards pop in on a stagger driven from the center (1 = in place); popups ignore it
    property real appearTarget: 1
    SpringValue { id: appearS; target: card.appearTarget; stiffness: 380; ratio: 0.8; epsilon: 0.002 }
    readonly property real appear: appearS.value
    property real shakeX: 0

    property bool expanded: false
    property bool menuOpen: false
    property bool closing: false
    property bool shown: !slideIn
    property real remaining: 1
    property bool heightAnimated: false

    readonly property bool critical: urgency === NotificationUrgency.Critical
    readonly property bool hovered: surface.hovered || hover.hovered || actionClusterHover.hovered
    readonly property bool expandable: measure.lineCount > 2 || iconIsImage
    readonly property bool hasProgress: progress >= 0
    readonly property bool distinctApp: appName !== "" && summary !== "" && appName.toLowerCase() !== summary.toLowerCase()
    readonly property var visibleActions: (actions || []).filter(a => a && a.identifier !== "default").slice(0, 3)

    signal activated
    signal actionInvoked(var action)
    signal closeRequested
    signal swipedAway
    signal expired
    signal dismissFinished
    signal copyRequested
    signal muteToggled
    signal dismissAppRequested

    function triggerClose() {
        if (closing)
            return;
        if (slideIn) {
            closing = true;
            exitTimer.restart();
        } else {
            closeRequested();
        }
    }
    function triggerExpire() {
        if (closing)
            return;
        if (slideIn) {
            closing = true;
            exitTimer.restart();
        } else {
            expired();
        }
    }

    implicitWidth: 360
    implicitHeight: surface.implicitHeight

    Component.onCompleted: {
        if (slideIn)
            Qt.callLater(() => card.shown = true);
        if (slideIn && critical)
            shakeDelay.start();
    }
    Timer {
        id: shakeDelay
        interval: 380
        onTriggered: shake.start()
    }
    SequentialAnimation {
        id: shake
        NumberAnimation { target: card; property: "shakeX"; to: 9; duration: 55 }
        NumberAnimation { target: card; property: "shakeX"; to: -9; duration: 90 }
        NumberAnimation { target: card; property: "shakeX"; to: 6; duration: 80 }
        NumberAnimation { target: card; property: "shakeX"; to: -6; duration: 70 }
        NumberAnimation { target: card; property: "shakeX"; to: 3; duration: 60 }
        NumberAnimation { target: card; property: "shakeX"; to: 0; duration: 60 }
    }
    Timer {
        running: true
        interval: Motion.short4
        onTriggered: card.heightAnimated = true
    }
    Timer {
        id: exitTimer
        interval: Motion.short4
        onTriggered: {
            card.dismissFinished();
            card.closeRequested();
        }
    }

    NumberAnimation on remaining {
        from: 1
        to: 0
        duration: Math.max(1, card.timeoutMs)
        running: card.timeoutMs > 0 && !card.closing && card.shown
        paused: running && (card.hovered || card.expanded || card.menuOpen)
        onFinished: card.triggerExpire()
    }

    // popups: slide in from off the left screen edge and exit back to the left so stacked cards never cross each other
    readonly property real offLeft: -(width + 48)
    opacity: shown && !closing ? 1 : 0
    Behavior on opacity { Fade { speed: card.closing ? "fast" : "default" } }
    SpringValue {
        id: slideX
        target: !card.slideIn ? 0 : (card.closing || !card.shown ? card.offLeft : 0)
        stiffness: card.closing ? 1400 : 700
        ratio: 0.9
    }
    transform: Translate { x: slideX.value + card.shakeX }

    HoverHandler { id: hover }

    // the shadow rides and fades with the surface's swipe instead of staying behind
    Item {
        anchors.fill: surface
        opacity: surface.opacity
        transform: Translate { x: card.swipeOffset }
        Elevation {
            anchors.fill: parent
            // the surface's corners are per-corner (all outer ones on a popup); a uniform `radius` here left
            // the shadow's square corners poking out past them
            radius: card.isPopup ? surface.topLeftRadius : surface.radius
            level: card.isPopup ? (card.hovered ? 4 : 3) : 0
        }
    }

    Clickable {
        id: surface
        width: parent.width
        // notification_2025_min_height 72; single 100 Hz SpringValue drives all height changes (expand, image, menu)
        readonly property real targetHeight: card.compact ? 36 : Math.max(72, content.y + content.implicitHeight + 16)
        SpringValue {
            id: heightSpring
            target: surface.targetHeight
            instant: !card.heightAnimated
            stiffness: 950
            ratio: 0.92
            epsilon: 0.5
        }
        implicitHeight: Math.max(36, heightSpring.value)
        clip: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        color: Colors.surface_container_high
        contentColor: Colors.on_surface
        restRadius: Motion.shapeExtraSmall
        pressedRadius: Motion.shapeExtraSmall
        // standalone heads-up popups use 28 (shapeExtraLarge); history cards inside the 28 px shade nest one step down to 20
        readonly property real outerRadius: card.isPopup
            ? (pressed ? Motion.shapeLarge : Motion.shapeExtraLarge)
            : (pressed ? Motion.shapeMedium : Motion.shapeLargeIncreased)
        SpringValue { id: topRadS; target: card.joinedTop ? 0 : card.isPopup || card.first ? surface.outerRadius : surface.radius; stiffness: 380; ratio: 0.8; epsilon: 0.1 }
        SpringValue { id: botRadS; target: card.joinedBottom ? 0 : card.isPopup || card.last ? surface.outerRadius : surface.radius; stiffness: 380; ratio: 0.8; epsilon: 0.1 }
        topLeftRadius: Math.max(0, topRadS.value)
        topRightRadius: topLeftRadius
        bottomLeftRadius: Math.max(0, botRadS.value)
        bottomRightRadius: bottomLeftRadius
        opacity: Math.max(0, Math.min(1, card.appear * 1.6)) * (1 - card.swipeProgress)
        scale: 0.9 + 0.1 * card.appear
        transform: Translate { x: card.swipeOffset; y: (1 - card.appear) * 18 }
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                if (!card.compact && !card.closing)
                    card.menuOpen = !card.menuOpen;
            } else if (!card.closing) {
                if (card.menuOpen)
                    card.menuOpen = false;
                else
                    card.activated();
            }
        }

        // Desktop-native M3E card: 40 icon circle 16 in, content from 72, clear app/time metadata,
        // hover-revealed quick actions (more_vert + close) beside the expand pill, progress bar,
        // expandable rich image preview, and subtle bottom timeout bar on popups.

        NotifIcon {
            x: 16
            y: 16
            opacity: card.compact ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            appName: card.appName
            iconSource: card.iconSource
            iconIsImage: card.iconIsImage
            appIcon: card.appIcon
            critical: card.critical
        }

        // right icon thumbnail (collapsed state only; expands into a full-width preview inside content)
        ClippingRectangle {
            id: rightIcon
            visible: opacity > 0
            opacity: card.iconIsImage && !card.compact && !card.expanded ? 1 : 0
            Behavior on opacity { Fade {} }
            anchors.right: parent.right
            anchors.rightMargin: 12 + (card.expandable ? 30 : 0) + 8
            y: 14
            width: 44
            height: 44
            radius: Motion.shapeSmall
            color: Colors.surface_container_highest
            Image {
                anchors.fill: parent
                source: card.iconIsImage ? card.iconSource : ""
                sourceSize: Qt.size(88, 88)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade {} }
            }
        }

        // top-right desktop action cluster: hover-revealed overflow + close pill beside the always-ready expand pill.
        // Anchored right with a tonal backdrop on hover so nothing shifts layout on mouse hover.
        Item {
            id: actionCluster
            visible: !card.compact
            anchors.right: parent.right
            anchors.rightMargin: 10
            y: 10
            z: 2
            width: actionRow.implicitWidth + 8
            height: 30

            HoverHandler { id: actionClusterHover }

            Rectangle {
                anchors.fill: parent
                radius: Motion.shapeFull
                color: Colors.surface_container_highest
                opacity: (card.hovered || card.menuOpen) ? 0.96 : 0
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
                    style: card.menuOpen ? "tonal" : "standard"
                    checkable: true
                    checked: card.menuOpen
                    opacity: (card.hovered || card.menuOpen) ? 1 : 0
                    enabled: opacity > 0.1
                    SpringValue { id: moreS; target: (card.hovered || card.menuOpen) ? 1 : 0.85; stiffness: 800; ratio: 0.6; epsilon: 0.002 }
                    scale: moreS.value
                    Behavior on opacity { Fade { speed: "fast" } }
                    onClicked: card.menuOpen = !card.menuOpen
                    Tooltip { text: "More actions" }
                }

                IconButton {
                    id: expandBtn
                    visible: card.expandable
                    size: "xs"
                    widthMode: "narrow"
                    icon: "expand_more"
                    iconSize: 16
                    iconRotation: card.expanded ? 180 : 0
                    implicitWidth: 26
                    implicitHeight: 26
                    style: card.hovered || card.menuOpen ? "standard" : "outlined"
                    onClicked: card.expanded = !card.expanded
                    Tooltip { text: card.expanded ? "Collapse" : "Expand" }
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
                    opacity: (card.hovered || card.menuOpen) ? 1 : 0
                    enabled: opacity > 0.1
                    SpringValue { id: closeS; target: (card.hovered || card.menuOpen) ? 1 : 0.85; stiffness: 800; ratio: 0.6; epsilon: 0.002 }
                    scale: closeS.value
                    Behavior on opacity { Fade { speed: "fast" } }
                    onClicked: card.triggerClose()
                    Tooltip { text: card.isPopup ? "Hide" : "Dismiss" }
                }
            }
        }

        // invisible copy used to decide whether the body can expand
        Text {
            id: measure
            visible: false
            width: bodyText.width
            text: card.body
            font: bodyText.font
            wrapMode: Text.Wrap
        }

        ColumnLayout {
            id: content
            x: 72
            y: card.compact ? 8 : 14
            width: parent.width - x - (card.compact ? 16 : (card.iconIsImage && !card.expanded ? (12 + (card.expandable ? 30 : 0) + 8 + 44 + 12) : 48))
            spacing: 2

            // desktop eyebrow: appName · timeText · progress% (shown when summary differs from appName)
            RowLayout {
                Layout.fillWidth: true
                visible: !card.compact && card.distinctApp
                spacing: 4
                StyledText {
                    Layout.fillWidth: true
                    role: "labelSmall"
                    color: card.critical ? Colors.error : Colors.on_surface_variant
                    elide: Text.ElideRight
                    text: card.appName + (card.timeText ? " · " + card.timeText : "")
                }
                StyledText {
                    visible: card.hasProgress
                    role: "labelSmall"
                    color: card.critical ? Colors.error : Colors.primary
                    text: card.progress + "%"
                }
            }

            // title line (when no distinct eyebrow, carries timeText & progress% here)
            RowLayout {
                Layout.fillWidth: true
                Layout.minimumHeight: 20
                spacing: 4
                StyledText {
                    Layout.fillWidth: !card.compact
                    Layout.maximumWidth: card.compact ? content.width * 0.6 : Number.POSITIVE_INFINITY
                    role: "titleSmall"
                    color: Colors.on_surface
                    elide: Text.ElideRight
                    text: card.summary || card.appName
                }
                StyledText {
                    id: timeLine
                    Layout.fillWidth: card.compact
                    visible: card.compact || !card.distinctApp
                    role: card.compact ? "bodyMedium" : "bodySmall"
                    color: card.critical ? Colors.error : Colors.on_surface_variant
                    elide: Text.ElideRight
                    text: card.compact ? (card.body ? " · " + card.body.replace(/\s+/g, " ") : "")
                        : (card.timeText ? " · " + card.timeText : "") + (card.hasProgress ? " · " + card.progress + "%" : "")
                }
            }

            StyledText {
                id: bodyText
                Layout.fillWidth: true
                visible: card.body !== "" && !card.compact
                role: "bodyMedium"
                color: Colors.on_surface_variant
                wrapMode: Text.Wrap
                maximumLineCount: card.expanded ? 12 : 2
                elide: Text.ElideRight
                text: card.body
            }

            // D-Bus value-hint progress bar (downloads, builds, transfers)
            WavyProgress {
                Layout.fillWidth: true
                Layout.topMargin: 6
                visible: card.hasProgress && !card.compact
                value: card.progress / 100
                thickness: 4
                amplitude: card.progress > 0 && card.progress < 100 ? 2 : 0
                waving: card.progress > 0 && card.progress < 100 && !card.critical
                activeColor: card.critical ? Colors.error : Colors.primary
                trackColor: Colors.surface_container_highest
            }

            // rich expanded image preview (target height snaps; surface's 100 Hz heightSpring animates the card)
            Item {
                id: expandedPreview
                readonly property bool open: card.iconIsImage && card.expanded && !card.compact
                Layout.fillWidth: true
                Layout.topMargin: open ? 8 : 0
                Layout.preferredHeight: open ? 164 : 0
                implicitHeight: open ? 164 : 0
                opacity: open ? 1 : 0
                visible: open || opacity > 0.01
                clip: true
                Behavior on opacity { Fade { speed: "fast" } }

                ClippingRectangle {
                    width: parent.width
                    height: 164
                    radius: Motion.shapeMedium
                    color: Colors.surface_container_highest
                    Image {
                        anchors.fill: parent
                        source: card.iconIsImage && expandedPreview.visible ? card.iconSource : ""
                        sourceSize: Qt.size(640, 360)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                Layout.topMargin: 6
                visible: card.visibleActions.length > 0 && !card.compact
                spacing: 8
                Repeater {
                    model: card.visibleActions
                    delegate: Button {
                        required property var modelData
                        size: "xs"
                        style: "tonal"
                        text: modelData.text
                        onClicked: {
                            card.actionInvoked(modelData);
                            card.triggerClose();
                        }
                    }
                }
            }

            // inline M3E overflow / context menu (target height snaps; surface's 100 Hz heightSpring animates the card)
            Item {
                id: contextMenuWrap
                readonly property bool open: card.menuOpen && !card.compact
                Layout.fillWidth: true
                Layout.topMargin: open ? 8 : 0
                Layout.preferredHeight: open ? contextMenu.implicitHeight : 0
                implicitHeight: open ? contextMenu.implicitHeight : 0
                opacity: open ? 1 : 0
                visible: open || opacity > 0.01
                clip: true
                Behavior on opacity { Fade { speed: "fast" } }

                MenuGroup {
                    id: contextMenu
                    width: parent.width
                    position: "only"
                    containerColor: Colors.surface_container_highest

                    MenuItem {
                        width: parent.width
                        grouped: true
                        position: card.appName !== "" ? "first" : "only"
                        icon: "content_copy"
                        text: "Copy text"
                        onClicked: {
                            card.copyRequested();
                            card.menuOpen = false;
                        }
                    }
                    MenuItem {
                        width: parent.width
                        visible: card.appName !== ""
                        grouped: true
                        position: "middle"
                        icon: card.appMuted ? "notifications" : "notifications_off"
                        text: (card.appMuted ? "Unmute " : "Mute ") + card.appName
                        onClicked: {
                            card.muteToggled();
                            card.menuOpen = false;
                        }
                    }
                    MenuItem {
                        width: parent.width
                        visible: card.appName !== ""
                        grouped: true
                        position: "last"
                        tone: "error"
                        icon: "clear_all"
                        text: "Dismiss all from " + card.appName
                        onClicked: {
                            card.dismissAppRequested();
                            card.menuOpen = false;
                        }
                    }
                }
            }
        }

        // subtle inset pill timeout bar inside the straight bottom edge (clear of the 28 px corner curves)
        Rectangle {
            visible: card.isPopup && card.timeoutMs > 0 && !card.closing
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 28
            anchors.rightMargin: 28
            anchors.bottomMargin: 5
            height: 3
            radius: 1.5
            color: Qt.alpha(Colors.on_surface, 0.08)

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.width * card.remaining
                radius: parent.radius
                color: Qt.alpha(card.critical ? Colors.error : Colors.primary, (card.hovered || card.expanded || card.menuOpen) ? 0.65 : 0.42)
                Behavior on color { ColorFade {} }
            }
        }
    }

    NotifSwipe {
        id: swipe
        area: surface
        enabled: card.swipeEnabled
        onDismissed: card.isPopup ? card.swipedAway() : card.closeRequested()
    }
}
