pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// TV's games: its own library (tv/scripts/games.py: folders added in TV, matched on the Touhou table / VNDB / IGDB,
// art from SteamGridDB), newest played first. Play runs one game at a time through tv/scripts/game_run.sh (umu-run + Proton for Windows games, inside
// gamescope by TvState's game settings); playtime of own games is kept by the worker.
Singleton {
    id: gm

    property var items: []
    property bool loaded: false
    property var own: []        // the library's raw entries (games.py `game`)
    property var keys: ({ igdb: false, sgdb: false, igdbId: false, igdbSecret: false, sgdbKey: false })
    // the last key test (this session): {igdb, sgdb: "ok" | "missing" | error}, null = not run; testingKeys while one runs
    property var keyTest: null
    property bool testingKeys: false
    property real _at: 0

    signal added(string gid)
    signal failed(string msg)
    signal ended(var item, int seconds, bool crashed, string logTail)

    function refresh(force) {
        if (_listing || !force && loaded && Date.now() - _at < 60000)
            return;
        _at = Date.now();
        _listing = true;
        worker.request({ op: "list" }, r => {
            gm._listing = false;
            if (r.ok)
                gm.own = r.data.games;
            gm.loaded = true;
            gm._merge();
            if (r.ok && !gm._backfilled)
                gm.backfill();
        });
    }
    property bool _listing: false
    function _merge() {
        items = own.map(g => _ownItem(g)).sort((x, y) => y.last - x.last || x.title.localeCompare(y.title));
    }
    function byId(gid) { return items.find(i => i.gid === gid) || null; }
    function _entry(gid) { return own.find(g => g.id === gid) || null; }
    function _put(g) {
        const list = own.filter(x => x.id !== g.id);
        list.push(g);
        own = list;
        _merge();
    }

    // ---- the worker (one JSON object per line; replies {ok, data} | {ok: false, error}) ----
    LineWorker {
        id: worker
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/games.py"]
        waitReady: true
        onEvent: obj => {
            if (obj.ready && obj.keys)
                gm.keys = obj.keys;
        }
    }
    function _call(req, done, then) {
        worker.request(req, r => {
            if (r.ok && then)
                then(r.data);
            if (!r.ok)
                gm.failed(r.error || "failed");
            if (done)
                done(r.ok, r.ok ? r.data : r.error);
        });
    }

    // ---- browsing a folder (the add page's first step) ----
    // browse = { path, parent, entries: [{name, path, dir, game}], loading, error }
    property var browse: ({ path: "", parent: "", entries: [], loading: false, error: "" })
    property int _browseSeq: 0
    function open(path) {
        const seq = ++_browseSeq;
        browse = Object.assign({}, browse, { loading: true, error: "" });
        worker.request({ op: "ls", path: path || (TvState.gameRoots[0] || "/mnt/GAME_DISK") }, r => {
            if (seq !== gm._browseSeq)
                return;
            gm.browse = r.ok ? Object.assign({ loading: false, error: "" }, r.data)
                             : Object.assign({}, gm.browse, { loading: false, error: r.error });
        });
    }
    function up() {
        if (browse.parent)
            open(browse.parent);
    }

    // ---- detect → match → add ----
    // detected = games.py detect reply ({dir, title, exes, clear, installer, lutris}) or null
    property var detected: null
    property bool detecting: false
    function detect(dir, done) {
        detecting = true;
        detected = null;
        _call({ op: "detect", dir: dir }, (ok, d) => {
            gm.detecting = false;
            if (done)
                done(ok, d);
        }, d => gm.detected = d);
    }
    // candidates = [{source: touhou|vndb|igdb, id, title, alttitle, year, cover}]; missing = sources without keys;
    // auto = a clear pick (Touhou table / the one exact title): add it straight away, skipping the match step
    property var candidates: []
    property var missing: []
    property var auto: null
    property bool matching: false
    property int _matchSeq: 0
    function match(title, exe, done) {
        const seq = ++_matchSeq;
        matching = true;
        _call({ op: "match", title: title, exe: exe || "" }, (ok, d) => {
            if (seq !== gm._matchSeq)
                return;
            gm.matching = false;
            if (done)
                done(ok, d);
        }, d => {
            if (seq !== gm._matchSeq)
                return;
            gm.candidates = d.candidates;
            gm.missing = d.missing;
            gm.auto = d.auto || null;
        });
    }
    property bool adding: false
    // match: a candidate, or null to keep the title (no metadata)
    function add(dir, exe, kind, title, match, done) {
        adding = true;
        _call({ op: "add", dir: dir, exe: exe, kind: kind, title: title, match: match }, (ok, d) => {
            gm.adding = false;
            if (done)
                done(ok, d);
        }, d => {
            gm._put(d.game);
            gm.added(d.game.id);
        });
    }
    function refetch(gid, match, done) {
        _call(match ? { op: "refetch", gid: gid, match: match } : { op: "refetch", gid: gid }, done, d => gm._put(d.game));
    }
    // fields: exe, kind, prefix, proton, gamescope (null = TV's setting), title
    function update(gid, fields, done) {
        _call({ op: "update", gid: gid, fields: fields }, done, d => gm._put(d.game));
    }
    function remove(gid, done) {
        _call({ op: "remove", gid: gid }, done, () => {
            gm.own = gm.own.filter(g => g.id !== gid);
            gm._merge();
        });
    }

    // ---- art: picking another picture, filling gaps ----
    // artOptions = {gid, kind, options: [{url, thumb, w, h, style, source: sgdb|vndb|igdb|exe}], current} | null
    property var artOptions: null
    property bool loadingArt: false
    property int _artSeq: 0
    // kind: cover | hero | logo | icon
    function loadArtOptions(gid, kind, done) {
        const seq = ++_artSeq;
        loadingArt = true;
        _call({ op: "artOptions", gid: gid, kind: kind }, (ok, d) => {
            if (seq !== gm._artSeq)
                return;
            gm.loadingArt = false;
            if (done)
                done(ok, d);
        }, d => {
            if (seq === gm._artSeq)
                gm.artOptions = Object.assign({ gid: gid, kind: kind }, d);
        });
    }
    // the picked picture stays through "Refresh info" (same match); a new match clears picks
    function setArt(gid, kind, url, done) {
        _call({ op: "setArt", gid: gid, kind: kind, url: url }, done, d => gm._put(d.game));
    }
    property bool backfilling: false
    property bool _backfilled: false
    // fills empty, unpinned art (icons included) of every own game; once per session + after keys change
    function backfill(done) {
        if (backfilling)
            return;
        backfilling = true;
        _backfilled = true;
        _call({ op: "backfill" }, (ok, d) => {
            gm.backfilling = false;
            if (done)
                done(ok, d);
        }, d => {
            if (d.updated.length)
                worker.request({ op: "list" }, r => {
                    if (r.ok) {
                        gm.own = r.data.games;
                        gm._merge();
                    }
                });
        });
    }

    // ---- metadata keys (kept by the worker in a 0600 file; QML only learns whether each is set) ----
    function setKeys(obj, done) {
        _call(Object.assign({ op: "setKeys" }, obj), done, d => {
            gm.keys = d;
            if (d.sgdb || d.igdb)
                gm.backfill();
        });
    }
    // done(ok, {igdb: "ok" | "missing" | error, sgdb: ...})
    function testKeys(done) {
        testingKeys = true;
        _call({ op: "testKeys" }, (ok, d) => {
            gm.testingKeys = false;
            if (ok)
                gm.keyTest = d;
            if (done)
                done(ok, d);
        }, null);
    }

    // ---- playing ----
    // A game runs in its own systemd user unit (tv-game-<gid>, started by tv/scripts/game_watch.py), so a TV reload or
    // quit leaves it running; the watcher says when its window is up / gone and when the unit ends, and is attached
    // again on load. running = { item, startedAt, unit, ready, cancelled } from Play until the unit ends, else null;
    // launching = { item, phase, startedAt, slow } until the first window (or the timeout), else null.
    // phase: gamescope | runtime | download | prefix | starting
    property var running: null
    property var launching: null
    readonly property int launchTimeoutMs: 60000
    // the game's window is up (late: the timeout passed first, TV steps aside anyway); gameDown: its window went
    // (Wine may still be shutting down; `ended` follows when the unit is gone)
    signal gameUp(var item, bool late)
    signal gameDown(var item)
    function _unit(gid) { return "tv-game-" + gid.replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 80); }
    function _log(gid) { return Paths.cache + "/tv/games/" + gid + "/last.log"; }
    // Touhou's game speed is its frame rate (one logic tick per frame): always 60, whatever the TV limit
    function _fps(g) { return g.source === "touhou" ? 60 : TvState.gameFps; }
    function launch(it) {
        if (running) {
            failed(running.item.title + " is still running");
            return false;
        }
        const g = _entry(it.gid);
        if (!g)
            return false;
        watcher.environment = {
            GR_LOG: _log(g.id),
            GR_W: String(TvState.gameRes[0]), GR_H: String(TvState.gameRes[1]), GR_FPS: String(_fps(g)),
            GR_KIND: g.kind, GR_EXE: g.exe, GR_DIR: "",
            GR_PREFIX: g.prefix || TvState.prefixRoot + "/" + g.id,
            GR_PROTON: g.proton || TvState.proton,
            GR_GAMESCOPE: (g.gamescope === null || g.gamescope === undefined ? TvState.gamescope : g.gamescope) ? "1" : "0"
        };
        _follow(it, "start", Date.now());
        return true;
    }
    function _follow(it, how, startedAt) {
        const unit = _unit(it.gid);
        running = { item: it, startedAt: startedAt, unit: unit, ready: false, cancelled: false };
        launching = { item: it, phase: "", startedAt: startedAt, slow: false };
        watcher.command = ["python3", "-I", Quickshell.shellDir + "/scripts/game_watch.py", how, unit].concat(how === "start" ? [it.gid] : []);
        watcher.running = true;
        // a run attached past the timeout counts as slow already (no second step-aside)
        const left = launchTimeoutMs - (Date.now() - startedAt);
        if (left > 0) {
            launchTimer.interval = Math.max(3000, left);
            launchTimer.restart();
        } else {
            launching = Object.assign({}, launching, { slow: true });
        }
    }
    // The game plays fullscreen on its own workspace (`tvgame`, game_watch.py moves its windows there and switches to
    // it as the window comes, under TV); fromWs is the workspace left. leaveGameWs goes back to it, if the game's is
    // still the active one: TvState calls it once TV covers the screen again.
    property string fromWs: ""
    function leaveGameWs() {
        if (fromWs)
            Quickshell.execDetached(["python3", "-I", Quickshell.shellDir + "/scripts/game_watch.py", "back", fromWs]);
    }
    // the game's window gets the keys (TvState's hand-over, after TV let go of the keyboard)
    function focusGame() {
        if (running)
            Quickshell.execDetached(["python3", "-I", Quickshell.shellDir + "/scripts/game_watch.py", "focus", running.unit]);
    }
    // stop launching / quit the game: the whole unit goes (gamescope, Wine, the game)
    function cancel() {
        if (!running)
            return;
        running = Object.assign({}, running, { cancelled: true });
        Quickshell.execDetached(["systemctl", "--user", "stop", running.unit]);
    }
    function stop() { cancel(); }
    // the first window: launching ends. Said once per run: not again after the timeout already said it, nor for a
    // window that was already up when a reload attached (TV may be up over the game on purpose)
    function _ready() {
        launchTimer.stop();
        if (!launching)
            return;
        const it = launching.item, quiet = launching.slow || Date.now() - _attachedAt < 1500;
        launching = null;
        running = Object.assign({}, running, { ready: true });
        if (!quiet)
            gameUp(it, false);
    }
    property real _attachedAt: 0
    // the timeout: launching stays (slow, "Still starting…") until a window or the end, TV steps aside anyway
    Timer {
        id: launchTimer
        onTriggered: if (gm.launching) {
            gm.launching = Object.assign({}, gm.launching, { slow: true });
            gm.gameUp(gm.launching.item, true);
        }
    }
    Process {
        id: watcher
        stdout: SplitParser {
            onRead: line => {
                let ev;
                try { ev = JSON.parse(line); } catch (e) { return; }
                gm._event(ev);
            }
        }
        // the watcher died without an exit event (killed): the unit may still run; find it again
        onExited: if (gm.running && !gm._exited) Qt.callLater(gm._find)
        onStarted: gm._exited = false
    }
    property bool _exited: false
    function _event(ev) {
        if (!running)
            return;
        switch (ev.ev) {
        case "started":
            if (ev.from)
                fromWs = ev.from;
            if (ev.started)
                running = Object.assign({}, running, { startedAt: ev.started * 1000 });
            break;
        case "phase":
            if (launching)
                launching = Object.assign({}, launching, { phase: ev.phase });
            break;
        case "window":
            if (ev.from)
                fromWs = ev.from;
            if (launching)
                _ready();
            break;
        case "closed":
            gameDown(running.item);
            break;
        case "error":
            failed(ev.error);
            break;
        case "exit":
            _exited = true;
            _end(ev.code);
            break;
        }
    }
    function _end(code) {
        const run = running;
        launchTimer.stop();
        running = null;
        launching = null;
        if (!run)
            return;
        const secs = Math.round((Date.now() - run.startedAt) / 1000);
        // died before showing a window, and not stopped by us
        const crashed = !run.ready && !run.cancelled && code !== 0;
        if (secs >= 5 && !crashed)
            _call({ op: "played", gid: run.item.gid, seconds: secs, at: Math.round(Date.now() / 1000) }, null, d => gm._put(d.game));
        if (!crashed) {
            ended(run.item, secs, false, "");
            return;
        }
        logTail.item = run.item;
        logTail.secs = secs;
        logTail.command = ["tail", "-n", "6", _log(run.item.gid)];
        logTail.running = true;
    }
    // on load (and after a lost watcher): a game unit still running is followed again; TV comes up stepped aside
    // through `keep` (TvState) when it was away
    function _find() {
        finder.running = true;
    }
    Process {
        id: finder
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/game_watch.py", "find"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(l => l);
                if (!lines.length) {
                    // the watcher went with the unit already gone: end the run without an exit code
                    if (gm.running && !watcher.running)
                        gm._end(-1);
                    return;
                }
                let u;
                try { u = JSON.parse(lines[0]); } catch (e) { return; }
                gm._attach(u.gid, u.started * 1000);
            }
        }
    }
    property var _pending: null
    function _attach(gid, startedAt) {
        if (watcher.running)
            return;
        const it = byId(gid);
        if (!it) {
            // the library isn't listed yet: try again once it is
            _pending = { gid: gid, startedAt: startedAt };
            refresh(false);
            return;
        }
        _pending = null;
        _attachedAt = Date.now();
        _follow(it, "attach", startedAt);
    }
    onItemsChanged: if (_pending) _attach(_pending.gid, _pending.startedAt)
    Component.onCompleted: _find()
    Process {
        id: logTail
        property var item
        property int secs
        stdout: StdioCollector {
            onStreamFinished: gm.ended(logTail.item, logTail.secs, true, text.trim())
        }
    }

    // ---- card items ----
    function _hours(s) {
        const h = s / 3600;
        return h < 1 ? Math.max(1, Math.round(s / 60)) + " min played" : (Math.round(h * 10) / 10) + " h played";
    }
    readonly property var _sourceNames: ({ touhou: "Touhou", vndb: "VNDB", igdb: "IGDB" })
    function _ownItem(g) {
        const art = g.art || {}, meta = g.meta || {};
        const cover = art.cover ? "file://" + art.cover : "", hero = art.hero ? "file://" + art.hero : "";
        const played = g.seconds > 0 ? _hours(g.seconds) : "Not played yet";
        const kind = g.kind === "native" ? "Linux" : "Windows";
        return {
            key: "game:own:" + g.id, kind: "game", source: "own", gid: g.id, title: g.title, jp: !!g.jp, jpTitle: g.jp || "",
            meta: [(meta.developer || kind), played], caption: g.title, detail: played,
            thumb: hero || cover, thumbNarrow: !hero && !!cover, glyph: "sports_esports",
            poster: cover, logo: art.logo ? "file://" + art.logo : "", icon: art.icon ? "file://" + art.icon : "", shots: (art.shots || []).map(p => "file://" + p),
            backdrop: hero || cover, backdropWide: !!hero, posterAspect: 2 / 3,
            summary: meta.summary || "", genres: meta.genres || [], released: meta.released || "",
            progress: -1, duration: "",
            primary: "Play", primaryIcon: "sports_esports", secondary: "Details", alt: "Refresh info", altIcon: "refresh",
            pills: [kind].concat((meta.genres || []).slice(0, 2), g.seconds > 0 ? [_hours(g.seconds)] : []),
            list: [], last: g.last || g.added || 0, played: g.last || 0, seconds: g.seconds || 0,
            metaSource: _sourceNames[g.source] || "", dir: g.dir, exe: g.exe
        };
    }
}
