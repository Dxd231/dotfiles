import QtQuick
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// Finder's sidebar as an M3E expanded rail on an inset card: Favorites (Recents, home, the XDG folders, the
// manga roots, then the user's pins from GTK's bookmarks) and Locations (disks with their free space, the
// trash). The open folder's row sits on one secondary_container pill that glides between rows; section
// headers fold their rows away.
// Favorites are edited in place: a folder dragged onto the seam between two pins opens a gap there (a drop
// in the middle of a row still means "move into it"); a pin dragged by itself folds out of the list, rides
// the pointer and opens the gap where it would land, or, pulled out of the sidebar, turns into a removal.
// Built-in rows can be hidden (right-click). Rows fold in and out instead of popping.
// Tags (Services/Tags): the user's tags led by their colour dot; a click opens "every file with this tag", a
// drop tags what is dropped, right-click renames it, changes its colour or deletes it.
Rectangle {
    id: bar

    required property var tab
    signal go(string path)
    // clicking Vault before it has been created asks to open the create flow
    signal vaultCreateAsked()
    // a right-click: place = { path, name, kind: "builtin" | "vault" | "pin" | "disk" | "tag" | "device" | "section", device },
    // at = in this item
    signal menuAsked(var place, point at)
    // the ⏏ of a mounted disc image (FilesWindow ejects it)
    signal ejectAsked(string path)
    // a pin's rename ended (the window takes the keys back)
    signal editDone()
    // the drop target the window found ("place:<path>" lights that row)
    property string dropKey: ""
    // the slot a drop would pin folders at (-1: none) and what the gap there shows
    property int pinDropAt: -1
    property string pinDropLabel: ""
    // the place row under (x, y) as a drop target, or null (the Trash takes the drop as "move to the Trash");
    // the seams around the pins are a pin slot ({ pin: true, at })
    function dropAt(x, y) {
        const s = slotAt(x, y);
        if (s >= 0)
            return { key: "pin:" + s, pin: true, at: s, path: "", label: "Favorites", spring: false };
        for (const r of rowsOf(col)) {
            if (!r.shown || !r.visible || r.missing)
                continue;
            if (r.isVault && !Vault.open)
                continue;
            const p = mapToItem(r, x, y);
            if (p.x >= 0 && p.y >= 0 && p.x < r.width && p.y < r.height && r.tagName !== "")
                return { key: "place:" + r.path, path: r.path, label: r.label, tag: r.tagName, spring: false };
            if (p.x >= 0 && p.y >= 0 && p.x < r.width && p.y < r.height && r.device !== "")
                return { key: "place:" + r.path, path: r.path, label: r.label, device: r.device, spring: false };
            if (p.x >= 0 && p.y >= 0 && p.x < r.width && p.y < r.height)
                return { key: "place:" + r.path, path: r.path, label: r.label, trash: r.path === Places.trash, spring: r.path !== Places.trash };
        }
        return null;
    }
    // the pin slot at (x, y): an open gap, the top or bottom 10 px of a pin, or the bottom of the last built-in
    function slotAt(x, y) {
        if (!favs.open || x < 0 || x > width)
            return -1;
        for (const g of itemsOf(col, "isGap")) {
            const p = mapToItem(g, x, y);
            if (g.height > 4 && p.y >= 0 && p.y < g.height)
                return g.at;
        }
        const rows = rowsOf(col).filter(r => r.shown && r.visible);
        let lastBuiltin = null;
        for (const r of rows) {
            const p = mapToItem(r, x, y);
            if (r.pinIndex >= 0) {
                if (p.y >= -2 && p.y < 10)
                    return r.pinIndex;
                if (p.y >= r.height - 10 && p.y < r.height + 2)
                    return r.pinIndex + 1;
            } else if (r.builtin) {
                lastBuiltin = r;
            }
        }
        if (lastBuiltin) {
            const p = mapToItem(lastBuiltin, x, y);
            if (p.y >= lastBuiltin.height - 10 && p.y < lastBuiltin.height + 2)
                return 0;
        }
        return -1;
    }

    // a narrow window (under 840, M3's medium width) folds it into a rail: icons only on the same pill, the
    // names fading out; a hovered row's name shows in a plain tooltip beside it
    property bool rail: false
    property Item tipRow: null
    readonly property bool tipShown: rail && tipRow !== null && !lift

    color: Colors.surface_container
    radius: Motion.shapeExtraLarge

    // the active row's rect in `rows` coordinates, set by the rows themselves
    property Item activeRow: null
    function _scan() {
        let found = null;
        for (const r of rowsOf(col))
            if (r.path === bar.tab.path && r.shown)
                found = r;
        activeRow = found;
        _rev++;
    }
    // bumps whenever rows move (a section folding), so the pill re-reads the active row's place
    property int _rev: 0
    function itemsOf(item, flag) {
        let out = [];
        for (let i = 0; i < item.children.length; i++) {
            const c = item.children[i];
            if (c[flag])
                out.push(c);
            out = out.concat(itemsOf(c, flag));
        }
        return out;
    }
    function rowsOf(item) {
        return itemsOf(item, "isPlaceRow");
    }
    Component.onCompleted: {
        Qt.callLater(_scan);
        _syncDevices();
    }
    onTabChanged: Qt.callLater(_scan)
    Connections {
        target: bar.tab
        function onPathChanged() { Qt.callLater(bar._scan); }
    }

    // ---- pins being moved by hand. `lift`: { index, path, name } of the pin held, its grab point and where the
    // pointer is (this item's coordinates); `liftOut`: pulled out of the sidebar, a release removes it
    property var lift: null
    property point liftGrab
    property point liftAt
    readonly property bool liftOut: lift !== null && (liftAt.x > width + 24 || liftAt.x < -24)
    property int liftSlot: -1
    // the gap that is open: a drop from the window, or where the held pin would land
    readonly property int gapAt: lift ? (liftOut ? -1 : liftSlot) : settle ? settle.slot : pinDropAt
    // a move let go of, until the new list comes back from the helper: the held row stays folded and its gap open
    property var settle: null
    readonly property string held: lift ? lift.path : settle ? settle.path : ""
    // a pin on its way out (removed from the menu): its row folds away first
    property string leaving: ""
    // the pin whose name is being edited
    property string renaming: ""

    // the device rows: Nearby's remembered devices nearby, plus the ones that just went (`leaving`) until their
    // row has folded away
    property var devRows: []
    function _syncDevices() {
        const now = Nearby.nearbyKnown;
        const out = [];
        for (const d of devRows)
            out.push(Object.assign({}, now.find(x => x.fingerprint === d.fingerprint) || d, { leaving: !now.some(x => x.fingerprint === d.fingerprint) }));
        for (const d of now)
            if (!out.some(x => x.fingerprint === d.fingerprint))
                out.push(Object.assign({}, d, { leaving: false }));
        devRows = out;
        if (out.some(d => d.leaving))
            devGone.restart();
    }
    Connections {
        target: Nearby
        function onNearbyKnownChanged() { bar._syncDevices(); }
    }
    Timer {
        id: devGone
        interval: 450
        onTriggered: bar.devRows = bar.devRows.filter(d => !d.leaving)
    }

    function startLift(row, at, grab) {
        lift = { index: row.pinIndex, path: row.path, name: row.label };
        liftGrab = grab;
        liftAt = at;
        liftSlot = row.pinIndex;
        ghost.show();
    }
    function moveLift(at) {
        liftAt = at;
        if (liftOut)
            return;
        // how many of the other pins are above the pointer, as a slot counted with the held pin still listed
        let above = 0;
        for (const r of rowsOf(col)) {
            if (r.pinIndex < 0 || r.pinIndex === lift.index || !r.shown)
                continue;
            if (r.mapToItem(bar, 0, r.height / 2).y < at.y)
                above++;
        }
        // just below itself is where it already is
        const slot = above < lift.index ? above : above + 1;
        liftSlot = slot === lift.index + 1 ? lift.index : slot;
    }
    function endLift(cancel) {
        if (!lift)
            return;
        const l = lift, out = liftOut, slot = liftSlot;
        ghost.hide(out && !cancel);
        lift = null;
        liftSlot = -1;
        if (cancel)
            return;
        if (out) {
            leaving = l.path;
            Places.unpin(l.path);
        } else if (Places.movePin(l.index, slot)) {
            settle = { path: l.path, slot: slot };
        }
    }
    // a new list: what waited on it is done; a pin held while another app changed the file is let go
    Connections {
        target: Places
        function onPinsChanged() {
            if (bar.lift)
                bar.endLift(true);
            bar.settle = null;
            bar.leaving = "";
        }
    }
    function remove(path) {
        leaving = path;
        leaveTimer.restart();
    }
    Timer {
        id: leaveTimer
        interval: 220
        onTriggered: Places.unpin(bar.leaving)
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.topMargin: 12
        anchors.bottomMargin: 12
        // 6 px inside flick + 6 px col inset = 12 px visual margin, leaving 6 px of unclipped room on each
        // side for the 1.04x drop-target pill swell
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        contentHeight: col.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        interactive: !bar.lift

        ScrollBar {
            view: flick
            rightInset: 0
        }

        // a right-click on the sidebar itself: which built-in rows show
        MouseArea {
            x: col.x
            width: col.width
            height: Math.max(flick.height, col.implicitHeight)
            acceptedButtons: Qt.RightButton
            onClicked: m => bar.menuAsked({ kind: "section" }, mapToItem(bar, m.x, m.y))
        }

        // the active pill (androidx NavigationRailColorTokens.ItemActiveIndicator = SecondaryContainer):
        // glides to the active row with its leading edge first (SelectionFill), fades when no row matches
        SelectionFill {
            id: pill
            readonly property var r: bar._rev >= 0 && bar.activeRow ? bar.activeRow.mapToItem(col, 0, 0) : null
            shown: !!bar.activeRow && !(bar.lift && bar.lift.path === bar.activeRow.path)
            target: r ? Qt.rect(col.x, r.y, col.width, bar.activeRow.height) : Qt.rect(0, 0, 0, 0)
            radius: Math.min(width, height) / 2
            color: Colors.secondary_container
        }

        Column {
            id: col
            x: 6
            width: flick.width - 12
            spacing: 0
            onImplicitHeightChanged: Qt.callLater(bar._scan)

            Section {
                id: favs
                title: "Favorites"
                rowSpacing: 0
                Repeater {
                    model: Places.builtins
                    delegate: Fold {
                        id: bf
                        required property var modelData
                        open: (Places.prefs.hiddenPlaces || []).indexOf(modelData.path) < 0
                        PlaceRow {
                            sidebar: bar
                            builtin: true
                            isVault: !!bf.modelData.vault
                            path: bf.modelData.path
                            label: bf.modelData.name
                            icon: bf.modelData.icon
                            detail: bf.modelData.vault && Vault.state === "none" ? "Set up" : ""
                            shown: favs.open && bf.open
                        }
                    }
                }
                Repeater {
                    model: Places.shownPins
                    delegate: Column {
                        id: pc
                        required property var modelData
                        required property int index
                        width: parent.width
                        Gap { at: pc.index }
                        Fold {
                            id: pf
                            open: bar.held !== pc.modelData.path && bar.leaving !== pc.modelData.path
                            grow: Places.arrived === pc.modelData.path
                            PlaceRow {
                                sidebar: bar
                                pinIndex: pc.index
                                path: pc.modelData.path
                                label: pc.modelData.name
                                icon: "folder"
                                missing: !pc.modelData.exists
                                shown: favs.open && pf.open
                            }
                        }
                    }
                }
                Gap { at: Places.shownPins.length }
            }
            Section {
                id: locs
                title: "Locations"
                gap: 8
                rowSpacing: 0
                // a mounted disc image grows in with a ⏏ and its size (it's read-only, so no usage bar)
                Repeater {
                    model: Places.disks
                    delegate: Fold {
                        id: kf
                        required property var modelData
                        grow: !!modelData.image
                        PlaceRow {
                            sidebar: bar
                            path: kf.modelData.path
                            label: kf.modelData.name
                            icon: kf.modelData.icon
                            ejectable: !!kf.modelData.image
                            detail: kf.modelData.image ? (kf.modelData.total > 0 ? Format.size(kf.modelData.total) : "")
                                : kf.modelData.total > 0 ? Format.size(kf.modelData.free) + " free" : ""
                            usedFrac: !kf.modelData.image && kf.modelData.total > 0 ? Math.max(0, Math.min(1, (kf.modelData.total - kf.modelData.free) / kf.modelData.total)) : -1
                            shown: locs.open && kf.open
                        }
                    }
                }
                // remembered LocalSend devices while they're nearby, like a plugged-in drive: a drop sends to
                // it, a click shows what it sent us
                Repeater {
                    model: bar.devRows
                    delegate: Fold {
                        id: df
                        required property var modelData
                        open: !modelData.leaving
                        grow: true
                        readonly property var s: Nearby.byDevice[modelData.fingerprint] || null
                        PlaceRow {
                            sidebar: bar
                            path: Nearby.pathOf(df.modelData.fingerprint)
                            label: df.modelData.alias
                            icon: Nearby.iconOf(df.modelData.deviceType)
                            device: df.modelData.fingerprint
                            // a send on its way: how far it got
                            detail: df.s && df.s.state === "sending" && df.s.total > 0 ? Math.floor(100 * df.s.done / df.s.total) + "%"
                                  : df.s && df.s.state === "waiting" ? "Asking…" : ""
                            shown: locs.open && df.open
                        }
                    }
                }
                PlaceRow {
                    sidebar: bar
                    visible: Places.trash !== ""
                    path: Places.trash
                    label: "Trash"
                    icon: "delete"
                    shown: locs.open
                }
            }
            Section {
                id: tagSec
                title: "Tags"
                gap: 8
                rowSpacing: 0
                Repeater {
                    model: Tags.all
                    delegate: Fold {
                        id: tf
                        required property var modelData
                        grow: Tags.arrived === modelData.name
                        PlaceRow {
                            sidebar: bar
                            path: Tags.pathOf(tf.modelData.name)
                            label: tf.modelData.name
                            tagName: tf.modelData.name
                            shown: tagSec.open && tf.open
                        }
                    }
                }
            }
        }
    }

    // the rail's tooltip (M3 plain tooltip: inverse_surface, extra-small corners, bodySmall) beside the hovered
    // row, outside the card; it keeps its last words while it fades
    Rectangle {
        id: tip
        z: 11
        property string label: ""
        property real cy: 0
        Connections {
            target: bar
            function onTipRowChanged() {
                if (!bar.tipRow)
                    return;
                tip.label = bar.tipRow.tagName || bar.tipRow.label;
                tip.cy = bar.tipRow.mapToItem(bar, 0, bar.tipRow.height / 2).y;
            }
        }
        x: bar.width + 8
        SpringValue {
            id: tipY
            target: tip.cy - tip.height / 2
            stiffness: 800
            ratio: 0.6
            epsilon: 0.2
            instant: !tip.visible
        }
        SpringValue {
            id: tipScale
            target: bar.tipShown ? 1 : 0.9
            stiffness: 800
            ratio: 0.6
            epsilon: 0.002
        }
        y: tipY.value
        width: tipText.implicitWidth + 16
        height: 24
        radius: Motion.shapeExtraSmall
        color: Colors.inverse_surface
        opacity: bar.tipShown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        transformOrigin: Item.Left
        scale: tipScale.value
        StyledText {
            id: tipText
            anchors.verticalCenter: parent.verticalCenter
            x: 8
            role: "bodySmall"
            text: tip.label
            color: Colors.inverse_on_surface
        }
    }

    // the held pin under the pointer; pulled out of the sidebar it turns into a removal and, let go there,
    // shrinks away
    Rectangle {
        id: ghost
        z: 10
        width: flick.width
        height: 40
        radius: height / 2
        x: bar.liftAt.x - bar.liftGrab.x
        y: bar.liftAt.y - bar.liftGrab.y
        color: bar.liftOut ? Colors.error_container : Colors.secondary_container
        Behavior on color { ColorFade {} }
        property string label: ""
        property bool shown: false
        property bool gone: false
        function show() {
            label = bar.lift.name;
            gone = false;
            shown = true;
        }
        // `away`: removed, it shrinks to nothing where it is; else it fades into its new row
        function hide(away) {
            gone = away;
            shown = false;
        }
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        scale: gs.value
        SpringValue {
            id: gs
            target: ghost.gone ? 0.4 : !ghost.shown ? 1 : bar.liftOut ? 0.92 : 1.04
            stiffness: 700
            ratio: 0.7
            epsilon: 0.001
        }
        Elevation {
            anchors.fill: parent
            z: -1
            level: 2
            radius: parent.radius
        }
        Icon {
            id: gi
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            name: bar.liftOut ? "bookmark_remove" : "folder"
            size: 20
            filled: true
            color: bar.liftOut ? Colors.on_error_container : Colors.on_secondary_container
        }
        StyledText {
            anchors.left: gi.right
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            elide: Text.ElideRight
            text: bar.liftOut ? "Remove “" + ghost.label + "”" : ghost.label
            color: bar.liftOut ? Colors.on_error_container : Colors.on_secondary_container
        }
    }

    // a header that folds its rows (Collapse) and turns its chevron
    component Section: Column {
        id: sec
        property string title
        property bool open: true
        property real gap: 0
        property real rowSpacing: 2
        default property alias rows: inner.data
        width: parent.width
        Item { width: 1; height: sec.gap }
        Clickable {
            id: headRow
            width: parent.width
            height: 32
            restRadius: height / 2
            contentColor: Colors.primary
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: m => {
                if (m.button === Qt.RightButton)
                    bar.menuAsked({ kind: "section" }, mapToItem(bar, m.x, m.y));
                else
                    sec.open = !sec.open;
            }
            StyledText {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                role: "titleSmall"
                preset: "eyebrow"
                emphasized: true
                text: sec.title
                color: Colors.primary
                opacity: bar.rail ? 0 : 1
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }
            }
            Icon {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                name: "keyboard_arrow_down"
                size: 18
                color: Colors.primary
                SpringValue {
                    id: chevRot
                    target: sec.open ? 0 : -90
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.2
                }
                rotation: chevRot.value
                opacity: !bar.rail && (headRow.hovered || !sec.open) ? 1 : 0
                Behavior on opacity { Fade {} }
            }
        }
        Collapse {
            width: parent.width
            open: sec.open
            frameSpring: true
            Column {
                id: inner
                spacing: sec.rowSpacing
            }
        }
    }

    // a sidebar row's slot (child height + the 2 px between rows) that folds shut and open on a spring; `grow`
    // starts it shut, so a row that just arrived folds in
    component Fold: Item {
        id: fold
        property bool open: true
        property bool grow: false
        property bool _born: !grow
        default property alias content: holder.data
        readonly property real rowH: holder.children.length > 0 && holder.children[0].height > 0 ? holder.children[0].height : 40
        width: parent ? parent.width : 0
        height: (rowH + 2) * fv.value
        clip: fv.value < 0.999
        opacity: Math.min(1, fv.value * 1.5)
        SpringValue {
            id: fv
            target: fold.open && fold._born ? 1 : 0
            stiffness: 600
            ratio: 0.9
            epsilon: 0.002
        }
        Component.onCompleted: if (!_born) Qt.callLater(() => fold._born = true)
        Item {
            id: holder
            width: parent.width
            height: fold.rowH
        }
    }

    // where a pin would land: opens to a row's height; for a drop it shows the folder that would be pinned
    component Gap: Fold {
        id: gap
        property int at
        readonly property bool isGap: true
        open: bar.gapAt === at
        Rectangle {
            width: parent.width
            height: 40
            radius: height / 2
            color: Colors.primary_container
            opacity: bar.pinDropLabel !== "" && !bar.lift ? 1 : 0
            Icon {
                id: gapIcon
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                name: "bookmark_add"
                size: 20
                filled: true
                color: Colors.on_primary_container
            }
            StyledText {
                anchors.left: gapIcon.right
                anchors.leftMargin: 12
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                elide: Text.ElideRight
                text: bar.pinDropLabel
                color: Colors.on_primary_container
            }
        }
    }

    component PlaceRow: Clickable {
        id: row
        readonly property bool isPlaceRow: true
        property string path
        property string label
        property string icon
        property string detail
        property real usedFrac: -1
        property bool shown: true
        property bool builtin: false
        property bool isVault: false
        // a user pin: its place among the shown pins (-1: not a pin)
        property int pinIndex: -1
        // a pin whose folder isn't there (an unplugged disk)
        property bool missing: false
        // a tag's row: its colour dot instead of an icon
        property string tagName: ""
        // a LocalSend device's row: its fingerprint
        property string device: ""
        // a mounted disc image: a trailing ⏏ and "Eject" in its menu
        property bool ejectable: false
        readonly property color tint: tagName !== "" ? Tags.colorOf(tagName) : "transparent"
        property var sidebar
        readonly property bool active: sidebar && sidebar.activeRow === row
        readonly property bool dropping: sidebar && sidebar.dropKey === "place:" + path
        readonly property bool editing: (pinIndex >= 0 || tagName !== "") && sidebar.renaming === path
        width: parent ? parent.width : 0
        height: usedFrac >= 0 && (!sidebar || !sidebar.rail) ? 52 : 40
        restRadius: height / 2
        contentColor: dropping ? Colors.on_primary_container : active ? Colors.on_secondary_container : Colors.on_surface_variant
        tactile: !active
        opacity: missing ? 0.5 : 1
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onHoveredChanged: {
            if (hovered)
                sidebar.tipRow = row;
            else if (sidebar.tipRow === row)
                sidebar.tipRow = null;
        }
        onClicked: m => {
            if (row._dragged)
                return;
            if (m.button === Qt.RightButton)
                sidebar.menuAsked({ path: path, name: tagName || label, kind: isVault ? "vault" : tagName !== "" ? "tag" : device !== "" ? "device" : ejectable ? "image" : pinIndex >= 0 ? "pin" : builtin ? "builtin" : "disk", device: device }, mapToItem(sidebar, m.x, m.y));
            else if (isVault && Vault.state === "none")
                sidebar.vaultCreateAsked();
            else
                sidebar.go(path);
        }
        // a pin pressed and moved past the drag distance is held (the sidebar's lift); the press can't be
        // stolen by the scrolling
        property point _press
        property bool _dragged: false
        Component.onCompleted: mouseArea.preventStealing = pinIndex >= 0
        Connections {
            target: row.pinIndex >= 0 && !row.editing ? row.mouseArea : null
            function onPressed(m) {
                row._press = Qt.point(m.x, m.y);
                row._dragged = false;
            }
            function onPositionChanged(m) {
                if (!(row.mouseArea.pressedButtons & Qt.LeftButton))
                    return;
                const at = row.mapToItem(row.sidebar, m.x, m.y);
                if (!row._dragged && Math.hypot(m.x - row._press.x, m.y - row._press.y) > Qt.styleHints.startDragDistance) {
                    row._dragged = true;
                    row.sidebar.startLift(row, at, row._press);
                }
                if (row._dragged)
                    row.sidebar.moveLift(at);
            }
            function onReleased() {
                if (row._dragged)
                    row.sidebar.endLift(false);
            }
            function onCanceled() {
                if (row._dragged)
                    row.sidebar.endLift(true);
            }
        }
        // a drag over this place: a primary_container pill fills in and swells
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Colors.primary_container
            opacity: row.dropping ? 1 : 0
            Behavior on opacity { Fade {} }
            SpringValue {
                id: swell
                target: row.dropping ? 1.04 : 1
                stiffness: 800
                ratio: 0.6
                epsilon: 0.001
            }
            scale: swell.value
        }
        // a tag's colour dot, in the 20 px slot an icon takes
        Rectangle {
            visible: row.tagName !== ""
            anchors.centerIn: glyph
            width: 12
            height: 12
            radius: Motion.shapeFull
            color: row.tint.a === 0 ? "transparent" : row.tint
            border.width: row.tint.a === 0 ? 1.5 : 0
            border.color: glyph.color
            Behavior on color { ColorFade {} }
            SpringValue {
                id: dotScale
                target: row.dropping ? 1.3 : 1
                stiffness: 800
                ratio: 0.6
                epsilon: 0.002
            }
            scale: dotScale.value
        }
        Icon {
            id: glyph
            // centred on the rail's 56 px pill
            SpringValue {
                id: glyphX
                target: row.sidebar && row.sidebar.rail ? 18 : 12
                stiffness: 800
                ratio: 0.6
                epsilon: 0.2
            }
            // expressive 100 Hz tactile pop when the Vault locks or unlocks
            SpringValue {
                id: vaultPop
                target: 1
                stiffness: 650
                ratio: 0.55
                epsilon: 0.002
            }
            SpringValue {
                id: vaultTilt
                target: 0
                stiffness: 650
                ratio: 0.55
                epsilon: 0.1
            }
            Connections {
                target: row.isVault ? Vault : null
                function onOpenChanged() {
                    vaultPop.fling(1, Vault.open ? 4.5 : -3.5);
                    vaultTilt.fling(0, Vault.open ? -260 : 180);
                }
            }
            x: glyphX.value
            anchors.verticalCenter: parent.verticalCenter
            visible: row.tagName === ""
            scale: row.isVault ? vaultPop.value : 1
            rotation: row.isVault ? vaultTilt.value : 0
            name: row.isVault ? (Vault.open ? "lock_open" : "lock") : (row.icon || "label")
            size: 20
            filled: row.active || row.dropping || (row.isVault && Vault.open)
            color: row.dropping ? Colors.on_primary_container
                 : row.active ? Colors.on_secondary_container
                 : row.isVault && Vault.open ? Colors.primary
                 : Colors.on_surface_variant
        }
        // macOS Finder's eject: a standard icon button at the trailing edge, always there (nothing moves on hover)
        IconButton {
            id: ejectButton
            visible: row.ejectable && opacity > 0.01
            opacity: row.sidebar.rail ? 0 : 1
            Behavior on opacity { Fade {} }
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            size: "xs"
            widthMode: "narrow"
            icon: "eject"
            contentColor: row.active ? Colors.on_secondary_container : Colors.on_surface_variant
            onClicked: row.sidebar.ejectAsked(row.path)
        }
        Column {
            anchors.left: glyph.right
            anchors.leftMargin: 12
            anchors.right: row.ejectable ? ejectButton.left : parent.right
            anchors.rightMargin: row.ejectable ? 4 : 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            opacity: row.sidebar.rail ? 0 : 1
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            Item {
                width: parent.width
                height: Math.max(labelText.implicitHeight, inlineInfo.visible ? inlineInfo.implicitHeight : 0)
                StyledText {
                    id: labelText
                    anchors.left: parent.left
                    anchors.right: inlineInfo.visible ? inlineInfo.left : parent.right
                    anchors.rightMargin: inlineInfo.visible ? 6 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    emphasized: row.active
                    elide: Text.ElideRight
                    text: row.label
                    color: row.contentColor
                    opacity: row.editing ? 0 : 1
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                }
                StyledText {
                    id: inlineInfo
                    visible: row.usedFrac < 0 && row.detail !== ""
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelSmall"
                    preset: "clock"
                    text: row.detail
                    color: row.dropping ? Colors.on_primary_container : row.active ? Colors.on_secondary_container : Colors.on_surface_variant
                }
            }
            Row {
                visible: row.usedFrac >= 0
                width: parent.width
                spacing: 8
                LinearProgress {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(24, parent.width - (diskInfo.visible ? diskInfo.implicitWidth + parent.spacing : 0))
                    thickness: 4
                    value: Math.max(0, row.usedFrac)
                    activeColor: row.usedFrac > 0.9 ? Colors.error
                               : row.dropping ? Colors.on_primary_container
                               : row.active ? Colors.on_secondary_container
                               : Colors.primary
                    trackColor: row.dropping ? Qt.alpha(Colors.on_primary_container, 0.24)
                              : row.active ? Qt.alpha(Colors.on_secondary_container, 0.24)
                              : Colors.surface_container_highest
                }
                StyledText {
                    id: diskInfo
                    visible: row.detail !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelSmall"
                    preset: "clock"
                    text: row.detail
                    color: row.dropping ? Colors.on_primary_container : row.active ? Colors.on_secondary_container : Colors.on_surface_variant
                }
            }
        }
        // the pin's name, edited in place (Enter keeps, an empty name = the folder's own)
        Loader {
            active: row.editing
            anchors.left: glyph.right
            anchors.leftMargin: 2
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: RenameField {
                name: row.label
                dir: true
                onDone: text => {
                    if (row.tagName !== "")
                        Tags.rename(row.tagName, text);
                    else
                        Places.renamePin(row.path, text);
                    row.sidebar.renaming = "";
                    row.sidebar.editDone();
                }
                onCancelled: {
                    row.sidebar.renaming = "";
                    row.sidebar.editDone();
                }
            }
        }
    }
}
