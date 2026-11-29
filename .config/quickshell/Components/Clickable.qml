import QtQuick
import qs

// Base for M3 interactive containers: state layer, pointer handling, and
// shape morphing (rest → pressed / selected corner radius on a spatial spring).
Rectangle {
    id: control

    property bool checkable: false
    property bool checked: false
    property color contentColor: Colors.on_surface

    property real restRadius: height / 2
    property real pressedRadius: restRadius
    property real checkedRadius: restRadius

    property alias acceptedButtons: mouse.acceptedButtons
    property alias cursorShape: mouse.cursorShape
    property alias hoverEnabled: mouse.hoverEnabled
    readonly property alias mouseArea: mouse
    // false ignores the pointer's hover until it really moves on or off (an overlay that opened over the control
    // swallowed the leave, so containsMouse reads stale after it closes)
    property bool hoverValid: true
    readonly property bool hovered: mouse.containsMouse && enabled && hoverValid
    readonly property bool pressed: mouse.pressed && enabled
    // extra emphasis, e.g. when the popup this control opens is showing
    property bool highlighted: false
    // set to receive `scrolled`; otherwise wheel events pass through to what's below
    property bool wheelEnabled: false
    // false snaps shape and colour changes (a card that is still being placed)
    property bool animate: true
    // false hides the hover / press feedback (state layer, pressed shape) while the pointer logic keeps running,
    // e.g. dock icons that slide under a drag held by another icon
    property bool tactile: true
    // false: no hover plate (the content itself answers the pointer, e.g. by changing shape)
    property bool hoverPlate: true

    signal clicked(var mouse)
    signal scrolled(var wheel)

    readonly property real _rawRadius: pressed && tactile ? pressedRadius : (checked ? checkedRadius : restRadius)
    readonly property real _capRadius: width > 0 && height > 0 ? Math.min(width, height) / 2 : height / 2
    readonly property real _targetRadius: _rawRadius >= Motion.shapeFull ? _capRadius : (_capRadius > 0 ? Math.min(_capRadius, _rawRadius) : _rawRadius)
    SpringValue {
        id: radSpring
        target: control._targetRadius
        stiffness: 800
        ratio: 0.6
        epsilon: 0.05
        instant: !control.animate
    }
    radius: Math.max(0, radSpring.value)
    color: "transparent"
    antialiasing: true

    Behavior on color { enabled: control.animate; ColorFade {} }
    Behavior on contentColor { enabled: control.animate; ColorFade {} }

    StateLayer {
        tint: control.contentColor
        hovered: control.hovered && control.tactile && control.hoverPlate
        pressed: control.pressed && control.tactile
        focused: control.highlighted
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: m => control.clicked(m)
        onWheel: w => {
            if (control.wheelEnabled)
                control.scrolled(w);
            else
                w.accepted = false;
        }
    }
}
