pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Services

// Screen breaks and screen time. Counts seconds of active use (input in the last minute, or video
// playing) and asks for a short eye break every 20 min and a long one every 60 min. Being idle or
// locked counts as rest: 20 s of it resets the eye counter, 5 min resets both. Video holds a due
// reminder back until it is paused, and the Pomodoro timer replaces these breaks while it runs.
// A due eye break only tints the bar chip (a click there runs it); a due long break raises the card,
// but only at a pause in input (or after 10 min of waiting) so it never lands mid-action.
// `due` is "" / "eye" / "long", `breaking` is the countdown. Time per
// app is kept for 30 days in wellbeing.json. QS_WELLBEING_FAST=1 turns every minute into a second.
Singleton {
    id: wb

    // bound from shell.qml to the lock screen
    property bool locked: false

    property bool enabled: true
    property double quietUntil: 0       // ms timestamp, "pause reminders" until then
    property double snoozeUntil: 0

    readonly property bool fast: Quickshell.env("QS_WELLBEING_FAST") === "1"
    readonly property int unit: fast ? 1 : 60                 // seconds in one "minute"
    readonly property int eyeEvery: 20 * unit
    readonly property int longEvery: 60 * unit
    readonly property int eyeLen: fast ? 5 : 20
    readonly property int longLen: 5 * unit
    readonly property int eyeRest: fast ? 3 : 20              // rest that resets the eye counter
    readonly property int longRest: fast ? 15 : 300           // rest that resets everything
    readonly property int longWait: 10 * unit                 // longest the long-break card waits for a lull

    property int sinceEye: 0
    property int sinceLong: 0
    property int restFor: 0
    property bool restCounted: false
    property double sessionStart: Date.now()   // when the current stretch on screen began (last real rest)
    property double lastTickAt: Date.now()
    readonly property int onScreenFor: Math.max(0, Math.round((Date.now() - sessionStart) / 1000))
    property string finishedKind: ""    // set for a few seconds after a break ran to the end

    property string due: ""             // eye | long, while a reminder is waiting for an answer
    property double dueAt: 0            // when it appeared
    property double longWaitFrom: 0     // when a long break became due and started waiting for a lull
    property bool breaking: false
    property string breakKind: ""
    property int breakLeft: 0
    property int breakTotal: 0

    readonly property bool held: Mpv.playing || Pomodoro.running
    readonly property bool quiet: !enabled || Date.now() < quietUntil
    readonly property bool active: !locked && !breaking && !(Pomodoro.running && Pomodoro.onBreak) && (!idleWatch.isIdle || Mpv.playing)
    readonly property int untilEye: Math.max(0, eyeEvery - sinceEye)
    readonly property int untilLong: Math.max(0, longEvery - sinceLong)
    // 0..1 towards whichever break comes first
    readonly property real progress: Math.min(1, Math.max(sinceEye / eyeEvery, sinceLong / longEvery))

    // ---- screen time ----
    property var days: ({})             // "yyyy-MM-dd" -> { total, apps: {appId: sec}, breaks, skipped }
    property int todayTotal: 0
    // a plain property, not a binding on new Date(): that one is read once and stays on the day the shell started
    property string today: Qt.formatDate(new Date(), "yyyy-MM-dd")
    readonly property var activeWin: ToplevelManager.activeToplevel

    function _day(key) {
        if (!days[key])
            days[key] = { total: 0, apps: {}, breaks: 0, skipped: 0 };
        return days[key];
    }
    function dayOf(key) { return days[key] || { total: 0, apps: {}, breaks: 0, skipped: 0 }; }
    // [{ key, total, breaks, skipped }] for the last n days, oldest first
    function recent(n) {
        const out = [];
        for (let i = n - 1; i >= 0; i--) {
            const d = new Date();
            d.setDate(d.getDate() - i);
            const key = Qt.formatDate(d, "yyyy-MM-dd");
            const e = dayOf(key);
            out.push({ key: key, date: d, total: e.total, breaks: e.breaks, skipped: e.skipped });
        }
        return out;
    }
    // [[appId, seconds]] for a day, biggest first
    function topApps(key) {
        const apps = dayOf(key).apps;
        return Object.keys(apps).map(k => [k, apps[k]]).sort((a, b) => b[1] - a[1]);
    }

    function _count(sec) {
        const day = _day(today);
        let app = activeWin && activeWin.appId ? activeWin.appId : "desktop";
        if (Mpv.playing && !/mpv/i.test(app))
            app = "video";
        day.total += sec;
        day.apps[app] = (day.apps[app] || 0) + sec;
        todayTotal = day.total;
    }

    // sec seconds of rest (idle, locked, suspended): resets the counters once enough has passed
    function _rest(sec) {
        restFor += sec;
        if (restFor >= eyeRest)
            sinceEye = 0;
        if (restFor >= longRest) {
            sinceLong = 0;
            sinceEye = 0;
            sessionStart = Date.now();
            due = "";
            if (!restCounted && !locked) {
                restCounted = true;
                _day(today).breaks += 1;
            }
        }
    }

    function _tick() {
        const now = Date.now();
        const key = Qt.formatDate(new Date(now), "yyyy-MM-dd");
        if (key !== today) {
            today = key;
            todayTotal = dayOf(key).total;
            daysChanged();
        }
        const gap = Math.round((now - lastTickAt) / 1000);
        lastTickAt = now;
        // ticks stop while the machine is suspended: the missing time was spent away
        if (gap > 5) {
            if (breaking) {
                breakLeft -= gap;
            } else {
                _rest(gap);
            }
        }
        if (breaking) {
            breakLeft -= 1;
            if (breakLeft <= 0)
                _finishBreak();
            return;
        }
        if (active) {
            restFor = 0;
            restCounted = false;
            sinceEye += 1;
            sinceLong += 1;
            _count(1);
        } else {
            _rest(1);
        }
        // an eye break is only a quiet nudge on the bar chip; the long-break card waits for a pause in
        // typing and pointing (lull) so it never lands mid-action, but no longer than longWait
        const ready = active && !quiet && !held && now >= snoozeUntil;
        if (sinceLong < longEvery)
            longWaitFrom = 0;
        if (ready && due !== "long" && sinceLong >= longEvery) {
            if (longWaitFrom === 0)
                longWaitFrom = now;
            if (lull.isIdle || now - longWaitFrom >= longWait * 1000)
                _raise("long");
        } else if (ready && due === "" && sinceEye >= eyeEvery) {
            _raise("eye");
        }
        // a reminder nobody answered goes away once the user has rested anyway
        if (due !== "" && (restFor >= eyeRest && due === "eye" || restFor >= longRest))
            due = "";
    }

    function _raise(kind) {
        longWaitFrom = 0;
        due = kind;
        dueAt = Date.now();
    }

    function _finishBreak() {
        sinceEye = 0;
        if (breakKind === "long") {
            sinceLong = 0;
            sessionStart = Date.now();
        }
        _day(today).breaks += 1;
        finishedKind = breakKind;
        finishedClear.restart();
        breaking = false;
        breakKind = "";
        Sound.play("breakDone");
        _save();
    }

    // ---- actions (the break card and the panel call these) ----
    function startBreak(kind) {
        const k = kind || due || "eye";
        breakKind = k;
        breakTotal = breakLeft = k === "long" ? longLen : eyeLen;
        breaking = true;
        due = "";
    }
    function endBreak() {
        breaking = false;
        breakKind = "";
    }
    function snooze(min) {
        due = "";
        snoozeUntil = Date.now() + (min || 5) * unit * 1000;
    }
    function skip() {
        if (due === "")
            return;
        _day(today).skipped += 1;
        if (due === "long")
            sinceLong = Math.max(0, longEvery - 20 * unit);
        sinceEye = 0;
        due = "";
    }
    function pauseFor(min) {
        quietUntil = Date.now() + min * unit * 1000;
        due = "";
        _save();
    }
    function resume() {
        quietUntil = 0;
        _save();
    }
    function setEnabled(on) {
        enabled = on;
        if (!on)
            due = "";
        _save();
    }
    function resetRest() {
        sinceEye = 0;
        sinceLong = 0;
        sessionStart = Date.now();
        due = "";
    }

    Timer {
        id: finishedClear
        interval: 3000
        onTriggered: wb.finishedKind = ""
    }

    Connections {
        target: Pomodoro
        // a finished focus session is followed by a real break, so it counts as one
        function onFocusCompleted() { wb.resetRest(); }
    }

    IdleMonitor {
        id: idleWatch
        timeout: wb.fast ? 5 : 60
        respectInhibitors: false
        // the idle timeout already passed unnoticed: it was rest, not screen time
        onIsIdleChanged: if (isIdle && !wb.locked && !wb.breaking && !Mpv.playing) wb._rest(timeout)
    }

    // a short pause in input: the moment a long-break card may appear without interrupting
    IdleMonitor {
        id: lull
        timeout: wb.fast ? 2 : 5
        respectInhibitors: false
    }

    Timer {
        interval: 1000
        repeat: true
        running: true
        onTriggered: wb._tick()
    }
    Timer {
        id: statsPulse
        interval: 5000
        repeat: true
        running: true
        onTriggered: wb.daysChanged()
    }
    Timer {
        interval: 30000
        repeat: true
        running: true
        onTriggered: wb._save()
    }
    Component.onDestruction: _save()

    // ---- persistence ----
    function _save() {
        adapter.enabled = enabled;
        adapter.quietUntil = quietUntil;
        adapter.sinceEye = sinceEye;
        adapter.sinceLong = sinceLong;
        adapter.sessionStart = sessionStart;
        adapter.savedAt = Date.now();
        adapter.days = days;
        store.writeAdapter();
    }

    FileView {
        id: store
        path: Paths.state + "/wellbeing.json"
        printErrors: false
        blockLoading: true

        onLoaded: {
            wb.enabled = adapter.enabled;
            wb.quietUntil = adapter.quietUntil;
            const d = Object.assign({}, adapter.days);
            const cutoff = new Date();
            cutoff.setDate(cutoff.getDate() - 30);
            const cut = Qt.formatDate(cutoff, "yyyy-MM-dd");
            for (const k of Object.keys(d))
                if (k < cut)
                    delete d[k];
            wb.days = d;
            wb.todayTotal = wb.dayOf(wb.today).total;
            // after a long gap (shell down, suspend) the counters start fresh
            if ((Date.now() - adapter.savedAt) / 1000 < wb.longRest) {
                wb.sinceEye = adapter.sinceEye;
                wb.sinceLong = adapter.sinceLong;
                if (adapter.sessionStart > 0)
                    wb.sessionStart = adapter.sessionStart;
            }
        }

        JsonAdapter {
            id: adapter
            property bool enabled: true
            property real quietUntil: 0
            property int sinceEye: 0
            property int sinceLong: 0
            property real sessionStart: 0
            property real savedAt: 0
            property var days: ({})
        }
    }

    IpcHandler {
        target: "wellbeing"
        function status(): string {
            return JSON.stringify({ enabled: wb.enabled, quiet: wb.quiet, held: wb.held, active: wb.active, due: wb.due,
                breaking: wb.breaking, breakLeft: wb.breakLeft, sinceEye: wb.sinceEye, sinceLong: wb.sinceLong,
                untilEye: wb.untilEye, untilLong: wb.untilLong, restFor: wb.restFor, sessionStart: wb.sessionStart, today: wb.todayTotal });
        }
        function due(kind: string): void { wb._raise(kind === "long" ? "long" : "eye"); }
        function pause(min: int): void { wb.pauseFor(min); }
        function resume(): void { wb.resume(); }
        function toggle(): void { wb.setEnabled(!wb.enabled); }
        function dump(): string { return JSON.stringify(wb.days); }
    }
}
