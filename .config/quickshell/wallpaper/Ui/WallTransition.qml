import QtQuick

// The interface every wallpaper transition implements. WallLayer.transitions maps a kind ("shape", "fade",
// "cut") to one instance; a new kind = a file built on this + one entry there.
// WallLayer sets from/to/origin/shape, puts `to` above `from` and makes it visible (at rest: opacity 1,
// scale 1), then calls start() in the same JS turn, so start() must set `to`'s first frame itself before any
// frame is drawn. When the transition ends it sets running = false and emits finished() once; WallLayer then
// hides `from`, calls rest() on both slots and frees `from`'s picture. complete() jumps to the end at once
// (a newer request is waiting) and also emits finished(). Leave both slots looking the way they would at
// rest when done: `to` fully shown.
Item {
    id: t

    property Item from: null        // the picture on screen (an empty slot, not visible, for the first one)
    property Item to: null          // the incoming picture, already decoded
    property point origin: Qt.point(0, 0)   // layer-local px where it starts (the cursor or the centre); may lie off-screen
    property string shape: ""       // Shapes name, for transitions that use one (Wall.prefs.shape)
    property bool running: false

    signal finished()

    function start() {
        t.running = true;
        t.complete();
    }
    function complete() {
        if (!t.running)
            return;
        t.running = false;
        t.finished();
    }
}
