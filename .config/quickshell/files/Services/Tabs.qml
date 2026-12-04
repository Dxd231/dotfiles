pragma Singleton
import QtQuick
import Quickshell
import qs.Services

// Every open Files window's TabSet. The helper watches exactly the folders the windows' tabs show, so a tab
// in the back (or a window behind) stays current; this keeps that union.
Singleton {
    id: tabs

    property var sets: []

    function register(set) {
        sets = sets.concat([set]);
    }
    function unregister(set) {
        sets = sets.filter(s => s !== set);
    }

    readonly property var _paths: {
        const s = [];
        for (const set of sets)
            for (const p of set.paths)
                if (s.indexOf(p) < 0)
                    s.push(p);
        return s;
    }
    on_PathsChanged: {
        Fs.watch(_paths);
        Sessions.scheduleCapture();
    }
}
