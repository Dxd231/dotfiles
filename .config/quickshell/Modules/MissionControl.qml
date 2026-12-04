pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Mission Control (SUPER+`): the current workspace's windows lift off their real spots and spread into a
// grid of live pictures that don't overlap; workspaces sit in a floating strip along the top with a detached
// rounded-square New Workspace FAB beside it (androidx HorizontalFloatingToolbarWithFabLayout).
// Click / Enter focuses a window, dragging one onto a workspace tile (or the New Workspace FAB) sends it there,
// a tile click switches workspace, Esc or a click on empty space puts everything back.
// App Exposé (`mission app <class>` / SUPER+SHIFT+`): one app's windows from every workspace, each marked with
// its workspace medallion; the top strip gives way to an app identity pill + detached All Workspaces FAB.
// Bottom contextual FloatingToolbar (64 px, androidx FloatingToolbarTokens) holds icon-only actions with
// tooltips (Move prev/next workspace, Close window, Dismiss) paired with a detached Focus FAB when a card is selected.
// Look: blurred wallpaper under a surface tint; cards morph corners (16 → 32) and lift (level 1 → 3) on focus
// while gently dimming unfocused siblings, with a morphing ShapeBadge app icon and a primary_container title pill.
PanelWindow {
    id: win

    // ---- state ----
    // shown: the window is mapped; spread: the windows sit in the grid (false = on their real spots)
    property bool shown: false
    property bool spread: false
    property bool fading: false   // leaving for another workspace: fade out instead of flying back
    // per open, fixed: [{ addr, title, cls, icon, handle, rx, ry, rw, rh }]
    property var wins: []
    // addr -> { x, y, w, h } in the grid; reassigned on every layout so the delegates stay put
    property var slots: ({})
    // addr -> ws id of windows sent away while open
    property var sent: ({})
    property int selected: -1
    property real topInset: 0   // the bar
    property int activeWs: 1
    // [{ id }] and id -> [{ addr, x, y, w, h, icon }] for the strip's miniatures; nextWsId = lowest free 1..10 (0 if full)
    property var spaces: []
    property int nextWsId: 0
    property var minis: ({})
    property int dropWs: -1
    property bool dragging: false
    // App Exposé filter: these addresses, else every window of this class
    property var onlyAddrs: []
    property string onlyClass: ""
    property string appTitle: ""
    property string appIcon: ""
    readonly property bool appMode: onlyAddrs.length > 0 || onlyClass !== ""
    readonly property int liveCount: wins.filter(w => sent[w.addr] === undefined).length
    readonly property var selWin: selected >= 0 && selected < wins.length && sent[wins[selected].addr] === undefined ? wins[selected] : null
    readonly property var wsKanji: ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]

    function toggle() {
        if (shown && spread)
            close();
        else if (!shown)
            open();
    }
    function open() {
        _start([], "", "");
    }
    function openApp(addrs, cls, title) {
        _start(addrs || [], cls || "", title || "");
    }
    // SUPER+SHIFT+`: the focused app's windows from every workspace; again (or while open) puts it all back
    function toggleFocusedApp() {
        if (shown) {
            if (spread)
                close();
            return;
        }
        const a = Hyprland.activeToplevel;
        if (!a)
            return;
        const key = Dock.appKey(a);
        const addrs = Dock.windowsFor(key).map(t => Dock.normalizeAddress(String(t.address)));
        if (addrs.length === 0)
            addrs.push(Dock.normalizeAddress(String(a.address)));
        const de = DesktopEntries.heuristicLookup(key);
        openApp(addrs, "", (de && de.name) || "");
    }
    function switchToWorkspaceOverview() {
        if (clients.running)
            return;
        onlyAddrs = [];
        onlyClass = "";
        appTitle = "";
        appIcon = "";
        clients.running = true;
    }
    function _start(addrs, cls, title) {
        if (shown || clients.running)
            return;
        onlyAddrs = addrs;
        onlyClass = cls;
        appTitle = title;
        const mon = Hyprland.focusedMonitor;
        targetScreen = Quickshell.screens.find(s => s.name === mon?.name) ?? Quickshell.screens[0];
        clients.running = true;
    }
    // Stock Hyprland won't capture a window that lies wholly outside its monitor (a column scrolled out of
    // view, on any workspace); ~/.config/hypr/plugins/capture-offscreen lifts that. Without the plugin (e.g.
    // after a Hyprland update, before the next login rebuilds it) each card keeps its last picture here (addr ->
    // ItemGrabResult, held so its url stays valid) and shows it until a live frame lands.
    property var shots: ({})
    signal snapshot()
    function keepShot(addr, result) {
        const s = Object.assign({}, shots);
        s[addr] = result;
        shots = s;
    }

    function close() {
        if (!shown)
            return;
        snapshot();
        spread = false;
        dragging = false;
        dropWs = -1;
        settle.interval = fading ? 220 : 420;
        settle.restart();
        if (pending !== "" && !pendingLate)
            release.restart();
    }
    // A focus change sent while the overlay holds the keyboard is undone when it lets go (Hyprland hands
    // focus back to the window that had it, workspace and all), so it goes out a beat after `spread` drops.
    // A window focus waits longer still: unmapping the overlay refocuses whatever sits under the pointer.
    property string pending: ""
    property bool pendingLate: false
    Timer {
        id: release
        interval: 80
        onTriggered: {
            // one ordered batch: separate dispatches can land out of order (focus before the raise)
            const cmds = win.pending.split("\n").filter(d => d !== "");
            if (cmds.length === 1)
                Hyprland.dispatch(cmds[0]);
            else if (cmds.length > 1)
                Quickshell.execDetached(["/usr/bin/hyprctl", "--batch", cmds.map(d => "dispatch " + d).join(" ; ")]);
            win.pending = "";
            win.pendingLate = false;
        }
    }
    function choose(i) {
        const w = wins[i];
        if (!w || sent[w.addr] !== undefined)
            return;
        // one from another workspace has no spot here to fly back to: everything fades as the workspace changes
        if (!w.onActive)
            fading = true;
        // raised too: a floating window left under the old one loses focus again to follow_mouse
        pending = 'hl.dsp.window.alter_zorder({ mode = "top", window = "address:' + w.addr + '" })\n'
            + 'hl.dsp.focus({ window = "address:' + w.addr + '" })';
        pendingLate = true;
        close();
    }
    function switchTo(id) {
        if (id === activeWs) {
            close();
            return;
        }
        pending = "hl.dsp.focus({ workspace = " + id + " })";
        fading = true;
        close();
    }
    // the card shrinks away first; the app closes once it's gone, so the reflow and teardown don't land mid-animation
    function closeCard(i) {
        const w = wins[i];
        if (!w || !w.handle || sent[w.addr] !== undefined)
            return;
        sent = Object.assign({}, sent, { [w.addr]: -1 });
        if (minis[w.ws]) {
            const m = Object.assign({}, minis);
            m[w.ws] = m[w.ws].filter(x => x.addr !== w.addr);
            minis = m;
        }
        if (selected === i)
            selected = -1;
        layout();
        closeLater(w.handle);
    }
    property var doomed: []
    function closeLater(handle) {
        doomed = doomed.concat([handle]);
        reap.restart();
    }
    Timer {
        id: reap
        interval: 300
        onTriggered: {
            for (const h of win.doomed)
                Dock.closeToplevel(h);
            win.doomed = [];
        }
    }
    function sendTo(i, id) {
        const w = wins[i];
        if (!w || id === w.ws)
            return;
        Hyprland.dispatch('hl.dsp.window.move({ workspace = ' + id + ', follow = false, window = "address:' + w.addr + '" })');
        const s = Object.assign({}, sent);
        s[w.addr] = id;
        sent = s;
        // move the miniature from its old workspace to the destination right away; a brand-new workspace joins the strip
        const m = Object.assign({}, minis);
        if (m[w.ws])
            m[w.ws] = m[w.ws].filter(x => x.addr !== w.addr);
        m[id] = (m[id] || []).concat([{ addr: w.addr, x: 0.2, y: 0.2, w: 0.6, h: 0.6, icon: w.icon }]);
        minis = m;
        if (!spaces.find(x => x.id === id)) {
            const sp = spaces.concat([{ id: id }]).sort((a, b) => a.id - b.id);
            spaces = sp;
            let next = 1;
            while (sp.find(x => x.id === next))
                next += 1;
            nextWsId = next <= 10 ? next : 0;
        }
        if (selected === i)
            selected = -1;
        layout();
        if (wins.every(x => sent[x.addr] !== undefined))
            selected = -1;
    }

    // ---- reading the windows ----
    Process {
        id: clients
        command: ["sh", "-c", "/usr/bin/hyprctl clients -j; printf '\\036'; /usr/bin/hyprctl monitors -j"]
        stdout: StdioCollector {
            onStreamFinished: win._begin(this.text)
        }
    }

    function _begin(text) {
        let list = [];
        let mons = [];
        try {
            const parts = text.split("\x1e");
            list = JSON.parse(parts[0]);
            mons = JSON.parse(parts[1]);
        } catch (e) {
            console.warn("mission: can't read hyprctl:", e);
            return;
        }
        const mo = mons.find(m => m.focused) || mons[0] || {};
        const mx = mo.x || 0;
        const my = mo.y || 0;
        activeWs = mo.activeWorkspace ? mo.activeWorkspace.id : 1;
        topInset = mo.reserved ? mo.reserved[1] : 0;
        // logical size; the window itself may not be mapped and sized yet
        const sc = mo.scale || 1;
        const turned = mo.transform % 2 === 1;
        const W = (turned ? mo.height : mo.width) / sc || 1920;
        const H = (turned ? mo.width : mo.height) / sc || 1080;

        const real = list.filter(c => c.mapped && !c.hidden && !c.pinned && c.workspace && c.workspace.id >= 1
            && c.size && c.size[0] > 40 && c.size[1] > 40 && (c.class || c.initialClass));
        const here = [];
        const byWs = {};
        const lc = onlyClass.toLowerCase();
        const wanted = c => onlyAddrs.length > 0 ? onlyAddrs.indexOf(c.address) !== -1
            : (c.class || "").toLowerCase() === lc || (c.initialClass || "").toLowerCase() === lc;
        for (const c of real) {
            const handle = Hyprland.toplevels.values.find(t => t && Dock.normalizeAddress(String(t.address)) === c.address) || null;
            const cls = c.class || c.initialClass;
            const icon = Dock.iconForApp(cls, handle, c.title);
            if (c.monitor === mo.id) {
                // kept inside the pill: a scrolling layout parks windows past the screen's edge
                const x0 = Math.max(0, Math.min(0.9, (c.at[0] - mx) / W));
                const y0 = Math.max(0, Math.min(0.9, (c.at[1] - my) / H));
                const x1 = Math.max(x0 + 0.1, Math.min(1, (c.at[0] - mx + c.size[0]) / W));
                const y1 = Math.max(y0 + 0.1, Math.min(1, (c.at[1] - my + c.size[1]) / H));
                const rel = { addr: c.address, x: x0, y: y0, w: x1 - x0, h: y1 - y0, icon: icon };
                (byWs[c.workspace.id] = byWs[c.workspace.id] || []).push(rel);
            }
            const onActive = c.workspace.id === activeWs && c.monitor === mo.id;
            if (appMode ? wanted(c) : onActive)
                here.push({ addr: c.address, title: c.title || cls, cls: cls, icon: icon, handle: handle,
                    rx: c.at[0] - mx, ry: c.at[1] - my, rw: c.size[0], rh: c.size[1],
                    ws: c.workspace.id, onActive: onActive });
        }
        if (appMode && here.length === 0)
            return;
        if (appMode) {
            appIcon = here[0].icon;
            if (appTitle === "")
                appTitle = here[0].cls;
        }
        // reading order: by workspace (App Exposé), then by row, then left to right (a scrolling layout is one row)
        here.sort((a, b) => {
            if (a.ws !== b.ws)
                return a.ws - b.ws;
            const ra = Math.floor((a.ry + a.rh / 2) / (H / 3));
            const rb = Math.floor((b.ry + b.rh / 2) / (H / 3));
            return ra !== rb ? ra - rb : (a.rx + a.rw / 2) - (b.rx + b.rw / 2);
        });

        const ids = Object.keys(byWs).map(Number).filter(n => n >= 1 && n <= 10);
        if (ids.indexOf(activeWs) === -1)
            ids.push(activeWs);
        ids.sort((a, b) => a - b);
        const sp = ids.map(id => ({ id: id }));
        let next = 1;
        while (ids.indexOf(next) !== -1)
            next += 1;
        nextWsId = next <= 10 ? next : 0;

        const alreadyShown = shown;
        sent = ({});
        // pictures of windows that are gone are dropped
        const kept = {};
        for (const c of real)
            if (shots[c.address])
                kept[c.address] = shots[c.address];
        shots = kept;
        spaces = sp;
        minis = byWs;
        wins = here;
        const act = here.findIndex(w => w.handle && w.handle.activated);
        selected = act;
        fading = false;
        settle.stop();
        release.stop();
        pending = "";
        pendingLate = false;
        shown = true;
        layout();
        // lift off once the first frame is up, so the flight starts from the real spots
        if (!alreadyShown)
            liftOff.restart();
        else
            spread = true;
    }

    // ---- the grid: rows of equal height, picked to show the windows as large as possible (never above 1:1) ----
    readonly property real stripH: topInset + (appMode ? 104 : 176)
    readonly property int margin: 48
    readonly property int gap: 32
    readonly property int rowGap: 80   // the app icon and the title sit under every card
    function layout() {
        const items = wins.filter(w => sent[w.addr] !== undefined ? false : true);
        const out = {};
        const n = items.length;
        const W = width - 2 * margin;
        const H = height - stripH - 172;   // room for the icon, title pill, and 64 px bottom floating toolbar
        if (n === 0 || W <= 0 || H <= 0) {
            slots = out;
            return;
        }
        const asp = items.map(w => w.rw / w.rh);
        const total = asp.reduce((a, b) => a + b, 0);
        let best = null;
        for (let r = 1; r <= n; r++) {
            const rows = [];
            let cur = [];
            let acc = 0;
            for (let i = 0; i < n; i++) {
                const left = n - i;
                const rowsLeft = r - rows.length;
                if (cur.length > 0 && rowsLeft > 1 && (acc + asp[i] / 2 > total * (rows.length + 1) / r || left < rowsLeft)) {
                    rows.push(cur);
                    cur = [];
                }
                cur.push(i);
                acc += asp[i];
            }
            rows.push(cur);
            let h = (H - rowGap * (rows.length - 1)) / rows.length;
            for (const row of rows) {
                const sum = row.reduce((a, i) => a + asp[i], 0);
                h = Math.min(h, (W - gap * (row.length - 1)) / sum);
            }
            let score = 0;
            for (let i = 0; i < n; i++) {
                const hh = Math.min(h, items[i].rh);
                score += hh * hh * asp[i];
            }
            if (!best || score > best.score * 1.0001)
                best = { rows: rows, h: h, score: score };
        }
        const h = best.h;
        const blockH = best.rows.length * h + (best.rows.length - 1) * rowGap;
        let y = stripH + (H - blockH) / 2;
        for (const row of best.rows) {
            const rowW = row.reduce((a, i) => a + asp[i] * h, 0) + gap * (row.length - 1);
            let x = margin + (W - rowW) / 2;
            for (const i of row) {
                const sw = asp[i] * h;
                const k = Math.min(1, h / items[i].rh);
                const w = items[i].rw * k;
                const hh = items[i].rh * k;
                out[items[i].addr] = { x: x + (sw - w) / 2, y: y + (h - hh) / 2, w: w, h: hh };
                x += sw + gap;
            }
            y += h + rowGap;
        }
        slots = out;
    }
    onWidthChanged: if (shown) layout()
    onHeightChanged: if (shown) layout()

    // keyboard: the nearest window in the arrow's direction
    function move(dx, dy) {
        const live = wins.map((w, i) => ({ w: w, i: i, s: slots[w.addr] })).filter(o => o.s);
        if (live.length === 0)
            return;
        const cur = live.find(o => o.i === selected);
        if (!cur) {
            selected = live[0].i;
            return;
        }
        const cx = cur.s.x + cur.s.w / 2;
        const cy = cur.s.y + cur.s.h / 2;
        let best = null;
        let bestD = 1e12;
        for (const o of live) {
            if (o.i === cur.i)
                continue;
            const ox = o.s.x + o.s.w / 2 - cx;
            const oy = o.s.y + o.s.h / 2 - cy;
            const along = ox * dx + oy * dy;
            if (along <= 1)
                continue;
            const d = along + 2 * Math.abs(ox * dy + oy * dx);
            if (d < bestD) {
                bestD = d;
                best = o;
            }
        }
        if (best)
            selected = best.i;
    }

    Timer {
        id: liftOff
        interval: 16
        onTriggered: win.spread = true
    }
    // the flight back is done: unmap
    Timer {
        id: settle
        interval: 420
        onTriggered: {
            win.shown = false;
            win.wins = [];
            win.slots = ({});
            win.selected = -1;
            if (win.pending !== "")
                release.restart();
        }
    }

    // the wallpaper path the wallpaper picker keeps in the state dir (the lock screen reads the same file)
    property string wallpaper: ""
    FileView {
        path: Paths.state + "/current-wallpaper"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: win.wallpaper = text().trim()
    }

    // ---- window ----
    property var targetScreen: Quickshell.screens[0]
    screen: targetScreen
    WlrLayershell.namespace: "quickshell:mission"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: shown && spread ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    visible: shown

    Item {
        id: stage
        anchors.fill: parent
        focus: win.shown
        opacity: win.fading && !win.spread ? 0 : 1
        Behavior on opacity { Fade {} }

        Keys.onPressed: event => {
            const shift = !!(event.modifiers & Qt.ShiftModifier);
            if (event.key === Qt.Key_Escape)
                win.close();
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
                win.selWin ? win.choose(win.selected) : win.close();
            else if ((event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) && win.selWin)
                win.closeCard(win.selected);
            else if (shift && event.key === Qt.Key_Left && !win.appMode && win.selWin && win.activeWs > 1)
                win.sendTo(win.selected, win.activeWs - 1);
            else if (shift && event.key === Qt.Key_Right && !win.appMode && win.selWin && win.activeWs < 10)
                win.sendTo(win.selected, win.activeWs + 1);
            else if (event.key === Qt.Key_Left)
                win.move(-1, 0);
            else if (event.key === Qt.Key_Right)
                win.move(1, 0);
            else if (event.key === Qt.Key_Up)
                win.move(0, -1);
            else if (event.key === Qt.Key_Down)
                win.move(0, 1);
            else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9)
                win.switchTo(event.key - Qt.Key_0);
            else if (event.key === Qt.Key_0)
                win.switchTo(10);
            else
                return;
            event.accepted = true;
        }

        // ---- the backdrop: the wallpaper, blurred under a surface tint; a click on it puts everything back ----
        Item {
            anchors.fill: parent
            opacity: win.spread ? 1 : 0
            Behavior on opacity { Fade { speed: "default" } }
            visible: opacity > 0.01
            clip: true

            // with no wallpaper (or while it loads) a plain scrim
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colors.scrim, 0.7)
            }
            // the blur runs on a small picture scaled up to the screen, which keeps it cheap; it is drawn once
            Image {
                id: wallImg
                anchors.centerIn: parent
                width: 480
                height: 270
                scale: Math.max(parent.width / width, parent.height / height) * 1.08
                source: win.wallpaper !== "" ? "file://" + win.wallpaper : ""
                sourceSize: Qt.size(480, 270)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade {} }
                visible: opacity > 0.01
                layer.enabled: visible
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 48
                    saturation: 0.4
                }
            }
            Rectangle {
                anchors.fill: parent
                visible: wallImg.visible
                color: Qt.alpha(Colors.surface, 0.55)
            }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: win.close()
        }

        // ---- the workspace strip + detached New Workspace FAB (androidx HorizontalFloatingToolbarWithFabLayout) ----
        Row {
            id: stripGroup
            anchors.horizontalCenter: parent.horizontalCenter
            z: 20   // always above a dragged card so drop targets are never obscured
            spacing: 8
            readonly property bool on: win.spread && !win.appMode
            SpringValue {
                id: stripY
                target: stripGroup.on ? win.topInset + 16 : -stripGroup.height - 24
                stiffness: stripGroup.on ? 380 : 700
                ratio: stripGroup.on ? 0.8 : 0.9
            }
            y: stripY.value
            visible: !win.appMode

            Item {
                id: stripCard
                width: strip.width + 20
                height: strip.height + 20
                anchors.verticalCenter: parent.verticalCenter

                Elevation {
                    anchors.fill: parent
                    radius: Motion.shapeExtraLargeIncreased
                    level: win.nextWsId > 0 ? 1 : 2
                }
                Rectangle {
                    anchors.fill: parent
                    radius: Motion.shapeExtraLargeIncreased
                    color: Colors.surface_container
                }
                // swallows clicks between the tiles, so they don't close everything
                MouseArea { anchors.fill: parent }

                Row {
                    id: strip
                    x: 10
                    y: 10
                    spacing: 8

                    readonly property real tileH: 76
                    readonly property real tileW: Math.round(tileH * win.width / Math.max(1, win.height))

                    function wsAt(p) {
                        for (let i = 0; i < pills.count; i++) {
                            const it = pills.itemAt(i);
                            if (!it)
                                continue;
                            const q = it.mapFromItem(stage, p.x, p.y);
                            if (q.x >= -6 && q.y >= -6 && q.x <= it.width + 6 && q.y <= it.height + 6)
                                return it.modelData.id;
                        }
                        if (win.nextWsId >= 1 && newWsFabWrap.visible) {
                            const q = newWsFabWrap.mapFromItem(stage, p.x, p.y);
                            if (q.x >= -8 && q.y >= -8 && q.x <= newWsFabWrap.width + 8 && q.y <= newWsFabWrap.height + 8)
                                return win.nextWsId;
                        }
                        return -1;
                    }

                    Repeater {
                        id: pills
                        model: win.spaces
                        delegate: Item {
                            id: space
                            required property var modelData
                            required property int index
                            readonly property bool current: modelData.id === win.activeWs
                            readonly property bool target: win.dropWs === modelData.id && !current
                            readonly property bool lit: target || (current && win.dropWs < 1)
                            readonly property bool kanji: !!win.wsKanji[modelData.id - 1]
                            readonly property string labelText: kanji ? win.wsKanji[modelData.id - 1] : String(modelData.id)
                            width: strip.tileW + 12
                            height: strip.tileH + 38

                            Appear { shown: win.spread; delay: 50 + space.index * 28; lift: -8; from: 0.85; frameSpring: true }

                            SpringValue {
                                id: tileScale
                                target: space.target ? 1.07 : 1
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.002
                            }
                            scale: tileScale.value

                            SpringValue {
                                id: tileRad
                                target: space.target ? Motion.shapeExtraLarge : space.lit ? Motion.shapeLargeIncreased : Motion.shapeLarge
                                stiffness: 800
                                ratio: 0.6
                            }

                            ClippingRectangle {
                                id: tile
                                anchors.fill: parent
                                radius: Math.max(0, tileRad.value)
                                color: space.target ? Colors.primary
                                    : space.lit ? Colors.primary_container
                                    : Colors.surface_container_high
                                Behavior on color { ColorFade {} }

                                // miniature workspace preview box (concentric with the outer tile's 6 px inset)
                                ClippingRectangle {
                                    id: preview
                                    x: 6
                                    y: 6
                                    width: parent.width - 12
                                    height: strip.tileH
                                    radius: Math.max(Motion.shapeSmall, tile.radius - 6)
                                    color: space.target ? Qt.alpha(Colors.on_primary, 0.16)
                                        : space.lit ? Qt.alpha(Colors.surface, 0.28)
                                        : Colors.surface_container_highest
                                    Behavior on color { ColorFade {} }

                                    Repeater {
                                        model: win.minis[space.modelData.id] || []
                                        delegate: Rectangle {
                                            required property var modelData
                                            x: modelData.x * preview.width + 2
                                            y: modelData.y * preview.height + 2
                                            width: Math.max(10, modelData.w * preview.width - 4)
                                            height: Math.max(8, modelData.h * preview.height - 4)
                                            radius: modelData.w >= 0.9 && modelData.h >= 0.9
                                                ? Math.max(Motion.shapeExtraSmall, preview.radius - 2)
                                                : Motion.shapeExtraSmall
                                            color: space.target ? Qt.alpha(Colors.on_primary, 0.72)
                                                : space.lit ? Colors.surface_container_high
                                                : Colors.surface_bright
                                            Image {
                                                anchors.centerIn: parent
                                                width: Math.min(18, parent.width - 4, parent.height - 4)
                                                height: width
                                                sourceSize: Qt.size(36, 36)
                                                source: parent.modelData.icon || ""
                                                smooth: true
                                            }
                                            Appear { shown: true; from: 0.6; frameSpring: true }
                                        }
                                    }
                                }

                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: preview.y + preview.height + 4
                                    jp: space.kanji
                                    role: space.kanji ? "titleMedium" : "titleSmall"
                                    emphasized: space.lit
                                    color: space.target ? Colors.on_primary
                                        : space.lit ? Colors.on_primary_container
                                        : Colors.on_surface_variant
                                    text: space.labelText
                                }

                                StateLayer {
                                    hovered: tileHover.hovered && !win.dragging
                                    tint: space.target ? Colors.on_primary
                                        : space.lit ? Colors.on_primary_container
                                        : Colors.on_surface
                                }
                                HoverHandler { id: tileHover }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: win.switchTo(space.modelData.id)
                                }
                                Tooltip {
                                    hovered: tileHover.hovered && !win.dragging
                                    text: "Workspace " + space.labelText
                                    keys: space.modelData.id === 10 ? "0" : String(space.modelData.id)
                                    below: true
                                }
                            }
                        }
                    }
                }
            }

            // detached New Workspace FAB (androidx FabBaselineTokens: 56×56, shapeLarge, 8 px beside strip)
            Item {
                id: newWsFabWrap
                anchors.verticalCenter: parent.verticalCenter
                width: 56
                height: 56
                visible: win.nextWsId >= 1
                readonly property bool isTarget: win.dropWs === win.nextWsId && win.nextWsId >= 1
                SpringValue {
                    id: newFabScale
                    target: newWsFabWrap.isTarget ? 1.08 : 1
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.002
                }
                scale: newFabScale.value

                Fab {
                    id: newWsFab
                    anchors.centerIn: parent
                    size: "s"
                    role: "primary"
                    icon: "add"
                    checkedIcon: "check"
                    checked: newWsFabWrap.isTarget
                    shown: stripGroup.on && win.nextWsId >= 1
                    onClicked: win.switchTo(win.nextWsId)
                    Tooltip {
                        text: "New workspace"
                        keys: win.nextWsId === 10 ? "0" : String(win.nextWsId)
                        below: true
                    }
                }
            }
        }

        // ---- App Exposé header pill + detached All Workspaces FAB (androidx HorizontalFloatingToolbarWithFabLayout) ----
        Row {
            id: appHeaderGroup
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            readonly property bool on: win.spread && win.appMode
            SpringValue {
                id: appPillY
                target: appHeaderGroup.on ? win.topInset + 16 : -appHeaderGroup.height - 24
                stiffness: appHeaderGroup.on ? 380 : 700
                ratio: appHeaderGroup.on ? 0.8 : 0.9
            }
            y: appPillY.value
            visible: win.appMode

            Item {
                id: appPill
                anchors.verticalCenter: parent.verticalCenter
                width: 8 + appIconBadge.width + 12 + appTitleCol.implicitWidth + 24
                height: 64

                Elevation {
                    anchors.fill: parent
                    radius: height / 2
                    level: 1
                }
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: Colors.surface_container
                }
                MouseArea { anchors.fill: parent }

                ShapeBadge {
                    id: appIconBadge
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 48
                    height: 48
                    shapeRest: "cookie9"
                    calmRest: false
                    ownHover: false
                    color: Colors.primary_container
                    Image {
                        anchors.centerIn: parent
                        width: 28
                        height: 28
                        sourceSize: Qt.size(56, 56)
                        source: win.appIcon
                        smooth: true
                    }
                }
                Column {
                    id: appTitleCol
                    anchors.left: appIconBadge.right
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0
                    StyledText {
                        role: "titleMedium"
                        emphasized: true
                        preset: "editorial"
                        color: Colors.on_surface
                        text: win.appTitle
                    }
                    StyledText {
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        text: win.liveCount === 1 ? "1 window" : win.liveCount + " windows"
                    }
                }
            }

            Fab {
                anchors.verticalCenter: parent.verticalCenter
                size: "s"
                role: "secondary"
                icon: "grid_view"
                shown: appHeaderGroup.on
                onClicked: win.switchToWorkspaceOverview()
                Tooltip { text: "All workspaces"; below: true }
            }
        }

        // ---- empty workspace state ----
        Column {
            id: emptyState
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 16
            spacing: 12
            readonly property bool on: win.spread && !win.appMode && win.liveCount === 0
            SpringValue {
                id: emptyIn
                target: emptyState.on ? 1 : 0
                stiffness: emptyState.on ? 380 : 700
                ratio: emptyState.on ? 0.8 : 0.9
                epsilon: 0.002
            }
            opacity: Math.max(0, Math.min(1, emptyIn.value * 1.4))
            scale: 0.88 + 0.12 * emptyIn.value
            visible: opacity > 0.01

            ShapeBadge {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 72
                height: 72
                shapeRest: "clover4"
                calmRest: false
                ownHover: false
                color: Colors.surface_container_high
                Icon {
                    anchors.centerIn: parent
                    name: "grid_view"
                    size: 32
                    color: Colors.on_surface_variant
                }
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "titleLarge"
                emphasized: true
                preset: "editorial"
                color: Colors.on_surface
                text: "Workspace " + (win.wsKanji[win.activeWs - 1] ?? String(win.activeWs)) + " is empty"
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "bodyMedium"
                color: Colors.on_surface_variant
                text: "Switch workspace above or press 1–9"
            }
        }

        // ---- the windows ----
        Repeater {
            model: win.wins
            delegate: Item {
                id: card
                required property var modelData
                required property int index

                readonly property var slot: win.slots[modelData.addr] || null
                readonly property bool away: win.sent[modelData.addr] !== undefined
                readonly property bool isSel: win.selected === index && win.spread && !away
                property bool held: false   // being dragged
                readonly property bool hot: cardHover.hovered && win.spread && !away && !held && !win.dragging
                property point grab: Qt.point(0, 0)
                property point at: Qt.point(0, 0)

                // staggered: each card takes off a beat after the one before it; all fly back together
                property bool go: false
                Timer {
                    id: takeOff
                    interval: 16 + Math.min(card.index, 12) * 26
                    onTriggered: card.go = true
                }
                Connections {
                    target: win
                    function onSpreadChanged() {
                        if (win.spread) {
                            takeOff.restart();
                        } else {
                            takeOff.stop();
                            card.go = false;
                        }
                    }
                }
                Component.onCompleted: if (win.spread) go = true

                // the window flies between its real spot and its slot; dragged, it follows the pointer;
                // sent away, it shrinks into the pill it was dropped on
                readonly property bool inGrid: win.spread && go && !!slot
                // App Exposé: a window from another workspace waits at its slot, faded, instead of its real spot
                readonly property bool elsewhere: !modelData.onActive && !!slot
                readonly property bool loose: held || away
                property real keepW: 0
                property real keepH: 0
                // compact drag thumbnail (~220 px max side, centered on the pointer; tightens over a drop target)
                readonly property real dragScale: Math.min(0.32, 220 / Math.max(1, keepW, keepH))
                readonly property real goalX: loose ? at.x - keepW / 2 : inGrid || elsewhere ? slot.x : modelData.rx
                readonly property real goalY: loose ? at.y - keepH / 2 : inGrid || elsewhere ? slot.y : modelData.ry
                readonly property real goalW: loose ? keepW : inGrid || elsewhere ? slot.w : modelData.rw
                readonly property real goalH: loose ? keepH : inGrid || elsewhere ? slot.h : modelData.rh
                // out to the grid on the expressive spring (a little overshoot), back on the standard one
                readonly property real stiff: win.spread ? 380 : 700
                readonly property real damp: win.spread ? 0.8 : 0.9
                SpringValue { id: posX; target: card.goalX; instant: card.loose; stiffness: card.stiff; ratio: card.damp }
                SpringValue { id: posY; target: card.goalY; instant: card.loose; stiffness: card.stiff; ratio: card.damp }
                SpringValue { id: sizeW; target: card.goalW; stiffness: card.stiff; ratio: card.damp }
                SpringValue { id: sizeH; target: card.goalH; stiffness: card.stiff; ratio: card.damp }
                x: posX.value
                y: posY.value
                width: sizeW.value
                height: sizeH.value
                z: held ? 10 : isSel ? 2 : 1

                readonly property bool dimmed: win.spread && !win.dragging && win.selected >= 0 && !card.isSel && !card.away
                SpringValue {
                    id: cardScale
                    target: card.away ? 0.2
                        : card.held ? (win.dropWs >= 1 ? card.dragScale * 0.78 : card.dragScale)
                        : !card.modelData.onActive && !win.spread ? 0.85
                        : card.isSel && !win.dragging ? 1.025 : 1
                    stiffness: card.held || card.isSel ? 800 : 380
                    ratio: card.held || card.isSel ? 0.6 : 0.8
                    epsilon: 0.002
                }
                scale: cardScale.value
                opacity: away || (!modelData.onActive && !win.spread) ? 0 : card.held ? 0.85 : dimmed ? 0.62 : 1
                Behavior on opacity { Fade { speed: "default" } }
                visible: opacity > 0.01

                HoverHandler { id: cardHover }

                // resting cards sit on level 1; the chosen and the dragged one lift to level 3
                Elevation {
                    anchors.fill: frame
                    radius: frame.radius
                    level: !win.spread || card.away ? 0 : card.held || card.isSel ? 3 : 1
                }
                ClippingRectangle {
                    id: frame
                    anchors.fill: parent
                    // expressive corner morph: 20 at real spot → 16 in grid → 32 when focused
                    SpringValue {
                        id: frameRadius
                        target: !win.spread ? Motion.shapeLargeIncreased : card.isSel ? Motion.shapeExtraLargeIncreased : Motion.shapeLarge
                        stiffness: 800
                        ratio: 0.6
                    }
                    radius: Math.max(0, frameRadius.value)
                    color: Colors.surface_container_high

                    // the picture from last time, until the live one lands
                    Image {
                        id: shot
                        anchors.fill: parent
                        source: win.shots[card.modelData.addr]?.url ?? ""
                        cache: false
                        fillMode: Image.PreserveAspectCrop
                        opacity: view.hasContent ? 0 : 1
                        visible: opacity > 0 && status === Image.Ready
                        Behavior on opacity { Fade {} }
                    }
                    ScreencopyView {
                        id: view
                        anchors.fill: parent
                        captureSource: card.modelData.handle ? card.modelData.handle.wayland : null
                        live: win.shown && !card.away
                        paintCursor: false
                    }
                    Connections {
                        target: win
                        function onSnapshot() {
                            if (!view.hasContent || card.away || view.width < 2)
                                return;
                            const k = Math.min(1, 640 / view.width);
                            const addr = card.modelData.addr;
                            view.grabToImage(r => win.keepShot(addr, r), Qt.size(Math.round(view.width * k), Math.round(view.height * k)));
                        }
                    }
                    // a window with no picture at all (scrolled out of the layout without the capture-offscreen
                    // plugin, or not captured yet): its icon stands in
                    Image {
                        anchors.centerIn: parent
                        width: Math.min(64, parent.width * 0.4, parent.height * 0.4)
                        height: width
                        sourceSize: Qt.size(128, 128)
                        source: card.modelData.icon || ""
                        smooth: true
                        opacity: view.hasContent || shot.status === Image.Ready ? 0 : 1
                        visible: opacity > 0
                        Behavior on opacity { Fade {} }
                    }
                    StateLayer {
                        hovered: card.hot
                        tint: Colors.on_surface
                    }
                }

                // the app's icon on a morphing ShapeBadge over the card's bottom edge (circle → cookie9 on focus)
                Item {
                    id: appBadge
                    width: 44
                    height: 44
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height - height / 2 - 6
                    z: 1
                    SpringValue {
                        id: badgeIn
                        target: win.spread && card.go && !card.held && !card.away ? 1 : 0
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.002
                    }
                    scale: 0.4 + 0.6 * badgeIn.value
                    opacity: Math.max(0, Math.min(1, badgeIn.value * 1.6))
                    visible: opacity > 0.01

                    Elevation {
                        anchors.fill: parent
                        radius: width / 2
                        level: 2
                    }
                    ShapeBadge {
                        anchors.fill: parent
                        shapeRest: "circle"
                        shapeActive: "cookie9"
                        calmRest: false
                        ownHover: false
                        active: card.isSel
                        color: card.isSel ? Colors.primary_container : Colors.surface_container_high
                        Image {
                            anchors.centerIn: parent
                            width: 28
                            height: 28
                            sourceSize: Qt.size(56, 56)
                            source: card.modelData.icon || ""
                            smooth: true
                        }
                    }
                }

                // every card's title under it; the chosen one's turns into a primary pill
                Item {
                    id: label
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.bottom
                    anchors.topMargin: 26
                    readonly property real maxW: Math.max(140, card.width + 24)
                    // measured in the emphasized weight, so the pill keeps its width when it lights up
                    width: Math.min(measure.implicitWidth + 32, maxW)
                    height: 32
                    SpringValue {
                        id: labelIn
                        target: win.spread && card.go && !card.held && !card.away ? 1 : 0
                        stiffness: 380
                        ratio: 0.8
                        epsilon: 0.002
                    }
                    opacity: Math.max(0, Math.min(1, labelIn.value * 1.4))
                    transform: Translate { y: (1 - labelIn.value) * -8 }
                    visible: opacity > 0.01

                    StyledText {
                        id: measure
                        visible: false
                        role: "labelLarge"
                        emphasized: true
                        text: card.modelData.title
                    }
                    SpringValue {
                        id: labelPillScaleS
                        target: card.isSel && !card.held ? 1 : 0.85
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.002
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: Colors.primary_container
                        opacity: card.isSel && !card.held ? 1 : 0
                        scale: labelPillScaleS.value
                        Behavior on opacity { Fade {} }
                    }
                    StyledText {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: Text.AlignHCenter
                        role: "labelLarge"
                        emphasized: card.isSel
                        elide: Text.ElideRight
                        color: card.isSel ? Colors.on_primary_container : Colors.on_surface_variant
                        text: card.modelData.title
                    }
                }

                // App Exposé: the window's workspace, as a kanji on a shape at its corner; sunny when chosen
                SpringValue {
                    id: wsBadgeScaleS
                    target: win.spread && !card.held ? 1 : 0.4
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.002
                }
                ShapeBadge {
                    width: 32
                    height: 32
                    x: parent.width - width + 8
                    y: -8
                    z: 1
                    visible: win.appMode
                    scale: wsBadgeScaleS.value
                    opacity: win.spread && !card.held ? 1 : 0
                    Behavior on opacity { Fade {} }
                    shapeRest: "cookie9"
                    shapeActive: "sunny"
                    active: card.isSel
                    color: card.isSel ? Colors.primary : Colors.surface_container_highest
                    StyledText {
                        id: wsText
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -1
                        text: win.wsKanji[card.modelData.ws - 1] ?? String(card.modelData.ws)
                        jp: true
                        role: wsText.text.length > 1 ? "labelSmall" : "titleSmall"
                        emphasized: true
                        color: card.isSel ? Colors.on_primary : Colors.on_surface
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: win.spread && !card.away
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    property point press: Qt.point(0, 0)
                    onEntered: if (!win.dragging) win.selected = card.index
                    onPressed: mouse => {
                        press = mapToItem(stage, mouse.x, mouse.y);
                        card.grab = Qt.point(mouse.x / width, mouse.y / height);
                        card.at = press;
                        card.keepW = card.width;
                        card.keepH = card.height;
                    }
                    onPositionChanged: mouse => {
                        if (!pressed || !(pressedButtons & Qt.LeftButton))
                            return;
                        const p = mapToItem(stage, mouse.x, mouse.y);
                        if (!card.held && Math.hypot(p.x - press.x, p.y - press.y) > 8) {
                            card.held = true;
                            win.dragging = true;
                        }
                        if (card.held) {
                            card.at = p;
                            win.dropWs = strip.wsAt(p);
                        }
                    }
                    onReleased: mouse => {
                        if (mouse.button === Qt.MiddleButton) {
                            win.closeCard(card.index);
                            return;
                        }
                        if (card.held) {
                            const ws = win.dropWs;
                            card.held = false;
                            win.dragging = false;
                            win.dropWs = -1;
                            if (ws >= 1 && ws !== card.modelData.ws)
                                win.sendTo(card.index, ws);
                            return;
                        }
                        win.choose(card.index);
                    }
                }
            }
        }

        // ---- bottom contextual FloatingToolbar + detached Focus FAB (androidx FloatingToolbarTokens) ----
        Row {
            id: bottomDock
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 16
            spacing: focusFabW.value > 1 ? 8 : 0

            Toolbar {
                id: bottomBar
                anchors.verticalCenter: parent.verticalCenter
                shown: win.spread
                withFab: win.selWin !== null
                elevation: win.selWin !== null ? 1 : 2

                IconButton {
                    visible: !win.appMode && win.selWin !== null
                    icon: "chevron_left"
                    size: "s"
                    enabled: win.activeWs > 1
                    onClicked: win.sendTo(win.selected, win.activeWs - 1)
                    Tooltip { text: "Move to previous workspace"; keys: "Shift+←" }
                }
                IconButton {
                    visible: !win.appMode && win.selWin !== null
                    icon: "chevron_right"
                    size: "s"
                    enabled: win.activeWs < 10
                    onClicked: win.sendTo(win.selected, win.activeWs + 1)
                    Tooltip { text: "Move to next workspace"; keys: "Shift+→" }
                }
                IconButton {
                    visible: win.selWin !== null
                    icon: "close"
                    size: "s"
                    style: "tonal"
                    enabled: !!win.selWin && !!win.selWin.handle
                    color: enabled ? Colors.error_container : Qt.alpha(Colors.on_surface, Motion.disabledContainer)
                    contentColor: enabled ? Colors.on_error_container : Qt.alpha(Colors.on_surface, Motion.disabledContent)
                    onClicked: win.closeCard(win.selected)
                    Tooltip { text: "Close window"; keys: "Del" }
                }
                Item {
                    width: 8
                    height: 1
                    visible: win.selWin !== null
                }
                IconButton {
                    icon: "close_fullscreen"
                    size: "s"
                    onClicked: win.close()
                    Tooltip { text: "Dismiss"; keys: "Esc" }
                }
            }

            // smoothly collapses its layout width so the toolbar re-centers without jumping
            Item {
                id: focusFabSlot
                anchors.verticalCenter: parent.verticalCenter
                SpringValue {
                    id: focusFabW
                    target: win.spread && win.selWin !== null ? 56 : 0
                    stiffness: win.selWin !== null ? 420 : 900
                    ratio: win.selWin !== null ? 0.75 : 1
                    epsilon: 0.5
                    Component.onCompleted: value = target
                }
                width: Math.max(0, focusFabW.value)
                height: 56

                Fab {
                    id: focusFab
                    anchors.centerIn: parent
                    size: "s"
                    role: "primary"
                    icon: "open_in_new"
                    shown: win.spread && win.selWin !== null
                    onClicked: win.choose(win.selected)
                    Tooltip { text: "Focus window"; keys: "↵" }
                }
            }
        }
    }
}
