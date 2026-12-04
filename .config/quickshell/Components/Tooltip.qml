import QtQuick
import QtQuick.Shapes
import qs
import "TooltipState.js" as TipState

// M3 plain tooltip (docs/m3e/layout.md "Tooltips"; androidx Tooltip.kt PlainTooltip + PlainTooltipTokens):
// inverse_surface, 4 px corners, bodySmall, 4×8 padding, at least 24 × 40, at most 280 wide [shell; source 200],
// 4 px from its anchor. Drop it inside a control that has `hovered` (Clickable, IconButton, Button):
//     IconButton { icon: "timer"; Tooltip { text: "Delay"; keys: "D" } }
// Shortcuts render inline in parentheses (Google style: "Search chats (Ctrl+Shift+K)").
// `position`: above (default) | below | left | right | start | end, each flipping to the other side when it
// doesn't fit (TooltipPositionProviderImpl); `below: true` is the old spelling of position "below".
// `caret: true` adds the 16×8 caret pointing at the anchor (TooltipDefaults.caretShape), kept clear of the corners.
// Motion as TooltipBox: scale 0.8 ⇄ 1 on FastSpatial, alpha on FastEffects, from the bubble's centre.
// It shows after a hover rest (`delay`) [shell; source: at once], or at once when another tooltip closed a moment
// ago, hides on press, and never takes space in the layout: the bubble is drawn in the window's content item,
// clamped to it.
Item {
    id: tip

    property string text
    // the shortcut, shown inline in parentheses after the text (Google style)
    property string keys
    property Item anchorItem: parent
    property bool below: false
    property string position: below ? "below" : "above"
    property bool caret: false
    // where the bubble is drawn and clamped (null: the window's content item, above everything; looked up
    // only when the bubble is built, since every list row carries tooltips that mostly never show)
    property Item host: null
    property int delay: 500
    // the caller can force it (e.g. a keyboard-focused button)
    property bool hovered: !!anchorItem && anchorItem.hovered === true
    readonly property bool want: hovered && text !== "" && !(anchorItem && anchorItem.pressed === true)
    readonly property bool showing: _open

    function formatKeys(k) {
        if (!k)
            return "";
        let s = k.trim();
        s = s.replace(/^⇧\s*Ctrl[\s+]+/, "Ctrl+Shift+");
        s = s.replace(/^⇧\s*/, "Shift+");
        s = s.replace(/\b(Ctrl|Alt|Shift|Super)\s+(?!\/)/g, "$1+");
        s = s.replace(/↵/g, "Enter").replace(/⌫/g, "Backspace");
        return s;
    }

    readonly property string fullText: {
        const k = formatKeys(keys);
        return k !== "" ? text + " (" + k + ")" : text;
    }

    property bool _open: false
    // the bubble exists from its first show until it has faded out again
    property bool _built: false
    on_OpenChanged: if (_open) _built = true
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

    Loader {
        active: tip._built
        sourceComponent: Item {
            // closed and faded out: drop the bubble again
            readonly property bool gone: armed && !tip._open && fade.value <= 0.005
            onGoneChanged: if (gone) tip._built = false
            // the bubble is built already open, and a SpringValue starts at its target: aim them a tick later
            property bool armed: false
            readonly property bool up: armed && tip._open
            Timer {
                running: true
                interval: 0
                onTriggered: parent.armed = true
            }

            // TooltipBox: scale on MotionSchemeKeyTokens.FastSpatial (expressive 800 / 0.6), alpha on FastEffects
            // (3800 / 1), both ways
            SpringValue {
                id: grow
                target: up ? 1 : 0.8
                stiffness: 800
                ratio: 0.6
                epsilon: 0.002
            }
            SpringValue {
                id: fade
                target: up ? 1 : 0
                stiffness: 3800
                ratio: 1
                epsilon: 0.004
            }

            Item {
                id: bubble
                parent: tip.host || (tip.anchorItem && tip.anchorItem.Window.contentItem) || tip
                z: 1e6
                visible: fade.value > 0.005
                opacity: Math.max(0, Math.min(1, fade.value))
                scale: grow.value
                width: Math.max(40, Math.min(280, label.implicitWidth + 16))
                height: Math.max(24, label.implicitHeight + 8)

                // where the bubble landed: "above" | "below" | "left" | "right" (after flipping)
                property string side: "above"
                // the caret's centre along the edge it sits on
                property real caretAt: width / 2

                readonly property int gap: 4 + (tip.caret ? caretShape.height : 0)

                function place() {
                    if (!tip.anchorItem || !parent)
                        return;
                    const r = TipState.place(tip.anchorItem, parent, width, height, tip.position, gap, body.radius, caretShape.width);
                    x = r.x;
                    y = r.y;
                    side = r.side;
                    caretAt = r.caretAt;
                }
                onVisibleChanged: if (visible) place()
                onWidthChanged: if (visible) place()
                onHeightChanged: if (visible) place()
                // the anchor may ride a springing toolbar: follow it while shown (only runs while visible)
                FrameAnimation {
                    running: bubble.visible
                    onTriggered: bubble.place()
                }

                Rectangle {
                    id: body
                    anchors.fill: parent
                    radius: Motion.shapeExtraSmall
                    color: Colors.inverse_surface
                }

                // DefaultTooltipCaretShape: 16 wide, 8 deep, base on the bubble's edge, tip at the anchor
                Shape {
                    id: caretShape
                    visible: tip.caret
                    width: 16
                    height: 8
                    preferredRendererType: Shape.CurveRenderer
                    transformOrigin: Item.Top
                    // drawn pointing down from (caretAt, bottom); rotated for the other sides
                    rotation: bubble.side === "below" ? 180 : bubble.side === "left" ? -90 : bubble.side === "right" ? 90 : 0
                    x: bubble.side === "left" ? bubble.width - width / 2 : bubble.side === "right" ? -width / 2 : bubble.caretAt - width / 2
                    y: bubble.side === "below" ? 0 : bubble.side === "above" ? bubble.height : bubble.caretAt
                    ShapePath {
                        strokeWidth: -1
                        fillColor: Colors.inverse_surface
                        startX: 0
                        startY: 0
                        PathLine { x: 16; y: 0 }
                        PathLine { x: 8; y: 8 }
                        PathLine { x: 0; y: 0 }
                    }
                }

                StyledText {
                    id: label
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, 280 - 16)
                    role: "bodySmall"
                    color: Colors.inverse_on_surface
                    fadeColor: false
                    wrapMode: Text.WordWrap
                    text: tip.fullText
                }
            }
        }
    }
}
