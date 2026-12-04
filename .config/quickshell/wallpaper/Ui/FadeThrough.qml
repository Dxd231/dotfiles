import QtQuick
import qs

// M3E fade-through wallpaper transition (default for automatic changes: rotation, Day/Night, startup):
// Calm 800 ms overlapping cross-fade (Motion.extraLong2, standard easing) paired with a subtle
// incoming settle (depthScale 1.03 -> 1.0, emphasizedDecelerate). Zero GPU layers; idle at rest.
WallTransition {
    id: fade

    ParallelAnimation {
        id: anim
        NumberAnimation {
            target: fade.to
            property: "opacity"
            from: 0
            to: 1
            duration: Motion.extraLong2
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.standard
        }
        NumberAnimation {
            target: fade.to
            property: "depthScale"
            from: 1.03
            to: 1
            duration: Motion.extraLong2
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.emphasizedDecelerate
        }
        onFinished: {
            if (!fade.running)
                return;
            fade.running = false;
            if (fade.to) {
                fade.to.opacity = 1;
                fade.to.depthScale = 1;
            }
            fade.finished();
        }
    }

    function start() {
        if (fade.to) {
            fade.to.opacity = 0;
            fade.to.depthScale = 1.03;
        }
        fade.running = true;
        anim.restart();
    }

    function complete() {
        if (!fade.running)
            return;
        fade.running = false;
        anim.stop();
        if (fade.to) {
            fade.to.opacity = 1;
            fade.to.depthScale = 1;
        }
        fade.finished();
    }
}
