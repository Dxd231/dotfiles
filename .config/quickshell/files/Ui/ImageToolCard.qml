import QtQuick
import qs
import qs.Components
import qs.Services

// Image Convert & Resize modal card (Quick Actions -> "Convert image…").
// M3E expressive dialog: cookie9 hero medallion, connected button groups for format & size,
// split-track quality slider (hidden for lossless PNG), connected option rows for Strip EXIF
// and Replace original (which trashes the source so Undo can still restore it).
Item {
    id: card

    property bool open: false
    property var paths: []
    property var tab: null
    signal closed()

    property string fmt: MediaTools.imgFormat
    property int quality: MediaTools.imgQuality
    property int maxSide: MediaTools.imgMaxSide
    property bool customSize: false
    property string customPx: "1024"
    property bool strip: MediaTools.imgStrip
    property bool replace: MediaTools.imgReplace

    readonly property var formats: [
        { id: "png",  label: "PNG" },
        { id: "jpg",  label: "JPEG" },
        { id: "webp", label: "WebP" },
        { id: "avif", label: "AVIF" },
        { id: "heic", label: "HEIC" },
        { id: "jxl",  label: "JXL" }
    ]
    readonly property var sizes: [
        { px: 0,    label: "Original" },
        { px: 1920, label: "1920" },
        { px: 1280, label: "1280" },
        { px: 640,  label: "640" },
        { px: -1,   label: "Custom" }
    ]
    readonly property string itemsText: paths.length === 1 ? "“" + paths[0].split("/").pop() + "”" : paths.length + " images"

    function show(ps, ownerTab) {
        paths = ps || [];
        tab = ownerTab || null;
        fmt = MediaTools.imgFormat;
        quality = MediaTools.imgQuality;
        maxSide = MediaTools.imgMaxSide;
        const presetHit = [0, 1920, 1280, 640].indexOf(maxSide) >= 0;
        customSize = !presetHit;
        if (customSize && maxSide > 0)
            customPx = String(maxSide);
        strip = MediaTools.imgStrip;
        replace = MediaTools.imgReplace;
        open = true;
        box.forceActiveFocus();
    }
    function close() {
        if (!open)
            return;
        open = false;
        closed();
    }
    function submit() {
        const px = customSize ? Math.max(16, Math.min(16384, parseInt(customPx, 10) || 0)) : maxSide;
        MediaTools.imgFormat = fmt;
        MediaTools.imgQuality = quality;
        MediaTools.imgMaxSide = px;
        MediaTools.imgStrip = strip;
        MediaTools.imgReplace = replace;
        const ps = paths.slice();
        const t = tab;
        close();
        MediaTools.run("img_convert", ps, {
            format: fmt,
            quality: quality,
            maxSide: px,
            strip: strip,
            replace: replace
        }, t);
    }

    visible: box.opacity > 0.01

    // dim scrim + outside click closes
    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: card.open ? 0.36 : 0
        Behavior on opacity { Fade {} }
    }
    MouseArea {
        anchors.fill: parent
        enabled: card.open
        acceptedButtons: Qt.AllButtons
        onPressed: card.close()
    }

    Rectangle {
        id: box
        width: Math.min(468, card.width - 32)
        height: Math.min(card.height - 32, hSpring.value)
        anchors.centerIn: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
        clip: true
        opacity: card.open ? 1 : 0
        Behavior on opacity { Fade {} }
        scale: sc.value
        SpringValue {
            id: sc
            target: card.open ? 1 : 0.9
            stiffness: 750
            ratio: 0.78
            epsilon: 0.001
        }
        SpringValue {
            id: hSpring
            target: col.implicitHeight + 48
            stiffness: 420
            ratio: 0.82
        }
        Elevation {
            anchors.fill: parent
            z: -1
            level: 3
            radius: parent.radius
        }
        MouseArea { anchors.fill: parent }

        focus: card.open
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Escape) {
                card.close();
                e.accepted = true;
            } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                card.submit();
                e.accepted = true;
            }
        }

        Column {
            id: col
            x: 24
            y: 24
            width: parent.width - 48
            spacing: 18

            // Header
            Row {
                width: parent.width
                spacing: 14
                ShapeBadge {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44
                    height: 44
                    shapeRest: "cookie9"
                    shapeActive: "cookie9"
                    calmRest: false
                    color: Colors.primary_container
                    Icon {
                        anchors.centerIn: parent
                        name: "transform"
                        size: 22
                        color: Colors.on_primary_container
                    }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 44 - 40 - 28
                    spacing: 2
                    StyledText {
                        width: parent.width
                        role: "headlineSmall"
                        preset: "editorial"
                        emphasized: true
                        color: Colors.on_surface
                        text: "Convert image"
                    }
                    StyledText {
                        width: parent.width
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        elide: Text.ElideMiddle
                        text: card.itemsText
                    }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "close"
                    onClicked: card.close()
                    Tooltip { text: "Close"; keys: "Esc" }
                }
            }

            // Format connected group
            Column {
                width: parent.width
                spacing: 8
                StyledText {
                    x: 4
                    role: "titleSmall"
                    preset: "eyebrow"
                    emphasized: true
                    color: Colors.primary
                    text: "Format"
                }
                Row {
                    spacing: 2
                    Repeater {
                        model: card.formats
                        delegate: ConnectedButton {
                            required property var modelData
                            required property int index
                            text: modelData.label
                            showCheck: false
                            selected: card.fmt === modelData.id
                            position: index === 0 ? "first" : index === card.formats.length - 1 ? "last" : "middle"
                            onClicked: card.fmt = modelData.id
                        }
                    }
                }
            }

            // Size presets connected group
            Column {
                width: parent.width
                spacing: 8
                StyledText {
                    x: 4
                    role: "titleSmall"
                    preset: "eyebrow"
                    emphasized: true
                    color: Colors.primary
                    text: "Max dimension"
                }
                Row {
                    spacing: 2
                    Repeater {
                        model: card.sizes
                        delegate: ConnectedButton {
                            required property var modelData
                            required property int index
                            text: modelData.label
                            showCheck: false
                            selected: modelData.px === -1 ? card.customSize : (!card.customSize && card.maxSide === modelData.px)
                            position: index === 0 ? "first" : index === card.sizes.length - 1 ? "last" : "middle"
                            onClicked: {
                                if (modelData.px === -1) {
                                    card.customSize = true;
                                } else {
                                    card.customSize = false;
                                    card.maxSide = modelData.px;
                                }
                            }
                        }
                    }
                }
                Collapse {
                    width: parent.width
                    open: card.customSize
                    Item {
                        width: parent.width
                        height: 60
                        TextField {
                            anchors.top: parent.top
                            anchors.topMargin: 4
                            width: parent.width
                            label: "Max width or height (px)"
                            text: card.customPx
                            onEdited: t => card.customPx = t.replace(/[^0-9]/g, "")
                            onAccepted: card.submit()
                        }
                    }
                }
            }

            // Quality slider (collapsed for lossless PNG)
            Collapse {
                width: parent.width
                open: card.fmt !== "png"
                Column {
                    width: parent.width
                    spacing: 6
                    Row {
                        width: parent.width
                        StyledText {
                            x: 4
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleSmall"
                            preset: "eyebrow"
                            emphasized: true
                            color: Colors.primary
                            text: "Quality"
                        }
                        Item { width: parent.width - qLabel.width - qPill.width - 8; height: 1; id: qSpacer }
                        StyledText { id: qLabel; visible: false; role: "titleSmall"; emphasized: true; text: "Quality" }
                        Rectangle {
                            id: qPill
                            height: 24
                            width: qTxt.implicitWidth + 18
                            radius: height / 2
                            color: Colors.secondary_container
                            StyledText {
                                id: qTxt
                                anchors.centerIn: parent
                                role: "labelMedium"
                                preset: "clock"
                                emphasized: true
                                color: Colors.on_secondary_container
                                text: card.quality + "%"
                            }
                        }
                    }
                    Slider {
                        width: parent.width
                        from: 10
                        to: 100
                        stepSize: 5
                        size: "s"
                        value: card.quality
                        valueIndicator: true
                        valueText: card.quality + "%"
                        onMoved: v => card.quality = Math.round(v)
                    }
                }
            }

            // Options connected list
            Column {
                width: parent.width
                spacing: 2
                Rectangle {
                    width: parent.width
                    height: 58
                    color: Colors.surface_container_high
                    topLeftRadius: Motion.shapeLarge
                    topRightRadius: Motion.shapeLarge
                    bottomLeftRadius: Motion.shapeExtraSmall
                    bottomRightRadius: Motion.shapeExtraSmall
                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 14
                        spacing: 12
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - stripSw.width - 12
                            spacing: 1
                            StyledText { role: "bodyLarge"; color: Colors.on_surface; text: "Strip metadata" }
                            StyledText { role: "bodySmall"; color: Colors.on_surface_variant; text: "Remove EXIF, GPS, and camera tags" }
                        }
                        Switch {
                            id: stripSw
                            anchors.verticalCenter: parent.verticalCenter
                            checked: card.strip
                            onToggled: card.strip = !card.strip
                        }
                    }
                }
                Rectangle {
                    width: parent.width
                    height: 58
                    color: Colors.surface_container_high
                    topLeftRadius: Motion.shapeExtraSmall
                    topRightRadius: Motion.shapeExtraSmall
                    bottomLeftRadius: Motion.shapeLarge
                    bottomRightRadius: Motion.shapeLarge
                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 14
                        spacing: 12
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - repSw.width - 12
                            spacing: 1
                            StyledText { role: "bodyLarge"; color: Colors.on_surface; text: "Replace original" }
                            StyledText { role: "bodySmall"; color: Colors.on_surface_variant; text: "Moves original to Trash (Undo restores it)" }
                        }
                        Switch {
                            id: repSw
                            anchors.verticalCenter: parent.verticalCenter
                            checked: card.replace
                            onToggled: card.replace = !card.replace
                        }
                    }
                }
            }

            // Footer actions
            Row {
                anchors.right: parent.right
                spacing: 8
                Button {
                    style: "text"
                    text: "Cancel"
                    onClicked: card.close()
                }
                Button {
                    style: "filled"
                    icon: "transform"
                    text: card.paths.length > 1 ? "Convert " + card.paths.length : "Convert"
                    onClicked: card.submit()
                }
            }
        }
    }
}
