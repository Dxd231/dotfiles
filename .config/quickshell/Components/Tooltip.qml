import QtQuick
import qs
import "TooltipState.js" as TipState

// M3 plain tooltip (docs/m3e/layout.md "Plain tooltip"; androidx PlainTooltipTokens): inverse_surface pill with
// 4 px corners, bodySmall text, 4×8 padding, at least 24 × 40, at most 200 wide, 4 px from its anchor.
// Drop it inside a control that has `hovered` (Clickable, IconButton, Button):
//     IconButton { icon: "timer"; Tooltip { text: "Delay"; keys: "D" } }
// It shows after a hover rest (`delay`), or at once when another tooltip closed a moment ago, hides on
// press, and never takes space in the layout: the bubble is drawn in the window's content item, above the
// anchor (below when there is no room, or with `below: true`), clamped to the window.
Item {
    id: tip

    property string text
    // the shortcut, shown as a KeyCap after the text
    property string keys
    property Item anchorItem: parent
    property bool below: false
    // where the bubble is drawn and clamped (default: the window's content item, above everything)
    property Item host: anchorItem && anchorItem.Window.contentItem ? anchorItem.Window.contentItem : null
    property int delay: 500
    // the caller can force it (e.g. a keyboard-focused button)
    property bool hovered: !!anchorItem && anchorItem.hovered === true
    readonly property bool want: hovered && text !== "" && !(anchorItem && anchorItem.pressed === true)
    readonly property bool showing: _open

    property bool _open: false
    width: 0
    height: 0

    onWantChanged: {
        if (want) {
            const warm = Date.now() - TipState.lastHide < TipState.warmMs;
            if (warm)
                _open = true;
            else
                rest.restart();
        } else {
            rest.stop();
            if (_open)
                TipState.lastHide = Date.now();
            _open = false;
        }
    }
    Component.onCompleted: if (want) rest.restart()
    Component.onDestruction: if (_open) TipState.lastHide = Date.now()
    Timer {
        id: rest
        interval: tip.delay
        onTriggered: tip._open = tip.want
    }

    SpringValue {
        id: t
        target: tip._open ? 1 : 0
        stiffness: tip._open ? 700 : 1100
        ratio: 1
        epsilon: 0.004
    }

    Rectangle {
        id: bubble
        parent: tip.host || tip
        z: 1e6
        visible: t.value > 0.005
        opacity: Math.min(1, t.value * 1.4)
        scale: 0.85 + 0.15 * t.value
        transformOrigin: bubble._flip ? Item.Top : Item.Bottom
        width: Math.max(40, Math.min(200, row.implicitWidth + 16))
        height: Math.max(24, row.implicitHeight + 8)
        radius: Motion.shapeExtraSmall
        color: Colors.inverse_surface

        property bool _flip: false
        function place() {
            const a = tip.anchorItem;
            if (!a || !parent)
                return;
            const p = a.mapToItem(parent, 0, 0);
            const room = parent.height;
            let up = p.y - height - 4;
            let down = p.y + a.height + 4;
            _flip = tip.below ? down + height <= room || up < 0 : up < 0;
            const yy = _flip ? down : up;
            x = Math.round(Math.max(4, Math.min(parent.width - width - 4, p.x + (a.width - width) / 2)));
            y = Math.round(Math.max(0, Math.min(room - height, yy)));
        }
        onVisibleChanged: if (visible) place()
        onWidthChanged: if (visible) place()
        // the anchor may ride a springing toolbar: follow it while shown (only runs while visible)
        FrameAnimation {
            running: bubble.visible
            onTriggered: bubble.place()
        }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6
            StyledText {
                id: label
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 200 - 16 - (cap.visible ? cap.width + 6 : 0))
                role: "bodySmall"
                color: Colors.inverse_on_surface
                fadeColor: false
                wrapMode: Text.WordWrap
                text: tip.text
            }
            KeyCap {
                id: cap
                anchors.verticalCenter: parent.verticalCenter
                visible: tip.keys !== ""
                text: tip.keys
                tint: Colors.inverse_on_surface
            }
        }
    }
}
