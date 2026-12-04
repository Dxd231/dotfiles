import QtQuick
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// The gallery layout (Finder's Cmd+4): the focused item big, a filmstrip under it. The filmstrip is an M3
// carousel (docs/m3e/components.md "Carousel"): every item keeps one height and only its mask width changes with the
// distance from the focus (hero 132, medium 92, small 56, then a 40 px sliver), the picture staying put
// and the mask cropping it; gaps 8. The focus glides on a spring, so the strip stretches and squeezes as it
// moves. The hero is the shared FilePreview, fed by the window's Peek. ←/→ (and the wheel) step through the
// folder, click picks, double-click opens.
Item {
    id: root

    required property var tab
    required property var peek
    property bool shown: false
    signal pointerUsed()
    signal tabRequested(string path)
    signal menuRequested(int index, point at)
    signal dragPrepared()
    signal dragRequested()
    property string dropKey: ""

    // the toolbar never tucks away here: nothing scrolls
    readonly property real scrollY: 0
    property real contentY: 0
    function restore(y) {}
    function nudge(dy) {}
    function vertical(i, dir) {
        return i + dir;
    }
    function pageItems() {
        return 6;
    }

    // a short window gives up room in turn: the strip shrinks to 56 (its keylines with it), then the caption
    // fades out, then the strip, so the hero keeps some height (it collapsed to nothing at 400 px high)
    readonly property real bottomPad: 96 // the floating toolbar (64 + its 16 margin) and a 16 gap
    readonly property real stripH: Math.round(Math.max(56, Math.min(88, height - 4 - 12 - caption.implicitHeight - 12 - bottomPad - 160)))
    readonly property bool roomy: height - 4 - 12 - stripH - bottomPad - caption.implicitHeight - 12 >= 120
    readonly property bool stripShown: height - 4 - 12 - stripH - bottomPad >= 100
    readonly property real _k: stripH / 88
    readonly property real gap: 8
    readonly property real bigW: 132 * _k
    readonly property real midW: 92 * _k
    readonly property real smallW: 56 * _k
    readonly property real sliverW: 40 * _k
    readonly property int slots: 25
    // what an empty slot shows (one object, so a slot staying empty doesn't count as a change)
    readonly property var _none: ({ name: "", path: "", kind: "file", mtime: 0, size: 0, dir: false, link: false, hidden: false })

    readonly property var entry: tab.entryAt(tab.currentIndex)

    // the focus position in items, gliding to the focused index
    SpringValue {
        id: focus
        target: Math.max(0, root.tab.currentIndex)
        stiffness: 420
        ratio: 0.82
        epsilon: 0.002
    }
    // a new folder or tab: no glide over from the old position
    function settle() {
        focus.instant = true;
        focus.instant = false;
    }
    onTabChanged: Qt.callLater(settle)
    readonly property real pos: focus.value

    // an item's mask width by its distance from the focus: through the keylines hero, medium, small, sliver
    function widthAt(d) {
        d = Math.abs(d);
        if (d <= 1)
            return bigW + (midW - bigW) * d;
        if (d <= 2)
            return midW + (smallW - midW) * (d - 1);
        if (d <= 3)
            return smallW + (sliverW - smallW) * (d - 2);
        return sliverW;
    }
    // left edge and width of item i, for the focus at `p`: the centre of the item next to the focus sits at
    // the strip's middle, shifted by how far between items the focus is
    function geometry(i, p) {
        const a = Math.floor(p), f = p - a;
        const wA = widthAt(a - p), wB = widthAt(a + 1 - p);
        const cA = strip.width / 2 - f * ((wA + wB) / 2 + gap);
        let left = cA - wA / 2;
        if (i === a)
            return { x: left, w: wA };
        if (i > a) {
            left += wA + gap;
            for (let k = a + 1; k < i; k++)
                left += widthAt(k - p) + gap;
            return { x: left, w: widthAt(i - p) };
        }
        for (let k = a - 1; k >= i; k--)
            left -= widthAt(k - p) + gap;
        return { x: left, w: widthAt(i - p) };
    }
    // the item under x in the strip, -1 in a gap
    function indexAtX(x) {
        const n = tab.count, base = Math.floor(pos) - 12;
        for (let i = Math.max(0, base); i < Math.min(n, base + slots); i++) {
            const g = geometry(i, pos);
            if (x >= g.x && x <= g.x + g.w)
                return i;
        }
        return -1;
    }
    function dropAt(x, y) {
        const p = mapToItem(strip, x, y);
        const i = p.y >= 0 && p.y <= stripH ? indexAtX(p.x) : -1;
        const e = i >= 0 ? tab.entryAt(i) : null;
        if (e && e.dir)
            return { key: "item:" + e.path, path: e.path, label: e.name, spring: true };
        if (tab.scattered)
            return null;
        return { key: "here", path: tab.path, label: tab.name, here: true };
    }
    function itemPoint(i) {
        return mapToItem(null, width / 2, hero.y + hero.height * 0.6);
    }

    // ---- the hero
    Elevation {
        anchors.fill: hero
        level: 1
        radius: hero.radius
    }
    Rectangle {
        id: hero
        x: 16
        y: 4
        width: parent.width - 32
        height: Math.max(0, (root.roomy ? caption.y - 12 : root.stripShown ? strip.y - 12 : root.height - root.bottomPad) - y)
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
        clip: true
        // the hero is the click target for the empty parts too
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: m => {
                root.pointerUsed();
                if (m.button === Qt.RightButton)
                    root.menuRequested(root.tab.currentIndex, mapToItem(null, m.x, m.y));
            }
            onDoubleClicked: root.tab.open(root.tab.currentIndex)
        }
        FilePreview {
            anchors.fill: parent
            anchors.margins: 16
            path: root.peek.path
            kind: root.entry ? (root.peek.facts && root.peek.ready ? root.peek.facts.kind : root.entry.kind) : "folder"
            ready: root.peek.ready
            missing: !!root.peek.facts && root.peek.facts.exists === false
            thumb: root.peek.ready ? root.peek.thumb : ""
            text: root.peek.facts && root.peek.facts.text !== undefined ? root.peek.facts.text : null
            more: !!root.peek.facts && !!root.peek.facts.more
            entries: root.peek.facts && root.peek.facts.entries ? root.peek.facts.entries : []
            count: root.peek.facts && root.peek.facts.count ? root.peek.facts.count : 0
            dirView: Component {
                FolderPeek {
                    items: root.peek.facts && root.peek.facts.items ? root.peek.facts.items : []
                    count: root.peek.facts && root.peek.facts.count ? root.peek.facts.count : 0
                    minCell: 112
                }
            }
            glyphSize: 56
            picRadius: Motion.shapeLarge
            active: root.shown
        }
    }

    Column {
        id: caption
        anchors.bottom: strip.top
        anchors.bottomMargin: 12
        opacity: root.roomy ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        x: 28
        width: parent.width - 56
        spacing: 4
        Row {
            width: parent.width
            spacing: 8
            SwapText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, parent.width - (indexPill.visible ? indexPill.width + parent.spacing : 0))
                role: "titleMedium"
                emphasized: true
                elide: Text.ElideMiddle
                value: root.entry ? root.entry.name : ""
            }
            Rectangle {
                id: indexPill
                visible: root.tab.count > 1
                anchors.verticalCenter: parent.verticalCenter
                height: 24
                width: indexText.implicitWidth + 20
                radius: height / 2
                color: Colors.primary_container
                StyledText {
                    id: indexText
                    anchors.centerIn: parent
                    role: "labelMedium"
                    preset: "clock"
                    emphasized: true
                    color: Colors.on_primary_container
                    text: (root.tab.currentIndex + 1) + " / " + root.tab.count
                }
            }
        }
        SwapText {
            width: parent.width
            role: "labelMedium"
            color: Colors.on_surface_variant
            elide: Text.ElideRight
            value: root.entry ? Format.kindName(root.entry.kind) + (root.entry.dir ? "" : "  ·  " + Format.size(root.entry.size)) + "  ·  " + Format.date(root.entry.mtime) : ""
        }
    }

    // ---- the filmstrip: slots are a ring (item i lives in slot i mod slots), so a picture keeps its delegate
    // while it is in the window and only far-off ones change hands
    Item {
        id: strip
        y: root.height - root.bottomPad - root.stripH
        opacity: root.stripShown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        x: 16
        width: parent.width - 32
        height: root.stripH + 10
        clip: true

        Repeater {
            model: root.slots
            delegate: Item {
                id: slot
                required property int index
                readonly property int base: Math.floor(root.pos) - 12
                readonly property int at: base + (((index - base) % root.slots) + root.slots) % root.slots
                // hidden: no entries, so the strip's thumbnails don't follow every folder change
                readonly property var e: root.shown && at >= 0 && at < root.tab.count ? root.tab.entryAt(at) : null
                readonly property var g: root.geometry(at, root.pos)
                readonly property bool selected: !!e && root.tab.selection[e.path] === true
                readonly property bool focused: Math.abs(at - root.pos) < 0.5
                SpringValue {
                    id: morphRSv
                    target: slot.focused ? Motion.shapeExtraLarge : Motion.shapeMedium
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.2
                }
                visible: !!e && g.x + g.w > -4 && g.x < strip.width + 4
                x: g.x
                width: Math.max(1, g.w)
                height: root.stripH + 10
                Thumb {
                    width: parent.width
                    height: root.stripH
                    entry: slot.e || root._none
                    hovered: hit.containsMouse
                    radius: Math.min(morphRSv.value, slot.width / 2)
                    glyphSize: Math.round(Math.min(slot.width, root.stripH) * 0.4)
                    big: true
                    opacity: slot.e && slot.e.hidden ? 0.55 : 1
                    StateLayer {
                        hovered: hit.containsMouse
                        pressed: hit.pressed
                        tint: "white"
                        radius: parent.radius
                    }
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: root.stripH + 5
                    SpringValue {
                        id: indW
                        target: slot.focused ? 24 : 0
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.2
                    }
                    width: Math.max(0, indW.value)
                    height: 4
                    radius: 2
                    color: Colors.primary
                    opacity: slot.focused ? 1 : 0
                    Behavior on opacity { Fade {} }
                }
                MouseArea {
                    id: hit
                    width: parent.width
                    height: root.stripH
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    property point from
                    property bool dragged: false
                    onPositionChanged: m => {
                        if (dragged || !(pressedButtons & Qt.LeftButton))
                            return;
                        if (Math.hypot(m.x - from.x, m.y - from.y) < Qt.styleHints.startDragDistance)
                            return;
                        dragged = true;
                        root.dragRequested();
                    }
                    onPressed: m => {
                        from = Qt.point(m.x, m.y);
                        dragged = false;
                        root.pointerUsed();
                        if (m.button === Qt.RightButton) {
                            if (!root.tab.isSelected(slot.e.path))
                                root.tab.select(slot.at);
                            root.menuRequested(slot.at, mapToItem(null, m.x, m.y));
                            return;
                        }
                        if (m.button === Qt.MiddleButton) {
                            if (slot.e.dir)
                                root.tabRequested(slot.e.path);
                            return;
                        }
                        root.tab.pick(slot.at, m.modifiers, false);
                        root.dragPrepared();
                    }
                    onClicked: m => {
                        if (m.button === Qt.LeftButton && !dragged)
                            root.tab.pick(slot.at, m.modifiers, true);
                    }
                    onDoubleClicked: m => {
                        if (m.button === Qt.LeftButton)
                            root.tab.open(slot.at);
                    }
                }
            }
        }
    }

    // the wheel steps through the folder
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real acc: 0
        onWheel: ev => {
            acc += ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.angleDelta.x;
            const steps = Math.trunc(acc / 120);
            if (steps !== 0) {
                acc -= steps * 120;
                root.pointerUsed();
                root.tab.select(Math.max(0, Math.min(root.tab.count - 1, Math.max(0, root.tab.currentIndex) - steps)));
            }
        }
    }

    // the gallery always has a focus: the first item when nothing is. Checked after the stack unwinds, since a
    // folder change shows the gallery (per-folder view) before its listing lands, and the listing resets the
    // focus after it sets the count
    function ensureFocus() {
        if (shown && tab.currentIndex < 0 && tab.count > 0 && !tab.loading)
            tab.select(0);
    }
    onShownChanged: Qt.callLater(ensureFocus)
    Connections {
        target: root.tab
        function onListed() {
            root.settle();
            Qt.callLater(root.ensureFocus);
        }
        function onCountChanged() { Qt.callLater(root.ensureFocus); }
        function onLoadingChanged() { Qt.callLater(root.ensureFocus); }
    }
}
