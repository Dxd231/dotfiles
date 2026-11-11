pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Finder's side of LocalSend: a client of the main shell's worker (scripts/localsend.py, owned by
// Services/LocalSend.qml there) over its Unix socket. Nearby devices, and sends with their progress by id.
// Without the shell there is no worker: `up` stays false and the share card says so.
Singleton {
    id: nb

    readonly property string socketPath: Quickshell.env("QS_LOCALSEND_SOCKET") || ((Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-localsend.sock")
    readonly property bool up: sock.connected
    property bool listening: false
    property string alias: ""
    property var devices: []
    // sends by id: { sid, to, alias, state: waiting|sending|done|declined|busy|failed|stopped, done, total, count, error }
    property var sends: ({})
    // the latest send to each device (fingerprint -> send), for the card's rings
    property var byDevice: ({})
    property int _seq: 0
    // the share card is open: keep the connection up and look around now and then
    property bool wanted: false

    function send(fingerprint, paths) {
        const sid = "f" + Date.now().toString(36) + (++_seq);
        const d = devices.find(x => x.fingerprint === fingerprint);
        _track({ sid: sid, to: fingerprint, alias: d ? d.alias : "", state: "waiting", done: 0, total: 0, count: paths.length, error: "" });
        _cmd({ cmd: "send", sid: sid, to: fingerprint, paths: paths });
        return sid;
    }
    function stop(sid) { _cmd({ cmd: "stop", sid: sid }); }
    function scan() { _cmd({ cmd: "scan" }); }
    // a finished ring goes back to the plain avatar
    function clear(fingerprint) {
        const b = Object.assign({}, byDevice);
        delete b[fingerprint];
        byDevice = b;
    }

    function _cmd(o) {
        if (sock.connected) {
            sock.write(JSON.stringify(o) + "\n");
            sock.flush();
        }
    }
    function _track(s) {
        const m = Object.assign({}, sends);
        m[s.sid] = s;
        sends = m;
        const b = Object.assign({}, byDevice);
        b[s.to] = s;
        byDevice = b;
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
            listening = o.listening;
        } else if (o.event === "status") {
            listening = o.listening;
        } else if (o.event === "devices") {
            devices = o.list;
        } else if (o.event === "send" && sends[o.sid]) {
            const was = sends[o.sid].state;
            _track(Object.assign({}, sends[o.sid], o));
            if (was !== o.state)
                stepped(sends[o.sid]);
            nb._say(sends[o.sid], was);
        }
    }
    // a send changed state
    signal stepped(var s)
    // how a send ended, in the snackbar (the card may be closed by then)
    function _say(s, was) {
        if (was === s.state)
            return;
        const what = s.count === 1 ? "1 file" : s.count + " files";
        const who = s.alias || "the device";
        if (s.state === "done")
            Ops.say("Sent " + what + " to " + who);
        else if (s.state === "declined")
            Ops.say(who + " declined");
        else if (s.state === "busy")
            Ops.say(who + " is busy with another transfer");
        else if (s.state === "failed")
            Ops.say("Couldn’t send to " + who + (s.error ? ": " + s.error : ""));
    }

    Socket {
        id: sock
        path: nb.socketPath
        parser: SplitParser { onRead: line => nb._onLine(line) }
        onConnectedChanged: {
            if (connected)
                nb._cmd({ cmd: "hello" });
            else
                nb.devices = [];
        }
    }
    // connect while the card is open or a send runs; the shell may start (or restart) later
    readonly property bool _busy: Object.keys(sends).some(k => ["waiting", "sending"].indexOf(sends[k].state) >= 0)
    Timer {
        interval: 2000
        running: (nb.wanted || nb._busy) && !sock.connected
        repeat: true
        triggeredOnStart: true
        onTriggered: sock.connected = true
    }
    // devices answer an announcement only while their LocalSend is open: ask again while the card is up
    Timer {
        interval: 6000
        running: nb.wanted && sock.connected
        repeat: true
        triggeredOnStart: true
        onTriggered: nb.scan()
    }
}
