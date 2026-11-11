pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The shortcut cheat sheet's data: the live bind list from `hyprctl binds -j`, grouped into tabs. A bind's
// tab and label come from its description ("Apps: Terminal", see ~/.config/hypr/keybinds.lua); the list is
// read again every time the panel opens, so a changed or added bind shows up after a Hyprland reload.
// `tabs` is [{ name, icon, rows: [{ tab, action, combos: [[key, ...], ...], clash, search }] }]. Binds that
// share a description are one row with several combos; digit keys with the same modifiers become a range.
Singleton {
    id: kb

    property var tabs: []
    property bool loaded: false
    property int bindCount: 0

    // the order the tabs appear in; a prefix that is not listed gets a tab of its own before "Other"
    readonly property var tabOrder: ["Apps", "Windows", "Layout", "Workspaces", "Capture", "System"]
    readonly property var tabIcons: ({
        Apps: "apps",
        Windows: "window",
        Layout: "grid_view",
        Workspaces: "desktop_windows",
        Capture: "photo_camera",
        System: "tune",
        Other: "keyboard"
    })

    // hyprctl uses the absolute path for the same reason Capture does: the shell's PATH has a stale copy
    readonly property string hyprctl: "/usr/bin/hyprctl"

    // modmask bits, in the order they are written
    readonly property var modBits: [[64, "Super"], [4, "Ctrl"], [8, "Alt"], [1, "Shift"]]
    readonly property var keyNames: ({
        "left": "←", "right": "→", "up": "↑", "down": "↓",
        "page_up": "PgUp", "page_down": "PgDn", "delete": "Del", "space": "Space",
        "period": ".", "comma": ",", "slash": "/", "tab": "Tab", "print": "PrtSc", "return": "Enter",
        "home": "Home", "end": "End", "escape": "Esc", "grave": "`",
        "mouse:272": "Left drag", "mouse:273": "Right drag",
        "mouse_up": "Scroll ↑", "mouse_down": "Scroll ↓",
        "code:20": "−", "code:21": "=",
        "xf86audioraisevolume": "Vol +", "xf86audiolowervolume": "Vol −", "xf86audiomute": "Mute",
        "xf86audiostop": "Stop", "xf86calculator": "Calc", "xf86poweroff": "Power", "xf86launch1": "Macro"
    })

    function keyLabel(k) {
        const n = keyNames[k.toLowerCase()];
        if (n)
            return n;
        return k.length === 1 ? k.toUpperCase() : k;
    }
    function modLabels(mask) {
        return modBits.filter(m => (mask & m[0]) !== 0).map(m => m[1]);
    }

    // [Super, Shift, 1], [Super, Shift, 2], ... with the same modifiers become [Super, Shift, 1–0]
    function mergeDigits(combos) {
        const out = [];
        const groups = {};
        for (const c of combos) {
            const key = c[c.length - 1];
            if (/^[0-9]$/.test(key)) {
                const id = c.slice(0, -1).join("+");
                (groups[id] = groups[id] || { mods: c.slice(0, -1), keys: [], at: out.length }).keys.push(key);
                if (groups[id].keys.length === 1)
                    out.push(null);
            } else {
                out.push(c);
            }
        }
        for (const id in groups) {
            const g = groups[id];
            if (g.keys.length < 3) {
                out[g.at] = [...g.mods, g.keys[0]];
                for (const extra of g.keys.slice(1))
                    out.push([...g.mods, extra]);
                continue;
            }
            const sorted = g.keys.slice().sort((a, b) => (a === "0" ? 10 : +a) - (b === "0" ? 10 : +b));
            out[g.at] = [...g.mods, sorted[0] + "–" + sorted[sorted.length - 1]];
        }
        return out.filter(c => c !== null);
    }

    function parse(json) {
        let binds = [];
        try {
            binds = JSON.parse(json);
        } catch (e) {
            return;
        }
        // a mouse-drag or release bind is still a shortcut; only submaps and catch-alls are left out
        binds = binds.filter(b => !b.catch_all && b.submap === "");

        // who owns each modifiers+key, to flag the ones that two different descriptions share
        const owners = {};
        for (const b of binds) {
            if (b.key === "")
                continue;   // a code:NN bind: hyprctl does not say which key, so there is nothing to compare
            const id = b.modmask + "|" + b.key.toLowerCase();
            const d = b.description || "";
            (owners[id] = owners[id] || []);
            if (owners[id].indexOf(d) < 0)
                owners[id].push(d);
        }

        const rows = {};
        const order = [];
        for (const b of binds) {
            // "Tab: Action|=": hyprctl reports a code:NN bind with an empty key, so the description names it
            const bar = (b.description || "").lastIndexOf("|");
            const raw = bar >= 0 ? b.description.slice(0, bar) : b.description || "";
            const shownKey = bar >= 0 ? b.description.slice(bar + 1) : keyLabel(b.key);
            const at = raw.indexOf(": ");
            const tab = at > 0 ? raw.slice(0, at) : "Other";
            const action = at > 0 ? raw.slice(at + 2) : raw !== "" ? raw : "Unlabelled shortcut";
            const id = tab + "|" + action;
            if (!rows[id]) {
                rows[id] = { tab: tab, action: action, combos: [], clash: false };
                order.push(id);
            }
            const r = rows[id];
            const combo = [...modLabels(b.modmask), shownKey];
            if (!r.combos.some(c => c.join("+") === combo.join("+")))
                r.combos.push(combo);
            if (b.key !== "" && owners[b.modmask + "|" + b.key.toLowerCase()].length > 1)
                r.clash = true;
        }

        const byTab = {};
        for (const id of order) {
            const r = rows[id];
            r.combos = mergeDigits(r.combos);
            r.search = (r.tab + " " + r.action + " " + r.combos.map(c => c.join(" ")).join(" ")).toLowerCase();
            (byTab[r.tab] = byTab[r.tab] || []).push(r);
        }

        const extra = Object.keys(byTab).filter(t => tabOrder.indexOf(t) < 0 && t !== "Other");
        const names = [...tabOrder, ...extra, "Other"].filter(t => byTab[t]);
        bindCount = binds.length;
        tabs = names.map(t => ({ name: t, icon: tabIcons[t] || "keyboard", rows: byTab[t] }));
        loaded = true;
    }

    function refresh() {
        if (!proc.running)
            proc.running = true;
    }

    Component.onCompleted: refresh()

    Process {
        id: proc
        command: [kb.hyprctl, "binds", "-j"]
        stdout: StdioCollector {
            onStreamFinished: kb.parse(text)
        }
    }
}
