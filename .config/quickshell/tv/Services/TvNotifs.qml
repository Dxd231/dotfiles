pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// TV's notification bridge (single-owner rule: the main shell owns NotificationServer).
// Receives pushed notifications over IPC (`tv notifPush`), syncs history from the main shell
// (`notifications tvList`), queues auto-dismissing toasts when not suppressed, and forwards
// invoke/dismiss actions back to the main shell.
Singleton {
    id: nt

    // newest first: [{ id, app, title, body, icon, image, hasImage, urgency, at, hasAction, unread }]
    property var items: []
    property int unreadCount: 0
    property var activeToast: null
    property var _queue: []
    property int _seq: 0

    // Quiet while watching video, playing a game, DND, or Theater Mode
    readonly property bool suppressed: TvState.playerOpen || !!TvGames.running || TvSystem.dnd || TvState.theaterMode

    function _recount() {
        let c = 0;
        for (let i = 0; i < items.length; i++)
            if (items[i].unread)
                c++;
        unreadCount = c;
    }

    function _norm(raw, unread) {
        if (!raw || typeof raw !== "object")
            return null;
        return {
            id: raw.id !== undefined ? Number(raw.id) : -(++_seq),
            app: String(raw.app || ""),
            title: String(raw.title || ""),
            body: String(raw.body || ""),
            icon: String(raw.icon || ""),
            image: String(raw.image || ""),
            hasImage: !!raw.hasImage,
            urgency: Number(raw.urgency || 1),
            at: Number(raw.at || Date.now()),
            hasAction: !!raw.hasAction,
            unread: !!unread
        };
    }

    // Called from IPC `tv notifPush <json>`
    function push(jsonOrObj) {
        let raw = jsonOrObj;
        if (typeof jsonOrObj === "string") {
            try { raw = JSON.parse(jsonOrObj); } catch (e) { return; }
        }
        const it = _norm(raw, TvState.sheet !== "notifs");
        if (!it)
            return;
        const next = [it].concat(items.filter(x => x.id !== it.id)).slice(0, 30);
        items = next;
        _recount();

        if (!suppressed && TvState.shown && TvState.live && !TvState.away && TvState.sheet !== "notifs") {
            if (!activeToast) {
                _showToast(it);
            } else {
                _queue = _queue.concat([it]).slice(0, 8);
            }
        }
    }

    function _showToast(it) {
        activeToast = Object.assign({}, it, { seq: ++_seq });
        toastTimer.restart();
    }

    function dismissToast() {
        toastTimer.stop();
        if (_queue.length > 0) {
            const next = _queue[0];
            _queue = _queue.slice(1);
            if (!suppressed && TvState.shown && TvState.sheet !== "notifs") {
                _showToast(next);
                return;
            }
            _queue = [];
        }
        activeToast = null;
    }

    Timer {
        id: toastTimer
        interval: 5500
        onTriggered: nt.dismissToast()
    }

    // Clear unread markers (when inbox opens)
    function markRead() {
        if (unreadCount === 0)
            return;
        items = items.map(x => Object.assign({}, x, { unread: false }));
        unreadCount = 0;
    }

    function dismissLocal(id) {
        items = items.filter(x => x.id !== id);
        _recount();
        if (activeToast && activeToast.id === id)
            dismissToast();
    }

    function dismiss(id) {
        dismissLocal(id);
        if (TvState.mainShell !== "none" && id >= 0)
            Quickshell.execDetached(["qs", "ipc", "-p", TvState.mainShell, "call", "notifications", "dismiss", String(id)]);
    }

    function invoke(id) {
        dismissLocal(id);
        if (TvState.mainShell !== "none" && id >= 0)
            Quickshell.execDetached(["qs", "ipc", "-p", TvState.mainShell, "call", "notifications", "invoke", String(id)]);
    }

    function clearAll() {
        items = [];
        unreadCount = 0;
        _queue = [];
        activeToast = null;
        toastTimer.stop();
        if (TvState.mainShell !== "none")
            Quickshell.execDetached(["qs", "ipc", "-p", TvState.mainShell, "call", "notifications", "clear"]);
    }

    function syncFromMain() {
        if (TvState.mainShell === "none" || syncProc.running)
            return;
        syncProc.command = ["qs", "ipc", "-p", TvState.mainShell, "call", "notifications", "tvList"];
        syncProc.running = true;
    }

    Process {
        id: syncProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (!raw)
                    return;
                try {
                    let parsed = JSON.parse(raw);
                    if (typeof parsed === "string")
                        parsed = JSON.parse(parsed);
                    if (!Array.isArray(parsed))
                        return;
                    const seen = {};
                    for (const old of nt.items)
                        seen[old.id] = old.unread;
                    nt.items = parsed.map(x => nt._norm(x, seen[x.id] !== undefined ? seen[x.id] : false)).filter(x => !!x);
                    nt._recount();
                } catch (e) {}
            }
        }
    }

    // Relative time helper for UI
    function ago(ms) {
        const diff = Math.max(0, Math.floor((Date.now() - ms) / 1000));
        if (diff < 60) return "Just now";
        if (diff < 3600) return Math.floor(diff / 60) + "m ago";
        if (diff < 86400) return Math.floor(diff / 3600) + "h ago";
        return Math.floor(diff / 86400) + "d ago";
    }
}
