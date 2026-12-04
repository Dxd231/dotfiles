import QtQuick
import qs

// M3 Expressive linear progress indicator: rounded active indicator, 4px gap,
// track, and a stop dot at the end. Thickness defaults to the 4px token.
Item {
    id: progress

    property real value: 0 // 0..1
    property real thickness: 4
    property color activeColor: Colors.primary
    property color trackColor: Colors.secondary_container
    property bool showStop: true
    // spring between values; turn off when the value already moves continuously (countdowns)
    property bool animated: true
    // no total known (a download the browser won't size): a short segment on the track that springs one step
    // along each time `tick` changes and walks back at the end, so it moves only while something arrives
    property bool stepping: false
    property int tick: 0
    readonly property real _seg: 0.4
    SpringValue {
        id: stepS
        // a there-and-back walk over five stops
        target: { const k = progress.tick % 8; return (k <= 4 ? k : 8 - k) / 4; }
        stiffness: 700
        ratio: 0.8
        epsilon: 0.002
    }

    SpringValue {
        id: visS
        target: Math.max(0, Math.min(1, progress.value))
        instant: !progress.animated
        stiffness: 700
        ratio: 0.9
        epsilon: 0.001
    }
    readonly property real _visual: visS.value

    Behavior on activeColor { ColorFade {} }
    Behavior on trackColor { ColorFade {} }

    implicitWidth: 200
    implicitHeight: thickness

    Rectangle {
        id: active
        height: progress.thickness
        anchors.verticalCenter: parent.verticalCenter
        x: progress.stepping ? stepS.value * progress.width * (1 - progress._seg) : 0
        width: progress.stepping ? progress.width * progress._seg : progress._visual * progress.width
        visible: width > 0.5
        radius: height / 2
        color: progress.activeColor
    }

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        height: progress.thickness
        width: progress.stepping ? progress.width : Math.max(0, progress.width - active.width - Math.min(4, active.width))
        visible: width > height
        z: -1
        radius: height / 2
        color: progress.trackColor

        Rectangle {
            visible: progress.showStop && !progress.stepping
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 4
            height: 4
            radius: Motion.shapeFull
            anchors.rightMargin: (progress.thickness - 4) / 2
            color: progress.activeColor
        }
    }
}
