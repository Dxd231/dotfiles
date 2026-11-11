import QtQuick
import qs
import qs.Components
import qs.Services

// Shown in the bar while the replay buffer runs and nothing is being recorded: a slowly turning mark and how far
// back it reaches. Click saves the buffer as a clip, right-click turns the buffer off.
BarChip {
    id: chip

    readonly property bool on: Capture.replaying && !Capture.recording

    visible: implicitWidth > 1 || on
    checkable: false
    clip: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    implicitWidth: Math.max(0, widthSpring.value)
    SpringValue {
        id: widthSpring
        target: chip.on ? row.implicitWidth + 24 : 0
        stiffness: 380
        ratio: 0.8
    }
    onClicked: mouse => {
        if (mouse.button === Qt.RightButton)
            Capture.stopReplay();
        else
            Capture.saveReplay();
    }

    Row {
        id: row
        x: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        ShapeBadge {
            anchors.verticalCenter: parent.verticalCenter
            width: 20
            height: 20
            calmRest: true
            hovered: chip.hovered
            shapeRest: "cookie4"
            color: Colors.primary
            spinning: chip.on
            spinSpeed: Capture.replaySaving ? 60 : 12
            Icon {
                anchors.centerIn: parent
                size: 12
                name: "history"
                color: Colors.on_primary
            }
        }
        SwapText {
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            emphasized: true
            color: chip.contentColor
            value: Capture.replaySaving ? "Saving…" : Capture.replaySecs >= 60 ? Capture.replaySecs / 60 + " min" : Capture.replaySecs + " s"
        }
    }
}
