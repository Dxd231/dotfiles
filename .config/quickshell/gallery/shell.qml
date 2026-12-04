//@ pragma AppId qs-gallery
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import qs
import qs.Components

// Shape gallery: the real M3 Expressive shapes (Components/MaterialShapes.js, the androidx port) the shell
// draws with. Its own instance: qs -n -p ~/.config/quickshell/gallery/shell.qml
// Tabs: every shape (filter, size, renderer), a morph bench (MaterialShape next to the shell's MorphShape at
// its spin fit, spring play, scrub, re-target), the loading indicator, image masks and Fit (lopsided shapes
// mocked up in the places they might go, beside today's look).
ShellRoot {
    id: root

    property string tab: "shapes"
    property string filter: "all"      // all | symmetric | lopsided
    property int cellSize: 96
    property bool msaa: false
    property string shapeA: "heart"
    property string shapeB: "pill"

    readonly property var names: Shapes.m3Names
    readonly property var shown: names.filter(n => filter === "all" || (filter === "lopsided") === Shapes.info(n).lopsided)

    function tagOf(n) {
        const i = Shapes.info(n);
        return Shapes.m3Extras.indexOf(n) >= 0 ? "shell extra" : i.lopsided ? "lopsided" : i.sym === 0 ? "round" : i.sym + "-fold";
    }

    // QS_GALLERY_SHOT=<dir>: grab every tab to <dir>/<tab>.png and quit (headless checks)
    Timer {
        id: shot
        property var tabs: ["shapes", "morph", "indicator", "masks", "fit", "toolbar", "tooltips"]
        property int at: 0
        readonly property string dir: Quickshell.env("QS_GALLERY_SHOT") || ""
        running: dir !== ""
        interval: 1500
        onTriggered: {
            const name = tabs[at];
            page.grabToImage(r => {
                r.saveToFile(dir + "/" + name + ".png");
                if (++at >= tabs.length) {
                    Qt.quit();
                    return;
                }
                root.tab = tabs[at];
                if (tabs[at] === "morph")
                    play.jump(0.5);
                restart();
            });
        }
    }

    FloatingWindow {
        id: win
        title: "Shapes — M3 Expressive"
        implicitWidth: 1200
        implicitHeight: 820
        color: Colors.surface
        onClosed: Qt.quit()

        Item {
            id: page
            anchors.fill: parent

            // header: title + tab group
            Row {
                id: header
                x: 32
                y: 24
                spacing: 24
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "headlineMedium"
                    emphasized: true
                    text: "Shapes"
                }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Repeater {
                        model: [["shapes", "Shapes", "category"], ["morph", "Morph", "animation"], ["indicator", "Loading", "progress_activity"], ["masks", "Masks", "image"], ["fit", "Fit", "dashboard"], ["toolbar", "Toolbar", "toolbar"], ["tooltips", "Tooltips", "tooltip"]]
                        ConnectedButton {
                            required property var modelData
                            required property int index
                            text: modelData[1]
                            icon: modelData[2]
                            position: index === 0 ? "first" : index === 6 ? "last" : "middle"
                            selected: root.tab === modelData[0]
                            onClicked: root.tab = modelData[0]
                        }
                    }
                }
            }

            // ---- Shapes ----
            Item {
                id: shapesPage
                anchors.fill: parent
                anchors.topMargin: 88
                visible: root.tab === "shapes"
                Appear { shown: shapesPage.visible }

                Row {
                    id: tools
                    x: 32
                    spacing: 16
                    Row {
                        spacing: 8
                        Repeater {
                            model: [["all", "All"], ["symmetric", "Symmetric"], ["lopsided", "Lopsided"]]
                            Chip {
                                required property var modelData
                                kind: "filter"
                                text: modelData[1]
                                selected: root.filter === modelData[0]
                                onClicked: root.filter = modelData[0]
                            }
                        }
                    }
                    Row {
                        spacing: 2
                        Repeater {
                            model: [24, 48, 96, 180]
                            ConnectedButton {
                                required property var modelData
                                required property int index
                                text: modelData + " px"
                                showCheck: false
                                position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                                selected: root.cellSize === modelData
                                onClicked: root.cellSize = modelData
                            }
                        }
                    }
                    Row {
                        spacing: 2
                        ConnectedButton {
                            text: "Curve"
                            showCheck: false
                            position: "first"
                            selected: !root.msaa
                            onClicked: root.msaa = false
                        }
                        ConnectedButton {
                            text: "MSAA"
                            showCheck: false
                            position: "last"
                            selected: root.msaa
                            onClicked: root.msaa = true
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        text: "Click = morph A · right-click = morph B"
                    }
                }

                Flickable {
                    anchors.fill: parent
                    anchors.topMargin: 56
                    contentHeight: flow.height + 32
                    clip: true
                    Flow {
                        id: flow
                        x: 32
                        width: parent.width - 64
                        spacing: 12
                        Repeater {
                            model: root.shown
                            Clickable {
                                id: cell
                                required property string modelData
                                required property int index
                                readonly property bool picked: root.shapeA === modelData || root.shapeB === modelData
                                width: Math.max(132, root.cellSize + 36)
                                height: root.cellSize + 72
                                restRadius: Motion.shapeLarge
                                color: picked ? Colors.secondary_container : Colors.surface_container
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: m => {
                                    if (m.button === Qt.RightButton)
                                        root.shapeB = modelData;
                                    else
                                        root.shapeA = modelData;
                                }
                                Appear { delay: Math.min(cell.index, 20) * 12 }

                                MaterialShape {
                                    id: glyph
                                    x: (parent.width - width) / 2
                                    y: 18
                                    width: root.cellSize
                                    height: root.cellSize
                                    shape: cell.modelData
                                    color: cell.picked ? Colors.on_secondary_container : Colors.primary
                                    rendererType: root.msaa ? Shape.GeometryRenderer : Shape.CurveRenderer
                                    layer.enabled: root.msaa
                                    layer.samples: 4
                                }
                                Column {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 10
                                    StyledText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        role: "labelLarge"
                                        emphasized: true
                                        text: cell.modelData
                                    }
                                    StyledText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        role: "labelSmall"
                                        color: Colors.on_surface_variant
                                        text: (root.shapeA === cell.modelData ? "A · " : root.shapeB === cell.modelData ? "B · " : "") + root.tagOf(cell.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- Morph ----
            Item {
                id: morphPage
                anchors.fill: parent
                anchors.topMargin: 88
                visible: root.tab === "morph"
                Appear { shown: morphPage.visible }

                property bool toggled: false

                SpringValue {
                    id: play
                    stiffness: 200
                    ratio: 0.6
                    epsilon: 0.002
                }

                Row {
                    id: stage
                    x: 32
                    spacing: 16
                    Repeater {
                        model: [["M3 morph (androidx)", "real"], ["MorphShape (shell, spin fit)", "old"], ["Re-target on toggle", "auto"]]
                        Rectangle {
                            id: panel
                            required property var modelData
                            width: 360
                            height: 400
                            radius: Motion.shapeExtraLarge
                            color: Colors.surface_container
                            StyledText {
                                x: 24
                                y: 20
                                role: "titleMedium"
                                emphasized: true
                                text: panel.modelData[0]
                            }
                            MaterialShape {
                                visible: panel.modelData[1] === "real"
                                anchors.centerIn: parent
                                width: 240
                                height: 240
                                manual: true
                                fromShape: root.shapeA
                                shape: root.shapeB
                                progress: play.value
                                color: Colors.primary
                            }
                            Item {
                                visible: panel.modelData[1] === "old"
                                anchors.centerIn: parent
                                width: 240
                                height: 240
                                readonly property bool known: Shapes.hasPoly(root.shapeA) && Shapes.hasPoly(root.shapeB)
                                MorphShape {
                                    visible: parent.known
                                    anchors.fill: parent
                                    fromShape: root.shapeA
                                    shape: root.shapeB
                                    morph: play.value
                                    color: Colors.tertiary
                                }
                                StyledText {
                                    visible: !parent.known
                                    anchors.centerIn: parent
                                    width: 220
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    role: "bodyMedium"
                                    color: Colors.on_surface_variant
                                    text: "Unknown shape"
                                }
                            }
                            MaterialShape {
                                visible: panel.modelData[1] === "auto"
                                anchors.centerIn: parent
                                width: 240
                                height: 240
                                shape: morphPage.toggled ? root.shapeB : root.shapeA
                                color: Colors.secondary
                            }
                        }
                    }
                }

                Column {
                    x: 32
                    y: stage.height + 24
                    spacing: 16
                    Row {
                        spacing: 12
                        Button {
                            text: "Play A → B"
                            icon: "play_arrow"
                            onClicked: {
                                play.jump(0);
                                play.target = 1;
                            }
                        }
                        Button {
                            text: "Back"
                            icon: "replay"
                            style: "tonal"
                            onClicked: {
                                play.jump(1);
                                play.target = 0;
                            }
                        }
                        Button {
                            text: "Toggle"
                            icon: "swap_horiz"
                            style: "tonal"
                            onClicked: morphPage.toggled = !morphPage.toggled
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "bodyMedium"
                            color: Colors.on_surface_variant
                            text: "A = " + root.shapeA + " · B = " + root.shapeB + " · press Toggle again mid-morph to re-target"
                        }
                    }
                    Slider {
                        width: 1112
                        from: 0
                        to: 1
                        value: play.value
                        onMoved: v => play.jump(v)
                    }
                    // quick pickers: A on the first row, B on the second
                    Repeater {
                        model: ["A", "B"]
                        Row {
                            id: pickRow
                            required property string modelData
                            spacing: 4
                            StyledText {
                                width: 24
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleMedium"
                                emphasized: true
                                text: pickRow.modelData
                            }
                            Repeater {
                                model: root.names
                                Clickable {
                                    id: pick
                                    required property string modelData
                                    readonly property bool on: (pickRow.modelData === "A" ? root.shapeA : root.shapeB) === modelData
                                    width: 28
                                    height: 28
                                    color: on ? Colors.secondary_container : "transparent"
                                    onClicked: {
                                        if (pickRow.modelData === "A")
                                            root.shapeA = modelData;
                                        else
                                            root.shapeB = modelData;
                                    }
                                    MaterialShape {
                                        anchors.centerIn: parent
                                        width: 20
                                        height: 20
                                        shape: pick.modelData
                                        color: pick.on ? Colors.on_secondary_container : Colors.on_surface_variant
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- Loading indicator ----
            Item {
                id: indicatorPage
                anchors.fill: parent
                anchors.topMargin: 88
                visible: root.tab === "indicator"
                Appear { shown: indicatorPage.visible }

                Row {
                    x: 32
                    spacing: 16
                    Repeater {
                        model: [["LoadingIndicator (M3 spec timing)", true]]
                        Rectangle {
                            id: ipanel
                            required property var modelData
                            width: 540
                            height: 420
                            radius: Motion.shapeExtraLarge
                            color: Colors.surface_container
                            StyledText {
                                x: 24
                                y: 20
                                role: "titleMedium"
                                emphasized: true
                                text: ipanel.modelData[0]
                            }
                            Row {
                                anchors.centerIn: parent
                                spacing: 48
                                Repeater {
                                    model: [[false, 1], [true, 1], [false, 2.5], [true, 2.5]]
                                    Item {
                                        id: slot
                                        required property var modelData
                                        width: 48 * modelData[1]
                                        height: 48 * modelData[1]
                                        anchors.verticalCenter: parent.verticalCenter
                                        Loader {
                                            anchors.centerIn: parent
                                            scale: slot.modelData[1]
                                            sourceComponent: today
                                            Component {
                                                id: today
                                                LoadingIndicator { running: indicatorPage.visible; contained: slot.modelData[0] }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- Masks ----
            Item {
                id: masksPage
                anchors.fill: parent
                anchors.topMargin: 88
                visible: root.tab === "masks"
                Appear { shown: masksPage.visible }

                // QS_GALLERY_IMAGE, else the current wallpaper
                readonly property string picture: {
                    const f = Quickshell.env("QS_GALLERY_IMAGE") || wallFile.text().trim();
                    return f ? "file://" + f : "";
                }
                FileView {
                    id: wallFile
                    path: Paths.state + "/current-wallpaper"
                    printErrors: false
                }

                Flickable {
                    anchors.fill: parent
                    contentHeight: mflow.height + 32
                    clip: true
                    Flow {
                        id: mflow
                        x: 32
                        width: parent.width - 64
                        spacing: 16
                        Repeater {
                            model: masksPage.visible ? root.shown : []
                            Column {
                                id: mcell
                                required property string modelData
                                spacing: 6
                                Item {
                                    width: 160
                                    height: 160
                                    MaterialShape {
                                        id: maskShape
                                        anchors.fill: parent
                                        visible: false
                                        layer.enabled: true
                                        layer.smooth: true
                                        shape: mcell.modelData
                                        color: "white"
                                    }
                                    Item {
                                        anchors.fill: parent
                                        layer.enabled: true
                                        layer.smooth: true
                                        layer.effect: MultiEffect {
                                            maskEnabled: true
                                            maskSource: maskShape
                                            maskThresholdMin: 0.5
                                            maskSpreadAtMin: 1.0
                                        }
                                        Rectangle {
                                            anchors.fill: parent
                                            color: Colors.tertiary_container
                                        }
                                        Image {
                                            anchors.fill: parent
                                            source: masksPage.picture
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            sourceSize.width: 320
                                        }
                                    }
                                }
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "labelLarge"
                                    emphasized: true
                                    text: mcell.modelData
                                }
                            }
                        }
                    }
                }
            }

            // ---- Fit: lopsided shapes in place ----
            FitPage {
                anchors.fill: parent
                anchors.topMargin: 88
                visible: root.tab === "fit"
                Appear { shown: parent.visible }
            }

            // ---- Toolbar: the Android 16 layout pieces (Toolbar, ToolbarModes, Fab, Tooltip) ----
            ToolbarPage {
                anchors.fill: parent
                anchors.topMargin: 88
                visible: root.tab === "toolbar"
                Appear { shown: parent.visible }
            }

            // ---- Tooltips: the plain + rich tooltip pattern (Tooltip, RichTooltip) ----
            TooltipsPage {
                anchors.fill: parent
                anchors.topMargin: 88
                visible: root.tab === "tooltips"
                pinned: shot.dir !== "" && visible
                Appear { shown: parent.visible }
            }
        }
    }
}
