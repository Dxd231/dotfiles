import QtQuick
import qs
import qs.Components

// The gallery's Toolbar tab: the Android 16 layout pieces (Components/Toolbar, ToolbarModes, Fab, Tooltip)
// mocked up as the planned capture toolbar, with switches for the states it will have. Nothing here is wired.
Item {
    id: page

    property string mode: "photo"
    property string target: "region"
    property bool pointer: false
    property int delay: 0
    property bool recording: false
    property bool vibrant: false
    property bool bigFab: false
    property bool shown: true
    property bool splitOpen: false

    // the switches
    Column {
        x: 32
        spacing: 12
        StyledText { role: "titleMedium"; emphasized: true; text: "States · ButtonGroup · SplitButton" }
        Row {
            spacing: 20
            ButtonGroup {
                anchors.verticalCenter: parent.verticalCenter
                Button { style: page.recording ? "filled" : "tonal"; icon: "fiber_manual_record"; text: "Recording"; onClicked: page.recording = !page.recording }
                Button { style: page.vibrant ? "filled" : "tonal"; icon: "palette"; text: "Vibrant"; onClicked: page.vibrant = !page.vibrant }
                Button { style: page.bigFab ? "filled" : "tonal"; icon: "open_in_full"; text: "FAB 80"; onClicked: page.bigFab = !page.bigFab }
                Button { style: page.shown ? "tonal" : "filled"; icon: "visibility"; text: page.shown ? "Hide" : "Show"; onClicked: page.shown = !page.shown }
            }
            SplitButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "photo_camera"
                text: "Capture"
                checked: page.splitOpen
                trailingTip: "Capture options"
                onClicked: page.recording = !page.recording
                onTrailingClicked: page.splitOpen = !page.splitOpen
            }
            SplitButton {
                anchors.verticalCenter: parent.verticalCenter
                style: "tonal"
                icon: "download"
                text: "Export"
                checked: !page.splitOpen
                trailingTip: "Export format"
                onTrailingClicked: page.splitOpen = !page.splitOpen
            }
        }
        StyledText {
            width: 760
            wrapMode: Text.WordWrap
            role: "bodyMedium"
            color: Colors.on_surface_variant
            text: "Rest the pointer on any icon for its tooltip; slide along the row and the next one shows at once. The mode switch on top is the only labelled pill. The FAB is the shutter: in Video, click it (or Recording) and it morphs into a red circle with a stop icon; click again to stop."
        }
    }

    // the mock capture surface: a dimmed "screen" with the controls at the bottom centre
    Rectangle {
        id: screen
        anchors.fill: parent
        anchors.topMargin: 150
        anchors.margins: 32
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_lowest

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 16
            spacing: 12

            Toolbar {
                anchors.horizontalCenter: parent.horizontalCenter
                shown: page.shown
                ToolbarModes {
                    anchors.verticalCenter: parent.verticalCenter
                    current: page.mode
                    modes: [{ key: "photo", text: "Photo", icon: "photo_camera" }, { key: "video", text: "Video", icon: "videocam" }]
                    onPicked: k => page.mode = k
                }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                Toolbar {
                    id: tools
                    anchors.verticalCenter: parent.verticalCenter
                    withFab: true
                    vibrant: page.vibrant
                    shown: page.shown
                    Repeater {
                        model: [["region", "crop_free", "Region", "R"], ["window", "select_window", "Window", "W"], ["workspace", "view_quilt", "Workspace", "A"], ["screen", "desktop_windows", "Screen", "S"]]
                        IconButton {
                            required property var modelData
                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                            icon: modelData[1]
                            checkable: true
                            checked: page.target === modelData[0]
                            style: checked ? "tonal" : "standard"
                            // M3E toolbar: a selected item stays a circle (no round → square toggle swap)
                            checkedRadius: height / 2
                            onClicked: page.target = modelData[0]
                            Tooltip { text: parent.modelData[2]; keys: parent.modelData[3] }
                        }
                    }
                    Item { width: 8; height: 1 }
                    IconButton {
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        icon: "arrow_selector_tool"
                        checkable: true
                        checked: page.pointer
                        style: checked ? "tonal" : "standard"
                        checkedRadius: height / 2
                        onClicked: page.pointer = !page.pointer
                        Tooltip { text: page.pointer ? "Pointer shown" : "Pointer hidden"; keys: "P" }
                    }
                    IconButton {
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        icon: "timer"
                        checkable: true
                        checked: page.delay > 0
                        style: checked ? "tonal" : "standard"
                        checkedRadius: height / 2
                        onClicked: page.delay = page.delay === 0 ? 3 : page.delay === 3 ? 10 : 0
                        Tooltip { text: page.delay ? "Delay " + page.delay + " s" : "No delay"; keys: "D" }
                    }
                    IconButton {
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        icon: "more_vert"
                        Tooltip { text: "More" }
                    }
                }
                Fab {
                    anchors.verticalCenter: parent.verticalCenter
                    shown: page.shown
                    size: page.bigFab ? "m" : "s"
                    role: page.vibrant ? "tertiary" : "primary"
                    icon: page.mode === "video" ? "videocam" : "photo_camera"
                    // recording: the rounded square morphs into a red circle with a stop icon (toggle FAB)
                    checked: page.recording
                    checkedRole: "error"
                    checkedIcon: "stop"
                    onClicked: { if (page.mode === "video" || page.recording) page.recording = !page.recording }
                    Tooltip { text: page.recording ? "Stop recording" : page.mode === "video" ? "Record" : "Capture"; keys: "Enter" }
                }
            }
        }
    }
}
