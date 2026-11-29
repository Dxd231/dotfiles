pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Floating M3E deck switcher popover anchored under the top Deck & Queue Status pill.
// Lists AnkiReview.decks (Kaishi 1.5k is already filtered out by anki_worker.py) with live
// New / Learning / Due counts and full mouse + keyboard navigation (Up/Down/Enter/Esc).
Item {
    id: menu

    property bool open: false
    property var decks: AnkiReview.decks
    property string currentDeck: AnkiReview.deck
    property int focusedIndex: 0

    signal picked(string name)
    signal closeRequested()

    onOpenChanged: {
        if (open) {
            const list = decks || [];
            const idx = list.findIndex(d => d.name === currentDeck);
            focusedIndex = idx >= 0 ? idx : 0;
        }
    }

    function handleKey(ev) {
        if (!open)
            return false;
        const list = decks || [];
        const k = ev.key;
        if (k === Qt.Key_Escape) {
            closeRequested();
            return true;
        }
        if (k === Qt.Key_Down || k === Qt.Key_J) {
            if (list.length > 0)
                focusedIndex = (focusedIndex + 1) % list.length;
            return true;
        }
        if (k === Qt.Key_Up || k === Qt.Key_K) {
            if (list.length > 0)
                focusedIndex = (focusedIndex - 1 + list.length) % list.length;
            return true;
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            if (focusedIndex >= 0 && focusedIndex < list.length)
                picked(list[focusedIndex].name);
            closeRequested();
            return true;
        }
        return false;
    }

    SpringValue {
        id: anim
        target: menu.open ? 1 : 0
        stiffness: menu.open ? 480 : 750
        ratio: menu.open ? 0.78 : 1
        epsilon: 0.002
        Component.onCompleted: value = target
    }

    implicitWidth: 360
    implicitHeight: Math.min(420, outerCol.implicitHeight)
    visible: anim.value > 0.005
    opacity: Math.min(1, anim.value * 1.4)
    scale: 0.94 + 0.06 * anim.value
    transformOrigin: Item.Top
    transform: Translate { y: (1 - anim.value) * -10 }

    // Swallow clicks so they never fall through to the dismiss scrim
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: w => w.accepted = true
    }

    Column {
        id: outerCol
        width: parent.width
        spacing: 2

        // Group 1: Header
        MenuGroup {
            width: parent.width
            position: "first"
            containerColor: Colors.surface_container_low

            Item {
                width: parent.width
                height: 36

                StyledText {
                    x: 16
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelMedium"
                    emphasized: true
                    text: "DECKS"
                    color: Colors.on_surface_variant
                }
                StyledText {
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelSmall"
                    text: (menu.decks || []).length + ((menu.decks || []).length === 1 ? " deck" : " decks")
                    color: Colors.on_surface_variant
                }
            }
        }

        // Group 2: Deck list
        MenuGroup {
            width: parent.width
            position: "last"
            containerColor: Colors.surface_container_low

            Flickable {
                width: parent.width
                height: Math.min(372, col.implicitHeight)
                contentWidth: width
                contentHeight: col.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Column {
                    id: col
                    width: parent.width
                    spacing: 0

                    // Empty state
                    StyledText {
                        visible: (menu.decks || []).length === 0
                        width: parent.width
                        height: 48
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        role: "bodyMedium"
                        text: "No decks available"
                        color: Colors.on_surface_variant
                    }

                    Repeater {
                        model: menu.decks || []
                        delegate: Clickable {
                            id: row
                            required property var modelData
                            required property int index

                            readonly property int total: (menu.decks || []).length
                            readonly property string pos: total === 1 ? "only" : index === 0 ? "first" : index === total - 1 ? "last" : "middle"
                            readonly property bool isCurrent: modelData.name === menu.currentDeck
                            readonly property bool isFocused: index === menu.focusedIndex
                            readonly property string shortName: {
                                const parts = String(modelData.name || "").split("::");
                                return parts[parts.length - 1] || modelData.name;
                            }

                            width: col.width
                            height: 48
                            restRadius: Motion.shapeMedium
                            pressedRadius: Motion.shapeMedium
                            topLeftRadius: isCurrent || pos === "first" || pos === "only" ? Motion.shapeMedium : Motion.shapeExtraSmall
                            topRightRadius: topLeftRadius
                            bottomLeftRadius: isCurrent || pos === "last" || pos === "only" ? Motion.shapeMedium : Motion.shapeExtraSmall
                            bottomRightRadius: bottomLeftRadius
                            color: isCurrent
                                ? Colors.tertiary_container
                                : isFocused ? Colors.surface_container_highest : "transparent"
                            contentColor: isCurrent ? Colors.on_tertiary_container : Colors.on_surface
                            onClicked: {
                                menu.picked(modelData.name);
                                menu.closeRequested();
                            }

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 16 + (row.modelData.depth || 0) * 14
                                anchors.rightMargin: 16
                                spacing: 10

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: row.isCurrent ? "check" : "style"
                                    size: 18
                                    color: row.isCurrent ? Colors.on_tertiary_container : Colors.on_surface_variant
                                    fadeColor: false
                                }

                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(40, parent.width - 18 - countsRow.implicitWidth - 20)
                                    role: "titleSmall"
                                    emphasized: row.isCurrent
                                    jp: true
                                    elide: Text.ElideRight
                                    text: row.shortName
                                    color: row.contentColor
                                    fadeColor: false
                                }

                                Row {
                                    id: countsRow
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 4

                                    DeckBadge {
                                        count: row.modelData.new || 0
                                        bg: Colors.primary_container
                                        fg: Colors.on_primary_container
                                    }
                                    DeckBadge {
                                        count: row.modelData.learn || 0
                                        bg: Colors.error_container
                                        fg: Colors.on_error_container
                                    }
                                    DeckBadge {
                                        count: row.modelData.review || 0
                                        bg: row.isCurrent ? Colors.tertiary : Colors.tertiary_container
                                        fg: row.isCurrent ? Colors.on_tertiary : Colors.on_tertiary_container
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component DeckBadge: Rectangle {
        id: db
        property int count: 0
        property color bg
        property color fg

        visible: count > 0
        implicitWidth: Math.max(24, dbTxt.implicitWidth + 12)
        implicitHeight: 22
        radius: height / 2
        color: bg

        StyledText {
            id: dbTxt
            anchors.centerIn: parent
            role: "labelSmall"
            emphasized: true
            text: String(db.count)
            color: db.fg
            fadeColor: false
        }
    }
}
