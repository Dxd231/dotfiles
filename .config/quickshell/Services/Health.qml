pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// One place that says which of the shell's outside dependencies are up: the mpv socket, AnkiConnect,
// the Yomitan API, the lexicon worker, the OCR engines, the Texthooker relay, AniList and the Jimaku
// key. Nearly nothing is probed here; checks read a status the owning service already keeps (the Finder helper
// and the polkit agent, which live in other instances, are asked directly). `idle`
// marks something that is simply not in use (no mpv open, an OCR engine unloaded), which is not a
// problem. There is no UI: `qs ipc call health report` prints a readable list, `check` the same as JSON.
Singleton {
    id: health

    readonly property var checks: [
        { id: "mpv", label: "Player", ok: Mpv.connected, idle: !Mpv.connected, detail: Mpv.connected ? "Linked to " + Mpv.app : "No player open" },
        { id: "anki", label: "AnkiConnect", ok: Anki.online, idle: false, detail: Anki.online ? "Online" : "Anki is closed or AnkiConnect is off" },
        { id: "ankiworker", label: "Anki worker", ok: AnkiReview.ready, idle: !AnkiReview.enabled,
          detail: !AnkiReview.enabled ? "Off (Anki desktop in use)" : AnkiReview.ready ? "Collection open"
                : AnkiReview.status === "waiting" ? (AnkiReview.handedOver ? "Lent to Anki desktop until it closes" : AnkiReview.waitReason === "desktop" ? "Waiting for Anki desktop to close"
                : AnkiReview.waitReason === "port" ? "Waiting for port 8765" : "Waiting for the collection lock") : "Starting" },
        { id: "ankilib", label: "Anki library", ok: !AnkiReview.libStale, idle: !AnkiReview.enabled || AnkiReview.libRunning === "",
          detail: AnkiReview.libRunning === "" ? "Not loaded" : !AnkiReview.libStale ? AnkiReview.libRunning
                : (AnkiReview.libInstalled === "" ? "The anki package moved" : AnkiReview.libInstalled + " installed")
                  + ", " + AnkiReview.libRunning + " running: restarts once the review closes" },
        { id: "ajt", label: "AJT furigana", ok: AnkiReview.ajtOk === true, idle: !AnkiReview.enabled || AnkiReview.ajtOk === null,
          detail: AnkiReview.ajtOk === true ? "Loaded" : AnkiReview.ajtOk === false ? AnkiReview.ajtError : "Not checked yet" },
        { id: "yomitan", label: "Yomitan API", ok: Lexicon.yomitanUp, idle: false, detail: Lexicon.yomitanUp ? "Online" : "LibreWolf is closed or the API is off" },
        { id: "lexicon", label: "Lexicon worker", ok: Lexicon.ready, idle: false, detail: Lexicon.ready ? "Ready" : "Not started" },
        { id: "ocr", label: "OCR engines", ok: Ocr.mangaReady || Ocr.paddleReady, idle: !(Ocr.mangaReady || Ocr.paddleReady),
          detail: Ocr.mangaReady && Ocr.paddleReady ? "Manga and Paddle loaded" : Ocr.mangaReady ? "Manga loaded" : Ocr.paddleReady ? "Paddle loaded" : "Unloaded until used" },
        { id: "relay", label: "Texthooker relay", ok: Ocr.relayUp, idle: false, detail: Ocr.relayUp ? "Connected" : "Relay is not answering" },
        { id: "anilist", label: "AniList", ok: AniList.connected, idle: !AniList.connected, detail: AniList.connected ? "Signed in" : "Not signed in" },
        { id: "soloist", label: "Spotify (Soloist)", ok: Soloist.connected && Soloist.loggedIn, idle: !Soloist.connected, detail: Soloist.connected ? (Soloist.loggedIn ? "Signed in" : "Not signed in") : "Soloist is not running" },
        { id: "spotify", label: "Spotify (Web API)", ok: Spotify.status === "ready", idle: Spotify.authState !== "signed_in",
          detail: Spotify.status === "ready" ? "Signed in" : Spotify.status === "offline" ? "Spotify is unreachable" : Spotify.authState === "unknown" ? "Not started until the Spotify view opens" : "Not signed in" },
        { id: "ytmusic", label: "YouTube Music", ok: YtMusic.status === "ready", idle: YtMusic.authState === "unknown",
          detail: YtMusic.status === "ready" ? ("Signed in" + (YtMusic.userName ? " (" + YtMusic.userName + ")" : "")) : YtMusic.authState === "unknown" ? "Not started until the Music view opens" : YtMusic.authState === "offline" ? "Can't reach YouTube Music" : "Signed out (sign in via LibreWolf)" },
        { id: "weather", label: "Weather", ok: Weather.status === "ok", idle: false,
          detail: !Weather.ready ? (Weather.error !== "" ? Weather.error : "No forecast yet")
                : Weather.accuracyLabel + (Weather.placeName ? " · " + Weather.placeName : "") + " · updated " + Weather.ageMin + " min ago"
                  + (Weather.error !== "" ? " · " + Weather.error : "") },
        { id: "calendar", label: "Calendar feeds", ok: Calendar.status === "ok", idle: Calendar.status === "idle",
          detail: Calendar.statusDetail + (Calendar.fetching ? " · fetching" : "") },
        { id: "localsend", label: "LocalSend", ok: LocalSend.listening, idle: !LocalSend.enabled,
          detail: !LocalSend.enabled ? "Off (QS_LOCALSEND=0)" : LocalSend.listening ? "Receiving as “" + LocalSend.alias + "” · " + LocalSend.devices.length + " nearby"
                : LocalSend.error === "busy" ? "Port " + LocalSend.port + " is taken (the LocalSend app is running?)" : LocalSend.running ? "Starting" : "Worker stopped" },
        { id: "files", label: "Finder helper", ok: health.filesHelper, idle: false,
          detail: health.filesHelper ? "qs-files is installed" : "Not installed: run files/install.sh" },
        { id: "polkit", label: "Polkit agent", ok: health.polkit === "ok", idle: health.polkit === "",
          detail: health.polkit === "ok" ? "Registered (polkit/agent.py)" : health.polkit === "mate" ? "Fell back to mate-polkit: agent.py could not start or register"
                : health.polkit === "starting" ? "Instance up, agent not registered" : health.polkit === "down" ? "Not running: start polkit/run.sh" : "Not checked yet" },
        { id: "jimaku", label: "Jimaku key", ok: Jimaku.hasKey && Jimaku.keyError === "", idle: false,
          detail: !Jimaku.hasKey ? "No key saved" : Jimaku.keyError !== "" ? Jimaku.keyError : "Key saved" }
    ]

    // the Files app's helper binary (its own instance runs it; this only says whether it can start)
    property bool filesHelper: true
    readonly property string filesBin: Quickshell.env("QS_FILES_BIN") || Quickshell.env("HOME") + "/.local/bin/qs-files"
    Process {
        id: filesProbe
        command: ["test", "-x", health.filesBin]
        running: true
        onExited: code => health.filesHelper = code === 0
    }

    // the polkit agent's own instance (polkit/shell.qml): asked over IPC; mate-polkit running means run.sh fell back.
    // "" until the first probe (at start the agent may still be coming up), then every 5 min and on refresh
    property string polkit: ""
    Process {
        id: polkitProbe
        command: ["sh", "-c", "pgrep -x polkit-mate-aut >/dev/null && echo mate; qs ipc -p \"$HOME/.config/quickshell/polkit/shell.qml\" call polkit state 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (/^mate/.test(text)) {
                    health.polkit = "mate";
                    return;
                }
                try {
                    health.polkit = JSON.parse(text).registered ? "ok" : "starting";
                } catch (e) {
                    health.polkit = "down";
                }
            }
        }
    }
    Timer {
        interval: health.polkit === "" ? 15000 : 300000
        running: true
        repeat: true
        onTriggered: polkitProbe.running = true
    }

    // checks that are neither fine nor merely unused
    readonly property int problems: checks.filter(c => !c.ok && !c.idle).length

    function refresh() {
        filesProbe.running = true;
        polkitProbe.running = true;
        Lexicon.request({ op: "status" }, r => { Lexicon.yomitanUp = r.yomitan === true; Lexicon.knownWords = r.words || 0; });
        Anki.refresh();
    }

    IpcHandler {
        target: "health"
        function check(): string {
            return JSON.stringify({ problems: health.problems, checks: health.checks });
        }
        function report(): string {
            const rows = health.checks.map(c => (c.ok ? "ok    " : c.idle ? "idle  " : "DOWN  ") + c.label.padEnd(18) + c.detail);
            rows.push("", health.problems === 0 ? "All good" : health.problems + (health.problems === 1 ? " problem" : " problems"));
            return rows.join("\n");
        }
        function refresh(): void { health.refresh(); }
    }
}
