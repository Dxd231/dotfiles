pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Components

// The now-playing panel's handle, always built: the bar's media chip and IPC use it. The panel itself
// (MprisPopupView) is built on first open and freed 2 min after it closes (Components/LazyPanel.qml).
Scope {
    id: root

    property var player: null
    property bool hasPlayer: !!player
    property Item anchorItem: null
    property alias isOpen: panel.isOpen
    // builds the panel ahead of a likely open (the bar chip calls it on hover)
    function prewarm() { panel.prewarm(); }

    LazyPanel {
        id: panel
        MprisPopupView {
            player: root.player
            hasPlayer: root.hasPlayer
            anchorItem: root.anchorItem
            onIsOpenChanged: panel.isOpen = isOpen
        }
    }

    IpcHandler {
        target: "mprispopup"
        function open(): void { root.isOpen = true; }
        function close(): void { root.isOpen = false; }
        function toggle(): void { root.isOpen = !root.isOpen; }
    }
}
