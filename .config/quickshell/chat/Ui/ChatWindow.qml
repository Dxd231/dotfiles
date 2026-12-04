import QtQuick
import qs
import qs.Components
import qs.Services

// Standalone Role-Play Character Chat window content (plain QtQuick, hosted inside FloatingWindow).
// Adaptive 3-pane M3E layout:
//   Left   : Collapsible Sidebar (268 px <-> 0 px, Phase U2)
//   Center : Editorial Header + Transcript (Phase U3) + Composer & Toggle FAB (Phase U4)
//   Right  : Collapsible Character Stage (320 px <-> 0 px, Phase U5)
Rectangle {
    id: win

    color: Colors.surface
    focus: true

    // Responsive pane toggles: auto-collapse on narrow viewports unless user manually toggled
    property bool _userSidebar: true
    property bool _userStage: true
    property bool _manualSidebar: false
    property bool _manualStage: false

    readonly property bool sidebarOpen: _manualSidebar ? _userSidebar : width >= 900
    readonly property bool stageOpen: _manualStage ? _userStage : width >= 1040

    function toggleSidebar() {
        const next = !sidebarOpen;
        _manualSidebar = true;
        _userSidebar = next;
    }

    function toggleStage() {
        const next = !stageOpen;
        _manualStage = true;
        _userStage = next;
    }

    SpringValue {
        id: sidebarW
        target: win.sidebarOpen ? 268 : 0
        stiffness: 420
        ratio: 0.85
        epsilon: 0.5
    }

    SpringValue {
        id: stageW
        target: win.stageOpen ? 320 : 0
        stiffness: 420
        ratio: 0.85
        epsilon: 0.5
    }

    readonly property real _pad: 12
    readonly property real _sbGap: sidebarW.value > 1 ? 12 : 0
    readonly property real _stGap: stageW.value > 1 ? 12 : 0

    // Warm up Latin + Japanese + Vietnamese glyphs once so the first reply never stalls mid-frame
    readonly property string _warmText: "東方幻想郷 漢字 ひらがな カタカナ 〜～ Tiếng Việt ệặữỗờạ"
    Item {
        visible: false
        Repeater {
            model: ["labelSmall", "labelMedium", "labelLarge", "bodyMedium", "bodyLarge", "titleMedium", "titleLarge", "headlineSmall"]
            delegate: Item {
                id: warm
                required property string modelData
                StyledText { role: warm.modelData; text: win._warmText }
                StyledText { role: warm.modelData; emphasized: true; text: win._warmText }
            }
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            if (header.menuOpen) {
                header.menuOpen = false;
                event.accepted = true;
                return;
            }
            if (sidebar.hasOpenOverlay) {
                sidebar.closeMenus();
                event.accepted = true;
                return;
            }
            if (transcript.hasOpenOverlay) {
                transcript.closeOverlays();
                event.accepted = true;
                return;
            }
            if (CharChat.busy) {
                CharChat.stop();
                event.accepted = true;
                return;
            }
        }
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        if (ctrl && !shift && event.key === Qt.Key_B) {
            win.toggleSidebar();
            event.accepted = true;
        } else if (ctrl && shift && event.key === Qt.Key_P) {
            win.toggleStage();
            event.accepted = true;
        } else if (ctrl && !shift && event.key === Qt.Key_N) {
            CharChat.newChat();
            event.accepted = true;
        }
    }

    // ---- Left Pane: Collapsible Sidebar ----
    Item {
        id: sidebarWrap
        anchors.left: parent.left
        anchors.leftMargin: win._pad
        anchors.top: parent.top
        anchors.topMargin: win._pad
        anchors.bottom: parent.bottom
        anchors.bottomMargin: win._pad
        width: Math.max(0, sidebarW.value)
        clip: true
        visible: width > 1
        opacity: Math.min(1, width / 120)

        ChatSidebar {
            id: sidebar
            width: 268
            height: parent.height
        }
    }

    // ---- Right Pane: Collapsible Character Stage ----
    Item {
        id: stageWrap
        anchors.right: parent.right
        anchors.rightMargin: win._pad
        anchors.top: parent.top
        anchors.topMargin: win._pad
        anchors.bottom: parent.bottom
        anchors.bottomMargin: win._pad
        width: Math.max(0, stageW.value)
        clip: true
        visible: width > 1
        opacity: Math.min(1, width / 140)

        CharacterStage {
            id: stage
            anchors.right: parent.right
            width: 320
            height: parent.height
        }
    }

    // ---- Center Pane: Editorial Header + Main Stage ----
    Item {
        id: centerPane
        anchors.left: sidebarWrap.right
        anchors.leftMargin: win._sbGap
        anchors.right: stageWrap.left
        anchors.rightMargin: win._stGap
        anchors.top: parent.top
        anchors.bottom: parent.bottom

        ChatHeader {
            id: header
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            sidebarOpen: win.sidebarOpen
            stageOpen: win.stageOpen
            scrolled: !transcript.atYBeginning
            chatTitle: {
                void CharChat.rev;
                if (!CharChat.chat)
                    return "";
                const id = CharChat.chat.id;
                for (let i = 0; i < CharChat.chats.length; i++) {
                    if (CharChat.chats[i].id === id && CharChat.chats[i].title)
                        return CharChat.chats[i].title;
                }
                return CharChat.chat.title || "";
            }
            characterName: CharChat.character ? CharChat.character.name : ""

            onToggleSidebar: win.toggleSidebar()
            onToggleStage: win.toggleStage()
            onRequestNewChat: CharChat.newChat()
            onRequestRefresh: CharChat.refreshCharacters()
        }

        // Main reading stage container (Transcript + Composer)
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: header.bottom
            anchors.bottom: parent.bottom
            anchors.bottomMargin: win._pad
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_lowest
            clip: true

            ChatTranscript {
                id: transcript
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: composer.top
            }

            ChatComposer {
                id: composer
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                onSent: transcript.scrollToBottom()
            }
        }
    }

    // ---- Header Overflow Menu Overlay ----
    MouseArea {
        anchors.fill: parent
        visible: header.menuOpen
        z: 90
        onClicked: header.menuOpen = false
    }

    SpringValue {
        id: menuT
        target: header.menuOpen ? 1 : 0
        stiffness: 620
        ratio: 0.78
        epsilon: 0.005
    }

    Item {
        id: overflowHost
        visible: menuT.value > 0.01
        opacity: Math.max(0, Math.min(1, menuT.value))
        scale: 0.94 + 0.06 * menuT.value
        transformOrigin: Item.TopRight
        z: 100
        anchors.top: parent.top
        anchors.topMargin: 56
        anchors.right: stageWrap.left
        anchors.rightMargin: win._stGap + 12
        width: 224
        height: overflowMenu.implicitHeight

        MenuGroup {
            id: overflowMenu
            width: parent.width
            position: "only"

            MenuItem {
                width: parent.width
                grouped: true
                position: "first"
                icon: "add"
                text: "New chat"
                key: "Ctrl+N"
                onClicked: {
                    header.menuOpen = false;
                    CharChat.newChat();
                }
            }

            MenuItem {
                width: parent.width
                grouped: true
                position: "last"
                icon: "refresh"
                text: "Refresh characters"
                onClicked: {
                    header.menuOpen = false;
                    CharChat.refreshCharacters();
                }
            }
        }
    }
}
