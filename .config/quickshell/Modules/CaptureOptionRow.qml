pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// One choice out of `options` ([{ k, t, i? }]) as a connected button group: round ends, small inner corners, the
// chosen one rounds fully and takes the check (or keeps its icon `i` when `showCheck` is off). `picked(k)` is
// emitted for a click.
Row {
    id: g

    property var options: []
    property var current
    property int buttonHeight: 40
    property bool showCheck: true

    signal picked(var k)

    spacing: 2

    Repeater {
        model: g.options
        delegate: ConnectedButton {
            required property var modelData
            required property int index
            height: g.buttonHeight
            position: g.options.length === 1 ? "only" : index === 0 ? "first" : index === g.options.length - 1 ? "last" : "middle"
            text: modelData.t
            icon: modelData.i || ""
            showCheck: g.showCheck
            selected: g.current === modelData.k
            onClicked: g.picked(modelData.k)
        }
    }
}
