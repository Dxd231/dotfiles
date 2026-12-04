//@ pragma AppId qs-welcome
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components

// The welcome screen after SDDM, its own tiny Quickshell instance (qs -n -p welcome/shell.qml, started first
// by welcome/run.sh from hypr/autostart.lua) so it is on screen long before the main shell has built the bar.
// It wears SDDM's backdrop (state/bg.jpg blurred at 0.45 / max 48 under the 35 % surface scrim + ShapeField,
// matching sddm/Main.qml), so the hand-off from the login screen is the card dissolving while the greeting stays.
// It stays until the main shell and the wallpaper are up (and at least `minMs`, at most `capMs`), then fades
// away and the instance exits. No keyboard, no skip. IPC `welcome leave|state`; QS_WELCOME_HOLD=1 keeps it up
// for looking at (leave over IPC) and skips the readiness probe.
ShellRoot {
    id: root

    readonly property bool hold: Quickshell.env("QS_WELCOME_HOLD") === "1"
    readonly property int minMs: 2500
    readonly property int capMs: 12000
    readonly property string user: Quickshell.env("USER")

    property bool ready: false      // the main shell is running and the wallpaper daemon has a picture up
    property bool minDone: false
    property bool forced: false     // IPC leave, or the cap
    readonly property bool leaving: forced || (!hold && ready && minDone)

    // SDDM's own picture first (same blur, so the two match to the pixel); the current wallpaper if the theme
    // has none
    readonly property string sddmBg: "file:///usr/share/sddm/themes/quickshell/state/bg.jpg"
    property string wallpaper: sddmBg

    FileView {
        id: current
        path: Paths.state + "/current-wallpaper"
    }

    Timer { interval: root.minMs; running: true; onTriggered: root.minDone = true }
    Timer { interval: root.capMs; running: !root.hold; onTriggered: root.forced = true }

    // ready = the wallpaper is up (the wallpaper daemon's shown file has a line, or awww shows a picture when the
    // daemon has handed over to it) and the main shell has an instance; then a short settle so the bar's
    // entrance has started before the cover goes
    Process {
        id: probe
        command: ["sh", "-c", "{ [ -s \"${XDG_RUNTIME_DIR:-/tmp}/qs-wallpaper/shown\" ] || awww query 2>/dev/null | grep -q 'currently displaying'; } && qs list --all 2>/dev/null | grep -q 'Config path: .*/quickshell/shell.qml$'"]
        onExited: code => {
            if (code === 0)
                settle.start();
        }
    }
    Timer {
        interval: 400
        repeat: true
        running: !root.hold && !root.ready && !settle.running
        triggeredOnStart: true
        onTriggered: if (!probe.running) probe.running = true
    }
    Timer { id: settle; interval: 700; onTriggered: root.ready = true }

    // quit once the fade has finished
    Timer { interval: 900; running: root.leaving; onTriggered: Qt.quit() }

    IpcHandler {
        target: "welcome"
        function leave(): void { root.forced = true; }
        function state(): string {
            return JSON.stringify({ ready: root.ready, minDone: root.minDone, leaving: root.leaving, hold: root.hold });
        }
    }

    // how far the exit has gone, 0 → 1: a critically damped spring, no overshoot
    SpringValue {
        id: out
        target: root.leaving ? 1 : 0
        stiffness: 200
        ratio: 1
        epsilon: 0.002
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "quickshell:welcome"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"

            Item {
                id: stage
                anchors.fill: parent
                // the backdrop goes in the second part of the exit, after the greeting has started to leave
                opacity: 1 - Math.max(0, Math.min(1, (out.value - 0.3) / 0.7))

                // swallows the pointer: the cover is not click-through
                MouseArea { anchors.fill: parent }

                Backdrop { anchors.fill: parent }

                Image {
                    id: picture
                    anchors.fill: parent
                    source: root.wallpaper
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: false
                    onStatusChanged: {
                        if (status === Image.Error && root.wallpaper === root.sddmBg && current.text().trim() !== "")
                            root.wallpaper = "file://" + current.text().trim();
                    }
                }
                MultiEffect {
                    anchors.fill: parent
                    source: picture
                    visible: picture.status === Image.Ready
                    blurEnabled: true
                    blur: 0.45
                    blurMax: 48
                    autoPaddingEnabled: false
                    opacity: picture.status === Image.Ready ? 1 : 0
                    Behavior on opacity { Fade { speed: "default" } }
                }
                Rectangle {
                    anchors.fill: parent
                    color: Qt.alpha(Colors.surface, 0.35)
                    visible: picture.status === Image.Ready
                }

                ShapeField {
                    anchors.fill: parent
                    unlockT: out.value
                }

                Column {
                    id: content
                    anchors.centerIn: parent
                    spacing: 24
                    opacity: 1 - Math.min(1, out.value * 1.4)
                    scale: 1 + 0.06 * out.value

                    // editorial date + session eyebrow pill
                    Item {
                        width: eyebrowRow.implicitWidth + 32
                        height: 36
                        anchors.horizontalCenter: parent.horizontalCenter
                        Appear { delay: 40; lift: 12; frameSpring: true }

                        Elevation {
                            anchors.fill: parent
                            radius: height / 2
                            level: 2
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: Colors.secondary_container

                            Row {
                                id: eyebrowRow
                                anchors.centerIn: parent
                                spacing: 8
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    size: 16
                                    name: "calendar_today"
                                    color: Colors.on_secondary_container
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    preset: "badge"
                                    emphasized: true
                                    color: Colors.on_secondary_container
                                    text: Qt.formatDate(new Date(), "ddd, d MMM") + "  ·  Hyprland"
                                }
                            }
                        }
                    }

                    Item {
                        width: greetText.implicitWidth
                        height: greetText.implicitHeight
                        anchors.horizontalCenter: parent.horizontalCenter
                        Appear { delay: 120; lift: 16; frameSpring: true }
                        StyledText {
                            id: greetText
                            jp: true
                            role: "displayLarge"
                            emphasized: true
                            color: Colors.on_surface
                            text: {
                                const h = new Date().getHours();
                                const hello = h >= 5 && h < 11 ? "おはよう" : h >= 11 && h < 18 ? "こんにちは" : "こんばんは";
                                return root.user ? hello + "、" + root.user : hello;
                            }
                        }
                    }

                    Item {
                        width: 56
                        height: 56
                        anchors.horizontalCenter: parent.horizontalCenter
                        Appear { delay: 220; lift: 12; frameSpring: true }

                        Elevation {
                            anchors.fill: parent
                            radius: width / 2
                            level: 2
                        }
                        LoadingIndicator {
                            anchors.fill: parent
                            contained: true
                            containerColor: Colors.primary_container
                            color: Colors.on_primary_container
                            running: !root.leaving
                        }
                    }
                }
            }
        }
    }
}
