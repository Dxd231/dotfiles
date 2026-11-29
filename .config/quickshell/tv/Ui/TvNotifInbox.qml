import QtQuick
import qs
import qs.Components
import qs.Services

// M3: Right-side M3E Notification Inbox sheet (TvState.sheet === "notifs").
// Matches TvQuick geometry, connected-group card corners, and crisp textOnAccentContainer contrast.
Item {
    id: root
    anchors.fill: parent
    readonly property bool open: TvState.sheet === "notifs"

    // focusIndex: -1 = Clear all pill (when items > 0), 0..N-1 = notification cards
    property int focusIndex: 0

    onOpenChanged: {
        if (open) {
            focusIndex = 0;
            TvNotifs.markRead();
        }
    }

    Connections {
        target: TvState
        function onNotifsKey(name) {
            const n = TvNotifs.items.length;
            if (n === 0) {
                if (name === "ok") TvState.closeSheet();
                return;
            }
            if (name === "down") {
                root.focusIndex = Math.min(n - 1, root.focusIndex + 1);
                TvState.playCue("move");
            } else if (name === "up") {
                root.focusIndex = Math.max(-1, root.focusIndex - 1);
                TvState.playCue("move");
            } else if (name === "ok") {
                if (root.focusIndex < 0) {
                    TvNotifs.clearAll();
                    TvState.playCue("select");
                } else if (root.focusIndex < n) {
                    const it = TvNotifs.items[root.focusIndex];
                    if (it) TvNotifs.invoke(it.id);
                    TvState.playCue("select");
                    TvState.closeSheet();
                }
            } else if (name === "right" && root.focusIndex >= 0 && root.focusIndex < n) {
                const it = TvNotifs.items[root.focusIndex];
                if (it) TvNotifs.dismiss(it.id);
                root.focusIndex = Math.min(Math.max(0, TvNotifs.items.length - 1), root.focusIndex);
                TvState.playCue("back");
            }
        }
    }

    SpringValue {
        id: showK
        target: root.open ? 1 : 0
        stiffness: root.open ? 380 : 620
        ratio: 0.86
        epsilon: 0.002
    }

    opacity: showK.value
    visible: showK.value > 0.002
    enabled: open

    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colors.scrim, 0.50 * showK.value)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: TvState.closeSheet()
        }
    }

    Elevation {
        anchors.fill: sheet
        radius: sheet.radius
        level: 3
        transform: Translate { x: (1 - showK.value) * 140 }
    }

    Rectangle {
        id: sheet
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.margins: 28
        width: 540
        radius: Motion.shapeExtraLargeIncreased
        color: Colors.surface_container
        transform: Translate { x: (1 - showK.value) * 140 }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => { if (mouse.button === Qt.RightButton) TvState.closeSheet(); }
            onWheel: wheel => {
                TvState.keysDrive();
                if (wheel.angleDelta.y > 0) TvState.sheetKey("up");
                else if (wheel.angleDelta.y < 0) TvState.sheetKey("down");
            }
        }

        // Header
        Item {
            id: hdr
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 28
            height: 48

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Icon {
                    name: "notifications"
                    size: 28
                    color: TvState.accent
                    anchors.verticalCenter: parent.verticalCenter
                }
                StyledText {
                    role: "headlineSmall"
                    preset: "editorial"
                    emphasized: true
                    color: Colors.on_surface
                    text: "Notifications"
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // Quiet tonal Clear all pill (never shouts louder than content!)
            Rectangle {
                visible: TvNotifs.items.length > 0
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 40
                width: clearRow.implicitWidth + 28
                radius: height / 2
                color: root.focusIndex === -1 ? TvState.accentContainer : Colors.surface_container_high
                Behavior on color { ColorFade {} }

                Row {
                    id: clearRow
                    anchors.centerIn: parent
                    spacing: 8
                    Icon {
                        name: "delete"
                        size: 18
                        color: root.focusIndex === -1 ? TvState.textOnAccentContainer : Colors.on_surface_variant
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    StyledText {
                        role: "labelLarge"
                        emphasized: root.focusIndex === -1
                        color: root.focusIndex === -1 ? TvState.textOnAccentContainer : Colors.on_surface
                        text: "Clear all"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                StateLayer {
                    tint: root.focusIndex === -1 ? TvState.textOnAccentContainer : Colors.on_surface
                    hovered: clrH.hovered
                    radius: parent.radius
                }
                HoverHandler { id: clrH; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    gesturePolicy: TapHandler.WithinBounds
                    onTapped: TvNotifs.clearAll()
                }
            }
        }

        // Empty state
        Column {
            anchors.centerIn: parent
            spacing: 16
            visible: TvNotifs.items.length === 0

            ShapeBadge {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 80; height: 80
                shapeRest: "ghostish"
                calmRest: false
                color: Colors.surface_container_high
                Icon {
                    anchors.centerIn: parent
                    name: "notifications"
                    size: 34
                    color: Colors.on_surface_variant
                }
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "titleLarge"
                preset: "editorial"
                emphasized: true
                color: Colors.on_surface
                text: "All caught up"
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "bodyMedium"
                color: Colors.on_surface_variant
                text: "Desktop alerts arrive here while in TV mode"
            }
        }

        // Connected-group Notification List (matches TvQuick expressive rows!)
        ListView {
            id: list
            anchors.top: hdr.bottom
            anchors.bottom: footer.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 20
            anchors.leftMargin: 24
            anchors.rightMargin: 24
            anchors.bottomMargin: 16
            clip: true
            spacing: 4
            model: TvNotifs.items
            currentIndex: root.focusIndex >= 0 ? root.focusIndex : -1

            onCurrentIndexChanged: {
                if (!TvState.pointerMode && currentIndex >= 0)
                    positionViewAtIndex(currentIndex, ListView.Contain);
            }

            delegate: Item {
                id: card
                required property var modelData
                required property int index
                readonly property bool focused: root.focusIndex === index
                readonly property bool first: index === 0
                readonly property bool last: index === TvNotifs.items.length - 1
                width: list.width
                height: Math.max(92, row.implicitHeight + 28)

                SpringValue {
                    id: rc
                    target: card.focused ? 1 : 0
                    stiffness: 800
                    ratio: 0.8
                    epsilon: 0.002
                }
                readonly property real _in: Motion.shapeExtraSmall + (Motion.shapeLarge - Motion.shapeExtraSmall) * rc.value

                Rectangle {
                    anchors.fill: parent
                    topLeftRadius: card.first ? Motion.shapeLarge : card._in
                    topRightRadius: card.first ? Motion.shapeLarge : card._in
                    bottomLeftRadius: card.last ? Motion.shapeLarge : card._in
                    bottomRightRadius: card.last ? Motion.shapeLarge : card._in
                    color: card.focused ? TvState.accentContainer : Colors.surface_container_high
                    Behavior on color { ColorFade {} }

                    Row {
                        id: row
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 16
                        anchors.rightMargin: 14
                        spacing: 14

                        TvShapeArt {
                            width: 48; height: 48
                            anchors.verticalCenter: parent.verticalCenter
                            restShape: card.modelData.hasImage ? "circle" : "cookie9"
                            focusShape: "cookie9"
                            active: card.focused
                            source: card.modelData.image || ""
                            glyph: "notifications"
                            sourceSize: 96
                        }

                        Column {
                            width: parent.width - 48 - 38 - 28
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            Row {
                                width: parent.width
                                spacing: 8
                                StyledText {
                                    role: "labelMedium"
                                    preset: "eyebrow"
                                    emphasized: true
                                    color: card.focused ? Qt.alpha(TvState.textOnAccentContainer, 0.86) : TvState.accent
                                    text: card.modelData.app || "System"
                                }
                                StyledText {
                                    role: "labelMedium"
                                    color: card.focused ? Qt.alpha(TvState.textOnAccentContainer, 0.72) : Colors.on_surface_variant
                                    text: "· " + TvNotifs.ago(card.modelData.at)
                                }
                            }
                            StyledText {
                                width: parent.width
                                role: "titleMedium"
                                emphasized: true
                                color: card.focused ? TvState.textOnAccentContainer : Colors.on_surface
                                text: card.modelData.title || ""
                                elide: Text.ElideRight
                                visible: text !== ""
                            }
                            StyledText {
                                width: parent.width
                                role: "bodyMedium"
                                color: card.focused ? Qt.alpha(TvState.textOnAccentContainer, 0.86) : Colors.on_surface_variant
                                text: card.modelData.body || ""
                                maximumLineCount: 2
                                wrapMode: Text.WordWrap
                                elide: Text.ElideRight
                                visible: text !== ""
                            }
                        }

                        Rectangle {
                            width: 38; height: 38
                            radius: height / 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: Qt.alpha(card.focused ? TvState.textOnAccentContainer : Colors.on_surface, dismissHover.hovered ? 0.18 : 0.08)
                            Icon {
                                anchors.centerIn: parent
                                name: "close"
                                size: 20
                                color: card.focused ? TvState.textOnAccentContainer : Colors.on_surface_variant
                            }
                            HoverHandler { id: dismissHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                onTapped: TvNotifs.dismiss(card.modelData.id)
                            }
                        }
                    }

                    StateLayer {
                        tint: card.focused ? TvState.textOnAccentContainer : Colors.on_surface
                        hovered: cardHover.hovered
                        radius: Motion.shapeLarge
                    }
                }

                HoverHandler {
                    id: cardHover
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: if (hovered && TvState.pointerMode) root.focusIndex = card.index
                }
                TapHandler {
                    gesturePolicy: TapHandler.WithinBounds
                    onTapped: {
                        TvNotifs.invoke(card.modelData.id);
                        TvState.closeSheet();
                    }
                }
            }
        }

        // M3E KeyCap hint footer (matches TvStage)
        Row {
            id: footer
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 22
            spacing: 18
            visible: TvNotifs.items.length > 0
            Row { spacing: 6; KeyCap { text: "OK"; anchors.verticalCenter: parent.verticalCenter } StyledText { role: "labelMedium"; color: Colors.on_surface_variant; text: "Open"; anchors.verticalCenter: parent.verticalCenter } }
            Row { spacing: 6; KeyCap { text: "→"; anchors.verticalCenter: parent.verticalCenter } StyledText { role: "labelMedium"; color: Colors.on_surface_variant; text: "Dismiss"; anchors.verticalCenter: parent.verticalCenter } }
            Row { spacing: 6; KeyCap { text: "Esc"; anchors.verticalCenter: parent.verticalCenter } StyledText { role: "labelMedium"; color: Colors.on_surface_variant; text: "Close"; anchors.verticalCenter: parent.verticalCenter } }
        }
    }
}
