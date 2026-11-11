import QtQuick
import Quickshell.Widgets
import qs

// Drags something out of the shell as a native drag (into a file manager, browser, chat...): a press on `area`
// that moves past the drag distance starts it. `mimeData` is the payload ({ "text/uri-list": ..., "text/plain": ... });
// null means there's nothing to drag. Under the cursor rides `imageItem` grabbed at the press, or `picture`
// (an image file) as a small rounded thumbnail. `started` comes before the drag runs, `finished` after the drop.
Item {
    id: out

    property MouseArea area
    property var mimeData: null
    property Item imageItem
    property url picture
    readonly property bool active: _active

    signal started()
    signal finished(int action)

    property bool _active: false
    property point _start
    property url _image
    property point _hot

    // set from code, not bound: the drag clears Drag.active itself when it ends
    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.CopyAction
    Drag.mimeData: out.mimeData ?? ({})
    Drag.imageSource: out._image
    Drag.hotSpot.x: out._hot.x
    Drag.hotSpot.y: out._hot.y
    Drag.onDragFinished: action => {
        out._active = false;
        out.finished(action);
    }

    function grab() {
        const src = out.picture.toString() !== "" && pic.status === Image.Ready ? picBox : out.imageItem;
        if (!src || src.width < 1 || src.height < 1)
            return;
        const w = Math.round(src.width), h = Math.round(src.height);
        src.grabToImage(res => {
            out._image = res.url;
            out._hot = Qt.point(Math.round(w / 2), Math.round(h / 2));
        }, Qt.size(w, h));
    }

    Connections {
        target: out.area
        function onPressed(mouse) {
            out._start = Qt.point(mouse.x, mouse.y);
            if (out.mimeData)
                out.grab();
        }
        function onPositionChanged(mouse) {
            if (out._active || !out.area.pressed || !out.mimeData)
                return;
            if (Math.hypot(mouse.x - out._start.x, mouse.y - out._start.y) < Qt.styleHints.startDragDistance)
                return;
            out._active = true;
            out.started();
            out.Drag.active = true;
        }
    }

    // the picture's thumbnail, loaded while the pointer is over the row and kept off screen for the grab
    ClippingRectangle {
        id: picBox
        x: -10000
        readonly property real k: pic.implicitWidth > 0 && pic.implicitHeight > 0 ? 96 / Math.max(pic.implicitWidth, pic.implicitHeight) : 0
        width: Math.round(pic.implicitWidth * k)
        height: Math.round(pic.implicitHeight * k)
        radius: Motion.shapeMedium
        color: "transparent"
        Image {
            id: pic
            anchors.fill: parent
            asynchronous: true
            sourceSize: Qt.size(192, 192)
            fillMode: Image.PreserveAspectCrop
            source: out.area && (out.area.containsMouse || out.area.pressed) ? out.picture : ""
            onStatusChanged: if (status === Image.Ready && out.area && out.area.pressed && !out._active) out.grab()
        }
    }
}
