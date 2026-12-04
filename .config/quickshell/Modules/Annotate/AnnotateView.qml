pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services
import "AnnotatePalette.js" as Pal

// Screen Annotate overlay: Markup (edit a screenshot over a dimmed backdrop) & Live (draw over the desktop).
// Wrapped in Lazy in shell.qml; unmapped while idle and strictly invisible during Annotate.hiding (grim snapshot).
PanelWindow {
    id: win

    property bool armed: true
    property bool discardOpen: false
    readonly property bool active: Annotate.want && armed
    readonly property bool isMarkup: Annotate.mode === "markup"
    readonly property bool isLive: Annotate.mode === "live"
    readonly property bool isDirty: Annotate.items.length > 0 || Annotate.crop !== null
    readonly property real sw: win.screen ? win.screen.width : win.width
    readonly property real sh: win.screen ? win.screen.height : win.height

    function requestClose() {
        if (canvasItem.textEditing) {
            canvasItem.commitText();
            return;
        }
        if (isMarkup && isDirty) {
            toolbarItem.closePopovers();
            discardOpen = true;
        } else {
            Annotate.close();
        }
    }

    screen: Quickshell.screens.find(s => s.name === Annotate.monitor.name) ?? Quickshell.screens[0]
    WlrLayershell.namespace: "quickshell:annotate"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: active && !(isLive && Annotate.clickThrough) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    // Must be fully invisible while Annotate.hiding (grim reads the live screen underneath)
    visible: !Annotate.hiding && (active || openS.value > 0.01)

    // In Live click-through mode, only the floating toolbar + open flyouts receive pointer events
    mask: (win.isLive && Annotate.clickThrough) ? liveClickThroughMask : null
    Region {
        id: liveClickThroughMask
        item: toolbarItem.dockTarget
        Region { item: toolbarItem.styleFlyoutTarget }
        Region { item: toolbarItem.overflowMenuTarget }
    }

    // Smooth 100 Hz spatial open/close reveal
    SpringValue {
        id: openS
        target: win.active ? 1 : 0
        stiffness: win.active ? 420 : 750
        ratio: win.active ? 0.82 : 1.0
        epsilon: 0.003
        Component.onCompleted: value = target
    }

    onActiveChanged: {
        if (active) {
            discardOpen = false;
            keyScope.forceActiveFocus();
        } else {
            discardOpen = false;
            canvasItem.cancelText();
            canvasItem.cancelDraft();
        }
    }

    // Fitted canvas geometry in Markup mode (leaves room for bottom floating toolbar + comfortable breathing margin)
    readonly property real markupPadX: 56
    readonly property real markupPadTop: 40
    readonly property real markupPadBottom: 112
    readonly property real availW: Math.max(120, sw - markupPadX * 2)
    readonly property real availH: Math.max(120, sh - markupPadTop - markupPadBottom)
    readonly property real docW: Math.max(1, Annotate.w)
    readonly property real docH: Math.max(1, Annotate.h)
    readonly property real fitScale: isMarkup ? Math.min(1.0, availW / docW, availH / docH) : 1.0
    readonly property real canvasW: isMarkup ? Math.round(docW * fitScale) : sw
    readonly property real canvasH: isMarkup ? Math.round(docH * fitScale) : sh
    readonly property real canvasX: isMarkup ? Math.round((sw - canvasW) / 2) : 0
    readonly property real canvasY: isMarkup ? Math.round(markupPadTop + (availH - canvasH) / 2) : 0

    // Root scene container
    Item {
        id: scene
        anchors.fill: parent
        opacity: Math.min(1, openS.value * 1.4)

        // Markup: full-screen dimmed scrim (flat tonal, no gradient)
        Rectangle {
            anchors.fill: parent
            visible: win.isMarkup
            color: Qt.alpha(Colors.scrim, 0.78)
            MouseArea { anchors.fill: parent }
        }

        // Markup: elevation sibling BEFORE the canvas frame (never clipped)
        Elevation {
            visible: win.isMarkup
            x: canvasFrame.x
            y: canvasFrame.y
            width: canvasFrame.width
            height: canvasFrame.height
            radius: canvasFrame.radius
            level: 4
        }

        // Canvas stage (centred rounded card in Markup; full-screen transparent in Live)
        Rectangle {
            id: canvasFrame
            x: win.canvasX
            y: win.canvasY
            width: win.canvasW
            height: win.canvasH
            radius: win.isMarkup ? Motion.shapeLarge : 0
            color: win.isMarkup ? Colors.surface_container_lowest : "transparent"
            clip: win.isMarkup
            scale: win.isMarkup ? (0.95 + 0.05 * openS.value) : 1.0

            // Base screenshot image (Markup only)
            Image {
                id: baseImg
                anchors.fill: parent
                visible: win.isMarkup && Annotate.base !== ""
                source: win.isMarkup && Annotate.base !== "" ? ("file://" + Annotate.base) : ""
                fillMode: Image.Stretch
                smooth: true
                asynchronous: false
                cache: false
            }

            // Document-space drawing & items layer
            AnnotateCanvas {
                id: canvasItem
                anchors.fill: parent
                docW: win.docW
                docH: win.docH
                fitScale: win.fitScale
                baseImage: win.isMarkup ? baseImg : null
                textChip: toolbarItem.textChip
                interactive: win.active && !win.discardOpen && !(win.isLive && Annotate.clickThrough) && !toolbarItem.anyPopoverOpen
            }
        }

        // Floating M3E toolbar + detached Save/Snap FAB + Style Flyout + Overflow MenuGroup
        AnnotateToolbar {
            id: toolbarItem
            shown: win.active && !win.discardOpen
            onRequestClose: win.requestClose()
        }

        // Markup discard confirm dialog (on Escape / Close when there are unsaved changes)
        Item {
            id: discardBackdrop
            anchors.fill: parent
            visible: discardS.value > 0.01
            opacity: Math.min(1, discardS.value * 1.4)

            SpringValue {
                id: discardS
                target: win.discardOpen ? 1 : 0
                stiffness: win.discardOpen ? 520 : 850
                ratio: win.discardOpen ? 0.82 : 1.0
                epsilon: 0.003
                Component.onCompleted: value = target
            }

            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colors.scrim, 0.45)
                MouseArea {
                    anchors.fill: parent
                    onClicked: win.discardOpen = false
                }
            }

            Elevation {
                anchors.fill: discardCard
                radius: discardCard.radius
                level: 4
            }

            Rectangle {
                id: discardCard
                anchors.centerIn: parent
                width: 340
                height: discardCol.implicitHeight + 48
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high
                scale: 0.92 + 0.08 * discardS.value

                MouseArea { anchors.fill: parent }

                Column {
                    id: discardCol
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 24 }
                    spacing: 12

                    Text {
                        text: "Discard edits?"
                        font.family: Typography.family
                        font.pixelSize: Typography.headlineSmall
                        font.weight: Font.DemiBold
                        color: Colors.on_surface
                        renderType: Text.QtRendering
                    }

                    Text {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: "Your unsaved markup changes will be lost."
                        font.family: Typography.family
                        font.pixelSize: Typography.bodyMedium
                        color: Colors.on_surface_variant
                        renderType: Text.QtRendering
                    }

                    Row {
                        anchors.right: parent.right
                        spacing: 8
                        topPadding: 8

                        Button {
                            text: "Cancel"
                            style: "text"
                            size: "s"
                            onClicked: win.discardOpen = false
                        }

                        Button {
                            text: "Discard"
                            style: "tonal"
                            size: "s"
                            onClicked: {
                                win.discardOpen = false;
                                Annotate.close();
                            }
                        }

                        Button {
                            text: "Save"
                            style: "filled"
                            size: "s"
                            onClicked: {
                                win.discardOpen = false;
                                Annotate.save(false);
                            }
                        }
                    }
                }
            }
        }

        // Keyboard shortcuts scope
        Item {
            id: keyScope
            focus: win.active
            Keys.onPressed: event => {
                if (!win.active)
                    return;
                const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                const shift = (event.modifiers & Qt.ShiftModifier) !== 0;

                if (event.key === Qt.Key_Escape) {
                    if (win.discardOpen) {
                        win.discardOpen = false;
                    } else if (canvasItem.textEditing) {
                        canvasItem.cancelText();
                    } else if (toolbarItem.anyPopoverOpen) {
                        toolbarItem.closePopovers();
                    } else if (Annotate.selected !== "") {
                        Annotate.select("");
                    } else {
                        win.requestClose();
                    }
                    event.accepted = true;
                    return;
                }
                if (win.discardOpen || canvasItem.textEditing)
                    return;
                if (ctrl && event.key === Qt.Key_Z) {
                    if (shift) Annotate.redo(); else Annotate.undo();
                    event.accepted = true;
                    return;
                }
                if (ctrl && event.key === Qt.Key_Y) {
                    Annotate.redo();
                    event.accepted = true;
                    return;
                }
                if (ctrl && event.key === Qt.Key_C) {
                    Annotate.copy();
                    event.accepted = true;
                    return;
                }
                if (ctrl && event.key === Qt.Key_S) {
                    Annotate.save(false);
                    event.accepted = true;
                    return;
                }
                if ((event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) && Annotate.selected !== "") {
                    Annotate.remove(Annotate.selected);
                    event.accepted = true;
                    return;
                }
                if (ctrl)
                    return;

                // Tool hotkeys
                const map = {
                    [Qt.Key_V]: "select",
                    [Qt.Key_P]: "pen",
                    [Qt.Key_H]: "highlight",
                    [Qt.Key_L]: "line",
                    [Qt.Key_A]: "arrow",
                    [Qt.Key_R]: "rect",
                    [Qt.Key_O]: "ellipse",
                    [Qt.Key_T]: "text",
                    [Qt.Key_N]: "step",
                    [Qt.Key_B]: "blur",
                    [Qt.Key_X]: "pixelate",
                    [Qt.Key_E]: "eraser",
                    [Qt.Key_C]: "crop"
                };
                if (map[event.key]) {
                    if (map[event.key] === "crop" && !win.isMarkup)
                        return;
                    Annotate.setTool(map[event.key]);
                    event.accepted = true;
                    return;
                }
                // Stroke widths 1-4
                const wIdx = [Qt.Key_1, Qt.Key_2, Qt.Key_3, Qt.Key_4].indexOf(event.key);
                if (wIdx >= 0) {
                    Annotate.setWidth(Pal.widths[wIdx]);
                    event.accepted = true;
                }
            }
        }
    }
}
