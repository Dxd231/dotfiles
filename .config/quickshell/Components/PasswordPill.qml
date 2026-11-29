import QtQuick
import qs

// Kinetic Material 3 Expressive password dock (shared by polkit AuthDialog):
// a pill at rest that morphs to a rounded squircle in vivid `primary_container` while typing,
// with SpringValue bouncing M3E shape glyphs, a trailing morphing ShapeBadge status/submit
// medallion, horizontal shake + `error_container` on failure, and LoadingIndicator while busy.
// The caller owns keyboard focus and passes typed text in `text`. `reveal` shows plain text.
Rectangle {
    id: pill

    property string text: ""
    property bool busy: false
    property bool failed: false
    property bool reveal: false
    property string placeholder: "Enter password"
    property string failedText: "Incorrect password"

    signal submitted

    function shake() { shakeAnim.restart(); }

    readonly property bool typing: text.length > 0
    readonly property color inkColor: failed ? Colors.on_error_container
        : (typing || busy) ? Colors.on_primary_container
        : Colors.on_surface_variant

    implicitWidth: 480
    implicitHeight: 64

    SpringValue {
        id: radSpring
        target: (pill.typing || pill.busy) ? Motion.shapeLargeIncreased : pill.height / 2
        stiffness: 420
        ratio: 0.72
    }
    radius: radSpring.value
    color: failed ? Colors.error_container
        : (typing || busy) ? Colors.primary_container
        : Colors.surface_container_highest
    Behavior on color { ColorFade {} }

    transform: Translate { id: shakeT }
    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: shakeT; property: "x"; to: -15; duration: 45; easing.type: Easing.OutQuad }
        NumberAnimation { target: shakeT; property: "x"; to: 15; duration: 55; easing.type: Easing.InOutQuad }
        NumberAnimation { target: shakeT; property: "x"; to: -10; duration: 55; easing.type: Easing.InOutQuad }
        NumberAnimation { target: shakeT; property: "x"; to: 10; duration: 55; easing.type: Easing.InOutQuad }
        NumberAnimation { target: shakeT; property: "x"; to: 0; duration: 60; easing.type: Easing.OutQuad }
    }

    // Left/center clipped input area (clears the trailing status medallion)
    Item {
        anchors.left: parent.left
        anchors.right: statusMedallion.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.leftMargin: 22
        anchors.rightMargin: 12
        clip: true

        // Typed characters: bouncing alternating M3E shapes on SpringValue
        Row {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            visible: !pill.busy && !pill.reveal
            Repeater {
                model: Math.max(1, Math.floor(parent.parent.width / 24))
                delegate: Item {
                    id: slot
                    required property int index
                    readonly property bool active: index < pill.text.length
                    property bool inRow: active
                    onActiveChanged: {
                        if (active) {
                            collapse.stop();
                            inRow = true;
                        } else {
                            collapse.restart();
                        }
                    }
                    Timer {
                        id: collapse
                        interval: 150
                        onTriggered: slot.inRow = false
                    }
                    SpringValue {
                        id: wSpring
                        target: slot.inRow ? 24 : 0
                        stiffness: 500
                        ratio: 0.78
                    }
                    SpringValue {
                        id: sSpring
                        target: slot.active ? 1 : 0.2
                        stiffness: 520
                        ratio: 0.52
                    }
                    SpringValue {
                        id: rSpring
                        target: slot.active ? 0 : -110
                        stiffness: 420
                        ratio: 0.65
                    }
                    width: wSpring.value
                    height: 32

                    MorphShape {
                        anchors.centerIn: parent
                        width: 20
                        height: 20
                        shape: ["cookie4", "flower", "clover4", "squircle", "softBurst", "cookie9", "clover8", "sunny"][slot.index % 8]
                        fromShape: shape
                        color: pill.failed ? Colors.on_error_container
                            : (slot.index % 2 === 0 ? Colors.on_primary_container : Colors.on_tertiary_container)
                        opacity: slot.active ? 1 : 0
                        scale: sSpring.value
                        rotation: rSpring.value
                        Behavior on opacity { Fade { speed: "fast" } }
                    }
                }
            }
        }

        // Visible response text (non-secret polkit prompts)
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            visible: pill.reveal && !pill.busy && pill.typing
            role: "titleMedium"
            emphasized: true
            elide: Text.ElideLeft
            color: pill.inkColor
            text: pill.text
        }

        // Placeholder / error copy
        Row {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            spacing: 10
            visible: !pill.typing && !pill.busy
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                size: 20
                name: pill.failed ? "error" : "password"
                color: pill.inkColor
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "titleMedium"
                emphasized: true
                color: pill.inkColor
                text: pill.failed ? pill.failedText : pill.placeholder
            }
        }

        // Busy copy
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            visible: pill.busy
            role: "titleMedium"
            emphasized: true
            color: pill.inkColor
            text: "Checking…"
        }
    }

    // Trailing morphing ShapeBadge status / submit medallion
    Item {
        id: statusMedallion
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: 44
        height: 44

        ShapeBadge {
            anchors.fill: parent
            calmRest: false
            shapeRest: pill.failed ? "cookie4"
                : pill.typing ? "cookie9"
                : "squircle"
            shapeActive: "flower"
            active: pill.busy
            spinning: pill.busy
            spinSpeed: 40
            color: pill.failed ? Colors.error
                : pill.typing ? Colors.primary
                : Colors.secondary_container

            Icon {
                anchors.centerIn: parent
                visible: !pill.busy
                size: 20
                name: pill.failed ? "error"
                    : pill.typing ? "arrow_forward"
                    : "lock"
                color: pill.failed ? Colors.on_error
                    : pill.typing ? Colors.on_primary
                    : Colors.on_secondary_container
            }
            LoadingIndicator {
                anchors.centerIn: parent
                visible: pill.busy
                running: visible
                implicitWidth: 24
                implicitHeight: 24
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: pill.typing && !pill.busy ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (pill.typing && !pill.busy) pill.submitted()
        }
    }
}
