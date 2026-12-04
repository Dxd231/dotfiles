import QtQuick
import qs
import qs.Components
import "Format.js" as Format

// The inline rename editor (F2) that takes the place of a file's name in a tile or row: the name without
// its extension is selected, Enter keeps, Esc or clicking away cancels. An error from the helper shows
// under it and editing goes on. A full-round pill, kept inside the tile or row it edits.
Rectangle {
    id: field

    property string name
    property bool dir: false
    property string error: ""
    property string align: "left" // left | center
    signal done(string text)
    signal cancelled()

    implicitHeight: input.implicitHeight + 10
    radius: height / 2
    color: Colors.surface_container_highest
    opacity: 0
    // focus once the Loader has put us in the scene: taken during creation, it is lost again while the
    // item is attached, and that loss read as "clicked away" and cancelled at once
    Component.onCompleted: {
        input.text = name;
        input.select(0, Format.stemLength(name, dir));
        _born = true;
        opacity = 1;
        Qt.callLater(() => {
            input.forceActiveFocus();
            input.select(0, Format.stemLength(field.name, field.dir));
        });
    }
    // only a focus loss after it really had focus is a click away
    property bool _armed: false
    property bool _born: false
    SpringValue {
        id: popScale
        target: field._born ? 1 : 0.94
        stiffness: 800
        ratio: 0.6
        epsilon: 0.002
    }
    scale: popScale.value
    Behavior on opacity { Fade {} }

    property bool _closing: false
    function _finish(keep) {
        if (_closing)
            return;
        if (keep) {
            done(input.text);
        } else {
            _closing = true;
            cancelled();
        }
    }

    TextInput {
        id: input
        anchors.fill: parent
        anchors.margins: 4
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        horizontalAlignment: field.align === "center" ? TextInput.AlignHCenter : TextInput.AlignLeft
        verticalAlignment: TextInput.AlignVCenter
        color: Colors.on_surface
        selectionColor: Colors.primary
        selectedTextColor: Colors.on_primary
        font.family: Typography.family
        font.pixelSize: Typography.size("bodyMedium")
        font.weight: Typography.weight("bodyMedium")
        clip: true
        onAccepted: field._finish(true)
        onActiveFocusChanged: {
            if (activeFocus)
                field._armed = true;
            else if (field._armed)
                field._finish(false);
        }
        Keys.onEscapePressed: field._finish(false)
    }

    StyledText {
        anchors.top: parent.bottom
        anchors.topMargin: 4
        anchors.horizontalCenter: field.align === "center" ? parent.horizontalCenter : undefined
        anchors.left: field.align === "center" ? undefined : parent.left
        role: "labelSmall"
        color: Colors.error
        text: field.error
        opacity: text !== "" ? 1 : 0
        Behavior on opacity { Fade {} }
    }
}
