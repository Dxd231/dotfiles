pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import qs
import qs.Components
import qs.Services

// Windows 11 Snap Assist: after a window snaps into a cell, the layout's empty cell shows the workspace's
// other windows as live pictures; clicking one snaps it there. Desktop decides when it shows and where; one
// window per screen, fixed to the screen and masked to the card, so the windows around it keep the pointer.
Variants {
    id: root
    model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData
        screen: modelData

        WlrLayershell.namespace: "quickshell:snapassist"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        mask: Region { item: card }

        readonly property bool shown: Desktop.assistOpen && Desktop.assistRect.mon === modelData.name
        visible: shown || card.opacity > 0.01

        // the windows on offer, kept while the card fades out
        property var items: []
        function _read() {
            const out = [];
            for (const a of Desktop.assistAddrs) {
                const t = Hyprland.toplevels.values.find(t => t && Desktop._norm(t.address) === a);
                const o = t ? (t.lastIpcObject || {}) : null;
                if (!o || !o.size)
                    continue;
                const cls = o.class || o.initialClass || "";
                out.push({ addr: a, handle: t, title: o.title || cls, rw: Math.max(1, o.size[0]), rh: Math.max(1, o.size[1]),
                           icon: Dock.iconForApp(cls, t, o.title) });
            }
            items = out;
            layout();
        }
        Connections {
            target: Desktop
            function onAssistAddrsChanged() { if (win.shown) win._read(); }
        }
        onShownChanged: {
            if (!shown)
                return;
            // a fresh card appears where it is; a chained one (next empty cell) springs over from the last
            if (card.opacity < 0.01) {
                sx.instant = true; sx.instant = false;
                sy.instant = true; sy.instant = false;
                sw.instant = true; sw.instant = false;
                sh.instant = true; sh.instant = false;
            }
            _read();
        }

        SpringValue { id: sx; target: Desktop.assistRect.x - (win.modelData.x ?? 0); stiffness: 380; ratio: 0.8 }
        SpringValue { id: sy; target: Desktop.assistRect.y - (win.modelData.y ?? 0); stiffness: 380; ratio: 0.8 }
        SpringValue { id: sw; target: Desktop.assistRect.w; stiffness: 380; ratio: 0.8 }
        SpringValue { id: sh; target: Desktop.assistRect.h; stiffness: 380; ratio: 0.8 }
        SpringValue {
            id: pop
            target: win.shown ? 1 : 0
            stiffness: 380
            ratio: 0.8
            epsilon: 0.002
        }

        // ---- the grid: rows of equal height, as large as fits (Mission Control's math), a title under each ----
        readonly property int pad: 20
        readonly property int gap: 16
        readonly property int labelH: 40
        property var slots: ({})
        function layout() {
            const out = {};
            const n = items.length;
            const W = Desktop.assistRect.w - 2 * pad;
            const H = Desktop.assistRect.h - 2 * pad;
            if (n === 0 || W <= 0 || H <= 0) {
                slots = out;
                return;
            }
            const asp = items.map(w => w.rw / w.rh);
            const total = asp.reduce((a, b) => a + b, 0);
            let best = null;
            for (let r = 1; r <= n; r++) {
                const rows = [];
                let cur = [];
                let acc = 0;
                for (let i = 0; i < n; i++) {
                    const rowsLeft = r - rows.length;
                    if (cur.length > 0 && rowsLeft > 1 && (acc + asp[i] / 2 > total * (rows.length + 1) / r || n - i < rowsLeft)) {
                        rows.push(cur);
                        cur = [];
                    }
                    cur.push(i);
                    acc += asp[i];
                }
                rows.push(cur);
                let h = (H - (gap + labelH) * rows.length + gap) / rows.length;
                for (const row of rows) {
                    const sum = row.reduce((a, i) => a + asp[i], 0);
                    h = Math.min(h, (W - gap * (row.length - 1)) / sum);
                }
                if (h <= 0)
                    continue;
                const score = h * h * total;
                if (!best || score > best.score * 1.0001)
                    best = { rows: rows, h: h, score: score };
            }
            if (!best) {
                slots = out;
                return;
            }
            const h = best.h;
            const blockH = best.rows.length * (h + labelH) + (best.rows.length - 1) * gap;
            let y = pad + (H - blockH) / 2;
            for (const row of best.rows) {
                const rowW = row.reduce((a, i) => a + asp[i] * h, 0) + gap * (row.length - 1);
                let x = pad + (W - rowW) / 2;
                for (const i of row) {
                    out[items[i].addr] = { x: x, y: y, w: asp[i] * h, h: h };
                    x += asp[i] * h + gap;
                }
                y += h + labelH + gap;
            }
            slots = out;
        }
        Connections {
            target: Desktop
            function onAssistRectChanged() { if (win.shown) win.layout(); }
        }

        Elevation {
            x: card.x
            y: card.y
            width: card.width
            height: card.height
            radius: card.radius
            level: 2
            opacity: card.opacity
            scale: card.scale
        }
        Rectangle {
            id: card
            property int hoveredIndex: -1
            x: sx.value
            y: sy.value
            width: sw.value
            height: sh.value
            // the snapped windows' own corners, so the card reads as the window that will land here
            radius: Motion.shapeLargeIncreased
            color: Colors.surface_container
            opacity: win.shown ? 1 : 0
            Behavior on opacity { Fade {} }
            scale: 0.96 + 0.04 * pop.value

            focus: win.shown
            Keys.onEscapePressed: Desktop.closeAssist()

            // a handler, so it still sees the pointer over the pictures' own MouseAreas
            HoverHandler {
                onHoveredChanged: Desktop.assistHovered = hovered && win.shown
            }

            // swallows the pointer so nothing under the card sees it; any movement keeps the card up
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onPositionChanged: Desktop.assistPoke()
                onClicked: card.forceActiveFocus()
            }

            Repeater {
                model: win.items

                Item {
                    id: thumb
                    required property var modelData
                    required property int index
                    readonly property var slot: win.slots[modelData.addr] ?? { x: 0, y: 0, w: 0, h: 0 }
                    x: slot.x
                    y: slot.y
                    width: slot.w
                    height: slot.h + win.labelH
                    z: hover.containsMouse ? 1 : 0
                    opacity: card.hoveredIndex >= 0 && card.hoveredIndex !== thumb.index ? 0.68 : 1
                    Behavior on opacity { Fade {} }

                    Appear {
                        shown: win.shown
                        delay: 40 * thumb.index
                        frameSpring: true
                    }

                    SpringValue {
                        id: lift
                        target: hover.containsMouse ? 1 : 0
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.002
                    }
                    Elevation {
                        anchors.fill: frame
                        radius: frame.radius
                        level: hover.containsMouse ? 3 : 0
                        scale: frame.scale
                    }
                    ClippingRectangle {
                        id: frame
                        width: parent.width
                        height: thumb.slot.h
                        radius: Motion.shapeLarge + (Motion.shapeExtraLarge - Motion.shapeLarge) * lift.value
                        color: Colors.surface_container_highest
                        scale: 1 + 0.03 * lift.value

                        ScreencopyView {
                            id: view
                            anchors.fill: parent
                            captureSource: thumb.modelData.handle ? thumb.modelData.handle.wayland : null
                            live: win.shown
                            paintCursor: false
                        }
                        // no picture yet: the app's icon stands in
                        Image {
                            anchors.centerIn: parent
                            width: Math.min(64, parent.width * 0.4, parent.height * 0.4)
                            height: width
                            sourceSize: Qt.size(128, 128)
                            source: thumb.modelData.icon || ""
                            smooth: true
                            opacity: view.hasContent ? 0 : 1
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }
                        }
                        StateLayer {
                            hovered: hover.containsMouse
                            pressed: hover.pressed
                        }
                    }

                    // Match Mission Control's morphing ShapeBadge + primary_container title pill
                    Row {
                        id: labelRow
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: frame.bottom
                        anchors.topMargin: 8
                        spacing: 6

                        ShapeBadge {
                            id: labelBadge
                            width: 28
                            height: 28
                            anchors.verticalCenter: parent.verticalCenter
                            shapeRest: "circle"
                            shapeActive: "cookie9"
                            active: hover.containsMouse
                            calmRest: false
                            hovered: hover.containsMouse
                            color: hover.containsMouse ? Colors.primary_container : Colors.surface_container_high

                            Image {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                sourceSize: Qt.size(32, 32)
                                source: thumb.modelData.icon || ""
                                smooth: true
                            }
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            height: 28
                            width: Math.min(titleTxt.implicitWidth + 20, Math.max(48, thumb.width - labelBadge.width - labelRow.spacing))
                            radius: Motion.shapeFull
                            color: hover.containsMouse ? Colors.primary_container : Colors.surface_container_high
                            Behavior on color { ColorFade {} }

                            StyledText {
                                id: titleTxt
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, parent.width - 20)
                                role: "labelLarge"
                                emphasized: true
                                elide: Text.ElideRight
                                color: hover.containsMouse ? Colors.on_primary_container : Colors.on_surface
                                Behavior on color { ColorFade {} }
                                text: thumb.modelData.title
                            }
                        }
                    }

                    MouseArea {
                        id: hover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: {
                            card.hoveredIndex = thumb.index;
                            Desktop.assistPoke();
                        }
                        onExited: if (card.hoveredIndex === thumb.index) card.hoveredIndex = -1
                        onClicked: Desktop.assistPick(thumb.modelData.addr)
                    }
                }
            }

            IconButton {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 10
                z: 5
                size: "xs"
                style: "tonal"
                icon: "close"
                onClicked: Desktop.closeAssist()
                Tooltip { text: "Dismiss"; keys: "Esc"; below: true }
            }
        }
    }
}
