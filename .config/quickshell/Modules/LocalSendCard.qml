pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// LocalSend coming in (Services/LocalSend): built on ExpressiveToast under the bar's right end.
// Handles asking (Decline / Accept), receiving (WavyProgress + spinning cookie), done (Show / Close),
// failed, and text message (Copy / Close) states with swipe-to-dismiss and UiCues feedback.
PanelWindow {
    id: win

    // false while Lazy is still building this view (shell.qml), so it sees the open as a change
    property bool armed: true
    readonly property bool shown: LocalSend.cardShown && armed
    readonly property real sw: win.screen ? win.screen.width : win.width

    // what the card says, kept while it closes (the service clears it at once)
    readonly property var r: LocalSend.recv
    readonly property var msg: LocalSend.message
    readonly property string mode: msg ? "message" : r ? r.state : ""
    readonly property var from: msg ? msg.from : r ? r.from : null
    readonly property string who: from ? from.alias : ""
    readonly property bool hasTotal: !!(r && r.total > 0)
    readonly property real frac: hasTotal ? r.done / r.total : 0

    function what(files) {
        if (!files || !files.length)
            return "";
        const tops = {};
        files.forEach(f => tops[f.name.split("/")[0]] = true);
        const names = Object.keys(tops);
        if (names.length === 1 && files[0].name.indexOf("/") > 0)
            return "the folder “" + names[0] + "”";
        if (files.length === 1)
            return "“" + files[0].name + "”";
        const n = files.length;
        if (files.every(f => f.type.startsWith("image/")))
            return n + " photos";
        if (files.every(f => f.type.startsWith("video/")))
            return n + " videos";
        return n + " files";
    }

    readonly property string liveTitle: mode === "message" ? who + " sent a message"
        : mode === "asking" ? who + " wants to send " + what(r.files)
        : mode === "receiving" ? "Receiving " + what(r.files)
        : mode === "done" ? "Saved " + what(r.files)
        : mode === "failed" ? "Nothing saved from " + who
        : ""
    readonly property string liveSub: mode === "message" ? msg.text
        : mode === "asking" ? Downloads.bytesText(r.total) + (from.known ? "" : " · new device")
        : mode === "done" ? "In Downloads · from " + who
        : mode === "failed" ? (r.error || "The transfer broke off")
        : ""

    // freeze words while closing (the service has moved on by then)
    property string fMode: ""
    property string title: ""
    property string sub: ""
    Binding { target: win; property: "fMode"; value: win.mode; when: win.shown; restoreMode: Binding.RestoreNone }
    Binding { target: win; property: "title"; value: win.liveTitle; when: win.shown; restoreMode: Binding.RestoreNone }
    Binding { target: win; property: "sub"; value: win.liveSub; when: win.shown; restoreMode: Binding.RestoreNone }

    readonly property string deviceIcon: !from ? "devices" : from.deviceType === "mobile" ? "mobile_3"
        : from.deviceType === "web" ? "public" : from.deviceType === "headless" ? "terminal" : "computer"

    onShownChanged: {
        if (shown)
            win.screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
    }

    // a result nobody answers leaves after 8 s (not while hovered)
    Timer {
        interval: 8000
        running: win.shown && (win.mode === "done" || win.mode === "failed" || win.mode === "message")
        onTriggered: if (et.hovered) restart(); else LocalSend.dismiss()
    }

    WlrLayershell.namespace: "quickshell:localsend"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: et.visibleOnScreen
    mask: Region { item: win.shown ? et.surfaceItem : null }

    ExpressiveToast {
        id: et
        x: win.sw - 24 - width
        y: 8 + 48 + 16
        shown: win.shown
        compact: true
        pillHeight: 72
        badgeSize: 52
        maxCardWidth: 780
        riseFrom: -14
        containerColor: Colors.surface_container_highest
        badgeColor: win.fMode === "failed" ? Colors.error : Colors.primary
        badgeIconColor: win.fMode === "failed" ? Colors.on_error : Colors.on_primary
        icon: win.fMode === "message" ? "chat" : win.fMode === "done" ? "download_done" : win.deviceIcon
        shapeRest: "cookie9"
        shapeActive: "clover4"
        badgeActive: win.fMode === "done"
        shapeSpin: win.fMode === "receiving"
        title: win.title
        subtitle: win.sub
        useSubtitleContent: win.fMode === "receiving"
        swipeable: win.fMode !== "receiving"
        onDismissed: {
            if (win.fMode === "asking")
                LocalSend.decline();
            else
                LocalSend.dismiss();
        }

        subtitleContent: Row {
            spacing: 10
            WavyProgress {
                anchors.verticalCenter: parent.verticalCenter
                width: 170
                thickness: 4
                amplitude: 2
                value: win.frac
                indeterminate: win.fMode === "receiving" && !win.hasTotal
                waving: win.fMode === "receiving" && win.shown
                activeColor: Colors.primary
                trackColor: Colors.surface_container_low
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                visible: win.hasTotal
                role: "labelMedium"
                emphasized: true
                preset: "clock"
                color: Colors.primary
                text: Math.round(win.frac * 100) + " %"
            }
        }

        trailingContent: Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Button {
                anchors.verticalCenter: parent.verticalCenter
                visible: win.fMode === "asking" || win.fMode === "receiving"
                size: "xs"
                style: "tonal"
                text: win.fMode === "asking" ? "Decline" : "Cancel"
                onClicked: {
                    UiCues.play("tap");
                    if (win.fMode === "asking")
                        LocalSend.decline();
                    else
                        LocalSend.cancel();
                }
            }
            Button {
                anchors.verticalCenter: parent.verticalCenter
                visible: win.fMode === "asking"
                size: "xs"
                style: "filled"
                icon: "download"
                text: "Accept"
                onClicked: {
                    UiCues.play("tap");
                    LocalSend.accept();
                }
            }
            Button {
                anchors.verticalCenter: parent.verticalCenter
                visible: win.fMode === "done"
                size: "xs"
                style: "filled"
                icon: "folder_open"
                text: "Show"
                onClicked: {
                    UiCues.play("tap");
                    LocalSend.show();
                }
            }
            Button {
                anchors.verticalCenter: parent.verticalCenter
                visible: win.fMode === "message"
                size: "xs"
                style: "filled"
                icon: "content_copy"
                text: "Copy"
                onClicked: {
                    UiCues.play("tap");
                    LocalSend.copyMessage();
                }
            }
            Button {
                anchors.verticalCenter: parent.verticalCenter
                visible: win.fMode === "failed" || win.fMode === "done" || win.fMode === "message"
                size: "xs"
                style: "text"
                text: "Close"
                onClicked: {
                    UiCues.play("tap");
                    LocalSend.dismiss();
                }
            }
        }
    }
}
