pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// LocalSend in the shell, in place of the LocalSend app: owns scripts/localsend.py (protocol v2, port 53317),
// which receives into ~/Downloads and sends for Finder (Finder talks to the same worker over its Unix socket,
// files/Services/Nearby.qml). Devices you accepted once go through unasked; the rest wait on the card
// (Modules/LocalSendCard.qml). QS_LOCALSEND=0 turns it off; QS_LOCALSEND_PORT / QS_LOCALSEND_SOCKET move it.
Singleton {
    id: ls

    readonly property bool enabled: Quickshell.env("QS_LOCALSEND") !== "0"
    readonly property int port: parseInt(Quickshell.env("QS_LOCALSEND_PORT") || "53317")
    readonly property string socketPath: Quickshell.env("QS_LOCALSEND_SOCKET") || ((Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-localsend.sock")

    property bool running: false
    property bool listening: false
    property string error: ""          // "busy": something else (the LocalSend app) holds the port
    property string alias: ""
    property string dest: ""
    property var devices: []
    // who may find us and send to us: "everyone" | "known" (devices accepted before) | "off"
    property string visibility: "everyone"

    // the transfer coming in (one at a time): the worker's recv event
    // { session, state: asking|receiving|done|declined|cancelled|failed, from, files, done, total, paths, error }
    property var recv: null
    // a text message (shown, not saved): { from, text }
    property var message: null
    // the card is up: a question, a transfer, or a result / message nobody has dismissed yet
    readonly property bool cardShown: (recv !== null && (recv.state === "asking" || recv.state === "receiving" || !_resultSeen)) || message !== null
    property bool _resultSeen: true

    function accept() {
        if (recv && recv.state === "asking")
            _cmd({ cmd: "accept", session: recv.session, remember: true });
    }
    function decline() {
        if (recv && recv.state === "asking")
            _cmd({ cmd: "decline", session: recv.session });
    }
    function cancel() {
        if (recv && (recv.state === "asking" || recv.state === "receiving"))
            _cmd({ cmd: "cancel", session: recv.session });
    }
    function dismiss() {
        _resultSeen = true;
        message = null;
    }
    // the received files in Finder: the one item selected, else Downloads
    function show() {
        const ps = recv && recv.paths ? recv.paths : [];
        Paths.showInFiles(ps.length === 1 ? ps[0] : (dest || Paths.home + "/Downloads"));
        dismiss();
    }
    function copyMessage() {
        if (message)
            Quickshell.execDetached(["wl-copy", "--", message.text]);
        dismiss();
    }
    function scan() { _cmd({ cmd: "scan" }); }
    function setVisibility(mode) { _cmd({ cmd: "visibility", mode: mode }); }
    // everyone -> known -> off -> everyone (the quick-settings tile)
    function cycleVisibility() {
        const modes = ["everyone", "known", "off"];
        setVisibility(modes[(modes.indexOf(visibility) + 1) % modes.length]);
    }

    function _cmd(o) {
        if (running)
            proc.write(JSON.stringify(o) + "\n");
    }
    function _onLine(line) {
        let o;
        try {
            o = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (o.event === "ready") {
            alias = o.alias;
            dest = o.dest;
            if (o.visibility)
                visibility = o.visibility;
        } else if (o.event === "status") {
            listening = o.listening;
            error = o.error || "";
        } else if (o.event === "visibility") {
            visibility = o.mode;
        } else if (o.event === "devices") {
            devices = o.list;
        } else if (o.event === "recv") {
            // a finished transfer stays on the card until dismissed; a quiet end (declined, the sender
            // stopped before it was answered) just leaves
            _resultSeen = o.state !== "done" && o.state !== "failed";
            recv = o;
        } else if (o.event === "message") {
            message = { from: o.from, text: o.text };
        }
    }

    Process {
        id: proc
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/localsend.py", "--state", Paths.state + "/localsend",
                  "--port", String(ls.port), "--socket", ls.socketPath]
        running: ls.enabled
        stdinEnabled: true
        stdout: SplitParser { onRead: line => ls._onLine(line) }
        onRunningChanged: ls.running = running
        onExited: code => {
            ls.listening = false;
            ls.devices = [];
            if (ls.enabled)
                restart.start();
        }
    }
    Timer {
        id: restart
        interval: 5000
        onTriggered: proc.running = true
    }

    IpcHandler {
        target: "localsend"
        function state(): string {
            return JSON.stringify({ running: ls.running, listening: ls.listening, error: ls.error, alias: ls.alias,
                                    devices: ls.devices, recv: ls.recv, message: ls.message, cardShown: ls.cardShown });
        }
        function scan(): void { ls.scan(); }
        function visibility(): string { return ls.visibility; }
        function setVisibility(mode: string): void { ls.setVisibility(mode); }
        function accept(): void { ls.accept(); }
        function decline(): void { ls.decline(); }
        function dismiss(): void { ls.dismiss(); }
        // a made-up worker event, for trying the card without a phone (scratch instances)
        function fake(json: string): void { ls._onLine(json); }
    }
}
