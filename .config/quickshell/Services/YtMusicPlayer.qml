pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs

// Private headless mpv audio player for YouTube Music.
// Uses `--no-config --no-video --idle=yes` on its own socket ($XDG_RUNTIME_DIR/qs-music/mpv.sock)
// so it never collides with Services/Mpv.qml or immersion tracking.
// mpv runs detached (pid in mpv.pid), so music keeps playing across shell restarts: the current
// track is saved to state.json and a new shell reconnects to the socket and picks it up.
// Exposes an MPRIS-compatible `player` QtObject matching Services/Soloist.qml so TopBarMedia,
// MprisPopup, LyricPill, WidgetNowPlaying, LockView, and MediaPalette work identically for YTM.
Singleton {
    id: root

    readonly property string runtimeDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-music"
    readonly property string socketPath: runtimeDir + "/mpv.sock"
    readonly property string pidFile: runtimeDir + "/mpv.pid"

    property bool connected: false
    property bool hasTrack: false
    property bool loading: false
    property string trackId: ""
    property string trackUri: ""
    property var trackObj: null
    property var trackArtists: []

    readonly property bool usable: hasTrack && p.playbackState !== MprisPlaybackState.Stopped

    signal trackEnded()
    signal trackFailed()            // mpv couldn't play the stream (expired URL, network)
    signal nextRequested()
    signal previousRequested()
    signal replayRequested()        // play pressed after the queue ran out

    // the queue ran out: the last track stays shown, paused at 0; play asks Music to start it again
    property bool ended: false

    property var _pendingPlay: null   // { track, url, headers } queued while mpv starts
    property string _url: ""          // stream loaded in mpv: matched on reconnect
    property int _tries: 0            // socket connect attempts left
    property bool _restoring: false   // reconnecting to an mpv left by the previous shell

    // Starts mpv unless one from an earlier shell is still alive on our socket. setsid detaches it
    // from the shell's process group, so `qs kill` / a crash doesn't take the music with it.
    readonly property string _startScript: 'mkdir -p "$1"; pid=$(cat "$3" 2>/dev/null); '
        + 'if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && grep -qa -- "$2" "/proc/$pid/cmdline"; then exit 0; fi; '
        + 'rm -f "$2"; setsid mpv --no-config --no-video --audio-display=no --idle=yes --really-quiet '
        + '--demuxer-max-bytes=64MiB --volume="$4" --input-ipc-server="$2" </dev/null >/dev/null 2>&1 & echo $! > "$3"'

    function _ensureStarted() {
        if (connected || sock.running)
            return;
        const pct = String(Math.max(0, Math.min(100, Math.round(p.volume * 100))));
        Quickshell.execDetached(["sh", "-c", _startScript, "sh", runtimeDir, socketPath, pidFile, pct]);
        _connect(40);
    }

    function _connect(tries) {
        _tries = tries;
        if (!sock.running && !connectRetry.running)
            connectRetry.restart();
    }

    // ---- saved track (for the next shell) ----
    function _save() {
        stateFile.setText(JSON.stringify(hasTrack ? { track: trackObj, url: _url, ended: ended } : {}));
    }

    function _applyMeta(track) {
        trackObj = track;
        trackId = track.videoId || track.id || "";
        trackUri = track.uri || (trackId ? "ytm:track:" + trackId : "");
        trackArtists = track.artists || [];
        hasTrack = true;
        p.setInternal("trackTitle", track.title || "");
        p.setInternal("trackArtist", track.artist || "");
        p.setInternal("trackAlbum", track.album || "");
        p.setInternal("trackArtUrl", track.cover || track.coverUrl || "");
        p.setInternal("length", Number(track.duration) || 0);
    }

    // the socket answered: mpv either still has our stream loaded, or went idle while no shell was
    // listening (the track ended, or mpv was restarted)
    function _restore(path) {
        _restoring = false;
        const saved = stateFile.saved;
        if (!saved || !saved.track || hasTrack)
            return;
        _applyMeta(saved.track);
        _url = saved.url || "";
        if (!saved.ended && path && path === saved.url) {
            loading = false;
            send(["get_property", "pause"], 45);
            send(["get_property", "time-pos"], 42);
            // mpv reported the length before the saved track was applied, and a song from a list
            // without durations would keep length 0 (0:00 / 0:00, no progress): ask again
            send(["get_property", "duration"], 46);
            return;
        }
        // nothing playing any more: show it ended, and let Music move on if the track ran out
        finish();
        if (!saved.ended)
            trackEnded();
    }

    function send(cmdArgs, reqId) {
        if (!connected || !sock.running)
            return;
        const msg = { command: cmdArgs };
        if (reqId !== undefined)
            msg.request_id = reqId;
        sock.write(JSON.stringify(msg) + "\n");
    }

    // Load and play a resolved YTM stream URL with its normalized track metadata
    function loadTrack(track, streamUrl, headers) {
        if (!track || !streamUrl)
            return;
        loading = true;
        ended = false;
        _restoring = false;
        _url = streamUrl;
        _applyMeta(track);
        _save();
        p.anchorPos = 0;
        p.anchorAt = Date.now();
        p.setInternal("position", 0);
        p.setInternal("playbackState", MprisPlaybackState.Playing);

        if (!connected) {
            _pendingPlay = { track: track, url: streamUrl, headers: headers || {} };
            _ensureStarted();
            return;
        }
        _doLoad(streamUrl, headers || {});
    }

    function _doLoad(streamUrl, headers) {
        if (headers && headers["User-Agent"])
            send(["set_property", "user-agent", headers["User-Agent"]]);
        send(["set_property", "pause", false]);
        // a fresh mpv missed loop changes made while it was down
        send(["set_property", "loop-file", p.loopState === MprisLoopState.Track ? "inf" : "no"]);
        send(["loadfile", streamUrl, "replace"]);
    }

    // end of queue: keep the track shown, paused at the start
    function finish() {
        _pendingPlay = null;
        loading = false;
        ended = true;
        p.anchorPos = 0;
        p.anchorAt = 0;
        p.lastSet = 0;
        p.setInternal("position", 0);
        p.setInternal("playbackState", MprisPlaybackState.Paused);
        _save();
    }

    function stop() {
        _pendingPlay = null;
        loading = false;
        ended = false;
        if (connected)
            send(["stop"]);
        hasTrack = false;
        trackId = "";
        trackUri = "";
        trackObj = null;
        trackArtists = [];
        _url = "";
        p.setInternal("playbackState", MprisPlaybackState.Stopped);
        p.setInternal("position", 0);
        p.anchorPos = 0;
        p.anchorAt = 0;
        _save();
    }

    // mpv quits; an ended track stays shown (play starts a new mpv through loadTrack)
    function _quitMpv() {
        _tries = 0;
        connectRetry.stop();
        // socat ends by itself once mpv closes the socket
        if (connected)
            send(["quit"]);
        connected = false;
    }

    function shutdown() {
        stop();
        _quitMpv();
    }

    // ---- MPRIS-compatible player facade (mirrors Services/Soloist.qml) ----
    readonly property QtObject player: QtObject {
        id: p

        readonly property string identity: "YouTube Music"
        // Lyrics asks YouTube Music for this exact song's own lyrics with it
        readonly property string videoId: root.trackId
        property string trackTitle: ""
        property string trackArtist: ""
        property string trackAlbum: ""
        property string trackArtUrl: ""
        property real length: 0
        property int playbackState: MprisPlaybackState.Stopped
        property real position: 0
        property real volume: 1.0
        property bool shuffle: false
        property int loopState: MprisLoopState.None

        readonly property bool canControl: root.hasTrack
        readonly property bool canPlay: root.hasTrack
        readonly property bool canPause: root.hasTrack
        readonly property bool canTogglePlaying: root.hasTrack
        readonly property bool canGoNext: root.hasTrack
        readonly property bool canGoPrevious: root.hasTrack
        // the Now Playing scrubber only seeks when this is true (as on Soloist and MPRIS players)
        readonly property bool canSeek: root.connected && root.hasTrack && !root.ended
        readonly property bool shuffleSupported: true
        readonly property bool loopSupported: true

        property bool internal: false
        property real anchorPos: 0
        property real anchorAt: 0
        property real lastSet: -1

        function play() {
            if (root.ended) { root.replayRequested(); return; }
            if (!root.connected) return;
            root.send(["set_property", "pause", false]);
        }
        function pause() {
            if (!root.connected) return;
            root.send(["set_property", "pause", true]);
        }
        function togglePlaying() {
            if (root.ended) { root.replayRequested(); return; }
            if (!root.connected) return;
            root.send(["set_property", "pause", playbackState === MprisPlaybackState.Playing]);
        }
        function next() { root.nextRequested(); }
        function previous() {
            if (position > 3) {
                position = 0;
                return;
            }
            root.previousRequested();
        }

        function setInternal(prop, val) {
            internal = true;
            p[prop] = val;
            internal = false;
        }

        onPositionChanged: {
            if (internal || !root.connected || root.ended)
                return;
            if (Math.abs(position - lastSet) < 0.05)
                return;
            lastSet = position;
            anchorPos = position;
            anchorAt = Date.now();
            root.send(["seek", position, "absolute"]);
        }

        onVolumeChanged: {
            if (internal)
                return;
            volSaveTimer.restart();
            if (!root.connected)
                return;
            const pct = Math.max(0, Math.min(100, Math.round(volume * 100)));
            root.send(["set_property", "volume", pct]);
        }

        onLoopStateChanged: {
            if (internal || !root.connected)
                return;
            root.send(["set_property", "loop-file", loopState === MprisLoopState.Track ? "inf" : "no"]);
        }
    }

    // Keep position smoothly updated while playing (for Lyrics & WavyProgress)
    Timer {
        interval: 250
        repeat: true
        running: root.hasTrack && p.playbackState === MprisPlaybackState.Playing
        onTriggered: {
            if (p.anchorAt <= 0)
                return;
            const est = p.anchorPos + (Date.now() - p.anchorAt) / 1000.0;
            const clamped = p.length > 0 ? Math.min(p.length, Math.max(0, est)) : Math.max(0, est);
            p.lastSet = clamped;
            p.setInternal("position", clamped);
        }
    }

    // Periodic drift correction from mpv itself
    Timer {
        interval: 4000
        repeat: true
        running: root.connected && p.playbackState === MprisPlaybackState.Playing
        onTriggered: root.send(["get_property", "time-pos"], 42)
    }

    function _observe() {
        const props = ["pause", "duration", "volume", "core-idle"];
        props.forEach((n, i) => sock.write(JSON.stringify({ command: ["observe_property", i + 1, n] }) + "\n"));
        sock.write(JSON.stringify({ command: ["get_property", "time-pos"], request_id: 42 }) + "\n");
    }

    function _onLine(line) {
        let o;
        try {
            o = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (!connected) {
            connected = true;
            if (_pendingPlay) {
                const job = _pendingPlay;
                _pendingPlay = null;
                _doLoad(job.url, job.headers);
            } else if (_restoring) {
                send(["get_property", "path"], 44);
            }
        }
        if (o.request_id === 44) {
            _restore(typeof o.data === "string" ? o.data : "");
            return;
        }
        if (o.request_id === 45) {
            if (typeof o.data === "boolean" && hasTrack && !ended)
                p.setInternal("playbackState", o.data ? MprisPlaybackState.Paused : MprisPlaybackState.Playing);
            return;
        }
        if (o.request_id === 46) {
            if (typeof o.data === "number" && o.data > 0)
                p.setInternal("length", o.data);
            return;
        }
        if (o.request_id === 42 && typeof o.data === "number") {
            p.anchorPos = o.data;
            p.anchorAt = Date.now();
            p.lastSet = o.data;
            p.setInternal("position", o.data);
            return;
        }
        if (o.event === "property-change") {
            switch (o.name) {
            case "pause":
                if (root.hasTrack && !root.ended) {
                    const paused = !!o.data;
                    if (paused && p.anchorAt > 0) {
                        p.anchorPos = p.position;
                        p.anchorAt = 0;
                    } else if (!paused) {
                        p.anchorAt = Date.now();
                    }
                    p.setInternal("playbackState", paused ? MprisPlaybackState.Paused : MprisPlaybackState.Playing);
                }
                break;
            case "duration":
                if (typeof o.data === "number" && o.data > 0)
                    p.setInternal("length", o.data);
                break;
            case "volume":
                if (typeof o.data === "number")
                    p.setInternal("volume", Math.max(0, Math.min(1, o.data / 100.0)));
                break;
            case "core-idle":
                if (o.data === false) {
                    loading = false;
                    root.send(["get_property", "time-pos"], 42);
                }
                break;
            }
        } else if (o.event === "playback-restart") {
            loading = false;
            root.send(["get_property", "time-pos"], 42);
        } else if (o.event === "end-file") {
            loading = false;
            if (o.reason === "eof" && root.hasTrack) {
                p.setInternal("position", p.length);
                root.trackEnded();
            } else if (o.reason === "error" && root.hasTrack) {
                root.trackFailed();
            }
        }
    }

    // mpv idles with nothing loaded (stopped, queue ended, or Spotify took over): close it after
    // two minutes. An ended track stays shown; play starts mpv again through loadTrack.
    Timer {
        interval: 120000
        running: root.connected && (!root.usable || root.ended)
        onTriggered: {
            if (root.ended)
                root._quitMpv();
            else
                root.shutdown();
        }
    }

    // Persisted user volume across restarts, idle quits, and reboots
    FileView {
        id: volStore
        path: Paths.state + "/ytmusic-player.json"
        printErrors: false
        blockLoading: true
        onLoaded: {
            const v = Number(volAdapter.volume);
            if (!isNaN(v))
                p.setInternal("volume", Math.max(0, Math.min(1, v)));
        }
        JsonAdapter {
            id: volAdapter
            property real volume: 1.0
        }
    }
    Timer {
        id: volSaveTimer
        interval: 300
        onTriggered: {
            volAdapter.volume = p.volume;
            volStore.writeAdapter();
        }
    }

    // the last shell's track: reconnect to its mpv if that is still running
    FileView {
        id: stateFile
        property var saved: null
        path: root.runtimeDir + "/state.json"
        printErrors: false
        blockLoading: true
    }

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", runtimeDir]);
        try {
            stateFile.saved = JSON.parse(stateFile.text() || "{}");
        } catch (e) {
            stateFile.saved = null;
        }
        if (stateFile.saved && stateFile.saved.track) {
            _restoring = true;
            _connect(3);
        }
    }

    // ---- Socket bridge to the detached mpv ----
    Timer {
        id: connectRetry
        interval: 250
        repeat: true
        running: false
        onTriggered: {
            if (sock.running) {
                running = false;
                return;
            }
            if (root._tries <= 0) {
                running = false;
                root._gaveUp();
                return;
            }
            root._tries--;
            sock.running = true;
        }
    }

    // no mpv answered: a restored track can't resume, a playing one can only be started again
    function _gaveUp() {
        _pendingPlay = null;
        if (_restoring) {
            _restoring = false;
            const saved = stateFile.saved;
            if (saved && saved.track && !hasTrack) {
                _applyMeta(saved.track);
                finish();
            }
        } else if (hasTrack && !ended) {
            finish();
        }
    }

    Process {
        id: sock
        command: [
            "sh", "-c",
            '[ -S "$1" ] && exec socat - "UNIX-CONNECT:$1" 2>/dev/null; exit 1',
            "sh", root.socketPath
        ]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => root._onLine(line)
        }
        onStarted: root._observe()
        onRunningChanged: {
            if (!running) {
                const was = root.connected;
                root.connected = false;
                // lost a live connection (mpv crashed or quit): look for it briefly, then give up
                if (was && root._tries <= 0)
                    root._tries = 8;
                if (root._tries > 0)
                    connectRetry.restart();
            }
        }
    }
}
