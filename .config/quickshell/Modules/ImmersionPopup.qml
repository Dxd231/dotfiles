pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Components
import qs.Services

// The immersion panel's handle, always built: the bar chip, IPC and the Undo toast use it. The panel itself
// (ImmersionPopupView) is built on first open and freed 2 min after it closes (Components/LazyPanel.qml).
Scope {
    id: root

    property Item anchorItem: null
    // the snackbar that offers Undo (shell.qml)
    property var copyToast: null
    // ShelfPanel instance for "Open Shelf"
    property var shelf: null
    property alias isOpen: panel.isOpen

    // builds the panel ahead of a likely open (the bar chip calls it on hover)
    function prewarm() { panel.prewarm(); }
    function toggle() { panel.toggle(); }
    function show() { panel.show(); }
    function hide() { panel.hide(); }
    // open with the inline quick-log drawer expanded (middle-click on the bar chip)
    function openLog() { panel.run(v => v.openLog()); }

    LazyPanel {
        id: panel
        ImmersionPopupView {
            anchorItem: root.anchorItem
            shelf: root.shelf
            onIsOpenChanged: panel.isOpen = isOpen
        }
    }

    Connections {
        target: Immersion
        function onUndoable(message) {
            if (root.copyToast)
                root.copyToast.showToast(message, "Undo", () => Immersion.undo());
        }
    }
    Connections {
        target: AniList
        function onListFailed(error) {
            if (root.copyToast)
                root.copyToast.showToast(error === "rate limited" ? "AniList busy · not updated" : "AniList not updated", "", null);
        }
    }

    IpcHandler {
        target: "immersion"
        function toggle(): void { root.toggle(); }
        function open(): void { root.show(); }
        function close(): void { root.hide(); }
        function logForm(): void { root.openLog(); }
        function rhythm(mode: string): void {
            if (mode === "cycle")
                Immersion.cycleRhythmMode();
            else
                Immersion.setRhythmMode(mode);
        }
        function nextRec(): void { Immersion.nextRec(); }
        function insights(): string {
            return JSON.stringify({
                rhythmMode: Immersion.rhythmMode,
                rhythmTarget: Immersion.rhythmTarget,
                rhythmTier: Immersion.rhythmTier,
                insights: Immersion.insights,
                rotation: Immersion.unfinishedRotation,
                taste: Immersion.tasteProfile,
                rec: Immersion.currentRec,
                recCount: Immersion.rankedRecs.length
            });
        }
        function log(title: string, minutes: int): void { Immersion.addReading(title, minutes, 0, Tasks.todayKey); }
        function goal(minutes: int): void { Immersion.setGoal(minutes); }
        function count(series: string, on: bool): void { Immersion.setCounted(series.toLowerCase(), on); }
        function undo(): void { Immersion.undo(); }
        // mpv transport, for key binds: pause, replay, skipop, subs, next, prev
        function player(cmd: string): void {
            if (cmd === "pause") Mpv.togglePause();
            else if (cmd === "replay") Mpv.replayLine();
            else if (cmd === "skipop") Mpv.skipOp();
            else if (cmd === "subs") Mpv.toggleSubs();
            else if (cmd === "next") Mpv.next();
            else if (cmd === "prev") Mpv.prev();
        }
        // jump back to the nth earlier subtitle line (0 = the one before the current)
        function line(index: int): void {
            const h = Mpv.subHistory[index];
            if (h)
                Mpv.jumpTo(h.start);
        }
        // ttu: sync() reads the browser's stats now, ttu() dumps what was read
        function sync(): void { Immersion.sync(); }
        function ttu(): string {
            return JSON.stringify({
                hasTtu: Immersion.hasTtu, idle: Immersion.ttuIdle, latest: Immersion.ttuLatest, now: Immersion.readingNow,
                title: Immersion.ttuTitle, charsToday: Immersion.charsToday, perHour: Immersion.charsPerHour,
                book: Immersion.readerBook, rows: Immersion.ttuRows.length
            });
        }
        // Kavita and the context: kavita() dumps the manga state, ctx() the context, classify() what a
        // window class and title mean, ctxset() forces a context (tests)
        function kavita(): string {
            return JSON.stringify({
                has: Immersion.hasKavita, now: Immersion.kavitaNow, latest: Immersion.kavitaLatest, work: Immersion.kavitaWork,
                series: Immersion.mangaSeries, today: Immersion.mangaToday, pagesToday: Immersion.pagesToday, rows: Immersion.kavitaRows.length
            });
        }
        function ctx(): string {
            return JSON.stringify({ context: Immersion.context, kind: Immersion.ctxKind, name: Immersion.ctxName, pinned: Immersion.pane });
        }
        // pin the source (mpv | ttu | kavita), or "auto" to follow the context again
        function pane(kind: string): void { Immersion.setPane(kind === "auto" ? "" : kind); }
        function classify(appId: string, title: string): string { return JSON.stringify(Immersion.classify(appId, title)); }
        function ctxset(kind: string): void { Immersion.ctxKind = kind; Immersion.ctxName = ""; }
        function parse(path: string): string { return JSON.stringify(Immersion.parsePath(path, "")); }
        function dump(): string {
            return JSON.stringify({
                today: Immersion.todayMinutes, goal: Immersion.todayGoal, rhythmTarget: Immersion.rhythmTarget,
                rhythmTier: Immersion.rhythmTier, streak: Immersion.streak, best: Immersion.best,
                live: { on: Immersion.liveOn, counted: Immersion.liveCounted, series: Immersion.liveInfo ? Immersion.liveInfo.name : "" },
                segments: Immersion.segments.length,
                recent: Immersion.recent.map(r => ({ day: r.day, title: r.title, detail: r.detail, min: Math.round(r.minutes * 10) / 10, counted: r.counted })),
                series: Immersion.seriesList.map(s => ({ name: s.name, min: Math.round(s.minutes * 10) / 10, eps: s.episodes, counted: s.counted,
                                                          days: s.days, rewatched: s.rewatched, firstAt: s.firstAt }))
            });
        }
    }
}
