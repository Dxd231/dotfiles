import QtQuick
import qs.Components

// Swipe-to-dismiss for a notification card or group header (SwipeHelper.java): drag sideways either way; past
// 60 % of the width (SWIPED_FAR_ENOUGH_SIZE_FRACTION) or on a flick faster than 500 px/s
// (SWIPE_ESCAPE_VELOCITY) it flies off and `dismissed` fires, otherwise it springs back. Fill the thing it moves
// and apply `offset` / `progress` to it. The DragHandler lives on `area` (the card's surface), not on an
// overlay: an overlay's handler sat above the card's MouseArea and swallowed its clicks. On the surface the
// MouseArea takes the press, and the handler takes over only once the pointer drags sideways past the threshold;
// up/down drags stay the list's scroll. The drag is read in scene coordinates, so moving the surface doesn't
// feed back into it.
Item {
    id: root

    // the item the swipe moves and listens on
    property Item area: null
    width: area ? area.width : 0
    readonly property real offset: spring.value
    // 0 at rest, 1 at the dismiss point (the card fades along it, SWIPE_PROGRESS_FADE_END 0.6)
    readonly property real progress: width > 0 ? Math.min(1, Math.abs(offset) / (width * 0.6)) : 0
    readonly property bool dragging: drag.active
    property bool dismissing: false

    signal dismissed

    property real _vx: 0
    property real _lastX: 0
    property double _lastT: 0

    // follows the pointer while held; snaps back on the standard default spatial spring, flies off on the
    // standard fast one carrying the flick's speed
    SpringValue {
        id: spring
        target: 0
        instant: drag.active
        stiffness: root.dismissing ? 1400 : 700
        ratio: 0.9
        onMovingChanged: if (!moving && root.dismissing) root.dismissed()
    }

    DragHandler {
        id: drag
        parent: root.area ? root.area : root
        target: null
        enabled: !root.dismissing
        yAxis.enabled: false
        onCentroidChanged: {
            if (!active)
                return;
            const dx = centroid.scenePosition.x - centroid.scenePressPosition.x;
            const now = Date.now();
            const dt = Math.max(1, now - root._lastT);
            root._vx = 0.5 * root._vx + 0.5 * (dx - root._lastX) / dt * 1000;
            root._lastX = dx;
            root._lastT = now;
            spring.target = dx;
        }
        onActiveChanged: {
            if (active) {
                root._vx = 0;
                root._lastX = 0;
                root._lastT = Date.now();
                return;
            }
            const x = spring.target;
            // a pointer that stopped before letting go isn't a flick
            const v = Date.now() - root._lastT > 80 ? 0 : root._vx;
            const flick = Math.abs(v) > 500 && Math.sign(v) === Math.sign(x);
            if (Math.abs(x) > root.width * 0.6 || flick) {
                root.dismissing = true;
                spring.fling(Math.sign(x || v) * (root.width + 48), v);
            } else {
                spring.target = 0;
            }
        }
    }
}
