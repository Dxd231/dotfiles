import QtQuick
import Quickshell.Io

// A Process whose newest request is the only one that counts: a preview, a listing, the palette of the
// picture in view. run() stops a run that is still going and starts the new one once it has ended.
// The stopped run still reports: its (partial) output reaches the parsers and its exit fires, after the
// new request has already replaced the details kept on the Job (a key, a path). So every handler starts
// with `if (job.stale) return;`: stale is true from a newer run() until that run has started.
// Quickshell, src/io/process.cpp: `running = true` on a live process only queues a restart (onFinished ->
// startProcessIfReady), and the finished run's streamEnded/exited are emitted before it.
Process {
    id: job

    property int _asked: 0
    property int _ran: 0
    readonly property bool stale: _asked !== _ran

    // `cmd` (optional) replaces the command for this and later runs
    function run(cmd) {
        _asked++;
        if (cmd !== undefined)
            command = cmd;
        running = false;
        running = true;
    }
    onStarted: _ran = _asked
}
