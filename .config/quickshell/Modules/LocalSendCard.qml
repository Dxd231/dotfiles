import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// LocalSend coming in (Services/LocalSend): a pill under the bar's right end, the AnkiLearnToast pattern. The
// sender's device pops in as a cookie, the pill opens into "Pixel wants to send 3 photos" + Decline / Accept,
// turns into a wavy progress bar while the files arrive (the cookie turns), and ends as "Saved 3 photos" + Show
// (Finder, the file selected). A text message shows its words + Copy. A result leaves on its own after 8 s
// unless hovered. Fixed full-screen window; only the pill takes the pointer.
PanelWindow {
    id: win

    // false while Lazy is still building this view (shell.qml), so it sees the open as a change
    property bool armed: true
    readonly property bool shown: LocalSend.cardShown && armed
    property bool popped: false
    property bool wide: false
    readonly property real sw: win.screen ? win.screen.width : win.width

    // what the card says, kept while it folds away (the service clears it at once)
    readonly property var r: LocalSend.recv
    readonly property var msg: LocalSend.message
    readonly property string mode: msg ? "message" : r ? r.state : ""
    readonly property var from: msg ? msg.from : r ? r.from : null
    readonly property string who: from ? from.alias : ""
    readonly property real frac: r && r.total > 0 ? r.done / r.total : 0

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
    // the words stay as they were while the card folds away (the service has moved on by then)
    property string fMode: ""
    property string title: ""
    property string sub: ""
    Binding { target: win; property: "fMode"; value: win.mode; when: win.shown; restoreMode: Binding.RestoreNone }
    Binding { target: win; property: "title"; value: win.liveTitle; when: win.shown; restoreMode: Binding.RestoreNone }
    Binding { target: win; property: "sub"; value: win.liveSub; when: win.shown; restoreMode: Binding.RestoreNone }
    readonly property string deviceIcon: !from ? "devices" : from.deviceType === "mobile" ? "mobile_3"
        : from.deviceType === "web" ? "public" : from.deviceType === "headless" ? "terminal" : "computer"

    onShownChanged: {
        if (shown) {
            win.screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
            closeTimer.stop();
            popped = true;
            openTimer.restart();
        } else {
            openTimer.stop();
            wide = false;
            closeTimer.restart();
        }
    }
    Timer { id: openTimer; interval: 160; onTriggered: win.wide = true }
    Timer { id: closeTimer; interval: 260; onTriggered: win.popped = false }
    // a result nobody answers leaves after a while (not while the pointer is on it)
    Timer {
        interval: 8000
        running: win.shown && (win.mode === "done" || win.mode === "failed" || win.mode === "message")
        onTriggered: if (hover.hovered) restart(); else LocalSend.dismiss()
    }

    WlrLayershell.namespace: "quickshell:localsend"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: popped || pill.opacity > 0.01
    mask: Region { item: pill }

    Elevation {
        x: pill.x
        y: pill.y
        width: pill.width
        height: pill.height
        radius: pill.radius
        level: 3
        transformOrigin: Item.Right
        scale: pill.scale
        opacity: pill.opacity
    }
    Rectangle {
        id: pill

        readonly property real pad: 8
        // the trailing item is a small button: 12 on that side (docs/m3e.md "Sizing a pill")
        readonly property real full: pad + mark.width + 12 + body.implicitWidth + 12
        SpringValue {
            id: k
            target: win.wide ? 1 : 0
            stiffness: 380
            ratio: 0.8
        }
        // the width follows the content as the words change (state to state)
        SpringValue {
            id: wFull
            target: pill.full
            stiffness: 380
            ratio: 0.8
        }
        SpringValue {
            id: pop
            target: win.popped ? 1 : 0.4
            stiffness: 800
            ratio: 0.6
        }

        x: win.sw - 24 - width
        y: 8 + 48 + 16   // just under the bar
        height: 72
        width: height + Math.max(0, wFull.value - height) * Math.max(0, k.value)
        radius: Motion.shapeFull
        color: Colors.surface_container_high
        clip: true
        scale: pop.value
        opacity: win.popped ? 1 : 0
        transformOrigin: Item.Right
        Behavior on opacity { Fade {} }

        HoverHandler { id: hover }

        ShapeBadge {
            id: mark
            x: (pill.height - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            width: 56
            height: 56
            shapeRest: "cookie9"
            shapeActive: "clover4"
            // morph = it arrived; turning = it is arriving
            active: win.fMode === "done"
            spinning: win.fMode === "receiving" && win.shown
            color: win.fMode === "failed" ? Colors.error_container : Colors.primary_container
            Behavior on color { ColorFade {} }
            Icon {
                anchors.centerIn: parent
                size: 24
                name: win.fMode === "message" ? "chat" : win.fMode === "done" ? "download_done" : win.deviceIcon
                color: win.fMode === "failed" ? Colors.on_error_container : Colors.on_primary_container
            }
        }

        Row {
            id: body
            x: mark.x + mark.width + 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 16
            opacity: Math.max(0, Math.min(1, k.value * 1.4 - 0.4))

            Column {
                id: words
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(380, Math.max(titleMeasure.implicitWidth, win.fMode === "receiving" ? 220 : subMeasure.implicitWidth))
                spacing: 4
                SwapText {
                    width: parent.width
                    role: "titleSmall"
                    emphasized: true
                    color: Colors.on_surface
                    elide: Text.ElideRight
                    value: win.title
                }
                // the second line: size / message / where, or the progress while the files arrive
                Item {
                    width: parent.width
                    height: 20
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        role: win.fMode === "message" ? "bodyMedium" : "labelMedium"
                        color: win.fMode === "failed" ? Colors.error : Colors.on_surface_variant
                        elide: Text.ElideRight
                        text: win.sub
                        opacity: win.fMode === "receiving" ? 0 : 1
                        Behavior on opacity { Fade {} }
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10
                        opacity: win.fMode === "receiving" ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        WavyProgress {
                            anchors.verticalCenter: parent.verticalCenter
                            width: words.width - amount.width - 10
                            thickness: 4
                            amplitude: 2
                            value: win.frac
                            waving: win.fMode === "receiving" && win.shown
                        }
                        StyledText {
                            id: amount
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            color: Colors.on_surface_variant
                            text: Math.round(win.frac * 100) + " %"
                        }
                    }
                }
                // measured in the weights they are drawn in, so the springing width never elides them
                StyledText { id: titleMeasure; visible: false; role: "titleSmall"; emphasized: true; text: win.title }
                StyledText { id: subMeasure; visible: false; role: win.fMode === "message" ? "bodyMedium" : "labelMedium"; text: win.sub }
            }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Button {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: win.fMode === "asking" || win.fMode === "receiving"
                    size: "xs"
                    style: "tonal"
                    text: win.fMode === "asking" ? "Decline" : "Cancel"
                    onClicked: win.fMode === "asking" ? LocalSend.decline() : LocalSend.cancel()
                }
                Button {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: win.fMode === "asking"
                    size: "xs"
                    style: "filled"
                    icon: "download"
                    text: "Accept"
                    onClicked: LocalSend.accept()
                }
                Button {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: win.fMode === "done"
                    size: "xs"
                    style: "filled"
                    icon: "folder_open"
                    text: "Show"
                    onClicked: LocalSend.show()
                }
                Button {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: win.fMode === "message"
                    size: "xs"
                    style: "filled"
                    icon: "content_copy"
                    text: "Copy"
                    onClicked: LocalSend.copyMessage()
                }
                Button {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: win.fMode === "failed" || win.fMode === "done" || win.fMode === "message"
                    size: "xs"
                    style: "text"
                    text: "Close"
                    onClicked: LocalSend.dismiss()
                }
            }
        }
    }
}
