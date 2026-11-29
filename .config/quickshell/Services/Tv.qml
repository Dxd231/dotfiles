pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Services

// The main shell's side of TV mode. TV itself is its own Quickshell instance (tv/shell.qml), a full-screen
// overlay and a mode of its own (like SteamOS's Game mode); it tells the shell when it is up, so the shell's own
// overlays (notification popups, the volume OSD, hot corners, desktop widgets)
// stand down underneath it. A shell (re)started under TV asks it once.
// Manga read from TV opens here, in the shell's own reader (`read`), over TV: TV stays up underneath and lets go of
// the keyboard; the reader closing tells TV (`tv readerClosed`). TV's Home key closes the reader (`closeReader`).
// TV's power menu acts through here too (`power`): lock and sleep over TV, and restart / shut down / log out through
// the shell's own Power flow (every app asked to close first); TV steps aside for its closing card and comes back
// when the action is cancelled.
// TV's Home shows the song playing here (the bar's player: MPRIS or Soloist): while TV is up, the song is pushed
// to it over its IPC (`tv song <json>`) whenever the track or play state changes, never polled; TV extrapolates the
// position itself. OK on TV's tile comes back as `songToggle`.
Singleton {
    id: tv

    property bool up: false
    // a TV game's workspace is shown (tv/scripts/game_watch.py's `tvgame`): the bar and dock step away and
    // Modules/TvGameUnderlay draws black under the game, so a game quitting shows no desktop before TV is back
    // TV's running game's art (`tv game`): { backdrop, logo, title } or null
    property var game: null
    readonly property bool gameWs: (Hyprland.focusedWorkspace?.name ?? "") === "tvgame"
    // the reader is open for TV
    property bool reading: false

    // a power action from TV is on (Power's closing card instead of TV)
    property bool powering: false

    // the bar's player (shell.qml binds it)
    property var player: null
    readonly property string _song: {
        const p = player;
        if (!p)
            return "";
        return JSON.stringify({ title: p.trackTitle || "", artist: p.trackArtist || "", album: p.trackAlbum || "",
            art: p.trackArtUrl || "", length: p.length || 0, from: p.identity || "",
            playing: p.playbackState === MprisPlaybackState.Playing });
    }
    on_SongChanged: if (up) songPush.restart()
    // a burst of changes (a new track sets title, artist, art and length one by one) goes over as one call
    Timer {
        id: songPush
        interval: 250
        onTriggered: {
            let o = null;
            try {
                o = tv._song ? JSON.parse(tv._song) : null;
            } catch (e) {}
            if (o && o.title)
                Object.assign(o, { position: tv.player ? tv.player.position || 0 : 0, at: Date.now() });
            Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir + "/tv/shell.qml", "call", "tv", "song",
                o && o.title ? JSON.stringify(o) : "{}"]);
        }
    }

    onUpChanged: {
        if (up)
            songPush.restart();
        if (up && reading) {
            reading = false;
            Manga.hide();
        }
        // TV came back by itself (SUPER+SHIFT+T) while the apps were closing: the action is off
        if (up && powering) {
            powering = false;
            if (Power.closing)
                Power.cancel();
        }
    }

    // kind: lock | sleep | logout | reboot | poweroff. false = TV stays (nothing to step aside for)
    function power(kind) {
        switch (kind) {
        case "lock":
            Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir + "/shell.qml", "call", "lockscreen", "lock"]);
            return false;
        case "sleep":
            // lock first, then sleep once the lock surface is up (as the desktop power menu does)
            Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir + "/shell.qml", "call", "lockscreen", "lock"]);
            sleepAfterLock.restart();
            return false;
        case "logout":
        case "reboot":
        case "poweroff":
            if (Power.closing)
                return false;
            powering = true;
            // a test (`qs ipc call power dryrun true`): no window is asked to close (an app id nothing has), the
            // closing card shows, a notification stands in for the command, and TV comes back
            if (Power.dryRun && Power.testApp === "")
                Power.testApp = "qs-tv-dry-run";
            Power.run(kind);
            return true;
        }
        return false;
    }
    Timer {
        id: sleepAfterLock
        interval: 1000
        onTriggered: Quickshell.execDetached(Power.dryRun ? ["notify-send", "power: sleep"] : ["systemctl", "suspend"])
    }
    Connections {
        target: Power
        function onClosingChanged() {
            if (Power.closing || !tv.powering)
                return;
            tv.powering = false;
            backToTv.running = true;
        }
    }

    Connections {
        target: Manga
        function onOpenChanged() {
            if (Manga.open || !tv.reading)
                return;
            tv.reading = false;
            Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir + "/tv/shell.qml", "call", "tv", "readerClosed"]);
        }
    }
    Process {
        running: true
        command: ["qs", "ipc", "-p", Quickshell.shellDir + "/tv/shell.qml", "call", "tv", "state"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const st = JSON.parse(text);
                    tv.up = st.shown === true;
                    tv.game = st.game ? JSON.parse(st.game) : null;
                } catch (e) {}
            }
        }
    }
    Process {
        id: backToTv
        command: [Quickshell.shellDir + "/tv/run.sh", "show"]
    }

    IpcHandler {
        target: "tv"
        // called by the TV instance as it shows and hides
        function shown(on: bool): void { tv.up = on; }
        // TV's running game ({ backdrop, logo, title } as JSON, "" = none), for Modules/TvGameUnderlay
        function game(art: string): void {
            try {
                tv.game = art && art !== "none" ? JSON.parse(art) : null;
            } catch (e) {
                tv.game = null;
            }
        }
        // TV hands a manga volume to the reader
        function read(vol: int): void {
            tv.reading = true;
            Manga.show(vol);
        }
        // TV's Home key over the reader
        function closeReader(): void { if (tv.reading) Manga.hide(); }
        // TV's power menu: lock | sleep | logout | reboot | poweroff; "away" = TV steps aside (Power's closing card)
        function power(kind: string): string { return tv.power(kind) ? "away" : "stay"; }
        // TV's quick settings: keep the screen awake (the bar's inhibitor, indefinitely) or not
        function keepAwake(on: bool): void { if (IdleInhibit.active !== on) IdleInhibit.toggleActive(); }
        function getKeepAwake(): bool { return IdleInhibit.active; }
        // TV's Home song tile: play / pause the bar's player
        function songToggle(): void { if (tv.player && tv.player.canTogglePlaying) tv.player.togglePlaying(); }
        function state(): string { return JSON.stringify({ up: tv.up, reading: tv.reading, powering: tv.powering }); }
    }
}
