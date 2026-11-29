import QtQuick
import qs

// Draggable desktop card shell, shared by the desktop widgets. Lives inside the full-screen widget window
// (its parent): it clamps itself to the parent, springs in and out with `shown`, lifts while dragged, and
// saves its spot through `moved(x, y)`. Put the face in the default slot. The card moves only by its grip, a pill that
// appears in the top-right corner while the pointer is near it, so the face's own buttons and taps never fight a drag.
Item {
    id: card

    property bool shown: false
    // lifted over windows (1) or settled under them (0)
    property real above: 1
    // saved top-left in parent px; negative = centred
    property real posX: -1
    property real posY: -1
    // where an unplaced card (pos < 0) sits, as an offset from the centre
    property real homeDx: 0
    property real homeDy: 0
    property color color: Colors.surface_container
    property real radius: Motion.shapeExtraLargeIncreased
    property bool draggable: true
    // false: no card behind the face (and no shadow); the face stands on the desktop by itself
    property bool plated: true
    // for a card whose size changes with its face: posX/posY (and `moved`) are its centre, not its corner, so it
    // grows and shrinks around the same middle. A corner would go negative near the top-left edge, and a negative
    // value means "unplaced"; a centre never does, as the card stays inside its window.
    property bool centerPos: false
    readonly property real offX: centerPos ? -width / 2 : 0
    readonly property real offY: centerPos ? -height / 2 : 0
    default property alias content: face.data

    // fully gone: the host may hide its window
    readonly property bool busy: shown || t > 0.01
    readonly property bool dragging: grip.active
    // the grip is held (from the press, before the drag starts): the host widens its click mask to the whole screen
    // meanwhile, or a fast move leaves the card's region before the mask follows it and the drag drops
    readonly property bool held: grip.pressed
    // the pointer is down on the card, and where (card px), for faces that react per area
    readonly property bool pressed: mover.pressed
    readonly property real pressX: mover.mouseX
    readonly property real pressY: mover.mouseY
    // the card's spot, for the host's click mask
    readonly property Item maskItem: card

    // where in the card the click landed
    signal clicked(real x, real y)
    signal moved(real x, real y)

    visible: t > 0.01
    function place() {
        if (grip.active || !parent || parent.width <= 0)
            return;
        const mx = Math.max(0, parent.width - width), my = Math.max(0, parent.height - height);
        x = posX < 0 ? Math.max(0, Math.min(mx, mx / 2 + homeDx)) : Math.max(0, Math.min(mx, posX + offX));
        y = posY < 0 ? Math.max(0, Math.min(my, my / 2 + homeDy)) : Math.max(0, Math.min(my, posY + offY));
    }
    onParentChanged: place()
    onPosXChanged: place()
    onPosYChanged: place()
    onWidthChanged: place()
    onHomeDxChanged: place()
    onHomeDyChanged: place()
    onHeightChanged: place()
    onOffXChanged: place()
    onOffYChanged: place()
    Connections {
        target: card.parent
        function onWidthChanged() { card.place(); }
        function onHeightChanged() { card.place(); }
    }

    // enter / exit, peek depth, and drag lift: 100 Hz SpringValue
    SpringValue {
        id: tSpring
        target: card.shown ? 1 : 0
        stiffness: 380
        ratio: 0.78
    }
    SpringValue {
        id: depthSpring
        target: card.above
        stiffness: 360
        ratio: 0.8
    }
    SpringValue {
        id: liftSpring
        target: grip.active ? 1.035 : 1
        stiffness: 650
        ratio: 0.72
    }
    SpringValue {
        id: pressSpring
        target: mover.pressed && !grip.active ? 0.985 : 1
        stiffness: 800
        ratio: 0.65
    }
    readonly property real t: tSpring.value
    readonly property real depth: depthSpring.value
    readonly property real lift: liftSpring.value
    opacity: Math.max(0, Math.min(1, t * 1.6))
    scale: (0.92 + 0.08 * Math.max(0, t)) * lift * pressSpring.value * (0.95 + 0.05 * depth)
    transform: Translate { y: (1 - card.t) * 12 }

    Elevation {
        anchors.fill: plate
        radius: plate.radius
        level: grip.active ? 4 : 1
        opacity: card.depth * fill.opacity
    }

    Item {
        id: plate
        anchors.fill: parent
        SpringValue {
            id: plateRadiusSpring
            target: card.radius
            stiffness: 380
            ratio: 0.8
        }
        readonly property real radius: plateRadiusSpring.value

        Rectangle {
            id: fill
            anchors.fill: parent
            radius: plate.radius
            color: card.color
            opacity: card.plated ? 1 : 0
            Behavior on opacity { Fade {} }
            Behavior on color { ColorFade {} }
        }

        // swallows the pointer so nothing below sees it, and reports taps on the bare card
        MouseArea {
            id: mover
            anchors.fill: parent
            onClicked: m => card.clicked(m.x, m.y)
        }
    }

    Item {
        id: face
        anchors.fill: parent
    }

    // the grip: the only way to move the card; round, top-right, and only there while the pointer is close to it
    HoverHandler { id: hover }
    Item {
        id: gripWrap
        readonly property real reach: 72
        readonly property bool near: hover.hovered && Math.hypot(hover.point.position.x - (x + width / 2),
                                                                    hover.point.position.y - (y + height / 2)) < reach
        readonly property bool shown: card.draggable && card.t > 0.9 && (near || grip.pressed || grip.active)
        anchors { right: parent.right; top: parent.top; rightMargin: 10; topMargin: 10 }
        width: 36
        height: 36
        opacity: shown ? 1 : 0
        Behavior on opacity { Fade {} }
        SpringValue {
            id: gripScale
            target: grip.active ? 1.08 : gripWrap.shown ? 1 : 0.6
            stiffness: 650
            ratio: 0.7
        }
        scale: gripScale.value
        visible: opacity > 0.01

        Elevation {
            anchors.fill: gripPill
            radius: gripPill.radius
            level: grip.active ? 3 : 2
        }
        Rectangle {
            id: gripPill
            anchors.fill: parent
            SpringValue {
                id: gripRadiusSpring
                target: grip.active ? Motion.shapeMedium : gripPill.height / 2
                stiffness: 800
                ratio: 0.6
            }
            radius: gripRadiusSpring.value
            color: grip.active ? Colors.primary : Colors.surface_container_highest
            Behavior on color { ColorFade {} }

            Tooltip {
                text: "Move widget"
                hovered: grip.containsMouse && !grip.pressed
            }

            StateLayer {
                tint: grip.active ? Colors.on_primary : Colors.on_surface_variant
                hovered: grip.containsMouse
                pressed: grip.pressed
            }
            Icon {
                anchors.centerIn: parent
                size: 20
                name: "drag_pan"
                color: grip.active ? Colors.on_primary : Colors.on_surface_variant
            }
            MouseArea {
                id: grip
                readonly property bool active: drag.active
                anchors.fill: parent
                hoverEnabled: true
                enabled: gripWrap.visible
                cursorShape: active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                drag.target: card.draggable ? card : null
                drag.axis: Drag.XAndYAxis
                drag.minimumX: 0
                drag.maximumX: Math.max(0, (card.parent ? card.parent.width : 0) - card.width)
                drag.minimumY: 0
                drag.maximumY: Math.max(0, (card.parent ? card.parent.height : 0) - card.height)
                onReleased: card.moved(card.x - card.offX, card.y - card.offY)
            }
        }
    }
}
