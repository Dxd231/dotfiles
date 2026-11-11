pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Services

// Headless Anki for the shell: owns scripts/anki_worker.py, which holds the collection in place of Anki desktop
// and serves AnkiConnect on :8765 (so Services/Anki.qml, Yomitan and mining keep working) and the AJT furigana
// rebuild on :8766. The worker stays up while the shell runs (Anki.qml polls every 30 s and Yomitan may add a
// note any time); it waits on its own while Anki desktop holds the collection. QS_ANKI_WORKER=0 turns it off
// (Anki desktop then serves AnkiConnect as before); handover() lends the collection to desktop for add-on and
// notetype updates. A pacman upgrade of anki restarts the worker once the overlay is closed. QS_ANKI_PROFILE / QS_ANKI_PORT / QS_AJT_PORT point it at a copy.
//
// Review state for the overlay: `card` (the worker's card payload, null when the queue is done), `counts`,
// `congrats` (why it is done), `deck`, `undoLabel`. Browse and edit ops go through request().
Singleton {
    id: ar

    readonly property bool enabled: Quickshell.env("QS_ANKI_WORKER") !== "0"
    readonly property string script: Quickshell.shellDir + "/scripts/anki_worker.py"

    // "off" (not enabled), "starting", "waiting" (desktop open / collection locked / port taken), "ready"
    property string status: enabled ? "starting" : "off"
    readonly property bool ready: status === "ready"
    // why it is waiting: "desktop", "locked" or "port"
    property string waitReason: ""
    property string error: ""

    // ---- review ----
    property string deck: ""
    property var decks: []
    property var counts: ({ new: 0, learn: 0, review: 0 })
    readonly property int remaining: counts.new + counts.learn + counts.review
    property var card: null
    property var congrats: null
    // the label of what `undo()` would take back ("Answer Card", "Delete Note"...), "" when nothing
    property string undoLabel: ""
    // an answer or undo is in flight: ignore further keys
    property bool busy: false
    // reviews answered since the overlay was opened
    property int answered: 0

    // ---- upkeep (Health shows these) ----
    // the anki package version the worker runs, and the one on disk; they differ after a pacman upgrade until the
    // worker restarts, which happens on its own once the overlay is closed
    property string libRunning: ""
    property string libInstalled: ""
    readonly property bool libStale: libRunning !== "" && libInstalled !== libRunning
    // AJT Japanese (furigana, pitch, audio on mined notes): null until checked, then whether it loads and runs
    property var ajtOk: null
    property string ajtError: ""
    // the collection is lent to Anki desktop (handover()) until desktop closes
    property bool handedOver: false

    // ---- learning steps (the worker sets learn-ahead to 0: a step only shows once it is due) ----
    // intraday learning cards of the deck due now, and when the next one comes due (epoch ms, 0 = none)
    property int learnDue: 0
    property double nextLearnAt: 0
    // a step came due while the overlay was closed: the bar chip shows it, and the toast (Modules/AnkiLearnToast)
    // too unless snoozed or something is being watched, read or played fullscreen (it waits until that ends)
    property bool learnNotice: false
    property bool snoozed: false
    readonly property int snoozeMin: 10
    readonly property bool quiet: Mpv.playing || Manga.open || Wellbeing.locked
        || !!(Hyprland.focusedMonitor?.activeWorkspace?.hasFullscreen)
    readonly property bool toastShown: learnNotice && !snoozed && !quiet && !open && ready

    function later() {
        snoozed = true;
        snooze.restart();
    }
    function resume() {
        show("review");
    }
    // baseline: take the count as it is (the overlay just closed, the worker just started) instead of reading a
    // rise as a step that came due
    function _checkLearning(baseline) {
        if (!ready)
            return;
        request("learning", {}, d => {
            // more steps due than before while the overlay is closed: one just came due
            if (!baseline && d.due > ar.learnDue && !ar.open)
                ar.learnNotice = true;
            if (d.due === 0)
                ar.learnNotice = false;
            ar.learnDue = d.due;
            ar.nextLearnAt = d.nextIn === null ? 0 : Date.now() + d.nextIn * 1000;
            ar._armLearn();
        }, () => {});
    }
    function _armLearn() {
        learnTimer.stop();
        if (nextLearnAt <= 0)
            return;
        // capped: a monotonic timer stands still while the machine sleeps, so look again every few minutes
        learnTimer.interval = Math.max(500, Math.min(nextLearnAt - Date.now() + 300, 5 * 60 * 1000));
        learnTimer.start();
    }
    Timer {
        id: learnTimer
        onTriggered: {
            // on the done screen the step comes straight in
            if (ar.open && ar.page === "review" && !ar.card && !ar.busy && ar.nextLearnAt > 0 && Date.now() >= ar.nextLearnAt)
                ar.start();
            ar._checkLearning(false);
        }
    }
    Timer {
        id: snooze
        interval: ar.snoozeMin * 60 * 1000
        onTriggered: ar.snoozed = false
    }

    // ---- the overlay (Modules/AnkiView.qml binds to these) ----
    property bool open: false
    // "review" or "browse"
    property string page: "review"

    // the collection changed behind the UI's back (a note added or edited over AnkiConnect)
    signal collectionChanged(string what, var noteIds)
    signal added(real noteId, string expression)
    // an undo landed: what it took back
    signal undone(string label)
    // the browser changed the collection through edit()
    signal edited(string op)
    // open the browser on a search (query) or on one note (noteId > 0)
    signal browseRequest(string query, real noteId)

    function show(which) {
        page = which || "review";
        learnNotice = false;
        snoozed = false;
        snooze.stop();
        if (!open) {
            answered = 0;
            open = true;
        }
        if (page === "review")
            start();
    }
    function browse(query, noteId) {
        show("browse");
        browseRequest(query || "", noteId || 0);
    }
    function close() {
        open = false;
        stopAudio();
        _checkLearning(true);
        _restartIfStale();
    }
    // closes the collection and runs Anki desktop (add-on and notetype updates, deck options); the worker takes
    // the collection back once desktop exits
    function handover() {
        if (!ready)
            return;
        close();
        request("handover", {});
    }
    function _restartIfStale() {
        if (!libStale || open || busy || handedOver || !_up)
            return;
        console.info("AnkiReview: anki " + libInstalled + " is installed, restarting the worker (runs " + libRunning + ")");
        libRunning = "";
        _up = false;
        _up = true;
    }

    // ---- worker requests ----
    property int _seq: 0
    property var _pending: ({})
    property var _outbox: []

    // fn(data) on success, errFn(message) on failure (default: kept in `error`)
    function request(op, args, fn, errFn) {
        if (!enabled) {
            if (errFn) errFn("the Anki worker is off");
            return;
        }
        const id = ++_seq;
        _pending[id] = { fn: fn, errFn: errFn };
        // id and op last: an argument must never stand in for them
        const line = JSON.stringify(Object.assign({}, args || {}, { id: id, op: op })) + "\n";
        // ops sent before "ready" would fail with "collection is not open": hold them until then
        if (ready)
            proc.write(line);
        else
            _outbox.push(line);
    }
    function _fail(msg) {
        error = msg || "";
        console.warn("AnkiReview:", msg);
    }

    // a `next` reply (also inside answer and undo): the card to show, or why there is none
    function _gotNext(d) {
        counts = d.counts;
        undoLabel = d.undo || "";
        congrats = d.congrats || null;
        card = d.card;
        busy = false;
        _checkLearning(false);
    }
    function _busyFail(msg) {
        busy = false;
        _fail(msg);
    }

    function start() {
        error = "";
        request("next", {}, _gotNext, _busyFail);
    }
    // ease 1 = Again, 3 = Good (PassFail: no Hard/Easy)
    function answer(ease) {
        if (busy || !card)
            return;
        busy = true;
        stopAudio();
        request("answer", { cardId: card.cardId, ease: ease }, d => {
            ar.answered++;
            ar._gotNext(d);
        }, msg => {
            // the card went stale (a note changed over AnkiConnect): fetch it again
            ar._busyFail(msg);
            ar.start();
        });
    }
    function undo() {
        if (busy || undoLabel === "")
            return;
        busy = true;
        stopAudio();
        request("undo", {}, d => {
            if (d.undone === "Answer Card" && ar.answered > 0)
                ar.answered--;
            ar._gotNext(d.next);
            ar.undone(d.undone);
        }, _busyFail);
    }
    function setDeck(name) {
        request("set_deck", { name: name }, d => {
            ar._status(d);
            ar._checkLearning(true);
            if (ar.open && ar.page === "review")
                ar.start();
        });
    }
    // a browse op that changes the collection (update_note, suspend, delete...): afterwards the counts and the undo
    // label are fetched again and `edited` tells the browser to reload what it shows
    function edit(op, args, fn) {
        error = "";
        request(op, args, d => {
            if (fn) fn(d);
            ar.request("status", {}, ar._status);
            ar.edited(op);
            Anki.refresh();
        });
    }
    function loadDecks() {
        request("decks", {}, d => ar.decks = d);
    }
    function _status(d) {
        deck = d.deck;
        counts = d.counts;
        undoLabel = d.undo || "";
    }

    // ---- audio: the card's own sound files, in order ----
    function play(paths) {
        audio.running = false;
        if (!paths || paths.length === 0)
            return;
        // no config: the user's mpv scripts (immersion tracking, the OSC) must not see card audio
        audio.command = ["mpv", "--no-config", "--no-video", "--really-quiet", "--"].concat(paths);
        audio.running = true;
    }
    function stopAudio() {
        audio.running = false;
    }
    Process {
        id: audio
    }

    // ---- the worker ----
    property bool _up: enabled
    Process {
        id: proc
        command: ["python3", "-I", ar.script]
        running: ar._up
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => ar._onLine(line)
        }
        stderr: SplitParser {
            onRead: line => console.warn("anki_worker:", line)
        }
        onRunningChanged: {
            if (running)
                return;
            // requests in flight will not be answered
            ar._pending = ({});
            ar._outbox = [];
            ar.busy = false;
            ar.handedOver = false;
            ar.ajtOk = null;
            ar.status = ar.enabled ? "starting" : "off";
            if (ar.enabled && ar._up)
                restart.start();
        }
    }
    // the worker died (it never exits on its own): bring it back
    Timer {
        id: restart
        interval: 5000
        onTriggered: {
            ar._up = false;
            ar._up = true;
        }
    }

    function _onLine(line) {
        let m;
        try {
            m = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (m.event) {
            _onEvent(m);
            return;
        }
        const p = _pending[m.id];
        if (!p)
            return;
        delete _pending[m.id];
        if (m.ok) {
            if (p.fn) p.fn(m.data);
        } else if (p.errFn) {
            p.errFn(m.error);
        } else {
            _fail(m.error);
        }
    }

    function _onEvent(m) {
        switch (m.event) {
        case "ready":
            status = "ready";
            waitReason = "";
            error = "";
            _status(m);
            handedOver = false;
            if (m.anki) {
                libRunning = m.anki.running || "";
                libInstalled = m.anki.installed || "";
            }
            _outbox.forEach(l => proc.write(l));
            _outbox = [];
            Anki.refresh();
            _checkLearning(true);
            break;
        case "waiting":
            status = "waiting";
            waitReason = m.reason || "";
            break;
        case "version":
            libRunning = m.running || "";
            libInstalled = m.installed || "";
            _restartIfStale();
            break;
        case "ajt":
            ajtOk = m.ok === true;
            ajtError = m.error || "";
            break;
        case "handover":
            handedOver = true;
            status = "waiting";
            waitReason = "desktop";
            card = null;
            learnNotice = false;
            break;
        case "changed":
            // the worker drops the states it handed out: the card on screen must be fetched again
            if (open && page === "review" && !busy)
                start();
            collectionChanged(m.what || "", m.noteIds || []);
            Anki.refresh();
            _checkLearning(false);
            break;
        case "added":
            added(m.noteId, m.expression || "");
            break;
        case "gui":
            // an AnkiConnect gui* call (Yomitan's "open in Anki", guiDeckReview): open our overlay instead
            if (m.action === "review") {
                if (m.deck)
                    setDeck(m.deck);
                show("review");
            } else if (m.action === "browse") {
                browse(m.query || "", 0);
            } else if (m.action === "edit") {
                browse("", m.noteId);
            }
            break;
        case "error":
            _fail(m.error);
            break;
        }
    }

    IpcHandler {
        target: "ankireview"
        function status(): string {
            return JSON.stringify({ status: ar.status, waiting: ar.waitReason, deck: ar.deck, counts: ar.counts,
                                    undo: ar.undoLabel, open: ar.open, page: ar.page, error: ar.error,
                                    card: ar.card ? { cardId: ar.card.cardId, kind: ar.card.kind, expression: ar.card.fields.Expression || "",
                                                      next: ar.card.next } : null,
                                    congrats: ar.congrats, answered: ar.answered });
        }
        function open(): void { ar.show("review"); }
        function browse(): void { ar.show("browse"); }
        function search(query: string): void { ar.browse(query, 0); }
        function close(): void { ar.close(); }
        function toggle(): void { if (ar.open) ar.close(); else ar.show("review"); }
        function again(): void { ar.answer(1); }
        function good(): void { ar.answer(3); }
        function undo(): void { ar.undo(); }
        function desktop(): void { ar.handover(); }
        function learning(): string {
            return JSON.stringify({ due: ar.learnDue, nextIn: ar.nextLearnAt > 0 ? Math.round((ar.nextLearnAt - Date.now()) / 1000) : null,
                                    notice: ar.learnNotice, snoozed: ar.snoozed, quiet: ar.quiet, toast: ar.toastShown });
        }
        function later(): void { ar.later(); }
    }
}
