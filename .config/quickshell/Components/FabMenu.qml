pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Services

// Compose M3 Expressive FloatingActionButtonMenu (verified against FabMenuBaselineTokens.kt):
//   ListItemContainerHeight = 56, ListItemContainerShape = CornerFull, ListItemIconSize = 24,
//   ListItemLeadingSpace = 24, ListItemTrailingSpace = 24, ListItemIconLabelSpace = 8,
//   ListItemBetweenSpace = 4, CloseButtonBetweenSpace = 8, Elevation = Level3.
//
// Pure content container (caller hosts it in a PanelWindow or overlay and positions it next to its FAB).
// Supports `direction: "down" | "up"` and `alignment: "right" | "left"`.
Item {
    id: menu

    property bool expanded: false
    property string direction: "down"     // "down" | "up"
    property string alignment: "right"    // "right" | "left"
    // Each entry: { key, icon, label, containerColor?, contentColor?, enabled? }
    property var items: []
    property color containerColor: Colors.primary_container
    property color contentColor: Colors.on_primary_container
    property int staggerMs: 24
    property int itemHeight: 56
    property int itemSpacing: 4

    // True while expanded or any item is still springing out
    readonly property bool showing: expanded || _anyVisible
    property bool _anyVisible: false

    signal triggered(string key, int index)

    implicitWidth: Math.max(180, stack.implicitWidth)
    implicitHeight: stack.implicitHeight

    function _refreshVisible() {
        for (let i = 0; i < rep.count; i++) {
            const it = rep.itemAt(i);
            if (it && it.progress > 0.02) {
                _anyVisible = true;
                return;
            }
        }
        _anyVisible = false;
    }

    onExpandedChanged: {
        if (expanded) {
            _anyVisible = true;
            if (typeof UiCues !== "undefined")
                UiCues.play("bloom");
        } else {
            if (typeof UiCues !== "undefined")
                UiCues.play("dismiss");
        }
    }

    Column {
        id: stack
        width: implicitWidth
        spacing: menu.itemSpacing

        Repeater {
            id: rep
            model: menu.items

            delegate: Item {
                id: slot

                required property var modelData
                required property int index

                readonly property int orderIndex: menu.direction === "up"
                    ? (menu.items.length - 1 - index) : index
                readonly property real progress: openS.value
                readonly property bool itemEnabled: modelData.enabled !== false

                property bool activeTarget: false

                width: Math.max(menu.width, pill.implicitWidth)
                height: menu.itemHeight

                onProgressChanged: {
                    if (!menu.expanded && progress <= 0.02)
                        menu._refreshVisible();
                }

                Connections {
                    target: menu
                    function onExpandedChanged() {
                        if (menu.expanded) {
                            if (slot.orderIndex === 0) {
                                slot.activeTarget = true;
                            } else {
                                staggerTimer.interval = slot.orderIndex * menu.staggerMs;
                                staggerTimer.restart();
                            }
                        } else {
                            staggerTimer.stop();
                            slot.activeTarget = false;
                        }
                    }
                }

                Component.onCompleted: {
                    if (menu.expanded)
                        activeTarget = true;
                }

                Timer {
                    id: staggerTimer
                    repeat: false
                    onTriggered: if (menu.expanded) slot.activeTarget = true
                }

                SpringValue {
                    id: openS
                    target: slot.activeTarget ? 1 : 0
                    stiffness: slot.activeTarget ? 520 : 960
                    ratio: slot.activeTarget ? 0.76 : 0.98
                }

                readonly property real slideOffset: (menu.direction === "down" ? -14 : 14) * (1 - openS.value)

                Elevation {
                    anchors.fill: pill
                    radius: pill.radius
                    level: 3
                    opacity: pill.opacity
                    scale: pill.scale
                    transform: Translate { y: slot.slideOffset }
                }

                Clickable {
                    id: pill
                    anchors.right: menu.alignment === "right" ? parent.right : undefined
                    anchors.left: menu.alignment === "left" ? parent.left : undefined
                    height: menu.itemHeight
                    implicitWidth: row.implicitWidth + 48 // 24 px leading + 24 px trailing (FabMenuBaselineTokens)
                    enabled: slot.itemEnabled && menu.expanded
                    color: slot.modelData.containerColor || menu.containerColor
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    opacity: (slot.itemEnabled ? 1 : 0.42) * Math.max(0, Math.min(1, openS.value * 1.15))
                    scale: 0.78 + 0.22 * openS.value
                    transformOrigin: menu.alignment === "right"
                        ? (menu.direction === "down" ? Item.TopRight : Item.BottomRight)
                        : (menu.direction === "down" ? Item.TopLeft : Item.BottomLeft)
                    transform: Translate { y: slot.slideOffset }

                    onClicked: {
                        if (typeof UiCues !== "undefined")
                            UiCues.play("tap");
                        menu.triggered(slot.modelData.key || "", slot.index);
                    }

                    Row {
                        id: row
                        anchors.centerIn: parent
                        spacing: 8 // ListItemIconLabelSpace

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: slot.modelData.icon || "bolt"
                            size: 24 // ListItemIconSize
                            filled: true
                            color: slot.modelData.contentColor || menu.contentColor
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleMedium"
                            color: slot.modelData.contentColor || menu.contentColor
                            text: slot.modelData.label || ""
                        }
                    }
                }
            }
        }
    }
}
