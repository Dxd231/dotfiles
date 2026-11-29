import QtQuick
import qs

// M3 Expressive slider: split track with a 4px bar handle, 6px gaps, 2px inner corners,
// end stop indicator, optional inset icon (m+ sizes) and value indicator while dragging.
Item {
    id: slider

    property real from: 0
    property real to: 1
    property real value: 0
    property real stepSize: (to - from) / 20 // wheel step
    property string size: "xs"   // xs | s | m | l | xl
    property string icon         // inset icon, shown for m/l/xl
    property real iconSize: _t[3]
    // "start": androidx inset icon at the track's start; "end": SystemUI BrightnessSlider, the icon sits at the end
    // of the inactive track while it fits there, else at the end of the active one, and fades between the two
    property string iconPlacement: "start"
    property color iconColor: Colors.on_primary
    property color inactiveIconColor: Colors.on_secondary_container
    property bool stopIndicator: true
    property bool valueIndicator: false
    property string valueText: Math.round((value - from) / (to - from) * 100)
    property color activeColor: Colors.primary
    property color inactiveColor: Colors.secondary_container
    property color bubbleColor: Colors.inverse_surface
    property color bubbleTextColor: Colors.inverse_on_surface

    readonly property bool hovered: mouse.containsMouse && enabled
    readonly property bool pressed: mouse.pressed && enabled

    // emitted for user input only; bind `value` and write it back from the handler
    signal moved(real value)

    // [trackHeight, handleHeight, corner, insetIcon]
    readonly property var _t: ({
        xs: [16, 44, 8, 0],
        s: [24, 44, 8, 0],
        m: [40, 52, 12, 24],
        l: [56, 68, 16, 24],
        xl: [96, 108, 28, 32]
    })[size] || [16, 44, 8, 0]
    property real trackHeight: _t[0]
    readonly property real gap: 6
    readonly property real handleWidth: pressed ? 2 : 4
    // the tracks follow the handle as it narrows, instead of jumping a pixel on press
    SpringValue {
        id: hwSpring
        target: slider.handleWidth
        stiffness: 800
        ratio: 0.6
        epsilon: 0.05
    }
    readonly property real _hw: Math.max(0, hwSpring.value)
    readonly property real fraction: Math.max(0, Math.min(1, (value - from) / (to - from)))

    SpringValue {
        id: visSpring
        target: slider.fraction
        stiffness: 800
        ratio: 0.6
        epsilon: 0.001
        instant: slider.pressed
    }
    readonly property real _visual: visSpring.value
    readonly property real _handleX: 2 + _visual * (width - 4)

    implicitWidth: 200
    implicitHeight: _t[1]

    function _setFromX(x) {
        const f = Math.max(0, Math.min(1, (x - 2) / (width - 4)));
        moved(from + f * (to - from));
    }

    // Active track
    Rectangle {
        id: active
        anchors.verticalCenter: parent.verticalCenter
        height: slider.trackHeight
        width: Math.max(0, slider._handleX - slider._hw / 2 - slider.gap)
        visible: width > 0.5
        color: slider.enabled ? slider.activeColor : Qt.alpha(Colors.on_surface, Motion.disabledContent)
        topLeftRadius: slider._t[2]
        bottomLeftRadius: slider._t[2]
        topRightRadius: 2
        bottomRightRadius: 2
        Behavior on color { ColorFade {} }
    }

    // Inactive track
    Rectangle {
        id: inactive
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        height: slider.trackHeight
        width: Math.max(0, slider.width - slider._handleX - slider._hw / 2 - slider.gap)
        visible: width > 0.5
        color: slider.enabled ? slider.inactiveColor : Qt.alpha(Colors.on_surface, 0.12)
        topLeftRadius: 2
        bottomLeftRadius: 2
        topRightRadius: slider._t[2]
        bottomRightRadius: slider._t[2]
        Behavior on color { ColorFade {} }

        // stop indicator at the end of the range
        Rectangle {
            width: 4
            height: 4
            radius: Motion.shapeFull
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: slider.trackHeight / 2 - 2
            opacity: slider.stopIndicator && parent.width > slider.trackHeight ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            color: slider.enabled ? slider.activeColor : Qt.alpha(Colors.on_surface, Motion.disabledContent)
            Behavior on color { ColorFade {} }
        }
    }

    // Inset icon: inside the active track when it fits, otherwise at the start of the inactive one
    Icon {
        id: insetIcon
        readonly property bool inActive: active.width >= size + 20
        // springs across the handle when it changes side; otherwise it rides the track as it is dragged
        onInActiveChanged: flip.restart()
        Timer { id: flip; interval: 450 }
        SpringValue {
            id: insetX
            target: insetIcon.inActive ? 10 : active.width + slider._hw + slider.gap * 2 + 10
            stiffness: 800
            ratio: 0.6
            epsilon: 0.1
            instant: !flip.running
        }
        visible: slider.icon !== "" && slider.iconSize > 0 && slider.iconPlacement === "start"
        name: slider.icon
        size: slider.iconSize
        anchors.verticalCenter: parent.verticalCenter
        x: insetX.value
        color: inActive ? slider.iconColor : slider.inactiveIconColor
    }

    // End-placed icon (BrightnessSlider.kt): 6 in from the end of the inactive track while it fits there, else
    // from the end of the active track; the old spot fades out in 50 ms, the new one in over 100 ms after 33 ms
    readonly property bool _endInInactive: inactive.width > iconSize + 12
    readonly property bool _endInActive: !_endInInactive && active.width > iconSize + 12
    Icon {
        visible: opacity > 0 && slider.iconPlacement === "end" && slider.icon !== ""
        name: slider.icon
        size: slider.iconSize
        anchors.verticalCenter: parent.verticalCenter
        x: slider.width - 6 - size
        color: slider.inactiveIconColor
        opacity: slider._endInInactive ? 1 : 0
        Behavior on opacity {
            SequentialAnimation {
                PauseAnimation { duration: slider._endInInactive ? 33 : 0 }
                NumberAnimation { duration: slider._endInInactive ? 100 : 50 }
            }
        }
    }
    Icon {
        visible: opacity > 0 && slider.iconPlacement === "end" && slider.icon !== ""
        name: slider.icon
        size: slider.iconSize
        anchors.verticalCenter: parent.verticalCenter
        x: active.width - 6 - size
        color: slider.iconColor
        opacity: slider._endInActive ? 1 : 0
        Behavior on opacity {
            SequentialAnimation {
                PauseAnimation { duration: slider._endInActive ? 33 : 0 }
                NumberAnimation { duration: slider._endInActive ? 100 : 50 }
            }
        }
    }

    // Handle
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: slider._handleX - width / 2
        width: Math.max(0, slider._hw)
        height: slider._t[1]
        radius: width / 2
        color: slider.enabled ? slider.activeColor : Qt.alpha(Colors.on_surface, Motion.disabledContent)
        Behavior on color { ColorFade {} }
    }

    // Value indicator
    Rectangle {
        visible: slider.valueIndicator
        opacity: slider.pressed ? 1 : 0
        SpringValue {
            id: indScale
            target: slider.pressed ? 1 : 0.6
            stiffness: 800
            ratio: 0.6
            epsilon: 0.005
        }
        scale: Math.max(0, indScale.value)
        transformOrigin: Item.Bottom
        SpringValue {
            id: indW
            target: Math.max(48, valueLabel.implicitWidth + 24)
            stiffness: 800
            ratio: 0.6
            epsilon: 0.2
        }
        width: Math.max(0, indW.value)
        height: 44
        radius: height / 2
        // Clamp inside the slider's horizontal bounds so 0% / 100% never clips against a parent card
        x: Math.max(0, Math.min(slider.width - width, slider._handleX - width / 2))
        anchors.bottom: parent.top
        anchors.bottomMargin: 4
        color: slider.bubbleColor
        Behavior on opacity { Fade {} }

        StyledText {
            id: valueLabel
            anchors.centerIn: parent
            role: "labelLarge"
            text: slider.valueText
            color: slider.bubbleTextColor
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: slider.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: m => slider._setFromX(m.x)
        onPositionChanged: m => {
            if (pressed)
                slider._setFromX(m.x);
        }
        onWheel: w => {
            const dir = (w.angleDelta.y || -w.angleDelta.x) > 0 ? 1 : -1;
            slider.moved(Math.max(slider.from, Math.min(slider.to, slider.value + dir * slider.stepSize)));
        }
    }
}
