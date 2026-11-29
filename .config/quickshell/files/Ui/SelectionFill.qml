import QtQuick
import qs
import qs.Components

// The selected item's fill (secondary_container) placed under delegates (z below the items).
// Default (fadeMode: false): one card gliding to the next selection with per-edge frame-time springs
// (leading edge stiffer so it stretches toward where it goes) — for compact lists, tabs, and pill docks.
// fadeMode: true (M3E big icon / thumbnail grids): two slots take turns with fade + grow (entering
// fades in on default speed while growing from 0.92 on a 900 / 0.7 spring; leaving fades out faster
// while shrinking to 0.96). A layout shift on the same targetKey moves the lit slot without re-fading.
Rectangle {
    id: fill

    property rect target: Qt.rect(0, 0, 0, 0)
    property bool shown: false
    // true on thumbnail / icon grids: never glide across big tiles; fade + grow in place instead
    property bool fadeMode: false
    // optional item identity for fadeMode so reflows on the same item move without re-fading
    property string targetKey: ""
    // where the gliding fill rests: an empty target leaves it in place to fade, not shrink to the corner
    property rect _at: Qt.rect(0, 0, 0, 0)

    x: fadeMode ? 0 : l.value
    y: fadeMode ? 0 : t.value
    width: fadeMode ? 0 : Math.max(0, r.value - l.value)
    height: fadeMode ? 0 : Math.max(0, b.value - t.value)
    color: Colors.secondary_container
    opacity: fadeMode ? 1 : (shown && target.width > 0 ? 1 : 0)
    visible: fadeMode ? (slotA.visible || slotB.visible) : opacity > 0.01
    Behavior on opacity { enabled: !fill.fadeMode; Fade {} }

    readonly property real lead: 900
    readonly property real tail: 420
    SpringValue { id: l; ratio: 0.8; instant: fill._snap || fill.fadeMode; target: fill._at.x }
    SpringValue { id: t; ratio: 0.8; instant: fill._snap || fill.fadeMode; target: fill._at.y }
    SpringValue { id: r; ratio: 0.8; instant: fill._snap || fill.fadeMode; target: fill._at.x + fill._at.width }
    SpringValue { id: b; ratio: 0.8; instant: fill._snap || fill.fadeMode; target: fill._at.y + fill._at.height }

    // ---- fade + grow two-slot handoff (fadeMode: true) ----
    property int _slot: 0
    property string _lastKey: ""
    property rect _lastRect: Qt.rect(0, 0, 0, 0)

    component FadeSlot: Rectangle {
        id: slot
        property rect rect: Qt.rect(0, 0, 0, 0)
        property bool lit: false

        function enter(r) {
            rect = r;
            scaleSv.jump(0.92);
            lit = true;
        }
        function place(r) {
            rect = r;
            scaleSv.jump(1.0);
            lit = true;
        }

        x: rect.x
        y: rect.y
        width: rect.width
        height: rect.height
        radius: fill.radius
        color: fill.color
        opacity: lit ? 1 : 0
        visible: fill.fadeMode && opacity > 0.01
        Behavior on opacity { Fade { speed: slot.lit ? "default" : "fast" } }
        Behavior on color { ColorFade {} }

        SpringValue {
            id: scaleSv
            target: slot.lit ? 1.0 : 0.96
            stiffness: 900
            ratio: 0.7
            epsilon: 0.001
        }
        scale: scaleSv.value
    }

    FadeSlot { id: slotA }
    FadeSlot { id: slotB }

    function _syncFade(initial) {
        if (!fadeMode)
            return;
        const valid = shown && target.width > 0 && target.height > 0;
        if (!valid) {
            slotA.lit = false;
            slotB.lit = false;
            return;
        }
        const cur = _slot === 0 ? slotA : slotB;
        const other = _slot === 0 ? slotB : slotA;
        if (initial) {
            cur.place(target);
            other.lit = false;
            _lastKey = targetKey;
            _lastRect = target;
            return;
        }
        const sameItem = cur.lit && (targetKey !== ""
            ? targetKey === _lastKey
            : (target.x === _lastRect.x && target.y === _lastRect.y && target.width === _lastRect.width && target.height === _lastRect.height));
        if (sameItem) {
            cur.rect = target;
        } else {
            cur.lit = false;
            _slot = _slot === 0 ? 1 : 0;
            other.enter(target);
        }
        _lastKey = targetKey;
        _lastRect = target;
    }

    // appearing: start on the item, no glide in from wherever it last was
    onShownChanged: {
        if (fadeMode) {
            _syncFade(false);
        } else if (shown) {
            settle();
        }
    }
    onTargetChanged: {
        if (fadeMode) {
            _syncFade(false);
            return;
        }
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
    onTargetKeyChanged: if (fadeMode) _syncFade(false)
    Component.onCompleted: {
        if (fadeMode)
            _syncFade(true);
        else if (target.width > 0)
            _at = target;
    }
    // jump() would overwrite the springs' target bindings; `instant` lands them without touching the bindings
    property bool _snap: false
    function settle() {
        _snap = true;
        Qt.callLater(() => fill._snap = false);
    }
}
