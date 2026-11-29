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
    property int sessionGood: 0
    property int sessionAgain: 0
    property double sessionStartedAt: 0
    readonly property int accuracy: (sessionGood + sessionAgain) > 0
        ? Math.round(sessionGood * 100 / (sessionGood + sessionAgain)) : -1
    property real pacePerMin: 0
    property var _lastEases: []
    property var allTags: []
    // transient feedback pill inside the overlay (clears after 2.2 s)
    property string toastMessage: ""

    function showToast(msg) {
        toastMessage = msg || "";
        if (toastMessage !== "")
            toastTimer.restart();
        else
            toastTimer.stop();
    }
    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: ar.toastMessage = ""
    }
    function _updatePace() {
        if (answered <= 0 || sessionStartedAt <= 0) {
            pacePerMin = 0;
            return;
        }
        const mins = Math.max(0.25, (Date.now() - sessionStartedAt) / 60000);
        pacePerMin = Math.round((answered / mins) * 10) / 10;
    }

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
    readonly property bool quiet: Mpv.playing || Manga.open || Session.blocked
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
    // "review", "browse", or "stats"
    property string page: "review"

    // ---- collection & deck statistics (op: "stats") ----
    property var statsData: null
    property bool statsLoading: false
    property string statsError: ""
    // "deck" | "collection"
    property string statsScope: "deck"
    // "1m" | "3m" | "1y" | "all"
    property string statsRange: "1m"
    property int _statsSeq: 0

    function loadStats(scope, range) {
        if (scope !== undefined && scope !== "")
            statsScope = scope;
        if (range !== undefined && range !== "")
            statsRange = range;
        if (!ready)
            return;
        const seq = ++_statsSeq;
        statsLoading = true;
        statsError = "";
        request("stats", { scope: statsScope, range: statsRange, deck: deck }, d => {
            if (seq !== ar._statsSeq)
                return;
            ar.statsData = d;
            ar.statsLoading = false;
        }, err => {
            if (seq !== ar._statsSeq)
                return;
            ar.statsError = err || "Failed to load stats";
            ar.statsLoading = false;
        });
    }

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
            sessionGood = 0;
            sessionAgain = 0;
            sessionStartedAt = Date.now();
            pacePerMin = 0;
            _lastEases = [];
            open = true;
        }
        if (page === "review")
            start();
        else if (page === "stats")
            loadStats();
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
            if (ease === 3)
                ar.sessionGood++;
            else if (ease === 1)
                ar.sessionAgain++;
            ar._lastEases = ar._lastEases.concat([ease]);
            ar._updatePace();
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
            if (d.undone === "Answer Card" && ar.answered > 0) {
                ar.answered--;
                if (ar._lastEases.length > 0) {
                    const last = ar._lastEases[ar._lastEases.length - 1];
                    ar._lastEases = ar._lastEases.slice(0, -1);
                    if (last === 3 && ar.sessionGood > 0)
                        ar.sessionGood--;
                    else if (last === 1 && ar.sessionAgain > 0)
                        ar.sessionAgain--;
                }
                ar._updatePace();
            }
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
            else if (ar.open && ar.page === "stats" && ar.statsScope === "deck")
                ar.loadStats();
        });
    }
    function flagCard(flag) {
        if (!card)
            return;
        const f = Math.max(0, Math.min(7, Number(flag) || 0));
        const cid = card.cardId;
        card = Object.assign({}, card, { flag: f });
        request("flag", { cardIds: [cid], flag: f }, () => {
            ar.showToast(f === 0 ? "Flag cleared" : "Flag " + f);
        }, msg => {
            ar._fail(msg);
            ar.start();
        });
    }
    function buryCard() {
        if (busy || !card)
            return;
        busy = true;
        stopAudio();
        request("bury", { cardIds: [card.cardId] }, () => {
            ar.showToast("Card buried");
            ar.start();
            Anki.refresh();
        }, _busyFail);
    }
    function suspendCard() {
        if (busy || !card)
            return;
        busy = true;
        stopAudio();
        request("suspend", { cardIds: [card.cardId] }, () => {
            ar.showToast("Card suspended");
            ar.start();
            Anki.refresh();
        }, _busyFail);
    }
    function unburyDeck(mode) {
        if (busy)
            return;
        busy = true;
        request("unbury", { mode: mode || "all" }, d => {
            ar._gotNext(d);
            ar.showToast("Unburied cards");
            Anki.refresh();
        }, _busyFail);
    }
    function rebuildFurigana(noteId, fn) {
        if (!noteId)
            return;
        request("rebuild", { noteId: noteId }, d => {
            const ok = !!(d && d.ok);
            ar.showToast(ok ? "Furigana rebuilt" : "No furigana changes");
            if (ok && ar.card && ar.card.noteId === noteId)
                ar.start();
            if (fn)
                fn(ok);
        });
    }
    function cardInfo(cardId, fn, errFn) {
        if (!cardId)
            return;
        request("card_info", { cardId: cardId }, fn, errFn);
    }
    function cardPreview(cardId, fn, errFn) {
        if (!cardId)
            return;
        request("card_preview", { cardId: cardId }, fn, errFn);
    }
    function loadTags() {
        request("tags", {}, d => ar.allTags = d || [], () => {});
    }
    function copyText(text, label) {
        const s = String(text || "").trim();
        if (!s)
            return;
        Clipboard._selfCopyAt = Date.now();
        Quickshell.execDetached(["wl-copy", "-t", "text/plain;charset=utf-8", "--", s]);
        showToast(label ? "Copied " + label : "Copied");
    }
    // a browse op that changes the collection (update_note, suspend, delete...): afterwards the counts and the undo
    // label are fetched again and `edited` tells the browser to reload what it shows
    function edit(op, args, fn) {
        error = "";
        request(op, args, d => {
            if (fn) fn(d);
            ar.request("status", {}, ar._status);
            if (op === "add_tags" || op === "remove_tags" || op === "update_note")
                ar.loadTags();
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
    readonly property bool audioPlaying: audio.running || _pendingAudio !== null
    property string audioKind: ""
    property var _pendingAudio: null
    function _launchAudio(paths, kind) {
        audioKind = kind || "all";
        // no config: the user's mpv scripts (immersion tracking, the OSC) must not see card audio
        audio.command = ["mpv", "--no-config", "--no-video", "--really-quiet", "--"].concat(paths);
        audio.running = true;
    }
    function play(paths, kind) {
        if (!paths || paths.length === 0) {
            stopAudio();
            return;
        }
        if (audio.running) {
            // Wait for the previous mpv process to exit before launching the next one so its
            // delayed running=false transition cannot clobber the new audioKind highlight.
            _pendingAudio = { paths: paths, kind: kind || "all" };
            audioKind = kind || "all";
            audio.running = false;
            return;
        }
        _pendingAudio = null;
        _launchAudio(paths, kind);
    }
    function stopAudio() {
        _pendingAudio = null;
        audioKind = "";
        audio.running = false;
    }
    Process {
        id: audio
        onRunningChanged: {
            if (running)
                return;
            if (ar._pendingAudio !== null) {
                const next = ar._pendingAudio;
                ar._pendingAudio = null;
                ar._launchAudio(next.paths, next.kind);
            } else {
                ar.audioKind = "";
            }
        }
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
            loadDecks();
            loadTags();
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

    // ---- remining & batch snapshot upgrade (scripts/anki_remine.py) ----
    readonly property string remineScript: Quickshell.shellDir + "/scripts/anki_remine.py"
    property bool remineBusy: false
    property var remineData: null
    property string remineError: ""
    property int batchUpgradeable: -1
    property bool batchRunning: false
    property int batchDone: 0
    property int batchTotal: 0
    property int batchUpgraded: 0
    property int batchFailed: 0
    property string batchCurrent: ""

    property var _remineCb: null
    property string _remineOut: ""
    property string _remineMode: ""

    function _runRemine(mode, argv, payload, cb) {
        if (remineProc.running)
            return;
        remineBusy = true;
        remineError = "";
        _remineOut = "";
        _remineMode = mode;
        _remineCb = cb || null;
        remineProc.command = payload !== null
            ? ["bash", "-c", 'printf "%s" "$1" | python3 "$2" "$3"', "_", JSON.stringify(payload), remineScript, argv[0]]
            : ["python3", remineScript].concat(argv);
        remineProc.running = true;
    }

    Process {
        id: remineProc
        running: false
        stdout: SplitParser {
            onRead: line => ar._remineOut += line + "\n"
        }
        onExited: (code, _st) => {
            ar.remineBusy = false;
            const cb = ar._remineCb;
            const mode = ar._remineMode;
            ar._remineCb = null;
            ar._remineMode = "";
            let parsed = null;
            try {
                parsed = JSON.parse(ar._remineOut.trim());
            } catch (_e) {
                parsed = { error: ar._remineOut.trim() || ("Remine failed (exit " + code + ")") };
            }
            if (code !== 0 || !parsed || parsed.error) {
                ar.remineError = (parsed && parsed.error) ? parsed.error : "Remine failed";
                if (cb) cb(null, ar.remineError);
                return;
            }
            if (mode === "inspect") {
                ar.remineData = parsed;
            } else if (mode === "batch_scan") {
                ar.batchUpgradeable = parsed.count || 0;
            } else {
                // Media/span/definition updated in place — refresh active review card and browser
                if (ar.open && ar.page === "review")
                    ar.start();
                ar.edited("remine");
                if (mode === "recapture")
                    ar.showToast("Re-captured " + (parsed.picHeight ? parsed.picHeight + "p " : "") + "media");
                else if (mode === "respan")
                    ar.showToast("Updated sentence span & media");
                else if (mode === "refetch")
                    ar.showToast(parsed.message || "Rebuilt note via AJT");
            }
            if (cb) cb(parsed, "");
        }
    }

    function remineInspect(noteId, cb) {
        if (!noteId)
            return;
        remineData = null;
        _runRemine("inspect", ["inspect", String(noteId)], null, cb);
    }
    function remineRecapture(args, cb) {
        _runRemine("recapture", ["recapture"], args, cb);
    }
    function remineRespan(args, cb) {
        _runRemine("respan", ["respan"], args, cb);
    }
    function remineRefetch(noteId, term, reading, cb) {
        _runRemine("refetch", ["refetch"], { noteId: noteId, term: term || "", reading: reading || "" }, cb);
    }
    function batchScanUpgrades(cb) {
        _runRemine("batch_scan", ["batch_scan"], null, cb);
    }

    Process {
        id: batchProc
        running: false
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim())
                    return;
                let m;
                try {
                    m = JSON.parse(line);
                } catch (_e) {
                    return;
                }
                if (m.event === "progress") {
                    ar.batchDone = m.done || 0;
                    ar.batchTotal = m.total || 0;
                    ar.batchUpgraded = m.upgraded || 0;
                    ar.batchFailed = m.failed || 0;
                    ar.batchCurrent = m.current || "";
                } else if (m.event === "done") {
                    ar.batchUpgraded = m.upgraded || 0;
                    ar.batchFailed = m.failed || 0;
                    ar.batchTotal = m.total || 0;
                    ar.batchDone = ar.batchTotal;
                    ar.batchUpgradeable = Math.max(0, ar.batchUpgradeable - ar.batchUpgraded);
                }
            }
        }
        onExited: (_code, _st) => {
            const wasRunning = ar.batchRunning;
            ar.batchRunning = false;
            if (wasRunning) {
                if (ar.open && ar.page === "review")
                    ar.start();
                ar.edited("remine");
                ar.showToast("Batch remine: " + ar.batchUpgraded + " upgraded" + (ar.batchFailed > 0 ? ", " + ar.batchFailed + " failed" : ""));
            }
        }
    }

    function batchStartUpgrade(noteIds) {
        if (batchProc.running)
            return;
        batchRunning = true;
        batchDone = 0;
        batchTotal = 0;
        batchUpgraded = 0;
        batchFailed = 0;
        batchCurrent = "";
        if (noteIds && noteIds.length > 0) {
            batchProc.command = ["bash", "-c", 'printf "%s" "$1" | python3 "$2" batch_notes', "_",
                                 JSON.stringify({ noteIds: noteIds, animated: true, captureAudio: false }), remineScript];
        } else {
            batchProc.command = ["python3", remineScript, "batch_upgrade"];
        }
        batchProc.running = true;
    }
    function batchCancelUpgrade() {
        if (!batchProc.running)
            return;
        batchRunning = false;
        batchProc.running = false;
        showToast("Batch remine cancelled");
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
        function openStats(): void { ar.show("stats"); }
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
        function decks(): string { return JSON.stringify(ar.decks); }
        function setDeck(name: string): void { ar.setDeck(name); }
        function flag(n: int): void { ar.flagCard(n); }
        function bury(): void { ar.buryCard(); }
        function suspend(): void { ar.suspendCard(); }
        function unbury(): void { ar.unburyDeck("all"); }
        function stats(): string {
            return JSON.stringify({ answered: ar.answered, good: ar.sessionGood, again: ar.sessionAgain,
                                    accuracy: ar.accuracy, pacePerMin: ar.pacePerMin });
        }
        function batchScan(): void { ar.batchScanUpgrades(); }
        function batchUpgrade(): void { ar.batchStartUpgrade(); }
        function batchStatus(): string {
            return JSON.stringify({ running: ar.batchRunning, done: ar.batchDone, total: ar.batchTotal,
                                    upgraded: ar.batchUpgraded, failed: ar.batchFailed,
                                    upgradeable: ar.batchUpgradeable, current: ar.batchCurrent });
        }
    }
}
