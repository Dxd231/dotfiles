import QtQuick
import qs
import qs.Components
import qs.Services

// Small M3E app bar (64 px, AppBarSmallTokens) at the top of the center chat pane:
// sidebar toggle, active chat title + character name, character stage toggle, and overflow MenuGroup.
Rectangle {
    id: hdr

    property bool sidebarOpen: true
    property bool stageOpen: true
    property bool scrolled: false
    property bool menuOpen: false
    property string chatTitle: ""
    property string characterName: ""

    signal toggleSidebar()
    signal toggleStage()
    signal requestNewChat()
    signal requestRefresh()

    implicitHeight: 64
    height: 64
    color: scrolled ? Colors.surface_container : Colors.surface
    ColorFade on color {}

    Row {
        id: leadRow
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        IconButton {
            id: sbBtn
            icon: hdr.sidebarOpen ? "menu_open" : "menu"
            style: "standard"
            onClicked: hdr.toggleSidebar()

            Tooltip {
                text: hdr.sidebarOpen ? "Hide sidebar" : "Show sidebar"
                keys: "Ctrl+B"
                below: true
            }
        }
    }

    Column {
        anchors.left: leadRow.right
        anchors.leftMargin: 12
        anchors.right: trailRow.left
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        SwapText {
            width: parent.width
            role: "titleLarge"
            color: Colors.on_surface
            elide: Text.ElideRight
            value: hdr.chatTitle !== "" ? hdr.chatTitle : "New conversation"
        }

        StyledText {
            width: parent.width
            visible: hdr.characterName !== ""
            role: "labelMedium"
            color: Colors.on_surface_variant
            elide: Text.ElideRight
            text: hdr.characterName
        }
    }

    Row {
        id: trailRow
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        IconButton {
            id: stageBtn
            icon: "right_panel_open"
            style: "standard"
            checkable: true
            checked: hdr.stageOpen
            onClicked: hdr.toggleStage()

            Tooltip {
                text: hdr.stageOpen ? "Hide character stage" : "Show character stage"
                keys: "Ctrl+Shift+P"
                below: true
            }
        }

        IconButton {
            id: moreBtn
            icon: "more_vert"
            style: "standard"
            onClicked: hdr.menuOpen = !hdr.menuOpen

            Tooltip {
                text: "More options"
                below: true
            }
        }
    }
}
