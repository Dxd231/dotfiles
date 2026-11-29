//@ pragma AppId qs-tv
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services
import qs.Ui

// TV: the shell's 10-foot mode, run as its own Quickshell instance (tv/run.sh starts it and switches modes) so a
// libmpv or GPU fault can't take the bar down with it. One opaque full-screen overlay; leaving TV unmaps it but keeps
// the process. The desktop underneath is never changed. Ui/TvStage is all the content.
// Switching modes plays the splash (Ui/TvSplash), like SteamOS between Desktop and Game mode: in = snapshot of the
// desktop sinks → cover with the mode mark → (home's rows ready) the home rises; out = the home sinks under the
// cover → the cover recedes onto the live desktop. A hand-off inside TV mode (the manga reader, TvState.quick) only
// fades. The sections show real data (Services/TvData and its sources); QS_TV_DEMO=1 shows the phase 2a demo rows.
// QS_TV_HIDDEN=1 starts hidden; QS_TV_MAIN points the `tv shown` report at another shell ("none" = off).
ShellRoot {
    id: root
    // the phone remote's server (tv/scripts/remote.py) runs with the instance
    Component.onCompleted: TvRemote.start()

    PanelWindow {
        id: win

        // off → snap (grab the desktop) → sink (cover up, home loading) → rise → on; on → fall → out → off.
        // The quick path (TvState.quick) goes straight to rise, and from on to fall-less "drop".
        property string phase: "off"
        property bool quickOut: false

        function enter() {
            if (TvState.quick) {
                TvState.live = true;
                phase = "rise";
                return;
            }
            if (phase === "fall" || phase === "out") {
                // turned back mid-exit: the cover is up already
                splash.mode = "tv";
                splash.recede = false;
                hold.restart();
                phase = "sink";
                return;
            }
            splash.mode = "tv";
            splash.recede = false;
            splash.snapOn = true;
            phase = "snap";
            splash.grab();
            snapWait.restart();
        }
        function exit() {
            TvState.live = false;
            splash.snapOn = false;
            if (TvState.quick) {
                phase = "drop";
                return;
            }
            splash.mode = "desktop";
            splash.recede = false;
            phase = "fall";
            fallHold.restart();
        }
        function sinkNow() {
            if (phase !== "snap")
                return;
            phase = "sink";
            hold.restart();
            giveUp.restart();
        }
        // Home has rows to show (the splash waits for them, like SteamOS's boot to the library)
        readonly property bool homeReady: TvData.rows("home").length > 0
        onHomeReadyChanged: riseIfReady()
        function riseIfReady() {
            if (phase === "sink" && !hold.running && (homeReady || !giveUp.running)) {
                TvState.live = true;
                phase = "rise";
            }
        }

        Connections {
            target: TvState
            function onShownChanged() {
                if (TvState.shown)
                    win.enter();
                else
                    win.exit();
            }
        }
        Component.onCompleted: if (TvState.shown) enter()

        // the still of the desktop: taken on the first frame of the clear window, or skipped after 300 ms
        Connections {
            target: splash
            function onHasSnapshotChanged() { if (splash.hasSnapshot) win.sinkNow(); }
        }
        Timer {
            id: snapWait
            interval: 300
            onTriggered: win.sinkNow()
        }
        // the splash holds at least this long, and gives up waiting on the rows after giveUp
        Timer {
            id: hold
            interval: 900
            onTriggered: win.riseIfReady()
        }
        Timer {
            id: giveUp
            interval: 2400
            onTriggered: win.riseIfReady()
        }
        Timer {
            id: fallHold
            interval: 650
            onTriggered: if (win.phase === "fall") {
                splash.recede = true;
                win.phase = "out";
            }
        }

        // the home's open/close: the old reveal spring (backdrop settle, staggered entrance), only once live
        SpringValue {
            id: shownK
            target: win.phase === "rise" || win.phase === "on" ? 1 : 0
            stiffness: target > 0 ? 260 : 420
            ratio: 1
            epsilon: 0.002
            onValueChanged: {
                if (win.phase === "rise" && value > 0.98)
                    win.phase = "on";
                else if (win.phase === "drop" && value < 0.002)
                    win.phase = "off";
            }
        }
        // the splash: the desktop still sinking, then the cover
        SpringValue {
            id: sinkK
            target: win.phase === "sink" || win.phase === "snap" && splash.hasSnapshot ? 1 : 0
            stiffness: 300
            ratio: 1
            epsilon: 0.002
        }
        SpringValue {
            id: coverK
            target: win.phase === "sink" || win.phase === "fall" ? 1 : 0
            stiffness: win.phase === "rise" ? 180 : win.phase === "out" ? 220 : 260
            ratio: 1
            epsilon: 0.002
            onValueChanged: {
                if (win.phase === "out" && value < 0.002)
                    win.phase = "off";
                // the cover hides the desktop still for good: drop it, so the cover lifts onto the home only
                else if (win.phase === "sink" && value > 0.995)
                    splash.snapOn = false;
            }
        }
        onPhaseChanged: {
            if (phase === "off" || phase === "on")
                splash.snapOn = false;
        }

        // Parked over a game: mapped, drawing nothing, no input. Hyprland 0.57 draws a layer surface mapped while a
        // window is fullscreen at alpha 0 (memory: capture "Fullscreen"), so TV unmapped during a game came back
        // invisible over gamescope's window. Mapped from before the game's fullscreen, TV comes back over it at
        // once (over the main shell's black under the game, Modules/TvGameUnderlay.qml, once the game's window goes).
        readonly property bool parked: phase === "off" && !!TvGames.running
        visible: phase !== "off" || parked
        mask: parked ? noInput : null
        Region { id: noInput }
        screen: Quickshell.screens.find(s => s.name === Quickshell.env("QS_TV_OUTPUT")) ?? Quickshell.screens[0]
        anchors { left: true; right: true; top: true; bottom: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:tv"
        // the main shell's reader over TV takes the keys while it is open; a game takes them as TV steps aside
        // (TvState.handOff)
        WlrLayershell.keyboardFocus: TvState.shown && !TvState.reading && !TvState.handOff ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        // all of TV's content, under one parent so its HoverHandler sees every pointer move (a hovered item stops
        // hover from reaching its siblings below, never its parents): a real move (12 px from where the keys left
        // it) starts pointer mode; the scene moving under a resting pointer repeats the last position, which is no
        // move
        Item {
            id: inputRoot
            anchors.fill: parent
            property point _anchor: Qt.point(-1, -1)
            property point _last: Qt.point(-1, -1)
            Connections {
                target: TvState
                function onKeysDriven() { inputRoot._anchor = Qt.point(-1, -1); }
            }
            HoverHandler {
                onPointChanged: {
                    const p = point.scenePosition;
                    if (p.x === inputRoot._last.x && p.y === inputRoot._last.y)
                        return;
                    inputRoot._last = p;
                    if (TvState.pointerMode) {
                        TvState.pointerMoved();
                    } else if (inputRoot._anchor.x < 0) {
                        inputRoot._anchor = p;
                    } else if (Math.hypot(p.x - inputRoot._anchor.x, p.y - inputRoot._anchor.y) >= 12) {
                        TvState.pointerMoved();
                    }
                }
            }

            TvSplash {
                id: splash
                anchors.fill: parent
                screen: win.screen
                sink: sinkK.value
                cover: coverK.value
            }

            TvStage {
                anchors.fill: parent
                reveal: shownK.value
                opacity: Math.min(1, shownK.value * 1.4)
                visible: opacity > 0.002
            }

            // a game's loading screen (over the stage, under the sheets: its Stop question is TvConfirm); it fades
            // out with TV when the game's window steps TV aside
            TvGameLaunch {
                opacity: Math.min(1, shownK.value * 1.4)
            }

            // G-D2 game screenshot lightbox + L3 game return pill + M3 notification toast
            TvShotViewer {}
            TvSessionCard {}
            TvNotifToast {}

            // idle ambient screen (clock, gallery re-pan, interactive glanceable cards)
            TvAmbient {}

            // the sheets over everything (the player too): power, quick settings, notifications inbox,
            // Tonight's Vibe mood dial, Ask Gemini concierge, phone remote pairing, confirm, cheat sheet
            TvPower {}
            TvQuick {}
            TvNotifInbox {}
            TvMoodDial {}
            TvAskOverlay {}
            TvPair {}
            TvConfirm {}
            // the cheat sheet (?, F1, OK held)
            TvHelp {}

            TvVolume {}

            // the cursor shows only while the pointer drives (keys and the wheel hide it). It lives on this top
            // MouseArea, which takes no buttons, wheel or hover, so Qt picks its shape over everything under it.
            // The player page keeps its own cursor (m3e-mpv hides it when idle).
            MouseArea {
                anchors.fill: parent
                visible: !TvState.playerOpen
                acceptedButtons: Qt.NoButton
                cursorShape: TvState.pointerMode ? Qt.ArrowCursor : Qt.BlankCursor
            }
        }

        // every type role TV sets, plain, emphasized and Japanese, laid out once at start: the first switch otherwise
        // made each new size/weight/axes font engine (and the fallback fonts) mid-splash, ~160 ms in one frame
        Item {
            visible: false
            Repeater {
                model: ["displayLarge", "displayMedium", "displaySmall", "headlineLarge", "headlineMedium", "headlineSmall",
                    "titleLarge", "titleMedium", "labelLarge", "labelMedium", "labelSmall", "bodyLarge"]
                delegate: Item {
                    id: warm
                    required property string modelData
                    readonly property string sample: "東方天空璋 漢字 ひらがな カタカナ 〜～ Tiếng Việt ệặữỗờạ 0123456789 · %"
                    StyledText { role: warm.modelData; text: warm.sample }
                    StyledText { role: warm.modelData; emphasized: true; text: warm.sample }
                    StyledText { role: warm.modelData; jp: true; text: warm.sample }
                    StyledText { role: warm.modelData; jp: true; emphasized: true; text: warm.sample }
                }
            }
        }
    }
}
