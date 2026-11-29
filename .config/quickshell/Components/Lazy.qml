import QtQuick
import Quickshell
import qs.Services

// Builds a rarely-open view on first use and keeps it alive by default (`keepMs: 0`; set `keepMs > 0` to free it
// after it closes). A view built in the same frame its service flag turns true runs its onActiveChanged setup
// mid-build, before its children are complete, and its Behaviors start at the open value with no entrance. So it
// opens on `live` instead: false while it is being built, true one turn of the event loop later. Bind it to `armed`:
//     Lazy { id: x; want: Service.open; SomeView { armed: x.live } }
LazyLoader {
    id: root

    property bool want: false
    property int keepMs: 0              // 0 = keep once built; > 0 = free this long after close (must cover exit animation)
    readonly property bool live: want && _built

    property bool _keep: false
    property bool _built: false
    active: want || _keep

    onWantChanged: {
        if (want) {
            _keep = true;
            _drop.stop();
        } else if (keepMs > 0) {
            _drop.restart();
        }
    }
    // the view's type, for the leak watch's log ("SpotifyView_QMLTYPE_12(0x...)" -> "SpotifyView")
    property string _name: ""
    onItemChanged: {
        _built = false;
        if (item) {
            _name = String(item).replace(/(_QMLTYPE_\d+)?\(0x.*$/, "");
            MemWatch.note("built:" + _name);
            Qt.callLater(() => root._built = !!root.item);
        } else if (_name) {
            MemWatch.note("freed:" + _name);
        }
    }
    // held in a property: a child would be taken as the loader's component
    property Timer _drop: Timer {
        interval: Math.max(1, root.keepMs)
        onTriggered: root._keep = false
    }
}
