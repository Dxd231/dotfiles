pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services
import "AnnotatePalette.js" as Pal

// Bottom-centre floating M3E toolbar pill + detached Save/Snap FAB + Style Flyout + Overflow MenuGroup.
Item {
    id: root

    property bool shown: true
    property bool textChip: true
    property bool styleOpen: false
    property bool menuOpen: false
    signal requestClose()

    readonly property bool isLive: Annotate.mode === "live"
    readonly property bool isMarkup: Annotate.mode === "markup"
    readonly property color activeColor: Qt.color(Pal.resolveColor(Annotate.color, Colors.primary))
    readonly property bool anyPopoverOpen: styleOpen || menuOpen

    // Exposed targets for AnnotateView's Live click-through Region mask
    readonly property alias dockTarget: dockRow
    readonly property Item styleFlyoutTarget: styleOpen ? styleFlyout : null
    readonly property Item overflowMenuTarget: menuOpen ? overflowMenu : null

    onStyleOpenChanged: if (styleOpen) menuOpen = false
    onMenuOpenChanged: if (menuOpen) styleOpen = false
    onShownChanged: if (!shown) { styleOpen = false; menuOpen = false; }

    function closePopovers() {
        styleOpen = false;
        menuOpen = false;
    }

    anchors.fill: parent

    // Click outside popovers closes them (only when a popover is open; doesn't block normal canvas when closed)
    MouseArea {
        anchors.fill: parent
        visible: root.anyPopoverOpen
        onPressed: root.closePopovers()
    }

    // ---- Pop-up Style Flyout (vivid marker palette + 4 stroke widths + text chip toggle) ----
    Item {
        id: styleFlyout
        width: styleCol.implicitWidth + 32
        height: styleCol.implicitHeight + 28
        x: {
            const pt = styleTrigger.mapToItem(root, styleTrigger.width / 2, 0);
            return Math.max(16, Math.min(root.width - width - 16, Math.round(pt.x - width / 2)));
        }
        y: dockRow.y - height - 12
        visible: styleS.value > 0.01
        opacity: Math.min(1, styleS.value * 1.4)
        scale: 0.92 + 0.08 * styleS.value
        transformOrigin: Item.Bottom

        SpringValue {
            id: styleS
            target: root.styleOpen ? 1 : 0
            stiffness: root.styleOpen ? 600 : 900
            ratio: root.styleOpen ? 0.78 : 1.0
            epsilon: 0.003
            Component.onCompleted: value = target
        }

        Elevation {
            anchors.fill: styleCard
            radius: styleCard.radius
            level: 3
        }

        Rectangle {
            id: styleCard
            anchors.fill: parent
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: styleCol
                anchors.centerIn: parent
                spacing: 14

                // Swatches row
                Row {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 8

                    Repeater {
                        model: Pal.swatches

                        delegate: Clickable {
                            id: swatchBtn
                            required property var modelData
                            readonly property bool selected: Annotate.color === modelData.id
                            readonly property color swatchCol: modelData.hex !== "" ? Qt.color(modelData.hex) : Colors.primary

                            width: 32
                            height: 32
                            color: swatchCol
                            contentColor: Pal.contrastOn(swatchCol)
                            restRadius: selected ? Motion.shapeSmall : height / 2
                            pressedRadius: Motion.shapeExtraSmall
                            onClicked: Annotate.setColor(modelData.id)

                            Icon {
                                anchors.centerIn: parent
                                visible: swatchBtn.selected || swatchBtn.modelData.id === ""
                                name: swatchBtn.selected ? "check" : "auto_awesome"
                                size: swatchBtn.selected ? 18 : 16
                                color: swatchBtn.contentColor
                            }

                            Tooltip { text: swatchBtn.modelData.name }
                        }
                    }
                }

                // Stroke width connected segments (2 / 4 / 8 / 14 px)
                Row {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 2

                    Repeater {
                        model: Pal.widths

                        delegate: Clickable {
                            id: wBtn
                            required property real modelData
                            required property int index
                            readonly property bool selected: Math.abs(Annotate.width - modelData) < 0.5
                            readonly property bool isFirst: index === 0
                            readonly property bool isLast: index === Pal.widths.length - 1

                            width: 52
                            height: 36
                            color: selected ? Colors.secondary_container : Colors.surface_container_highest
                            contentColor: selected ? Colors.on_secondary_container : Colors.on_surface_variant
                            topLeftRadius: selected ? height / 2 : (isFirst ? height / 2 : Motion.shapeSmall)
                            bottomLeftRadius: topLeftRadius
                            topRightRadius: selected ? height / 2 : (isLast ? height / 2 : Motion.shapeSmall)
                            bottomRightRadius: topRightRadius
                            onClicked: Annotate.setWidth(modelData)

                            Rectangle {
                                anchors.centerIn: parent
                                width: Math.min(20, Math.max(4, wBtn.modelData + 2))
                                height: width
                                radius: width / 2
                                color: wBtn.contentColor
                            }

                            Tooltip { text: wBtn.modelData + " px"; keys: String(wBtn.index + 1) }
                        }
                    }
                }

                // Text pill chip toggle (shown when Text tool is active)
                RowLayout {
                    visible: Annotate.tool === "text"
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: "Text pill"
                        font.family: Typography.family
                        font.pixelSize: Typography.labelLarge
                        font.weight: Font.Medium
                        color: Colors.on_surface_variant
                        renderType: Text.QtRendering
                        Layout.fillWidth: true
                    }

                    Clickable {
                        width: 48
                        height: 28
                        restRadius: height / 2
                        pressedRadius: height / 2
                        color: root.textChip ? Colors.primary : Colors.surface_container_highest
                        contentColor: root.textChip ? Colors.on_primary : Colors.on_surface_variant
                        onClicked: root.textChip = !root.textChip

                        Rectangle {
                            width: root.textChip ? 20 : 14
                            height: width
                            radius: width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            x: root.textChip ? (parent.width - width - 4) : 6
                            color: root.textChip ? Colors.on_primary : Colors.outline
                            Behavior on x { NumberAnimation { duration: Motion.expressiveFastSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial } }
                            Behavior on width { NumberAnimation { duration: Motion.expressiveFastSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial } }
                        }

                        Tooltip { text: root.textChip ? "Disable text pill background" : "Enable text pill background" }
                    }
                }
            }
        }
    }

    // ---- Overflow MenuGroup (Copy, Clear, Live Fade, Close) ----
    Column {
        id: overflowMenu
        spacing: 2
        width: 216
        x: Math.max(16, Math.min(root.width - width - 16, dockRow.x + dockRow.width - width - 64))
        y: dockRow.y - height - 12
        visible: menuS.value > 0.01
        opacity: Math.min(1, menuS.value * 1.4)
        scale: 0.92 + 0.08 * menuS.value
        transformOrigin: Item.BottomRight

        SpringValue {
            id: menuS
            target: root.menuOpen ? 1 : 0
            stiffness: root.menuOpen ? 600 : 900
            ratio: root.menuOpen ? 0.78 : 1.0
            epsilon: 0.003
            Component.onCompleted: value = target
        }

        MenuGroup {
            width: overflowMenu.width
            position: "first"

            MenuItem {
                grouped: true
                width: parent.width
                position: "first"
                icon: "content_copy"
                text: "Copy"
                key: "Ctrl+C"
                enabled: !Annotate.busy
                onClicked: {
                    root.menuOpen = false;
                    Annotate.copy();
                }
            }
            MenuItem {
                grouped: true
                width: parent.width
                position: "last"
                icon: "delete_sweep"
                text: "Clear all"
                tone: "error"
                enabled: Annotate.items.length > 0 || Annotate.crop !== null
                onClicked: {
                    root.menuOpen = false;
                    Annotate.clear();
                }
            }
        }

        MenuGroup {
            visible: root.isLive
            width: overflowMenu.width
            position: "middle"

            Repeater {
                model: Pal.fadeOptions
                delegate: MenuItem {
                    required property var modelData
                    required property int index
                    grouped: true
                    width: overflowMenu.width
                    position: index === 0 ? "first" : index === Pal.fadeOptions.length - 1 ? "last" : "middle"
                    icon: "timer"
                    text: "Fade: " + modelData.label
                    selected: Annotate.fadeSecs === modelData.secs
                    onClicked: {
                        Annotate.setFade(modelData.secs);
                        root.menuOpen = false;
                    }
                }
            }
        }

        MenuGroup {
            width: overflowMenu.width
            position: "last"

            MenuItem {
                grouped: true
                width: parent.width
                position: "only"
                icon: "close"
                text: "Close"
                key: "Esc"
                onClicked: {
                    root.menuOpen = false;
                    root.requestClose();
                }
            }
        }
    }

    // ---- Helper component for toolbar tool buttons (stays circular when checked per M3E layout.md) ----
    component ToolBtn: IconButton {
        required property string toolId
        readonly property var meta: Pal.toolMeta[toolId] || ({ icon: "edit", label: toolId, key: "" })
        icon: meta.icon
        size: "s"
        checkable: true
        checked: Annotate.tool === toolId
        style: checked ? "tonal" : "standard"
        checkedRadius: height / 2
        onClicked: Annotate.setTool(toolId)

        Tooltip { text: parent.meta.label; keys: parent.meta.key }
    }

    // ---- Floating M3E Toolbar + Detached Save/Snap FAB ----
    Row {
        id: dockRow
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 20
        spacing: 8

        Toolbar {
            id: bar
            withFab: true
            shown: root.shown
            anchors.verticalCenter: parent.verticalCenter

            // Group 1: Pointer & strokes
            ToolBtn { toolId: "select" }
            ToolBtn { toolId: "pen" }
            ToolBtn { toolId: "highlight" }
            ToolBtn { toolId: "arrow" }
            ToolBtn { toolId: "line" }

            Item { width: 8; height: 1 }

            // Group 2: Shapes & annotations
            ToolBtn { toolId: "rect" }
            ToolBtn { toolId: "ellipse" }
            ToolBtn { toolId: "text" }
            ToolBtn { toolId: "step" }

            Item { width: 8; height: 1 }

            // Group 3: Redact, erase, crop
            ToolBtn { toolId: "blur" }
            ToolBtn { toolId: "pixelate" }
            ToolBtn { toolId: "eraser" }
            ToolBtn {
                toolId: "crop"
                visible: root.isMarkup
            }

            Item { width: 8; height: 1 }

            // Group 4: Style swatch, undo/redo, live click-through, overflow
            Clickable {
                id: styleTrigger
                width: 40
                height: 40
                restRadius: height / 2
                pressedRadius: Motion.shapeSmall
                color: root.styleOpen ? Colors.secondary_container : "transparent"
                contentColor: root.styleOpen ? Colors.on_secondary_container : Colors.on_surface_variant
                onClicked: root.styleOpen = !root.styleOpen

                // Live color & stroke-size indicator dot
                Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(22, Math.max(12, Annotate.width + 10))
                    height: width
                    radius: width / 2
                    color: root.activeColor
                }

                Tooltip { text: "Color & stroke" }
            }

            IconButton {
                icon: "undo"
                size: "s"
                enabled: Annotate.canUndo
                onClicked: Annotate.undo()
                Tooltip { text: "Undo"; keys: "Ctrl+Z" }
            }

            IconButton {
                icon: "redo"
                size: "s"
                enabled: Annotate.canRedo
                onClicked: Annotate.redo()
                Tooltip { text: "Redo"; keys: "Ctrl+Shift+Z" }
            }

            // Live mode only: Click-through toggle
            IconButton {
                visible: root.isLive
                icon: Annotate.clickThrough ? "ads_click" : "do_not_touch"
                size: "s"
                checkable: true
                checked: Annotate.clickThrough
                style: checked ? "filled" : "standard"
                checkedRadius: height / 2
                onClicked: Annotate.toggleClickThrough()
                Tooltip {
                    text: Annotate.clickThrough ? "Click-through on" : "Click-through off"
                    keys: "Super+Ctrl+A"
                }
            }

            IconButton {
                icon: "more_vert"
                size: "s"
                checkable: true
                checked: root.menuOpen
                style: checked ? "tonal" : "standard"
                checkedRadius: height / 2
                onClicked: root.menuOpen = !root.menuOpen
                Tooltip { text: "More actions" }
            }
        }

        // Detached primary action FAB (Save in Markup, Snapshot in Live)
        Fab {
            id: actionFab
            anchors.verticalCenter: parent.verticalCenter
            shown: root.shown
            size: "s"
            role: "primary"
            icon: root.isLive ? "photo_camera" : "save"
            enabled: !Annotate.busy
            onClicked: {
                root.closePopovers();
                if (root.isLive)
                    Annotate.snapshot();
                else
                    Annotate.save(false);
            }

            Tooltip {
                text: root.isLive ? "Save snapshot" : "Save image"
                keys: "Ctrl+S"
            }
        }
    }
}
