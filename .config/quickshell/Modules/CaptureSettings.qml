pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// The recording settings card of the capture picker: size, frame rate, quality, codec, sound, auto-stop. It sits
// above the toolbar (the overlay places it) and springs in from the toolbar's side. Each choice is a connected
// button group; the readout at the bottom says what the next recording will be.
Rectangle {
    id: card

    property bool open: false
    // the picture that would be recorded, in pixels (the readout works the size out from it)
    property real srcW: 1920
    property real srcH: 1080

    // a text field gave the keyboard back (Enter or Esc): the overlay takes it again
    signal released()

    readonly property var out: Capture.outSize(srcW, srcH)
    readonly property string readout: (out ? out.w + "×" + out.h : Math.round(srcW) + "×" + Math.round(srcH)) + " · " + Capture.fps + " fps"

    width: 488
    height: col.implicitHeight + 28
    radius: Motion.shapeExtraLarge
    color: Colors.surface_container_high
    transformOrigin: Item.Bottom
    opacity: open ? 1 : 0
    SpringValue { id: popS; target: card.open ? 1 : 0.78; stiffness: 650; ratio: 0.78 }
    scale: popS.value
    visible: opacity > 0.02
    Behavior on opacity { Fade {} }

    // clicks on the card must not reach the picker under it
    MouseArea {
        anchors.fill: parent
        z: -1
    }

    ColumnLayout {
        id: col
        x: 16
        y: 14
        width: parent.width - 32
        spacing: 0

        // bold primary_container recording header strip
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: headRow.implicitHeight + 20
            radius: Motion.shapeLarge
            color: Colors.primary_container

            RowLayout {
                id: headRow
                anchors.fill: parent
                anchors.margins: 10
                spacing: 12

                ShapeBadge {
                    Layout.preferredWidth: 40
                    Layout.preferredHeight: 40
                    shapeRest: "cookie9"
                    color: Colors.primary
                    Icon {
                        anchors.centerIn: parent
                        size: 20
                        name: "tune"
                        color: Colors.on_primary
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    StyledText {
                        Layout.fillWidth: true
                        role: "titleMedium"
                        emphasized: true
                        color: Colors.on_primary_container
                        text: "Recording"
                    }
                    SwapText {
                        Layout.fillWidth: true
                        role: "labelMedium"
                        color: Colors.on_primary_container
                        opacity: 0.82
                        value: card.readout
                    }
                }
                KeyCap {
                    text: "S"
                    tint: Colors.on_primary_container
                }
            }
        }

        // ---- size ----
        StyledText {
            Layout.topMargin: 16
            role: "labelLarge"
            emphasized: true
            color: Colors.on_surface_variant
            text: "Size"
        }
        CaptureOptionRow {
            Layout.topMargin: 6
            options: [
                { k: "native", t: "Native" },
                { k: "1080", t: "1080p" },
                { k: "720", t: "720p" },
                { k: "480", t: "480p" },
                { k: "custom", t: "Custom" }
            ]
            current: Capture.res
            onPicked: k => Capture.setRes(k)
        }
        Collapse {
            open: Capture.res === "custom"
            gap: 8
            frameSpring: true
            RowLayout {
                spacing: 8
                TextField {
                    id: wField
                    compact: true
                    Layout.preferredWidth: 120
                    label: "Width"
                    leadingIcon: "width"
                    input.validator: IntValidator { bottom: 0; top: 9999 }
                    input.inputMethodHints: Qt.ImhDigitsOnly
                    input.Keys.onEscapePressed: card.released()
                    onAccepted: card.released()
                    onFocusedChanged: if (!focused) commit()
                    function commit() {
                        Capture.setCustom(parseInt(text), Capture.customH);
                        text = String(Capture.customW);
                    }
                    Component.onCompleted: text = String(Capture.customW)
                }
                StyledText {
                    role: "titleMedium"
                    emphasized: true
                    color: Colors.on_surface_variant
                    text: "×"
                }
                TextField {
                    id: hField
                    compact: true
                    Layout.preferredWidth: 120
                    label: "Height"
                    leadingIcon: "height"
                    input.validator: IntValidator { bottom: 0; top: 9999 }
                    input.inputMethodHints: Qt.ImhDigitsOnly
                    input.Keys.onEscapePressed: card.released()
                    onAccepted: card.released()
                    onFocusedChanged: if (!focused) commit()
                    function commit() {
                        Capture.setCustom(Capture.customW, parseInt(text));
                        text = String(Capture.customH);
                    }
                    Component.onCompleted: text = String(Capture.customH)
                }
                StyledText {
                    Layout.fillWidth: true
                    role: "bodySmall"
                    color: Colors.on_surface_variant
                    text: "fits inside, same shape"
                }
            }
        }

        // ---- frame rate ----
        StyledText {
            Layout.topMargin: 14
            role: "labelLarge"
            emphasized: true
            color: Colors.on_surface_variant
            text: "Frame rate"
        }
        CaptureOptionRow {
            Layout.topMargin: 6
            options: [
                { k: 30, t: "30" },
                { k: 60, t: "60" },
                { k: 100, t: "100" }
            ]
            current: Capture.fps
            onPicked: k => Capture.setFps(k)
        }

        // ---- quality and codec ----
        StyledText {
            Layout.topMargin: 14
            role: "labelLarge"
            emphasized: true
            color: Colors.on_surface_variant
            text: "Quality"
        }
        RowLayout {
            Layout.topMargin: 6
            spacing: 16
            CaptureOptionRow {
                options: [
                    { k: "medium", t: "Small" },
                    { k: "high", t: "Balanced" },
                    { k: "very_high", t: "High" }
                ]
                current: Capture.quality
                onPicked: k => Capture.setQuality(k)
            }
            CaptureOptionRow {
                options: [
                    { k: "h264", t: "H.264" },
                    { k: "hevc", t: "HEVC" }
                ]
                current: Capture.codec
                onPicked: k => Capture.setCodec(k)
            }
        }

        // ---- sound ----
        StyledText {
            Layout.topMargin: 14
            role: "labelLarge"
            emphasized: true
            color: Colors.on_surface_variant
            text: "Sound"
        }
        CaptureOptionRow {
            Layout.topMargin: 6
            options: [
                { k: "off", t: "Off" },
                { k: "system", t: "System" },
                { k: "both", t: "System + mic" }
            ]
            current: Capture.audio
            onPicked: k => Capture.setAudio(k)
        }

        // ---- what happens to the file ----
        StyledText {
            Layout.topMargin: 14
            role: "labelLarge"
            emphasized: true
            color: Colors.on_surface_variant
            text: "After recording"
        }
        CaptureOptionRow {
            Layout.topMargin: 6
            options: [
                { k: "off", t: "Keep as is" },
                { k: "smaller", t: "Smaller" },
                { k: "fit", t: "Fit a size" }
            ]
            current: Capture.compress
            onPicked: k => Capture.setCompress(k)
        }
        Collapse {
            open: Capture.compress === "fit"
            gap: 8
            frameSpring: true
            CaptureOptionRow {
                options: [
                    { k: 10, t: "10 MB" },
                    { k: 25, t: "25 MB" },
                    { k: 50, t: "50 MB" },
                    { k: 100, t: "100 MB" }
                ]
                current: Capture.fitMB
                onPicked: k => Capture.setFitMB(k)
            }
        }

        // ---- auto-stop ----
        StyledText {
            Layout.topMargin: 14
            role: "labelLarge"
            emphasized: true
            color: Colors.on_surface_variant
            text: "Stop after"
        }
        CaptureOptionRow {
            Layout.topMargin: 6
            options: [
                { k: 0, t: "Never" },
                { k: 15, t: "15 min" },
                { k: 30, t: "30 min" },
                { k: 60, t: "1 h" }
            ]
            current: Capture.autoStop
            onPicked: k => Capture.setAutoStop(k)
        }

        // ---- replay buffer ----
        RowLayout {
            Layout.topMargin: 14
            Layout.fillWidth: true
            spacing: 12
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    role: "labelLarge"
                    emphasized: true
                    color: Colors.on_surface_variant
                    text: "Replay buffer"
                }
                StyledText {
                    role: "bodySmall"
                    color: Colors.on_surface_variant
                    text: "Keeps the last moments in memory; a key saves them as a clip"
                }
            }
            Switch {
                checked: Capture.replaying
                onToggled: Capture.toggleReplay()
            }
        }
        CaptureOptionRow {
            Layout.topMargin: 6
            options: [
                { k: 30, t: "30 s" },
                { k: 60, t: "1 min" },
                { k: 120, t: "2 min" }
            ]
            current: Capture.replaySecs
            onPicked: k => Capture.setReplaySecs(k)
        }

        // ---- what the next recording is ----
        Rectangle {
            Layout.topMargin: 18
            Layout.fillWidth: true
            Layout.preferredHeight: 40
            radius: Motion.shapeFull
            color: Colors.surface_container_high
            Row {
                anchors.centerIn: parent
                spacing: 8
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 20
                    name: "videocam"
                    color: Colors.on_surface_variant
                }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    emphasized: true
                    color: Colors.on_surface
                    value: "Records at " + card.readout
                }
            }
        }
    }
}
