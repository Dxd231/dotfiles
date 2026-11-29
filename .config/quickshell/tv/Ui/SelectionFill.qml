import QtQuick
import qs
import qs.Components

// The selected tile's fill as one card under the tiles (secondary_container), gliding to the next selection
// like the sidebar's pill. Each edge has its own frame-time spring and the edge in the direction of travel is
// the stiffer one, so the card stretches toward where it goes and the tail catches up. Place it under the
// items (z below the delegates) and give it the selected item's rect.
Rectangle {
    id: fill

    property rect target: Qt.rect(0, 0, 0, 0)
    property bool shown: false
    // where it rests: an empty target (nothing selected) leaves it in place to fade, not shrink to the corner
    property rect _at: Qt.rect(0, 0, 0, 0)

    x: l.value
    y: t.value
    width: Math.max(0, r.value - l.value)
    height: Math.max(0, b.value - t.value)
    color: Colors.secondary_container
    opacity: shown && target.width > 0 ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { Fade {} }

    readonly property real lead: 900
    readonly property real tail: 420
    SpringValue { id: l; ratio: 0.8; instant: fill._snap; target: fill._at.x }
    SpringValue { id: t; ratio: 0.8; instant: fill._snap; target: fill._at.y }
    SpringValue { id: r; ratio: 0.8; instant: fill._snap; target: fill._at.x + fill._at.width }
    SpringValue { id: b; ratio: 0.8; instant: fill._snap; target: fill._at.y + fill._at.height }

    // appearing: start on the item, no glide in from wherever it last was
    onShownChanged: if (shown) settle()
    onTargetChanged: {
        if (target.width <= 0)
            return;
        if (!visible)
            settle();
        const dx = target.x - _at.x, dy = target.y - _at.y;
        r.stiffness = dx > 0 ? lead : tail;
        l.stiffness = dx < 0 ? lead : tail;
        b.stiffness = dy > 0 ? lead : tail;
        t.stiffness = dy < 0 ? lead : tail;
        _at = target;
    }
    Component.onCompleted: if (target.width > 0) _at = target
    // jump() would overwrite the springs' target bindings; `instant` lands them without touching the bindings
    property bool _snap: false
    function settle() {
        _snap = true;
        Qt.callLater(() => fill._snap = false);
    }
}
