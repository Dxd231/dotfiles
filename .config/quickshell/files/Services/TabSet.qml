import QtQuick
import Quickshell
import qs.Services

// One window's tabs: a list of Tab objects and the active one. (Tabs, the registry, watches every window's
// folders, so a tab in the back stays current.) A closing tab is marked first and dropped a beat later, so
// its pill can fold away.
QtObject {
    id: tabs

    property var list: []
    // the same for views: keeps each tab's delegate when others come and go
    property ScriptModel model: ScriptModel { values: tabs.list }
    property Tab current: null
    readonly property int index: list.indexOf(current)
    // the open tabs, without any that are folding away
    readonly property var open: {
        const out = [];
        for (const t of list)
            if (!t.closing)
                out.push(t);
        return out;
    }
    // raised when the last tab closes: the window goes with it
    signal lastClosed()

    // the window is going: its tabs go with it
    function destroyTabs() {
        for (const t of list)
            t.destroy();
        list = [];
        current = null;
    }

    readonly property Component _make: Component { Tab {} }

    // a new tab at `path` (after the active one); `activate` false opens it in the back
    function add(path, activate) {
        const t = _make.createObject(tabs);
        const l = [];
        for (let i = 0; i < list.length; i++)
            l.push(list[i]);
        l.splice(current ? index + 1 : l.length, 0, t);
        list = l;
        t.go(path || Places.home, "in");
        if (activate !== false || !current)
            current = t;
        return t;
    }
    function close(t) {
        t = t || current;
        if (!t || t.closing)
            return;
        const o = open;
        if (o.length <= 1) {
            lastClosed();
            return;
        }
        // the neighbour on the right takes over, else the one on the left (as in browsers)
        if (t === current) {
            const i = o.indexOf(t);
            current = o[i + 1] || o[i - 1];
        }
        t.closing = true;
        _drop.restart();
    }
    function activate(i) {
        const o = open;
        if (i >= 0 && i < o.length)
            current = o[i];
    }
    // step through the tabs, wrapping around
    function step(d) {
        const o = open;
        if (o.length < 2)
            return;
        current = o[(o.indexOf(current) + d + o.length) % o.length];
    }

    // drop the folded tabs once their pills are gone
    property Timer _drop: Timer {
        interval: 320
        onTriggered: {
            const keep = [], gone = [];
            for (const t of tabs.list)
                (t.closing ? gone : keep).push(t);
            tabs.list = keep;
            for (const t of gone)
                t.destroy();
        }
    }

    // the folders this window's tabs show (the registry watches them)
    readonly property var paths: {
        const s = [];
        for (const t of list)
            if (!t.closing && t.path && !t.isVirtual)
                for (const p of t.inTrash ? [t.path].concat(Places.trashes) : [t.path])
                    if (s.indexOf(p) < 0)
                        s.push(p);
        return s;
    }
}
