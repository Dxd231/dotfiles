pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs

// Per-workspace switch between a floating desktop (default) and the scrolling tiling layout. Leaving tiling
// remembers each window's column order and width so tiling comes back the way it was left; entering desktop
// stacks the workspace's windows in a centred cascade. A window that moves to a workspace takes on that
// workspace's mode. Modes are kept per workspace number across sessions; snapshots are keyed by window
// address, so they only live as long as the Hyprland session.
Singleton {
    id: desktop

    // ws id (as a string) -> "tiling"; a workspace that isn't listed floats (desktop mode is the default)
    property var modes: ({})
    readonly property int focusedWs: Hyprland.focusedWorkspace?.id ?? -1
    function isDesktop(ws) { return modes[String(ws)] !== "tiling"; }
    // the focused workspace's mode: the dock and SUPER+F follow it
    readonly property bool active: isDesktop(focusedWs)
    readonly property string mode: active ? "desktop" : "tiling"
    // addr -> { ws, col, frac, floating, at, size } for the tiled layout
    property var tiling: ({})
    // addr -> true for windows the shell floated (cascade, placement, fill, tile, session restore)
    property var ours: ({})
    // addr -> true for windows Hyprland floated on its own (dialogs, window rules) or the user explicitly
    // floated on a tiling workspace; these stay floating when switching to or moving onto a tiling workspace
    property var nativeFloat: ({})
    function _own(addr, on) {
        const key = _norm(addr);
        if (!!ours[key] === on)
            return;
        const next = Object.assign({}, ours);
        if (on)
            next[key] = true;
        else
            delete next[key];
        ours = next;
    }
    function _native(addr, on) {
        const key = _norm(addr);
        if (!!nativeFloat[key] === on)
            return;
        const next = Object.assign({}, nativeFloat);
        if (on)
            next[key] = true;
        else
            delete next[key];
        nativeFloat = next;
    }
    // called by Session when it restores a floating window onto a desktop workspace so adoptProc does not
    // mistake it for a Hyprland-floated dialog/rule
    function own(addr) {
        _own(addr, true);
        _native(addr, false);
        _save();
    }
    // addr -> time until which its workspace moves are the shell's own (parking, restore) and not adopted
    property var _quiet: ({})
    function _hush(addr) { _quiet[_norm(addr)] = Date.now() + 600; }
    property bool busy: false
    // the shell's snackbar (set from shell.qml): says which mode just came on
    property var toast: null
    readonly property string instance: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || ""

    function _sel(addr) { return 'window = "address:' + addr + '"'; }
    // Hyprland.dispatch opens a socket per call and the calls can land out of order, which mis-applies
    // settiled / focus / colresize. Commands queue here and go out as one ordered `hyprctl --batch`.
    property var _queue: []
    function _d(code) { _queue.push(code); }
    function _flush() {
        if (_queue.length === 0)
            return;
        const cmds = _queue.map(c => "dispatch " + c).join(" ; ");
        _queue = [];
        Quickshell.execDetached(["/usr/bin/hyprctl", "--batch", cmds]);
    }

    // windows that belong to the layout: mapped, on a numbered workspace, not pinned overlays
    function _windows() {
        const out = [];
        for (const t of Hyprland.toplevels.values) {
            const o = t.lastIpcObject || {};
            const ws = o.workspace ? o.workspace.id : -1;
            if (!o.mapped || !o.address || ws < 1 || o.pinned)
                continue;
            out.push(o);
        }
        return out;
    }

    function _monitor(o) {
        for (const m of Hyprland.monitors.values) {
            const mo = m.lastIpcObject || {};
            if (mo.id === o.monitor)
                return mo;
        }
        return { x: 0, y: 0, width: 1920, height: 1080, reserved: [0, 0, 0, 0], scale: 1 };
    }

    // ---- minimize ----
    // addr -> { ws, floating, at, size, t } of windows parked on special:min. A window that sits there with
    // no record (moved by hand, record lost) still counts as minimized and restores to the active workspace.
    property var minimized: ({})
    readonly property string parking: "special:min"
    function isMinimized(addr) { return minimized[_norm(addr)] !== undefined || _parked(addr) !== null; }
    // when it was minimized (0 for a window with no record), so the dock can bring back the latest
    function minimizedAt(addr) { const m = minimized[_norm(addr)]; return m ? (m.t || 0) : 0; }
    // the workspace a minimized window came from, or -1 when unknown
    function minimizedFrom(addr) { const m = minimized[_norm(addr)]; return m ? m.ws : -1; }
    // the toplevel of a window sitting on the parking workspace, else null
    function _parked(addr) {
        const key = _norm(addr);
        for (const t of Hyprland.toplevels.values) {
            if (_norm(t.address) === key)
                return (t.workspace && t.workspace.name === parking) ? t : null;
        }
        return null;
    }
    function _forget(addr) {
        const key = _norm(addr);
        if (minimized[key] === undefined)
            return;
        const next = Object.assign({}, minimized);
        delete next[key];
        minimized = next;
        _save();
    }
    function _norm(addr) {
        const a = String(addr || "");
        return a.startsWith("0x") ? a : "0x" + a;
    }

    // the ipc object of a window by address, or of the focused window when there is none
    function _find(addr) {
        if (!addr)
            return Hyprland.activeToplevel ? Hyprland.activeToplevel.lastIpcObject : null;
        const key = _norm(addr);
        for (const t of Hyprland.toplevels.values)
            if (t.lastIpcObject && t.lastIpcObject.address === key)
                return t.lastIpcObject;
        return null;
    }
    // a window the park/tile actions may touch
    function _movable(o) {
        return !!o && !!o.address && !!o.workspace && o.workspace.id >= 1 && !o.pinned && !isMinimized(o.address);
    }

    // no address minimizes the focused window
    function minimize(addr) {
        const o = _find(addr);
        if (!_movable(o))
            return;
        _park([o], "");
        _flush();
    }

    // Parks windows on special:min. A `group` ("hide:<class>" for a hidden app, "desktop" for show desktop)
    // ties them together: restoring any one of them brings the whole group back. Tiled windows keep their
    // column width so they come back as wide as they were.
    function _park(list, group) {
        const next = Object.assign({}, minimized);
        const now = Date.now();
        for (const o of list) {
            const rec = { ws: o.workspace.id, floating: !!o.floating, at: o.at, size: o.size, t: now };
            if (!o.floating)
                rec.frac = _colFrac(o, _monitor(o));
            if (group)
                rec.group = group;
            next[o.address] = rec;
            _hush(o.address);
            _d('hl.dsp.window.move({ workspace = "' + parking + '", follow = false, ' + _sel(o.address) + ' })');
        }
        minimized = next;
        _save();
    }

    function restore(addr, focus) {
        const key = _norm(addr);
        const m = minimized[key];
        if (!m) {
            // parked with no record: bring it to the workspace in front of the user
            const ws = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1;
            if (!_parked(key) || ws < 1)
                return;
            _d('hl.dsp.window.move({ workspace = ' + ws + ', follow = false, ' + _sel(key) + ' })');
            if (focus !== false)
                _d('hl.dsp.focus({ ' + _sel(key) + ' })');
            _flush();
            return;
        }
        const addrs = m.group ? Object.keys(minimized).filter(a => minimized[a].group === m.group) : [key];
        _restoreMany(addrs, focus === false ? "" : key);
    }

    // Back to their workspaces from left to right, so a tiling workspace gets its columns back in order.
    // A window takes on its workspace's mode as it is now: a tiled one coming back to a desktop workspace is
    // floated and placed, one the shell floated coming back to a tiling workspace tiles again.
    // colresize acts on the focused window, so tiled widths only come back when focus may move (focusAddr set);
    // focusAddr can also be a window outside the set (show desktop ends because another window was focused).
    function _restoreMany(addrs, focusAddr) {
        const recs = addrs.map(a => ({ a: a, m: minimized[a] })).filter(r => r.m)
            .sort((p, q) => p.m.ws - q.m.ws || p.m.at[0] - q.m.at[0]);
        if (recs.length === 0)
            return;
        const next = Object.assign({}, minimized);
        for (const r of recs) {
            delete next[r.a];
            const sel = _sel(r.a);
            const onDesktop = isDesktop(r.m.ws);
            r.tile = !onDesktop && (!r.m.floating || !nativeFloat[r.a]);
            _hush(r.a);
            _d('hl.dsp.window.move({ workspace = ' + r.m.ws + ', follow = false, ' + sel + ' })');
            if (r.m.floating && r.tile) {
                _d('hl.dsp.window.float({ action = "disable", ' + sel + ' })');
                _own(r.a, false);
                _native(r.a, false);
            } else if (r.m.floating) {
                _d('hl.dsp.window.resize({ x = ' + r.m.size[0] + ', y = ' + r.m.size[1] + ', exact = true, ' + sel + ' })');
                _d('hl.dsp.window.move({ x = ' + r.m.at[0] + ', y = ' + r.m.at[1] + ', exact = true, ' + sel + ' })');
            } else if (onDesktop) {
                _adoptLater(r.a);
            }
        }
        if (focusAddr !== "") {
            for (const r of recs) {
                if (!r.tile || !(r.m.frac > 0))
                    continue;
                _d('hl.dsp.focus({ ' + _sel(r.a) + ' })');
                _d('hl.dsp.layout("colresize ' + r.m.frac.toFixed(4) + '")');
            }
            const f = minimized[focusAddr];
            if (f)
                _d('hl.dsp.focus({ workspace = ' + f.ws + ' })');
            _d('hl.dsp.focus({ ' + _sel(focusAddr) + ' })');
        }
        minimized = next;
        _flush();
        _save();
    }

    // ---- hide (macOS Cmd+H) ----
    // An app's windows on every workspace park together; its dock icon or the switcher brings them all back.
    function hideApp(addr) {
        const o = _find(addr);
        if (!_movable(o) || !o.class)
            return;
        _park(_windows().filter(w => w.class === o.class && _movable(w)), "hide:" + o.class);
        _flush();
    }
    // every other app on the focused window's workspace, each as its own group
    function hideOthers() {
        const o = _find("");
        if (!_movable(o))
            return;
        const byApp = {};
        for (const w of _windows())
            if (w.workspace.id === o.workspace.id && w.class !== o.class && _movable(w))
                (byApp[w.class] = byApp[w.class] || []).push(w);
        for (const c in byApp)
            _park(byApp[c], "hide:" + c);
        _flush();
    }
    function isHidden(addr) {
        const m = minimized[_norm(addr)];
        return !!m && String(m.group || "").startsWith("hide:");
    }

    // ---- show desktop ----
    // Every window on the focused workspace parks as one group. The same key, or focusing any window (a dock
    // click, a newly opened window), brings them back.
    readonly property bool desktopShown: {
        for (const a in minimized)
            if (minimized[a].group === "desktop")
                return true;
        return false;
    }
    property string _desktopFocus: ""
    function showDesktop() {
        if (desktopShown) {
            const back = _desktopFocus !== "" && minimized[_desktopFocus] ? _desktopFocus : "";
            _restoreMany(Object.keys(minimized).filter(a => minimized[a].group === "desktop"), back);
            return;
        }
        const ws = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1;
        const list = _windows().filter(w => w.workspace.id === ws && _movable(w));
        if (list.length === 0)
            return;
        const f = _find("");
        _desktopFocus = f && f.address ? f.address : "";
        _park(list, "desktop");
        _flush();
        // the parking moves focus around for a moment; only a focus after that ends it
        desktopGuard.restart();
    }
    Timer {
        id: desktopGuard
        interval: 500
    }

    // ---- shake (Windows Aero Shake) ----
    // Shaking a dragged floating window parks every other window on its workspace as one group; shaking
    // again brings them back. A shake is shakeFlips direction changes, each leg over shakeLeg px, inside
    // shakeMs of cursor x (fed by the drag poll).
    readonly property int shakeFlips: 3
    readonly property int shakeLeg: 40
    readonly property int shakeMs: 700
    property var _shakeXs: []
    property real _shakeAt: 0
    function _shake(x) {
        const now = Date.now();
        const xs = _shakeXs;
        xs.push({ t: now, x: x });
        while (xs.length > 0 && now - xs[0].t > shakeMs)
            xs.shift();
        // one shake per gesture: keep shaking and nothing toggles back for a second
        if (now - _shakeAt < 1000)
            return;
        let dir = 0, ext = xs[0].x, flips = 0;
        for (const p of xs) {
            if (dir === 0) {
                if (Math.abs(p.x - ext) > shakeLeg) {
                    dir = p.x > ext ? 1 : -1;
                    ext = p.x;
                }
            } else if (dir * (p.x - ext) > 0) {
                ext = p.x;
            } else if (Math.abs(p.x - ext) > shakeLeg) {
                dir = -dir;
                ext = p.x;
                flips++;
            }
        }
        if (flips < shakeFlips)
            return;
        _shakeAt = now;
        xs.length = 0;
        const shaken = Object.keys(minimized).filter(a => minimized[a].group === "shake");
        if (shaken.length > 0) {
            // focus ends on the held window; passing it lets tiled windows get their widths back
            _restoreMany(shaken, dragAddr);
            return;
        }
        const o = _find(dragAddr);
        if (!o || !o.workspace)
            return;
        const others = _windows().filter(w => w.workspace.id === o.workspace.id && w.address !== o.address && _movable(w));
        if (others.length === 0)
            return;
        _park(others, "shake");
        _flush();
    }

    function restoreAll() {
        const addrs = Object.keys(minimized);
        for (const t of Hyprland.toplevels.values) {
            const a = t.address ? _norm(t.address) : "";
            if (a && t.workspace && t.workspace.name === parking && addrs.indexOf(a) === -1)
                addrs.push(a);
        }
        for (const addr of addrs)
            restore(addr, false);
    }

    // records of windows that closed while the shell was down are dropped once the toplevels are in
    Timer {
        interval: 3000
        running: true
        onTriggered: {
            const live = new Set();
            for (const t of Hyprland.toplevels.values)
                if (t.address)
                    live.add(desktop._norm(t.address));
            if (live.size === 0)
                return;
            let changed = false;
            const deadOurs = Object.keys(desktop.ours).filter(a => !live.has(a));
            for (const a of deadOurs) {
                desktop._own(a, false);
                changed = true;
            }
            const deadNative = Object.keys(desktop.nativeFloat).filter(a => !live.has(a));
            for (const a of deadNative) {
                desktop._native(a, false);
                changed = true;
            }
            const deadFilled = Object.keys(desktop.filled).filter(a => !live.has(a));
            for (const a of deadFilled) {
                desktop._unfill(a);
                changed = true;
            }
            const next = {};
            for (const a of Object.keys(desktop.minimized)) {
                if (live.has(a))
                    next[a] = desktop.minimized[a];
                else
                    changed = true;
            }
            if (changed) {
                desktop.minimized = next;
                desktop._save();
            }
        }
    }

    function toggle() { set(active ? "tiling" : "desktop"); }

    // the focused workspace switches; the others keep their modes
    function set(next) {
        const ws = focusedWs;
        if (busy || ws < 1 || next === modeOf(ws) || (next !== "tiling" && next !== "desktop"))
            return;
        busy = true;
        // its minimized windows rejoin it first, so the snapshot sees them
        _restoreMany(Object.keys(minimized).filter(a => minimized[a].ws === ws), "");
        Hyprland.refreshToplevels();
        Hyprland.refreshMonitors();
        // toplevel data lands a beat after the refresh
        switchDelay.target = next;
        switchDelay.ws = ws;
        switchDelay.restart();
    }
    function modeOf(ws) { return isDesktop(ws) ? "desktop" : "tiling"; }
    Timer {
        id: switchDelay
        property string target: "tiling"
        property int ws: -1
        interval: 250
        onTriggered: {
            if (target === "desktop")
                desktop._toDesktop(ws);
            else
                desktop._toTiling(ws);
            const next = Object.assign({}, desktop.modes);
            if (target === "tiling")
                next[String(ws)] = "tiling";
            else
                delete next[String(ws)];
            desktop.modes = next;
            desktop._save();
            if (desktop.toast)
                desktop.toast.showToast("Workspace " + ws + " · " + (target === "desktop" ? "Desktop mode" : "Tiling mode"));
            desktop.busy = false;
        }
    }

    // ---- tiling -> desktop ----
    function _toDesktop(ws) {
        const wins = _windows().filter(o => o.workspace.id === ws);
        // the workspace's tiled layout: columns left to right, stacked windows top to bottom
        const snap = {};
        for (const a in tiling)
            if (tiling[a].ws !== ws)
                snap[a] = tiling[a];
        wins.filter(o => !o.floating).sort((a, b) => a.at[0] - b.at[0] || a.at[1] - b.at[1]).forEach((o, i) => {
            snap[o.address] = { ws: ws, col: i, frac: _colFrac(o, _monitor(o)) };
        });
        for (const o of wins.filter(o => o.floating))
            snap[o.address] = { ws: ws, floating: true, at: o.at, size: o.size };
        tiling = snap;

        // Every tiled window lands in a centred cascade, in column order. Their tiled spots can be far off-screen
        // on a scrolled workspace. Windows that already float stay put unless less than half of them is on screen.
        let n = 0;
        const list = wins.filter(o => !o.floating || _mostlyHidden(o))
            .sort((a, b) => (snap[a.address].col ?? 1e9) - (snap[b.address].col ?? 1e9));
        for (const o of list) {
            const sel = _sel(o.address);
            const g = _cascade(o, n++);
            if (!o.floating) {
                _d('hl.dsp.window.float({ action = "enable", ' + sel + ' })');
                _own(o.address, true);
            }
            _d('hl.dsp.window.resize({ x = ' + g.size[0] + ', y = ' + g.size[1] + ', exact = true, ' + sel + ' })');
            _d('hl.dsp.window.move({ x = ' + g.at[0] + ', y = ' + g.at[1] + ', exact = true, ' + sel + ' })');
        }
        _flush();
    }
    // less than half of the window on its monitor's usable area
    function _mostlyHidden(o) {
        const a = _workArea(_monitor(o));
        const w = Math.max(0, Math.min(o.at[0] + o.size[0], a.x + a.w) - Math.max(o.at[0], a.x));
        const h = Math.max(0, Math.min(o.at[1] + o.size[1], a.y + a.h) - Math.max(o.at[1], a.y));
        return w * h < 0.5 * o.size[0] * o.size[1];
    }

    // The column width colresize would take back for a tiled window. Fractions are of the monitor minus
    // the side reserves and outer gaps, and the window sits gaps_in inside its column on each side, so
    // width / monitor (what this used to save) shrank the columns on every round trip.
    // Anything close to a preset (the default or an explicit width) snaps to it exactly.
    property real columnWidth: 0.6
    property int gapsIn: 8
    readonly property var columnPresets: [columnWidth, 1 / 3, 0.5, 2 / 3, 1]
    function _colFrac(o, mon) {
        const r = mon.reserved || [0, 0, 0, 0];
        const usable = mon.width / (mon.scale || 1) - r[0] - r[2] - 2 * baseGap;
        const f = (o.size[0] + 2 * gapsIn) / Math.max(1, usable);
        for (const p of columnPresets)
            if (Math.abs(f - p) < 0.015)
                return p;
        return Math.max(0.1, Math.min(1, f));
    }
    // the layout's own numbers, read once at start
    Process {
        running: true
        command: ["/bin/sh", "-c", "/usr/bin/hyprctl -j getoption scrolling:column_width; /usr/bin/hyprctl -j getoption general:gaps_in"]
        stdout: StdioCollector {
            onStreamFinished: {
                const cw = /"float":\s*([\d.]+)/.exec(text);
                if (cw)
                    desktop.columnWidth = Number(cw[1]);
                const gi = /"css":\s*"(\d+)/.exec(text);
                if (gi)
                    desktop.gapsIn = Number(gi[1]);
            }
        }
    }

    // a window-sized spot near the middle of the usable area, each next one a step down and right
    function _cascade(o, n) {
        const mon = _monitor(o);
        const r = (mon.reserved || [0, 0, 0, 0]).slice();
        r[1] = Math.max(r[1], barReserve);
        r[3] = Math.max(r[3], dockReserve);
        const sc = mon.scale || 1;
        const w = Math.round((mon.width / sc - r[0] - r[2]) * 0.6);
        const h = Math.round((mon.height / sc - r[1] - r[3]) * 0.7);
        const step = 40 * (n % 8);
        const top = mon.y + r[1] + baseGap;
        return {
            size: [w, h],
            at: [mon.x + r[0] + Math.round(((mon.width / sc - r[0] - r[2]) - w) / 2) + step - 140,
                 Math.max(top, mon.y + r[1] + Math.round(((mon.height / sc - r[1] - r[3]) - h) / 2) + step - 140)]
        };
    }

    // ---- desktop -> tiling ----
    function _toTiling(ws) {
        const wins = _windows().filter(o => o.workspace.id === ws);

        // windows from the snapshot go back in column order, anything new (opened or moved here in desktop mode)
        // after; floating ones from before and the ones Hyprland floated itself stay floating
        const known = wins.filter(o => tiling[o.address] !== undefined);
        const fresh = wins.filter(o => tiling[o.address] === undefined);
        known.sort((a, b) => (tiling[a.address].col ?? 0) - (tiling[b.address].col ?? 0));
        // colresize acts on the focused window: note which one it was so it can be put back. All of them are on
        // the focused workspace, so focusing them never switches workspace.
        const homeWin = Hyprland.activeToplevel && Hyprland.activeToplevel.lastIpcObject
            ? Hyprland.activeToplevel.lastIpcObject.address : "";
        for (const o of known.concat(fresh)) {
            const t = tiling[o.address];
            if (t ? t.floating : (o.floating && !!nativeFloat[o.address]))
                continue;
            const sel = _sel(o.address);
            if (o.floating)
                _d('hl.dsp.window.float({ action = "disable", ' + sel + ' })');
            _own(o.address, false);
            _native(o.address, false);
            _unfill(o.address);
            _unsnap(o.address);
            // a window opened in desktop mode gets the layout's default width rather than its floating one
            const frac = t && t.frac > 0 ? t.frac : columnWidth;
            _d('hl.dsp.focus({ ' + sel + ' })');
            _d('hl.dsp.layout("colresize ' + frac.toFixed(4) + '")');
        }
        if (homeWin)
            _d('hl.dsp.focus({ ' + _sel(homeWin) + ' })');
        // the snapshot is used up
        const snap = {};
        for (const a in tiling)
            if (tiling[a].ws !== ws)
                snap[a] = tiling[a];
        tiling = snap;
        _flush();
    }

    // windows opened in desktop mode float, like a traditional desktop
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded") {
                desktop._tellHyprland();
                return;
            }
            if (event.name === "closewindow") {
                desktop._unfill("0x" + String(event.data));
                desktop._unsnap("0x" + String(event.data));
                desktop._forget("0x" + String(event.data));
                desktop._own("0x" + String(event.data), false);
                desktop._native("0x" + String(event.data), false);
                return;
            }
            if (event.name === "activewindowv2") {
                const a = String(event.data);
                if (desktop.desktopShown && !desktopGuard.running && a !== "" && a !== ","
                        && !desktop.isMinimized("0x" + a))
                    desktop._restoreMany(Object.keys(desktop.minimized).filter(k => desktop.minimized[k].group === "desktop"), "0x" + a);
                return;
            }
            // a minimized window taken off the parking workspace some other way is no longer minimized; one the
            // user moved to another workspace takes on that workspace's mode
            if (event.name === "movewindowv2") {
                const f = String(event.data).split(",");
                if (f.length < 3)
                    return;
                const addr = "0x" + f[0];
                if (f.slice(2).join(",") !== desktop.parking)
                    desktop._forget(addr);
                const quiet = desktop._quiet[addr];
                if (quiet !== undefined) {
                    delete desktop._quiet[addr];
                    if (quiet > Date.now())
                        return;
                }
                if (Number(f[1]) >= 1 && !desktop.busy)
                    desktop._adoptLater(addr, false);
                return;
            }
            if (desktop.busy || event.name !== "openwindow")
                return;
            desktop._adoptLater("0x" + String(event.data).split(",")[0], true);
        }
    }

    // ---- adopting a workspace's mode ----
    // Windows that open on or move to a workspace queue here. On a desktop workspace a tiled one is floated and
    // lands in the middle of the usable area, like macOS, no bigger than 70% × 80% of it; while another floating
    // window already sits on that spot it steps down and right. On a tiling workspace one not natively floated
    // tiles again. Windows Hyprland floats on its own (dialogs, rules) are noted on open and keep Hyprland's
    // placement, which already centres them on their parent. Stage 0 reads the windows as they are, stage 1 the
    // floating sizes.
    property var _pending: ({})
    function _adoptLater(addr, opened) {
        const key = _norm(addr);
        _pending[key] = !!_pending[key] || !!opened;
        adoptDelay.restart();
    }
    Timer {
        id: adoptDelay
        interval: 120
        onTriggered: {
            if (adoptProc.running || adoptAgain.running) {
                restart();
                return;
            }
            adoptProc.opened = desktop._pending;
            adoptProc.addrs = Object.keys(desktop._pending);
            desktop._pending = {};
            adoptProc.stage = 0;
            adoptProc.running = true;
        }
    }
    Process {
        id: adoptProc
        property var addrs: []
        property var opened: ({})
        property int stage: 0
        command: ["/usr/bin/hyprctl", "-j", "clients"]
        stdout: StdioCollector {
            onStreamFinished: {
                let clients = [];
                try {
                    clients = JSON.parse(text);
                } catch (e) {
                    return;
                }
                const list = adoptProc.addrs.map(a => clients.find(c => c.address === a))
                    .filter(o => o && o.mapped && !o.pinned && !o.fullscreen && o.workspace && o.workspace.id >= 1);
                if (adoptProc.stage === 1) {
                    for (const o of list)
                        desktop._place(o, clients);
                    return;
                }
                const toPlace = [];
                for (const o of list) {
                    const sel = desktop._sel(o.address);
                    const isOpen = !!adoptProc.opened[o.address];
                    if (desktop.isDesktop(o.workspace.id)) {
                        if (!o.floating) {
                            desktop._d('hl.dsp.window.float({ action = "enable", ' + sel + ' })');
                            desktop._own(o.address, true);
                            desktop._native(o.address, false);
                            toPlace.push(o.address);
                        } else if (isOpen && !desktop.ours[o.address]) {
                            desktop._native(o.address, true);
                        }
                    } else if (o.floating) {
                        if (isOpen && !desktop.ours[o.address]) {
                            desktop._native(o.address, true);
                        } else if (!desktop.nativeFloat[o.address]) {
                            desktop._d('hl.dsp.window.float({ action = "disable", ' + sel + ' })');
                            desktop._own(o.address, false);
                            desktop._unfill(o.address);
                            desktop._unsnap(o.address);
                        }
                    }
                }
                desktop._flush();
                desktop._save();
                if (toPlace.length === 0)
                    return;
                adoptProc.addrs = toPlace;
                adoptProc.stage = 1;
                // the process may not have exited yet, and the float needs a beat to land
                adoptAgain.restart();
            }
        }
    }
    Timer {
        id: adoptAgain
        interval: 80
        onTriggered: {
            if (adoptProc.running)
                restart();
            else
                adoptProc.running = true;
        }
    }
    readonly property int cascadeStep: 32
    function _place(o, clients) {
        const addr = o.address;
        if (!o.floating || o.fullscreen || o.pinned || !o.workspace || o.workspace.id < 1)
            return;
        const a = _workArea(_monitor(o));
        const w = Math.round(Math.min(o.size[0], a.w * 0.7)), h = Math.round(Math.min(o.size[1], a.h * 0.8));
        const others = clients.filter(c => c.address !== addr && c.floating && c.mapped && !c.hidden
            && c.workspace && c.workspace.id === o.workspace.id);
        let x = Math.round(a.x + (a.w - w) / 2), y = Math.round(a.y + (a.h - h) / 2);
        for (let i = 0; i < 10; i++) {
            if (!others.some(c => Math.abs(c.at[0] - x) < 24 && Math.abs(c.at[1] - y) < 24))
                break;
            x = Math.min(x + cascadeStep, Math.round(a.x + a.w - w));
            y = Math.min(y + cascadeStep, Math.round(a.y + a.h - h));
        }
        const sel = _sel(addr);
        if (w !== o.size[0] || h !== o.size[1])
            _d('hl.dsp.window.resize({ x = ' + w + ', y = ' + h + ', exact = true, ' + sel + ' })');
        _d('hl.dsp.window.move({ x = ' + x + ', y = ' + y + ', exact = true, ' + sel + ' })');
        _flush();
        // the next window placed from the same read steps off this one
        o.at = [x, y];
    }

    // ---- fill (macOS-style zoom) ----
    // In desktop mode a window can fill the usable area: the screen minus the bar and the pinned dock (their
    // exclusive zones are the monitor's reserved area) and the outer gap. A second fill puts it back.
    // addr -> { at, size } from before the fill
    property var filled: ({})
    function isFilled(addr) { return filled[_norm(addr)] !== undefined; }

    // The pinned dock's bottom strip (set by AppDock) and pinned top bar's strip (set by Bar). Neither claims
    // an exclusive zone, since that would push the desktop widgets out too, so windows are kept clear of them
    // here: floating ones by the work area below, tiled ones by matching outer gaps.
    property real dockReserve: 0
    property real barReserve: 0
    readonly property int baseGap: 16
    onDockReserveChanged: Qt.callLater(_tellHyprland)
    onBarReserveChanged: Qt.callLater(_tellHyprland)

    // { x, y, w, h } of a monitor's usable area in layout coordinates
    function _workArea(mo) {
        const sc = mo.scale || 1;
        const r = mo.reserved || [0, 0, 0, 0];
        const g = snapGap;
        const top = Math.max(r[1], barReserve);
        const bottom = Math.max(r[3], dockReserve);
        return { x: mo.x + r[0] + g, y: mo.y + top + g,
                 w: mo.width / sc - r[0] - r[2] - 2 * g, h: mo.height / sc - top - bottom - 2 * g };
    }

    // no address fills the focused window; in tiling mode it is plain fullscreen
    function fill(addr) {
        if (!active) {
            _d('hl.dsp.window.fullscreen({ mode = "fullscreen" })');
            _flush();
            return;
        }
        let o = null;
        if (addr) {
            const key = _norm(addr);
            for (const t of Hyprland.toplevels.values)
                if (t.lastIpcObject && t.lastIpcObject.address === key)
                    o = t.lastIpcObject;
        } else if (Hyprland.activeToplevel) {
            o = Hyprland.activeToplevel.lastIpcObject;
        }
        if (!o || !o.address || !o.workspace || o.workspace.id < 1 || o.pinned)
            return;
        const sel = _sel(o.address);
        const next = Object.assign({}, filled);
        if (o.fullscreen)
            _d('hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset", ' + sel + ' })');
        if (!o.floating) {
            _d('hl.dsp.window.float({ action = "enable", ' + sel + ' })');
            _own(o.address, true);
        }
        const back = filled[o.address];
        if (back) {
            delete next[o.address];
            _d('hl.dsp.window.resize({ x = ' + back.size[0] + ', y = ' + back.size[1] + ', exact = true, ' + sel + ' })');
            _d('hl.dsp.window.move({ x = ' + back.at[0] + ', y = ' + back.at[1] + ', exact = true, ' + sel + ' })');
        } else {
            const a = _workArea(_monitor(o));
            next[o.address] = { at: o.at, size: o.size };
            _d('hl.dsp.window.resize({ x = ' + Math.round(a.w) + ', y = ' + Math.round(a.h) + ', exact = true, ' + sel + ' })');
            _d('hl.dsp.window.move({ x = ' + Math.round(a.x) + ', y = ' + Math.round(a.y) + ', exact = true, ' + sel + ' })');
        }
        filled = next;
        _flush();
        _save();
    }
    function _unfill(addr) {
        if (!isFilled(addr))
            return;
        const next = Object.assign({}, filled);
        delete next[_norm(addr)];
        filled = next;
    }

    // The keybinds ask Hyprland's Lua state which mode is on (SUPER+F fills only in desktop mode), and tiled
    // windows get the dock's strip as extra bottom gap. A config reload starts a fresh Lua state and resets
    // the gaps, so both are sent again then.
    // A mode change and the dock's reserve change arrive back to back; two detached hyprctl calls could land
    // out of order and leave the stale gap (dock strip kept on a tiling workspace). So one call at a time,
    // built from the state when it starts, and a change during a call sends again after it.
    property bool _tellAgain: false
    function _tellHyprland() {
        if (tellProc.running) {
            _tellAgain = true;
            return;
        }
        const g = baseGap;
        const gaps = "{ top = " + Math.round(g + barReserve) + ", right = " + g + ", bottom = " + Math.round(g + dockReserve) + ", left = " + g + " }";
        tellProc.command = ["/usr/bin/hyprctl", "eval",
            "qs_desktop = " + (active ? "true" : "false") + "; hl.config({ general = { gaps_out = " + gaps + " } })"];
        tellProc.running = true;
    }
    Process {
        id: tellProc
        onExited: {
            if (desktop._tellAgain) {
                desktop._tellAgain = false;
                desktop._tellHyprland();
            }
        }
    }
    onActiveChanged: Qt.callLater(_tellHyprland)
    Component.onCompleted: _tellHyprland()

    // ---- edge snap ----
    // A SUPER+drag tells the shell when it starts and ends (binds in keybinds.lua). While it runs the cursor is
    // polled; near an edge or corner a zone lights up, and letting go there fits the window to it.
    property bool dragging: false
    // "" | full | a cell of snapLayouts (l r tl tr bl br c3a …)
    property string snapZone: ""
    // { x, y, w, h, mon } of the zone in layout coordinates
    property var snapRect: ({ x: 0, y: 0, w: 0, h: 0, mon: "" })
    // the dragged window, only when it floats (a tiled window is moved by the layout, not snapped)
    property string dragAddr: ""
    readonly property int snapEdge: 24
    readonly property int snapCorner: 120
    readonly property int snapGap: 16
    readonly property int snapInner: 8

    function dragStart() {
        if (dragging)
            return;
        dragging = true;
        snapZone = "";
        dragAddr = "";
        _shakeXs = [];
        layoutsOpen = false;
        closeAssist();
        // the press focuses the window under the cursor a beat later
        dragWho.restart();
        dragGuard.restart();
    }
    function dragEnd() {
        if (!dragging)
            return;
        dragging = false;
        dragGuard.stop();
        layoutsOpen = false;
        layoutsHit = "";
        if (snapZone !== "" && dragAddr !== "") {
            const o = _find(dragAddr);
            if (o)
                _noteSnap(o, snapZone);
            const r = snapRect;
            const sel = _sel(dragAddr);
            _d('hl.dsp.window.resize({ x = ' + r.w + ', y = ' + r.h + ', exact = true, ' + sel + ' })');
            _d('hl.dsp.window.move({ x = ' + r.x + ', y = ' + r.y + ', exact = true, ' + sel + ' })');
            _flush();
            if (o && o.workspace)
                _offerAssist(o.address, snapZone, _monitorNamed(r.mon), o.workspace.id);
        } else if (dragAddr !== "") {
            // dragged off its tile: whatever size it has now is its own
            _unfill(dragAddr);
            _unsnap(dragAddr);
        }
        snapZone = "";
        dragAddr = "";
    }
    // a release that never arrives (the bind was swallowed) must not leave the poll running
    Timer {
        id: dragGuard
        interval: 60000
        onTriggered: {
            desktop.snapZone = "";
            desktop.dragEnd();
        }
    }
    Timer {
        id: dragWho
        interval: 80
        onTriggered: whoProc.running = true
    }
    Process {
        id: whoProc
        command: ["/usr/bin/hyprctl", "-j", "activewindow"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const o = JSON.parse(text);
                    desktop.dragAddr = desktop.dragging && o.floating && !o.fullscreen ? o.address : "";
                } catch (e) {
                    desktop.dragAddr = "";
                }
            }
        }
    }
    Process {
        id: cursorPoll
        running: desktop.dragging
        command: ["/bin/sh", "-c", "while :; do /usr/bin/hyprctl cursorpos; sleep 0.03; done"]
        stdout: SplitParser {
            onRead: line => desktop._cursor(line)
        }
    }

    function _cursor(line) {
        if (!dragging || dragAddr === "")
            return;
        const m = /(-?\d+),\s*(-?\d+)/.exec(line);
        if (!m)
            return;
        const cx = Number(m[1]), cy = Number(m[2]);
        _shake(cx);
        for (const mon of Hyprland.monitors.values) {
            const mo = mon.lastIpcObject || {};
            const sc = mo.scale || 1;
            const mw = mo.width / sc, mh = mo.height / sc;
            if (cx < mo.x || cy < mo.y || cx >= mo.x + mw || cy >= mo.y + mh)
                continue;
            _zone(mo, cx - mo.x, cy - mo.y, mw, mh);
            return;
        }
    }

    function _zone(mo, lx, ly, mw, mh) {
        const e = snapEdge, c = snapCorner;
        const h = lx < e ? "l" : lx > mw - e ? "r" : "";
        const v = ly < e ? "t" : ly > mh - e ? "b" : "";
        const inL = lx < c, inR = lx > mw - c, inT = ly < c, inB = ly > mh - c;
        let zone = "";
        if (h !== "")
            zone = inT ? "t" + h : inB ? "b" + h : h;
        else if (v === "t")
            zone = inL ? "tl" : inR ? "tr" : "full";
        else if (v === "b")
            zone = inL ? "bl" : inR ? "br" : "";
        // the top edge opens the layouts flyout under the pointer; it stays while the pointer is over it or
        // between it and the edge, and a cell under the pointer is the zone
        let hit = "";
        if (zone === "full" && (!layoutsOpen || layoutsGeo.mon !== mo.name))
            _openLayouts(mo, lx, mw, mh);
        if (layoutsOpen) {
            const g = layoutsGeo;
            const band = g.mon === mo.name && ly < g.y + g.h + 16 && (zone === "full" || (lx > g.x - 16 && lx < g.x + g.w + 16));
            if (!band) {
                layoutsOpen = false;
            } else if (zone !== "full") {
                const cell = _layoutHit(g, lx, ly);
                zone = cell ? cell.z : "";
                hit = cell ? cell.key : "";
            }
        }
        layoutsHit = hit;
        if (zone === snapZone && snapRect.mon === mo.name)
            return;
        snapZone = zone;
        if (zone === "")
            return;
        const r = _zoneRect(mo, zone);
        r.mon = mo.name;
        snapRect = r;
    }

    // Zones are fractions of the work area. The flyout's layouts (Windows 11 snap layouts) list their cells
    // left to right, top to bottom; the edge and keyboard zones are cells of them too, so a window snapped
    // by any of the three ways counts for Snap Assist.
    function _cell(x, y, w, h, z) { return { x: x, y: y, w: w, h: h, z: z }; }
    readonly property var snapLayouts: [
        { id: "halves", cells: [_cell(0, 0, 0.5, 1, "l"), _cell(0.5, 0, 0.5, 1, "r")] },
        { id: "thirds", cells: [_cell(0, 0, 1 / 3, 1, "c3a"), _cell(1 / 3, 0, 1 / 3, 1, "c3b"), _cell(2 / 3, 0, 1 / 3, 1, "c3c")] },
        { id: "wide", cells: [_cell(0, 0, 2 / 3, 1, "w2l"), _cell(2 / 3, 0, 1 / 3, 1, "w1r")] },
        { id: "narrow", cells: [_cell(0, 0, 1 / 3, 1, "n1l"), _cell(1 / 3, 0, 2 / 3, 1, "n2r")] },
        { id: "quarters", cells: [_cell(0, 0, 0.5, 0.5, "tl"), _cell(0.5, 0, 0.5, 0.5, "tr"),
                                  _cell(0, 0.5, 0.5, 0.5, "bl"), _cell(0.5, 0.5, 0.5, 0.5, "br")] }
    ]
    // keyboard tiling only: top and bottom halves
    readonly property var _rowsLayout: ({ id: "rows", cells: [_cell(0, 0, 1, 0.5, "t"), _cell(0, 0.5, 1, 0.5, "b")] })
    // the layout a zone belongs to, or null (full, nothing)
    function _layoutOf(zone) {
        for (const l of snapLayouts.concat([_rowsLayout]))
            if (l.cells.some(c => c.z === zone))
                return l;
        return null;
    }
    function _zoneFrac(zone) {
        const l = _layoutOf(zone);
        return l ? l.cells.find(c => c.z === zone) : _cell(0, 0, 1, 1, "full");
    }
    // a fraction of the box `a`, with `gap` between neighbouring cells and none on the outside; the edges are
    // rounded first so neighbours meet exactly one gap apart
    function _fracRect(a, f, gap) {
        const x0 = Math.round(a.x + f.x * (a.w + gap)), x1 = Math.round(a.x + (f.x + f.w) * (a.w + gap) - gap);
        const y0 = Math.round(a.y + f.y * (a.h + gap)), y1 = Math.round(a.y + (f.y + f.h) * (a.h + gap) - gap);
        return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
    }
    // { x, y, w, h } of a zone on a monitor, in layout coordinates
    function _zoneRect(mo, zone) {
        return _fracRect(_workArea(mo), _zoneFrac(zone), snapInner);
    }

    // ---- snap layouts flyout ----
    property bool layoutsOpen: false
    // monitor-local: { mon, x, y, w, h, tiles: [{ x, y, w, h, cells: [{ x, y, w, h, z, key, fx, fy, fw, fh }] }] },
    // tiles relative to the box, cells relative to their tile
    property var layoutsGeo: ({ mon: "", x: 0, y: 0, w: 0, h: 0, tiles: [] })
    // "tile,cell" under the pointer, or ""
    property string layoutsHit: ""
    readonly property int layoutTileW: 84
    readonly property int layoutPad: 12
    readonly property int layoutCellGap: 3
    function _openLayouts(mo, lx, mw, mh) {
        const tw = layoutTileW, th = Math.round(tw * mh / mw), pad = layoutPad, n = snapLayouts.length;
        const w = 2 * pad + n * tw + (n - 1) * pad, h = 2 * pad + th;
        const top = Math.max(mo.reserved ? mo.reserved[1] : 0, barReserve) + 8;
        const x = Math.round(Math.max(16, Math.min(mw - w - 16, lx - w / 2)));
        const tiles = snapLayouts.map((l, i) => ({
            x: pad + i * (tw + pad), y: pad, w: tw, h: th,
            cells: l.cells.map((c, j) => Object.assign(_fracRect({ x: 0, y: 0, w: tw, h: th }, c, layoutCellGap),
                { z: c.z, key: i + "," + j, fx: c.x, fy: c.y, fw: c.w, fh: c.h }))
        }));
        layoutsGeo = { mon: mo.name, x: x, y: top, w: w, h: h, tiles: tiles };
        layoutsOpen = true;
    }
    // the cell under a monitor-local point: inside a tile (or half a gap around it) the nearest cell wins
    function _layoutHit(g, lx, ly) {
        const m = layoutPad / 2;
        for (const t of g.tiles) {
            const px = lx - g.x - t.x, py = ly - g.y - t.y;
            if (px < -m || py < -m || px > t.w + m || py > t.h + m)
                continue;
            let best = null, bd = Infinity;
            for (const c of t.cells) {
                const dx = Math.max(c.x - px, 0, px - c.x - c.w), dy = Math.max(c.y - py, 0, py - c.y - c.h);
                const d = dx * dx + dy * dy;
                if (d < bd) {
                    bd = d;
                    best = c;
                }
            }
            return best;
        }
        return null;
    }

    // ---- Snap Assist (Windows 11) ----
    // After a window snaps into a cell, the empty cell of the same layout offers the workspace's other floating
    // windows; picking one snaps it there and the next empty cell asks again. A pick, Esc, focus going to a
    // window outside the group, a workspace switch, a new drag or 8 s without a hover put it away.
    property bool assistOpen: false
    property var assistRect: ({ x: 0, y: 0, w: 0, h: 0, mon: "" })
    property string assistZone: ""
    property int assistWs: -1
    // the windows already in the layout, and the ones on offer
    property var assistGroup: []
    property var assistAddrs: []
    function _monitorNamed(name) {
        for (const m of Hyprland.monitors.values)
            if ((m.lastIpcObject || {}).name === name)
                return m.lastIpcObject;
        return null;
    }
    function _offerAssist(addr, zone, mo, ws) {
        const lay = _layoutOf(zone);
        if (!lay || !mo) {
            closeAssist();
            return;
        }
        const here = _windows().filter(o => o.workspace.id === ws && !isMinimized(o.address));
        const taken = {};
        taken[zone] = addr;
        for (const o of here) {
            const s = snapped[o.address];
            if (o.address !== addr && s && taken[s.zone] === undefined && lay.cells.some(c => c.z === s.zone))
                taken[s.zone] = o.address;
        }
        const cell = lay.cells.find(c => taken[c.z] === undefined);
        const group = Object.keys(taken).map(k => taken[k]);
        const offer = here.filter(o => o.floating && !o.fullscreen && group.indexOf(o.address) === -1).map(o => o.address);
        if (!cell || offer.length === 0) {
            closeAssist();
            return;
        }
        const r = _zoneRect(mo, cell.z);
        r.mon = mo.name;
        assistRect = r;
        assistZone = cell.z;
        assistWs = ws;
        assistGroup = group;
        assistAddrs = offer;
        assistOpen = true;
        assistIdle.restart();
    }
    function closeAssist() {
        assistOpen = false;
        assistIdle.stop();
        assistAway.stop();
        assistHovered = false;
    }
    // the pointer is on the card: keep it up
    function assistPoke() {
        if (assistOpen)
            assistIdle.restart();
    }
    function assistPick(addr) {
        const o = _find(addr);
        if (!assistOpen || !o)
            return;
        const zone = assistZone, ws = assistWs, r = assistRect;
        const mo = _monitorNamed(r.mon);
        if (!mo)
            return;
        assistGroup = assistGroup.concat([o.address]);
        _noteSnap(o, zone);
        const sel = _sel(o.address);
        _d('hl.dsp.window.resize({ x = ' + r.w + ', y = ' + r.h + ', exact = true, ' + sel + ' })');
        _d('hl.dsp.window.move({ x = ' + r.x + ', y = ' + r.y + ', exact = true, ' + sel + ' })');
        _d('hl.dsp.focus({ ' + sel + ' })');
        _flush();
        _offerAssist(o.address, zone, mo, ws);
    }
    Timer {
        id: assistIdle
        interval: 8000
        onTriggered: desktop.assistHovered ? restart() : desktop.closeAssist()
    }
    onFocusedWsChanged: closeAssist()
    // Focus follows the mouse, so the pointer crossing a window on its way to the card focuses it too; only a
    // focus outside the group that is still there a beat later, with the pointer off the card, puts it away.
    property bool assistHovered: false
    onAssistHoveredChanged: assistPoke()
    function _assistFocusAway() {
        const t = Hyprland.activeToplevel;
        return !!t && assistGroup.indexOf(_norm(t.address)) === -1;
    }
    Connections {
        target: Hyprland
        function onActiveToplevelChanged() {
            if (desktop.assistOpen && desktop._assistFocusAway())
                assistAway.restart();
        }
    }
    Timer {
        id: assistAway
        interval: 400
        onTriggered: {
            if (desktop.assistOpen && !desktop.assistHovered && desktop._assistFocusAway())
                desktop.closeAssist();
        }
    }

    // ---- keyboard tiling (macOS Sequoia's Window ▸ Move & Resize) ----
    // SUPER+CTRL+arrows send the focused window to a half; the arrow across a half makes it a quarter, the arrow
    // along a quarter slides it over, up on the top half fills. Centre keeps the window's own size, restore puts
    // back the size it had before it was first tiled. A tiled (layout) window floats first.
    // addr -> { zone, at, size } with the geometry from before the first tile or edge snap
    property var snapped: ({})
    readonly property var _tileNext: ({
        left:  { t: "tl", b: "bl", tr: "tl", br: "bl", r: "l" },
        right: { t: "tr", b: "br", tl: "tr", bl: "br", l: "r" },
        up:    { l: "tl", r: "tr", bl: "tl", br: "tr", b: "t", t: "full" },
        down:  { l: "bl", r: "br", tl: "bl", tr: "br", t: "b", full: "t" }
    })
    readonly property var _tileHome: ({ left: "l", right: "r", up: "t", down: "b" })
    function _unsnap(addr) {
        const key = _norm(addr);
        if (snapped[key] === undefined)
            return;
        const next = Object.assign({}, snapped);
        delete next[key];
        snapped = next;
    }
    // remember where a window was before it is tiled, unless it is already tiled (then the first spot stands)
    function _noteSnap(o, zone) {
        const next = Object.assign({}, snapped);
        const was = snapped[o.address] || filled[o.address] || { at: o.at, size: o.size };
        next[o.address] = { zone: zone, at: was.at, size: was.size };
        snapped = next;
        _unfill(o.address);
    }

    // dir: left right up down center restore. Presses queue in order: Super+Left then Super+Up is the
    // top-left quarter, and a press that came while the window was still being read must not take the
    // place of the one before it (it did when the direction was one property).
    property var _tileDirs: []
    function tile(dir) {
        _tileDirs.push(dir);
        tileProc.running = true;
    }
    // the focused window, read fresh: lastIpcObject keeps the geometry from before the last move
    Process {
        id: tileProc
        command: ["/usr/bin/hyprctl", "-j", "activewindow"]
        stdout: StdioCollector {
            onStreamFinished: {
                const dir = desktop._tileDirs.shift();
                try {
                    if (dir !== undefined)
                        desktop._tile(JSON.parse(text), dir);
                } catch (e) {}
                // the next press reads the window again, after this move
                if (desktop._tileDirs.length > 0)
                    tileProc.running = true;
            }
        }
    }
    function _tile(o, dir) {
        if (!o || !o.address || !o.workspace || o.workspace.id < 1 || o.pinned)
            return;
        const sel = _sel(o.address);
        const mo = _monitor(o);
        const was = snapped[o.address];
        let r = null;
        let zone = "";
        if (dir === "restore") {
            if (!was) {
                if (isFilled(o.address))
                    fill(o.address);
                return;
            }
            _unsnap(o.address);
            r = { x: was.at[0], y: was.at[1], w: was.size[0], h: was.size[1] };
        } else if (dir === "center") {
            const a = _workArea(mo);
            const size = was ? was.size : (filled[o.address] ? filled[o.address].size : o.size);
            const w = Math.min(size[0], Math.round(a.w)), h = Math.min(size[1], Math.round(a.h));
            _unsnap(o.address);
            _unfill(o.address);
            r = { x: Math.round(a.x + (a.w - w) / 2), y: Math.round(a.y + (a.h - h) / 2), w: w, h: h };
        } else {
            const from = was ? was.zone : (isFilled(o.address) ? "full" : "");
            zone = (_tileNext[dir] || {})[from] || _tileHome[dir];
            if (!zone)
                return;
            _noteSnap(o, zone);
            r = _zoneRect(mo, zone);
        }
        if (o.fullscreen)
            _d('hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset", ' + sel + ' })');
        if (!o.floating) {
            _d('hl.dsp.window.float({ action = "enable", ' + sel + ' })');
            // floated on purpose on a tiling workspace, it stays floating wherever it goes
            if (isDesktop(o.workspace.id))
                _own(o.address, true);
            else
                _native(o.address, true);
            _save();
        }
        _d('hl.dsp.window.resize({ x = ' + r.w + ', y = ' + r.h + ', exact = true, ' + sel + ' })');
        _d('hl.dsp.window.move({ x = ' + r.x + ', y = ' + r.y + ', exact = true, ' + sel + ' })');
        _flush();
        if (zone !== "")
            _offerAssist(o.address, zone, mo, o.workspace.id);
        else
            closeAssist();
    }

    // ---- persistence ----
    function _save() {
        store.setText(JSON.stringify({ instance: instance, modes: modes, tiling: tiling, minimized: minimized,
                                       filled: filled, ours: ours, nativeFloat: nativeFloat }));
    }
    FileView {
        id: store
        path: Paths.state + "/desktop.json"
        printErrors: false
        blockLoading: true
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (!d)
                    return;
                // workspace numbers mean the same thing in every session; only non-default "tiling" overrides are kept
                let stale = false;
                if (d.modes) {
                    const m = {};
                    for (const k in d.modes) {
                        if (d.modes[k] === "tiling")
                            m[k] = "tiling";
                        else
                            stale = true;
                    }
                    desktop.modes = m;
                }
                // addresses are only meaningful inside the Hyprland session that handed them out
                if (d.instance === desktop.instance) {
                    desktop.tiling = d.tiling || {};
                    desktop.minimized = d.minimized || {};
                    desktop.filled = d.filled || {};
                    desktop.ours = d.ours || {};
                    desktop.nativeFloat = d.nativeFloat || {};
                }
                if (stale)
                    Qt.callLater(desktop._save);
            } catch (e) {}
        }
    }
}
