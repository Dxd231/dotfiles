import QtQuick
import QtQuick.Layouts
import qs
import qs.Components

// Keyboard shortcuts & help cheat sheet for Finder (? or F1, or View menu -> Keyboard shortcuts).
// Modal M3E overlay card with a live filter bar and a 2-column categorized grid of KeyCap pills.
Item {
    id: sheet

    property bool shown: false
    signal closed()

    function open() {
        query = "";
        searchInput.text = "";
        shown = true;
        searchInput.forceActiveFocus();
    }
    function close() {
        if (!shown)
            return;
        shown = false;
        closed();
    }

    property string query: ""

    readonly property var sections: [
        {
            title: "Navigation",
            icon: "explore",
            role: "primary",
            items: [
                { label: "Back", keys: ["Alt", "←"], alt: ["Ctrl", "["] },
                { label: "Forward", keys: ["Alt", "→"], alt: ["Ctrl", "]"] },
                { label: "Parent folder", keys: ["Alt", "↑"] },
                { label: "Edit path bar", keys: ["Ctrl", "L"] },
                { label: "Go to folder", keys: ["Ctrl", "⇧", "G"] },
                { label: "Search folder", keys: ["Ctrl", "F"] },
                { label: "Reload folder", keys: ["Ctrl", "R"], alt: ["F5"] },
                { label: "Type to select", keys: ["A–Z"] }
            ]
        },
        {
            title: "Files & Edit",
            icon: "folder_open",
            role: "secondary",
            items: [
                { label: "Open selected", keys: ["↵"], alt: ["Ctrl", "↓"] },
                { label: "Rename", keys: ["F2"] },
                { label: "New folder", keys: ["Ctrl", "⇧", "N"] },
                { label: "Copy / Cut / Paste", keys: ["Ctrl", "C / X / V"] },
                { label: "Duplicate", keys: ["Ctrl", "D"] },
                { label: "Copy path", keys: ["Ctrl", "⇧", "C"] },
                { label: "Move to Trash", keys: ["Del"] },
                { label: "Delete permanently", keys: ["⇧", "Del"] },
                { label: "Undo last action", keys: ["Ctrl", "Z"] }
            ]
        },
        {
            title: "Views & Preview",
            icon: "grid_view",
            role: "tertiary",
            items: [
                { label: "Quick Look preview", keys: ["Space"] },
                { label: "Get Info", keys: ["Ctrl", "I"] },
                { label: "Grid / List / Gallery", keys: ["Ctrl", "1 / 2 / 3"] },
                { label: "Media layouts menu", keys: ["Ctrl", "4"] },
                { label: "Toggle preview pane", keys: ["Ctrl", "⇧", "P"] },
                { label: "Show hidden files", keys: ["Ctrl", "H"] }
            ]
        },
        {
            title: "Tabs & Windows",
            icon: "tab",
            role: "primary",
            items: [
                { label: "New tab", keys: ["Ctrl", "T"] },
                { label: "Close tab", keys: ["Ctrl", "W"] },
                { label: "Next / prev tab", keys: ["Ctrl", "Tab"] },
                { label: "Jump to tab", keys: ["Alt", "1–9"] },
                { label: "New window", keys: ["Ctrl", "N"] },
                { label: "Sessions & restore", keys: ["Ctrl", "⇧", "S"] },
                { label: "Pin to Favorites", keys: ["Ctrl", "⇧", "T"] },
                { label: "Lock Vault", keys: ["Ctrl", "⇧", "L"] },
                { label: "Open terminal here", keys: ["Ctrl", "Alt", "T"] }
            ]
        },
        {
            title: "Selection & Menus",
            icon: "checklist",
            role: "secondary",
            items: [
                { label: "Select all", keys: ["Ctrl", "A"] },
                { label: "Extend selection", keys: ["⇧", "Arrows"] },
                { label: "Context menu", keys: ["⇧", "F10"], alt: ["Menu"] },
                { label: "Clear / close", keys: ["Esc"] },
                { label: "This cheat sheet", keys: ["?"], alt: ["F1"] }
            ]
        },
        {
            title: "Mouse & Drag",
            icon: "mouse",
            role: "tertiary",
            items: [
                { label: "Open in new tab", keys: ["Middle click"] },
                { label: "Item / folder menu", keys: ["Right click"] },
                { label: "Spring-load folder", keys: ["Drag & hold"] },
                { label: "Rubber-band select", keys: ["Drag empty"] }
            ]
        }
    ]

    readonly property var filtered: {
        const q = query.trim().toLowerCase();
        if (q === "")
            return sections;
        const out = [];
        for (let i = 0; i < sections.length; i++) {
            const s = sections[i];
            if (s.title.toLowerCase().indexOf(q) >= 0) {
                out.push(s);
                continue;
            }
            const hits = s.items.filter(it => {
                if (it.label.toLowerCase().indexOf(q) >= 0)
                    return true;
                const k = (it.keys || []).concat(it.alt || []).join(" ").toLowerCase();
                return k.indexOf(q) >= 0;
            });
            if (hits.length)
                out.push({ title: s.title, icon: s.icon, role: s.role, items: hits });
        }
        return out;
    }

    readonly property int matchCount: {
        let n = 0;
        for (let i = 0; i < filtered.length; i++)
            n += filtered[i].items.length;
        return n;
    }

    function _roleBg(r) {
        return r === "secondary" ? Colors.secondary_container : r === "tertiary" ? Colors.tertiary_container : Colors.primary_container;
    }
    function _roleFg(r) {
        return r === "secondary" ? Colors.on_secondary_container : r === "tertiary" ? Colors.on_tertiary_container : Colors.on_primary_container;
    }

    SpringValue {
        id: openS
        target: sheet.shown ? 1 : 0
        stiffness: sheet.shown ? 380 : 700
        ratio: sheet.shown ? 0.8 : 1
        epsilon: 0.002
    }
    visible: openS.value > 0.01

    // 32 % modal scrim: click outside closes
    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.36 * Math.min(1, openS.value)
        MouseArea {
            anchors.fill: parent
            enabled: sheet.shown
            acceptedButtons: Qt.AllButtons
            onPressed: sheet.close()
            onWheel: w => w.accepted = true
        }
    }

    Item {
        anchors.centerIn: parent
        width: card.width
        height: card.height
        scale: 0.92 + 0.08 * openS.value
        opacity: Math.max(0, Math.min(1, openS.value / 0.5))

        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 3
        }

        Rectangle {
            id: card
            width: Math.max(360, Math.min(840, sheet.width - 64))
            height: Math.max(320, Math.min(640, sheet.height - 64))
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high
            clip: true

            MouseArea {
                anchors.fill: parent
                onWheel: w => w.accepted = true
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 16

                // ---- header: cookie9 badge, title, filter pill, close button
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    ShapeBadge {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        width: 44
                        height: 44
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        calmRest: false
                        ownHover: false
                        color: Colors.primary_container
                        Icon {
                            anchors.centerIn: parent
                            name: "keyboard"
                            size: 22
                            color: Colors.on_primary_container
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            role: "headlineSmall"
                            preset: "editorial"
                            elide: Text.ElideRight
                            color: Colors.on_surface
                            text: "Finder shortcuts"
                        }
                        StyledText {
                            Layout.fillWidth: true
                            role: "bodyMedium"
                            elide: Text.ElideRight
                            color: Colors.on_surface_variant
                            text: "Keyboard & mouse reference"
                        }
                    }

                    // instant filter pill
                    Rectangle {
                        id: searchPill
                        Layout.preferredWidth: Math.min(240, Math.max(150, card.width * 0.28))
                        Layout.preferredHeight: 40
                        radius: height / 2
                        color: Colors.surface_container_highest

                        Icon {
                            id: searchIcon
                            x: 14
                            anchors.verticalCenter: parent.verticalCenter
                            name: "search"
                            size: 18
                            color: Colors.on_surface_variant
                        }
                        TextInput {
                            id: searchInput
                            anchors.left: searchIcon.right
                            anchors.leftMargin: 8
                            anchors.right: clearBtn.visible ? clearBtn.left : parent.right
                            anchors.rightMargin: clearBtn.visible ? 4 : 14
                            anchors.verticalCenter: parent.verticalCenter
                            height: parent.height
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: Typography.family
                            font.pixelSize: Typography.size("bodyMedium")
                            font.weight: Typography.weight("bodyMedium", false)
                            color: Colors.on_surface
                            selectionColor: Colors.primary
                            selectedTextColor: Colors.on_primary
                            clip: true
                            onTextChanged: sheet.query = text
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "bodyMedium"
                                color: Colors.on_surface_variant
                                text: "Filter shortcuts"
                                visible: searchInput.text === ""
                            }
                            Keys.onPressed: e => {
                                if (e.key === Qt.Key_Escape) {
                                    if (searchInput.text !== "")
                                        searchInput.text = "";
                                    else
                                        sheet.close();
                                    e.accepted = true;
                                } else if (e.key === Qt.Key_F1 || (e.key === Qt.Key_Question && searchInput.text === "")) {
                                    sheet.close();
                                    e.accepted = true;
                                }
                            }
                        }
                        IconButton {
                            id: clearBtn
                            anchors.right: parent.right
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            size: "xs"
                            iconSize: 18
                            icon: "close"
                            visible: searchInput.text !== ""
                            onClicked: {
                                searchInput.text = "";
                                searchInput.forceActiveFocus();
                            }
                            Tooltip { text: "Clear filter"; below: true }
                        }
                    }

                    IconButton {
                        icon: "close"
                        onClicked: sheet.close()
                        Tooltip { text: "Close"; keys: "Esc"; below: true }
                    }
                }

                // ---- 2-column categorized grid (collapses to 1 column on narrow windows)
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Flickable {
                        id: flick
                        anchors.fill: parent
                        contentWidth: width
                        contentHeight: grid.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        visible: sheet.filtered.length > 0

                        GridLayout {
                            id: grid
                            width: flick.width
                            columns: card.width >= 660 ? 2 : 1
                            columnSpacing: 12
                            rowSpacing: 12

                            Repeater {
                                model: sheet.filtered
                                delegate: Rectangle {
                                    id: secCard
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignTop
                                    implicitHeight: secCol.implicitHeight + 28
                                    radius: Motion.shapeLarge
                                    color: Colors.surface

                                    ColumnLayout {
                                        id: secCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 14
                                        spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            ShapeBadge {
                                                Layout.preferredWidth: 28
                                                Layout.preferredHeight: 28
                                                width: 28
                                                height: 28
                                                shapeRest: "cookie9"
                                                shapeActive: "cookie9"
                                                calmRest: false
                                                ownHover: false
                                                color: sheet._roleBg(secCard.modelData.role)
                                                Icon {
                                                    anchors.centerIn: parent
                                                    name: secCard.modelData.icon
                                                    size: 16
                                                    color: sheet._roleFg(secCard.modelData.role)
                                                }
                                            }
                                            StyledText {
                                                Layout.fillWidth: true
                                                role: "titleSmall"
                                                preset: "eyebrow"
                                                emphasized: true
                                                color: Colors.on_surface
                                                text: secCard.modelData.title
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Repeater {
                                                model: secCard.modelData.items
                                                delegate: RowLayout {
                                                    id: rowItem
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 8

                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        role: "bodyMedium"
                                                        elide: Text.ElideRight
                                                        color: Colors.on_surface_variant
                                                        text: rowItem.modelData.label
                                                    }

                                                    Row {
                                                        spacing: 4
                                                        Repeater {
                                                            model: rowItem.modelData.keys || []
                                                            delegate: KeyCap {
                                                                required property string modelData
                                                                text: modelData
                                                                tint: Colors.on_surface
                                                            }
                                                        }
                                                        StyledText {
                                                            visible: !!(rowItem.modelData.alt && rowItem.modelData.alt.length)
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            role: "labelSmall"
                                                            color: Colors.on_surface_variant
                                                            text: "/"
                                                        }
                                                        Repeater {
                                                            model: rowItem.modelData.alt || []
                                                            delegate: KeyCap {
                                                                required property string modelData
                                                                text: modelData
                                                                tint: Colors.on_surface_variant
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // empty filter state
                    Column {
                        anchors.centerIn: parent
                        spacing: 12
                        visible: sheet.filtered.length === 0
                        ShapeIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 72
                            height: 72
                            shape: "ghostish"
                            color: Colors.surface
                            icon: "search_off"
                            iconSize: 32
                            iconColor: Colors.on_surface_variant
                        }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            role: "titleSmall"
                            color: Colors.on_surface
                            text: "No shortcuts match “" + sheet.query.trim() + "”"
                        }
                    }
                }

                // ---- footer strip
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        text: sheet.matchCount + (sheet.matchCount === 1 ? " shortcut" : " shortcuts")
                    }
                    Item { Layout.fillWidth: true }
                    KeyCap { text: "?" }
                    StyledText {
                        role: "labelSmall"
                        color: Colors.on_surface_variant
                        text: "or"
                    }
                    KeyCap { text: "F1" }
                    StyledText {
                        role: "labelSmall"
                        color: Colors.on_surface_variant
                        text: "Toggle"
                    }
                    Item { width: 6; height: 1 }
                    KeyCap { text: "Esc" }
                    StyledText {
                        role: "labelSmall"
                        color: Colors.on_surface_variant
                        text: "Close"
                    }
                }
            }
        }
    }
}
