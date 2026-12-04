import QtQuick
import qs

// Plumbing stand-in until the M3E transitions land (handoff: antigravity-wallpaper-transitions-ui-handoff.md):
// the new picture fades in over the old one. WallLayer uses it for both "fade" and "shape" for now.
WallTransition {
    id: fade

    NumberAnimation {
        id: anim
        target: fade.to
        property: "opacity"
        from: 0
        to: 1
        duration: Motion.extraLong4
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.standard
        onFinished: {
            if (!fade.running)
                return;
            fade.running = false;
            fade.finished();
        }
    }

    function start() {
        fade.to.opacity = 0;
        fade.running = true;
        anim.restart();
    }
    function complete() {
        if (!fade.running)
            return;
        fade.running = false;
        anim.stop();
        fade.to.opacity = 1;
        fade.finished();
    }
}
