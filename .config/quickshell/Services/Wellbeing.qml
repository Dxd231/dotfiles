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
// `due` is what the break card shows ("" / "eye" / "long"), `breaking` is its countdown. Time per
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

    property int sinceEye: 0
    property int sinceLong: 0
    property int restFor: 0
    property bool restCounted: false

    property string due: ""             // eye | long, while a reminder is waiting for an answer
    property double dueAt: 0            // when it appeared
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
    readonly property string today: Qt.formatDate(new Date(), "yyyy-MM-dd")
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

    function _tick() {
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
            restFor += 1;
            if (restFor >= eyeRest)
                sinceEye = 0;
            if (restFor >= longRest) {
                sinceLong = 0;
                sinceEye = 0;
                due = "";
                if (!restCounted && !locked) {
                    restCounted = true;
                    _day(today).breaks += 1;
                }
            }
        }
        if (due === "eye" && sinceLong >= longEvery)
            due = "long";
        if (due === "" && active && !quiet && !held && Date.now() >= snoozeUntil) {
            if (sinceLong >= longEvery)
                _raise("long");
            else if (sinceEye >= eyeEvery)
                _raise("eye");
        }
        // a reminder nobody answered goes away once the user has rested anyway
        if (due !== "" && (restFor >= eyeRest && due === "eye" || restFor >= longRest))
            due = "";
    }

    function _raise(kind) {
        due = kind;
        dueAt = Date.now();
    }

    function _finishBreak() {
        sinceEye = 0;
        if (breakKind === "long")
            sinceLong = 0;
        _day(today).breaks += 1;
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
            sinceLong = Math.max(0, longEvery - 10 * unit);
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
        due = "";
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
            }
        }

        JsonAdapter {
            id: adapter
            property bool enabled: true
            property real quietUntil: 0
            property int sinceEye: 0
            property int sinceLong: 0
            property real savedAt: 0
            property var days: ({})
        }
    }

    IpcHandler {
        target: "wellbeing"
        function status(): string {
            return JSON.stringify({ enabled: wb.enabled, quiet: wb.quiet, held: wb.held, active: wb.active, due: wb.due,
                breaking: wb.breaking, breakLeft: wb.breakLeft, sinceEye: wb.sinceEye, sinceLong: wb.sinceLong,
                untilEye: wb.untilEye, untilLong: wb.untilLong, today: wb.todayTotal });
        }
        function due(kind: string): void { wb._raise(kind === "long" ? "long" : "eye"); }
        function pause(min: int): void { wb.pauseFor(min); }
        function resume(): void { wb.resume(); }
        function toggle(): void { wb.setEnabled(!wb.enabled); }
        function dump(): string { return JSON.stringify(wb.days); }
    }
}
