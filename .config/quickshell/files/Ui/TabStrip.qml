import QtQuick
import qs
import qs.Components
import qs.Services

// The tab strip (only with 2+ tabs; the window folds it in): M3 primary tabs (docs/m3e/components.md "Tabs"). A 48 px
// row of fixed tabs sharing the width up to a cap, an inline icon + titleSmall label centred in each, the
// active one in primary over a 3 px primary indicator (top corners 3) as wide as its content, gliding and
// stretching between tabs (the grid's SelectionFill). No divider (no borders here). Ours on top of M3: a close
// button on the active or hovered tab (M3 tabs can't close), middle-click closes, and a new-tab button. A new
// tab grows in from nothing; a closing one folds away before the set drops it.
Item {
    id: strip

    // the window's TabSet
    required property var tabs
    implicitHeight: 48

    // the drop target the window found ("tab:<n>" lights that tab)
    property string dropKey: ""
    // the tab under (x, y) as a drop target (it opens after a rest, and the drop goes into its folder)
    function dropAt(x, y) {
        for (let i = 0; i < tabsRep.count; i++) {
            const it = tabsRep.itemAt(i);
            if (!it || it.tab.closing)
                continue;
            const p = mapToItem(it, x, y);
            if (p.x >= 0 && p.y >= 0 && p.x < it.width && p.y < it.height)
                return { key: "tab:" + i, path: it.tab.path, label: it.tab.name, tab: it.tab, spring: it.tab !== strip.tabs.current };
        }
        return null;
    }

    readonly property int count: strip.tabs.open.length
    // each open tab's share of the width
    readonly property real tabWidth: Math.max(120, Math.min(240, (width - add.width - 8) / Math.max(1, count)))

    // itemAt() isn't a binding source: bump this when tabs come and go
    property int _rev: 0
    readonly property Item activeItem: {
        _rev;
        const i = strip.tabs.list.indexOf(strip.tabs.current);
        return i >= 0 ? tabsRep.itemAt(i) : null;
    }

    // M3 PrimaryNavigationTab active indicator (androidx PrimaryNavigationTabTokens.kt):
    // 3 dp primary bar at the bottom edge, top corners 3 dp, width matching content (min 24 dp), gliding on SelectionFill
    SelectionFill {
        z: 2
        shown: strip.activeItem !== null
        target: strip.activeItem ? Qt.rect(strip.activeItem.x + 4 + strip.activeItem.contentX, strip.height - 3, strip.activeItem.contentW, 3) : Qt.rect(0, 0, 0, 0)
        color: Colors.primary
        topLeftRadius: 3
        topRightRadius: 3
        bottomLeftRadius: 0
        bottomRightRadius: 0
    }

    Row {
        id: row
        height: parent.height

        Repeater {
            id: tabsRep
            model: strip.tabs.model
            onItemAdded: strip._rev++
            onItemRemoved: strip._rev++

            delegate: Item {
                id: slot
                required property var modelData
                required property int index
                readonly property var tab: modelData
                readonly property bool dropping: strip.dropKey === "tab:" + index
                readonly property bool active: strip.tabs.current === tab
                // a known place shows its icon, any other folder the plain one
                readonly property string icon: {
                    for (const f of Places.favorites)
                        if (f.path === tab.path)
                            return f.icon;
                    return tab.isRecents ? "schedule" : tab.isTag ? "label" : tab.isDevice ? "devices" : tab.path === Places.home ? "home" : "folder";
                }
                // the icon + label block, for the indicator under it (at least 24 px, M3)
                readonly property real contentX: content.x + Math.min(0, (content.width - 24) / 2)
                readonly property real contentW: Math.max(24, content.width)
                // false for the first frame, so a new tab grows in from nothing
                property bool born: false
                Component.onCompleted: Qt.callLater(() => slot.born = true)
                HoverHandler { id: hov }

                width: grow.value
                height: row.height
                visible: grow.value > 0.5
                clip: true

                SpringValue {
                    id: grow
                    target: slot.born && !slot.tab.closing ? strip.tabWidth : 0
                    stiffness: 700
                    ratio: 0.9
                }

                // a drag over this tab: a primary_container pill fills in behind its content
                Rectangle {
                    x: 4
                    y: 6
                    width: Math.max(0, strip.tabWidth - 8)
                    height: 36
                    radius: height / 2
                    color: Colors.primary_container
                    opacity: slot.dropping ? 1 : 0
                    Behavior on opacity { Fade {} }
                    SpringValue {
                        id: swell
                        target: slot.dropping ? 1 : 0.9
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.001
                    }
                    scale: swell.value
                }

                Clickable {
                    id: hit
                    x: 4
                    y: 2
                    width: Math.max(0, strip.tabWidth - 8)
                    height: 44
                    restRadius: Motion.shapeMedium
                    opacity: Math.min(1, slot.width / 48)
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    contentColor: slot.dropping ? Colors.on_primary_container : slot.active ? Colors.primary : Colors.on_surface_variant
                    onClicked: m => {
                        if (m.button === Qt.MiddleButton)
                            strip.tabs.close(slot.tab);
                        else
                            strip.tabs.current = slot.tab;
                    }

                    // centred in the tab's final width, so a growing tab uncovers it instead of sliding it
                    Row {
                        id: content
                        // room for the close button on both sides keeps the block centred
                        readonly property real room: hit.width - 2 * (8 + close.width)
                        x: Math.round((hit.width - width) / 2)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: slot.icon
                            size: 20
                            filled: slot.active
                            color: hit.contentColor
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, Math.max(0, content.room - 28))
                            role: "titleSmall"
                            emphasized: slot.active
                            elide: Text.ElideMiddle
                            text: slot.tab.name
                            color: hit.contentColor
                        }
                    }
                    IconButton {
                        id: close
                        x: hit.width - width - 6
                        anchors.verticalCenter: parent.verticalCenter
                        size: "xs"
                        iconSize: 18
                        icon: "close"
                        contentColor: hit.contentColor
                        opacity: slot.active || hov.hovered ? 1 : 0
                        Behavior on opacity { Fade {} }
                        onClicked: strip.tabs.close(slot.tab)
                        Tooltip { text: "Close tab"; keys: "Ctrl W"; below: true }
                    }
                }
            }
        }
    }

    IconButton {
        id: add
        x: Math.min(row.width + 8, strip.width - width)
        anchors.verticalCenter: parent.verticalCenter
        icon: "add"
        onClicked: strip.tabs.add(strip.tabs.current ? strip.tabs.current.path : "")
        Tooltip { text: "New tab"; keys: "Ctrl T"; below: true }
    }
}
