pragma ComponentBehavior: Bound
//@ pragma UseQApplication
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import QtQuick
import qs
import qs.Services
import qs.Components
import "./Modules"

ShellRoot {
    id: shell

    // so the capture card can toast (Undo after a delete) however the capture was started or adopted
    Component.onCompleted: {
        Capture.toast = copyToast;
        Session.toast = copyToast;
        Desktop.toast = copyToast;
        Launcher.toast = copyToast;
        Clipboard.toast = copyToast;
        Health.refresh();   // singletons load on first use; this one only serves `qs ipc call health ...`
        MemWatch.sample();   // first sample, which also starts the leak watch
        Manga.request({ op: "ping" });   // wakes the manga helper: it scans the library and writes manga.json for the shelf and heatmap
    }

    // Preferred player first, otherwise any playing/paused one.
    property string preferredPlayer: "spotify"
    readonly property var activePlayer: {
        let found = null;
        for (const p of Mpris.players.values) {
            if (p.identity.toLowerCase() === preferredPlayer)
                return p;
            if (p.playbackState === MprisPlaybackState.Playing || p.playbackState === MprisPlaybackState.Paused)
                found = p;
        }
        // no MPRIS player: Soloist (labelled Spotify) stands in
        return found ?? (Soloist.usable ? Soloist.player : null);
    }

    Bar {
        id: bar
        player: shell.activePlayer
        notifications: notifications
        calendarPopup: calendarPopup
        focusPopup: focusPopup
        alarmPopup: alarmPopup
        tasksPopup: taskPopup
        tasksQuickMenu: taskQuickMenu
        immersionPopup: immersionPopup
        ankiPopup: ankiPopup
        wellbeingPopup: wellbeingPopup
        systemStatusPopup: systemStatusPopup
        volumePopup: volumePopup
        albumPopup: albumPopup
        powerMenu: powerMenu
    }

    CalendarPopup {
        id: calendarPopup
        anchorItem: bar.clockDateAnchor
    }

    FocusPopup {
        id: focusPopup
        anchorItem: bar.clockFocusAnchor
    }

    AlarmPopup {
        id: alarmPopup
        anchorItem: bar.clockTimeAnchor
    }

    TaskPopup {
        id: taskPopup
        anchorItem: bar.tasksChip
        copyToast: copyToast
    }

    TaskQuickMenu {
        id: taskQuickMenu
        anchorItem: bar.tasksChip
    }

    ImmersionPopup {
        id: immersionPopup
        anchorItem: bar.immersionChip
        copyToast: copyToast
    }

    // opened from mpv (Alt+j), not from a bar item
    JimakuPopup {
        id: jimakuPopup
    }

    AnkiPopup {
        id: ankiPopup
        anchorItem: bar.ankiChip
    }

    WellbeingPopup {
        id: wellbeingPopup
        anchorItem: bar.wellbeingChip
    }

    BreakCard {}

    SystemStatusPopup {
        id: systemStatusPopup
        anchorItem: bar.statsChip
    }

    VolumePopup {
        id: volumePopup
        anchorItem: bar.volumeModule
    }

    MprisPopup {
        id: albumPopup
        anchorItem: bar.mediaChip
        player: shell.activePlayer
        hasPlayer: !!shell.activePlayer
    }

    Notifications {
        id: notifications
        controlCenter: controlCenter
    }

    ControlCenter {
        id: controlCenter
        notifications: notifications
        powerMenu: powerMenu
        activePlayer: shell.activePlayer
        inhibitModule: IdleInhibit
    }

    LockScreen {
        id: lockScreen
    }
    Binding {
        target: Session
        property: "blocked"
        value: lockScreen.locked
    }
    Binding {
        target: Wellbeing
        property: "locked"
        value: lockScreen.locked
    }

    SnapPreview {}
    SnapLayouts {}
    SnapAssist {
        dock: appdock
    }

    AppDock {
        id: appdock
        launcher: appLauncher
        missionControl: missionControl
    }

    AppLauncher {
        id: appLauncher
        dock: appdock
    }

    AppSwitcher {
        id: appSwitcher
        dock: appdock
        missionControl: missionControl
    }
    // driven by the SUPER+Tab submap in keybinds.lua: `id` names the session, `steps` is the running total
    IpcHandler {
        target: "switcher"
        function step(id: string, steps: int): void { appSwitcher.step(id, steps); }
        function commit(id: string, steps: int): void { appSwitcher.commit(id, steps); }
        function cancel(id: string, steps: int): void { appSwitcher.cancel(id); }
        function act(id: string, steps: int, what: string): void { appSwitcher.act(id, steps, what); }
        function cycleApp(): void { appSwitcher.cycleApp(); }
    }

    MissionControl {
        id: missionControl
        dock: appdock
    }
    IpcHandler {
        target: "mission"
        function toggle(): void { missionControl.toggle(); }
        function open(): void { missionControl.open(); }
        // App Exposé: one app's windows from every workspace, e.g. `qs ipc call mission app kitty`
        function app(cls: string): void { missionControl.openApp([], cls); }
        function focusedApp(): void { missionControl.toggleFocusedApp(); }
        function close(): void { missionControl.close(); }
    }

    // top-left: notification center, top-right: Mission Control, bottom-left: show desktop, bottom-right: shelf
    HotCorners {
        notifications: notifications
        missionControl: missionControl
        shelf: shelf
    }

    ClipboardManager {
        copyToast: copyToast
    }

    PowerMenu {
        id: powerMenu
        lockScreen: lockScreen
    }

    SessionRestoreCard {}

    ClosingApps {}

    WallpaperSwitcher { toast: copyToast; lockScreen: lockScreen }

    ShelfPanel {
        id: shelf
    }

    KeybindsPanel {}

    Blackboard {}


    DesktopWidgets {}

    // rarely-open views are built while wanted and freed 2 min after they close (Components/Lazy.qml)
    Lazy {
        id: mangaLazy
        want: Manga.open
        MangaReader { armed: mangaLazy.live }
    }

    Lazy {
        id: ankiLazy
        want: AnkiReview.open
        AnkiView { armed: ankiLazy.live }
    }
    Lazy {
        id: ankiToastLazy
        want: AnkiReview.toastShown
        AnkiLearnToast { armed: ankiToastLazy.live }
    }
    // LocalSend coming in (Services/LocalSend owns the receiver; the card asks / shows progress / Show)
    Lazy {
        id: localSendLazy
        want: LocalSend.cardShown
        LocalSendCard { armed: localSendLazy.live }
    }

    Lazy {
        id: spotifyLazy
        want: Spotify.open
        SpotifyView { armed: spotifyLazy.live }
    }

    ClawdFloat { player: shell.activePlayer }
    // one lyrics fetch for the popup's viewer and the now-playing widget; the Spotify player shows Soloist's
    Binding { target: Lyrics; property: "player"; value: Spotify.open && Soloist.usable ? Soloist.player : shell.activePlayer }

    OnScreenDisplay {
        volumePopup: volumePopup
    }

    CopyToast {
        id: copyToast
    }

    Lazy {
        id: ocrOverlayLazy
        want: Ocr.phase === "selecting"
        OcrOverlay { armed: ocrOverlayLazy.live }
    }
    Lazy {
        id: ocrCardLazy
        want: Ocr.phase === "warming" || Ocr.phase === "running" || Ocr.phase === "done" || Ocr.phase === "error"
        OcrCard { armed: ocrCardLazy.live }
    }
    // OCR: snip a region (auto engine), read the last region again, OCR the clipboard image
    // Font set (Google Sans Flex vs classic static Google Sans), saved across restarts
    FileView {
        id: fontStore
        path: Paths.state + "/fontset"
        printErrors: false
        onLoaded: {
            const v = text().trim();
            if (v === "flex" || v === "classic")
                Typography.fontSet = v;
        }
    }
    IpcHandler {
        target: "font"
        function select(name: string): void {
            if (name !== "flex" && name !== "classic")
                return;
            Typography.fontSet = name;
            fontStore.setText(name);
        }
        function toggle(): void { select(Typography.flex ? "classic" : "flex"); }
        function get(): string { return Typography.fontSet; }
    }

    IpcHandler {
        target: "desktop"
        function toggle(): void { Desktop.toggle(); }
        function set(mode: string): void { Desktop.set(mode); }
        // the focused workspace's mode
        function mode(): string { return Desktop.mode; }
        // every workspace's mode, as JSON
        function modes(): string { return JSON.stringify(Desktop.modes); }
        function minimize(): void { Desktop.minimize(""); }
        function fill(): void { Desktop.fill(""); }
        function hide(): void { Desktop.hideApp(""); }
        function hideOthers(): void { Desktop.hideOthers(); }
        function showDesktop(): void { Desktop.showDesktop(); }
        // left right up down center restore
        function tile(dir: string): void { Desktop.tile(dir); }
        function dragStart(): void { Desktop.dragStart(); }
        function dragEnd(): void { Desktop.dragEnd(); }
        function restore(): void {
            const addrs = Object.keys(Desktop.minimized);
            if (addrs.length > 0)
                Desktop.restore(addrs[addrs.length - 1]);
        }
    }

    IpcHandler {
        target: "ocr"
        function snip(): void { Ocr.toast = copyToast; Ocr.snip(); }
        function again(): void { Ocr.toast = copyToast; Ocr.again(); }
        function clipboard(): void { Ocr.toast = copyToast; Ocr.clipboard(); }
        function dismiss(): void { Ocr.cancel(); Ocr.dismiss(); }
        function warm(engine: string): void { Ocr.warm(engine); }
        function region(x: int, y: int, w: int, h: int): void { Ocr.setRegion(x, y, w, h); }
        function rerun(engine: string): void { Ocr.rerun(engine); }
        function clear(): void { Ocr.clearHistory(); }
        function dialogue(): void { Ocr.toast = copyToast; Ocr.dialogue(); }
        function forget(): void { Ocr.toast = copyToast; Ocr.forget(); }
        function demo(text: string): void { Ocr.demo(text); }
        function demoError(text: string): void { Ocr.demoError(text); }
        function history(): void { Ocr.historyOpen = !Ocr.historyOpen; }
        function stop(): void { Ocr.stopEngines(); }
        function state(): string {
            return JSON.stringify({ phase: Ocr.phase, engine: Ocr.current ? Ocr.current.engine : "", result: Ocr.result, error: Ocr.errorText,
                                    manga: Ocr.mangaReady, paddle: Ocr.paddleReady, region: Ocr.lastRegion, history: Ocr.history.length,
                                    blocks: Ocr.blocks.length, detecting: Ocr.detecting, windowKey: Ocr.windowKey, windowRegion: Ocr.windowRegion,
                                    hooker: Ocr.relayUp, kind: Ocr.startKind, mangaModel: Ocr.mangaModel });
        }
        function last(): string { return Ocr.history.length > 0 ? Ocr.history[0].text : ""; }
    }

    Lazy {
        id: captureOverlayLazy
        want: Capture.phase === "selecting"
        CaptureOverlay { armed: captureOverlayLazy.live }
    }
    Lazy {
        id: captureCardLazy
        want: Capture.cardShown
        CaptureCard { armed: captureCardLazy.live }
    }
    RecordingToast {}
    CaptureGrabber {}
    // screenshots and recordings: the picker, direct shots, and the recorder
    IpcHandler {
        target: "capture"
        function open(): void { Capture.toast = copyToast; Capture.open(null, null); }
        function photo(): void { Capture.toast = copyToast; Capture.open("photo", null); }
        function video(): void { Capture.toast = copyToast; Capture.open("video", null); }
        function region(): void { Capture.toast = copyToast; Capture.open(null, "region"); }
        function pick(mode: string, target: string): void { Capture.toast = copyToast; Capture.open(mode, target); }
        function screen(): void { Capture.toast = copyToast; Capture.quick("photo", "screen"); }
        function window(): void { Capture.toast = copyToast; Capture.quick("photo", "window"); }
        function workspace(): void { Capture.toast = copyToast; Capture.quick("photo", "workspace"); }
        function workspaceOf(id: int): void { Capture.toast = copyToast; Capture.quick("photo", "workspace", id); }
        function windowOf(address: string): void { Capture.toast = copyToast; Capture.quick("photo", "window", address); }
        function record(): void { Capture.toast = copyToast; Capture.toggleRecording(); }
        function recordScreen(): void { Capture.toast = copyToast; Capture.quick("video", "screen"); }
        function recordWindow(): void { Capture.toast = copyToast; Capture.quick("video", "window"); }
        function stop(): void { Capture.stopRecording(); }
        // shows the "recording started" toast without recording (kind: rec | replay)
        function toast(kind: string): void { if (kind === "replay") Capture.replayBegan(); else Capture.recordingBegan(); }
        function replay(): void { Capture.toast = copyToast; Capture.toggleReplay(); }
        function saveReplay(): void { Capture.toast = copyToast; Capture.saveReplay(); }
        function pause(): void { Capture.pauseRecording(); }
        function cancel(): void { Capture.cancel(); Capture.dismissCard(); }
        // the screen-share picker for xdg-desktop-portal-hyprland (Picker/run.sh); the choice is written to `out`
        function share(out: string): void { Capture.toast = copyToast; Capture.share(out); }
        function state(): string {
            return JSON.stringify({ phase: Capture.phase, mode: Capture.mode, target: Capture.target, recording: Capture.recording, paused: Capture.recPaused,
                                    elapsed: Capture.elapsed, file: Capture.recFile, windows: Capture.windows.length, workspaces: Capture.workspaces.length,
                                    last: Capture.last, card: Capture.cardShown, delay: Capture.delay, pointer: Capture.pointer, audio: Capture.audio });
        }
    }
}
