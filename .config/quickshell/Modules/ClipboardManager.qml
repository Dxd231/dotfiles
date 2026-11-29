pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Components
import qs.Services

// The clipboard history's handle, always built for IPC. The panel itself (ClipboardManagerView) is built on
// first open and freed 2 min after it closes (Components/LazyPanel.qml). The history lives in Services/Clipboard.
Scope {
    id: root

    // kept for shell.qml; the service shows the toasts
    property var copyToast
    property alias isOpenClipB: panel.isOpen
    // builds the clipboard view ahead of first SUPER+V so it opens without async build lag
    function prewarm() { panel.prewarm(); }
    Timer {
        running: true
        interval: 3500
        onTriggered: panel.prewarm()
    }

    LazyPanel {
        id: panel
        openProp: "isOpenClipB"
        ClipboardManagerView {
            onIsOpenClipBChanged: panel.isOpen = isOpenClipB
        }
    }
    Connections {
        target: Launcher
        function onSwitchToClipboard() { panel.show(); }
    }

    IpcHandler {
        target: "clipboard"
        function toggle(): void { panel.toggle(); }
        function open(): void { panel.show(); }
        function close(): void { panel.hide(); }
    }
}
