import QtQuick
import qs
import qs.Components

// The window's one drag source: a tile or row is pressed (`prepare`) and moved past the drag distance
// (`start`), and the drag runs from here, so a spring-loaded folder swapping the listing mid-drag can't
// destroy the item that owns it. It carries the selection as file URIs (Copy or Move; the drop target picks,
// see FilesWindow's drop rules). Under the pointer rides a Finder stack: the lead item's preview with up to two
// more fanned behind it and a count badge, drawn off screen and grabbed at the press.
Item {
    id: src

    // the paths being dragged while a drag from here runs, else []
    readonly property var paths: _active ? _paths : []
    readonly property bool active: _active
    // the drag ended: `action` is what the drop target did (Qt.IgnoreAction: nothing took it)
    signal finished(int action)

    property bool _active: false
    property var _paths: []
    property var _entries: []
    property url _image
    property point _hot

    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
    Drag.mimeData: src._mime
    Drag.imageSource: src._image
    Drag.hotSpot.x: src._hot.x
    Drag.hotSpot.y: src._hot.y
    Drag.onDragFinished: action => {
        src._active = false;
        src.finished(action);
    }

    property var _mime: ({})

    function _uri(p) {
        return "file://" + p.split("/").map(encodeURIComponent).join("/");
    }

    // a left press on an item of `tab`: what a drag from here would carry (the selection, as pick() left it)
    function prepare(tab) {
        if (_active)
            return;
        const paths = tab.selectedPaths();
        _paths = paths;
        _entries = paths.slice(0, 3).map(p => tab.entries.find(e => e.path === p)).filter(e => e);
        _mime = { "text/uri-list": paths.map(_uri).join("\r\n") + "\r\n", "text/plain": paths.join("\n") };
        _image = "";
        grabSoon.restart();
    }
    // the press moved far enough: drag now
    function start() {
        if (_active || !_paths.length)
            return;
        if (grabSoon.running) {
            grabSoon.stop();
            _grab();
        }
        _active = true;
        src.Drag.active = true;
    }

    function _grab() {
        stack.grabToImage(r => {
            src._image = r.url;
            src._hot = Qt.point(Math.round(stack.width / 2), Math.round(stack.height / 2));
        }, Qt.size(Math.round(stack.width), Math.round(stack.height)));
    }
    // a beat for the thumbnails to come out of the cache before the picture is taken
    Timer {
        id: grabSoon
        interval: 60
        onTriggered: src._grab()
    }

    // the picture under the pointer, kept off screen
    Item {
        id: stack
        x: -10000
        readonly property int n: src._paths.length
        width: 136
        height: 128

        Repeater {
            // back to front: the third card, the second, then the lead
            model: src._entries.length
            delegate: Thumb {
                required property int index
                readonly property int depth: src._entries.length - 1 - index
                entry: src._entries[depth]
                width: 96
                height: 96
                x: 20 + depth * 6
                y: 20 - depth * 4
                z: -depth
                rotation: depth === 0 ? 0 : depth === 1 ? 6 : -6
                radius: Motion.shapeLarge
                glyphSize: 40
                antialiasing: true
            }
        }
        // how many, when there are several
        Rectangle {
            visible: stack.n > 1
            x: 20 + 96 - width / 2 + 4
            y: 8
            width: Math.max(height, count.implicitWidth + 16)
            height: 28
            radius: height / 2
            color: Colors.primary
            StyledText {
                id: count
                anchors.centerIn: parent
                role: "labelLarge"
                preset: "clock"
                emphasized: true
                text: stack.n
                color: Colors.on_primary
            }
        }
    }
}
