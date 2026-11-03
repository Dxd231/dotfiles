pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// The Hyprland shortcut cheat sheet (SUPER + /): a centred card over a scrim, one tab per kind of shortcut,
// search across all of them. The data is Services/Keybinds (the live bind list, labelled by each bind's
// description in keybinds.lua). Keys: 1-6 or ←/→ or Tab switch tabs, "/" or any letter searches, Esc clears
// the search and then closes.
Scope {
    id: root

    property bool isOpen: false
    property int tabIndex: 0
    // the tab on screen: it follows tabIndex once the old page has faded out
    property int shownTab: 0
    property int slideDir: 1
    property string query: ""

    readonly property var tabs: Keybinds.tabs
    readonly property bool searching: query.trim() !== ""
    readonly property var shownRows: {
        if (tabs.length === 0)
            return [];
        if (searching) {
            const words = query.trim().toLowerCase().split(/\s+/);
            const out = [];
            for (const t of tabs)
                for (const r of t.rows)
                    if (words.every(w => r.search.indexOf(w) >= 0))
                        out.push(r);
            return out;
        }
        return tabs[Math.min(shownTab, tabs.length - 1)].rows;
    }

    function open() {
        isOpen = true;
    }
    function close() {
        isOpen = false;
    }
    function selectTab(i) {
        if (tabs.length === 0)
            return;
        const n = (i + tabs.length) % tabs.length;
        if (searching)
            clearSearch();
        if (n === tabIndex)
            return;
        slideDir = n > tabIndex ? 1 : -1;
        tabIndex = n;
    }
    function clearSearch() {
        query = "";
        field.input.text = "";
    }

    onIsOpenChanged: {
        if (!isOpen)
            return;
        Keybinds.refresh();
        clearSearch();
        tabIndex = 0;
        shownTab = 0;
        swap.stop();
        body.k = 1;
        card.forceActiveFocus();
    }
    onTabIndexChanged: {
        nextShape();
        if (isOpen)
            swap.restart();
        else
            shownTab = tabIndex;
    }

    // ---- the badge in the header morphs to the next shape on every tab change ----
    readonly property var shapeCycle: ["softBurst", "cookie9", "pentagon", "pill", "sunny", "cookie4", "oval", "star4"]
    property string selShape: "cookie4"
    property string selFrom: "cookie4"
    property real selMorph: 1
    property bool selSpring: true
    property real spin: 0
    function nextShape() {
        selFrom = selShape;
        selShape = shapeCycle[(shapeCycle.indexOf(selShape) + 1) % shapeCycle.length];
        selSpring = false;
        selMorph = 0;
        selSpring = true;
        selMorph = 1;
    }
    Behavior on selMorph {
        enabled: root.selSpring
        SpringAnimation { spring: Motion.springLanding.spring; damping: Motion.springLanding.damping; epsilon: 0.001 }
    }
    FrameAnimation {
        running: root.isOpen
        onTriggered: root.spin = (root.spin + frameTime * 12) % 360
    }

    IpcHandler {
        target: "keybinds"

        function toggle(): void {
            root.isOpen = !root.isOpen;
        }
        function open(): void {
            root.isOpen = true;
        }
        function close(): void {
            root.isOpen = false;
        }
        // what the panel parsed: tab names with their row counts, and how many binds hyprctl reported
        function dump(): string {
            return JSON.stringify({ binds: Keybinds.bindCount, tabs: Keybinds.tabs.map(t => ({ name: t.name, rows: t.rows.length, clashes: t.rows.filter(r => r.clash).map(r => r.action) })) });
        }
    }

    PanelWindow {
        id: win
        WlrLayershell.namespace: "quickshell:keybinds"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        visible: root.isOpen || stage.openT > 0.001

        Item {
            id: stage
            anchors.fill: parent

            // 0 = closed, 1 = open; the scrim and the card derive from this one value
            property real openT: root.isOpen ? 1 : 0
            Behavior on openT {
                NumberAnimation {
                    duration: root.isOpen ? Motion.expressiveDefaultSpatialDuration : Motion.short4
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.isOpen ? Motion.expressiveDefaultSpatial : Motion.emphasizedAccelerate
                }
            }

            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colors.scrim, 0.4)
                opacity: Math.max(0, Math.min(1, stage.openT))
            }
            MouseArea {
                anchors.fill: parent
                onClicked: root.close()
            }

            Elevation {
                anchors.fill: card
                radius: card.radius
                level: 3
                opacity: card.opacity
                scale: card.scale
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: Math.min(960, stage.width - 64)
                height: Math.min(740, stage.height - 96)
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container
                opacity: Math.max(0, Math.min(1, stage.openT * 1.5))
                scale: 0.92 + 0.08 * stage.openT
                focus: root.isOpen

                // swallow clicks so they don't reach the scrim
                MouseArea { anchors.fill: parent }

                Keys.onPressed: event => {
                    const n = root.tabs.length;
                    const typing = field.focused && field.input.text.length > 0;
                    if (event.key === Qt.Key_Escape) {
                        if (root.searching || field.focused) {
                            root.clearSearch();
                            card.forceActiveFocus();
                        } else {
                            root.close();
                        }
                    } else if (event.key === Qt.Key_Tab || (event.key === Qt.Key_Right && !typing)) {
                        root.selectTab(root.tabIndex + 1);
                    } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Left && !typing)) {
                        root.selectTab(root.tabIndex - 1);
                    } else if (!field.focused && event.key >= Qt.Key_1 && event.key < Qt.Key_1 + Math.min(n, 9)) {
                        root.selectTab(event.key - Qt.Key_1);
                    } else if (!field.focused && event.key === Qt.Key_Slash) {
                        field.forceActiveFocus();
                    } else if (!field.focused && event.text.length === 1 && event.text.charCodeAt(0) > 32 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                        // any other character starts a search
                        field.forceActiveFocus();
                        field.input.text = event.text;
                        field.input.cursorPosition = field.input.text.length;
                        root.query = field.input.text;
                    } else {
                        return;
                    }
                    event.accepted = true;
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 24
                    spacing: 16

                    // ---- header ----
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 16

                        Item {
                            implicitWidth: 56
                            implicitHeight: 56
                            MorphShape {
                                anchors.fill: parent
                                shape: root.selShape
                                fromShape: root.selFrom
                                morph: root.selMorph
                                spin: root.spin
                                color: Colors.tertiary_container
                            }
                            Icon {
                                anchors.centerIn: parent
                                name: "keyboard"
                                size: 26
                                color: Colors.on_tertiary_container
                            }
                        }

                        ColumnLayout {
                            spacing: 0
                            StyledText {
                                role: "headlineSmall"
                                emphasized: true
                                text: "Shortcuts"
                            }
                            SwapText {
                                role: "labelLarge"
                                emphasized: true
                                color: Colors.on_surface_variant
                                value: root.searching ? root.shownRows.length + (root.shownRows.length === 1 ? " match" : " matches") : Keybinds.loaded ? Keybinds.bindCount + " binds in Hyprland" : "Reading binds…"
                            }
                        }

                        Item { Layout.fillWidth: true }

                        TextField {
                            id: field
                            Layout.preferredWidth: 280
                            compact: true
                            leadingIcon: "search"
                            label: "Search shortcuts"
                            key: "/"
                            onEdited: text => root.query = text
                            onCleared: {
                                root.query = "";
                                card.forceActiveFocus();
                            }
                        }
                    }

                    // ---- tabs: a pill holding a connected group ----
                    Rectangle {
                        id: tabPill
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: tabRow.implicitWidth + 16
                        implicitHeight: 56
                        radius: Motion.shapeFull
                        color: Colors.surface_container_high
                        // while a search is running the tabs step back; picking one ends the search
                        opacity: root.searching ? 0.45 : 1
                        Behavior on opacity { Fade {} }
                        Behavior on implicitWidth { Spring { speed: "fast" } }

                        CaptureOptionRow {
                            id: tabRow
                            anchors.centerIn: parent
                            buttonHeight: 40
                            showCheck: false
                            options: root.tabs.map((t, i) => ({ k: i, t: t.name, i: t.icon }))
                            current: root.searching ? -1 : root.tabIndex
                            onPicked: k => root.selectTab(k)
                        }
                    }

                    // ---- the shortcuts of the shown tab (or every match) in two columns ----
                    Item {
                        id: body
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true

                        // 1 = on screen; a tab change fades it out, swaps the page and brings it back
                        property real k: 1
                        property bool incoming: false
                        opacity: k
                        readonly property real shift: (incoming ? 1 : -1) * root.slideDir * 28 * (1 - k)

                        SequentialAnimation {
                            id: swap
                            ScriptAction { script: body.incoming = false }
                            NumberAnimation { target: body; property: "k"; to: 0; duration: Motion.short3; easing.type: Easing.InQuad }
                            ScriptAction { script: { root.shownTab = root.tabIndex; body.incoming = true; } }
                            NumberAnimation {
                                target: body
                                property: "k"
                                to: 1
                                duration: Motion.expressiveDefaultSpatialDuration
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Motion.expressiveDefaultSpatial
                            }
                        }

                        Flickable {
                            id: flick
                            anchors.fill: parent
                            contentWidth: width
                            contentHeight: cols.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            transform: Translate { x: body.shift }

                            RowLayout {
                                id: cols
                                width: flick.width
                                spacing: 12

                                Repeater {
                                    model: 2
                                    delegate: ColumnLayout {
                                        id: col
                                        required property int index
                                        // the first column takes the extra row of an odd count
                                        readonly property int half: Math.ceil(root.shownRows.length / 2)
                                        readonly property var mine: col.index === 0 ? root.shownRows.slice(0, half) : root.shownRows.slice(half)

                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        Layout.alignment: Qt.AlignTop
                                        spacing: 2

                                        Repeater {
                                            model: col.mine
                                            delegate: SegmentedItem {
                                                id: item
                                                required property var modelData
                                                required property int index
                                                Layout.fillWidth: true
                                                first: index === 0
                                                last: index === col.mine.length - 1
                                                implicitHeight: Math.max(52, Math.max(label.implicitHeight, keys.implicitHeight) + 20)

                                                Appear {
                                                    delay: Math.min(item.index, 10) * 18 + col.index * 40
                                                    lift: 10
                                                    from: 0.96
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 16
                                                    anchors.rightMargin: 12
                                                    spacing: 12

                                                    ColumnLayout {
                                                        Layout.preferredWidth: item.width * 0.4
                                                        Layout.maximumWidth: item.width * 0.4
                                                        Layout.alignment: Qt.AlignVCenter
                                                        spacing: 2

                                                        StyledText {
                                                            id: label
                                                            Layout.fillWidth: true
                                                            role: "bodyMedium"
                                                            emphasized: true
                                                            wrapMode: Text.WordWrap
                                                            maximumLineCount: 2
                                                            elide: Text.ElideRight
                                                            text: item.modelData.action
                                                        }
                                                        // the tab it lives in, while a search mixes them all
                                                        StyledText {
                                                            visible: root.searching
                                                            role: "labelSmall"
                                                            emphasized: true
                                                            color: Colors.on_surface_variant
                                                            text: item.modelData.tab
                                                        }
                                                    }

                                                    Flow {
                                                        id: keys
                                                        Layout.fillWidth: true
                                                        Layout.alignment: Qt.AlignVCenter
                                                        spacing: 8

                                                        Repeater {
                                                            model: item.modelData.combos
                                                            delegate: Row {
                                                                id: combo
                                                                required property var modelData
                                                                required property int index
                                                                spacing: 4

                                                                StyledText {
                                                                    visible: combo.index > 0
                                                                    anchors.verticalCenter: parent.verticalCenter
                                                                    role: "labelSmall"
                                                                    emphasized: true
                                                                    color: Colors.on_surface_variant
                                                                    text: "or"
                                                                }
                                                                Repeater {
                                                                    model: combo.modelData
                                                                    delegate: KeyCap {
                                                                        required property string modelData
                                                                        large: true
                                                                        text: modelData
                                                                        tint: Colors.on_surface
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }

                                                    // the same key is bound to something else too: at the right end of the row
                                                    Rectangle {
                                                        visible: item.modelData.clash
                                                        Layout.alignment: Qt.AlignVCenter
                                                        implicitWidth: clashLabel.implicitWidth + 16
                                                        implicitHeight: 20
                                                        radius: Motion.shapeFull
                                                        color: Colors.error_container
                                                        StyledText {
                                                            id: clashLabel
                                                            anchors.centerIn: parent
                                                            role: "labelSmall"
                                                            emphasized: true
                                                            color: Colors.on_error_container
                                                            text: "Also bound elsewhere"
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // nothing matched the search
                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 12
                            opacity: Keybinds.loaded && root.shownRows.length === 0 ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { Fade {} }

                            Item {
                                Layout.alignment: Qt.AlignHCenter
                                implicitWidth: 96
                                implicitHeight: 96
                                MorphShape {
                                    anchors.fill: parent
                                    shape: "sunny"
                                    fromShape: "sunny"
                                    spin: root.spin
                                    color: Colors.secondary_container
                                }
                                Icon {
                                    anchors.centerIn: parent
                                    name: "search"
                                    size: 36
                                    color: Colors.on_secondary_container
                                }
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                role: "titleMedium"
                                emphasized: true
                                color: Colors.on_surface_variant
                                text: "No shortcut matches"
                            }
                        }
                    }

                    // ---- what the keys do in here ----
                    Row {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 20

                        Repeater {
                            model: [
                                { keys: ["1–" + Math.max(1, Math.min(9, root.tabs.length)), "←", "→"], hint: "Tabs" },
                                { keys: ["/"], hint: "Search" },
                                { keys: ["Esc"], hint: "Close" }
                            ]
                            delegate: RowLayout {
                                id: hintRow
                                required property var modelData
                                spacing: 6
                                Repeater {
                                    model: hintRow.modelData.keys
                                    delegate: KeyCap {
                                        required property string modelData
                                        text: modelData
                                    }
                                }
                                StyledText {
                                    role: "labelMedium"
                                    emphasized: true
                                    color: Colors.on_surface_variant
                                    text: hintRow.modelData.hint
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
