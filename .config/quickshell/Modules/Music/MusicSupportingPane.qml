pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Modules
import qs.Services

// M3 Expressive Supporting Pane (360 px collapsible right pane, Phase U3):
//   - Top: Connected `Lyrics | Queue` switcher + collapse button
//   - Lyrics tab: Reuses Modules/LyricViewer bound to the live SPEC_2025 cover palette (`pal`)
//   - Queue tab : Unified mixed Spotify + YouTube Music queue with M3E connected row geometry
//                 (16 px outer / 4 px inner -> 12 px hover -> 16 px playing), source badge,
//                 reorder/remove controls, Clear, and cross-source "Start Radio" action.
Item {
    id: pane

    required property QtObject pal
    property bool syncBarOpen: false

    // ---- Top Header: Connected Lyrics | Queue Switcher ----
    Item {
        id: header
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: 56

        Row {
            anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 2

            ConnectedButton {
                position: "first"
                icon: "lyrics"
                text: "Lyrics"
                showCheck: false
                iconFilled: Music.supportingTab === "lyrics"
                selected: Music.supportingTab === "lyrics"
                color: selected ? pane.pal.secondary : pane.pal.surface_container_high
                contentColor: selected ? pane.pal.on_secondary : pane.pal.on_surface_variant
                onClicked: Music.supportingTab = "lyrics"
            }

            ConnectedButton {
                position: "last"
                icon: "queue_music"
                text: Music.queue.length > 0 ? ("Queue · " + Music.queue.length) : "Queue"
                showCheck: false
                iconFilled: Music.supportingTab === "queue"
                selected: Music.supportingTab === "queue"
                color: selected ? pane.pal.secondary : pane.pal.surface_container_high
                contentColor: selected ? pane.pal.on_secondary : pane.pal.on_surface_variant
                onClicked: Music.supportingTab = "queue"
            }
        }

        Row {
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 2

            IconButton {
                readonly property bool hasOffset: Math.abs(Lyrics.timingOffset) >= 0.05
                visible: Music.supportingTab === "lyrics" && Lyrics.synced && Lyrics.hasLyrics
                size: "xs"
                checkable: true
                checked: pane.syncBarOpen || hasOffset
                style: checked ? "tonal" : "standard"
                icon: "tune"
                color: hasOffset ? pane.pal.primary_container : pane.pal.secondary_container
                contentColor: hasOffset
                    ? pane.pal.on_primary_container
                    : checked ? pane.pal.on_secondary_container : pane.pal.on_surface_variant
                onClicked: pane.syncBarOpen = !pane.syncBarOpen
                Tooltip {
                    text: Math.abs(Lyrics.timingOffset) >= 0.05
                        ? ("Lyrics sync (" + (Lyrics.timingOffset > 0 ? "+" : "") + Lyrics.timingOffset.toFixed(1) + "s)")
                        : "Adjust lyrics sync"
                    below: true
                }
            }

            IconButton {
                size: "xs"
                icon: "chevron_right"
                contentColor: pane.pal.on_surface_variant
                onClicked: Music.supportingPaneOpen = false
                Tooltip { text: "Hide panel"; keys: "]"; below: true }
            }
        }
    }

    // Directional horizontal spring between Lyrics (0) and Queue (1)
    SpringValue {
        id: tabT
        target: Music.supportingTab === "queue" ? 1 : 0
        stiffness: 380
        ratio: 0.82
        epsilon: 0.004
        Component.onCompleted: value = target
    }

    // ---- Tab 1: Synced Lyrics (Modules/LyricViewer) ----
    LyricViewer {
        id: lyricsTab
        anchors {
            top: header.bottom
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        opacity: Math.max(0, 1 - tabT.value * 1.15)
        visible: opacity > 0.01
        enabled: Music.supportingTab === "lyrics"
        transform: Translate { x: -tabT.value * 28 }
        lineRole: "titleLarge"
        externalSyncToggle: true
        syncBarOpen: pane.syncBarOpen
        textColor: pane.pal.on_surface
        accent: pane.pal.primary
        track: pane.pal.secondary_container
        container: pane.pal.secondary_container
        textOnContainer: pane.pal.on_secondary_container
        textOnAccent: pane.pal.on_primary
    }

    // ---- Tab 2: Unified Mixed Queue ----
    Item {
        id: queueTab
        anchors {
            top: header.bottom
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        opacity: Math.max(0, (tabT.value - 0.08) / 0.92)
        visible: opacity > 0.01
        enabled: Music.supportingTab === "queue"
        transform: Translate { x: (1 - tabT.value) * 28 }

        // Queue Action Bar: Start Radio + Clear
        Item {
            id: queueBar
            anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 16; rightMargin: 16 }
            height: 44

            Clickable {
                id: radioBtn
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                height: 36
                width: radioRow.implicitWidth + 24
                enabled: Music.hasTrack && !Music.radioLoading
                restRadius: height / 2
                pressedRadius: Motion.shapeMedium
                color: enabled ? pane.pal.tertiary_container : Qt.alpha(pane.pal.on_surface, Motion.disabledContainer)
                contentColor: enabled ? pane.pal.on_tertiary_container : Qt.alpha(pane.pal.on_surface, Motion.disabledContent)
                onClicked: Music.startRadio()

                Row {
                    id: radioRow
                    anchors.centerIn: parent
                    spacing: 6
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: Music.radioLoading ? "sync" : "radio"
                        size: 18
                        color: radioBtn.contentColor
                        fadeColor: false
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Music.radioLoading ? "Starting radio..." : "Start Radio"
                        role: "labelLarge"
                        emphasized: true
                        color: radioBtn.contentColor
                    }
                }
            }

            // Autoplay toggle: similar songs join the queue when its last one starts (anchored to the
            // clear button, which keeps its place while hidden, so this never shifts)
            IconButton {
                id: autoplayBtn
                anchors { right: clearBtn.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                size: "xs"
                style: "tonal"
                checkable: true
                checked: Music.autoplay
                icon: "all_inclusive"
                color: Music.autoplay ? pane.pal.secondary : pane.pal.secondary_container
                contentColor: Music.autoplay ? pane.pal.on_secondary : pane.pal.on_secondary_container
                onClicked: Music.setAutoplay(!Music.autoplay)
                Tooltip { text: Music.autoplay ? "Autoplay on" : "Autoplay off"; below: true }
            }

            SpringValue {
                id: clearBtnT
                target: Music.queue.length > 1 ? 1.0 : 0.0
                stiffness: 620
                ratio: 0.78
                epsilon: 0.005
                Component.onCompleted: value = target
            }
            IconButton {
                id: clearBtn
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                opacity: clearBtnT.value
                scale: 0.75 + clearBtnT.value * 0.25
                visible: clearBtnT.value > 0.01
                enabled: Music.queue.length > 1
                size: "xs"
                icon: "delete_sweep"
                contentColor: pane.pal.on_surface_variant
                onClicked: Music.clearQueue()
                Tooltip { text: "Clear upcoming"; below: true }
            }
        }

        SpringValue {
            id: queueHasT
            target: Music.queue.length > 0 ? 1.0 : 0.0
            stiffness: 420
            ratio: 0.82
            epsilon: 0.004
            Component.onCompleted: value = target
        }

        // Empty Queue State (M3E ghostish ShapeIcon)
        Column {
            anchors.centerIn: parent
            opacity: 1.0 - queueHasT.value
            visible: opacity > 0.01
            transform: Translate { y: queueHasT.value * 10 }
            spacing: 12
            width: parent.width - 48

            ShapeIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 68
                height: 68
                shape: "ghostish"
                color: pane.pal.surface_container_highest
                icon: "queue_music"
                iconSize: 28
                iconColor: pane.pal.on_surface_variant
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Queue is empty"
                role: "titleMedium"
                preset: "editorial"
                emphasized: true
                color: pane.pal.on_surface
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: "Play a song, add tracks from Spotify or YT Music, or start a radio mix."
                role: "bodySmall"
                color: pane.pal.on_surface_variant
            }
        }

        // Expressive Connected Queue ListView
        ListView {
            id: queueList
            anchors {
                top: queueBar.bottom
                topMargin: 6
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                leftMargin: 12
                rightMargin: 12
                bottomMargin: 12
            }
            opacity: queueHasT.value
            visible: opacity > 0.01
            enabled: Music.queue.length > 0
            clip: true
            spacing: 2
            model: Music.queue

            delegate: Item {
                id: rowRoot
                required property var modelData
                required property int index

                readonly property bool isCurrent: index === Music.queueIndex
                readonly property bool isPast: Music.queueIndex >= 0 && index < Music.queueIndex
                readonly property bool isFirst: index === 0
                readonly property bool isLast: index === queueList.count - 1
                readonly property bool isYtm: modelData && modelData.source === "ytmusic"
                readonly property bool hovered: rowHover.containsMouse || upBtn.hovered || downBtn.hovered || rmBtn.hovered

                width: queueList.width
                height: 60

                // M3E connected row corners: 16 px outer, 4 px inner -> 12 px hover -> 16 px active
                readonly property real topR: isCurrent ? Motion.shapeLarge : hovered ? Motion.shapeMedium : isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                readonly property real botR: isCurrent ? Motion.shapeLarge : hovered ? Motion.shapeMedium : isLast ? Motion.shapeLarge : Motion.shapeExtraSmall

                SpringValue { id: topRS; target: rowRoot.topR; stiffness: 800; ratio: 0.65; epsilon: 0.1; Component.onCompleted: value = target }
                SpringValue { id: botRS; target: rowRoot.botR; stiffness: 800; ratio: 0.65; epsilon: 0.1; Component.onCompleted: value = target }

                Rectangle {
                    id: card
                    anchors.fill: parent
                    topLeftRadius: Math.max(0, topRS.value)
                    topRightRadius: Math.max(0, topRS.value)
                    bottomLeftRadius: Math.max(0, botRS.value)
                    bottomRightRadius: Math.max(0, botRS.value)
                    color: rowRoot.isCurrent
                        ? pane.pal.primary_container
                        : rowRoot.hovered
                            ? pane.pal.surface_container_highest
                            : pane.pal.surface_container_high
                    opacity: rowRoot.isPast ? 0.58 : 1.0
                    Behavior on color { ColorFade {} }
                    Behavior on opacity { Fade {} }

                    MouseArea {
                        id: rowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Music.jumpToQueue(rowRoot.index)
                    }

                    // Cover thumbnail (40 x 40)
                    Item {
                        id: thumb
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        width: 40
                        height: 40

                        Rectangle {
                            anchors.fill: parent
                            visible: !rowRoot.modelData || !rowRoot.modelData.cover
                            radius: rowRoot.isCurrent ? height / 2 : Motion.shapeSmall
                            color: pane.pal.surface_container
                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 18
                                color: rowRoot.isCurrent ? pane.pal.on_primary_container : pane.pal.on_surface_variant
                            }
                        }

                        ShapeMask {
                            anchors.fill: parent
                            visible: !!rowRoot.modelData && !!rowRoot.modelData.cover
                            source: rowRoot.modelData ? (rowRoot.modelData.cover || "") : ""
                            sourceWidth: 96
                            shape: "square"
                            activeShape: "circle"
                            active: rowRoot.isCurrent
                            placeholder: pane.pal.surface_container
                        }
                    }

                    // Title + Artist + Source (never shifts layout on hover)
                    Column {
                        anchors {
                            left: thumb.right
                            leftMargin: 10
                            right: parent.right
                            rightMargin: 12
                            verticalCenter: parent.verticalCenter
                        }
                        spacing: 2

                        StyledText {
                            width: parent.width
                            text: rowRoot.modelData ? (rowRoot.modelData.title || "Untitled") : ""
                            role: "titleSmall"
                            emphasized: rowRoot.isCurrent
                            color: rowRoot.isCurrent ? pane.pal.on_primary_container : pane.pal.on_surface
                            elide: Text.ElideRight
                        }

                        StyledText {
                            width: parent.width
                            text: {
                                const a = rowRoot.modelData ? (rowRoot.modelData.artist || "") : "";
                                const s = rowRoot.isYtm ? "YT Music" : "Spotify";
                                return a ? (a + " · " + s) : s;
                            }
                            role: "bodySmall"
                            color: rowRoot.isCurrent ? pane.pal.on_primary_container : pane.pal.on_surface_variant
                            elide: Text.ElideRight
                        }
                    }

                    // Hover trailing controls (fade + 100 Hz spring scale over matching card backing; zero text reflow)
                    Rectangle {
                        id: rowActionsBg
                        SpringValue {
                            id: actScale
                            target: rowRoot.hovered ? 1 : 0.92
                            stiffness: 800
                            ratio: 0.65
                            epsilon: 0.004
                            Component.onCompleted: value = target
                        }
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        width: rowActions.implicitWidth + 6
                        height: 36
                        radius: height / 2
                        color: card.color
                        opacity: rowRoot.hovered ? 1 : 0
                        scale: actScale.value
                        visible: opacity > 0.01
                        enabled: rowRoot.hovered
                        z: 2
                        Behavior on opacity { Fade { speed: "fast" } }

                        Row {
                            id: rowActions
                            anchors.centerIn: parent
                            spacing: 0

                            IconButton {
                                id: upBtn
                                size: "xs"
                                icon: "arrow_upward"
                                visible: rowRoot.index > 0
                                contentColor: rowRoot.isCurrent ? pane.pal.on_primary_container : pane.pal.on_surface_variant
                                onClicked: Music.moveInQueue(rowRoot.index, rowRoot.index - 1)
                                Tooltip { text: "Move up" }
                            }

                            IconButton {
                                id: downBtn
                                size: "xs"
                                icon: "arrow_downward"
                                visible: rowRoot.index < queueList.count - 1
                                contentColor: rowRoot.isCurrent ? pane.pal.on_primary_container : pane.pal.on_surface_variant
                                onClicked: Music.moveInQueue(rowRoot.index, rowRoot.index + 1)
                                Tooltip { text: "Move down" }
                            }

                            IconButton {
                                id: rmBtn
                                size: "xs"
                                icon: "close"
                                contentColor: rowRoot.isCurrent ? pane.pal.on_primary_container : pane.pal.on_surface_variant
                                onClicked: Music.removeFromQueue(rowRoot.index)
                                Tooltip { text: "Remove" }
                            }
                        }
                    }
                }
            }
        }
    }
}
