import QtQuick

// A Row whose gaps open and close with its children. A Row adds the whole `spacing` the frame a child gets
// a width and drops it the frame the width is gone, so a child that springs its width in from 0 (a bar
// pill) made its neighbours jump by the gap at both ends. Here a gap is never wider than the narrower of
// the two children beside it: it grows with a child springing open and shuts as it closes.
// Children count by width alone: a child that hides must shrink to zero width (the bar's pills do). Not by
// `visible`, which reads hidden for every child of a hidden row, so a row (or island) sized by its children
// and hidden at width 0 would stay hidden for good; and reading it here would loop through that binding.
Item {
    id: gr

    property real spacing: 0

    readonly property var _layout: {
        const xs = [];
        let x = 0, h = 0, prevW = -1;
        for (let i = 0; i < children.length; i++) {
            const c = children[i];
            const w = c.width;
            if (!(w > 0)) {
                xs.push(x);
                continue;
            }
            if (prevW >= 0)
                x += Math.min(spacing, prevW, w);
            xs.push(x);
            x += w;
            prevW = w;
            h = Math.max(h, c.height);
        }
        return { xs: xs, w: x, h: h };
    }
    implicitWidth: _layout.w
    implicitHeight: _layout.h

    function _place() {
        const xs = _layout.xs;
        for (let i = 0; i < children.length && i < xs.length; i++)
            children[i].x = xs[i];
    }
    on_LayoutChanged: _place()
    Component.onCompleted: _place()
}
