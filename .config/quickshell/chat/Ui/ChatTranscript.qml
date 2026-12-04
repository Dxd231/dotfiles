import QtQuick
import qs
import qs.Components
import qs.Services

// Stable streaming transcript view:
//   - Integer model (CharChat.chat.messages.length) so 50 ms streamText updates never recreate delegates
//   - Quiet "Earlier turns summarized" header note when summarized > 0
//   - Sticky-bottom auto-scroll + floating "Jump to bottom" IconButton
//   - Auto-hiding M3E overlay ChatScrollBar + message context MenuGroup (Delete / Rewind)
Item {
    id: tr

    property int editingIndex: -1
    property int menuIndex: -1
    property real menuX: 0
    property real menuY: 0

    readonly property bool atYBeginning: list.atYBeginning
    readonly property bool hasOpenOverlay: menuIndex >= 0 || editingIndex >= 0

    property bool _stickBottom: true
    property string _lastChatId: ""

    function closeOverlays() {
        menuIndex = -1;
        editingIndex = -1;
    }

    function scrollToBottom() {
        _stickBottom = true;
        list.positionViewAtEnd();
    }

    function openMessageMenu(idx, anchorItem) {
        editingIndex = -1;
        const pt = anchorItem.mapToItem(tr, anchorItem.width, anchorItem.height);
        menuX = Math.max(12, Math.min(tr.width - 208 - 12, pt.x - 208));
        menuY = Math.max(12, Math.min(tr.height - 112, pt.y + 4));
        menuIndex = idx;
    }

    readonly property int msgCount: {
        void CharChat.rev;
        return CharChat.chat && CharChat.chat.messages ? CharChat.chat.messages.length : 0;
    }

    readonly property int summarizedCount: {
        void CharChat.rev;
        return CharChat.chat ? (CharChat.chat.summarized || 0) : 0;
    }

    Connections {
        target: CharChat
        function onRevChanged() {
            const cid = CharChat.chat ? CharChat.chat.id : "";
            if (cid !== tr._lastChatId) {
                tr._lastChatId = cid;
                tr.closeOverlays();
                tr._stickBottom = true;
                Qt.callLater(tr.scrollToBottom);
            } else if (tr._stickBottom) {
                Qt.callLater(list.positionViewAtEnd);
            }
        }
        function onStreamTextChanged() {
            if (tr._stickBottom && CharChat.busy)
                Qt.callLater(list.positionViewAtEnd);
        }
        function onBusyChanged() {
            if (CharChat.busy && tr._stickBottom)
                Qt.callLater(list.positionViewAtEnd);
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        topMargin: 20
        bottomMargin: 24
        leftMargin: 24
        rightMargin: 24
        spacing: 12
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: tr.msgCount

        onContentYChanged: {
            if (dragging || flicking) {
                const distFromBottom = (originY + contentHeight + bottomMargin) - (contentY + height);
                tr._stickBottom = distFromBottom <= 48;
            }
        }

        header: Item {
            width: list.width - list.leftMargin - list.rightMargin
            height: tr.summarizedCount > 0 ? 44 : 0
            visible: tr.summarizedCount > 0

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                height: 30
                width: sumRow.implicitWidth + 24
                radius: height / 2
                color: Colors.surface_container_high

                Row {
                    id: sumRow
                    anchors.centerIn: parent
                    spacing: 6

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "history"
                        size: 16
                        color: Colors.on_surface_variant
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        text: "Earlier turns summarized (" + tr.summarizedCount + ")"
                    }
                }
            }
        }

        delegate: ChatMessage {
            required property int index
            width: list.width - list.leftMargin - list.rightMargin
            messageIndex: index
            isLast: index === tr.msgCount - 1
            editing: tr.editingIndex === index
            menuOpen: tr.menuIndex === index

            onRequestEdit: idx => {
                tr.menuIndex = -1;
                tr.editingIndex = idx;
            }
            onCancelEdit: tr.editingIndex = -1
            onRequestMenu: (idx, anchor) => tr.openMessageMenu(idx, anchor)
        }
    }

    ChatScrollBar {
        view: list
        topInset: 12
        bottomInset: 12
    }

    // ---- Floating "Jump to bottom" button ----
    readonly property bool showJumpBtn: !tr._stickBottom && list.contentHeight > list.height + 60

    SpringValue {
        id: jumpT
        target: tr.showJumpBtn ? 1 : 0
        stiffness: 620
        ratio: 0.78
        epsilon: 0.005
    }

    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        width: jumpBtn.implicitWidth
        height: jumpBtn.implicitHeight
        visible: jumpT.value > 0.01
        opacity: Math.max(0, Math.min(1, jumpT.value))
        scale: 0.8 + 0.2 * jumpT.value
        z: 30

        Elevation {
            anchors.fill: jumpBtn
            radius: jumpBtn.radius
            level: 2
        }

        IconButton {
            id: jumpBtn
            size: "s"
            style: "tonal"
            icon: "arrow_downward"
            onClicked: tr.scrollToBottom()

            Tooltip { text: "Jump to bottom" }
        }
    }

    // ---- Message Context Menu Overlay ----
    MouseArea {
        anchors.fill: parent
        visible: tr.menuIndex >= 0
        z: 40
        onClicked: tr.menuIndex = -1
    }

    SpringValue {
        id: msgMenuT
        target: tr.menuIndex >= 0 ? 1 : 0
        stiffness: 620
        ratio: 0.78
        epsilon: 0.005
    }

    Item {
        visible: msgMenuT.value > 0.01
        opacity: Math.max(0, Math.min(1, msgMenuT.value))
        scale: 0.94 + 0.06 * msgMenuT.value
        transformOrigin: Item.TopRight
        z: 50
        x: tr.menuX
        y: tr.menuY
        width: 208
        height: msgMenuGroup.implicitHeight

        MenuGroup {
            id: msgMenuGroup
            width: parent.width
            position: "only"

            MenuItem {
                width: parent.width
                grouped: true
                position: "first"
                icon: "delete"
                text: "Delete message"
                tone: "error"
                enabled: !CharChat.busy
                onClicked: {
                    const idx = tr.menuIndex;
                    tr.menuIndex = -1;
                    CharChat.remove(idx);
                }
            }

            MenuItem {
                width: parent.width
                grouped: true
                position: "last"
                icon: "content_cut"
                text: "Rewind from here"
                tone: "error"
                enabled: !CharChat.busy
                onClicked: {
                    const idx = tr.menuIndex;
                    tr.menuIndex = -1;
                    CharChat.truncate(idx);
                }
            }
        }
    }
}
