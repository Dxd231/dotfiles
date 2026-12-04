import QtQuick
import qs

// M3 Expressive standard button group (androidx ButtonGroup.kt + ButtonGroupSmallTokens):
// Places interactive children (Button, IconButton, Clickable) in a horizontal row (default 12 px gap).
// Pressing a child expands its width by `expandedRatio` (15% default) on the fast spatial SpringValue
// (800 / 0.6) while immediate neighbors compress to keep the total group width steady.
Item {
    id: group

    default property alias content: host.data
    property real spacing: 12
    property real expandedRatio: 0.15
    // Minimum fraction of a neighbor's implicit width it may compress to while an adjacent button is pressed.
    property real minCompressRatio: 0.72

    // Visible layout children (excludes non-visual items like Repeater, Timer, SpringValue).
    property var _items: []

    function _collect() {
        const out = [];
        for (let i = 0; i < host.children.length; i++) {
            const c = host.children[i];
            if (c && c.pressed !== undefined)
                out.push(c);
        }
        _items = out;
    }

    function _maxCompress(item, bw) {
        const floor = item && item.minGroupWidth > 0 ? item.minGroupWidth : bw * minCompressRatio;
        return Math.max(0, bw - floor);
    }

    function _layout() {
        const vis = [];
        const visIdx = [];
        for (let i = 0; i < _items.length; i++) {
            if (_items[i] && _items[i].visible) {
                vis.push(_items[i]);
                visIdx.push(i);
            }
        }
        const n = vis.length;
        if (n === 0) {
            implicitWidth = 0;
            implicitHeight = 0;
            return;
        }
        const base = [];
        const delta = [];
        let maxH = 0;
        let totalBase = 0;
        for (let i = 0; i < n; i++) {
            const bw = Math.max(0, vis[i].implicitWidth);
            base.push(bw);
            delta.push(0);
            totalBase += bw;
            if (vis[i].implicitHeight > maxH)
                maxH = vis[i].implicitHeight;
        }
        for (let i = 0; i < n; i++) {
            const sv = springs.itemAt(visIdx[i]);
            const t = sv ? sv.value : 0;
            if (Math.abs(t) < 0.0005)
                continue;
            const want = base[i] * expandedRatio * t;
            const hasL = i > 0;
            const hasR = i < n - 1;
            if (hasL && hasR) {
                const maxL = _maxCompress(vis[i - 1], base[i - 1]);
                const maxR = _maxCompress(vis[i + 1], base[i + 1]);
                const giveL = Math.min(maxL, Math.max(-maxL, want / 2));
                const giveR = Math.min(maxR, Math.max(-maxR, want / 2));
                delta[i - 1] -= giveL;
                delta[i + 1] -= giveR;
                delta[i] += giveL + giveR;
            } else if (hasL) {
                const maxL = _maxCompress(vis[i - 1], base[i - 1]);
                const giveL = Math.min(maxL, Math.max(-maxL, want));
                delta[i - 1] -= giveL;
                delta[i] += giveL;
            } else if (hasR) {
                const maxR = _maxCompress(vis[i + 1], base[i + 1]);
                const giveR = Math.min(maxR, Math.max(-maxR, want));
                delta[i + 1] -= giveR;
                delta[i] += giveR;
            }
        }
        let xPos = 0;
        for (let i = 0; i < n; i++) {
            const w = Math.max(0, base[i] + delta[i]);
            const h = vis[i].implicitHeight;
            vis[i].x = xPos;
            vis[i].y = (maxH - h) / 2;
            vis[i].width = w;
            if (vis[i].groupDelta !== undefined)
                vis[i].groupDelta = delta[i];
            xPos += w + (i < n - 1 ? spacing : 0);
        }
        implicitWidth = totalBase + (n - 1) * spacing;
        implicitHeight = maxH;
    }

    onSpacingChanged: _layout()
    onExpandedRatioChanged: _layout()
    on_ItemsChanged: _layout()
    onVisibleChanged: if (visible) _layout()

    Item {
        id: host
        anchors.fill: parent
        onChildrenChanged: group._collect()
    }

    Repeater {
        id: springs
        model: group._items.length
        delegate: SpringValue {
            id: spr
            required property int index
            readonly property var targetItem: index < group._items.length ? group._items[index] : null
            target: spr.targetItem && spr.targetItem.pressed ? 1 : 0
            stiffness: 800
            ratio: 0.6
            epsilon: 0.002
            onValueChanged: group._layout()
            Connections {
                target: spr.targetItem
                function onImplicitWidthChanged() { group._layout(); }
                function onImplicitHeightChanged() { group._layout(); }
                function onVisibleChanged() { group._layout(); }
            }
        }
    }

    Component.onCompleted: _collect()
}
