import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Services

// One launcher result: icon on a turning shape (shown when selected), title, kind · subtitle, the pin and
// actions buttons for apps, and the app's desktop actions unfolding inside the row (the list model never
// changes for that). `header` puts a section label above the row. The view draws the selection itself
// and reads `selY` / `selH` to know where it goes.
Item {
    id: row

    property var result: null
    property bool current: false
    property bool launching: false
    property bool expanded: false
    // the selected action inside the row (-1: the row itself)
    property int sub: -1
    property string header: ""
    // false until the row's turn in the opening wave
    property bool shownNow: true
    property real rowH: 64
    // short rows put the subtitle beside the title instead of under it
    readonly property bool inline: rowH < 56
    // false hides the actions button (rows that can't unfold, like the launcher's recent list)
    property bool actionsEnabled: true
    readonly property real subH: 48

    signal activated()
    signal pinToggled()
    signal expandToggled()
    signal actionActivated(int index)
    // the Quick Look button on a file row (same as Shift+Space)
    signal lookToggled()
    // the pointer moved over the row (scene position) or over action `subIndex`
    signal pointerMoved(point scene, int subIndex)
    // the row was dragged out of the launcher (Components/DragOut), and that drag is over
    signal dragStarted()
    signal dragFinished()

    readonly property bool isApp: !!result && (result.kind === "app" || result.kind === "game")
    readonly property var acts: actionsEnabled && result && result.actions ? result.actions : []
    readonly property bool pinned: isApp && Launcher.isPinned(result.entry)
    readonly property string kindLabel: result ? (({ game: "Game", action: "Action", window: "Window", file: result.isDir ? "Folder" : "File" })[result.kind] ?? "") : ""
    // a calculator answer is a hero card of its own: the sum small, the answer large
    readonly property bool hero: !!result && result.kind === "calc"
    readonly property real selY: sub >= 0 ? subs.y + subs.gap + sub * subH : main.y
    readonly property real selH: sub >= 0 ? subH : main.height

    // rises in when its turn in the opening wave comes
    SpringValue {
        id: rise
        target: row.shownNow ? 1 : 0
        stiffness: 380
        ratio: 0.8
        epsilon: 0.002
    }
    opacity: Math.max(0, Math.min(1, rise.value * 1.6))
    scale: 0.94 + 0.06 * rise.value
    transform: Translate { y: (1 - rise.value) * 18 }

    implicitHeight: head.height + main.height + subs.implicitHeight
    height: implicitHeight

    // section label (Apps, Windows, ...) on the first row of a section
    Collapse {
        id: head
        width: parent.width
        open: row.header !== ""
        frameSpring: true
        Item {
            implicitHeight: 32
            SwapText {
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                emphasized: true
                color: Colors.on_surface_variant
                value: row.header
            }
        }
    }

    Clickable {
        id: main
        y: head.height
        width: parent.width
        height: row.rowH
        restRadius: row.hero ? (row.current ? Motion.shapeLarge : Motion.shapeMedium) : hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
        pressedRadius: Motion.shapeLarge
        color: row.hero ? (row.current ? Colors.primary_container : Colors.surface_container_highest) : "transparent"
        contentColor: row.hero ? (row.current ? Colors.on_primary_container : Colors.on_surface)
            : row.current && row.sub < 0 ? Colors.on_secondary_container : Colors.on_surface
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => {
            if (mouse.button !== Qt.RightButton)
                row.activated();
            else if (row.isApp)
                row.pinToggled();
        }
        Connections {
            target: main.mouseArea
            function onPositionChanged(mouse) { row.pointerMoved(main.mapToItem(null, mouse.x, mouse.y), -1); }
        }
        // a file, an app, an answer or a search drags out to other apps; the icon (on its shape when selected)
        // or an image file's thumbnail rides under the cursor
        DragOut {
            anchors.fill: parent
            area: main.mouseArea
            mimeData: Launcher.dragData(row.result)
            picture: Launcher.dragPicture(row.result)
            imageItem: iconBox
            onStarted: row.dragStarted()
            onFinished: row.dragFinished()
        }

        // ---- calculator hero: the answer rolls into place as qalc catches up with the typing
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 16
            spacing: 16
            visible: row.hero
            Item {
                Layout.preferredWidth: 64
                Layout.preferredHeight: 64
                ShapeBadge {
                    anchors.fill: parent
                    visible: row.hero
                    shapeRest: "cookie4"
                    shapeActive: "clover4"
                    active: row.launching
                    spinning: row.hero && row.current && row.visible
                    badgeScale: row.launching ? 1.2 : 1
                    color: row.current ? Colors.primary : Colors.secondary_container
                    Icon {
                        anchors.centerIn: parent
                        name: "calculate"
                        size: 28
                        color: row.current ? Colors.on_primary : Colors.on_secondary_container
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    Layout.fillWidth: true
                    role: "labelLarge"
                    color: main.contentColor
                    opacity: 0.8
                    elide: Text.ElideRight
                    text: row.hero ? row.result.subtitle + " =" : ""
                }
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: answer.implicitHeight
                    clip: true
                    RollingDigits {
                        id: answer
                        pixelSize: Typography.headlineMedium
                        color: main.contentColor
                        text: row.hero ? row.result.value : ""
                    }
                }
            }
            // Enter copies the answer; Shift+Enter the whole sum
            Row {
                spacing: 6
                opacity: row.current ? 1 : 0
                Behavior on opacity { Fade {} }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    color: main.contentColor
                    text: "Copy"
                }
                KeyCap {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "↵"
                    tint: main.contentColor
                }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 8
            spacing: 14
            visible: !row.hero

            // the selected row's icon sits on a turning shape that pops in; launching it morphs the
            // shape and swells the icon
            Item {
                id: iconBox
                readonly property real s: row.rowH - 12
                Layout.preferredWidth: s
                Layout.preferredHeight: s
                ShapeBadge {
                    id: rowBadge
                    anchors.fill: parent
                    // only the selected row (and one shrinking away) draws its shape: an outline costs ~500 JS
                    // calls plus a triangulation, and typing re-made it for every row on each keystroke
                    visible: row.current || row.launching || rowBadge.scale > 0.01
                    shapeRest: "cookie4"
                    shapeActive: "clover4"
                    active: row.launching
                    spinning: row.current && row.visible
                    badgeScale: row.launching ? 1.3 : (row.current ? 1 : 0)
                    color: Colors.primary_container
                }
                IconImage {
                    id: rowIcon
                    anchors.centerIn: parent
                    implicitSize: parent.s - 12
                    source: Launcher.iconFor(row.result)
                    visible: source.toString() !== "" && status !== Image.Error
                    scale: row.launching ? 1.28 : (row.current ? 1.08 : 1)
                    Behavior on scale { Spring { speed: "fast" } }
                }
                // an emoji is its own icon
                Text {
                    anchors.centerIn: parent
                    visible: !!row.result && !!row.result.emoji
                    text: visible ? row.result.emoji : ""
                    font.pixelSize: Math.round(parent.s * 0.55)
                    scale: row.launching ? 1.28 : (row.current ? 1.12 : 1)
                    Behavior on scale { Spring { speed: "fast" } }
                }
                Icon {
                    anchors.centerIn: parent
                    visible: !rowIcon.visible && !(row.result && row.result.emoji)
                    name: row.result ? row.result.glyph : "apps"
                    color: row.current ? Colors.on_primary_container : Colors.on_surface_variant
                }
            }
            ColumnLayout {
                id: texts
                readonly property string subText: row.result ? [row.kindLabel, row.result.subtitle].filter(s => s).join(" · ") : ""
                readonly property color subColor: row.current && row.sub < 0 ? Colors.on_secondary_container : Colors.on_surface_variant
                Layout.fillWidth: true
                spacing: 0
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    StyledText {
                        // alone on its line (nothing to trail it) it takes the width, or the layout centres it
                        Layout.fillWidth: !row.inline || texts.subText.length === 0
                        Layout.maximumWidth: row.inline && texts.subText.length > 0 ? row.width * 0.45 : Number.POSITIVE_INFINITY
                        role: "bodyLarge"
                        color: main.contentColor
                        elide: Text.ElideRight
                        text: row.result ? row.result.title : ""
                    }
                    // compact (Spotlight-like) rows: the kind / subtitle trails the title on the same line
                    StyledText {
                        Layout.fillWidth: true
                        visible: row.inline && text.length > 0
                        role: "bodyMedium"
                        color: texts.subColor
                        elide: Text.ElideRight
                        text: texts.subText
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: !row.inline && text.length > 0
                    role: "bodyMedium"
                    color: texts.subColor
                    elide: Text.ElideRight
                    text: texts.subText
                }
            }
            // pin to dock: outlined glyph when unpinned, filled when pinned
            IconButton {
                visible: row.isApp
                icon: "keep"
                checkable: true
                checked: row.pinned
                opacity: row.pinned || main.hovered || hovered ? 1 : 0
                Behavior on opacity { Fade {} }
                onClicked: row.pinToggled()
            }
            // apps with desktop actions unfold them (same as Tab)
            IconButton {
                visible: row.acts.length > 0
                icon: "chevron_right"
                iconRotation: row.expanded ? 90 : 0
                opacity: row.expanded || row.current || main.hovered || hovered ? 1 : 0.35
                Behavior on opacity { Fade {} }
                onClicked: row.expandToggled()
            }
            // file rows: Quick Look, with its key beside it while the row is selected
            KeyCap {
                visible: !!row.result && row.result.kind === "file"
                text: "⇧Space"
                tint: main.contentColor
                opacity: row.current ? 1 : 0
                Behavior on opacity { Fade {} }
            }
            IconButton {
                visible: !!row.result && row.result.kind === "file"
                icon: "visibility"
                opacity: row.current || main.hovered || hovered ? 1 : 0
                Behavior on opacity { Fade {} }
                onClicked: row.lookToggled()
            }
        }
    }

    // the app's actions unfold inside its row; the rows below slide down with the spring
    Collapse {
        id: subs
        y: head.height + main.height
        width: parent.width
        open: row.expanded
        frameSpring: true
        gap: 2

        Column {
            Repeater {
                // built when the row unfolds, dropped once it has folded shut
                model: subs.visible ? row.acts : []
                delegate: Clickable {
                    id: subRow
                    required property var modelData
                    required property int index
                    readonly property bool selected: row.sub === index
                    width: subs.width
                    height: row.subH
                    restRadius: hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
                    pressedRadius: Motion.shapeLarge
                    contentColor: selected ? Colors.on_secondary_container : Colors.on_surface
                    // each action trails the one above it as the row opens
                    transform: Translate { y: (1 - subs._r) * -8 * (subRow.index + 1) }
                    onClicked: row.actionActivated(subRow.index)
                    Connections {
                        target: subRow.mouseArea
                        function onPositionChanged(mouse) { row.pointerMoved(subRow.mapToItem(null, mouse.x, mouse.y), subRow.index); }
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 76
                        anchors.rightMargin: 12
                        spacing: 12
                        Item {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            IconImage {
                                id: subIcon
                                anchors.fill: parent
                                source: Launcher.iconSource(subRow.modelData.icon || (row.result ? row.result.iconName : ""))
                                visible: source.toString() !== "" && status !== Image.Error
                                scale: subRow.selected ? 1.1 : 1
                                Behavior on scale { Spring { speed: "fast" } }
                            }
                            Icon {
                                anchors.centerIn: parent
                                visible: !subIcon.visible
                                size: 20
                                name: "bolt"
                                color: subRow.contentColor
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            role: "bodyMedium"
                            color: subRow.contentColor
                            elide: Text.ElideRight
                            text: subRow.modelData.name
                        }
                    }
                }
            }
        }
    }
}
