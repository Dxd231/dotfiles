pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services
import "../../Components/FileKind.js" as FileKind

// M3 Expressive Downloads stack grid card (3 columns, up to 12 newest files + active download progress rows).
// Keyboard arrows navigate tiles, Enter opens, Space toggles Quick Look beside the stack.
Item {
    id: gridCard

    property int selectedIndex: 0
    property bool keyNav: false

    signal fileActivated(var file)
    signal folderRequested()

    readonly property var files: Downloads.files
    readonly property var activeDownloads: Downloads.active
    readonly property int cols: 3
    readonly property real tileW: 112
    readonly property real tileH: 108
    readonly property real tileGap: 8
    readonly property int rows: Math.max(1, Math.ceil(Math.min(12, files.length) / cols))
    readonly property real activeH: activeDownloads.length > 0 ? (activeDownloads.length * 42 + 8) : 0

    implicitWidth: cols * tileW + (cols - 1) * tileGap + 24
    implicitHeight: 52 + activeH + (files.length > 0 ? rows * tileH + (rows - 1) * tileGap : 76) + 12
    width: implicitWidth
    height: implicitHeight

    function fmtBytes(b) {
        if (!b || b <= 0) return "0 B"
        const u = ["B", "KB", "MB", "GB"]
        let i = 0, v = b
        while (v >= 1024 && i < u.length - 1) { v /= 1024; i++ }
        return (v >= 10 || i === 0 ? Math.round(v) : v.toFixed(1)) + " " + u[i]
    }

    // Elevation sibling before Rectangle
    Elevation {
        anchors.fill: surface
        radius: surface.radius
        level: 3
    }

    Rectangle {
        id: surface
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_high
        antialiasing: true
        Behavior on color { ColorFade {} }

        Column {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            // Header row
            RowLayout {
                width: parent.width
                height: 32
                spacing: 8

                Icon {
                    name: "download"
                    size: 20
                    filled: true
                    color: Colors.primary
                }

                StyledText {
                    Layout.fillWidth: true
                    role: "titleSmall"
                    text: "Downloads"
                    color: Colors.on_surface
                }

                Button {
                    visible: Downloads.hasMdm && gridCard.activeDownloads.length > 0
                    text: "Manager"
                    style: "tonal"
                    size: "xs"
                    onClicked: Downloads.openMdm()
                }

                IconButton {
                    icon: "folder_open"
                    size: "xs"
                    style: "standard"
                    onClicked: gridCard.folderRequested()
                    Tooltip { text: "Open Downloads folder" }
                }
            }

            // Active downloads strip (when downloading / paused / failed)
            Column {
                visible: gridCard.activeDownloads.length > 0
                width: parent.width
                spacing: 6

                Repeater {
                    model: gridCard.activeDownloads
                    delegate: Rectangle {
                        required property var modelData
                        width: parent.width
                        height: 44
                        radius: Motion.shapeMedium
                        color: modelData.state === "failed" ? Colors.error_container : Colors.surface_container_highest

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 6
                            spacing: 8

                            Column {
                                Layout.fillWidth: true
                                spacing: 3

                                StyledText {
                                    width: parent.width
                                    role: "labelMedium"
                                    text: String(modelData.name || "Download")
                                    color: modelData.state === "failed" ? Colors.on_error_container : Colors.on_surface
                                    elide: Text.ElideMiddle
                                }

                                WavyProgress {
                                    width: parent.width
                                    thickness: 4
                                    amplitude: modelData.state === "downloading" ? 2 : 0
                                    value: modelData.total > 0 ? Math.max(0, Math.min(1, modelData.bytes / modelData.total)) : 0
                                    indeterminate: !(modelData.total > 0) && modelData.state === "downloading"
                                    waving: modelData.state === "downloading"
                                    activeColor: modelData.state === "failed" ? Colors.error : Colors.primary
                                    trackColor: modelData.state === "failed" ? Qt.alpha(Colors.on_error_container, 0.2) : Colors.secondary_container
                                }
                            }

                            StyledText {
                                role: "labelSmall"
                                text: modelData.speed > 0 ? (gridCard.fmtBytes(modelData.speed) + "/s") : String(modelData.state || "")
                                color: modelData.state === "failed" ? Colors.on_error_container : Colors.on_surface_variant
                            }

                            IconButton {
                                visible: modelData.mdmId !== undefined
                                icon: modelData.state === "downloading" ? "pause" : "play_arrow"
                                size: "xs"
                                style: "standard"
                                onClicked: {
                                    if (modelData.state === "downloading")
                                        Downloads.pause(modelData)
                                    else
                                        Downloads.resume(modelData)
                                }
                                Tooltip { text: modelData.state === "downloading" ? "Pause download" : "Resume download" }
                            }
                        }
                    }
                }
            }

            // Empty state
            Item {
                visible: gridCard.files.length === 0
                width: parent.width
                height: 68
                StyledText {
                    anchors.centerIn: parent
                    role: "bodyMedium"
                    text: "No downloads yet"
                    color: Colors.on_surface_variant
                }
            }

            // 3-column newest downloads grid
            Grid {
                visible: gridCard.files.length > 0
                width: parent.width
                columns: gridCard.cols
                spacing: gridCard.tileGap

                Repeater {
                    model: gridCard.files.slice(0, 12)
                    delegate: Clickable {
                        id: dlTile
                        required property var modelData
                        required property int index

                        readonly property bool isSelected: gridCard.keyNav && index === gridCard.selectedIndex
                        readonly property bool isImage: !modelData.isDir && FileKind.of(String(modelData.name || "")) === "image"

                        width: gridCard.tileW
                        height: gridCard.tileH
                        restRadius: Motion.shapeLarge
                        pressedRadius: Motion.shapeMedium
                        color: isSelected ? Colors.secondary_container : Colors.surface_container_highest
                        contentColor: isSelected ? Colors.on_secondary_container : Colors.on_surface
                        onClicked: gridCard.fileActivated(modelData)

                        Column {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            Rectangle {
                                width: parent.width
                                height: 60
                                radius: Motion.shapeMedium
                                color: Colors.surface_container_low
                                clip: true

                                Image {
                                    visible: dlTile.isImage
                                    anchors.fill: parent
                                    source: dlTile.isImage ? ("file://" + String(dlTile.modelData.path || "")) : ""
                                    sourceSize: Qt.size(192, 120)
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                }

                                Icon {
                                    visible: !dlTile.isImage
                                    anchors.centerIn: parent
                                    name: dlTile.modelData.isDir ? "folder" : FileKind.glyph(FileKind.of(String(dlTile.modelData.name || "")))
                                    size: 28
                                    filled: true
                                    color: dlTile.isSelected ? Colors.on_secondary_container : Colors.primary
                                }
                            }

                            StyledText {
                                width: parent.width
                                role: "labelSmall"
                                text: String(dlTile.modelData.name || "")
                                color: dlTile.contentColor
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideMiddle
                                maximumLineCount: 1
                            }
                        }
                    }
                }
            }
        }
    }
}
