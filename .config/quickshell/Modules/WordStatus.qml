import QtQuick
import qs
import qs.Components

// How well a word is known: a connected group of four segments (Unknown, Learning, Known, Ignore), pill
// on the outside, tight where segments meet, the chosen one a 12px squircle in its own colour.
Item {
    id: group

    property string current: "unknown"
    // false snaps the segments to the status (a card that is still being placed)
    property bool animate: true
    signal picked(string status)

    readonly property var items: [
        { k: "unknown", t: "Unknown", c: Colors.tertiary, on: Colors.on_tertiary },
        { k: "learning", t: "Learning", c: Colors.secondary, on: Colors.on_secondary },
        { k: "known", t: "Known", c: Colors.primary, on: Colors.on_primary },
        { k: "ignored", t: "Ignore", c: Colors.inverse_surface, on: Colors.inverse_on_surface }
    ]

    implicitHeight: 40

    function lum(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b; }
    // whichever of the two label colours stands out more from the container as it is right now, so the text
    // never blends into the fill while it changes
    function labelOn(container, a, b) {
        const l = lum(container);
        return Math.abs(lum(a) - l) >= Math.abs(lum(b) - l) ? a : b;
    }

    Row {
        spacing: 2
        Repeater {
            model: group.items
            delegate: Clickable {
                id: seg
                required property var modelData
                required property int index
                readonly property bool here: group.current === modelData.k
                // one driver for the colours: an effects spring (no bounce), frame by frame, that keeps its speed when
                // the status changes again mid-fade. The shape keeps the spatial springs below.
                readonly property real sel: selSpring.value
                SpringValue {
                    id: selSpring
                    target: seg.here ? 1 : 0
                    stiffness: 1000
                    ratio: 1
                    epsilon: 0.002
                    instant: !group.animate
                }
                property real _inner: here ? 12 : pressed ? 2 : 4
                property real _outer: here ? 12 : height / 2
                Behavior on _inner { enabled: group.animate; Spring { speed: "fast" } }
                Behavior on _outer { enabled: group.animate; Spring { speed: "fast" } }
                width: Math.max(0, (group.width - 6) / 4)
                height: 40
                // colours and radii are driven above, so the base's own fades stay out of the way
                animate: false
                restRadius: 12
                pressedRadius: 12
                topLeftRadius: Math.max(0, index === 0 ? _outer : _inner)
                bottomLeftRadius: topLeftRadius
                topRightRadius: Math.max(0, index === group.items.length - 1 ? _outer : _inner)
                bottomRightRadius: topRightRadius
                color: Qt.tint(Colors.surface_container_highest, Qt.alpha(modelData.c, sel))
                contentColor: group.labelOn(color, modelData.on, Colors.on_surface_variant)
                onClicked: group.picked(modelData.k)

                // the label changes colour once, halfway through the fill, so it is never a blend of the two
                StyledText {
                    anchors.centerIn: parent
                    role: "labelLarge"
                    emphasized: true
                    text: seg.modelData.t
                    color: seg.contentColor
                }
            }
        }
    }
}
