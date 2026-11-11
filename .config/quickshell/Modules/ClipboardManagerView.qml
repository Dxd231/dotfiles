pragma ComponentBehavior: Bound
import QtQuick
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
    function inFilter(e) {
        switch (root.filter) {
        case "text":
            return e.kind === "text" || e.kind === "color" || e.kind === "binary";
        case "link":
            return e.kind === "link";
        case "image":
            return e.kind === "image" || !!e.picture;
        case "video":
            return e.kind === "video" || e.kind === "file";
        }
        return true;
    }
    function matches(e, tokens) {
        if (tokens.length === 0)
            return true;
        const hay = [e.preview, e.name || "", e.kind, e.kind === "image" ? "image picture " + e.w + "x" + e.h : ""].join(" ").toLowerCase();
        return tokens.every(t => hay.includes(t));
    }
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

    // pins first, then the history minus what's pinned already; only built while the window shows
    readonly property var liveItems: {
        if (!panelWindow.visible)
            return [];
        const tokens = root.query.trim().toLowerCase().split(/\s+/).filter(t => t.length > 0);
        const pinned = new Set(Clipboard.pins.map(p => p.kind + "\n" + p.preview));
        const out = [];
        for (const p of Clipboard.pins)
            if (root.inFilter(p) && root.matches(p, tokens))
                out.push(p);
        for (const e of Clipboard.entries)
            if (!pinned.has(e.kind + "\n" + e.preview) && root.inFilter(e) && root.matches(e, tokens))
                out.push(e);
        return out;
    }
    // stays put while a pasted clip folds away (the copy re-lists the history)
    property var items: []
    onLiveItemsChanged: if (root.workingKey === "") root.items = root.liveItems
    readonly property var current: root.items[root.selectedIndex] ?? null
    readonly property var currentFacts: root.current && (root.current.kind === "video" || root.current.kind === "file") ? Clipboard.factsFor(root.current) : null
    onItemsChanged: if (root.selectedIndex >= root.items.length) root.selectedIndex = Math.max(0, root.items.length - 1)
    onQueryChanged: root.selectedIndex = 0
    onFilterChanged: root.selectedIndex = 0
    // the full text loads once the selection rests
    onCurrentChanged: previewRest.restart()
    Timer {
        id: previewRest
        interval: 90
        onTriggered: Clipboard.loadPreview(root.current)
    }

    onIsOpenClipBChanged: {
        if (isOpenClipB) {
            dirty = true;
            closeLater.stop();
            Clipboard.refresh();
            searchField.forceActiveFocus();
            stageTimer.restart();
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
        if (p.x === root.lastMouseX && p.y === root.lastMouseY)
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

        readonly property real cardW: 960
        readonly property real cardX: Math.round((width - cardW) / 2)
        readonly property real cardTop: Math.round(height * 0.2)
        readonly property real gap: 8
        readonly property real fullH: Math.max(320, Math.min(520, height - cardTop - pill.height - gap - 24 - 120))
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
                    stageTimer.stop();
                    root.stage = 0;
                    root.workingKey = "";
                    root.squish = 0;
                    squishS.jump(0);
                    searchField.text = "";
                    root.filter = "all";
                    root.selectedIndex = 0;
                    scroller.stop();
                    list.positionViewAtBeginning();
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
                    width: 400
                    height: panelWindow.panelH - 24
                    clip: true
                    reuseItems: true
                    spacing: 2
                    model: root.items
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

                    // selected row: secondary container on the expressive 16 px list shape; its two edges ride
                    // separate springs so it stretches toward the row it moves to
                    Rectangle {
                        id: blob
                        parent: list.contentItem
                        readonly property real topT: list.currentItem ? list.currentItem.y + list.currentItem.selY : topE
                        readonly property real bottomT: list.currentItem ? topT + list.currentItem.selH : bottomE
                        property real topE: 0
                        property real bottomE: 60
                        property real lastTop: 0
                        property bool movingDown: true
                        function sync() {
                            if (!list.currentItem)
                                return;
                            movingDown = topT > lastTop;
                            lastTop = topT;
                            topE = topT;
                            bottomE = bottomT;
                        }
                        onTopTChanged: sync()
                        onBottomTChanged: sync()
                        Behavior on topE { Spring { speed: blob.movingDown ? "default" : "fast" } }
                        Behavior on bottomE { Spring { speed: blob.movingDown ? "fast" : "default" } }
                        z: -1
                        width: list.width
                        y: topE
                        height: Math.max(8, bottomE - topE)
                        radius: Motion.shapeLarge
                        color: Colors.secondary_container
                        visible: list.count > 0
                        opacity: Math.max(0, Math.min(1, root.stage / 4))
                    }

                    delegate: ClipRow {
                        id: row
                        required property var modelData
                        required property int index
                        width: list.width
                        entry: modelData
                        current: index === root.selectedIndex
                        working: root.workingKey === modelData.key
                        removing: !!Clipboard.removing[modelData.key]
                        header: index === 0 || root.sectionOf(root.items[index - 1]) !== root.sectionOf(modelData) ? root.sectionOf(modelData) : ""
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

                // ---- preview
                Rectangle {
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
                    readonly property string text: e && Clipboard.previewKey === e.key ? Clipboard.previewText : ""
                    readonly property bool code: /\n[ \t]{2,}\S|[{};]\s*\n|^\s*(import|def|function|const|let|class|#include|fn|pub|use)\b/m.test(pane.text)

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

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 12

                        // kind · size · time
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                Layout.preferredHeight: 28
                                Layout.preferredWidth: kindRow.implicitWidth + 24
                                radius: height / 2
                                color: Colors.secondary_container
                                // the row takes its new width at once while the pill springs after it:
                                // pin it to the left pad and clip, so the pill reveals the words instead of them spilling out
                                clip: true
                                Behavior on Layout.preferredWidth { Spring { speed: "fast" } }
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
                                        color: Colors.on_secondary_container
                                    }
                                    SwapText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        color: Colors.on_secondary_container
                                        value: Clipboard.metaOf(pane.e, pane.facts)
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        // the clip itself
                        Item {
                            id: stagePane
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            opacity: swapS.value
                            transform: Translate { y: (1 - swapS.value) * 10 }

                            // text: monospace when it reads like code; selectable
                            Flickable {
                                id: textFlick
                                anchors.fill: parent
                                visible: pane.kind === "text" || pane.kind === "binary"
                                contentHeight: textBody.implicitHeight
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                TextEdit {
                                    id: textBody
                                    width: textFlick.width
                                    readOnly: true
                                    selectByMouse: true
                                    wrapMode: TextEdit.Wrap
                                    color: Colors.on_surface
                                    selectionColor: Colors.primary
                                    selectedTextColor: Colors.on_primary
                                    font.family: pane.code ? Typography.familyMono : Typography.family
                                    font.pixelSize: Typography.size(pane.code ? "bodyMedium" : "bodyLarge")
                                    font.weight: Typography.weight(pane.code ? "bodyMedium" : "bodyLarge")
                                    font.letterSpacing: Typography.tracking(pane.code ? "bodyMedium" : "bodyLarge")
                                    text: pane.kind === "binary" ? "Binary data, " + (pane.e ? pane.e.preview.replace(/^\[\[ binary data |\s*\]\]$/g, "") : "") : pane.text
                                }
                            }

                            // link: the site big, the full address under it
                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width - 32
                                visible: pane.kind === "link"
                                spacing: 12
                                ShapeBadge {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredWidth: 96
                                    Layout.preferredHeight: 96
                                    visible: pane.kind === "link"
                                    shapeRest: "cookie9"
                                    spinning: visible && root.isOpenClipB
                                    color: Colors.primary_container
                                    Icon { anchors.centerIn: parent; size: 40; name: "public"; color: Colors.on_primary_container }
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    role: "headlineSmall"
                                    emphasized: true
                                    elide: Text.ElideRight
                                    text: pane.kind === "link" ? (pane.e.preview.trim().match(/^\w+:\/\/([^/?#]+)/) || [, ""])[1].replace(/^www\./, "") : ""
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    role: "bodyMedium"
                                    color: Colors.on_surface_variant
                                    wrapMode: Text.WrapAnywhere
                                    maximumLineCount: 4
                                    elide: Text.ElideRight
                                    text: pane.kind === "link" ? (pane.text || pane.e.preview).trim() : ""
                                }
                                Button {
                                    Layout.alignment: Qt.AlignHCenter
                                    style: "tonal"
                                    icon: "open_in_new"
                                    text: "Open"
                                    onClicked: {
                                        Quickshell.execDetached(["xdg-open", (pane.text || pane.e.preview).trim()]);
                                        root.isOpenClipB = false;
                                    }
                                }
                            }

                            // colour: a big swatch with its value on it
                            Rectangle {
                                anchors.fill: parent
                                visible: pane.kind === "color"
                                radius: Motion.shapeLarge
                                color: pane.kind === "color" ? Clipboard.colorOf(pane.e.preview) : "transparent"
                                Behavior on color { ColorFade {} }
                                StyledText {
                                    anchors.left: parent.left
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 20
                                    role: "headlineMedium"
                                    emphasized: true
                                    color: Qt.colorEqual(parent.color, "transparent") || parent.color.hslLightness > 0.55 ? "black" : "white"
                                    text: pane.kind === "color" ? pane.e.preview.trim() : ""
                                }
                            }

                            // image: fitted, on the large corner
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

                            // video: its frame and a play button; pressed, the clip itself plays muted and looping (no audio output at all)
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
                                    source: pane.playing && root.isOpenClipB && pane.kind === "video" && pane.facts && pane.facts.exists ? "file://" + pane.facts.path : ""
                                    onSourceChanged: if (source.toString() !== "") play()
                                }
                                readonly property bool running: player.playbackState === MediaPlayer.PlayingState
                                // a click on the playing clip pauses it, another resumes
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: pane.playing
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: videoBox.running ? player.pause() : player.play()
                                }
                                IconButton {
                                    anchors.centerIn: parent
                                    size: "l"
                                    widthMode: "wide"
                                    style: "filled"
                                    icon: "play_arrow"
                                    readonly property bool shown: !videoBox.running
                                    opacity: shown ? 1 : 0
                                    scale: shown ? 1 : 0.6
                                    visible: opacity > 0.01
                                    Behavior on opacity { Fade {} }
                                    Behavior on scale { Spring { speed: "fast" } }
                                    onClicked: pane.playing ? player.play() : pane.playing = true
                                }
                            }

                            // a file, or a link to one that has gone
                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width - 32
                                visible: pane.kind === "file" || pane.missing
                                spacing: 12
                                // a copied picture file: the picture, fitted on the large corner
                                ClippingRectangle {
                                    id: filePicBox
                                    readonly property string src: pane.missing ? "" : Clipboard.pictureOf(pane.e, pane.facts)
                                    readonly property real ar: filePic.implicitHeight > 0 ? filePic.implicitWidth / filePic.implicitHeight : 4 / 3
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredHeight: Math.min(pane.height - 220, (pane.width - 64) / ar)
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
                                    color: pane.missing ? Colors.error_container : Colors.secondary_container
                                    Icon {
                                        anchors.centerIn: parent
                                        size: 40
                                        name: pane.missing ? "error" : "description"
                                        color: pane.missing ? Colors.on_error_container : Colors.on_secondary_container
                                    }
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    role: "titleLarge"
                                    elide: Text.ElideMiddle
                                    text: pane.missing ? "The file was moved or deleted" : Clipboard.titleOf(pane.e, pane.facts)
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    role: "bodyMedium"
                                    color: Colors.on_surface_variant
                                    elide: Text.ElideMiddle
                                    text: pane.facts && pane.facts.path ? pane.facts.path.replace(Paths.home, "~") : ""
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

                        // actions: paste is the one filled button; shortcuts sit beside them as keycaps
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Button {
                                style: "filled"
                                icon: "content_paste"
                                text: "Paste"
                                enabled: !!pane.e && !pane.missing
                                onClicked: root.activate(pane.e, true)
                            }
                            KeyCap { text: "↵"; tint: Colors.on_surface_variant }
                            Item { Layout.preferredWidth: 4 }
                            Button {
                                style: "tonal"
                                icon: "content_copy"
                                text: "Copy"
                                enabled: !!pane.e && !pane.missing
                                onClicked: root.activate(pane.e, false)
                            }
                            KeyCap { text: "⇧↵"; tint: Colors.on_surface_variant }
                            Item { Layout.fillWidth: true }
                            IconButton {
                                icon: "keep"
                                checkable: true
                                checked: Clipboard.isPinned(pane.e)
                                onClicked: Clipboard.togglePin(pane.e)
                            }
                            IconButton {
                                icon: "delete"
                                onClicked: root.removeCurrent()
                            }
                        }
                    }
                }

                // nothing (matching) on the clipboard
                ColumnLayout {
                    id: emptyState
                    readonly property bool shown: root.items.length === 0 && root.workingKey === ""
                    x: (content.width - width) / 2
                    y: (240 - height) / 2
                    visible: opacity > 0.02
                    opacity: shown ? 1 : 0
                    scale: shown ? 1 : 0.6
                    spacing: 16
                    Behavior on opacity { Fade {} }
                    Behavior on scale { Spring {} }
                    ShapeBadge {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 104
                        Layout.preferredHeight: 104
                        shapeRest: "softBurst"
                        spinning: emptyState.shown && emptyState.visible
                        color: Colors.secondary_container
                        Icon {
                            anchors.centerIn: parent
                            size: 40
                            name: root.query !== "" ? "search_off" : (root.filters.find(f => f.key === root.filter) || {}).icon || "content_paste"
                            color: Colors.on_secondary_container
                        }
                    }
                    SwapText {
                        Layout.alignment: Qt.AlignHCenter
                        role: "titleMedium"
                        value: root.query !== "" ? "No matches" : !Clipboard.loaded ? "Loading…" : root.filter === "all" ? "Clipboard is empty" : "Nothing here yet"
                    }
                }
            }
        }

        // ---- the search bar: a floating full-round capsule with the type filters at its end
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
        Rectangle {
            id: pill
            readonly property real zoom: (0.92 + 0.08 * card.p) * card.squash
            x: panelWindow.cardX
            y: panelWindow.cardTop
            width: panelWindow.cardW
            height: 64
            radius: height / 2
            color: Colors.surface_container_high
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

                ShapeBadge {
                    id: searchBadge
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48
                    shapeRest: "cookie4"
                    shapeActive: "clover4"
                    active: root.query.length > 0
                    spinning: active && card.p > 0.5
                    color: active ? Colors.primary : Colors.secondary_container
                    Icon {
                        anchors.centerIn: parent
                        name: searchBadge.active ? "search" : "content_paste"
                        color: searchBadge.active ? Colors.on_primary : Colors.on_secondary_container
                    }
                }

                TextInput {
                    id: searchField
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 8
                    color: Colors.on_surface
                    selectionColor: Colors.primary
                    selectedTextColor: Colors.on_primary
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
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleLarge"
                            color: Colors.on_surface_variant
                            text: "Search clipboard"
                        }
                    }
                }

                // type filters (Tab / Shift+Tab walk them)
                Row {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 4
                    Repeater {
                        model: root.filters
                        delegate: Chip {
                            id: chip
                            required property var modelData
                            required property int index
                            kind: "filter"
                            icon: modelData.icon
                            text: modelData.label
                            selected: root.filter === modelData.key
                            onClicked: {
                                root.filter = chip.modelData.key;
                                searchField.forceActiveFocus();
                            }
                            Appear {
                                shown: root.isOpenClipB
                                delay: 100 + chip.index * 35
                                frameSpring: true
                            }
                        }
                    }
                }

                // clear the history: the first press asks (the button grows into an error pill), the second wipes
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
                    implicitHeight: 40
                    implicitWidth: 40 + (askLabel.implicitWidth + 12) * askS.value
                    clip: true
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    color: root.confirmWipe ? Colors.error_container : "transparent"
                    contentColor: root.confirmWipe ? Colors.on_error_container : Colors.on_surface_variant
                    visible: Clipboard.entries.length > 0
                    onClicked: {
                        root.wipe();
                        searchField.forceActiveFocus();
                    }
                    Icon {
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        name: "delete_sweep"
                        color: wipeBtn.contentColor
                    }
                    StyledText {
                        id: askLabel
                        x: 40
                        anchors.verticalCenter: parent.verticalCenter
                        opacity: askS.value
                        role: "labelLarge"
                        color: wipeBtn.contentColor
                        text: "Clear history?"
                    }
                }
            }
        }
    }
}
