import QtQuick
import Quickshell

// A Lazy for a panel that opens and closes itself (Escape, focus loss) instead of following a service flag.
// `isOpen` here is the truth that callers see and set; the view is built on first open and its own open
// property follows `live` (one turn after it is built, so its entrance runs). Wire the view's own close back:
//     LazyPanel { id: panel; SomeView { onIsOpenChanged: panel.isOpen = isOpen } }
// A view whose open property has another name sets `openProp`.
Lazy {
    id: root

    property bool isOpen: false
    property string openProp: "isOpen"
    want: isOpen

    // Built in spare frame time (activeAsync), never in one blocking frame: a big panel built inside the frame
    // it opens in stutters. An open waits for the build (`live`), and prewarm() starts it early, e.g. on hover.
    // An unload clears `loading` too: LazyLoader keeps its loading target after an async build, and while it is
    // set, the next activeAsync is ignored (src/core/lazyloader.cpp, setActiveAsync).
    active: false
    readonly property bool _hold: want || _keep
    on_HoldChanged: {
        if (_hold) {
            if (!active)     // not `item`: reading it mid-build forces the build to finish in this frame
                activeAsync = true;
        } else {
            active = false;
            loading = false;
        }
    }
    function prewarm() {
        if (want)
            return;
        _keep = true;
        if (keepMs > 0)
            _drop.restart();
    }

    function toggle() { isOpen = !isOpen; }
    function show() { isOpen = true; }
    function hide() { isOpen = false; }
    // runs fn(view) on the open view, opening (and building) it first when needed
    function run(fn) {
        if (live) {
            fn(item);
            return;
        }
        _queue.push(fn);
        isOpen = true;
    }

    property var _queue: []
    // closed before it was built: what was asked for then must not run on some later open
    onIsOpenChanged: if (!isOpen) _queue = []
    onLiveChanged: {
        if (!live)
            return;
        const q = _queue;
        _queue = [];
        for (const fn of q)
            fn(item);
    }
    // a Binding, not a plain binding on the view: the view's own close (an assignment) would break that, and
    // this one applies again the next time `live` turns true
    property Binding _open: Binding {
        target: root.item
        property: root.openProp
        value: root.live
        when: !!root.item
    }
}
