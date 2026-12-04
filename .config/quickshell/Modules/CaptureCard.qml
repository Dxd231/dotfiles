pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Everything on screen around a capture, besides the picker: the countdown before a delayed shot or
// recording, the brackets around a region that is being recorded, and the card that says what was
// saved with the buttons to use it. None of them take keyboard focus, so a game keeps its input.
Scope {
    id: root

    // false while Lazy is still building this view (shell.qml), so it sees the open as a change
    property bool armed: true
    readonly property var screenOf: Quickshell.screens.find(s => s.name === Capture.mon.name) ?? Quickshell.screens[0]

    // ---------------------------------------------------------------- the result
    PanelWindow {
        id: win

        readonly property var r: Capture.last
        readonly property bool wanted: Capture.cardShown && !!r && root.armed
        readonly property bool failed: !!r && !!r.error
        readonly property bool video: !!r && r.kind === "video"
        // this card's video is being compressed or cut
        readonly property bool working: !!Capture.job && !!r && Capture.job.path === r.path
        property bool compressOpen: false
        property bool trimOpen: false
        property bool menuOpen: false
        onRChanged: {
            compressOpen = false;
            trimOpen = false;
            menuOpen = false;
        }
        screen: root.screenOf

        anchors { bottom: true; left: true; right: true }
        implicitHeight: 440
        exclusiveZone: -1
        color: "transparent"
        WlrLayershell.namespace: "quickshell:capturecard"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        visible: wanted || card.appear > 0.01
        mask: Region {
            item: card
            Region { item: win.menuOpen ? moreMenu : null }
        }

        onWantedChanged: {
            if (wanted)
                hideTimer.restart();
            else {
                hideTimer.stop();
                menuOpen = false;
            }
        }
        Connections {
            target: Capture
            function onLastChanged() {
                if (Capture.last) {
                    hideTimer.restart();
                    thumb.kickPop();
                }
            }
        }
        Timer {
            id: hideTimer
            interval: 8000
            onTriggered: {
                if (hover.hovered || dragOut.active || win.working || win.trimOpen || win.compressOpen || win.menuOpen)
                    restart();
                else
                    Capture.dismissCard();
            }
        }
        function sizeText(b) {
            return b > 1048576 ? (b / 1048576).toFixed(1) + " MB" : Math.max(1, Math.round(b / 1024)) + " KB";
        }
        function clock(s) {
            const m = Math.floor(s / 60), h = Math.floor(m / 60);
            const p = n => (n < 10 ? "0" : "") + n;
            return h > 0 ? h + ":" + p(m % 60) + ":" + p(s % 60) : m + ":" + p(s % 60);
        }

        Elevation {
            x: card.x
            y: card.y
            width: card.width
            height: card.height
            radius: card.radius
            // level 2 at rest, 3 on hover, 4 while the picture is dragged out
            level: dragOut.active ? 4 : hover.hovered ? 3 : 2
            opacity: card.opacity
            scale: card.scale
            transformOrigin: Item.Bottom
        }
        Rectangle {
            id: card
            // as wide as what it shows (a long file name stops at 660 and elides); the compress and trim panels
            // need the full 660. The width springs at 100 Hz, from the centre
            readonly property real natural: Math.max(headRow.implicitWidth, actRow.implicitWidth) + 32
            SpringValue {
                id: cardW
                target: win.compressOpen || win.trimOpen ? 660 : Math.max(380, Math.min(660, card.natural))
                stiffness: 500
                ratio: 0.85
                Component.onCompleted: value = target
            }
            SpringValue {
                id: appearS
                target: win.wanted ? 1 : 0
                stiffness: 380
                ratio: 0.8
            }
            width: Math.round(cardW.value)
            // no spring of its own: the Collapse sections inside already spring body.implicitHeight
            height: Math.max(0, body.implicitHeight + 32)
            anchors.horizontalCenter: parent.horizontalCenter
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high
            readonly property real appear: appearS.value
            y: win.height - height - 28 + (1 - appear) * 40
            opacity: Math.max(0, Math.min(1, appear * 1.6))
            scale: 0.92 + 0.08 * appear
            transformOrigin: Item.Bottom

            HoverHandler {
                id: hover
                // a fresh picture of the thumbnail to carry under the pointer, ready before a press
                onHoveredChanged: {
                    if (hovered && dragOut.enabled)
                        thumb.grabToImage(res => thumb.dragImage = res.url, Qt.size(Math.round(thumb.width * 0.6), Math.round(thumb.height * 0.6)));
                }
            }

            ColumnLayout {
                id: body
                x: 16
                y: 16
                width: parent.width - 32
                spacing: 12

                RowLayout {
                    id: headRow
                    Layout.fillWidth: true
                    spacing: 14

                    // full-bleed cinema thumbnail: swells in when a new capture lands, 1.05x hover zoom, draggable
                    ClippingRectangle {
                        id: thumb
                        function kickPop() { popS.value = 0.72; }
                        SpringValue { id: popS; target: 1; stiffness: 650; ratio: 0.68; Component.onCompleted: value = 1 }
                        SpringValue { id: dragS; target: dragOut.active ? 1 : 0; stiffness: 750; ratio: 0.85 }
                        SpringValue { id: hoverZoomS; target: thumbHover.hovered && !dragOut.active && !win.failed ? 1.05 : 1; stiffness: 520; ratio: 0.82 }
                        SpringValue {
                            id: thumbW
                            target: win.r && win.r.w > 0 && win.r.h > 0 ? Math.max(96, Math.min(216, 108 * win.r.w / win.r.h)) : 148
                            stiffness: 600
                            ratio: 0.85
                            Component.onCompleted: value = target
                        }
                        readonly property real dragv: dragS.value
                        property url dragImage
                        Drag.active: dragOut.active
                        Drag.dragType: Drag.Automatic
                        Drag.supportedActions: Qt.CopyAction
                        Drag.mimeData: ({ "text/uri-list": win.r && win.r.path ? "file://" + win.r.path : "" })
                        Drag.imageSource: dragImage
                        Drag.hotSpot.x: Math.round(width * 0.3)
                        Drag.hotSpot.y: Math.round(height * 0.3)
                        Drag.onDragFinished: action => {
                            if (action === Qt.CopyAction)
                                Capture.lastCopy = Date.now();
                            hideTimer.restart();
                        }
                        DragHandler {
                            id: dragOut
                            target: null
                            enabled: !win.failed && !win.working && !!win.r && !!win.r.path
                        }
                        HoverHandler {
                            id: thumbHover
                            cursorShape: dragOut.active ? Qt.ClosedHandCursor : dragOut.enabled ? Qt.OpenHandCursor : Qt.ArrowCursor
                        }
                        Layout.preferredWidth: Math.max(0, thumbW.value)
                        Layout.preferredHeight: 108
                        radius: Motion.shapeLarge
                        color: win.failed ? Colors.error_container : Colors.surface_container_highest
                        scale: popS.value * (1 - 0.06 * dragv)

                        Image {
                            anchors.fill: parent
                            opacity: win.failed ? 0 : 1 - 0.4 * thumb.dragv
                            visible: opacity > 0
                            scale: hoverZoomS.value
                            Behavior on opacity { Fade {} }
                            source: win.r && win.r.thumb ? "file://" + win.r.thumb : ""
                            fillMode: Image.PreserveAspectCrop
                            cache: false
                            asynchronous: true
                            sourceSize.width: 440
                        }
                        Icon {
                            anchors.centerIn: parent
                            opacity: win.failed ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }
                            size: 28
                            name: "error"
                            color: Colors.on_error_container
                        }
                        // a recording: solid primary cookie9 play medallion over the first frame
                        ShapeBadge {
                            readonly property bool on: win.video && !win.failed
                            badgeScale: on ? 1 : 0.3
                            opacity: on ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }
                            anchors.centerIn: parent
                            width: 44
                            height: 44
                            shapeRest: "cookie9"
                            color: Colors.primary
                            Icon {
                                anchors.centerIn: parent
                                size: 22
                                name: "play_arrow"
                                color: Colors.on_primary
                            }
                        }
                        // on hover: solid secondary_container drag-out pill
                        Rectangle {
                            readonly property bool on: thumbHover.hovered && dragOut.enabled && !dragOut.active
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 8
                            width: dragPillRow.implicitWidth + 16
                            height: 26
                            radius: Motion.shapeFull
                            color: Colors.secondary_container
                            opacity: on ? 1 : 0
                            SpringValue { id: dragPillS; target: parent.on ? 1 : 0.65; stiffness: 700; ratio: 0.78 }
                            scale: dragPillS.value
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }
                            Row {
                                id: dragPillRow
                                anchors.centerIn: parent
                                spacing: 4
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    size: 14
                                    name: "drag_pan"
                                    color: Colors.on_secondary_container
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelSmall"
                                    emphasized: true
                                    color: Colors.on_secondary_container
                                    text: "Drag"
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 6
                        StyledText {
                            Layout.fillWidth: true
                            role: "titleMedium"
                            emphasized: true
                            preset: "editorial"
                            color: win.failed ? Colors.error : Colors.on_surface
                            text: win.failed ? (win.video ? "Recording failed" : "Capture failed") : win.video ? "Recording saved" : "Screenshot saved"
                        }
                        // solid kind / resolution / size InfoPills
                        Flow {
                            id: pillsFlow
                            // sum of visible pills on one line so card.natural does not depend on Flow's
                            // wrapped implicitWidth (which stayed wider after Compress/Trim expanded the card)
                            readonly property real singleLineWidth: {
                                const items = [pillKind, pillRes, pillSize, pillLabel];
                                let w = 0, n = 0;
                                for (const p of items) {
                                    if (p.visible && p.implicitWidth > 0) {
                                        w += p.implicitWidth;
                                        n++;
                                    }
                                }
                                return n > 0 ? Math.ceil(w + (n - 1) * spacing) + 2 : 0;
                            }
                            Layout.fillWidth: true
                            Layout.preferredWidth: singleLineWidth
                            spacing: 6
                            visible: !win.failed && !!win.r
                            InfoPill {
                                id: pillKind
                                container: Colors.primary_container
                                content: Colors.on_primary_container
                                text: win.video ? win.clock(win.r ? win.r.seconds : 0) : (win.r && win.r.label ? win.r.label : "Photo")
                            }
                            InfoPill {
                                id: pillRes
                                visible: !!win.r && win.r.w > 0
                                container: Colors.secondary_container
                                content: Colors.on_secondary_container
                                text: win.r ? win.r.w + " × " + win.r.h : ""
                            }
                            InfoPill {
                                id: pillSize
                                visible: !!win.r && win.r.bytes > 0
                                readonly property bool shrunk: !!win.r && win.r.was > 0 && win.r.was !== win.r.bytes
                                container: shrunk ? Colors.tertiary_container : Colors.surface_container_highest
                                content: shrunk ? Colors.on_tertiary_container : Colors.on_surface_variant
                                text: !win.r ? "" : shrunk ? win.sizeText(win.r.was) + " → " + win.sizeText(win.r.bytes) : win.sizeText(win.r.bytes)
                            }
                            InfoPill {
                                id: pillLabel
                                visible: win.video && !!win.r && !!win.r.label
                                container: Colors.tertiary_container
                                content: Colors.on_tertiary_container
                                text: win.r && win.r.label ? win.r.label : ""
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: win.failed || (!!win.r && !!win.r.jobError)
                            role: "bodySmall"
                            color: Colors.error
                            elide: Text.ElideRight
                            text: win.r ? (win.r.error || win.r.jobError || "") : ""
                        }
                        Collapse {
                            open: !win.failed
                            frameSpring: true
                            Layout.fillWidth: true
                            StyledText {
                                role: "labelSmall"
                                color: Colors.on_surface_variant
                                elide: Text.ElideMiddle
                                text: win.r && win.r.path ? win.r.path.replace(/^.*\//, "") : ""
                            }
                        }
                    }
                    // the rarer actions behind ⋮ (open, folder, delete); closing stays one click away beside it
                    IconButton {
                        id: moreBtn
                        Layout.alignment: Qt.AlignTop
                        visible: !win.failed && !!win.r && !!win.r.path
                        icon: "more_vert"
                        size: "xs"
                        checkable: true
                        checked: win.menuOpen
                        checkedRadius: height / 2
                        onClicked: win.menuOpen = !win.menuOpen
                        Tooltip { text: "More" }
                    }
                    IconButton {
                        Layout.alignment: Qt.AlignTop
                        icon: "close"
                        size: "xs"
                        onClicked: Capture.dismissCard()
                        Tooltip { text: "Dismiss" }
                    }
                }

                // compressing or cutting: a wavy bar and what it is doing
                Collapse {
                    open: win.working
                    frameSpring: true
                    Layout.fillWidth: true
                    ColumnLayout {
                        spacing: 6
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                role: "labelLarge"
                                emphasized: true
                                color: Colors.on_surface
                                text: {
                                    const j = Capture.job;
                                    if (!j)
                                        return "";
                                    return j.mode === "copy" ? "Cutting…" : j.mode === "fit" ? "Fitting under " + j.mb + " MB…" : "Compressing…";
                                }
                            }
                            RollingDigits {
                                visible: !!(Capture.job && Capture.job.pct > 0)
                                role: "labelLarge"
                                preset: "clock"
                                color: Colors.on_surface_variant
                                text: Math.round((Capture.job ? Capture.job.pct : 0) * 100) + " %"
                            }
                        }
                        WavyProgress {
                            Layout.fillWidth: true
                            value: Capture.job ? Capture.job.pct : 0
                            indeterminate: win.working && (!Capture.job || Capture.job.pct <= 0)
                            waving: win.working && win.visible
                        }
                    }
                }

                Collapse {
                    open: !win.failed && !win.working
                    frameSpring: true
                    Layout.fillWidth: true
                    RowLayout {
                        id: actRow
                        spacing: 8
                        Button {
                            size: "xs"
                            style: "filled"
                            icon: "content_copy"
                            text: win.video ? "Copy file" : "Copy"
                            onClicked: Capture.copyLast()
                        }
                        Collapse {
                            horizontal: true
                            open: !win.video
                            frameSpring: true
                            Button {
                                size: "xs"
                                style: "tonal"
                                icon: "edit"
                                text: "Edit"
                                onClicked: {
                                    Capture.editLast();
                                    Capture.dismissCard();
                                }
                            }
                        }
                        Collapse {
                            horizontal: true
                            open: win.video
                            frameSpring: true
                            Button {
                                size: "xs"
                                style: win.compressOpen ? "filled" : "tonal"
                                icon: "compress"
                                text: "Compress"
                                onClicked: {
                                    win.trimOpen = false;
                                    win.compressOpen = !win.compressOpen;
                                }
                            }
                        }
                        Collapse {
                            horizontal: true
                            open: win.video
                            frameSpring: true
                            Button {
                                size: "xs"
                                style: win.trimOpen ? "filled" : "tonal"
                                icon: "content_cut"
                                text: "Trim"
                                onClicked: {
                                    win.compressOpen = false;
                                    win.trimOpen = !win.trimOpen;
                                }
                            }
                        }
                        // after a compression or a cut: the original is in the trash for a day
                        Collapse {
                            horizontal: true
                            open: !!win.r && win.r.was > 0
                            frameSpring: true
                            Button {
                                size: "xs"
                                style: "tonal"
                                icon: "undo"
                                text: "Undo"
                                onClicked: Capture.restoreOriginal()
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                }

                // how to shrink it: a smaller picture quality, or a size to fit under
                Collapse {
                    open: win.compressOpen && win.video && !win.working
                    frameSpring: true
                    Layout.fillWidth: true
                    RowLayout {
                        spacing: 8
                        StyledText {
                            role: "labelLarge"
                            emphasized: true
                            color: Colors.on_surface_variant
                            text: "Shrink to"
                        }
                        CaptureOptionRow {
                            buttonHeight: 36
                            options: [
                                { k: "smaller", t: "Smaller" },
                                { k: 10, t: "10 MB" },
                                { k: 25, t: "25 MB" },
                                { k: 50, t: "50 MB" }
                            ]
                            onPicked: k => {
                                win.compressOpen = false;
                                if (k === "smaller")
                                    Capture.compressLast("smaller", Capture.fitMB);
                                else
                                    Capture.compressLast("fit", k);
                            }
                        }
                    }
                }
                Collapse {
                    open: win.trimOpen && win.video && !win.working
                    frameSpring: true
                    Layout.fillWidth: true
                    CaptureTrim {
                        path: win.r && win.r.path ? win.r.path : ""
                        duration: win.r && win.r.seconds ? win.r.seconds : 0
                        active: win.trimOpen && win.video
                        exact: Capture.compress !== "off"
                        onCancel: win.trimOpen = false
                        onApply: (from, to) => {
                            win.trimOpen = false;
                            Capture.trimLast(from > 0.2 ? from : 0, to < duration - 0.2 ? to : 0, exact);
                        }
                    }
                }
            }
        }

        // ---- the overflow menu: grows up out of the ⋮ (the card sits at the bottom of the screen) ----
        // androidx DropdownMenuPopup with DropdownMenuGroups: no card around it, each group its own surface
        Column {
            id: moreMenu
            // where the ⋮ is, taken when the menu opens (mapToItem isn't a live binding)
            property point at: Qt.point(0, 0)
            Connections {
                target: win
                function onMenuOpenChanged() {
                    if (win.menuOpen)
                        moreMenu.at = moreBtn.mapToItem(win.contentItem, moreBtn.width, 0);
                }
            }
            width: 200
            spacing: 2
            x: Math.min(win.width - width - 12, at.x - width)
            y: Math.max(12, at.y - height - 4)
            transformOrigin: Item.BottomRight
            readonly property bool on: win.menuOpen && win.wanted
            opacity: on ? 1 : 0
            SpringValue { id: menuS; target: moreMenu.on ? 1 : 0.8; stiffness: 700; ratio: 0.78 }
            scale: menuS.value
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }

            MenuGroup {
                width: moreMenu.width
                position: "first"
                MenuItem {
                    x: 4
                    width: parent.width - 8
                    grouped: true
                    position: "first"
                    icon: "open_in_new"
                    text: "Open"
                    onClicked: { win.menuOpen = false; Capture.openLast(); }
                }
                MenuItem {
                    x: 4
                    width: parent.width - 8
                    grouped: true
                    position: "last"
                    icon: "folder_open"
                    text: "Show in folder"
                    onClicked: { win.menuOpen = false; Capture.folderLast(); }
                }
            }
            MenuGroup {
                width: moreMenu.width
                position: "last"
                MenuItem {
                    x: 4
                    width: parent.width - 8
                    grouped: true
                    // a lone item: MenuDefaults.standaloneItemShape = the middle (extra small) shape
                    position: "middle"
                    icon: "delete"
                    tone: "error"
                    text: "Delete"
                    onClicked: { win.menuOpen = false; Capture.deleteLast(); }
                }
            }
        }
    }

    // ---------------------------------------------------------------- the countdown
    PanelWindow {
        id: countdown

        readonly property bool on: Capture.phase === "counting"
        screen: root.screenOf
        anchors { top: true }
        margins.top: 96
        implicitWidth: 240
        implicitHeight: 240
        exclusiveZone: -1
        color: "transparent"
        WlrLayershell.namespace: "quickshell:capturecount"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        visible: on || badge.scale > 0.02
        // a click on it calls the capture off (the window takes no keys, so there is no Esc)
        mask: Region { item: hud }

        Item {
            id: hud
            width: parent.width
            height: parent.height
            TapHandler { onTapped: Capture.cancel() }

            ShapeBadge {
                id: badge
                anchors.horizontalCenter: parent.horizontalCenter
                y: 8
                width: 156
                height: 156
                shapeRest: "softBurst"
                shapeActive: "sunny"
                active: Capture.count % 2 === 0
                color: Capture.mode === "video" ? Colors.error : Colors.primary
                SpringValue { id: countS; target: countdown.on ? 1 : 0; stiffness: 380; ratio: 0.75 }
                scale: Math.max(0, countS.value)
                RollingDigits {
                    anchors.centerIn: parent
                    role: "displayLarge"
                    preset: "hero"
                    text: String(Math.max(0, Capture.count))
                    color: Capture.mode === "video" ? Colors.on_error : Colors.on_primary
                }
            }
            Rectangle {
                id: hint
                anchors.horizontalCenter: parent.horizontalCenter
                y: 180
                height: 30
                width: hintText.implicitWidth + 24
                radius: Motion.shapeFull
                color: Colors.surface_container_highest
                opacity: countdown.on ? 1 : 0
                Behavior on opacity { Fade {} }
                StyledText {
                    id: hintText
                    anchors.centerIn: parent
                    role: "labelMedium"
                    emphasized: true
                    color: Colors.on_surface
                    text: "Click to cancel"
                }
            }
        }
    }

    // ---------------------------------------------------------------- brackets around a region being recorded
    PanelWindow {
        id: frame

        readonly property var rect: Capture.recRegion
        readonly property real sw: root.screenOf ? root.screenOf.width : 1920
        readonly property real sh: root.screenOf ? root.screenOf.height : 1080
        // only as big as the region and its brackets
        readonly property real ox: rect ? Math.max(0, rect.x - 16) : 0
        readonly property real oy: rect ? Math.max(0, rect.y - 16) : 0
        screen: root.screenOf
        anchors { top: true; left: true }
        margins.left: ox
        margins.top: oy
        implicitWidth: rect ? Math.max(1, Math.min(sw, rect.x + rect.w + 16) - ox) : 1
        implicitHeight: rect ? Math.max(1, Math.min(sh, rect.y + rect.h + 16) - oy) : 1
        exclusiveZone: -1
        color: "transparent"
        WlrLayershell.namespace: "quickshell:captureframe"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        // the brackets spring in and out toward their corners at 100 Hz (always away from the recorded area)
        SpringValue { id: frameK; target: Capture.hasRegionFrame ? 1 : 0; stiffness: 380; ratio: 0.8 }
        readonly property real k: frameK.value
        visible: Capture.hasRegionFrame || k > 0.01
        mask: Region {}

        // a bracket sits just outside each corner, so nothing of it lands in the video
        Repeater {
            model: 4
            delegate: Item {
                id: corner
                required property int index
                readonly property bool atRight: index % 2 === 1
                readonly property bool atBottom: index >= 2
                readonly property real cx: frame.rect ? frame.rect.x - frame.ox + (atRight ? frame.rect.w : 0) : 0
                readonly property real cy: frame.rect ? frame.rect.y - frame.oy + (atBottom ? frame.rect.h : 0) : 0
                // one value: the pulse while recording, faded to 0.4 on pause and back. A Behavior on the
                // paused value and the pulse both wrote opacity, and fought for a moment on every resume
                property real glow: 1
                opacity: glow
                transform: Scale { origin.x: corner.cx; origin.y: corner.cy; xScale: Math.max(0, frame.k); yScale: Math.max(0, frame.k) }
                SequentialAnimation on glow {
                    running: Capture.hasRegionFrame && !Capture.recPaused && frame.visible
                    loops: Animation.Infinite
                    onRunningChanged: {
                        if (running) {
                            glowRest.stop();
                        } else {
                            glowRest.to = Capture.recPaused ? 0.4 : 1;
                            glowRest.restart();
                        }
                    }
                    // bright first, so a resume comes back up from 0.4 before the pulse dims it
                    NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0.5; duration: 900; easing.type: Easing.InOutSine }
                }
                Fade { id: glowRest; target: corner; property: "glow" }
                // along the top / bottom edge, and along the left / right edge
                Rectangle {
                    x: corner.cx + (corner.atRight ? -26 : -10)
                    y: corner.cy + (corner.atBottom ? 4 : -10)
                    width: 36
                    height: 6
                    radius: Motion.shapeFull
                    color: Colors.error
                }
                Rectangle {
                    x: corner.cx + (corner.atRight ? 4 : -10)
                    y: corner.cy + (corner.atBottom ? -26 : -10)
                    width: 6
                    height: 36
                    radius: Motion.shapeFull
                    color: Colors.error
                }
            }
        }
    }
}
