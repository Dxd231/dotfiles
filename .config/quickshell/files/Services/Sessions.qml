pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.Services

// Smart Session Restore for Material Finder:
// - Persists live multi-window/tab snapshots and a rolling history of the last 5 meaningful closed
//   sessions to Paths.state + "/files-sessions.json".
// - Anti-mess pruning: deduplicates tabs within each window, drops brief drive-by tabs (< 5 s with
//   no actions when other tabs exist), validates disk paths in batch via qs-files `check_paths`, and
//   excludes trivial single-tab Home-only sessions from rolling history.
// - On a bare fresh launch, offers a non-intrusive Smart Resume Banner instead of dumping stale tabs.
// - On Hyprland Session.qml restore (`--restore` / `QS_FILES_RESTORE=1`), auto-restores all windows
//   and tabs directly so Session.qml pairs each window by title onto its saved workspace.
Singleton {
    id: sessions

    readonly property int maxHistory: 5
    readonly property int driveByMs: 5000
    readonly property string storePath: Paths.state + "/files-sessions.json"

    // Rolling list (newest first, up to maxHistory) of pruned closed sessions
    property var history: []
    // Last live multi-window snapshot (updated while windows are open)
    property var live: null
    property bool loaded: false

    // Smart Resume Banner state (shown only on bare fresh launch when a meaningful session exists)
    property var bannerSession: null
    property bool bannerVisible: false
    property bool _bannerDismissed: false

    // Live disk path validation map: { "<path>": { exists: bool, dir: bool } }
    property var pathStatus: ({})
    property bool validating: false

    // Attached files/shell.qml root (owns `sets`, `newWindow`, `curSet`, `curTab`)
    property var _shell: null
    property bool _restoring: false
    property bool _pendingStartup: false
    property bool _pendingBare: false
    property bool _pendingAuto: false
    property bool _committed: false

    signal restored(int tabCount, int skippedCount)

    function attach(shellRoot) {
        _shell = shellRoot;
    }

    // Called once at startup from files/shell.qml
    function evaluateStartup(bareLaunch, autoRestore) {
        if (!loaded) {
            _pendingStartup = true;
            _pendingBare = bareLaunch;
            _pendingAuto = autoRestore;
            return;
        }
        _runStartup(bareLaunch, autoRestore);
    }

    function _runStartup(bareLaunch, autoRestore) {
        _pendingStartup = false;
        const cand = _latestCandidate();
        if (autoRestore) {
            if (!cand || !cand.windows || !cand.windows.length) {
                if (_shell && _shell.sets.length === 0)
                    _shell.newWindow("");
                return;
            }
            validateSession(cand, () => {
                const count = restoreSession(cand, { mode: "replace", selected: null, silent: true });
                if (count === 0 && _shell && _shell.sets.length === 0)
                    _shell.newWindow("");
            });
            return;
        }
        if (bareLaunch && !_bannerDismissed && cand && _isMeaningful(cand)) {
            bannerSession = cand;
            validateSession(cand, () => {
                if (_bannerDismissed)
                    return;
                const avail = countAvailable(cand);
                if (avail > 0)
                    bannerVisible = true;
            });
        }
    }

    function _latestCandidate() {
        // If the previous process crashed without committing, `live` may be newer than `history[0]`
        const h0 = history.length > 0 ? history[0] : null;
        if (live && live.windows && live.windows.length > 0) {
            const prunedLive = _prune(live);
            if (_isMeaningful(prunedLive) && (!h0 || (prunedLive.savedAt || 0) > (h0.savedAt || 0)))
                return prunedLive;
        }
        return h0;
    }

    function dismissBanner() {
        _bannerDismissed = true;
        bannerVisible = false;
    }

    // ---- Live capture (debounced) ----
    function scheduleCapture() {
        if (_restoring || !_shell || _shell.pickerOnly)
            return;
        captureTimer.restart();
    }

    Timer {
        id: captureTimer
        interval: 1500
        onTriggered: sessions.captureLive()
    }

    function _snapshotShell() {
        if (!_shell || !_shell.sets || _shell.sets.length === 0)
            return null;
        const wins = [];
        for (let i = 0; i < _shell.sets.length; i++) {
            const set = _shell.sets[i];
            if (!set || !set.open || set.open.length === 0)
                continue;
            const tabs = [];
            let activeIdx = 0;
            for (let j = 0; j < set.open.length; j++) {
                const t = set.open[j];
                if (!t || !t.path)
                    continue;
                // the Vault's tabs are never saved; others forget the vault folders in their history
                if (Vault.inside(t.path))
                    continue;
                if (t === set.current)
                    activeIdx = tabs.length;
                const s = t.snapshot();
                s.back = s.back.filter(p => !Vault.inside(p));
                s.forward = s.forward.filter(p => !Vault.inside(p));
                if (Vault.inside(s.current))
                    s.current = "";
                tabs.push(s);
            }
            if (tabs.length > 0)
                wins.push({ active: activeIdx, tabs: tabs });
        }
        if (wins.length === 0)
            return null;
        return {
            id: "s-" + Date.now() + "-" + Math.floor(Math.random() * 10000),
            savedAt: Date.now(),
            windows: wins
        };
    }

    function captureLive() {
        if (_restoring || !loaded)
            return;
        const snap = _snapshotShell();
        if (!snap)
            return;
        _committed = false;
        live = snap;
        _writeStore();
    }

    // Called when the last window is about to close or on clean shutdown
    function commitClosed() {
        if (_committed || !loaded)
            return;
        captureTimer.stop();
        const raw = _snapshotShell() || live;
        if (!raw)
            return;
        _committed = true;
        const pruned = _prune(raw);
        if (_isMeaningful(pruned)) {
            const sig = _signature(pruned);
            const next = [pruned].concat(history.filter(h => _signature(h) !== sig)).slice(0, maxHistory);
            history = next;
        }
        live = pruned;
        _writeStore();
    }

    // ---- Smart Anti-Mess Pruning ----
    function _prune(raw) {
        if (!raw || !Array.isArray(raw.windows))
            return { id: raw ? raw.id : "", savedAt: raw ? raw.savedAt : Date.now(), windows: [] };
        const outWins = [];
        for (let w = 0; w < raw.windows.length; w++) {
            const win = raw.windows[w];
            const srcTabs = Array.isArray(win.tabs) ? win.tabs : [];
            if (srcTabs.length === 0)
                continue;
            const origActive = Math.max(0, Math.min(srcTabs.length - 1, Number(win.active) || 0));

            // 1) Deduplicate identical paths within the same window (keep active or most engaged)
            const byPath = {};
            const dedup = [];
            for (let i = 0; i < srcTabs.length; i++) {
                const t = srcTabs[i];
                if (!t || !t.path)
                    continue;
                const isAct = (i === origActive);
                const score = (isAct ? 1000000 : 0) + (t.acted ? 10000 : 0) + (Number(t.dwellMs) || 0);
                if (byPath[t.path] === undefined) {
                    byPath[t.path] = dedup.length;
                    dedup.push({ tab: t, isAct: isAct, score: score });
                } else {
                    const prev = dedup[byPath[t.path]];
                    if (score > prev.score)
                        dedup[byPath[t.path]] = { tab: t, isAct: isAct || prev.isAct, score: score };
                    else if (isAct)
                        prev.isAct = true;
                }
            }

            // 2) Filter out brief drive-by tabs (< 5 s, no actions, not active) when > 1 tab remains
            let kept = dedup;
            if (dedup.length > 1) {
                const filtered = dedup.filter(item => item.isAct || item.tab.acted || (Number(item.tab.dwellMs) || 0) >= driveByMs);
                if (filtered.length > 0)
                    kept = filtered;
            }

            let newActive = 0;
            const finalTabs = kept.map((item, idx) => {
                if (item.isAct)
                    newActive = idx;
                return item.tab;
            });
            if (finalTabs.length > 0)
                outWins.push({ active: newActive, tabs: finalTabs });
        }
        return {
            id: raw.id || ("s-" + Date.now()),
            savedAt: Number(raw.savedAt) || Date.now(),
            windows: outWins
        };
    }

    function _isMeaningful(session) {
        if (!session || !Array.isArray(session.windows) || session.windows.length === 0)
            return false;
        let total = 0;
        for (const w of session.windows)
            total += (w.tabs || []).length;
        if (total === 0)
            return false;
        if (session.windows.length === 1 && total === 1) {
            const t = session.windows[0].tabs[0];
            const hasSearch = !!(t.query || (t.chips && Object.keys(t.chips).length > 0));
            if (t.path === Places.home && !hasSearch)
                return false;
        }
        return true;
    }

    function _signature(session) {
        if (!session || !Array.isArray(session.windows))
            return "";
        return session.windows.map(w => (w.tabs || []).map(t => t.path).join("|")).join("||");
    }

    // ---- Path Validation (via Rust qs-files `check_paths`) ----
    function isVirtualPath(p) {
        return !p || p === Places.recents || Tags.isTagPath(p) || Nearby.isDevicePath(p);
    }

    function isPathAvailable(p) {
        if (isVirtualPath(p))
            return true;
        const st = pathStatus[p];
        return st ? !!st.exists : true; // optimistic until checked
    }

    function isPathCheckedMissing(p) {
        if (isVirtualPath(p))
            return false;
        const st = pathStatus[p];
        return st !== undefined && !st.exists;
    }

    function countAvailable(session) {
        if (!session || !session.windows)
            return 0;
        let n = 0;
        for (let i = 0; i < session.windows.length; i++) {
            const tabs = session.windows[i].tabs || [];
            for (let j = 0; j < tabs.length; j++)
                if (isPathAvailable(tabs[j].path))
                    n++;
        }
        return n;
    }

    function countMissing(session) {
        if (!session || !session.windows)
            return 0;
        let n = 0;
        for (let i = 0; i < session.windows.length; i++) {
            const tabs = session.windows[i].tabs || [];
            for (let j = 0; j < tabs.length; j++)
                if (isPathCheckedMissing(tabs[j].path))
                    n++;
        }
        return n;
    }

    function totalTabs(session) {
        if (!session || !session.windows)
            return 0;
        let n = 0;
        for (let i = 0; i < session.windows.length; i++)
            n += (session.windows[i].tabs ? session.windows[i].tabs.length : 0);
        return n;
    }

    function validateSession(session, done) {
        if (!session || !Array.isArray(session.windows)) {
            if (done) done();
            return;
        }
        const want = [];
        for (const w of session.windows) {
            for (const t of (w.tabs || [])) {
                if (t && t.path && !isVirtualPath(t.path) && want.indexOf(t.path) < 0)
                    want.push(t.path);
            }
        }
        if (want.length === 0) {
            if (done) done();
            return;
        }
        validating = true;
        Fs.request({ op: "check_paths", paths: want }, r => {
            validating = false;
            if (r && r.results) {
                const next = Object.assign({}, pathStatus);
                for (const k of Object.keys(r.results))
                    next[k] = r.results[k];
                pathStatus = next;
            }
            if (done) done();
        });
    }

    // ---- Restore Execution ----
    // opts: { mode: "replace" | "append" | "newWindow", selected: { "w:t": true } | null, silent: bool }
    function restoreSession(session, opts) {
        if (!_shell || !session || !Array.isArray(session.windows))
            return 0;
        opts = opts || {};
        const mode = opts.mode || "replace";
        const sel = opts.selected || null;
        const silent = !!opts.silent;

        // Collect selected & available tabs grouped by window
        const groups = [];
        let skipped = 0;
        for (let w = 0; w < session.windows.length; w++) {
            const win = session.windows[w];
            const tabs = win.tabs || [];
            const activeIdx = Math.max(0, Math.min(tabs.length - 1, Number(win.active) || 0));
            const picked = [];
            let newActive = 0;
            for (let t = 0; t < tabs.length; t++) {
                const key = w + ":" + t;
                if (sel && !sel[key])
                    continue;
                const snap = tabs[t];
                if (isPathCheckedMissing(snap.path)) {
                    skipped++;
                    continue;
                }
                if (t === activeIdx)
                    newActive = picked.length;
                picked.push(snap);
            }
            if (picked.length > 0)
                groups.push({ active: newActive, tabs: picked });
        }

        if (groups.length === 0) {
            if (!silent && skipped > 0)
                Ops.say("Saved folders are no longer available");
            return 0;
        }

        _restoring = true;
        dismissBanner();
        let openedCount = 0;

        if (mode === "newWindow") {
            for (const g of groups)
                openedCount += _openGroupInNewWindow(g);
        } else if (mode === "append") {
            const target = _shell.curSet || _shell.newWindow(groups[0].tabs[0].path);
            for (let gi = 0; gi < groups.length; gi++) {
                const g = groups[gi];
                if (gi === 0) {
                    let actTab = null;
                    for (let i = 0; i < g.tabs.length; i++) {
                        const nt = target.add(g.tabs[i].path, i === g.active);
                        nt.applySnapshot(g.tabs[i]);
                        if (i === g.active)
                            actTab = nt;
                        openedCount++;
                    }
                    if (actTab)
                        target.current = actTab;
                } else {
                    openedCount += _openGroupInNewWindow(g);
                }
            }
        } else {
            // "replace": reuse current window for group 0, spawn new windows for additional groups
            const cur = _shell.curSet;
            for (let gi = 0; gi < groups.length; gi++) {
                const g = groups[gi];
                if (gi === 0 && cur) {
                    const oldTabs = cur.list.slice();
                    let actTab = null;
                    for (let i = 0; i < g.tabs.length; i++) {
                        const nt = cur.add(g.tabs[i].path, i === g.active);
                        nt.applySnapshot(g.tabs[i]);
                        if (i === g.active)
                            actTab = nt;
                        openedCount++;
                    }
                    if (actTab)
                        cur.current = actTab;
                    // Drop the initial placeholder tab(s) cleanly without closing the window
                    const keep = cur.list.filter(t => oldTabs.indexOf(t) < 0);
                    cur.list = keep;
                    for (const ot of oldTabs)
                        ot.destroy();
                } else {
                    openedCount += _openGroupInNewWindow(g);
                }
            }
        }

        _restoring = false;
        scheduleCapture();
        restored(openedCount, skipped);
        if (!silent) {
            const msg = openedCount === 1 ? "Restored 1 tab" : "Restored " + openedCount + " tabs";
            Ops.say(skipped > 0 ? msg + " (" + skipped + " unavailable skipped)" : msg);
        }
        return openedCount;
    }

    function _openGroupInNewWindow(g) {
        if (!g || !g.tabs.length)
            return 0;
        const set = _shell.newWindow(g.tabs[0].path);
        const first = set.current;
        if (first)
            first.applySnapshot(g.tabs[0]);
        let actTab = first;
        for (let i = 1; i < g.tabs.length; i++) {
            const nt = set.add(g.tabs[i].path, i === g.active);
            nt.applySnapshot(g.tabs[i]);
            if (i === g.active)
                actTab = nt;
        }
        if (actTab)
            set.current = actTab;
        return g.tabs.length;
    }

    function deleteHistory(id) {
        history = history.filter(h => h.id !== id);
        if (bannerSession && bannerSession.id === id) {
            bannerVisible = false;
            bannerSession = history.length > 0 ? history[0] : null;
        }
        _writeStore();
    }

    function clearHistory() {
        history = [];
        bannerVisible = false;
        bannerSession = null;
        _writeStore();
    }

    // Human-readable relative time ("Just now", "12m ago", "2h ago", "Yesterday")
    function relativeTime(ms) {
        const diff = Math.max(0, Date.now() - (Number(ms) || 0));
        const sec = Math.floor(diff / 1000);
        if (sec < 60) return "Just now";
        const min = Math.floor(sec / 60);
        if (min < 60) return min + "m ago";
        const hr = Math.floor(min / 60);
        if (hr < 24) return hr + "h ago";
        const days = Math.floor(hr / 24);
        if (days === 1) return "Yesterday";
        return days + "d ago";
    }

    // Compact summary of folder names for the Smart Resume Banner
    function summaryNames(session, maxNames) {
        maxNames = maxNames || 3;
        if (!session || !Array.isArray(session.windows))
            return "";
        const names = [];
        for (const w of session.windows) {
            for (const t of (w.tabs || [])) {
                if (isPathCheckedMissing(t.path))
                    continue;
                const n = t.name || t.path;
                if (n && names.indexOf(n) < 0)
                    names.push(n);
            }
        }
        if (names.length === 0)
            return "";
        if (names.length <= maxNames)
            return names.join(", ");
        return names.slice(0, maxNames).join(", ") + " +" + (names.length - maxNames);
    }

    // ---- Persistence ----
    function _writeStore() {
        store.setText(JSON.stringify({ version: 1, live: live, history: history }));
    }

    FileView {
        id: store
        path: sessions.storePath
        blockLoading: true
        onLoaded: {
            try {
                const data = JSON.parse(text());
                if (data && typeof data === "object") {
                    sessions.live = data.live || null;
                    sessions.history = Array.isArray(data.history) ? data.history.slice(0, sessions.maxHistory) : [];
                }
            } catch (e) {}
            sessions.loaded = true;
            if (sessions._pendingStartup)
                sessions._runStartup(sessions._pendingBare, sessions._pendingAuto);
        }
        onLoadFailed: {
            sessions.loaded = true;
            if (sessions._pendingStartup)
                sessions._runStartup(sessions._pendingBare, sessions._pendingAuto);
        }
    }
}
