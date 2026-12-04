pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs
import qs.Services

// Daily hydration tracker measured in glasses/cups.
// Tracks today's timestamped drink log, historical daily totals (for streaks, weekly flow, and HeatmapGrid),
// DayMarks busy/rest goal adjustments, and smart interval reminders that stay quiet during fullscreen, mpv,
// manga reading, TV mode, DND, or lock/screensaver. Persisted to <state>/hydration.json.
Singleton {
    id: hydration

    // Emitted once per day when logging a drink takes today across todayGoal
    signal goalReached()
    // Emitted when a smart reminder notification is dispatched
    signal reminderFired()

    readonly property string stateDir: Paths.state
    readonly property var intervalPresets: [30, 45, 60, 90]

    // ---- persisted state ----
    property int goal: 8
    property bool reminderEnabled: true
    property int reminderIntervalMin: 60
    property string goalDay: ""
    property double lastDrinkAt: 0
    property double snoozeUntil: 0
    // dayKey ("yyyy-MM-dd") -> glass count
    property var days: ({})
    // today's drink entries: [{ id, at, amount, day }], newest first
    property var logs: []

    // ---- live clock & derived state ----
    property double _sessionStartMs: Date.now()
    property double nowMs: Date.now()
    property int _seq: 0
    property bool _loaded: false
    property bool reminderDue: false

    readonly property string todayKey: dayKey(nowMs)
    readonly property int todayCount: days[todayKey] || 0
    readonly property int todayGoal: goalOn(todayKey)
    readonly property int toGo: Math.max(0, todayGoal - todayCount)
    readonly property bool goalMet: todayCount >= todayGoal
    readonly property bool overGoal: todayCount > todayGoal
    readonly property real progress: Math.min(1, todayCount / Math.max(1, todayGoal))
    readonly property real overProgress: overGoal ? Math.min(1, (todayCount - todayGoal) / Math.max(1, todayGoal)) : 0

    readonly property var todayLogs: {
        const k = todayKey;
        return (logs || []).filter(e => e && e.day === k);
    }

    property int streak: 0
    property int best: 0
    property var weekDays: []
    property real weekAverage: 0
    property string lastGoalDay: ""

    readonly property bool fullscreenActive: !!(Hyprland.focusedMonitor?.activeWorkspace?.hasFullscreen)
    readonly property bool quiet: Mpv.playing || Manga.open || Session.blocked || Tv.up || Tv.gameWs || Sound.muted || fullscreenActive

    readonly property double _baseAnchorMs: lastDrinkAt > 0 ? lastDrinkAt : _sessionStartMs
    readonly property double nextFireAt: Math.max(_baseAnchorMs + reminderIntervalMin * 60000, snoozeUntil)
    // minutes until next reminder: -1 when off or goal met, 0 when due
    readonly property int nextReminderMin: {
        if (!reminderEnabled || goalMet)
            return -1;
        if (reminderDue)
            return 0;
        return Math.max(0, Math.ceil((nextFireAt - nowMs) / 60000));
    }

    function pad(n) {
        return n < 10 ? "0" + n : String(n);
    }

    function dayKey(ms) {
        const d = new Date(ms);
        return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate());
    }

    function isValidDayKey(key) {
        const s = String(key || "");
        if (!/^\d{4}-\d{2}-\d{2}$/.test(s))
            return false;
        const p = s.split("-");
        const y = +p[0], m = +p[1], d = +p[2];
        const dt = new Date(y, m - 1, d);
        return dt.getFullYear() === y && (dt.getMonth() + 1) === m && dt.getDate() === d;
    }

    function isEditableDay(key) {
        return isValidDayKey(key) && String(key) <= todayKey;
    }

    function countOn(key) {
        return days[String(key || "")] || 0;
    }

    function goalOn(key) {
        return DayMarks.goalOn(goal, key);
    }

    function formatTime(ms) {
        const d = new Date(ms);
        return pad(d.getHours()) + ":" + pad(d.getMinutes());
    }

    function glassLabel(n) {
        return n === 1 ? "1 glass" : n + " glasses";
    }

    // ---- mutations ----
    function add(amount) {
        const n = Math.max(1, Math.min(20, Math.round(amount === undefined ? 1 : amount)));
        const now = Date.now();
        nowMs = now;
        const k = dayKey(now);
        const prev = days[k] || 0;
        const nextCount = prev + n;

        const nextDays = Object.assign({}, days);
        nextDays[k] = nextCount;
        days = nextDays;

        _seq++;
        const entry = { id: now + "-" + _seq, at: now, amount: n, day: k };
        logs = [entry].concat((logs || []).filter(e => e && e.day === k));

        lastDrinkAt = now;
        snoozeUntil = 0;
        reminderDue = false;

        const crossedGoal = prev < todayGoal && nextCount >= todayGoal && goalDay !== k;
        if (crossedGoal)
            goalDay = k;

        _recompute();
        _save();

        if (crossedGoal)
            goalReached();
        else
            UiCues.play("tap");
        return nextCount;
    }

    function remove(amount) {
        const n = Math.max(1, Math.min(20, Math.round(amount === undefined ? 1 : amount)));
        const now = Date.now();
        nowMs = now;
        const k = dayKey(now);
        const prev = days[k] || 0;
        if (prev <= 0)
            return 0;

        const nextCount = Math.max(0, prev - n);
        const nextDays = Object.assign({}, days);
        if (nextCount === 0)
            delete nextDays[k];
        else
            nextDays[k] = nextCount;
        days = nextDays;

        // Trim today's newest log entries to stay consistent with count
        let rem = prev - nextCount;
        const nextLogs = [];
        for (const e of (logs || [])) {
            if (!e || e.day !== k)
                continue;
            if (rem <= 0) {
                nextLogs.push(e);
            } else if ((e.amount || 1) <= rem) {
                rem -= (e.amount || 1);
            } else {
                nextLogs.push({ id: e.id, at: e.at, amount: (e.amount || 1) - rem, day: e.day });
                rem = 0;
            }
        }
        logs = nextLogs;
        _recompute();
        _save();
        UiCues.play("dismiss");
        return nextCount;
    }

    function undo() {
        const cur = todayLogs;
        if (cur.length === 0) {
            if (todayCount > 0)
                return remove(1);
            return todayCount;
        }
        return deleteEntry(cur[0].id);
    }

    function deleteEntry(id) {
        const k = todayKey;
        const cur = (logs || []).filter(e => e && e.day === k);
        const idx = cur.findIndex(e => e.id === id);
        if (idx < 0)
            return todayCount;
        const amt = cur[idx].amount || 1;
        cur.splice(idx, 1);
        logs = cur;

        const prev = days[k] || 0;
        const nextCount = Math.max(0, prev - amt);
        const nextDays = Object.assign({}, days);
        if (nextCount === 0)
            delete nextDays[k];
        else
            nextDays[k] = nextCount;
        days = nextDays;

        _recompute();
        _save();
        UiCues.play("dismiss");
        return nextCount;
    }

    function resetToday() {
        const k = todayKey;
        const nextDays = Object.assign({}, days);
        delete nextDays[k];
        days = nextDays;
        logs = [];
        if (goalDay === k)
            goalDay = "";
        reminderDue = false;
        _recompute();
        _save();
    }

    // Set daily glass total for today or any past day ("yyyy-MM-dd").
    // Today delegates to add/remove/resetToday so timestamped logs and reminders stay in sync;
    // past days update `days[key]` directly without creating synthetic timestamps.
    function setDayCount(key, count) {
        nowMs = Date.now();
        const k = String(key || "");
        if (!isEditableDay(k))
            return -1;
        const nextCount = Math.max(0, Math.min(50, Math.round(Number(count) || 0)));
        const prev = days[k] || 0;
        if (nextCount === prev)
            return prev;

        if (k === todayKey) {
            if (nextCount === 0) {
                resetToday();
                UiCues.play("dismiss");
                return 0;
            }
            if (nextCount > prev) {
                let diff = nextCount - prev;
                while (diff > 0) {
                    const step = Math.min(20, diff);
                    add(step);
                    diff -= step;
                }
            } else {
                let diff = prev - nextCount;
                while (diff > 0) {
                    const step = Math.min(20, diff);
                    remove(step);
                    diff -= step;
                }
            }
            return todayCount;
        }

        const nextDays = Object.assign({}, days);
        if (nextCount === 0)
            delete nextDays[k];
        else
            nextDays[k] = nextCount;
        days = nextDays;
        _recompute();
        _save();
        UiCues.play(nextCount > prev ? "tap" : "dismiss");
        return nextCount;
    }

    function addOnDay(key, amount) {
        nowMs = Date.now();
        const k = String(key || "");
        if (!isEditableDay(k))
            return -1;
        const n = Math.max(1, Math.min(20, Math.round(amount === undefined ? 1 : amount)));
        if (k === todayKey)
            return add(n);
        return setDayCount(k, countOn(k) + n);
    }

    function removeOnDay(key, amount) {
        nowMs = Date.now();
        const k = String(key || "");
        if (!isEditableDay(k))
            return -1;
        const n = Math.max(1, Math.min(20, Math.round(amount === undefined ? 1 : amount)));
        if (k === todayKey)
            return remove(n);
        return setDayCount(k, Math.max(0, countOn(k) - n));
    }

    function meetGoalOnDay(key) {
        nowMs = Date.now();
        const k = String(key || "");
        if (!isEditableDay(k))
            return -1;
        const g = goalOn(k);
        const cur = countOn(k);
        if (cur >= g)
            return cur;
        return setDayCount(k, g);
    }

    function setGoal(n) {
        const next = Math.max(1, Math.min(30, Math.round(n)));
        if (goal === next)
            return;
        goal = next;
        _recompute();
        _save();
    }

    function setReminderEnabled(on) {
        const next = !!on;
        if (reminderEnabled === next)
            return;
        reminderEnabled = next;
        if (!next)
            reminderDue = false;
        _save();
        UiCues.play(next ? "toggle_on" : "toggle_off");
    }

    function setReminderInterval(minutes) {
        const next = Math.max(15, Math.min(240, Math.round(minutes)));
        if (reminderIntervalMin === next)
            return;
        reminderIntervalMin = next;
        reminderDue = false;
        _save();
    }

    function snooze(minutes) {
        const mins = Math.max(1, Math.min(180, Math.round(minutes || 15)));
        nowMs = Date.now();
        snoozeUntil = nowMs + mins * 60000;
        reminderDue = false;
        _save();
    }

    // Notification action router ("hydration:drink" / "hydration:snooze")
    function handleAction(identifier) {
        const id = String(identifier || "");
        if (id === "hydration:drink") {
            add(1);
            return true;
        }
        if (id === "hydration:snooze") {
            snooze(15);
            return true;
        }
        return false;
    }

    // HeatmapGrid dayInfo callback
    function dayInfo(key) {
        const c = days[key] || 0;
        const g = Math.max(1, goalOn(key));
        let level = 0;
        if (c > 0) {
            const r = c / g;
            level = r >= 1.25 ? 4 : r >= 1.0 ? 3 : r >= 0.5 ? 2 : 1;
        }
        return {
            level: level,
            label: glassLabel(c),
            star: key === lastGoalDay && c >= g
        };
    }

    // ---- streaks, weekly flow & stats ----
    function _recompute() {
        const met = k => (days[k] || 0) >= goalOn(k);
        const keyAt = d => d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate());
        const t = new Date(nowMs);
        const today = new Date(t.getFullYear(), t.getMonth(), t.getDate());

        // Best & current streak (matching Anki.qml + DayMarks rules)
        let bestRun = 0, run = 0;
        const keys = Object.keys(days).sort();
        const first = keys[0];
        if (first) {
            const p = first.split("-");
            for (let d = new Date(+p[0], +p[1] - 1, +p[2]); d <= today; d = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1)) {
                const k = keyAt(d);
                if (met(k))
                    run++;
                else if (!DayMarks.isMarked(k) && k !== todayKey)
                    run = 0;
                bestRun = Math.max(bestRun, run);
            }
        }
        best = bestRun;

        let cur = 0;
        for (let i = 0; i < 1100; i++) {
            const k = keyAt(new Date(today.getFullYear(), today.getMonth(), today.getDate() - i));
            if (met(k))
                cur++;
            else if (i > 0 && !DayMarks.isMarked(k))
                break;
        }
        streak = cur;

        // Newest goal-met day for HeatmapGrid star
        let newestGoal = "";
        for (const k of keys) {
            if (met(k) && k > newestGoal)
                newestGoal = k;
        }
        lastGoalDay = newestGoal;

        // Last 7 days for Weekly Flow chart
        const names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        const week = [];
        let sum = 0;
        for (let i = 6; i >= 0; i--) {
            const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() - i);
            const k = keyAt(d);
            const c = days[k] || 0;
            const g = goalOn(k);
            sum += c;
            week.push({
                key: k,
                label: names[d.getDay()],
                count: c,
                goal: g,
                met: c >= g,
                isToday: i === 0
            });
        }
        weekDays = week;
        weekAverage = Math.round((sum / 7) * 10) / 10;
    }

    // ---- smart interval reminder ----
    function _checkReminder() {
        if (!_loaded || !reminderEnabled || goalMet || quiet || reminderDue)
            return;
        if (nowMs < nextFireAt)
            return;
        reminderDue = true;
        reminderFired();
        const body = todayCount === 0
            ? "You haven't logged a glass yet today (" + glassLabel(todayGoal) + " goal)."
            : "You're at " + todayCount + "/" + todayGoal + " glasses today.";
        Quickshell.execDetached([
            "notify-send",
            "-a", "Hydration",
            "-u", "normal",
            "-t", "15000",
            "-A", "hydration:drink=+1 glass",
            "-A", "hydration:snooze=+15 min",
            "Time to hydrate",
            body
        ]);
    }

    onQuietChanged: {
        if (!quiet) {
            nowMs = Date.now();
            _checkReminder();
        }
    }

    onTodayKeyChanged: {
        // Midnight rollover: prune old per-drink entries, keep days history
        const k = todayKey;
        const kept = (logs || []).filter(e => e && e.day === k);
        if (kept.length !== (logs || []).length) {
            logs = kept;
            _save();
        }
        reminderDue = false;
        _recompute();
    }

    Connections {
        target: DayMarks
        function onMarksChanged() { hydration._recompute(); }
    }

    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: {
            hydration.nowMs = Date.now();
            hydration._checkReminder();
        }
    }

    // ---- persistence ----
    function _save() {
        adapter.goal = goal;
        adapter.reminderEnabled = reminderEnabled;
        adapter.reminderIntervalMin = reminderIntervalMin;
        adapter.goalDay = goalDay;
        adapter.lastDrinkAt = lastDrinkAt;
        adapter.snoozeUntil = snoozeUntil;
        adapter.days = days;
        adapter.logs = logs;
        store.writeAdapter();
    }

    FileView {
        id: store
        path: hydration.stateDir + "/hydration.json"
        printErrors: false
        blockLoading: true

        onLoaded: {
            hydration.goal = Math.max(1, Math.min(30, Number(adapter.goal) || 8));
            hydration.reminderEnabled = adapter.reminderEnabled !== false;
            hydration.reminderIntervalMin = Math.max(15, Math.min(240, Number(adapter.reminderIntervalMin) || 60));
            hydration.goalDay = String(adapter.goalDay || "");
            hydration.lastDrinkAt = Number(adapter.lastDrinkAt) || 0;
            hydration.snoozeUntil = Number(adapter.snoozeUntil) || 0;
            hydration.days = adapter.days || ({});
            const k = hydration.todayKey;
            hydration.logs = (adapter.logs || []).filter(e => e && e.day === k);
            hydration._loaded = true;
            hydration._recompute();
        }
        onLoadFailed: {
            hydration._loaded = true;
            hydration._recompute();
            hydration._save();
        }

        JsonAdapter {
            id: adapter
            property int goal: 8
            property bool reminderEnabled: true
            property int reminderIntervalMin: 60
            property string goalDay: ""
            property double lastDrinkAt: 0
            property double snoozeUntil: 0
            property var days: ({})
            property var logs: []
        }
    }

    IpcHandler {
        target: "hydration"

        function add(n: int): int { return hydration.add(n > 0 ? n : 1); }
        function remove(n: int): int { return hydration.remove(n > 0 ? n : 1); }
        function undo(): int { return hydration.undo(); }
        function setDay(key: string, count: int): int { return hydration.setDayCount(key, count); }
        function addDay(key: string, n: int): int { return hydration.addOnDay(key, n > 0 ? n : 1); }
        function dayCount(key: string): int { return hydration.countOn(key); }
        function setGoal(n: int): int { hydration.setGoal(n); return hydration.goal; }
        function setReminder(on: bool, minutes: int): string {
            hydration.setReminderEnabled(on);
            if (minutes > 0)
                hydration.setReminderInterval(minutes);
            return JSON.stringify({ enabled: hydration.reminderEnabled, intervalMin: hydration.reminderIntervalMin });
        }
        function snooze(minutes: int): int {
            hydration.snooze(minutes > 0 ? minutes : 15);
            return hydration.nextReminderMin;
        }
        function resetToday(): void { hydration.resetToday(); }
        function status(): string {
            return JSON.stringify({
                todayKey: hydration.todayKey,
                todayCount: hydration.todayCount,
                goal: hydration.goal,
                todayGoal: hydration.todayGoal,
                goalMet: hydration.goalMet,
                streak: hydration.streak,
                best: hydration.best,
                weekAverage: hydration.weekAverage,
                reminderEnabled: hydration.reminderEnabled,
                reminderIntervalMin: hydration.reminderIntervalMin,
                reminderDue: hydration.reminderDue,
                nextReminderMin: hydration.nextReminderMin,
                quiet: hydration.quiet,
                logsCount: hydration.todayLogs.length
            });
        }
    }
}
