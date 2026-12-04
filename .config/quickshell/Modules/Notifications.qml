pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Notification server, popups, and the left-side center (quick settings + history).
Scope {
    id: notify_root

    property var controlCenter: null

    // ---- state ----
    property bool centerOpen: false
    property bool dnd: false            // do not disturb: no popups / sound (critical still shows)
    onDndChanged: Sound.muted = dnd
    property bool fullscreenSilence: true
    readonly property bool fullscreenActive: !!(Hyprland.focusedMonitor?.activeWorkspace?.hasFullscreen)
    readonly property bool silenced: dnd || (fullscreenSilence && fullscreenActive)
    property int unread: 0              // notifications received while the center was closed
    property int maxHistory: 100
    property var mutedApps: []
    readonly property bool hasNotifications: history.count > 0

    function isMuted(app) {
        return !!app && notify_root.mutedApps.indexOf(app) !== -1;
    }
    function savePrefs() {
        prefsAdapter.mutedApps = notify_root.mutedApps;
        prefsAdapter.fullscreenSilence = notify_root.fullscreenSilence;
        prefsStore.writeAdapter();
    }
    function muteApp(app) {
        if (!app || notify_root.mutedApps.indexOf(app) !== -1)
            return;
        notify_root.mutedApps = notify_root.mutedApps.concat([app]);
        notify_root.savePrefs();
    }
    function unmuteApp(app) {
        if (!app || notify_root.mutedApps.indexOf(app) === -1)
            return;
        notify_root.mutedApps = notify_root.mutedApps.filter(a => a !== app);
        notify_root.savePrefs();
    }
    function toggleMute(app) {
        if (isMuted(app))
            unmuteApp(app);
        else
            muteApp(app);
    }
    function unmuteAll() {
        if (notify_root.mutedApps.length === 0)
            return;
        notify_root.mutedApps = [];
        notify_root.savePrefs();
    }
    function setFullscreenSilence(on) {
        if (notify_root.fullscreenSilence === !!on)
            return;
        notify_root.fullscreenSilence = !!on;
        notify_root.savePrefs();
    }

    FileView {
        id: prefsStore
        path: Paths.state + "/notif-prefs.json"
        printErrors: false
        blockLoading: true
        onLoaded: {
            notify_root.mutedApps = Array.isArray(prefsAdapter.mutedApps) ? prefsAdapter.mutedApps : [];
            notify_root.fullscreenSilence = prefsAdapter.fullscreenSilence !== false;
        }
        JsonAdapter {
            id: prefsAdapter
            property var mutedApps: []
            property bool fullscreenSilence: true
        }
    }

    property double nowMs: Date.now()   // drives the relative timestamps
    property double _closedAt: 0

    onCenterOpenChanged: {
        if (centerOpen) {
            unread = 0;
            AppBadges.clearAllNotes();
            nowMs = Date.now();
        } else {
            _closedAt = Date.now();
        }
    }

    ListModel {
        id: history
    }

    ListModel {
        id: activePopupsModel
    }

    readonly property int activePopupCount: activePopupsModel.count

    function progressFor(n) {
        if (!n || !n.hints)
            return -1;
        const v = n.hints.value;
        if (v === undefined || v === null || typeof v === "boolean")
            return -1;
        const num = Number(v);
        if (!isFinite(num))
            return -1;
        return Math.max(0, Math.min(100, Math.round(num)));
    }

    function syncKeyFor(n) {
        if (!n || !n.hints)
            return "";
        const s = n.hints["x-canonical-private-synchronous"] ?? n.hints["synchronous"];
        return s ? String(s) : "";
    }

    function showPopup(n) {
        if (!n) return;
        const notifUrl = notify_root.findUrlFromNotification(n);
        const progress = notify_root.progressFor(n);
        const syncKey = notify_root.syncKeyFor(n);
        const img = notify_root.iconFor(n);
        const hasImg = notify_root.isPicture(n);
        for (let i = 0; i < activePopupsModel.count; i++) {
            const cur = activePopupsModel.get(i);
            if (cur.notifId === n.id || (syncKey !== "" && cur.syncKey === syncKey && cur.appName === (n.appName ?? ""))) {
                // a card already sliding away (its old notification was just closed) would take the update out
                // with it: it goes now, and the update comes in as a new card
                const leaving = popupRepeater.itemAt(i);
                if (leaving && leaving.closing) {
                    activePopupsModel.remove(i);
                    break;
                }
                activePopupsModel.set(i, {
                    notifId: n.id,
                    summary: n.summary ?? "",
                    body: n.body ?? "",
                    appName: n.appName ?? "",
                    desktopEntry: n.desktopEntry ?? "",
                    appIcon: n.appIcon ?? "",
                    url: notifUrl ?? "",
                    image: img,
                    hasImage: hasImg,
                    urgency: n.urgency ?? NotificationUrgency.Normal,
                    expireTimeout: n.expireTimeout ?? 0,
                    progress: progress,
                    syncKey: syncKey,
                    trackedRef: n
                });
                return;
            }
        }
        activePopupsModel.insert(0, {
            notifId: n.id,
            summary: n.summary ?? "",
            body: n.body ?? "",
            appName: n.appName ?? "",
            desktopEntry: n.desktopEntry ?? "",
            appIcon: n.appIcon ?? "",
            url: notifUrl ?? "",
            image: img,
            hasImage: hasImg,
            urgency: n.urgency ?? NotificationUrgency.Normal,
            expireTimeout: n.expireTimeout ?? 0,
            progress: progress,
            syncKey: syncKey,
            trackedRef: n
        });
        // at most 3 heads-up at once (user pick): the oldest leaves the way it would on its timeout and
        // stays in the history
        Qt.callLater(() => {
            for (let i = popupRepeater.count - 1; i >= 3; i--) {
                const it = popupRepeater.itemAt(i);
                if (it)
                    it.triggerExpire();
            }
        });
    }

    function removePopup(notifId) {
        if (notifId === undefined || notifId === null) return;
        for (let i = 0; i < activePopupsModel.count; i++) {
            if (activePopupsModel.get(i).notifId === notifId) {
                activePopupsModel.remove(i);
                break;
            }
        }
    }

    function dismissTracked(notifId) {
        if (notifId === undefined || notifId === null) return;
        try {
            const tracked = server.trackedNotifications.values.find(t => t.id === notifId);
            if (tracked)
                tracked.dismiss();
        } catch (e) {}
    }

    // task, calendar, and hydration reminders carry their ids in the action id; the shell answers those itself
    function invokeAction(action) {
        if (!Alarm.handleAction(action.identifier) && !Spotify.handleAction(action.identifier) && !Calendar.handleAction(action.identifier) && !Hydration.handleAction(action.identifier))
            Tasks.handleAction(action.identifier);
        action.invoke();
    }

    // the history row of `notifId`: `hint` (a delegate's index) when it still holds that notification, else
    // looked up. An index alone can be one row off by the time a card's exit animation asks
    function historyIndex(notifId, hint) {
        if (hint !== undefined && hint >= 0 && hint < history.count
                && (notifId === undefined || history.get(hint).notifId === notifId))
            return hint;
        if (notifId === undefined)
            return -1;
        for (let i = 0; i < history.count; i++) {
            if (history.get(i).notifId === notifId)
                return i;
        }
        return -1;
    }

    function dismissNotification(notifId, index) {
        dismissTracked(notifId);
        removePopup(notifId);
        const i = historyIndex(notifId, index);
        if (i >= 0)
            history.remove(i);
    }

    function clearAllHistory() {
        for (let i = 0; i < history.count; i++) {
            const item = history.get(i);
            if (item && item.notifId !== undefined) {
                dismissTracked(item.notifId);
            }
        }
        history.clear();
        activePopupsModel.clear();
    }

    // the Silent section header's clear button
    function clearSilent() {
        for (let i = history.count - 1; i >= 0; i--) {
            const item = history.get(i);
            if (!item.silent)
                continue;
            dismissTracked(item.notifId);
            removePopup(item.notifId);
            history.remove(i);
        }
    }

    // the shade (QuickSettingsPanel) lists these
    readonly property alias historyModel: history

    // U9 grouping: 2+ notifications from one app in one section fold into a group (user pick 2026-11-22). The
    // history is kept in shade order (normal before silent; groups by their newest row; newest first inside),
    // so every group is one contiguous run, and `rowsInfo[i]` says where row i sits:
    // { key, silent, sectionStart, sectionEnd, groupSize, pos, groupEndsSection }
    property var rowsInfo: []
    function groupKey(row) { return (row.silent ? "s:" : "n:") + (row.appName || "?"); }
    function regroup() {
        const rows = [];
        for (let i = 0; i < history.count; i++) {
            const r = history.get(i);
            rows.push({ id: r.notifId, key: groupKey(r), silent: !!r.silent, stamp: r.stamp });
        }
        const newest = {};
        for (const r of rows)
            newest[r.key] = Math.max(newest[r.key] || 0, r.stamp);
        const order = rows.slice().sort((a, b) => (a.silent - b.silent) || (newest[b.key] - newest[a.key])
            || (a.key < b.key ? -1 : a.key > b.key ? 1 : 0) || (b.stamp - a.stamp));
        // ListModel.move keeps each card's delegate, so the cards slide to their new places
        for (let k = 0; k < order.length; k++) {
            let at = k;
            while (at < history.count && history.get(at).notifId !== order[k].id)
                at++;
            if (at !== k && at < history.count)
                history.move(at, k, 1);
        }
        relayout();
    }
    function relayout() {
        const info = [];
        const n = history.count;
        const keys = [];
        for (let i = 0; i < n; i++)
            keys.push(groupKey(history.get(i)));
        let i = 0;
        while (i < n) {
            let j = i;
            while (j + 1 < n && keys[j + 1] === keys[i])
                j++;
            const silent = keys[i].startsWith("s:");
            for (let k = i; k <= j; k++) {
                const sectionStart = k === 0 || keys[k - 1].startsWith("s:") !== silent;
                const sectionEnd = k === n - 1 || keys[k + 1].startsWith("s:") !== silent;
                info.push({ key: keys[k], silent: silent, sectionStart: sectionStart, sectionEnd: sectionEnd,
                    groupSize: j - i + 1, pos: k - i,
                    groupEndsSection: j === n - 1 || keys[j + 1].startsWith("s:") !== silent });
            }
            i = j + 1;
        }
        rowsInfo = info;
    }
    Connections {
        target: history
        function onCountChanged() { notify_root.relayout(); }
    }
    // swiping a group header dismisses the whole group
    function dismissGroup(key) {
        for (let i = history.count - 1; i >= 0; i--) {
            const item = history.get(i);
            if (groupKey(item) !== key)
                continue;
            dismissTracked(item.notifId);
            removePopup(item.notifId);
            history.remove(i);
        }
    }
    // dismiss every notification from an app (both normal and silent sections)
    function dismissApp(appName) {
        if (!appName)
            return;
        for (let i = history.count - 1; i >= 0; i--) {
            const item = history.get(i);
            if (item.appName !== appName)
                continue;
            dismissTracked(item.notifId);
            removePopup(item.notifId);
            history.remove(i);
        }
    }
    function copyNotification(summary, body) {
        const parts = [];
        if (summary && String(summary).trim() !== "")
            parts.push(String(summary).trim());
        if (body && String(body).trim() !== "")
            parts.push(String(body).trim());
        if (parts.length === 0)
            return;
        Quickshell.execDetached(["wl-copy", "--", parts.join("\n")]);
    }
    function focusAppWindow(desktopEntry, appName, appIcon) {
        const raw = [desktopEntry, appName, appIcon]
            .map(s => String(s || "").replace(/\.desktop$/i, "").trim().toLowerCase())
            .filter(s => s !== "" && s !== "notify-send");
        if (raw.length === 0)
            return false;
        const candidates = [];
        for (const r of raw) {
            if (candidates.indexOf(r) === -1)
                candidates.push(r);
            const tail = r.split(".").pop();
            if (tail && tail.length >= 2 && candidates.indexOf(tail) === -1)
                candidates.push(tail);
        }
        const activeWsId = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1;
        let best = null;
        let bestScore = 0;
        for (const t of Hyprland.toplevels.values) {
            if (!t || !t.address)
                continue;
            const o = t.lastIpcObject || {};
            if (o.mapped === false)
                continue;
            const cls = String(o.class || "").toLowerCase();
            const initCls = String(o.initialClass || "").toLowerCase();
            const title = String(o.title || "").toLowerCase();
            const clsTail = cls.split(".").pop();
            const initTail = initCls.split(".").pop();
            let score = 0;
            for (const c of candidates) {
                if (cls === c || initCls === c)
                    score = Math.max(score, 30);
                else if (clsTail === c || initTail === c)
                    score = Math.max(score, 20);
                else if (c.length >= 3 && (cls.indexOf(c) !== -1 || initCls.indexOf(c) !== -1))
                    score = Math.max(score, 12);
                else if (c.length >= 4 && title.indexOf(c) !== -1)
                    score = Math.max(score, 6);
            }
            if (score <= 0)
                continue;
            if (!Desktop.isMinimized(t.address))
                score += 2;
            if (t.workspace && t.workspace.id === activeWsId)
                score += 1;
            if (score > bestScore) {
                bestScore = score;
                best = t;
            }
        }
        if (!best)
            return false;
        if (Desktop.isMinimized(best.address)) {
            Desktop.restore(String(best.address));
            return true;
        }
        if (best.workspace && Hyprland.focusedWorkspace && best.workspace.id !== Hyprland.focusedWorkspace.id)
            best.workspace.activate();
        best.wayland?.activate();
        return true;
    }
    function actionsFor(notifId) {
        const tracked = server.trackedNotifications.values.find(t => t.id === notifId);
        return tracked ? tracked.actions : [];
    }

    // ---------------------------------------------------------------- helpers

    // Bell button in the bar uses this: if the focus grab just closed the panel
    // on the same click, don't reopen it.
    function toggleCenter() {
        if (!notify_root.centerOpen && Date.now() - notify_root._closedAt < 250)
            return;
        notify_root.centerOpen = !notify_root.centerOpen;
    }

    // a real picture (screenshot, cover art) rather than an icon: `notify-send -i anki` arrives as the image
    // "image://icon/anki", a file as "image://icon//path/to.png", pixel data as another provider
    function isPicture(n) {
        const img = n.image || "";
        if (img === "")
            return false;
        const iconPrefix = "image://icon/";
        if (!img.startsWith(iconPrefix))
            return true;
        const path = img.slice(iconPrefix.length);
        return path.startsWith("/") && !/\/(icons|pixmaps)\//.test(path);
    }

    function iconFor(n) {
        if (n.image)
            return n.image;
        const ic = n.appIcon || "";
        if (ic === "")
            return "";
        if (ic.startsWith("/") || ic.indexOf("://") !== -1)
            return ic;
        return Quickshell.iconPath(ic, true) || "";
    }

    function relTime(ms) {
        const s = Math.max(0, (notify_root.nowMs - ms) / 1000);
        if (s < 60)
            return "now";
        if (s < 3600)
            return Math.floor(s / 60) + "m ago";
        if (s < 86400)
            return Math.floor(s / 3600) + "h ago";
        return Qt.formatDateTime(new Date(ms), "d MMM");
    }

    function formatSpeed(kb) {
        if (kb >= 1024)
            return (kb / 1024).toFixed(1) + " MB/s";
        if (kb >= 1)
            return kb.toFixed(0) + " KB/s";
        return "0 KB/s";
    }

    function playSound() {
        Quickshell.execDetached(["paplay", Quickshell.shellPath("assets/notification.mp3")]);
    }


    function extractUrl(text) {
        if (!text || typeof text !== "string")
            return null;

        // 1. HTML anchor tag: <a href="...">
        const anchorMatch = text.match(/<a\s+[^>]*href=["']?([^"'>\s]+)/i);
        if (anchorMatch && anchorMatch[1])
            return anchorMatch[1].replace(/&amp;/g, "&");

        // 2. Markdown [title](url)
        const mdMatch = text.match(/\[[^\]]*\]\((https?:\/\/[^\s\)]+)\)/i);
        if (mdMatch && mdMatch[1])
            return mdMatch[1].replace(/&amp;/g, "&");

        // 3. Standard http/https URL
        const urlMatch = text.match(/https?:\/\/[^\s"'<>\)]+/i);
        if (urlMatch)
            return urlMatch[0].replace(/[.,;:!?]+$/, "").replace(/&amp;/g, "&");

        // 4. youtube.com or youtu.be or www. link
        const domainMatch = text.match(/\b(youtube\.com\/[^\s"'<>\)]+|youtu\.be\/[^\s"'<>\)]+|www\.[^\s"'<>\)]+)/i);
        if (domainMatch)
            return ("https://" + domainMatch[0]).replace(/[.,;:!?]+$/, "").replace(/&amp;/g, "&");

        return null;
    }

    function findUrlFromNotification(n) {
        if (!n)
            return "";

        // 1. Check hints
        if (n.hints) {
            const h = n.hints;
            const urlKeys = ["url", "URL", "link", "x-kde-urls", "default-action-url", "action-urls"];
            for (let i = 0; i < urlKeys.length; i++) {
                const val = h[urlKeys[i]];
                if (val) {
                    if (typeof val === "string") {
                        const u = notify_root.extractUrl(val);
                        if (u)
                            return u;
                    } else if (Array.isArray(val) && val.length > 0) {
                        const u = notify_root.extractUrl(String(val[0]));
                        if (u)
                            return u;
                    }
                }
            }
        }

        // 2. Check actions
        if (n.actions) {
            const acts = n.actions;
            for (let i = 0; i < acts.length; i++) {
                const act = acts[i];
                if (act) {
                    const u1 = notify_root.extractUrl(act.identifier);
                    if (u1)
                        return u1;
                    const u2 = notify_root.extractUrl(act.text);
                    if (u2)
                        return u2;
                }
            }
        }

        // 3. Check body
        const bodyUrl = notify_root.extractUrl(n.body);
        if (bodyUrl)
            return bodyUrl;

        // 4. Check summary
        const sumUrl = notify_root.extractUrl(n.summary);
        if (sumUrl)
            return sumUrl;

        return "";
    }

    function openNotification(notifData, index) {
        if (!notifData)
            return;

        // If index was not provided, locate it in history
        if (index === undefined && notifData.notifId !== undefined) {
            for (let i = 0; i < history.count; i++) {
                if (history.get(i).notifId === notifData.notifId) {
                    index = i;
                    break;
                }
            }
        }

        // Remove from popups if currently displayed
        if (notifData.notifId !== undefined) {
            notify_root.removePopup(notifData.notifId);
        }

        // 1. If active in trackedNotifications, invoke default action
        let actionInvoked = false;
        if (notifData.notifId !== undefined) {
            try {
                const tracked = server.trackedNotifications.values.find(t => t.id === notifData.notifId);
                if (tracked) {
                    const acts = tracked.actions;
                    if (acts && acts.length > 0) {
                        const def = acts.find(a => a.identifier === "default") ?? acts[0];
                        if (def) {
                            notify_root.invokeAction(def);
                            actionInvoked = true;
                        }
                    }
                    if (!actionInvoked || tracked.resident) {
                        tracked.dismiss();
                    }
                }
            } catch (e) {}
        }

        // 2. Fallback when no D-Bus action exists: open URL if present, else focus the app's Hyprland window
        if (!actionInvoked) {
            const targetUrl = (notifData.url && notifData.url.length > 0)
                ? notifData.url
                : (notify_root.extractUrl(notifData.body) ?? notify_root.extractUrl(notifData.summary));

            if (targetUrl) {
                Qt.openUrlExternally(targetUrl);
            } else {
                notify_root.focusAppWindow(notifData.desktopEntry, notifData.appName, notifData.appIcon);
            }
        }

        // 3. Remove from history (by id: the action may have changed the list since `index` was read)
        const at = notify_root.historyIndex(notifData.notifId, index);
        if (at >= 0)
            history.remove(at);

        // 5. Close notification center
        notify_root.centerOpen = false;
    }

    // keeps "5m ago" fresh while the panel is open
    Timer {
        interval: 30000
        running: notify_root.centerOpen
        repeat: true
        onTriggered: notify_root.nowMs = Date.now()
    }

    // when each notification arrived (id -> ms), kept on disk so a reload can put the carried-over
    // ones back in the history with their real times. Ids restart with the process, but only
    // notifications from the previous generation look their stamp up, so stale entries are harmless.
    property var stamps: ({})
    function rememberStamp(id, stamp) {
        const next = {};
        for (let i = 0; i < history.count; i++) {
            const h = history.get(i);
            if (h.notifId !== undefined && notify_root.stamps[h.notifId])
                next[h.notifId] = notify_root.stamps[h.notifId];
        }
        next[id] = stamp;
        notify_root.stamps = next;
        stampAdapter.stamps = next;
        stampStore.writeAdapter();
    }
    FileView {
        id: stampStore
        path: Paths.state + "/notif-stamps.json"
        printErrors: false
        blockLoading: true
        onLoaded: notify_root.stamps = stampAdapter.stamps || {}
        JsonAdapter {
            id: stampAdapter
            property var stamps: ({})
        }
    }

    // ---------------------------------------------------------------- server

    NotificationServer {
        id: server
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        imageSupported: true
        onNotification: n => {
            // after a reload the server hands back the notifications it was still tracking: they go
            // back into the history as they were (same time, same place), without a popup, a sound
            // or an unread mark
            const carried = n.lastGeneration;
            const stamp = carried && notify_root.stamps[n.id] ? notify_root.stamps[n.id] : Date.now();
            // newest first, with low-urgency ones kept together at the end: the shade's "Silent" section
            // (QuickSettingsPanel sections the list on `silent`, NotificationSectionsManager in SystemUI)
            const silent = n.urgency === NotificationUrgency.Low;
            let at = 0;
            while (at < history.count && (!history.get(at).silent && silent
                    || history.get(at).silent === silent && history.get(at).stamp >= stamp))
                at++;
            const notifUrl = notify_root.findUrlFromNotification(n);
            const progress = notify_root.progressFor(n);
            const syncKey = notify_root.syncKeyFor(n);
            const img = notify_root.iconFor(n);
            const hasImg = notify_root.isPicture(n);

            // live-updating notifications (same id or same synchronous key from the same app) update in place
            let existingIdx = -1;
            for (let i = 0; i < history.count; i++) {
                const h = history.get(i);
                if (h.notifId === n.id || (syncKey !== "" && h.syncKey === syncKey && h.appName === n.appName)) {
                    existingIdx = i;
                    break;
                }
            }
            const isUpdate = existingIdx !== -1;
            const rowData = {
                notifId: n.id,
                summary: n.summary,
                body: n.body,
                appName: n.appName,
                desktopEntry: n.desktopEntry || "",
                appIcon: n.appIcon || "",
                url: notifUrl || "",
                urgency: n.urgency,
                silent: silent,
                stamp: stamp,
                image: img,
                hasImage: hasImg,
                progress: progress,
                syncKey: syncKey
            };
            if (isUpdate) {
                const oldId = history.get(existingIdx).notifId;
                if (oldId !== undefined && oldId !== n.id)
                    notify_root.dismissTracked(oldId);
                history.set(existingIdx, rowData);
            } else {
                history.insert(at, rowData);
            }

            // Keep notification tracked on D-Bus so default action & resources remain valid
            n.tracked = true;

            while (history.count > notify_root.maxHistory) {
                const old = history.get(history.count - 1);
                if (old && old.notifId !== undefined) {
                    notify_root.dismissTracked(old.notifId);
                }
                history.remove(history.count - 1);
            }

            notify_root.regroup();
            notify_root.rememberStamp(n.id, stamp);
            if (carried)
                return;

            if (!notify_root.centerOpen && !isUpdate) {
                notify_root.unread++;
                // the sending app's dock icon counts it too
                AppBadges.note(n.desktopEntry, n.appName);
            }

            const muted = notify_root.isMuted(n.appName);
            const critical = n.urgency === NotificationUrgency.Critical;
            MemWatch.note("notif:" + (n.appName || "?") + (critical ? "!" : ""));
            if (muted || (notify_root.silenced && !critical))
                return;   // kept in history & tracked on D-Bus, but no popup and no sound
            // TV mode is its own world: no desktop popup over it; forward to TV's own toast & inbox
            if (Tv.up) {
                const payload = {
                    id: n.id,
                    app: n.appName || "",
                    title: n.summary || "",
                    body: n.body || "",
                    icon: n.appIcon || "",
                    image: img || "",
                    hasImage: hasImg,
                    urgency: critical ? 2 : (n.urgency === NotificationUrgency.Low ? 0 : 1),
                    at: stamp,
                    hasAction: !!(n.actions && n.actions.length > 0) || !!(notifUrl && notifUrl.length > 0)
                };
                Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir + "/tv/shell.qml", "call", "tv", "notifPush", JSON.stringify(payload)]);
                return;
            }

            notify_root.showPopup(n);
            // the task and focus-timer alarms play their own sound; live updates stay quiet
            if (!isUpdate && n.appName !== "Tasks" && n.appName !== "Focus timer" && n.appName !== "Alarm")
                notify_root.playSound();
        }
    }

    Connections {
        target: server
        function onTrackedNotificationsChanged() {
            const tracked = server.trackedNotifications.values;
            for (let i = activePopupsModel.count - 1; i >= 0; i--) {
                const item = activePopupsModel.get(i);
                if (tracked.indexOf(item.trackedRef) === -1) {
                    // closed by its app: it leaves the way a timeout does, instead of vanishing and letting
                    // the cards below jump up
                    const it = popupRepeater.itemAt(i);
                    if (it)
                        it.triggerExpire();
                    else
                        activePopupsModel.remove(i);
                }
            }
        }
    }

    // an alarm stopped or snoozed anywhere (panel, time pill) takes its ring's notification with it; it stays in
    // the history
    Connections {
        target: Alarm
        function onAnswered() {
            for (const t of server.trackedNotifications.values.slice()) {
                if (t.appName !== "Alarm")
                    continue;
                notify_root.removePopup(t.id);
                t.dismiss();
            }
        }
    }

    IpcHandler {
        target: "notifications"
        function toggle(): void {
            notify_root.toggleCenter();
        }
        function show(): void {
            notify_root.centerOpen = true;
        }
        function open(): void {
            notify_root.centerOpen = true;
        }
        function hide(): void {
            notify_root.centerOpen = false;
        }
        function close(): void {
            notify_root.centerOpen = false;
        }
        function getOpen(): bool {
            return notify_root.centerOpen;
        }
        function toggleDnd(): void {
            notify_root.dnd = !notify_root.dnd;
        }
        // TV's quick settings & notification inbox
        function setDnd(on: bool): void { notify_root.dnd = on; }
        function getDnd(): bool { return notify_root.dnd; }
        function tvList(): string {
            const out = [];
            const lim = Math.min(history.count, 25);
            for (let i = 0; i < lim; i++) {
                const h = history.get(i);
                out.push({
                    id: h.notifId !== undefined ? h.notifId : i,
                    app: h.appName || "",
                    title: h.summary || "",
                    body: h.body || "",
                    icon: h.appIcon || "",
                    image: h.image || "",
                    hasImage: !!h.hasImage,
                    urgency: h.urgency === NotificationUrgency.Critical ? 2 : (h.urgency === NotificationUrgency.Low ? 0 : 1),
                    at: h.stamp || Date.now(),
                    hasAction: !!(h.url && h.url.length > 0)
                });
            }
            return JSON.stringify(out);
        }
        function invoke(id: int): void {
            for (let i = 0; i < history.count; i++) {
                const h = history.get(i);
                if (h.notifId === id) {
                    notify_root.openNotification(h, i);
                    return;
                }
            }
        }
        function dismiss(id: int): void {
            notify_root.removePopup(id);
            notify_root.dismissTracked(id);
            for (let i = history.count - 1; i >= 0; i--) {
                if (history.get(i).notifId === id) {
                    history.remove(i);
                    break;
                }
            }
            if (Tv.up)
                Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir + "/tv/shell.qml", "call", "tv", "notifDismiss", String(id)]);
        }
        function clear(): void {
            notify_root.clearAllHistory();
        }
        function mute(app: string): void {
            notify_root.muteApp(app);
        }
        function unmute(app: string): void {
            notify_root.unmuteApp(app);
        }
        function muted(): string {
            return JSON.stringify(notify_root.mutedApps);
        }
        function setFullscreenSilence(on: bool): void {
            notify_root.setFullscreenSilence(on);
        }
        function getFullscreenSilence(): bool {
            return notify_root.fullscreenSilence;
        }
    }

    // ---------------------------------------------------------------- popups

    PanelWindow {
        id: popupWindow
        WlrLayershell.namespace: "quickshell:popup"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusiveZone: 0
        // fixed-size surface: resizing it every frame while cards animate made them stutter;
        // the mask below limits input to the cards
        // over the notification shade's card column (panel 12 from the edge, cards 16 in, 424 - 32 wide), 8 below the bar
        anchors { top: true; bottom: true; left: true }
        implicitWidth: 12 + 424
        color: "transparent"
        visible: !notify_root.centerOpen && activePopupsModel.count > 0
        mask: Region { item: popupList }

        // a Column, not a ListView: the mask follows its height, and ListView's contentHeight is an
        // estimate that lagged a removal behind (an unclickable strip under the last card) or fell
        // short of a fresh stack
        Column {
            id: popupList
            x: 12 + 16
            y: 8
            width: 424 - 32
            // no Column move transition: it lagged behind NotifCard's 100 Hz heightSpring when expanding a popup;
            // each slot manages its own gap and 100 Hz close glide instead
            spacing: 0

            Repeater {
                id: popupRepeater
                model: activePopupsModel

                delegate: Item {
                    id: slot
                    required property var model
                    required property int index

                    readonly property real gap: index > 0 ? 8 : 0
                    width: popupList.width
                    // the card's own exit (slide off, then removePopup). Called on the slot: Repeater.itemAt()
                    // hands back the slot, and the 3-card cap's call threw here, leaving a fourth card up
                    function triggerExpire() { pcard.triggerExpire(); }
                    readonly property bool closing: pcard.closing
                    SpringValue {
                        id: closeFactor
                        target: pcard.closing ? 0 : 1
                        stiffness: 1200
                        ratio: 0.95
                        epsilon: 0.002
                    }
                    implicitHeight: (pcard.implicitHeight + gap) * closeFactor.value

                    NotifCard {
                        id: pcard
                        y: slot.gap
                        width: slot.width
                        timeText: "now"
                        isPopup: true
                        slideIn: true
                        summary: slot.model.summary
                        body: slot.model.body
                        appName: slot.model.appName
                        desktopEntry: slot.model.desktopEntry ?? ""
                        appIcon: slot.model.appIcon ?? ""
                        iconSource: slot.model.image
                        iconIsImage: slot.model.hasImage ?? false
                        urgency: slot.model.urgency
                        progress: slot.model.progress ?? -1
                        appMuted: notify_root.mutedApps.indexOf(slot.model.appName) !== -1
                        actions: {
                            const tracked = server.trackedNotifications.values.find(t => t.id === slot.model.notifId);
                            return tracked ? tracked.actions : (slot.model.trackedRef ? slot.model.trackedRef.actions : []);
                        }
                        // critical notifications stay until dismissed; others use the app's timeout (seconds) or 5s
                        timeoutMs: slot.model.urgency === NotificationUrgency.Critical ? 0 : (slot.model.expireTimeout > 0 ? Math.min(30000, slot.model.expireTimeout * 1000) : 5000)

                        onExpired: notify_root.removePopup(slot.model.notifId)
                        onActionInvoked: action => notify_root.invokeAction(action)
                        onCloseRequested: notify_root.removePopup(slot.model.notifId)
                        // sideways swipe dismisses it for good; close / timeout slide it off left and hide it (stays in history)
                        onSwipedAway: notify_root.dismissNotification(slot.model.notifId)
                        onCopyRequested: notify_root.copyNotification(slot.model.summary, slot.model.body)
                        onMuteToggled: notify_root.toggleMute(slot.model.appName)
                        onDismissAppRequested: notify_root.dismissApp(slot.model.appName)
                        onActivated: notify_root.openNotification({
                            notifId: slot.model.notifId,
                            appName: slot.model.appName,
                            desktopEntry: slot.model.desktopEntry,
                            appIcon: slot.model.appIcon,
                            url: slot.model.url,
                            body: slot.model.body,
                            summary: slot.model.summary
                        })
                    }
                }
            }
        }
    }
}
