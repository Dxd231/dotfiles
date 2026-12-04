import QtQuick
import qs
import qs.Components
import qs.Services

// Remove Background modal card (Quick Actions -> "Remove background…").
// Lets the user pick a rembg model (showing which models are already cached on disk vs downloaded on
// first run), toggle edge color decontamination (-dc), and optionally replace the original (Trash-backed).
Item {
    id: card

    property bool open: false
    property var paths: []
    property var tab: null
    signal closed()

    property string modelId: MediaTools.rmbgModel
    property bool decontaminate: MediaTools.rmbgDecontaminate
    property bool replace: MediaTools.rmbgReplace

    readonly property string itemsText: paths.length === 1 ? "“" + paths[0].split("/").pop() + "”" : paths.length + " images"
    readonly property bool selectedCached: MediaTools.isModelCached(modelId)

    function show(ps, ownerTab) {
        paths = ps || [];
        tab = ownerTab || null;
        MediaTools.refreshCaps();
        modelId = MediaTools.rmbgModel || "bria-rmbg";
        decontaminate = MediaTools.rmbgDecontaminate;
        replace = MediaTools.rmbgReplace;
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
        MediaTools.setRmbgModel(modelId);
        MediaTools.rmbgDecontaminate = decontaminate;
        MediaTools.rmbgReplace = replace;
        const ps = paths.slice();
        const t = tab;
        const m = modelId;
        const dc = decontaminate;
        const rep = replace;
        close();
        MediaTools.run("img_rmbg", ps, { model: m, decontaminate: dc, replace: rep }, t);
    }

    visible: box.opacity > 0.01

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
        width: Math.min(460, card.width - 32)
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
            spacing: 16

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
                        name: "auto_awesome"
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
                        text: "Remove background"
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

            // Model selector connected list
            Column {
                width: parent.width
                spacing: 6
                StyledText {
                    x: 4
                    role: "titleSmall"
                    preset: "eyebrow"
                    emphasized: true
                    color: Colors.primary
                    text: "Model"
                }
                Column {
                    width: parent.width
                    spacing: 2
                    Repeater {
                        model: MediaTools.rmbgModels
                        delegate: Clickable {
                            id: mRow
                            required property var modelData
                            required property int index
                            readonly property bool selected: card.modelId === modelData.id
                            readonly property bool cached: MediaTools.isModelCached(modelData.id)
                            readonly property bool first: index === 0
                            readonly property bool last: index === MediaTools.rmbgModels.length - 1
                            width: parent.width
                            height: 56
                            color: selected ? Colors.primary_container : Colors.surface_container_high
                            contentColor: selected ? Colors.on_primary_container : Colors.on_surface
                            restRadius: Motion.shapeExtraSmall
                            pressedRadius: Motion.shapeExtraSmall
                            SpringValue {
                                id: mTopR
                                target: mRow.selected ? Motion.shapeLarge : mRow.first ? Motion.shapeLarge : Motion.shapeExtraSmall
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.2
                            }
                            SpringValue {
                                id: mBotR
                                target: mRow.selected ? Motion.shapeLarge : mRow.last ? Motion.shapeLarge : Motion.shapeExtraSmall
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.2
                            }
                            topLeftRadius: mTopR.value
                            topRightRadius: mTopR.value
                            bottomLeftRadius: mBotR.value
                            bottomRightRadius: mBotR.value
                            onClicked: card.modelId = mRow.modelData.id

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 14
                                spacing: 10
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - badge.width - checkSlot.width - 20
                                    spacing: 1
                                    StyledText {
                                        width: parent.width
                                        role: "bodyLarge"
                                        emphasized: mRow.selected
                                        color: mRow.selected ? Colors.on_primary_container : Colors.on_surface
                                        text: mRow.modelData.label
                                    }
                                    StyledText {
                                        width: parent.width
                                        role: "bodySmall"
                                        color: mRow.selected ? Colors.on_primary_container : Colors.on_surface_variant
                                        opacity: mRow.selected ? 0.85 : 1
                                        elide: Text.ElideRight
                                        text: mRow.modelData.note
                                    }
                                }
                                Rectangle {
                                    id: badge
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 24
                                    width: badgeTxt.implicitWidth + 16
                                    radius: height / 2
                                    color: mRow.cached
                                        ? (mRow.selected ? Colors.primary : Colors.secondary_container)
                                        : (mRow.selected ? Colors.surface_container : Colors.surface_container_highest)
                                    StyledText {
                                        id: badgeTxt
                                        anchors.centerIn: parent
                                        role: "labelSmall"
                                        preset: "badge"
                                        emphasized: mRow.cached
                                        color: mRow.cached
                                            ? (mRow.selected ? Colors.on_primary : Colors.on_secondary_container)
                                            : Colors.on_surface_variant
                                        text: mRow.cached ? "Ready" : "Download"
                                    }
                                }
                                Item {
                                    id: checkSlot
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 20
                                    height: 20
                                    Icon {
                                        anchors.centerIn: parent
                                        visible: mRow.selected
                                        name: "check"
                                        size: 20
                                        color: Colors.on_primary_container
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Options connected list
            Column {
                width: parent.width
                spacing: 2
                Rectangle {
                    width: parent.width
                    height: 54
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
                            width: parent.width - dcSw.width - 12
                            StyledText { role: "bodyLarge"; color: Colors.on_surface; text: "Clean soft edges" }
                            StyledText { role: "bodySmall"; color: Colors.on_surface_variant; text: "Remove background color fringing" }
                        }
                        Switch {
                            id: dcSw
                            anchors.verticalCenter: parent.verticalCenter
                            checked: card.decontaminate
                            onToggled: card.decontaminate = !card.decontaminate
                        }
                    }
                }
                Rectangle {
                    width: parent.width
                    height: 54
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

            // Footer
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
                    icon: "auto_awesome"
                    text: card.paths.length > 1 ? "Remove BG (" + card.paths.length + ")" : "Remove BG"
                    onClicked: card.submit()
                }
            }
        }
    }
}
