pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

// Spotify Soloist (official headless Connect client, run by soloistd) as a stand-in for an MPRIS player.
// Events come from `soloist ctl trace`, commands go through `soloist ctl <cmd>`; both find the WebSocket
// through the ws.port file, which changes on every Soloist restart, so a dead trace is simply retried.
// `player` mirrors the MprisPlayer properties the music panel, chip, Lyrics and Clawd read, and is labelled
// "Spotify". shell.qml hands it out only when no real MPRIS player is playing or paused.
Singleton {
    id: root

    readonly property string bin: Quickshell.env("HOME") + "/.local/share/soloistd/bin/soloist"

    property bool connected: false      // trace is attached to the WebSocket
    property bool loggedIn: false
    property bool isActive: false       // Soloist is the Connect device that plays
    property bool hasTrack: false
    property string trackUri: ""
    property string contextUri: ""      // the album / playlist it plays from
    property string contextName: ""
    // something the panel can show: a track that is playing or paused
    readonly property bool usable: connected && hasTrack && player.playbackState !== MprisPlaybackState.Stopped

    // the overlay's "Restart Soloist": soloistd never retries a failed login itself, a restart does
    property bool restarting: false
    function restart() {
        restarting = true;
        restartGiveUp.restart();
        // the old trace ends with the old process and the 5 s retry finds the new port
        Quickshell.execDetached(["systemctl", "--user", "restart", "soloistd.service"]);
    }
    onConnectedChanged: if (connected) restarting = false
    onLoggedInChanged: if (loggedIn) restarting = false
    Timer {
        id: restartGiveUp
        interval: 20000
        onTriggered: root.restarting = false
    }

    // commands run one at a time in order: exec() kills a running one, which lost the seek of a
    // seek-then-play (the music panel's disc scrub)
    property var pending: []
    function send(command) {
        pending.push(command);
        if (!cmd.running)
            cmd.exec({ command: pending.shift() });
    }
    function run(args) {
        send([root.bin, "ctl"].concat(args));
    }
    // jump `n` tracks ahead (to a row of the queue): Soloist has no "skip to", so it is n nexts in one process
    function skip(n) {
        if (n <= 1) {
            run(["next"]);
            return;
        }
        send(["sh", "-c", 'for i in $(seq "$2"); do "$1" ctl next || exit; done', "sh", root.bin, String(n)]);
    }

    readonly property QtObject player: QtObject {
        id: p

        readonly property string identity: "Spotify"
        property string trackTitle: ""
        property string trackArtist: ""
        property string trackAlbum: ""
        property string trackArtUrl: ""
        property real length: 0                 // seconds
        property int playbackState: MprisPlaybackState.Stopped
        property real position: 0               // seconds; writing it seeks
        property real volume: 0.4
        property bool shuffle: false
        property int loopState: MprisLoopState.None

        readonly property bool canControl: root.connected
        readonly property bool canPlay: root.connected
        readonly property bool canPause: root.connected
        readonly property bool canTogglePlaying: root.connected
        readonly property bool canGoNext: root.connected
        readonly property bool canGoPrevious: root.connected
        readonly property bool shuffleSupported: true
        readonly property bool loopSupported: true

        // writes that come from Soloist itself must not be sent back as commands
        property bool internal: false
        property real anchorPos: 0
        property real anchorAt: 0
        property real lastSet: -1       // the popup also calls positionChanged() to repaint: an unchanged value is no seek

        function play() { root.run(["play"]); }
        function pause() { root.run(["pause"]); }
        function togglePlaying() { root.run([playbackState === MprisPlaybackState.Playing ? "pause" : "play"]); }
        function next() { root.run(["next"]); }
        function previous() { root.run(["prev"]); }

        function setFromSoloist(prop, value) {
            internal = true;
            p[prop] = value;
            if (prop === "position")
                lastSet = value;
            internal = false;
        }

        onPositionChanged: {
            if (internal || position === lastSet)
                return;
            anchorPos = position;
            anchorAt = Date.now();
            root.run(["seek", String(Math.round(position * 1000))]);
        }
        onVolumeChanged: if (!internal) root.run(["volume", String(Math.round(volume * 100))])
        onShuffleChanged: if (!internal) root.run(["shuffle", shuffle ? "on" : "off"])
        onLoopStateChanged: if (!internal)
            root.run(["repeat", loopState === MprisLoopState.Track ? "track" : loopState === MprisLoopState.Playlist ? "context" : "off"])
    }

    function pickCover(list) {
        const want = ["large", "default", "small"];
        for (const s of want) {
            for (const c of list || []) {
                if (c.size === s)
                    return c.url;
            }
        }
        return list && list.length ? list[0].url : "";
    }

    function apply(ev) {
        if (ev.type === "auth_state") {
            root.loggedIn = !!ev.logged_in;
            root.isActive = !!ev.is_active;
            return;
        }
        if (ev.type !== "playback_state")
            return;
        const item = ev.item;
        const dec = item && item.decorations ? item.decorations : {};
        root.hasTrack = !!item;
        root.trackUri = item ? item.uri : "";
        const ctx = ev.context;
        root.contextUri = ctx ? ctx.uri || "" : "";
        root.contextName = ctx && ctx.decorations && ctx.decorations.identity ? ctx.decorations.identity.name : "";
        root.isActive = !!ev.is_active;
        p.trackTitle = dec.identity ? dec.identity.name : "";
        p.trackArtist = (dec.creators || []).map(c => c.entity.decorations.identity.name).join(", ");
        p.trackAlbum = dec.parent && dec.parent.entity.decorations ? dec.parent.entity.decorations.identity.name : "";
        p.trackArtUrl = dec.visual_identity ? root.pickCover(dec.visual_identity.cover) : "";
        p.setFromSoloist("length", dec.playback ? dec.playback.duration_ms / 1000 : 0);
        p.playbackState = !item ? MprisPlaybackState.Stopped
            : ev.status === "playing" ? MprisPlaybackState.Playing : MprisPlaybackState.Paused;
        const pos = ev.position ? ev.position.position_ms / 1000 : 0;
        // position_ms is sampled at timestamp_ms; a playing track has moved on by now
        const age = ev.position && ev.status === "playing" ? Math.max(0, (Date.now() - ev.position.timestamp_ms) / 1000) : 0;
        p.anchorPos = pos + Math.min(age, 2);
        p.anchorAt = Date.now();
        p.setFromSoloist("position", p.anchorPos);
        if (ev.volume !== undefined)
            p.setFromSoloist("volume", ev.volume / 100);
        if (ev.options) {
            p.setFromSoloist("shuffle", !!ev.options.shuffle);
            p.setFromSoloist("loopState", ev.options.repeat === "track" ? MprisLoopState.Track
                : ev.options.repeat === "context" ? MprisLoopState.Playlist : MprisLoopState.None);
        }
    }

    // Soloist sends no position ticks while playing: advance the anchor, like the popup's own 250 ms poll
    Timer {
        running: p.playbackState === MprisPlaybackState.Playing
        interval: 250
        repeat: true
        onTriggered: p.setFromSoloist("position", Math.min(p.length || Infinity, p.anchorPos + (Date.now() - p.anchorAt) / 1000))
    }

    // `trace` only reports changes, so after a shell reload nothing arrives until the next one: ask for the state now
    Process {
        id: nowProc
        running: true
        command: [root.bin, "ctl", "now", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (!root.hasTrack) {
                        root.connected = true;
                        root.apply(JSON.parse(text));
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: trace
        running: true
        command: [root.bin, "ctl", "trace"]
        stdout: SplitParser {
            onRead: line => {
                const at = line.indexOf("{");
                if (at < 0)
                    return;
                try {
                    root.connected = true;   // the "connected to" banner goes to stderr: the first event proves the link
                    root.apply(JSON.parse(line.slice(at)));
                } catch (e) {
                    console.warn("Soloist: bad event:", e);
                }
            }
        }
        onExited: {
            root.connected = false;
            root.hasTrack = false;
            p.playbackState = MprisPlaybackState.Stopped;
            retry.start();
        }
    }

    // Soloist not running, or restarted on a new port: look again
    Timer {
        id: retry
        interval: 5000
        onTriggered: trace.running = true
    }

    Process {
        id: cmd
        // next turn of the event loop, once this process is fully down
        onExited: Qt.callLater(() => {
            if (root.pending.length && !cmd.running)
                cmd.exec({ command: root.pending.shift() });
        })
    }
}
