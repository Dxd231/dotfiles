//@ pragma AppId qs-files
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Services
import qs.Ui

// Files: the shell's own file manager, run as its own Quickshell instance (qs -p files/shell.qml) so a
// crash here never takes the bar down. Plain window content lives in Ui/, the helper client and state
// in Services/. QS_FILES_PATH (or the IPC `open`) picks the folder it starts in. Each window has its own
// TabSet (Ctrl+N opens another; they share the helper); the window that last had the keys is where the
// IPC acts, so files/run.sh can send a folder to the running Files.
ShellRoot {
    id: root

    // the open windows' tab sets (one each), and the one whose window last had the keys
    property var sets: []
    property var focused: null
    readonly property var curSet: focused && sets.indexOf(focused) >= 0 ? focused : sets.length ? sets[sets.length - 1] : null
    readonly property var curTab: curSet ? curSet.current : null

    readonly property Component _setMaker: Component { TabSet {} }

    // a new window with one tab at `path`
    function newWindow(path) {
        const set = _setMaker.createObject(root);
        set.lastClosed.connect(() => root.closeSet(set));
        Tabs.register(set);
        set.add(root._norm(path) || Places.home);
        sets = sets.concat([set]);
        focused = set;
        return set;
    }
    // the window goes (its last tab closed, or the compositor closed it); the instance ends with the last one
    function closeSet(set) {
        if (sets.indexOf(set) < 0)
            return;
        if (sets.length === 1)
            Sessions.commitClosed();
        sets = sets.filter(s => s !== set);
        if (focused === set)
            focused = null;
        if (sets.length > 0)
            Sessions.scheduleCapture();
        Qt.callLater(() => {
            Tabs.unregister(set);
            set.destroyTabs();
            set.destroy();
            if (root.sets.length === 0 && !Picker.active)
                Qt.quit();
        });
    }
    // the content item of `set`'s window
    function contentOf(set) {
        for (let i = 0; i < windows.count; i++) {
            const w = windows.objectAt(i);
            if (w && w.set === set)
                return w.content;
        }
        return null;
    }
    // file:// URIs (what a launcher passes) become plain paths
    function _norm(p) {
        if (p && p.startsWith("file://"))
            p = decodeURIComponent(p.slice(7));
        return p || "";
    }

    Instantiator {
        id: windows
        // ScriptModel diffs the list, so a new window leaves the others alone (a plain array model rebuilds every window)
        model: ScriptModel { values: root.sets }
        delegate: FloatingWindow {
            id: win
            required property var modelData
            readonly property var set: modelData
            property alias content: content
            title: (set.current ? set.current.name : "Finder") + " — Finder"
            implicitWidth: 1120
            implicitHeight: 720
            minimumSize: Qt.size(640, 400)
            color: Colors.surface
            onClosed: root.closeSet(set)

            FilesWindow {
                id: content
                anchors.fill: parent
                tab: win.set.current
                tabs: win.set
                onNewWindow: root.newWindow(win.set.current ? win.set.current.path : "")
                Window.onActiveChanged: {
                    if (Window.active)
                        root.focused = win.set;
                }
            }
        }
    }

    // closing the last window ends the instance (and with it the helper, whose stdin closes)
    Connections {
        target: Quickshell
        function onLastWindowClosed() {
            if (!Picker.active)
                Qt.quit();
        }
    }

    // The file chooser portal (files/portal.py) starts the instance picker-only (QS_FILES_PICKER): no window
    // until a request comes. After the last request, an instance with no windows lingers a minute for the
    // next one, then ends.
    readonly property bool pickerOnly: Quickshell.env("QS_FILES_PICKER") === "1"
    Timer {
        id: lingerQuit
        interval: 60000
        onTriggered: {
            if (root.sets.length === 0 && !Picker.active)
                Qt.quit();
        }
    }
    Connections {
        target: Picker
        function onIdle() {
            if (root.sets.length === 0)
                lingerQuit.restart();
        }
        function onActiveChanged() {
            if (Picker.active)
                lingerQuit.stop();
        }
    }

    // the chooser's modal card: one full-screen layer window over everything on the focused monitor, made
    // while a request is on screen (and while its card folds away)
    LazyLoader {
        active: Picker.active || pickerHold.running
        PanelWindow {
            id: pickWin
            screen: Quickshell.screens.find(s => Hyprland.focusedMonitor && s.name === Hyprland.focusedMonitor.name) ?? Quickshell.screens[0]
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.namespace: "quickshell:files-picker"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: Picker.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            PickerCard {
                anchors.fill: parent
            }
        }
    }
    // keeps the layer window alive while the card folds away
    Timer {
        id: pickerHold
        interval: 450
    }
    Connections {
        target: Picker
        function onActiveChanged() {
            if (!Picker.active)
                pickerHold.restart();
        }
    }

    // the first window: QS_FILES_PATH, else home (not for a picker-only start)
    Component.onCompleted: {
        // load the desktop entries and media tool capabilities now, so the first menu has them immediately
        DesktopEntries.applications;
        MediaTools.refreshCaps();
        Sessions.attach(root);
        if (pickerOnly) {
            lingerQuit.restart();
        } else if (Quickshell.env("QS_FILES_RESTORE") === "1") {
            Sessions.evaluateStartup(false, true);
        } else {
            const p = Quickshell.env("QS_FILES_PATH") || "";
            newWindow(p);
            Sessions.evaluateStartup(p === "", false);
        }
    }
    Component.onDestruction: Sessions.commitClosed()

    // open a folder (or a file's folder with it selected) in tab `t`, or in a new tab when `t` is null
    function show(t, path) {
        path = _norm(path);
        Fs.request({ op: "stat", path: path }, r => {
            if (!r.exists)
                return;
            const dir = r.dir ? path : (path.slice(0, path.lastIndexOf("/")) || "/");
            if (t && t.closing)
                t = null;
            if (t)
                t.go(dir, "in");
            else
                t = (root.curSet || root.newWindow(dir)).add(dir);
            if (!r.dir)
                t.current = path;
        });
    }

    // the Vault (Services/Vault). No unlock here: a password never goes on a command line.
    // `lock` is called by the main shell's lock screen (Modules/LockScreen.qml).
    IpcHandler {
        target: "vault"
        function status(): string {
            return JSON.stringify({ state: Vault.state, error: Vault.error, stray: Vault.stray, holders: Vault.holders, root: Vault.root, idle: Vault.idle });
        }
        function lock(): void {
            Vault.lock();
        }
        // move a plain folder's files into the open vault (the old ~/.secrets)
        function adopt(path: string): void {
            Vault.adopt(path);
        }
    }

    IpcHandler {
        target: "files"
        // open a folder (or a file's folder with it selected) in the window that last had the keys
        function open(path: string): void {
            root.show(root.curTab, path);
        }
        // the same in a new tab
        function tab(path: string): void {
            root.show(null, path);
        }
        // a new window at a folder ("" = home)
        function newWindow(path: string): void {
            root.newWindow(path);
        }
        // Smart Session Restore: auto-restore last session (used by Hyprland Session.qml via run.sh --restore)
        function restore(): void {
            Sessions.evaluateStartup(false, true);
        }
        function sessions(): string {
            return JSON.stringify({
                bannerVisible: Sessions.bannerVisible,
                banner: Sessions.bannerSession,
                history: Sessions.history
            });
        }
        function sessionHub(): void {
            const content = root.contentOf(root.curSet);
            if (content && content.toggleSessionHub)
                content.toggleSessionHub();
        }
        // a file chooser request from files/portal.py: the request file to read, the result file to write
        function pick(request: string, result: string): void {
            lingerQuit.stop();
            Picker.open(request, result);
        }
        function pickCancel(result: string): void {
            Picker.cancel(result);
        }
        // the chooser on screen, as JSON (null when none): what a test reads
        function pickState(): string {
            const t = Picker.set ? Picker.set.current : null;
            return JSON.stringify(Picker.req ? { mode: Picker.req.mode, path: t ? t.path : "", count: t ? t.count : 0, selected: t ? Object.keys(t.selection) : [],
                                                 queue: Picker.queue.length } : null);
        }
        function state(): string {
            const tab = root.curTab, set = root.curSet;
            if (!tab)
                return JSON.stringify({ windows: 0, ready: Fs.ready, picker: Picker.active });
            return JSON.stringify({ windows: root.sets.length, tabs: set.open.length, tab: set.open.indexOf(tab), ready: Fs.ready, missing: Fs.missing, version: Fs.version, path: tab.path, count: tab.count,
                                    view: tab.view, chosen: tab.chosenView, query: tab.query, filtering: tab.filtering, deep: tab.deepActive, searching: tab.searching,
                                    capped: tab.capped, scope: tab.scope, chips: Object.keys(tab.chips), selected: tab.selCount, open: Object.keys(tab.expanded), current: tab.current, error: tab.error, back: tab.back.length, forward: tab.forward.length });
        }
        // sort by name | mtime | size | kind; the same key again flips the order
        function sort(key: string): void {
            if (Places.prefs.sort === key)
                Places.set("desc", !Places.prefs.desc);
            else
                Places.set("sort", key);
        }
        // search the open folder for `query` (instant filter); "" ends the search
        function search(query: string): void {
            const t = root.curTab;
            if (query === "") {
                t.clearSearch(true);
                return;
            }
            t.searchOpen = true;
            t.setQuery(query);
        }
        // walk the folders below too (Enter in the search field)
        function deep(): void {
            root.curTab.startDeep();
        }
        // a kind chip: image | video | doc | audio | folder
        function chip(id: string): void {
            root.curTab.toggleChip(id);
        }
        // folder | home
        function scope(name: string): void {
            root.curTab.setScope(name);
        }
        // pin a layout for the open folder: grid | list | gallery | pictures | videos | music | manga, "" = automatic
        function layout(name: string): void {
            root.curTab.setView(name);
        }
        // the shown entries as JSON (name, kind, parent): what a search or filter left
        function entries(): string {
            return JSON.stringify(root.curTab.entries.map(e => ({ name: e.name, kind: e.kind, parent: e.parent || "", tags: e.tags || [] })));
        }
        // the sidebar's Favorites as shown: { builtins: [paths], pins: [{ path, name }] }
        function favorites(): string {
            return JSON.stringify({ builtins: Places.shownBuiltins.map(b => b.path), pins: Places.shownPins.map(p => ({ path: p.path, name: p.name })) });
        }
        // pin a folder at the end of the Favorites (Add to Favorites), or take it out (a built-in is hidden)
        function pin(path: string): void {
            Places.pin([path], -1);
        }
        function unpin(path: string): void {
            Places.unpin(path);
        }
        // tags: the list with colours and counts; put a tag on the selection (or take it off when all have it)
        function tags(): string {
            return JSON.stringify({ defs: Tags.defs, counts: Tags.counts });
        }
        function tag(name: string): void {
            const t = root.curTab;
            Tags.toggle(t.entries.filter(e => t.isSelected(e.path)), name);
        }
        // select one item, open / close a folder row in the list view, zip or unzip the selection
        function select(path: string): void {
            root.curTab.setSelection([path]);
        }
        function expand(path: string): void {
            root.curTab.toggleOpen(path);
        }
        function compress(): void {
            root.curTab.compressSelected();
        }
        function extract(): void {
            root.curTab.extractSelected();
        }
        // an archive opened from elsewhere (run.sh --extract): show it in its folder and unpack it beside it,
        // the result selected (Undo in the snackbar)
        // disks changed (run.sh --mount mounted an image): read the sidebar's Locations again now, not in 30 s
        function placesChanged(): void {
            Places.refresh();
        }
        function extractFile(path: string): void {
            root.show(root.curTab, path);
            root.curTab.extract([path]);
        }
        function toolsCaps(): string {
            return JSON.stringify({ ready: MediaTools.ready, magick: MediaTools.hasMagick, ffmpeg: MediaTools.hasFfmpeg, rembg: MediaTools.hasRembg, rembgModels: MediaTools.rembgCached });
        }
        function quickAction(action: string, optsJson: string): void {
            const t = root.curTab;
            if (!t)
                return;
            let opts = {};
            if (optsJson) {
                try { opts = JSON.parse(optsJson); } catch (e) {}
            }
            MediaTools.run(action, t.selectedPaths(), opts, t);
        }
        function key(name: string): void {
            const t = root.curTab, set = root.curSet, content = root.contentOf(set);
            if (name === "back") t.goBack();
            else if (name === "forward") t.goForward();
            else if (name === "up") t.goUp();
            else if (name === "list") t.setView("list");
            else if (name === "grid") t.setView("grid");
            else if (name === "gallery") t.setView("gallery");
            else if (name === "find") content.openSearch();
            else if (name === "reveal") t.reveal(t.currentIndex);
            else if (name === "tab-new") set.add(t.path);
            else if (name === "tab-close") set.close(t);
            else if (name === "tab-next") set.step(1);
            else if (name === "tab-prev") set.step(-1);
            else if (name === "preview") Places.set("preview", !Places.prefs.preview);
            else if (name === "look") content.toggleLook();
            else if (name === "next") content.step(1);
            else if (name === "prev") content.step(-1);
            else if (name === "window") root.newWindow(t.path);
        }
    }
}
