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
    property var players: []
    property bool hasPlayer: !!player
    property Item anchorItem: null
    property alias isOpen: panel.isOpen
    signal selectPlayer(var target)
    // builds the panel ahead of a likely open (the bar chip calls it on hover)
    function prewarm() { panel.prewarm(); }

    LazyPanel {
        id: panel
        MprisPopupView {
            player: root.player
            players: root.players
            hasPlayer: root.hasPlayer
            anchorItem: root.anchorItem
            onSelectPlayer: target => root.selectPlayer(target)
            onIsOpenChanged: panel.isOpen = isOpen
        }
    }

    IpcHandler {
        target: "mprispopup"
        function open(): void { root.isOpen = true; }
        function close(): void { root.isOpen = false; }
        function toggle(): void { root.isOpen = !root.isOpen; }
        function players(): string {
            const list = root.players || [];
            return JSON.stringify(list.map(p => ({
                identity: p ? (p.identity || "") : "",
                title: p ? (p.trackTitle || "") : "",
                active: p === root.player
            })));
        }
    }
}
