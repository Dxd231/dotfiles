pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtMultimedia
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Clipboard history, the launcher's Spotlight twin: a floating full-round search bar with type filters, and a
// panel 8 px below it with the history (Pinned / Today / Yesterday / This week / Earlier) on the left and a large
// preview on the right (text, a link, a colour, an image, or a looping muted video). Enter pastes into the
// window underneath, Shift+Enter only copies. The data lives in Services/Clipboard.
// Built on demand by its handle (Modules/ClipboardManager.qml), which owns the IPC.
Item {
    id: root

    property bool isOpenClipB: false
    property string query: ""
    property string filter: "all"
    property int selectedIndex: 0
    // row wave on open: `stage` counts up and each row rises in when it passes its index
    property int stage: 0
    property bool dirty: false
    // the clip being pasted or copied: its tile swells and the panel squashes before the fold
    property string workingKey: ""
    property real squish: 0
    // the first press of "clear history" only asks
    property bool confirmWipe: false
    property real lastMouseX: -1
    property real lastMouseY: -1

    readonly property var filters: [
        { key: "all", label: "All", icon: "content_paste" },
        { key: "text", label: "Text", icon: "notes" },
        { key: "link", label: "Links", icon: "link" },
        { key: "image", label: "Images", icon: "image" },
        { key: "video", label: "Videos", icon: "movie" }
    ]
    readonly property int filterIndex: Math.max(0, filters.findIndex(f => f.key === root.filter))
    readonly property var activeFilterInfo: filters[filterIndex] || filters[0]
    readonly property color filterAccent: (root.filter === "link" || root.filter === "video") ? Colors.tertiary
        : root.filter === "image" ? Colors.secondary
        : Colors.primary
    readonly property color filterOnAccent: (root.filter === "link" || root.filter === "video") ? Colors.on_tertiary
        : root.filter === "image" ? Colors.on_secondary
        : Colors.on_primary
    readonly property color filterContainer: (root.filter === "link" || root.filter === "video") ? Colors.tertiary_container
        : root.filter === "image" ? Colors.secondary_container
        : Colors.primary_container
    readonly property color filterOnContainer: (root.filter === "link" || root.filter === "video") ? Colors.on_tertiary_container
        : root.filter === "image" ? Colors.on_secondary_container
        : Colors.on_primary_container
    function openLauncher() {
        root.isOpenClipB = false;
        Clipboard.switchToLauncher();
    }
    readonly property var filterCounts: Clipboard.countsFor(root.query)
    function sectionOf(e) {
        if (!e)
            return "";
        if (e.pinned)
            return "Pinned";
        if (!e.time)
            return "Earlier";
        const d = new Date(e.time);
        d.setHours(0, 0, 0, 0);
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        const days = Math.round((today - d) / 86400000);
        return days <= 0 ? "Today" : days === 1 ? "Yesterday" : days < 7 ? "This week" : "Earlier";
    }

    // pins first, then the history minus what's pinned already; kept warm while closed so rows exist before open
    readonly property var liveItems: {
        const tokens = root.query.trim().toLowerCase().split(/\s+/).filter(t => t.length > 0);
        const pinned = new Set(Clipboard.pins.map(p => p.kind + "\n" + p.preview));
        const out = [];
        for (const p of Clipboard.pins)
            if (Clipboard.inFilter(p, root.filter) && Clipboard.matches(p, tokens))
                out.push(p);
        for (const e of Clipboard.entries)
            if (!pinned.has(e.kind + "\n" + e.preview) && Clipboard.inFilter(e, root.filter) && Clipboard.matches(e, tokens))
                out.push(e);
        return out;
    }
    // stays put while a pasted clip folds away (the copy re-lists the history)
    property var items: []
    onLiveItemsChanged: if (root.workingKey === "") root.items = root.liveItems
    Component.onCompleted: root.items = root.liveItems
    readonly property var current: root.items[root.selectedIndex] ?? null
    readonly property var currentFacts: root.current && (root.current.kind === "video" || root.current.kind === "file") ? Clipboard.factsFor(root.current) : null
    function resetScroll() {
        scroller.stop();
        list.currentIndex = root.selectedIndex;
        list.positionViewAtBeginning();
    }
    function resetState() {
        stageTimer.stop();
        root.stage = 0;
        root.workingKey = "";
        root.squish = 0;
        squishS.jump(0);
        searchField.text = "";
        root.filter = "all";
        root.selectedIndex = 0;
        root.resetScroll();
    }
    onItemsChanged: {
        if (root.selectedIndex >= root.items.length)
            root.selectedIndex = Math.max(0, root.items.length - 1);
        Qt.callLater(() => {
            list.currentIndex = root.selectedIndex;
            if (root.selectedIndex === 0)
                root.resetScroll();
        });
    }
    onQueryChanged: {
        root.selectedIndex = 0;
        Qt.callLater(root.resetScroll);
    }
    onFilterChanged: {
        root.selectedIndex = 0;
        Qt.callLater(root.resetScroll);
    }
    // the full text loads once the selection rests
    onCurrentChanged: previewRest.restart()
    Timer {
        id: previewRest
        interval: 90
        onTriggered: Clipboard.loadPreview(root.current)
    }

    onIsOpenClipBChanged: {
        if (isOpenClipB) {
            if (root.dirty)
                root.resetState();
            dirty = true;
            root.lastMouseX = -1;
            root.lastMouseY = -1;
            closeLater.stop();
            Clipboard.refresh();
            searchField.forceActiveFocus();
            stageTimer.restart();
            Qt.callLater(root.resetScroll);
        } else {
            root.confirmWipe = false;
        }
    }
    Timer {
        id: stageTimer
        interval: 35
        repeat: true
        onTriggered: {
            if (root.stage < 10)
                root.stage++;
            else
                stop();
        }
    }
    Timer {
        id: closeLater
        interval: 150
        onTriggered: root.isOpenClipB = false
    }
    Timer {
        id: wipeAsk
        interval: 4000
        onTriggered: root.confirmWipe = false
    }

    // Enter: copy and paste into the window underneath; Shift+Enter: copy only
    function activate(e, paste) {
        if (!e)
            return;
        root.workingKey = e.key;
        Clipboard.copy(e, paste);
        root.squish = 1;
        closeLater.restart();
    }
    function editCurrent() {
        if (!Clipboard.canEdit(root.current))
            return;
        root.workingKey = root.current.key;
        Clipboard.edit(root.current);
        root.squish = 1;
        closeLater.restart();
    }
    function removeCurrent() {
        if (root.current)
            Clipboard.remove(root.current);
    }
    function wipe() {
        if (!root.confirmWipe) {
            root.confirmWipe = true;
            wipeAsk.restart();
            return;
        }
        root.confirmWipe = false;
        Clipboard.wipe();
    }
    function move(by) {
        if (root.items.length === 0)
            return;
        root.selectedIndex = Math.max(0, Math.min(root.items.length - 1, root.selectedIndex + by));
    }
    function cycleFilter(by) {
        const i = root.filters.findIndex(f => f.key === root.filter);
        root.filter = root.filters[(i + by + root.filters.length) % root.filters.length].key;
    }
    function pointerMoved(p) {
        if (root.lastMouseX < 0) {
            root.lastMouseX = p.x;
            root.lastMouseY = p.y;
            return false;
        }
        if (Math.hypot(p.x - root.lastMouseX, p.y - root.lastMouseY) < 4)
            return false;
        root.lastMouseX = p.x;
        root.lastMouseY = p.y;
        return true;
    }

    function handleKey(event) {
        const ctrl = event.modifiers & Qt.ControlModifier;
        const shift = event.modifiers & Qt.ShiftModifier;
        const alt = event.modifiers & Qt.AltModifier;
        const k = event.key;
        if (ctrl && shift && k === Qt.Key_Delete)
            root.wipe();
        else if (alt && k === Qt.Key_P)
            Clipboard.togglePin(root.current);
        else if (alt && k === Qt.Key_E)
            root.editCurrent();
        else if (ctrl && (k === Qt.Key_N || k === Qt.Key_J) || k === Qt.Key_Down)
            root.move(1);
        else if (ctrl && (k === Qt.Key_P || k === Qt.Key_K) || k === Qt.Key_Up)
            root.move(-1);
        else if (k === Qt.Key_PageDown)
            root.move(6);
        else if (k === Qt.Key_PageUp)
            root.move(-6);
        else if (ctrl && k === Qt.Key_Home)
            root.move(-9999);
        else if (ctrl && k === Qt.Key_End)
            root.move(9999);
        else if (ctrl && k === Qt.Key_Tab)
            root.openLauncher();
        else if (k === Qt.Key_Tab)
            root.cycleFilter(1);
        else if (k === Qt.Key_Backtab)
            root.cycleFilter(-1);
        else if (k === Qt.Key_Return || k === Qt.Key_Enter)
            root.activate(root.current, !shift);
        else if (k === Qt.Key_Delete && searchField.cursorPosition === searchField.text.length)
            root.removeCurrent();
        else if (k === Qt.Key_Escape) {
            if (root.confirmWipe)
                root.confirmWipe = false;
            else
                root.isOpenClipB = false;
        } else
            return;
        event.accepted = true;
    }

    PanelWindow {
        id: panelWindow
        WlrLayershell.namespace: "quickshell:clipboardmanager"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.isOpenClipB ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }
        exclusiveZone: -1
        color: "transparent"
        visible: root.isOpenClipB || openS.value > 0.01

        readonly property real cardW: Math.min(1040, Math.max(760, width - 48))
        readonly property real cardX: Math.round((width - cardW) / 2)
        readonly property real cardTop: Math.round(height * 0.2)
        readonly property real gap: 8
        readonly property real fullH: Math.max(340, Math.min(540, height - cardTop - pill.height - gap - 24 - 120))
        readonly property real panelH: root.items.length > 0 ? fullH : 240

        // open: expressive default spring; close: no overshoot, quicker (the launcher's)
        SpringValue {
            id: openS
            target: root.isOpenClipB ? 1 : 0
            stiffness: root.isOpenClipB ? 380 : 700
            ratio: root.isOpenClipB ? 0.8 : 1
            epsilon: 0.002
            onValueChanged: {
                if (root.dirty && !root.isOpenClipB && value < 0.02) {
                    root.dirty = false;
                    root.resetState();
                }
            }
        }
        SpringValue {
            id: hugS
            target: root.isOpenClipB ? panelWindow.panelH : 0
            stiffness: root.isOpenClipB ? 380 : 700
            ratio: root.isOpenClipB ? 0.8 : 1
            epsilon: 0.5
        }
        SpringValue {
            id: squishS
            target: root.squish
            stiffness: 800
            ratio: 0.6
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.isOpenClipB = false
        }

        // ---- the panel under the bar: history on the left, preview on the right
        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 3
            opacity: card.opacity
            transform: Scale {
                origin.x: card.width / 2
                origin.y: 0
                xScale: card.squash
                yScale: card.squash
            }
        }
        ClippingRectangle {
            id: card
            readonly property real p: openS.value
            readonly property real squash: 1 - 0.05 * squishS.value
            x: panelWindow.cardX
            y: panelWindow.cardTop + pill.height + panelWindow.gap
            width: panelWindow.cardW
            height: Math.max(0, hugS.value)
            visible: height > 1
            radius: Math.min(Motion.shapeExtraLarge, height / 2)
            color: Colors.surface_container_high
            opacity: Math.max(0, Math.min(1, card.p / 0.6, height / 48))
            transform: Scale {
                origin.x: card.width / 2
                origin.y: 0
                xScale: card.squash
                yScale: card.squash
            }

            // swallow clicks so they don't close the view
            MouseArea { anchors.fill: parent }

            Item {
                id: content
                width: panelWindow.cardW
                height: panelWindow.fullH

                // ---- history
                ListView {
                    id: list
                    x: 12
                    y: 12
                    width: 416
                    height: panelWindow.panelH - 24
                    clip: true
                    spacing: 2
                    // diffed, not reset: a keystroke filters the same clip objects, so every row still shown is
                    // kept and only the new ones are built (by identity: comparing 600 clips by content cost more
                    // than it saved). A new copy re-lists the history as new objects and rebuilds as before.
                    model: ScriptModel {
                        values: root.items
                        comparisonMode: ObjectComparison.Identity
                    }
                    currentIndex: root.selectedIndex
                    onCountChanged: Qt.callLater(() => { if (list.currentIndex !== root.selectedIndex) list.currentIndex = root.selectedIndex; })
                    Connections {
                        target: root
                        function onSelectedIndexChanged() { list.currentIndex = root.selectedIndex; }
                    }
                    highlightFollowsCurrentItem: false
                    ScrollIntoView { id: scroller; view: list }
                    boundsBehavior: Flickable.StopAtBounds
                    opacity: root.items.length > 0 ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }

                    delegate: ClipRow {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool _prevSame: index > 0 && root.sectionOf(root.items[index - 1]) === root.sectionOf(modelData)
                        readonly property bool _nextSame: index + 1 < root.items.length && root.sectionOf(root.items[index + 1]) === root.sectionOf(modelData)
                        width: list.width
                        entry: modelData
                        current: index === root.selectedIndex
                        working: root.workingKey === modelData.key
                        removing: !!Clipboard.removing[modelData.key]
                        header: !row._prevSame ? root.sectionOf(modelData) : ""
                        segPos: (!row._prevSame && !row._nextSame) ? "only" : !row._prevSame ? "first" : !row._nextSame ? "last" : "middle"
                        shownNow: index >= 9 || root.stage > index
                        onActivated: {
                            root.selectedIndex = row.index;
                            root.activate(row.modelData, true);
                        }
                        onPointerMoved: scene => {
                            if (root.pointerMoved(scene))
                                root.selectedIndex = row.index;
                        }
                    }
                }

                // ---- cinema preview pane
                ClippingRectangle {
                    id: pane
                    x: list.x + list.width + 12
                    y: 12
                    width: content.width - x - 12
                    height: panelWindow.panelH - 24
                    radius: Motion.shapeLargeIncreased
                    color: Colors.surface_container
                    opacity: root.items.length > 0 ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }

                    readonly property var e: root.current
                    readonly property string kind: e ? e.kind : ""
                    readonly property var facts: root.currentFacts
                    readonly property bool missing: !!facts && facts.exists === false
                    readonly property bool isPinned: !!pane.e && (!!pane.e.pinned || Clipboard.isPinned(pane.e))
                    readonly property string text: e ? ((Clipboard.previewKey === e.key && Clipboard.previewText !== "") ? Clipboard.previewText : (e.preview || "")) : ""
                    readonly property var stats: Clipboard.textStats(pane.text)
                    readonly property bool code: pane.stats.isCode
                    readonly property var colorInfo: pane.kind === "color" && pane.e ? Clipboard.colorFormats(pane.e.preview) : null
                    readonly property string bgMediaSrc: pane.kind === "image" ? Clipboard.imageFor(pane.e)
                        : pane.kind === "video" && !pane.missing && pane.facts && pane.facts.thumb ? "file://" + pane.facts.thumb
                        : pane.kind === "file" && !pane.missing ? Clipboard.pictureOf(pane.e, pane.facts)
                        : ""
                    readonly property color badgeBg: (pane.kind === "link" || pane.kind === "video") ? Colors.tertiary_container
                        : (pane.kind === "color" || (pane.kind === "text" && pane.code)) ? Colors.primary_container
                        : Colors.secondary_container
                    readonly property color badgeFg: (pane.kind === "link" || pane.kind === "video") ? Colors.on_tertiary_container
                        : (pane.kind === "color" || (pane.kind === "text" && pane.code)) ? Colors.on_primary_container
                        : Colors.on_secondary_container

                    // a new selection's preview lifts in
                    SpringValue {
                        id: swapS
                        stiffness: 700
                        ratio: 0.85
                        epsilon: 0.002
                    }
                    onEChanged: {
                        swapS.jump(0);
                        swapS.target = 1;
                        pane.playing = false;
                    }
                    // a video only loads once its play button is pressed (decoding every selected clip lagged the list)
                    property bool playing: false
                    Connections {
                        target: root
                        function onIsOpenClipBChanged() { pane.playing = false; }
                    }

                    // Full-bleed blurred artwork wash for images, videos, and picture files
                    Image {
                        id: paneBgArt
                        anchors.fill: parent
                        source: panelWindow.visible ? pane.bgMediaSrc : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        sourceSize: Qt.size(96, 96)
                        opacity: status === Image.Ready ? 0.55 : 0
                        Behavior on opacity { Fade {} }
                        layer.enabled: panelWindow.visible && status === Image.Ready
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blur: 1.0
                            blurMax: 48
                            autoPaddingEnabled: false
                        }
                    }

                    // Solid M3E scrim over blurred media for legibility
                    Rectangle {
                        anchors.fill: parent
                        color: paneBgArt.status === Image.Ready ? Qt.alpha(Colors.surface_container_lowest, 0.72) : "transparent"
                        Behavior on color { ColorFade {} }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12

                        // top metadata bar: vivid kind · size · time pill + optional Code & text stats badges
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.minimumHeight: 32
                            spacing: 8
                            Rectangle {
                                id: kindBadge
                                SpringValue {
                                    id: kindBadgeW
                                    target: kindRow.implicitWidth + 24
                                    instant: !panelWindow.visible || value < 1
                                    stiffness: 800
                                    ratio: 0.85
                                    epsilon: 0.5
                                }
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredHeight: 30
                                Layout.preferredWidth: Math.max(48, kindBadgeW.value)
                                radius: height / 2
                                color: pane.badgeBg
                                clip: true
                                Behavior on color { ColorFade {} }
                                Row {
                                    id: kindRow
                                    anchors.left: parent.left
                                    anchors.leftMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        size: 16
                                        name: ({ link: "link", color: "palette", image: "image", video: "movie", file: "description" })[pane.kind] ?? "notes"
                                        color: pane.badgeFg
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        preset: "badge"
                                        color: pane.badgeFg
                                        text: Clipboard.metaOf(pane.e, pane.facts)
                                    }
                                }
                            }
                            Rectangle {
                                visible: pane.kind === "text" && pane.code
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredHeight: 26
                                Layout.preferredWidth: codeTag.implicitWidth + 18
                                radius: height / 2
                                color: Colors.tertiary_container
                                StyledText {
                                    id: codeTag
                                    anchors.centerIn: parent
                                    role: "labelMedium"
                                    preset: "badge"
                                    color: Colors.on_tertiary_container
                                    text: "Code"
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                visible: pane.kind === "text" && pane.stats.chars > 0
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredHeight: 26
                                Layout.preferredWidth: statsTag.implicitWidth + 18
                                radius: height / 2
                                color: Colors.surface_container_highest
                                StyledText {
                                    id: statsTag
                                    anchors.centerIn: parent
                                    role: "labelSmall"
                                    preset: "eyebrow"
                                    color: Colors.on_surface_variant
                                    text: pane.stats.isShort
                                        ? pane.stats.words + (pane.stats.words === 1 ? " word" : " words") + " · " + pane.stats.chars + " chars"
                                        : pane.stats.lines + (pane.stats.lines === 1 ? " line" : " lines") + " · " + pane.stats.chars + " chars"
                                }
                            }
                        }

                        // the clip itself
                        Item {
                            id: stagePane
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            opacity: swapS.value
                            transform: Translate { y: (1 - swapS.value) * 10 }

                            // editorial short-text quote stage (<= 140 chars, <= 3 lines, non-code)
                            ClippingRectangle {
                                anchors.fill: parent
                                visible: pane.kind === "text" && pane.stats.isShort
                                radius: Motion.shapeExtraLarge
                                color: Colors.surface_container_low
                                Behavior on color { ColorFade {} }

                                MaterialShape {
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.rightMargin: -24
                                    anchors.bottomMargin: -28
                                    width: 152
                                    height: 152
                                    shape: "puffy"
                                    color: Qt.alpha(Colors.primary, 0.09)
                                }

                                TextEdit {
                                    anchors.centerIn: parent
                                    width: parent.width - 48
                                    readOnly: true
                                    selectByMouse: true
                                    wrapMode: TextEdit.Wrap
                                    horizontalAlignment: TextEdit.AlignHCenter
                                    renderType: Text.QtRendering
                                    color: Colors.on_surface
                                    selectionColor: Colors.primary
                                    selectedTextColor: Colors.on_primary
                                    font.family: Typography.family
                                    font.pixelSize: Typography.size("headlineSmall")
                                    font.weight: Typography.weight("headlineSmall", true)
                                    font.variableAxes: Typography.roleAxes("headlineSmall", true, "editorial")
                                    font.letterSpacing: Typography.trackingFor("headlineSmall", true, "editorial")
                                    // only while this stage shows: a hidden TextEdit still lays out all of its text
                                    text: pane.kind === "text" && pane.stats.isShort ? pane.text.trim() : ""
                                }
                            }

                            // code & long-text stage: recessed editorial / monospace document frame, selectable
                            Rectangle {
                                anchors.fill: parent
                                visible: (pane.kind === "text" && !pane.stats.isShort) || pane.kind === "binary"
                                radius: Motion.shapeExtraLarge
                                color: pane.code ? Colors.surface_container_lowest : Colors.surface_container_low
                                Behavior on color { ColorFade {} }

                                Flickable {
                                    id: textFlick
                                    anchors.fill: parent
                                    anchors.margins: 18
                                    contentHeight: textBody.implicitHeight
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds
                                    TextEdit {
                                        id: textBody
                                        width: textFlick.width
                                        readOnly: true
                                        selectByMouse: true
                                        wrapMode: TextEdit.Wrap
                                        renderType: Text.QtRendering
                                        color: Colors.on_surface
                                        selectionColor: Colors.primary
                                        selectedTextColor: Colors.on_primary
                                        font.family: pane.code ? Typography.familyMono : Typography.family
                                        font.pixelSize: Typography.size(pane.code ? "bodyMedium" : "bodyLarge")
                                        font.weight: Typography.weight(pane.code ? "bodyMedium" : "bodyLarge")
                                        font.letterSpacing: Typography.tracking(pane.code ? "bodyMedium" : "bodyLarge")
                                        // only while this stage shows (it lays out up to 200 KB of text)
                                        text: pane.kind === "binary" ? "Binary data, " + (pane.e ? pane.e.preview.replace(/^\[\[ binary data |\s*\]\]$/g, "") : "")
                                            : pane.kind === "text" && !pane.stats.isShort ? pane.text : ""
                                    }
                                }
                            }

                            // vivid tertiary_container link hero stage
                            ClippingRectangle {
                                anchors.fill: parent
                                visible: pane.kind === "link"
                                radius: Motion.shapeExtraLarge
                                color: Colors.tertiary_container

                                MaterialShape {
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.rightMargin: -26
                                    anchors.bottomMargin: -26
                                    width: 156
                                    height: 156
                                    shape: "softBurst"
                                    color: Qt.alpha(Colors.on_tertiary_container, 0.08)
                                }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: parent.width - 40
                                    spacing: 12
                                    ShapeBadge {
                                        id: linkBadge
                                        readonly property real badgeSz: Math.min(80, Math.max(54, stagePane.height - 170))
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.preferredWidth: badgeSz
                                        Layout.preferredHeight: badgeSz
                                        visible: pane.kind === "link"
                                        calmRest: false
                                        shapeRest: "cookie9"
                                        spinning: visible && root.isOpenClipB
                                        color: Colors.tertiary
                                        Icon { anchors.centerIn: parent; size: Math.round(linkBadge.badgeSz * 0.44); name: "public"; color: Colors.on_tertiary }
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        role: "headlineMedium"
                                        preset: "editorial"
                                        color: Colors.on_tertiary_container
                                        elide: Text.ElideRight
                                        text: pane.kind === "link" ? (pane.e.preview.trim().match(/^\w+:\/\/([^/?#]+)/) || [, ""])[1].replace(/^www\./, "") : ""
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: urlText.implicitHeight + 16
                                        radius: Motion.shapeLarge
                                        color: Colors.surface_container_low
                                        StyledText {
                                            id: urlText
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                            role: "bodyMedium"
                                            color: Colors.on_surface_variant
                                            wrapMode: Text.WrapAnywhere
                                            maximumLineCount: 2
                                            elide: Text.ElideRight
                                            text: pane.kind === "link" ? (pane.text || pane.e.preview).trim() : ""
                                        }
                                    }
                                    Row {
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: 8
                                        Clickable {
                                            implicitHeight: 36
                                            implicitWidth: openLinkRow.implicitWidth + 24
                                            restRadius: height / 2
                                            pressedRadius: Motion.shapeMedium
                                            color: Colors.tertiary
                                            contentColor: Colors.on_tertiary
                                            onClicked: {
                                                Quickshell.execDetached(["xdg-open", (pane.text || pane.e.preview).trim()]);
                                                root.isOpenClipB = false;
                                            }
                                            Row {
                                                id: openLinkRow
                                                anchors.centerIn: parent
                                                spacing: 6
                                                Icon { anchors.verticalCenter: parent.verticalCenter; size: 18; name: "open_in_new"; color: Colors.on_tertiary }
                                                StyledText { anchors.verticalCenter: parent.verticalCenter; role: "labelLarge"; preset: "badge"; color: Colors.on_tertiary; text: "Open link" }
                                            }
                                        }
                                        Clickable {
                                            implicitHeight: 36
                                            implicitWidth: copyDomainRow.implicitWidth + 24
                                            restRadius: height / 2
                                            pressedRadius: Motion.shapeMedium
                                            color: Colors.surface_container_high
                                            contentColor: Colors.on_surface
                                            onClicked: Clipboard.copyText((pane.text || pane.e.preview).trim(), "URL")
                                            Row {
                                                id: copyDomainRow
                                                anchors.centerIn: parent
                                                spacing: 6
                                                Icon { anchors.verticalCenter: parent.verticalCenter; size: 17; name: "content_copy"; color: Colors.on_surface }
                                                StyledText { anchors.verticalCenter: parent.verticalCenter; role: "labelLarge"; preset: "badge"; color: Colors.on_surface; text: "Copy URL" }
                                            }
                                        }
                                    }
                                }
                            }

                            // interactive colour swatch stage with giant hero HEX & clickable HEX / RGB / HSL copy pills
                            ClippingRectangle {
                                id: swatchStage
                                anchors.fill: parent
                                visible: pane.kind === "color"
                                radius: Motion.shapeExtraLarge
                                color: pane.kind === "color" ? Clipboard.colorOf(pane.e.preview) : Colors.surface_container_low
                                Behavior on color { ColorFade {} }

                                readonly property bool lightBg: pane.colorInfo ? pane.colorInfo.light : true
                                readonly property color fg: lightBg ? "#1c1b1f" : "#ffffff"
                                readonly property color chipBg: lightBg ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.18)

                                MaterialShape {
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.rightMargin: -24
                                    anchors.topMargin: -24
                                    width: 152
                                    height: 152
                                    shape: "clover4"
                                    color: Qt.alpha(swatchStage.fg, 0.10)
                                }

                                // top-left raw palette pill
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.margins: 18
                                    height: 28
                                    width: swatchTagRow.implicitWidth + 20
                                    radius: height / 2
                                    color: swatchStage.chipBg
                                    Row {
                                        id: swatchTagRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            size: 15
                                            name: "palette"
                                            color: swatchStage.fg
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelMedium"
                                            preset: "eyebrow"
                                            color: swatchStage.fg
                                            text: pane.kind === "color" ? pane.e.preview.trim() : ""
                                        }
                                    }
                                }

                                // bottom-left giant hero HEX + clickable HEX / RGB / HSL copy pills
                                Column {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 20
                                    spacing: 12

                                    StyledText {
                                        role: "displayMedium"
                                        preset: "hero"
                                        color: swatchStage.fg
                                        text: pane.colorInfo ? pane.colorInfo.hex : (pane.kind === "color" ? pane.e.preview.trim() : "")
                                    }

                                    Flow {
                                        width: parent.width
                                        spacing: 8
                                        Repeater {
                                            model: pane.colorInfo ? [
                                                { label: "HEX", val: pane.colorInfo.hex },
                                                { label: "RGB", val: pane.colorInfo.rgb },
                                                { label: "HSL", val: pane.colorInfo.hsl }
                                            ].filter(x => x.val !== "") : []
                                            delegate: Clickable {
                                                id: fmtPill
                                                required property var modelData
                                                height: 32
                                                width: fmtRow.implicitWidth + 22
                                                restRadius: height / 2
                                                pressedRadius: Motion.shapeSmall
                                                color: swatchStage.chipBg
                                                contentColor: swatchStage.fg
                                                onClicked: Clipboard.copyText(fmtPill.modelData.val, fmtPill.modelData.label)
                                                Row {
                                                    id: fmtRow
                                                    anchors.centerIn: parent
                                                    spacing: 6
                                                    Icon {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        size: 14
                                                        name: "content_copy"
                                                        color: swatchStage.fg
                                                    }
                                                    StyledText {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        role: "labelMedium"
                                                        preset: "badge"
                                                        color: swatchStage.fg
                                                        text: fmtPill.modelData.val
                                                    }
                                                }
                                                Tooltip { text: "Copy " + fmtPill.modelData.label }
                                            }
                                        }
                                    }
                                }
                            }

                            // image: fitted, floating over the full-bleed blurred wash
                            ClippingRectangle {
                                anchors.centerIn: parent
                                visible: pane.kind === "image"
                                readonly property real ar: pane.e && pane.e.h > 0 ? pane.e.w / pane.e.h : 1
                                width: Math.min(parent.width, parent.height * ar, pane.e ? Math.max(48, pane.e.w) : parent.width)
                                height: width / ar
                                radius: Motion.shapeLarge
                                color: Colors.surface_container_highest
                                Image {
                                    anchors.fill: parent
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                    sourceSize.width: 1024
                                    source: pane.kind === "image" ? Clipboard.imageFor(pane.e) : ""
                                    opacity: status === Image.Ready ? 1 : 0
                                    Behavior on opacity { Fade {} }
                                }
                            }

                            // video: frame + cookie9 play medallion; pressed, plays muted and looping (no audio output)
                            ClippingRectangle {
                                id: videoBox
                                anchors.centerIn: parent
                                visible: pane.kind === "video" && !pane.missing
                                width: Math.min(parent.width, parent.height * 16 / 9)
                                height: width * 9 / 16
                                radius: Motion.shapeLarge
                                color: "black"
                                Image {
                                    anchors.fill: parent
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                    sourceSize.width: 480
                                    source: pane.kind === "video" && pane.facts && pane.facts.thumb ? "file://" + pane.facts.thumb : ""
                                    opacity: status === Image.Ready ? 1 : 0
                                    Behavior on opacity { Fade {} }
                                }
                                Loader {
                                    id: videoLoader
                                    anchors.fill: parent
                                    active: pane.playing && root.isOpenClipB && pane.kind === "video" && !!pane.facts && pane.facts.exists
                                    sourceComponent: Item {
                                        anchors.fill: parent
                                        readonly property bool running: player.playbackState === MediaPlayer.PlayingState
                                        function play() { player.play(); }
                                        function toggle() { running ? player.pause() : player.play(); }
                                        VideoOutput {
                                            id: videoOut
                                            anchors.fill: parent
                                            fillMode: VideoOutput.PreserveAspectFit
                                            opacity: player.playbackState === MediaPlayer.PlayingState && player.position > 0 ? 1 : 0
                                            Behavior on opacity { Fade {} }
                                        }
                                        MediaPlayer {
                                            id: player
                                            videoOutput: videoOut
                                            loops: MediaPlayer.Infinite
                                            source: pane.facts && pane.facts.exists ? "file://" + pane.facts.path : ""
                                            Component.onCompleted: if (source.toString() !== "") play()
                                            onSourceChanged: if (source.toString() !== "") play()
                                        }
                                    }
                                }
                                readonly property bool running: !!videoLoader.item && videoLoader.item.running
                                // a click on the playing clip pauses it, another resumes
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: pane.playing
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (videoLoader.item) videoLoader.item.toggle()
                                }
                                // vivid cookie9 play medallion
                                Item {
                                    id: playMedallion
                                    anchors.centerIn: parent
                                    width: 72
                                    height: 72
                                    readonly property bool shown: !videoBox.running
                                    SpringValue {
                                        id: playScaleS
                                        target: !playMedallion.shown ? 0.6 : playArea.pressed ? 0.92 : playArea.containsMouse ? 1.1 : 1.0
                                        stiffness: 700
                                        ratio: 0.78
                                        epsilon: 0.002
                                    }
                                    opacity: shown ? 1 : 0
                                    scale: playScaleS.value
                                    visible: opacity > 0.01
                                    Behavior on opacity { Fade {} }

                                    ShapeBadge {
                                        anchors.fill: parent
                                        shapeRest: "cookie9"
                                        spinning: playMedallion.shown && playMedallion.visible && root.isOpenClipB
                                        color: Colors.tertiary
                                        Icon {
                                            anchors.centerIn: parent
                                            size: 34
                                            name: "play_arrow"
                                            color: Colors.on_tertiary
                                        }
                                    }
                                    MouseArea {
                                        id: playArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: pane.playing ? (videoLoader.item && videoLoader.item.play()) : (pane.playing = true)
                                    }
                                }
                            }

                            // a file, or a link to one that has gone
                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width - 24
                                visible: pane.kind === "file" || pane.missing
                                spacing: 12
                                // a copied picture file: the picture, fitted on the large corner
                                ClippingRectangle {
                                    id: filePicBox
                                    readonly property string src: pane.missing ? "" : Clipboard.pictureOf(pane.e, pane.facts)
                                    readonly property real ar: filePic.implicitHeight > 0 ? filePic.implicitWidth / filePic.implicitHeight : 4 / 3
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredHeight: Math.min(pane.height - 230, (pane.width - 64) / ar)
                                    Layout.preferredWidth: Layout.preferredHeight * ar
                                    visible: src !== ""
                                    radius: Motion.shapeLarge
                                    color: Colors.surface_container_highest
                                    Image {
                                        id: filePic
                                        anchors.fill: parent
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                        sourceSize.width: 1024
                                        source: filePicBox.src
                                        opacity: status === Image.Ready ? 1 : 0
                                        Behavior on opacity { Fade {} }
                                    }
                                }
                                ShapeBadge {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredWidth: 96
                                    Layout.preferredHeight: 96
                                    visible: (pane.kind === "file" || pane.missing) && !filePicBox.visible
                                    shapeRest: pane.missing ? "softBurst" : "cookie4"
                                    color: pane.missing ? Colors.error_container : Colors.primary_container
                                    Icon {
                                        anchors.centerIn: parent
                                        size: 40
                                        name: pane.missing ? "error" : "description"
                                        color: pane.missing ? Colors.on_error_container : Colors.on_primary_container
                                    }
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    role: "titleLarge"
                                    emphasized: true
                                    elide: Text.ElideMiddle
                                    text: pane.missing ? "The file was moved or deleted" : Clipboard.titleOf(pane.e, pane.facts)
                                }
                                Rectangle {
                                    visible: !!pane.facts && !!pane.facts.path
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.maximumWidth: parent.width
                                    Layout.preferredHeight: 28
                                    Layout.preferredWidth: Math.min(parent.width, pathTxt.implicitWidth + 24)
                                    radius: height / 2
                                    color: Colors.surface_container_low
                                    StyledText {
                                        id: pathTxt
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        role: "bodySmall"
                                        color: Colors.on_surface_variant
                                        elide: Text.ElideMiddle
                                        text: pane.facts && pane.facts.path ? pane.facts.path.replace(Paths.home, "~") : ""
                                    }
                                }
                                Button {
                                    Layout.alignment: Qt.AlignHCenter
                                    visible: !pane.missing && !!pane.facts && !!pane.facts.path
                                    style: "tonal"
                                    icon: "folder_open"
                                    text: "Show in folder"
                                    onClicked: {
                                        Paths.showInFiles(pane.facts.path);
                                        root.isOpenClipB = false;
                                    }
                                }
                            }
                        }

                        // Android 16 Floating Vibrant Toolbar + Detached Tertiary Rounded-Square Paste FAB
                        Row {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 8

                            Toolbar {
                                id: toolbar
                                anchors.verticalCenter: parent.verticalCenter
                                vibrant: true
                                withFab: true

                                IconButton {
                                    size: "s"
                                    icon: "content_copy"
                                    contentColor: toolbar.contentColor
                                    enabled: !!pane.e && !pane.missing
                                    onClicked: root.activate(pane.e, false)
                                    Tooltip { text: "Copy only"; keys: "⇧↵" }
                                }
                                IconButton {
                                    size: "s"
                                    icon: "keep"
                                    checkable: true
                                    checked: pane.isPinned
                                    checkedRadius: height / 2
                                    contentColor: toolbar.contentColor
                                    onClicked: Clipboard.togglePin(pane.e)
                                    Tooltip { text: pane.isPinned ? "Unpin" : "Pin"; keys: "Alt+P" }
                                }
                                IconButton {
                                    size: "s"
                                    visible: Clipboard.canEdit(pane.e)
                                    icon: "edit"
                                    contentColor: toolbar.contentColor
                                    onClicked: root.editCurrent()
                                    Tooltip { text: "Edit in Satty"; keys: "Alt+E" }
                                }
                                IconButton {
                                    size: "s"
                                    visible: pane.kind === "link" || (!pane.missing && !!pane.facts && !!pane.facts.path)
                                    icon: pane.kind === "link" ? "open_in_new" : "folder_open"
                                    contentColor: toolbar.contentColor
                                    onClicked: {
                                        if (pane.kind === "link")
                                            Quickshell.execDetached(["xdg-open", (pane.text || pane.e.preview).trim()]);
                                        else if (pane.facts && pane.facts.path)
                                            Paths.showInFiles(pane.facts.path);
                                        root.isOpenClipB = false;
                                    }
                                    Tooltip { text: pane.kind === "link" ? "Open link" : "Show in folder" }
                                }
                                Item { width: 4; height: 1 }
                                IconButton {
                                    size: "s"
                                    icon: "delete"
                                    contentColor: toolbar.contentColor
                                    onClicked: root.removeCurrent()
                                    Tooltip { text: "Delete"; keys: "Del" }
                                }
                            }

                            Fab {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "tertiary"
                                size: "s"
                                icon: "content_paste"
                                enabled: !!pane.e && !pane.missing
                                onClicked: root.activate(pane.e, true)
                                Tooltip { text: "Paste"; keys: "↵" }
                            }
                        }
                    }
                }

                // nothing (matching) on the clipboard
                ColumnLayout {
                    id: emptyState
                    readonly property bool shown: root.items.length === 0 && root.workingKey === ""
                    SpringValue {
                        id: emptyS
                        target: emptyState.shown ? 1 : 0.6
                        stiffness: 700
                        ratio: 0.78
                        epsilon: 0.002
                    }
                    x: (content.width - width) / 2
                    y: (240 - height) / 2
                    visible: opacity > 0.02
                    opacity: shown ? 1 : 0
                    scale: emptyS.value
                    spacing: 16
                    Behavior on opacity { Fade {} }
                    // the empty-state shape: a still ghost
                    ShapeIcon {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 104
                        Layout.preferredHeight: 104
                        shape: "ghostish"
                        color: Colors.secondary_container
                        iconSize: 40
                        icon: root.query !== "" ? "search_off" : (root.filters.find(f => f.key === root.filter) || {}).icon || "content_paste"
                        iconColor: Colors.on_secondary_container
                    }
                    SwapText {
                        Layout.alignment: Qt.AlignHCenter
                        role: "titleMedium"
                        value: root.query !== "" ? "No matches" : !Clipboard.loaded ? "Loading…" : root.filter === "all" ? "Clipboard is empty" : "Nothing here yet"
                    }
                }
            }
        }

        // ---- the search bar: floating full-round cinema capsule with gliding filter dock & Launcher switcher
        Elevation {
            anchors.fill: pill
            radius: pill.radius
            level: 3
            opacity: pill.opacity
            transform: Scale {
                origin.x: pill.width / 2
                origin.y: pill.height / 2
                xScale: pill.zoom
                yScale: pill.zoom
            }
        }
        ClippingRectangle {
            id: pill
            readonly property real zoom: (0.92 + 0.08 * card.p) * card.squash
            x: panelWindow.cardX
            y: panelWindow.cardTop
            width: panelWindow.cardW
            height: 64
            radius: height / 2
            color: root.filter !== "all" ? root.filterContainer : Colors.surface_container_high
            Behavior on color { ColorFade {} }
            opacity: Math.max(0, Math.min(1, card.p / 0.6))
            transform: Scale {
                origin.x: pill.width / 2
                origin.y: pill.height / 2
                xScale: pill.zoom
                yScale: pill.zoom
            }
            MouseArea { anchors.fill: parent }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 0

                // vivid morphing badge reflecting active search or filter
                ShapeBadge {
                    id: searchBadge
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48
                    calmRest: false
                    shapeRest: "cookie4"
                    shapeActive: root.filter !== "all" ? "cookie9" : "clover4"
                    active: root.query.length > 0 || root.filter !== "all"
                    spinning: active && card.p > 0.5
                    color: active ? root.filterAccent : Colors.tertiary_container
                    Icon {
                        anchors.centerIn: parent
                        name: root.query.length > 0 ? "search" : root.activeFilterInfo.icon
                        color: searchBadge.active ? root.filterOnAccent : Colors.on_tertiary_container
                    }
                }

                TextInput {
                    id: searchField
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 8
                    color: root.filter !== "all" ? root.filterOnContainer : Colors.on_surface
                    selectionColor: root.filter !== "all" ? root.filterAccent : Colors.primary
                    selectedTextColor: root.filter !== "all" ? root.filterOnAccent : Colors.on_primary
                    font.family: Typography.family
                    font.pixelSize: Typography.size("titleLarge")
                    font.variableAxes: Typography.axes(Typography.size("titleLarge"))
                    font.weight: Typography.weight("titleLarge")
                    clip: true
                    onTextChanged: root.query = text
                    activeFocusOnTab: false
                    Keys.onPressed: event => root.handleKey(event)

                    Item {
                        anchors.fill: parent
                        opacity: searchField.text.length === 0 ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { Fade {} }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleLarge"
                            color: root.filter !== "all" ? Qt.alpha(root.filterOnContainer, 0.68) : Colors.on_surface_variant
                            value: root.filter === "all" ? "Search clipboard…" : "Search " + root.activeFilterInfo.label.toLowerCase() + "…"
                        }
                    }
                }

                IconButton {
                    icon: "close"
                    contentColor: root.filter !== "all" ? root.filterOnContainer : Colors.on_surface_variant
                    opacity: searchField.text.length > 0 ? 1 : 0
                    enabled: opacity > 0
                    visible: opacity > 0
                    Layout.rightMargin: 4
                    Behavior on opacity { Fade {} }
                    onClicked: {
                        searchField.text = "";
                        searchField.forceActiveFocus();
                    }
                    Tooltip {
                        text: "Clear search"
                        below: true
                    }
                }

                // gliding segmented filter dock with live per-type RollingDigits counts (Tab / Shift+Tab walk them)
                Rectangle {
                    id: filterDock
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 44
                    implicitWidth: filterRow.implicitWidth + 8
                    radius: height / 2
                    color: Colors.surface_container

                    property Item activeSeg: null
                    SpringValue {
                        id: dockX
                        target: filterDock.activeSeg ? filterDock.activeSeg.x : 0
                        instant: !panelWindow.visible || dockW.value < 1
                        stiffness: 700
                        ratio: 0.82
                        epsilon: 0.5
                    }
                    SpringValue {
                        id: dockW
                        target: filterDock.activeSeg ? filterDock.activeSeg.width : 0
                        instant: !panelWindow.visible || value < 1
                        stiffness: 700
                        ratio: 0.82
                        epsilon: 0.5
                    }

                    // gliding solid vivid selection pill
                    Rectangle {
                        x: 4 + dockX.value
                        y: 4
                        width: Math.max(24, dockW.value)
                        height: 36
                        radius: height / 2
                        color: root.filterAccent
                        visible: dockW.value > 1
                        Behavior on color { ColorFade {} }
                    }

                    Row {
                        id: filterRow
                        x: 4
                        y: 4
                        spacing: 2
                        Repeater {
                            id: filterRep
                            model: root.filters
                            delegate: Clickable {
                                id: seg
                                required property var modelData
                                required property int index
                                readonly property bool selected: root.filter === modelData.key
                                readonly property int count: root.filterCounts ? (root.filterCounts[modelData.key] || 0) : 0
                                function syncActive() {
                                    if (seg.selected)
                                        filterDock.activeSeg = seg;
                                }
                                Component.onCompleted: syncActive()
                                onSelectedChanged: syncActive()
                                implicitHeight: 36
                                implicitWidth: segRow.implicitWidth + 14
                                restRadius: height / 2
                                pressedRadius: Motion.shapeMedium
                                color: "transparent"
                                contentColor: selected ? root.filterOnAccent : Colors.on_surface_variant
                                onClicked: {
                                    root.filter = seg.modelData.key;
                                    searchField.forceActiveFocus();
                                }
                                Appear {
                                    shown: root.isOpenClipB
                                    delay: 90 + seg.index * 28
                                    frameSpring: true
                                }
                                Row {
                                    id: segRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        size: 17
                                        filled: seg.selected
                                        name: seg.modelData.icon
                                        color: seg.contentColor
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        preset: seg.selected ? "badge" : ""
                                        emphasized: seg.selected
                                        color: seg.contentColor
                                        text: seg.modelData.label
                                    }
                                    Rectangle {
                                        visible: seg.count > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 18
                                        width: Math.max(18, segCountDigits.implicitWidth + 8)
                                        radius: height / 2
                                        color: seg.selected ? Qt.alpha(seg.contentColor, 0.2) : Colors.surface_container_highest
                                        Behavior on color { ColorFade {} }
                                        RollingDigits {
                                            id: segCountDigits
                                            anchors.centerIn: parent
                                            role: "labelSmall"
                                            preset: "badge"
                                            color: seg.selected ? seg.contentColor : Colors.on_surface_variant
                                            text: String(seg.count)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // clear history: tonal icon at rest, expands ONLY on click into a vivid solid error confirmation pill
                Clickable {
                    id: wipeBtn
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: 8
                    SpringValue {
                        id: askS
                        target: root.confirmWipe ? 1 : 0
                        stiffness: 800
                        ratio: 0.8
                        epsilon: 0.002
                    }
                    implicitHeight: 42
                    implicitWidth: 42 + (askLabel.implicitWidth + 14) * askS.value
                    clip: true
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    color: root.confirmWipe ? Colors.error : Colors.surface_container_highest
                    contentColor: root.confirmWipe ? Colors.on_error : Colors.on_surface_variant
                    visible: Clipboard.entries.length > 0
                    onClicked: {
                        root.wipe();
                        searchField.forceActiveFocus();
                    }
                    Icon {
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        size: 22
                        name: "delete_sweep"
                        color: wipeBtn.contentColor
                    }
                    StyledText {
                        id: askLabel
                        x: 38
                        anchors.verticalCenter: parent.verticalCenter
                        opacity: askS.value
                        role: "labelLarge"
                        preset: "badge"
                        color: wipeBtn.contentColor
                        text: "Clear history?"
                    }
                    Tooltip {
                        text: root.confirmWipe ? "Click again to clear" : "Clear history"
                        keys: "Ctrl+Shift+Del"
                        below: true
                    }
                }

                // vivid fixed-width Clipboard <-> Launcher switcher pill (Ctrl+Tab or click; never shifts on hover)
                Clickable {
                    id: launcherSwitch
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: 6
                    readonly property bool clashPrimary: root.filter === "text"
                    implicitHeight: 42
                    implicitWidth: swRow.implicitWidth + 18
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    color: clashPrimary ? Colors.tertiary_container : Colors.primary_container
                    contentColor: clashPrimary ? Colors.on_tertiary_container : Colors.on_primary_container
                    onClicked: root.openLauncher()
                    Appear {
                        shown: root.isOpenClipB
                        delay: 140
                        frameSpring: true
                    }
                    Row {
                        id: swRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 20
                            name: "apps"
                            color: launcherSwitch.contentColor
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            preset: "badge"
                            color: launcherSwitch.contentColor
                            text: "Apps"
                        }
                        KeyCap {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "^⇥"
                            tint: launcherSwitch.contentColor
                        }
                    }
                    Tooltip {
                        text: "Switch to Launcher"
                        keys: "Ctrl+Tab"
                        below: true
                    }
                }
            }
        }
    }
}
