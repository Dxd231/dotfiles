pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import "Lunar.js" as Lunar

// The calendar's days: own events (with repeats and reminders), Vietnam's public days off and the lunar date
// (Lunar.js), and read-only events from subscribed ICS feeds (scripts/ical_fetch.py, every 30 min).
// Own events, feeds, prefs and the reminders already sent live in calendar.json (state); the feeds' events
// in calendar-feeds.json (cache), read at start so the panel fills at once. Health's row loads this singleton,
// which keeps the reminders running with the panel closed.
//
// event = { id, title, date "yyyy-MM-dd", start "HH:mm" | "" (all day), end "HH:mm" | "", remind [minutes before],
//           repeat "none|daily|weekly|monthly|yearly", until "yyyy-MM-dd" | "", note, color 0..2 }
// sub   = { id, name, url, color 0..2, notify }    (url is a secret: never shown in full or logged)
Singleton {
    id: cal

    readonly property string script: Quickshell.shellDir + "/scripts/ical_fetch.py"

    property var events: []
    property var subs: []
    property var prefs: ({ mondayStart: false, weekNumbers: false })
    // "yyyy-MM-dd" -> name: bridge and swapped days off the government announces each year
    property var holidayExtras: ({})
    property var feeds: ({})
    property bool libs: true
    property bool fetching: false
    property string todayKey: keyOf(new Date())

    // the panel asks to show a day (a reminder's "Open")
    signal openRequested(string key)

    readonly property bool mondayStart: !!prefs.mondayStart
    readonly property bool weekNumbers: !!prefs.weekNumbers

    // ok | idle (no feeds) | libs | error
    readonly property var feedErrors: subs.filter(s => feeds[s.id] && feeds[s.id].error).map(s => ({ name: s.name, error: feeds[s.id].error }))
    readonly property string status: subs.length === 0 ? "idle" : !libs ? "libs" : feedErrors.length > 0 ? "error" : "ok"
    readonly property string statusDetail: status === "idle" ? events.length + " own events, no subscribed calendars"
        : status === "libs" ? "Install python-icalendar python-recurring-ical-events python-x-wr-timezone"
        : status === "error" ? feedErrors.map(f => f.name + ": " + f.error).join(" · ")
        : events.length + " own events, " + subs.length + (subs.length === 1 ? " calendar" : " calendars")

    // feed events by day, rebuilt when the feeds or the subs change
    readonly property var feedIndex: {
        const idx = {}, live = {};
        for (const s of subs)
            live[s.id] = s;
        for (const id in feeds) {
            const s = live[id];
            if (!s)
                continue;
            for (const e of feeds[id].events || [])
                (idx[e.date] = idx[e.date] || []).push(e);
        }
        return idx;
    }

    // ---- dates ----
    function pad(n) { return String(n).padStart(2, "0"); }
    function keyOf(d) { return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()); }
    function dateOf(key) {
        const p = String(key).split("-").map(Number);
        return new Date(p[0], p[1] - 1, p[2]);
    }
    function minutesOf(hhmm) {
        const p = String(hhmm).split(":").map(Number);
        return p.length === 2 && !isNaN(p[0]) && !isNaN(p[1]) ? p[0] * 60 + p[1] : -1;
    }

    // ---- colours: own events and feeds pick one of three roles ----
    function colorOf(i) { return [Colors.primary, Colors.tertiary, Colors.secondary][(i || 0) % 3]; }
    function onColorOf(i) { return [Colors.on_primary, Colors.on_tertiary, Colors.on_secondary][(i || 0) % 3]; }
    function containerOf(i) { return [Colors.primary_container, Colors.tertiary_container, Colors.secondary_container][(i || 0) % 3]; }
    function onContainerOf(i) { return [Colors.on_primary_container, Colors.on_tertiary_container, Colors.on_secondary_container][(i || 0) % 3]; }

    // ---- lunar date and days off ----
    function lunarOf(date) { return Lunar.fromDate(date); }
    function lunarLabel(date) {
        const l = Lunar.fromDate(date);
        return l.day + "/" + l.month + (l.leap ? " nhuận" : "");
    }
    // { name, en, extra } or null
    function holidayOn(key) {
        if (holidayExtras[key])
            return { name: holidayExtras[key], en: "Day off", extra: true };
        const h = Lunar.holidayOn(key);
        return h ? { name: h.name, en: h.en, extra: false } : null;
    }

    // ---- own events ----
    function byId(id) { return events.find(e => e.id === id) || null; }
    function occursOn(e, key) {
        if (key < e.date || (e.until && key > e.until))
            return false;
        const r = e.repeat || "none";
        if (r === "none")
            return key === e.date;
        if (r === "daily")
            return true;
        const a = dateOf(e.date), b = dateOf(key);
        if (r === "weekly")
            return a.getDay() === b.getDay();
        if (r === "monthly")
            return a.getDate() === b.getDate();
        if (r === "yearly")
            return a.getDate() === b.getDate() && a.getMonth() === b.getMonth();
        return false;
    }

    // everything on a day: { kind own|feed|holiday, id, occ, title, allDay, start, end, color, location, source }
    // all-day rows first, then by start time
    function eventsOn(key) {
        const out = [];
        const h = holidayOn(key);
        if (h)
            out.push({ kind: "holiday", id: "holiday", occ: "holiday@" + key, title: h.name, en: h.en, allDay: true, start: "", end: "", color: 1, location: "", source: h.extra ? "Day off" : "Vietnam" });
        for (const e of events) {
            if (occursOn(e, key))
                out.push({ kind: "own", id: e.id, occ: e.id + "@" + key, title: e.title, allDay: !e.start, start: e.start || "", end: e.end || "", color: e.color || 0, location: "", source: "", repeat: e.repeat || "none", remind: e.remind || [], note: e.note || "" });
        }
        const live = {};
        for (const s of subs)
            live[s.id] = s;
        for (const e of feedIndex[key] || []) {
            const s = live[e.sub];
            out.push({ kind: "feed", id: e.uid, occ: e.sub + ":" + e.uid + "@" + key, title: e.title, allDay: e.allDay, start: e.start, end: e.end, color: s ? s.color || 0 : 0, location: e.location || "", source: s ? s.name : "", sub: e.sub });
        }
        return out.sort((a, b) => (a.allDay === b.allDay ? 0 : a.allDay ? -1 : 1) || a.start.localeCompare(b.start) || a.title.localeCompare(b.title));
    }
    // the grid's dots: up to three colour indexes, holiday first
    function dotsOn(key) {
        return eventsOn(key).slice(0, 3).map(e => e.color);
    }

    // next non-holiday events starting from `fromDate` (today's ongoing/future + next `days` days), capped at `limit`
    function upcomingEvents(fromDate, days, limit) {
        const base = fromDate ? new Date(fromDate.getFullYear(), fromDate.getMonth(), fromDate.getDate()) : dateOf(todayKey);
        const span = days > 0 ? days : 60;
        const max = limit > 0 ? limit : 3;
        const now = new Date();
        const isBaseToday = keyOf(base) === keyOf(now);
        const nowMin = now.getHours() * 60 + now.getMinutes();
        const out = [];
        for (let off = 0; off <= span && out.length < max; off++) {
            const d = new Date(base.getFullYear(), base.getMonth(), base.getDate() + off);
            const k = keyOf(d);
            for (const e of eventsOn(k)) {
                if (e.kind === "holiday")
                    continue;
                if (off === 0 && isBaseToday && !e.allDay) {
                    const endMin = minutesOf(e.end || e.start);
                    if (endMin >= 0 && endMin < nowMin)
                        continue;
                }
                out.push(Object.assign({ key: k, date: d, daysAway: off }, e));
                if (out.length >= max)
                    break;
            }
        }
        return out;
    }

    // nearest statutory or announced holiday on or after `fromDate` (within the next year)
    function nextHoliday(fromDate) {
        const base = fromDate ? new Date(fromDate.getFullYear(), fromDate.getMonth(), fromDate.getDate()) : dateOf(todayKey);
        for (let off = 0; off <= 366; off++) {
            const d = new Date(base.getFullYear(), base.getMonth(), base.getDate() + off);
            const k = keyOf(d);
            const h = holidayOn(k);
            if (h)
                return { key: k, date: d, daysAway: off, name: h.name, en: h.en, extra: h.extra };
        }
        return null;
    }

    function _commit(list) {
        events = list;
        adapter.events = list;
        store.writeAdapter();
    }
    function _clean(f) {
        const out = {
            title: String(f.title || "").trim() || "Untitled",
            date: /^\d{4}-\d\d-\d\d$/.test(f.date) ? f.date : todayKey,
            start: minutesOf(f.start) >= 0 ? f.start : "",
            end: "",
            remind: (f.remind || []).map(Number).filter(m => m >= 0).sort((a, b) => a - b),
            repeat: ["none", "daily", "weekly", "monthly", "yearly"].indexOf(f.repeat) >= 0 ? f.repeat : "none",
            until: /^\d{4}-\d\d-\d\d$/.test(f.until || "") ? f.until : "",
            note: String(f.note || ""),
            color: Math.max(0, Math.min(2, Math.floor(f.color || 0)))
        };
        if (out.start !== "" && minutesOf(f.end) > minutesOf(out.start))
            out.end = f.end;
        return out;
    }
    function addEvent(fields) {
        const e = Object.assign({ id: "e" + Date.now().toString(36) + Math.floor(Math.random() * 1296).toString(36) }, _clean(fields));
        _commit(events.concat([e]));
        return e.id;
    }
    function updateEvent(id, fields) {
        const old = byId(id);
        if (!old)
            return false;
        _commit(events.map(e => e.id === id ? Object.assign({ id: id }, _clean(Object.assign({}, old, fields))) : e));
        return true;
    }
    // the removed event, for an undo
    function removeEvent(id) {
        const old = byId(id);
        if (old)
            _commit(events.filter(e => e.id !== id));
        return old;
    }
    function restoreEvent(e) {
        if (e && !byId(e.id))
            _commit(events.concat([e]));
    }

    // ---- prefs and day-off extras ----
    function setPref(name, value) {
        const p = Object.assign({}, prefs);
        p[name] = value;
        prefs = p;
        adapter.prefs = p;
        store.writeAdapter();
    }
    function setHolidayExtra(key, name) {
        const x = Object.assign({}, holidayExtras);
        if (name)
            x[key] = name;
        else
            delete x[key];
        holidayExtras = x;
        adapter.holidayExtras = x;
        store.writeAdapter();
    }

    // ---- subscribed calendars ----
    function _commitSubs(list) {
        subs = list;
        adapter.subs = list;
        store.writeAdapter();
        refreshFeeds(false);
    }
    function addSub(name, url) {
        url = String(url).trim();
        if (!/^(https?|webcal):\/\//.test(url))
            return "";
        const id = "s" + Date.now().toString(36);
        const used = subs.map(s => s.color);
        const color = [1, 2, 0].find(c => used.indexOf(c) < 0);
        _commitSubs(subs.concat([{ id: id, name: String(name).trim() || "Calendar", url: url, color: color === undefined ? subs.length % 3 : color, notify: false }]));
        refreshFeeds(true);
        return id;
    }
    function updateSub(id, fields) {
        subs = subs.map(s => s.id === id ? Object.assign({}, s, fields, { id: id, url: s.url }) : s);
        adapter.subs = subs;
        store.writeAdapter();
    }
    function removeSub(id) { _commitSubs(subs.filter(s => s.id !== id)); }

    property double _lastFetch: 0
    function refreshFeeds(force) {
        if (subs.length === 0)
            return;
        _lastFetch = Date.now();
        fetchProc.run({ cache: Paths.cache, subs: subs.map(s => ({ id: s.id, url: s.url })), force: !!force });
    }
    // the panel opening: a fetch only when the last one is 10 min old
    function refreshIfStale() {
        if (Date.now() - _lastFetch > 10 * 60 * 1000)
            refreshFeeds(false);
    }
    function _applyFeeds(text) {
        try {
            const r = JSON.parse(text);
            feeds = r.feeds || {};
            libs = r.libs !== false;
        } catch (e) {
            console.warn("calendar: bad feed reply", text.slice(0, 200));
        }
    }

    // ---- reminders ----
    // a reminder goes off 0..15 min after its moment, so a restart doesn't replay the morning's; all-day events
    // remind from 09:00 of their day
    readonly property int allDayAt: 9 * 60
    property var fired: ({})
    property var snoozed: ({})

    function _tick() {
        const now = new Date();
        todayKey = keyOf(now);
        const nowMs = now.getTime();
        const f = Object.assign({}, fired), sn = Object.assign({}, snoozed);
        let changed = false;
        const notifySubs = {};
        for (const s of subs)
            if (s.notify)
                notifySubs[s.id] = true;
        // today and the next two days cover reminders up to a day ahead
        for (let d = 0; d < 3; d++) {
            const day = new Date(now.getFullYear(), now.getMonth(), now.getDate() + d);
            const key = keyOf(day);
            for (const e of eventsOn(key)) {
                const reminds = e.kind === "own" ? e.remind : e.kind === "feed" && notifySubs[e.sub] ? [10] : [];
                const at = day.getTime() + (e.allDay ? allDayAt : minutesOf(e.start)) * 60000;
                for (const m of reminds) {
                    const t = at - m * 60000, k = e.occ + ":" + m;
                    if (nowMs >= t && nowMs - t <= 15 * 60000 && !f[k]) {
                        f[k] = key;
                        changed = true;
                        _notify(e, key, m);
                    }
                }
            }
        }
        for (const occ in sn) {
            if (sn[occ].at > nowMs)
                continue;
            const s = sn[occ];
            delete sn[occ];
            changed = true;
            const e = eventsOn(s.key).find(x => x.occ === occ);
            if (e)
                _notify(e, s.key, 0);
        }
        // forget reminders of days gone by
        const old = keyOf(new Date(now.getFullYear(), now.getMonth(), now.getDate() - 2));
        for (const k in f)
            if (f[k] < old) {
                delete f[k];
                changed = true;
            }
        if (changed) {
            fired = f;
            snoozed = sn;
            adapter.fired = f;
            adapter.snoozed = sn;
            store.writeAdapter();
        }
    }
    function whenLabel(e, key) {
        const rel = key === todayKey ? "" : key === keyOf(new Date(Date.now() + 86400000)) ? "Tomorrow " : Qt.formatDate(dateOf(key), "ddd d MMM") + " ";
        return e.allDay ? (rel || "Today") + " · all day" : rel + e.start + (e.end ? "–" + e.end : "");
    }
    function _notify(e, key, m) {
        const lead = m === 0 ? "" : m < 60 ? "In " + m + " min · " : m < 1440 ? "In " + Math.round(m / 60) + " h · " : "";
        const body = lead + whenLabel(e, key) + (e.location ? " · " + e.location : "") + (e.source ? " · " + e.source : "");
        Sound.play("alarm");
        Quickshell.execDetached(["notify-send", "-a", "Calendar", "-u", "critical", "-t", "0",
            "-A", "calopen:" + key + "=Open", "-A", "calsnooze:" + e.occ + "|" + key + "=+10 min", e.title, body]);
    }
    // action ids: "calopen:<day>", "calsnooze:<occ>|<day>"; false when not ours
    function handleAction(identifier) {
        const s = String(identifier);
        if (s.startsWith("calopen:")) {
            openRequested(s.slice(8));
            return true;
        }
        if (s.startsWith("calsnooze:")) {
            const rest = s.slice(10), bar = rest.lastIndexOf("|");
            const sn = Object.assign({}, snoozed);
            sn[rest.slice(0, bar)] = { at: Date.now() + 10 * 60000, key: rest.slice(bar + 1) };
            snoozed = sn;
            adapter.snoozed = sn;
            store.writeAdapter();
            return true;
        }
        return false;
    }

    Timer {
        interval: 30000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: cal._tick()
    }
    Timer {
        interval: 30 * 60 * 1000
        running: cal.subs.length > 0
        repeat: true
        onTriggered: cal.refreshFeeds(false)
    }

    FileView {
        id: store
        path: Paths.state + "/calendar.json"
        printErrors: false
        blockLoading: true

        onLoaded: {
            cal.events = adapter.events || [];
            cal.subs = adapter.subs || [];
            cal.prefs = Object.assign({ mondayStart: false, weekNumbers: false }, adapter.prefs || {});
            cal.holidayExtras = adapter.holidayExtras || {};
            cal.fired = adapter.fired || {};
            cal.snoozed = adapter.snoozed || {};
            cal.refreshFeeds(false);
        }
        onLoadFailed: store.writeAdapter()

        JsonAdapter {
            id: adapter
            property var events: []
            property var subs: []
            property var prefs: ({})
            property var holidayExtras: ({})
            property var fired: ({})
            property var snoozed: ({})
        }
    }
    // the feeds as last fetched
    FileView {
        path: Paths.cache + "/calendar-feeds.json"
        printErrors: false
        blockLoading: true
        watchChanges: false
        onLoaded: cal._applyFeeds(text())
    }

    Process {
        id: fetchProc
        property var queued: null
        property string payload: ""
        command: ["python3", "-I", cal.script, "fetch"]
        stdinEnabled: true
        stdout: StdioCollector {
            onStreamFinished: cal._applyFeeds(text)
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim() !== "") console.warn("ical_fetch.py:", text.trim().slice(-400))
        }
        onStarted: {
            write(payload);
            stdinEnabled = false;
        }
        onRunningChanged: {
            cal.fetching = running;
            if (!running) {
                stdinEnabled = true;
                if (queued !== null) {
                    const q = queued;
                    queued = null;
                    run(q);
                }
            }
        }
        function run(obj) {
            if (running) {
                queued = obj;
                return;
            }
            payload = JSON.stringify(obj);
            running = true;
        }
    }
}
