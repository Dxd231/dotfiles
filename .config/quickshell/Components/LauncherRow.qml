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
    // elevated full-card stage for the Spotlight Top Hit
    property bool topHit: false
    // M3E segmented card position: "" (transparent legacy) | "only" | "first" | "middle" | "last"
    property string segPos: ""
    // the selected action inside the row (-1: the row itself)
    property int sub: -1
    property string header: ""
    // false until the row's turn in the opening wave
    property bool shownNow: true
    property real rowH: 64
    // short rows put the subtitle beside the title instead of under it
    readonly property bool inline: rowH < 56 && !topHit
    // false hides the actions button (rows that can't unfold, like the launcher's recent list)
    property bool actionsEnabled: true
    // true shows a remove-from-recent button on hover (for the home Recent strip)
    property bool removable: false
    readonly property real subH: 44

    signal activated()
    signal altActivated()
    signal pinToggled()
    signal hideRequested()
    signal removeRequested()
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
    readonly property bool isClip: !!result && result.kind === "clip"
    readonly property var acts: actionsEnabled && result && result.actions ? result.actions : []
    readonly property bool pinned: isApp && Launcher.isPinned(result.entryId)
    readonly property string kindLabel: result ? (({ game: "Game", action: "Action", window: "Window", file: result.isDir ? "Folder" : "File" })[result.kind] ?? "") : ""
    // a calculator answer is a hero card of its own: the sum small, the answer large
    readonly property bool hero: !!result && result.kind === "calc"
    // hero calc or Top Hit renders as a full sculpted M3E card rather than a flat list row
    readonly property bool isCard: row.hero || row.topHit
    readonly property bool isSegmented: row.segPos !== "" && !row.isCard
    readonly property bool rowFocused: row.current && row.sub < 0
    // an app row's pin / hide buttons are built on its first hover or selection (or at once when pinned)
    property bool trailBuilt: false
    readonly property bool _trailWant: row.isApp && (row.pinned || row.current || main.hovered)
    on_TrailWantChanged: if (_trailWant) trailBuilt = true
    Component.onCompleted: if (_trailWant) trailBuilt = true
    readonly property real selY: sub >= 0 ? subs.y + subs.gap + 6 + sub * (subH + 2) : main.y
    readonly property real selH: sub >= 0 ? subH : main.height

    // rises in when its turn in the opening wave comes
    SpringValue {
        id: rise
        target: row.shownNow ? 1 : 0
        stiffness: 380
        ratio: 0.8
        epsilon: 0.002
    }
    SpringValue {
        id: topRadS
        target: row.isCard
            ? (main.pressed ? Motion.shapeLarge : row.rowFocused ? Motion.shapeExtraLarge : Motion.shapeLargeIncreased)
            : row.isSegmented
                ? (main.pressed ? Motion.shapeMedium : (row.rowFocused || main.hovered) ? Motion.shapeLarge : (row.segPos === "only" || row.segPos === "first") ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall)
                : (main.hovered ? Motion.shapeMedium : Motion.shapeExtraSmall)
        stiffness: 700
        ratio: 0.85
        epsilon: 0.5
    }
    SpringValue {
        id: botRadS
        target: row.isCard
            ? topRadS.target
            : row.isSegmented
                ? (main.pressed ? Motion.shapeMedium : (row.rowFocused || main.hovered) ? Motion.shapeLarge : (row.segPos === "only" || row.segPos === "last") ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall)
                : topRadS.target
        stiffness: 700
        ratio: 0.85
        epsilon: 0.5
    }
    opacity: Math.max(0, Math.min(1, rise.value * 1.6))
    scale: 0.94 + 0.06 * rise.value
    transform: Translate { y: (1 - rise.value) * 18 }

    implicitHeight: head.height + main.height + subs.implicitHeight
    height: implicitHeight

    ListView.onReused: {
        rise.snap();
        topRadS.snap();
        botRadS.snap();
        iconScaleS.snap();
        subSelY.snap();
    }

    // section eyebrow pill (Top hit, Apps, Windows, Pinned, ...) on the first row of a section
    Collapse {
        id: head
        width: parent.width
        open: row.header !== ""
        animate: false
        Item {
            implicitHeight: 34
            Rectangle {
                id: headPill
                readonly property bool isTop: row.header === "Top hit"
                readonly property bool isPin: row.header === "Pinned"
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                height: 24
                width: headRow.implicitWidth + 20
                radius: height / 2
                color: isTop ? Colors.primary
                    : isPin ? Colors.tertiary_container
                    : Colors.surface_container_highest
                Behavior on color { ColorFade {} }
                Row {
                    id: headRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: headPill.isTop || headPill.isPin
                        size: 14
                        name: headPill.isTop ? "auto_awesome" : "keep"
                        color: headPill.isTop ? Colors.on_primary : Colors.on_tertiary_container
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        preset: "eyebrow"
                        color: headPill.isTop ? Colors.on_primary
                            : headPill.isPin ? Colors.on_tertiary_container
                            : Colors.on_surface_variant
                        text: row.header
                    }
                }
            }
        }
    }

    Clickable {
        id: main
        y: head.height
        width: parent.width
        height: row.rowH
        animate: false
        topLeftRadius: topRadS.value
        topRightRadius: topRadS.value
        bottomLeftRadius: botRadS.value
        bottomRightRadius: botRadS.value
        color: row.isCard
            ? "transparent"
            : row.isSegmented
                ? (row.rowFocused ? Colors.secondary_container : Colors.surface)
                : "transparent"
        contentColor: row.hero
            ? (row.rowFocused ? Colors.on_tertiary_container : Colors.on_surface)
            : row.topHit
                ? (row.rowFocused ? Colors.on_primary_container : Colors.on_surface)
                : row.rowFocused ? Colors.on_secondary_container : Colors.on_surface
        Behavior on color { ColorFade {} }
        Behavior on contentColor { ColorFade {} }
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

        // clipped hero fill + sculptural flat tonal corner watermark (under StateLayer); built only on the card
        // rows (Top hit, calculator): its outline shape is costly to make on every row of every keystroke
        Loader {
            z: -1
            anchors.fill: parent
            active: row.isCard
            sourceComponent: ClippingRectangle {
            radius: topRadS.value
            color: row.hero
                ? (row.rowFocused ? Colors.tertiary_container : Colors.surface_container_highest)
                : (row.rowFocused ? Colors.primary_container : Colors.surface_container_highest)
            Behavior on color { ColorFade {} }
            MaterialShape {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: row.hero ? -18 : -22
                anchors.bottomMargin: row.hero ? -28 : -26
                width: row.hero ? 148 : 132
                height: row.hero ? 148 : 132
                shape: row.hero ? "cookie4" : "softBurst"
                color: Qt.alpha(main.contentColor, 0.09)
            }
            }
        }

        // ---- calculator hero: vivid tertiary_container stage with giant RollingDigits & ConnectedButton pair
        // (built only on the calculator row)
        Loader {
            anchors.fill: parent
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            active: row.hero
            sourceComponent: RowLayout {
            spacing: 18
            Item {
                Layout.preferredWidth: 72
                Layout.preferredHeight: 72
                ShapeBadge {
                    anchors.fill: parent
                    visible: row.hero
                    calmRest: false
                    shapeRest: "cookie9"
                    shapeActive: "clover4"
                    active: row.launching
                    spinning: row.hero && row.rowFocused && row.visible
                    badgeScale: row.launching ? 1.2 : 1
                    color: row.rowFocused ? Colors.tertiary : Colors.tertiary_container
                    Icon {
                        anchors.centerIn: parent
                        name: "calculate"
                        size: 32
                        color: row.rowFocused ? Colors.on_tertiary : Colors.on_tertiary_container
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText {
                    Layout.fillWidth: true
                    role: "labelMedium"
                    preset: "eyebrow"
                    color: main.contentColor
                    opacity: 0.78
                    elide: Text.ElideRight
                    text: row.hero ? row.result.subtitle + " =" : ""
                }
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: answer.implicitHeight
                    clip: true
                    RollingDigits {
                        id: answer
                        role: "displaySmall"
                        preset: "hero"
                        color: main.contentColor
                        text: row.hero ? row.result.value : ""
                    }
                }
            }
            // M3E connected button pair: Copy answer (Enter) | Copy full sum (Shift+Enter)
            Row {
                Layout.alignment: Qt.AlignVCenter
                spacing: 2
                opacity: row.rowFocused ? 1 : 0.72
                Behavior on opacity { Fade {} }
                ConnectedButton {
                    position: "first"
                    implicitHeight: 38
                    color: Colors.tertiary
                    contentColor: Colors.on_tertiary
                    text: "Copy"
                    key: "↵"
                    onClicked: row.activated()
                }
                ConnectedButton {
                    position: "last"
                    implicitHeight: 38
                    color: Colors.surface_container_high
                    contentColor: Colors.on_surface
                    text: "Sum"
                    key: "⇧↵"
                    onClicked: row.altActivated()
                }
            }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: row.topHit ? 14 : 10
            anchors.rightMargin: row.topHit ? 14 : 8
            spacing: row.topHit ? 16 : 14
            visible: !row.hero

            // icon stage: clipboard thumbnails/swatches/tonal tiles, or app icon on a turning M3E medallion
            Item {
                id: iconBox
                readonly property real s: row.topHit ? 60 : Math.min(44, row.rowH - 10)
                Layout.preferredWidth: s
                Layout.preferredHeight: s
                SpringValue {
                    id: iconScaleS
                    target: row.launching ? 1.28 : (row.rowFocused ? 1.1 : 1)
                    stiffness: 800
                    ratio: 0.72
                    epsilon: 0.002
                }

                // ---- clipboard-mode visuals (thumbnail / color swatch / kind-coded tonal tile)
                ClippingRectangle {
                    anchors.fill: parent
                    visible: row.isClip
                    radius: Motion.shapeMedium
                    color: !row.isClip ? "transparent"
                        : row.result.clipKind === "color" && row.result.clipColor ? row.result.clipColor
                        : row.result.clipKind === "link" ? Colors.tertiary_container
                        : row.result.clipKind === "file" ? Colors.primary_container
                        : Colors.surface_container_highest
                    Image {
                        anchors.fill: parent
                        visible: row.isClip && !!row.result.clipThumb
                        source: visible ? row.result.clipThumb : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 96
                        sourceSize.height: 96
                    }
                    // video clip badge
                    Rectangle {
                        visible: row.isClip && row.result.clipKind === "video" && !!row.result.clipThumb
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 3
                        width: 18
                        height: 18
                        radius: Motion.shapeFull
                        color: Colors.tertiary
                        Icon {
                            anchors.centerIn: parent
                            size: 12
                            name: "play_arrow"
                            color: Colors.on_tertiary
                        }
                    }
                    Icon {
                        anchors.centerIn: parent
                        visible: row.isClip && !row.result.clipThumb && !(row.result.clipKind === "color" && row.result.clipColor)
                        size: 20
                        name: row.result ? row.result.glyph : "notes"
                        color: !row.isClip ? Colors.on_surface_variant
                            : row.result.clipKind === "link" ? Colors.on_tertiary_container
                            : row.result.clipKind === "file" ? Colors.on_primary_container
                            : Colors.on_surface_variant
                    }
                }

                // ---- standard / Top Hit icon + turning ShapeBadge medallion
                ShapeBadge {
                    id: rowBadge
                    anchors.fill: parent
                    // only the selected row (and one shrinking away) draws its shape
                    visible: !row.isClip && (row.rowFocused || row.launching || rowBadge.scale > 0.01)
                    calmRest: false
                    shapeRest: row.topHit ? "cookie9" : "cookie4"
                    shapeActive: "clover4"
                    active: row.launching
                    spinning: row.rowFocused && row.visible
                    badgeScale: row.launching ? 1.3 : (row.rowFocused ? 1 : 0)
                    color: row.topHit ? Colors.primary : Colors.primary_container
                }
                IconImage {
                    id: rowIcon
                    anchors.centerIn: parent
                    implicitSize: row.topHit ? 42 : parent.s - 10
                    source: row.isClip ? "" : Launcher.iconFor(row.result)
                    visible: !row.isClip && source.toString() !== "" && status !== Image.Error
                    scale: iconScaleS.value
                }
                // an emoji is its own icon
                Text {
                    anchors.centerIn: parent
                    visible: !row.isClip && !!row.result && !!row.result.emoji
                    text: visible ? row.result.emoji : ""
                    font.pixelSize: Math.round(parent.s * 0.55)
                    scale: iconScaleS.value
                }
                Icon {
                    anchors.centerIn: parent
                    visible: !row.isClip && !rowIcon.visible && !(row.result && row.result.emoji)
                    size: row.topHit ? 28 : 22
                    name: row.result ? row.result.glyph : "apps"
                    color: row.rowFocused
                        ? (row.topHit ? Colors.on_primary : Colors.on_primary_container)
                        : Colors.on_surface_variant
                }
            }
            ColumnLayout {
                id: texts
                readonly property string subText: row.result ? [row.kindLabel, row.result.subtitle].filter(s => s).join(" · ") : ""
                readonly property color subColor: row.topHit
                    ? (row.rowFocused ? Colors.on_primary_container : Colors.on_surface_variant)
                    : (row.rowFocused ? Colors.on_secondary_container : Colors.on_surface_variant)
                Layout.fillWidth: true
                spacing: row.topHit ? 2 : 0
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    StyledText {
                        // alone on its line (nothing to trail it) it takes the width, or the layout centres it
                        Layout.fillWidth: !row.inline || texts.subText.length === 0
                        Layout.maximumWidth: row.inline && texts.subText.length > 0 ? row.width * 0.45 : Number.POSITIVE_INFINITY
                        role: row.topHit ? "titleLarge" : "bodyLarge"
                        preset: row.topHit ? "editorial" : ""
                        emphasized: row.topHit || row.rowFocused
                        active: row.rowFocused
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
                        opacity: row.rowFocused ? 0.85 : 1
                        elide: Text.ElideRight
                        text: texts.subText
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: !row.inline && text.length > 0
                    role: "bodyMedium"
                    color: texts.subColor
                    opacity: row.rowFocused ? 0.85 : 1
                    elide: Text.ElideRight
                    text: texts.subText
                }
            }
            // clipboard pinned badge
            Rectangle {
                visible: row.isClip && !!row.result.pinned
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                radius: Motion.shapeFull
                color: Colors.tertiary_container
                Icon {
                    anchors.centerIn: parent
                    size: 14
                    name: "keep"
                    color: Colors.on_tertiary_container
                }
            }
            // clipboard Enter hint
            KeyCap {
                visible: row.isClip
                text: "↵"
                tint: main.contentColor
                opacity: row.rowFocused ? 1 : 0
                Behavior on opacity { Fade {} }
            }
            // The trailing controls are built only on the rows that use them (every keystroke builds the
            // new rows; these were ~40% of a row). The hover-shown app buttons are built on the first hover or
            // selection, into space that is always reserved, so nothing moves with the pointer.

            // vivid Top Hit trailing action pill
            Loader {
                active: row.topHit
                visible: active && !row.expanded && !!item && item.opacity > 0.01
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: Rectangle {
                    implicitHeight: 34
                    implicitWidth: topHitCue.implicitWidth + 22
                    radius: height / 2
                    color: Colors.primary
                    opacity: row.rowFocused ? 1 : 0
                    Behavior on opacity { Fade {} }
                    Row {
                        id: topHitCue
                        anchors.centerIn: parent
                        spacing: 6
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            preset: "badge"
                            color: Colors.on_primary
                            text: !row.result ? "Open"
                                : row.result.kind === "window" ? "Switch"
                                : row.result.kind === "web" ? "Search"
                                : "Open"
                        }
                        KeyCap {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "↵"
                            tint: Colors.on_primary
                        }
                    }
                }
            }
            // pin to dock: outlined glyph when unpinned, filled when pinned (s: 40 × 40)
            Loader {
                active: row.trailBuilt
                visible: row.isApp
                Layout.preferredWidth: 40
                Layout.preferredHeight: 40
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: IconButton {
                    icon: "keep"
                    checkable: true
                    checked: row.pinned
                    contentColor: row.topHit && row.rowFocused ? Colors.on_primary_container
                        : row.pinned ? Colors.primary : Colors.on_surface_variant
                    // built on a hover: fades in from 0 like the others
                    opacity: 0
                    Component.onCompleted: opacity = Qt.binding(() => row.pinned || main.hovered || hovered ? 1 : 0)
                    Behavior on opacity { Fade {} }
                    onClicked: row.pinToggled()
                    Tooltip { text: row.pinned ? "Unpin from dock" : "Pin to dock"; keys: "⇧↵" }
                }
            }
            // remove from recent history (Recent strip only)
            Loader {
                active: row.removable && row.isApp
                visible: active
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: IconButton {
                    size: "xs"
                    icon: "close"
                    contentColor: row.rowFocused ? Colors.on_secondary_container : Colors.on_surface_variant
                    opacity: main.hovered || hovered ? 1 : 0
                    Behavior on opacity { Fade {} }
                    onClicked: row.removeRequested()
                    Tooltip { text: "Remove from recent" }
                }
            }
            // hide app from launcher (persisted; restorable from Hidden drawer) (xs: 32 × 32)
            Loader {
                active: row.trailBuilt
                visible: row.isApp
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: IconButton {
                    size: "xs"
                    icon: "visibility_off"
                    contentColor: row.topHit && row.rowFocused ? Colors.on_primary_container
                        : row.rowFocused ? Colors.on_secondary_container : Colors.on_surface_variant
                    opacity: 0
                    Component.onCompleted: opacity = Qt.binding(() => main.hovered || hovered ? 1 : 0)
                    Behavior on opacity { Fade {} }
                    onClicked: row.hideRequested()
                    Tooltip { text: "Hide from launcher" }
                }
            }
            // apps with desktop actions unfold them (same as Tab)
            Loader {
                active: row.acts.length > 0
                visible: active
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: IconButton {
                    icon: "chevron_right"
                    iconRotation: row.expanded ? 90 : 0
                    contentColor: row.topHit && row.rowFocused ? Colors.on_primary_container
                        : row.rowFocused ? Colors.on_secondary_container : Colors.on_surface_variant
                    opacity: row.expanded || row.current || main.hovered || hovered ? 1 : 0.45
                    Behavior on opacity { Fade {} }
                    onClicked: row.expandToggled()
                    Tooltip { text: row.expanded ? "Hide actions" : "Show actions"; keys: "Tab" }
                }
            }
            // file rows: Quick Look, with its key beside it while the row is selected
            Loader {
                active: !!row.result && row.result.kind === "file"
                visible: active
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: Row {
                    spacing: 14
                    KeyCap {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "⇧Space"
                        tint: main.contentColor
                        opacity: row.rowFocused ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "visibility"
                        opacity: row.rowFocused || main.hovered || hovered ? 1 : 0
                        Behavior on opacity { Fade {} }
                        onClicked: row.lookToggled()
                        Tooltip { text: "Quick Look"; keys: "⇧Space" }
                    }
                }
            }
        }
    }

    // the app's actions unfold inside a recessed connected M3E Bento well; the rows below slide down with the spring
    Collapse {
        id: subs
        y: head.height + main.height
        width: parent.width
        open: row.expanded
        frameSpring: true
        gap: 6

        Rectangle {
            id: subsCard
            x: 12
            width: Math.max(0, subs.width - 24)
            implicitHeight: subCol.implicitHeight + 12
            radius: Motion.shapeLargeIncreased
            color: Colors.surface_container

            SpringValue {
                id: subSelY
                target: row.sub >= 0 ? row.sub * (row.subH + 2) : 0
                stiffness: 750
                ratio: 0.82
                epsilon: 0.5
            }

            // gliding selection pill inside the connected action well
            Rectangle {
                x: 6
                y: 6 + subSelY.value
                width: Math.max(0, subsCard.width - 12)
                height: row.subH
                radius: Motion.shapeLarge
                color: Colors.secondary_container
                opacity: row.sub >= 0 ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }
            }

            Column {
                id: subCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 6
                spacing: 2
                Repeater {
                    // built when the row unfolds, dropped once it has folded shut
                    model: subs.visible ? row.acts : []
                    delegate: Clickable {
                        id: subRow
                        required property var modelData
                        required property int index
                        readonly property bool selected: row.sub === index
                        width: subCol.width
                        height: row.subH
                        restRadius: Motion.shapeLarge
                        pressedRadius: Motion.shapeMedium
                        color: "transparent"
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
                            anchors.leftMargin: 10
                            anchors.rightMargin: 12
                            spacing: 12
                            Rectangle {
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                radius: Motion.shapeSmall
                                color: subRow.selected ? Colors.primary_container : Colors.surface_container_highest
                                Behavior on color { ColorFade {} }
                                SpringValue {
                                    id: subIconS
                                    target: subRow.selected ? 1.12 : 1
                                    stiffness: 800
                                    ratio: 0.72
                                    epsilon: 0.002
                                }
                                IconImage {
                                    id: subIcon
                                    anchors.centerIn: parent
                                    implicitSize: 18
                                    source: Launcher.iconSource(subRow.modelData.icon || (row.result ? row.result.iconName : ""))
                                    visible: source.toString() !== "" && status !== Image.Error
                                    scale: subIconS.value
                                }
                                Icon {
                                    anchors.centerIn: parent
                                    visible: !subIcon.visible
                                    size: 16
                                    name: "bolt"
                                    color: subRow.selected ? Colors.on_primary_container : Colors.on_surface_variant
                                }
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "bodyMedium"
                                emphasized: subRow.selected
                                active: subRow.selected
                                color: subRow.contentColor
                                elide: Text.ElideRight
                                text: subRow.modelData.name
                            }
                            KeyCap {
                                text: "↵"
                                tint: subRow.contentColor
                                opacity: subRow.selected ? 1 : 0
                                Behavior on opacity { Fade {} }
                            }
                        }
                    }
                }
            }
        }
    }
}
