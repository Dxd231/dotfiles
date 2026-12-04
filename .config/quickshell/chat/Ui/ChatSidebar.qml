import QtQuick
import qs
import qs.Components
import qs.Services

// Collapsible left navigation rail (268 px):
//   - Character switcher (ShapeMask circular -> cookie9 active avatar, primary_container morph)
//   - New chat tonal pill button
//   - M3E segmented saved-chats list (2 px seams, calm tonal selection, inline rename & delete confirm)
Rectangle {
    id: sb

    property string menuChatId: ""
    property string menuChatTitle: ""
    property real menuY: 0
    property string renamingId: ""
    property string deletingId: ""

    readonly property bool hasOpenOverlay: menuChatId !== "" || renamingId !== "" || deletingId !== ""

    function closeMenus() {
        menuChatId = "";
        renamingId = "";
        deletingId = "";
    }

    function openRowMenu(chatId, chatTitle, rowItem) {
        renamingId = "";
        deletingId = "";
        const pt = rowItem.mapToItem(sb, 0, rowItem.height);
        // Clamp vertically inside the sidebar so the 2-item menu (96 px) never clips off the bottom
        menuY = Math.max(12, Math.min(sb.height - 112, pt.y + 4));
        menuChatId = chatId;
        menuChatTitle = chatTitle;
    }

    function startRename(chatId, currentTitle) {
        menuChatId = "";
        deletingId = "";
        if (CharChat.character && (!CharChat.chat || CharChat.chat.id !== chatId))
            CharChat.openChat(CharChat.character.id, chatId);
        renamingId = chatId;
    }

    function commitRename(newTitle) {
        const trimmed = (newTitle || "").trim();
        renamingId = "";
        if (trimmed !== "" && CharChat.chat)
            CharChat.rename(trimmed);
    }

    function formatMeta(updatedSec, count) {
        let rel = "";
        if (updatedSec > 0) {
            const diff = Math.max(0, Math.floor(Date.now() / 1000 - updatedSec));
            if (diff < 60)
                rel = "Just now";
            else if (diff < 3600)
                rel = Math.floor(diff / 60) + "m ago";
            else if (diff < 86400)
                rel = Math.floor(diff / 3600) + "h ago";
            else if (diff < 86400 * 30)
                rel = Math.floor(diff / 86400) + "d ago";
            else {
                const d = new Date(updatedSec * 1000);
                rel = Qt.formatDate(d, "MMM d");
            }
        }
        const turns = count === 1 ? "1 turn" : (count + " turns");
        return rel !== "" ? (rel + " · " + turns) : turns;
    }

    // Close any open menu/inline edit when switching character
    Connections {
        target: CharChat
        function onCharacterChanged() {
            sb.closeMenus();
        }
    }

    radius: Motion.shapeExtraLarge
    color: Colors.surface_container_low
    clip: true

    // ---- Top section: Characters + New Chat ----
    Column {
        id: topSection
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 10

        StyledText {
            x: 6
            role: "labelLarge"
            emphasized: true
            color: Colors.on_surface_variant
            text: "Characters"
        }

        Column {
            id: charCol
            width: parent.width
            spacing: 4

            Repeater {
                model: CharChat.characters

                delegate: Rectangle {
                    id: charCard
                    required property var modelData
                    readonly property bool active: !!CharChat.character && CharChat.character.id === modelData.id

                    width: charCol.width
                    height: 54
                    color: active ? Colors.primary_container : Colors.surface_container
                    Behavior on color { ColorFade {} }

                    SpringValue {
                        id: cardRad
                        target: charCard.active ? Motion.shapeLarge : Motion.shapeMedium
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.1
                    }
                    radius: Math.max(0, cardRad.value)

                    StateLayer {
                        hovered: charHover.hovered
                        pressed: charTap.pressed
                        tint: charCard.active ? Colors.on_primary_container : Colors.on_surface
                    }

                    HoverHandler {
                        id: charHover
                        cursorShape: Qt.PointingHandCursor
                    }

                    TapHandler {
                        id: charTap
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: {
                            if (!charCard.active)
                                CharChat.selectCharacter(charCard.modelData.id);
                        }
                    }

                    // Avatar (ShapeMask photo or MaterialShape monogram; morphs circle -> cookie9 on active)
                    Item {
                        id: avatarSlot
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36
                        height: 36

                        ShapeMask {
                            anchors.fill: parent
                            visible: charCard.modelData.avatar !== ""
                            source: charCard.modelData.avatar !== "" ? ("file://" + charCard.modelData.avatar) : ""
                            shape: "circle"
                            activeShape: "cookie9"
                            active: charCard.active
                            sourceWidth: 72
                            placeholder: Colors.surface_container_high
                        }

                        MaterialShape {
                            anchors.fill: parent
                            visible: charCard.modelData.avatar === ""
                            shape: charCard.active ? "cookie9" : "circle"
                            color: charCard.active ? Colors.primary : Colors.secondary_container

                            StyledText {
                                anchors.centerIn: parent
                                role: "titleSmall"
                                emphasized: true
                                color: charCard.active ? Colors.on_primary : Colors.on_secondary_container
                                text: (charCard.modelData.short || charCard.modelData.name || "?").slice(0, 1).toUpperCase()
                            }
                        }
                    }

                    Column {
                        anchors.left: avatarSlot.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        StyledText {
                            width: parent.width
                            role: "titleSmall"
                            emphasized: charCard.active
                            color: charCard.active ? Colors.on_primary_container : Colors.on_surface
                            elide: Text.ElideRight
                            text: charCard.modelData.short || charCard.modelData.name
                        }

                        StyledText {
                            width: parent.width
                            role: "labelSmall"
                            color: charCard.active ? Colors.on_primary_container : Colors.on_surface_variant
                            opacity: charCard.active ? 0.82 : 1.0
                            elide: Text.ElideRight
                            text: charCard.modelData.name !== charCard.modelData.short
                                ? charCard.modelData.name
                                : (charCard.modelData.expressions && charCard.modelData.expressions.length > 0
                                    ? (charCard.modelData.expressions.length + " expressions")
                                    : "Roleplay")
                        }
                    }
                }
            }
        }

        Button {
            width: parent.width
            size: "s"
            style: "tonal"
            icon: "add"
            text: "New chat"
            enabled: !!CharChat.character && !CharChat.busy
            onClicked: CharChat.newChat()
        }
    }

    // ---- Saved Chats Header ----
    Item {
        id: chatsHeader
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 18
        anchors.rightMargin: 18
        anchors.top: topSection.bottom
        anchors.topMargin: 16
        height: 22

        StyledText {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            emphasized: true
            color: Colors.on_surface_variant
            text: "Recent chats"
        }

        StyledText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: CharChat.chats.length > 0
            role: "labelMedium"
            color: Colors.on_surface_variant
            opacity: 0.75
            text: CharChat.chats.length
        }
    }

    // ---- Segmented Saved-Chats List ----
    ListView {
        id: chatList
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: chatsHeader.bottom
        anchors.bottom: parent.bottom
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        anchors.topMargin: 8
        anchors.bottomMargin: 12
        spacing: 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: CharChat.chats

        delegate: SegmentedItem {
            id: row
            required property int index
            required property var modelData

            readonly property bool isActive: {
                void CharChat.rev;
                return !!CharChat.chat && CharChat.chat.id === modelData.id;
            }
            readonly property bool isRenaming: sb.renamingId === modelData.id
            readonly property bool isDeleting: sb.deletingId === modelData.id
            readonly property bool isMenuOpen: sb.menuChatId === modelData.id

            width: chatList.width
            height: isDeleting ? 80 : 56
            first: index === 0
            last: index === chatList.count - 1
            selected: isActive || isRenaming || isDeleting
            hovered: rowHover.hovered && !isRenaming && !isDeleting
            pressed: rowTap.pressed && !isRenaming && !isDeleting
            color: isDeleting
                ? Colors.error_container
                : (isActive || isRenaming ? Colors.surface_container_highest : Colors.surface)

            StateLayer {
                hovered: row.hovered
                pressed: row.pressed
                tint: Colors.on_surface
            }

            HoverHandler {
                id: rowHover
                cursorShape: row.isRenaming || row.isDeleting ? Qt.ArrowCursor : Qt.PointingHandCursor
            }

            TapHandler {
                id: rowTap
                enabled: !row.isRenaming && !row.isDeleting
                acceptedButtons: Qt.LeftButton
                gesturePolicy: TapHandler.WithinBounds
                onTapped: {
                    if (CharChat.character && !row.isActive)
                        CharChat.openChat(CharChat.character.id, row.modelData.id);
                }
            }

            TapHandler {
                enabled: !row.isRenaming && !row.isDeleting
                acceptedButtons: Qt.RightButton
                gesturePolicy: TapHandler.WithinBounds
                onTapped: sb.openRowMenu(row.modelData.id, row.modelData.title || "", row)
            }

            // Normal chat row (title + relative time/turn count + non-shifting trailing menu button)
            Item {
                anchors.fill: parent
                visible: !row.isRenaming && !row.isDeleting

                Column {
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: rowMoreBtn.left
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    StyledText {
                        width: parent.width
                        role: "bodyMedium"
                        emphasized: row.isActive
                        color: Colors.on_surface
                        elide: Text.ElideRight
                        text: row.modelData.title && row.modelData.title !== "" ? row.modelData.title : "New conversation"
                    }

                    StyledText {
                        width: parent.width
                        role: "labelSmall"
                        color: Colors.on_surface_variant
                        elide: Text.ElideRight
                        text: sb.formatMeta(row.modelData.updated || 0, row.modelData.count || 0)
                    }
                }

                IconButton {
                    id: rowMoreBtn
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    style: "standard"
                    icon: "more_vert"
                    opacity: (rowHover.hovered || row.isActive || row.isMenuOpen) ? 1 : 0
                    enabled: opacity > 0.1
                    Behavior on opacity { Fade {} }
                    onClicked: sb.openRowMenu(row.modelData.id, row.modelData.title || "", row)

                    Tooltip { text: "Chat options" }
                }
            }

            // Inline Rename mode
            Item {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 6
                visible: row.isRenaming

                TextField {
                    id: renameField
                    anchors.left: parent.left
                    anchors.right: saveRenameBtn.left
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    compact: true
                    label: "Chat title"
                    onAccepted: txt => sb.commitRename(txt)
                    Keys.onEscapePressed: sb.renamingId = ""

                    Connections {
                        target: row
                        function onIsRenamingChanged() {
                            if (row.isRenaming) {
                                renameField.text = row.modelData.title || "";
                                renameField.forceActiveFocus();
                                renameField.input.selectAll();
                            }
                        }
                    }
                }

                IconButton {
                    id: saveRenameBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    style: "tonal"
                    icon: "check"
                    onClicked: sb.commitRename(renameField.text)

                    Tooltip { text: "Save title" }
                }
            }

            // Inline Delete confirmation mode
            Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                spacing: 6
                visible: row.isDeleting

                StyledText {
                    width: parent.width
                    role: "labelLarge"
                    emphasized: true
                    color: Colors.on_error_container
                    elide: Text.ElideRight
                    text: "Delete this chat?"
                }

                Row {
                    anchors.right: parent.right
                    spacing: 6

                    Button {
                        size: "xs"
                        style: "text"
                        text: "Cancel"
                        contentColor: Colors.on_error_container
                        onClicked: sb.deletingId = ""
                    }

                    Button {
                        size: "xs"
                        style: "filled"
                        text: "Delete"
                        color: Colors.error
                        contentColor: Colors.on_error
                        onClicked: {
                            const id = row.modelData.id;
                            sb.deletingId = "";
                            CharChat.deleteChat(id);
                        }
                    }
                }
            }
        }

        // Empty state
        StyledText {
            anchors.centerIn: parent
            width: parent.width - 24
            visible: chatList.count === 0
            role: "bodySmall"
            color: Colors.on_surface_variant
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: "No saved chats yet"
        }
    }

    // ---- Row Context Menu Overlay ----
    MouseArea {
        anchors.fill: parent
        visible: sb.menuChatId !== ""
        z: 40
        onClicked: sb.menuChatId = ""
    }

    SpringValue {
        id: rowMenuT
        target: sb.menuChatId !== "" ? 1 : 0
        stiffness: 620
        ratio: 0.78
        epsilon: 0.005
    }

    Item {
        id: rowMenuHost
        visible: rowMenuT.value > 0.01
        opacity: Math.max(0, Math.min(1, rowMenuT.value))
        scale: 0.94 + 0.06 * rowMenuT.value
        transformOrigin: Item.TopRight
        z: 50
        x: sb.width - width - 12
        y: sb.menuY
        width: 176
        height: rowMenuGroup.implicitHeight

        MenuGroup {
            id: rowMenuGroup
            width: parent.width
            position: "only"

            MenuItem {
                width: parent.width
                grouped: true
                position: "first"
                icon: "edit"
                text: "Rename"
                enabled: !CharChat.busy
                onClicked: sb.startRename(sb.menuChatId, sb.menuChatTitle)
            }

            MenuItem {
                width: parent.width
                grouped: true
                position: "last"
                icon: "delete"
                text: "Delete"
                tone: "error"
                enabled: !CharChat.busy
                onClicked: {
                    const id = sb.menuChatId;
                    sb.menuChatId = "";
                    sb.deletingId = id;
                }
            }
        }
    }
}
