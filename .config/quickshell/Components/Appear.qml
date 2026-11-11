import QtQuick
import qs

// Springs its parent into view: it rises a little, swells from a smaller size and fades up, after `delay`
// ms, on the shell's spatial spring (so it overshoots a touch, as everything else does). Drop it inside any
// item; `shown` replays it: going true puts the parent back at the start and runs it again, going false
// leaves it as it is (the thing it sits in is fading out, and must not lose its parts while it does).
// It drives the parent's opacity, scale and transform, so use it on items that don't animate those.
Item {
    id: appear

    property bool shown: true
    property int delay: 0
    property real lift: 8
    property real from: 0.92
    // created while its surroundings are already shown and settled (a card scrolling into a list): start at rest, no entrance
    property bool instant: false
    // true: a frame-time spring (SpringValue, expressive default 380 / 0.8) instead of SpringAnimation's fixed
    // 16 ms steps, which judder on a 100 Hz screen
    property bool frameSpring: false

    property real _goal: 0
    property bool _animate: true
    readonly property real t: frameSpring ? fs.value : _goal
    Behavior on _goal { enabled: appear._animate && !appear.frameSpring; Spring { speed: "default" } }
    SpringValue {
        id: fs
        stiffness: 380
        ratio: 0.8
        epsilon: 0.002
    }
    // v: where to go; snap: jump there with no motion
    function _set(v, snap) {
        if (frameSpring) {
            if (snap)
                fs.jump(v);
            else
                fs.target = v;
        }
        _animate = !snap;
        _goal = v;
        _animate = true;
    }

    function _restart() {
        wait.stop();
        _set(0, true);
        if (shown)
            wait.restart();
    }
    // run it again from the start (for items that stay put while their data changes)
    function replay() { if (shown) _restart(); }
    onShownChanged: {
        if (shown)
            _restart();
        else
            wait.stop();
    }
    Component.onCompleted: {
        if (instant && shown)
            _set(1, true);
        else
            _restart();
    }
    Timer {
        id: wait
        interval: Math.max(1, appear.delay)
        onTriggered: appear._set(1, false)
    }

    Translate { id: rise; y: (1 - appear.t) * appear.lift }
    Binding { target: appear.parent; property: "opacity"; value: Math.max(0, Math.min(1, appear.t * 1.6)) }
    Binding { target: appear.parent; property: "scale"; value: appear.from + (1 - appear.from) * appear.t }
    Binding { target: appear.parent; property: "transform"; value: [rise] }
}
