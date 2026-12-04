import QtQuick
import QtQuick.Shapes
import qs
import "TooltipState.js" as TipState

// M3 rich tooltip (docs/m3e/layout.md "Tooltips"; androidx Tooltip.kt RichTooltip + RichTooltipTokens):
// surface_container card, 12 px corners (CornerMedium), level-2 shadow, 40–320 wide, 16 px side padding;
// optional title (titleSmall, on_surface_variant, baseline 28 from the top), text (bodyMedium,
// on_surface_variant, baseline 24 below the title, 16 below it) and one text-button action (labelLarge,
// primary; 36 min high, 8 below). Drop it inside a control that has `hovered`, like Tooltip:
//     IconButton { icon: "info"; RichTooltip { title: "Grayscale"; text: "…"; actionText: "Settings"; onActionClicked: … } }
// Hover bridge [shell]: opens after a hover rest on the anchor (`delay`; at once right after another tooltip),
// stays while the pointer is on the anchor or the card (so the action can be clicked), closes `linger` ms after
// it left both, on the action, or on Esc (when the window has the keys). One rich tooltip at a time.
// Position, caret and motion as Tooltip (TipState.place; scale 0.8 ⇄ 1 FastSpatial, alpha FastEffects).
// The card takes pointer input: in a masked layer-shell window, give it a `host` inside the input region.
Item {
    id: tip

    property string title
    property string text
    property string actionText
    property Item anchorItem: parent
    property string position: "above"
    property bool caret: false
    property Item host: null
    property int delay: 500
    property int linger: 300
    // the caller can force it (e.g. a keyboard-focused button)
    property bool hovered: !!anchorItem && anchorItem.hovered === true
    readonly property bool showing: _open

    signal actionClicked

    function close() {
        rest.stop();
        leave.stop();
        if (_open)
            TipState.lastHide = Date.now();
        _open = false;
    }

    property bool _cardHovered: false
    readonly property bool _want: (hovered || _cardHovered) && (text !== "" || title !== "")
    property bool _open: false
    property bool _built: false
    on_OpenChanged: {
        if (_open) {
            _built = true;
            if (TipState.rich && TipState.rich !== tip)
                TipState.rich.close();
            TipState.rich = tip;
        } else if (TipState.rich === tip) {
            TipState.rich = null;
        }
    }
    width: 0
    height: 0

    on_WantChanged: {
        if (_want) {
            leave.stop();
            if (_open)
                return;
            if (Date.now() - TipState.lastHide < TipState.warmMs)
                _open = true;
            else
                rest.restart();
        } else {
            rest.stop();
            if (_open)
                leave.restart();
        }
    }
    Component.onCompleted: if (_want) rest.restart()
    Component.onDestruction: {
        if (_open)
            TipState.lastHide = Date.now();
        if (TipState.rich === tip)
            TipState.rich = null;
    }
    Timer {
        id: rest
        interval: tip.delay
        onTriggered: tip._open = tip._want
    }
    Timer {
        id: leave
        interval: tip.linger
        onTriggered: if (!tip._want) tip.close()
    }

    Loader {
        active: tip._built
        sourceComponent: Item {
            id: shell_
            readonly property bool gone: armed && !tip._open && fade.value <= 0.005
            onGoneChanged: if (gone) tip._built = false
            Component.onDestruction: tip._cardHovered = false
            // built already open, and a SpringValue starts at its target: aim them a tick later
            property bool armed: false
            readonly property bool up: armed && tip._open
            Timer {
                running: true
                interval: 0
                onTriggered: shell_.armed = true
            }

            SpringValue {
                id: grow
                target: shell_.up ? 1 : 0.8
                stiffness: 800
                ratio: 0.6
                epsilon: 0.002
            }
            SpringValue {
                id: fade
                target: shell_.up ? 1 : 0
                stiffness: 3800
                ratio: 1
                epsilon: 0.004
            }

            Shortcut {
                sequence: "Escape"
                enabled: tip._open
                context: Qt.WindowShortcut
                onActivated: tip.close()
            }

            Item {
                id: bubble
                parent: tip.host || (tip.anchorItem && tip.anchorItem.Window.contentItem) || tip
                z: 1e6
                visible: fade.value > 0.005
                opacity: Math.max(0, Math.min(1, fade.value))
                scale: grow.value

                readonly property bool hasTitle: tip.title !== ""
                readonly property bool hasAction: tip.actionText !== ""
                readonly property bool spaced: hasTitle || hasAction
                // the widest line, inside 16 px sides and the 320 max (RichTooltipHorizontalPadding, richTooltipMaxWidth)
                readonly property real inner: Math.min(320 - 32, Math.max(hasTitle ? titleLabel.implicitWidth : 0, textLabel.implicitWidth, hasAction ? action.implicitWidth : 0))

                width: Math.max(40, Math.ceil(inner) + 32)
                height: Math.max(24, actionBox.y + (hasAction ? actionBox.height : 0))

                property string side: "above"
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
                FrameAnimation {
                    running: bubble.visible
                    onTriggered: bubble.place()
                }

                Elevation {
                    anchors.fill: body
                    radius: body.radius
                    level: 2
                }
                Rectangle {
                    id: body
                    anchors.fill: parent
                    radius: Motion.shapeMedium
                    color: Colors.surface_container
                }
                Shape {
                    id: caretShape
                    visible: tip.caret
                    width: 16
                    height: 8
                    preferredRendererType: Shape.CurveRenderer
                    transformOrigin: Item.Top
                    rotation: bubble.side === "below" ? 180 : bubble.side === "left" ? -90 : bubble.side === "right" ? 90 : 0
                    x: bubble.side === "left" ? bubble.width - width / 2 : bubble.side === "right" ? -width / 2 : bubble.caretAt - width / 2
                    y: bubble.side === "below" ? 0 : bubble.side === "above" ? bubble.height : bubble.caretAt
                    ShapePath {
                        strokeWidth: -1
                        fillColor: Colors.surface_container
                        startX: 0
                        startY: 0
                        PathLine { x: 16; y: 0 }
                        PathLine { x: 8; y: 8 }
                        PathLine { x: 0; y: 0 }
                    }
                }

                // hover keeps it open: a passive HoverHandler stays hovered over the action button too (a
                // MouseArea's containsMouse drops when a child with its own hover takes the pointer)
                HoverHandler {
                    onHoveredChanged: tip._cardHovered = hovered
                }
                // clicks on the card don't reach what is below it
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                // HeightToSubheadFirstLine: the title's baseline 28 from the top
                StyledText {
                    id: titleLabel
                    visible: bubble.hasTitle
                    x: 16
                    y: 28 - baselineOffset
                    width: bubble.inner
                    role: "titleSmall"
                    color: Colors.on_surface_variant
                    wrapMode: Text.WordWrap
                    text: tip.title
                }
                // textVerticalPadding(): 4 above and below on its own; with a title or action, the baseline
                // 24 below the title (or the top) and 16 below
                StyledText {
                    id: textLabel
                    x: 16
                    y: !bubble.spaced ? 4 : (bubble.hasTitle ? titleLabel.y + titleLabel.height : 0) + 24 - baselineOffset
                    width: bubble.inner
                    role: "bodyMedium"
                    color: Colors.on_surface_variant
                    wrapMode: Text.WordWrap
                    text: tip.text
                }
                // ActionLabelMinHeight 36 + ActionLabelBottomPadding 8; the text button sits on the 16 px inset
                Item {
                    id: actionBox
                    y: textLabel.y + textLabel.height + (bubble.spaced ? 16 : 4)
                    width: parent.width
                    height: Math.max(36, action.height) + 8
                    Button {
                        id: action
                        visible: bubble.hasAction
                        x: 16
                        style: "text"
                        size: "s"
                        text: tip.actionText
                        onClicked: {
                            tip.actionClicked();
                            tip.close();
                        }
                    }
                }
            }
        }
    }
}
