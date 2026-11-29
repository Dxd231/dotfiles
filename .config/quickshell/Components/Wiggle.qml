import QtQuick

// A damped shake for an icon (a bell ringing, a reminder going off, an alarm): kick() throws it sideways
// and a loose spring swings it back a few times, smaller each time. Bind `rotation: wiggle.value` (degrees).
// While `ringing`, it is kicked again every `interval` ms; the last swing still settles when it stops.
SpringValue {
    id: w

    property real amplitude: 20     // degrees of the first swing
    property bool ringing: false
    property int interval: 700

    target: 0
    stiffness: 1000                 // a swing every ~0.2 s
    ratio: 0.12                     // each swing about three quarters of the last
    epsilon: 0.3                    // degrees: smaller swings can't be seen, so stop redrawing there

    function kick() {
        // damping eats part of the first quarter swing; push that much harder so it peaks at `amplitude`
        const z = Math.min(ratio, 0.9);
        fling(0, amplitude * Math.sqrt(stiffness) * Math.exp(z * Math.PI / 2 / Math.sqrt(1 - z * z)));
    }

    onRingingChanged: if (ringing) kick()

    Timer {
        interval: w.interval
        repeat: true
        running: w.ringing
        onTriggered: w.kick()
    }
}
