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
import "./Modules/TopBar"
import "./Modules/Music"
import "./Modules/Dock"
import "./Modules/Annotate"

ShellRoot {
    id: shell

    // so the capture card can toast (Undo after a delete) however the capture was started or adopted
    Component.onCompleted: {
        Capture.toast = copyToast;
        Session.toast = copyToast;
        Desktop.toast = copyToast;
        Launcher.toast = copyToast;
        Clipboard.toast = copyToast;
        Ocr.toast = copyToast;
        Annotate.toast = copyToast;
        Annotate.uiReady = true;
        Health.refresh();   // singletons load on first use; this one only serves `qs ipc call health ...`
        MemWatch.sample();   // first sample, which also starts the leak watch
        Manga.request({ op: "ping" });   // wakes the manga helper: it scans the library and writes manga.json for the shelf and heatmap
    }

    // Preferred player first (Spotify MPRIS or Soloist), otherwise any playing/paused MPRIS player.
    property string preferredPlayer: "spotify"
    property var pinnedPlayer: null
    readonly property var availablePlayers: {
        const list = [];
        let hasSpotify = false;
        for (const p of Mpris.players.values) {
            if (!p)
                continue;
            const id = (p.identity || "").toLowerCase();
            if (id === preferredPlayer) {
                list.unshift(p);
                hasSpotify = true;
            } else if (p.playbackState === MprisPlaybackState.Playing || p.playbackState === MprisPlaybackState.Paused) {
                list.push(p);
            }
        }
        if (!hasSpotify && Soloist.usable)
            list.unshift(Soloist.player);
        if (YtMusicPlayer.usable) {
            if (Music.activeSource === "ytmusic" || YtMusicPlayer.player.playbackState === MprisPlaybackState.Playing)
                list.unshift(YtMusicPlayer.player);
            else
                list.push(YtMusicPlayer.player);
        }
        return list;
    }
    readonly property var activePlayer: {
        const list = availablePlayers;
        if (pinnedPlayer && list.indexOf(pinnedPlayer) >= 0)
            return pinnedPlayer;
        return list.length > 0 ? list[0] : null;
    }
    function selectPlayer(p) {
        if (!p || availablePlayers.indexOf(p) < 0)
            return;
        pinnedPlayer = (p === availablePlayers[0]) ? null : p;
    }
    function cyclePlayer(dir) {
        const list = availablePlayers;
        if (list.length <= 1)
            return;
        const cur = list.indexOf(activePlayer);
        const next = (cur + (dir || 1) + list.length) % list.length;
        selectPlayer(list[next]);
    }

    TopBar {
        id: bar
        player: shell.activePlayer
        notifications: notifications
        controlCenter: controlCenter
        calendarPopup: calendarPopup
        focusPopup: focusPopup
        alarmPopup: alarmPopup
        volumePopup: volumePopup
        albumPopup: albumPopup
        tasksPopup: taskPopup
        tasksQuickMenu: taskQuickMenu
        hydrationPopup: hydrationPopup
        immersionPopup: immersionPopup
        ankiPopup: ankiPopup
        systemStatusPopup: systemStatusPopup
        powerMenu: powerMenu
        quickActions: quickActions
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

    HydrationPopup {
        id: hydrationPopup
        anchorItem: bar.hydrationChip
    }

    ImmersionPopup {
        id: immersionPopup
        anchorItem: bar.immersionChip
        copyToast: copyToast
        shelf: shelf
    }

    // opened from mpv (Alt+j), not from a bar item
    JimakuPopup {
        id: jimakuPopup
    }

    AnkiPopup {
        id: ankiPopup
        anchorItem: bar.ankiChip
    }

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
        players: shell.availablePlayers
        hasPlayer: !!shell.activePlayer
        onSelectPlayer: target => shell.selectPlayer(target)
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
        wallpaper: wallpaperSwitcher
    }

    // combined left shade: Quick Settings card on top, Notifications card below (bell / SUPER+C / SUPER+SHIFT+C / top-left hot corner)
    QuickSettingsPanel {
        controlCenter: controlCenter
        notifications: notifications
    }

    LockScreen {
        id: lockScreen
        notifications: notifications
    }
    Binding {
        target: Session
        property: "blocked"
        value: lockScreen.locked
    }
    SnapPreview {}
    SnapLayouts {}
    SnapAssist {}

    DockBar {
        id: appdock
        launcher: appLauncher
        missionControl: missionControl
    }

    AppLauncher {
        id: appLauncher
    }

    AppSwitcher {
        id: appSwitcher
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

    // top-left: notification center, top-right: shelf, bottom-left: show desktop, bottom-right: Mission Control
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

    QuickActionsMenu {
        id: quickActions
        copyToast: copyToast
        taskPopup: taskPopup
        alarmPopup: alarmPopup
        calendarPopup: calendarPopup
        blackboard: blackboard
    }

    SessionRestoreCard {}

    ClosingApps {}

    WallpaperSwitcher { id: wallpaperSwitcher; toast: copyToast; lockScreen: lockScreen }

    ShelfPanel {
        id: shelf
    }

    KeybindsPanel {}

    Blackboard {
        id: blackboard
    }


    DesktopWidgets {}

    // black under a TV game, over the bar/dock/widgets (after them: above them in the Top layer)
    TvGameUnderlay {}

    // rarely-open views are built on first use and then kept (Components/Lazy.qml; keepMs > 0 frees them after close)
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
        id: musicLazy
        want: Music.open
        MusicView { armed: musicLazy.live }
    }

    // one lyrics fetch for the popup's viewer and the now-playing widget; MusicView drives active engine
    Binding { target: Tv; property: "player"; value: shell.activePlayer }
    Binding { target: Lyrics; property: "player"; value: Music.open && Music.hasTrack ? Music.activePlayer : shell.activePlayer }
    Binding { target: MediaPalette; property: "useSpotify"; value: Soloist.usable && shell.activePlayer === Soloist.player }
    Binding { target: MediaPalette; property: "sourceUrl"; value: shell.activePlayer ? (shell.activePlayer.trackArtUrl ?? "") : "" }

    OnScreenDisplay {
        volumePopup: volumePopup
        controlCenter: controlCenter
    }

    LyricPill {}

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
    Lazy {
        id: annotateLazy
        want: Annotate.want
        AnnotateView { armed: annotateLazy.live }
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
        target: "music"
        function toggle(): void { Music.toggle(); }
        function open(): void { Music.openOn(""); }
        function close(): void { Music.close(); }
        function playPause(): void { Music.togglePlaying(); }
        function next(): void { Music.next(); }
        function prev(): void { Music.previous(); }
        function radio(): void { Music.startRadio(null); }
        // read the LibreWolf cookies again (after signing in to YouTube Music there)
        function reauth(): void { YtMusic.reauth(); }
        // switch YouTube Music Brand Account by pageId ("" = primary account), persisted in music.json
        function ytmProfile(pageId: string): void { Music.setYtmPageId(pageId); }
        function ytmAccounts(): string { YtMusic.loadAccounts(); return JSON.stringify(YtMusic.accounts); }
        function state(): string {
            return JSON.stringify({
                open: Music.open,
                page: Music.page,
                sourceFilter: Music.sourceFilter,
                activeSource: Music.currentSource,
                playing: Music.playing,
                track: Music.currentTrack,
                queueLen: Music.queue.length,
                queueIndex: Music.queueIndex,
                ytmAuth: YtMusic.authState,
                ytmUser: YtMusic.userName,
                ytmHandle: YtMusic.userHandle,
                ytmPageId: YtMusic.pageId,
                spotifyAuth: Spotify.authState
            });
        }
    }
    // Media keys: drive the bar's player. YT Music (own mpv) and Soloist aren't on D-Bus, so
    // playerctl can't reach them; keybinds.lua falls back to playerctl when the shell is down.
    IpcHandler {
        target: "media"
        function playPause(): string {
            const p = shell.activePlayer;
            if (!p) return "none";
            p.togglePlaying();
            return p.identity || "";
        }
        function next(): string {
            const p = shell.activePlayer;
            if (!p) return "none";
            p.next();
            return p.identity || "";
        }
        function previous(): string {
            const p = shell.activePlayer;
            if (!p) return "none";
            p.previous();
            return p.identity || "";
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
        // workspace mode overrides ("tiling"), as JSON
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
        function snip(): void { Ocr.snip(); }
        function again(): void { Ocr.again(); }
        function clipboard(): void { Ocr.clipboard(); }
        function dismiss(): void { Ocr.cancel(); Ocr.dismiss(); }
        function warm(engine: string): void { Ocr.warm(engine); }
        function region(x: int, y: int, w: int, h: int): void { Ocr.setRegion(x, y, w, h); }
        function rerun(engine: string): void { Ocr.rerun(engine); }
        function clear(): void { Ocr.clearHistory(); }
        function dialogue(): void { Ocr.dialogue(); }
        function forget(): void { Ocr.forget(); }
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
    DeskGlow {}
    // screenshots and recordings: the picker, direct shots, and the recorder
    IpcHandler {
        target: "capture"
        function open(): void { Capture.open(null, null); }
        function photo(): void { Capture.open("photo", null); }
        function video(): void { Capture.open("video", null); }
        function region(): void { Capture.open(null, "region"); }
        function pick(mode: string, target: string): void { Capture.open(mode, target); }
        function screen(): void { Capture.quick("photo", "screen"); }
        function window(): void { Capture.quick("photo", "window"); }
        function workspace(): void { Capture.quick("photo", "workspace"); }
        function workspaceOf(id: int): void { Capture.quick("photo", "workspace", id); }
        function windowOf(address: string): void { Capture.quick("photo", "window", address); }
        function record(): void { Capture.toggleRecording(); }
        function recordScreen(): void { Capture.quick("video", "screen"); }
        function recordWindow(): void { Capture.quick("video", "window"); }
        function stop(): void { Capture.stopRecording(); }
        // shows the "recording started" toast without recording (kind: rec | replay)
        function toast(kind: string): void { if (kind === "replay") Capture.replayBegan(); else Capture.recordingBegan(); }
        function replay(): void { Capture.toggleReplay(); }
        function saveReplay(): void { Capture.saveReplay(); }
        function pause(): void { Capture.pauseRecording(); }
        function cancel(): void { Capture.cancel(); Capture.dismissCard(); }
        // the screen-share picker for xdg-desktop-portal-hyprland (Picker/run.sh); the choice is written to `out`
        function share(out: string): void { Capture.share(out); }
        function state(): string {
            return JSON.stringify({ phase: Capture.phase, mode: Capture.mode, target: Capture.target, recording: Capture.recording, paused: Capture.recPaused,
                                    elapsed: Capture.elapsed, file: Capture.recFile, windows: Capture.windows.length, workspaces: Capture.workspaces.length,
                                    last: Capture.last, card: Capture.cardShown, delay: Capture.delay, pointer: Capture.pointer, audio: Capture.audio });
        }
    }
}
