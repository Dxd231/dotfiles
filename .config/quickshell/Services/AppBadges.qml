pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// What a dock icon shows on its corner and under it. Apps that speak the Unity LauncherEntry protocol
// (Telegram, Discord, Firefox downloads…) broadcast `Update(app_uri, props)` on the session bus with a count
// and a progress; busctl watches for it, since Quickshell has no generic D-Bus. Apps that don't fall back
// to their unread notifications (Notifications.qml calls note()), cleared when the app takes focus or the
// notification center opens.
Singleton {
    id: badges

    // desktop id -> { count, countVisible, progress, progressVisible }
    property var entries: ({})
    // app key (desktop entry or app name) -> unread notifications
    property var notes: ({})

    function norm(s) {
        return String(s || "").trim().toLowerCase().replace(/\.desktop$/, "");
    }

    // { count, progress } for an app known by any of `keys` (desktop id, class, name); progress -1 = none.
    // The app's own count wins over the notification count.
    function forKeys(keys) {
        const ks = keys.map(norm).filter(k => k !== "");
        let count = 0, progress = -1, own = false;
        for (const k of ks) {
            const e = entries[k];
            if (!e)
                continue;
            if (e.countVisible && e.count > 0) {
                count = e.count;
                own = true;
            }
            if (e.progressVisible && e.progress >= 0)
                progress = Math.min(1, e.progress);
        }
        if (!own)
            for (const k of ks)
                count = Math.max(count, notes[k] || 0);
        return { count: count, progress: progress };
    }

    function note(desktopEntry, appName) {
        const k = norm(desktopEntry) || norm(appName);
        if (k === "")
            return;
        const next = Object.assign({}, notes);
        next[k] = (next[k] || 0) + 1;
        notes = next;
    }
    function clearNotes(keys) {
        const ks = keys.map(norm).filter(k => notes[k] !== undefined);
        if (ks.length === 0)
            return;
        const next = Object.assign({}, notes);
        for (const k of ks)
            delete next[k];
        notes = next;
    }
    function clearAllNotes() {
        if (Object.keys(notes).length > 0)
            notes = ({});
    }

    // one JSON message per line; an Update carries only the properties that changed
    function _read(line) {
        let m;
        try {
            m = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (m.member !== "Update" || !m.payload || !Array.isArray(m.payload.data))
            return;
        const uri = String(m.payload.data[0] || "");
        const props = m.payload.data[1] || {};
        const id = norm(uri.replace(/^application:\/\//, ""));
        if (id === "")
            return;
        const was = entries[id] || { count: 0, countVisible: false, progress: -1, progressVisible: false };
        const e = Object.assign({}, was);
        const v = key => props[key] ? props[key].data : undefined;
        if (v("count") !== undefined) e.count = Number(v("count"));
        if (v("count-visible") !== undefined) e.countVisible = !!v("count-visible");
        if (v("progress") !== undefined) e.progress = Number(v("progress"));
        if (v("progress-visible") !== undefined) e.progressVisible = !!v("progress-visible");
        const next = Object.assign({}, entries);
        next[id] = e;
        entries = next;
    }

    Process {
        id: watch
        running: true
        command: ["/usr/bin/busctl", "--user", "monitor", "--json=short",
            "--match", "type='signal',interface='com.canonical.Unity.LauncherEntry'"]
        stdout: SplitParser {
            onRead: line => badges._read(line)
        }
        // the bus went away or busctl died: try again in a while
        onExited: retry.restart()
    }
    Timer {
        id: retry
        interval: 10000
        onTriggered: watch.running = true
    }
}
