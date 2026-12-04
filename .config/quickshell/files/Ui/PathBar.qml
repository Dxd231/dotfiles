import QtQuick
import qs
import qs.Components
import qs.Services

// Where you are, as breadcrumb chips with chevrons (M3 has no breadcrumb; docs/m3e/components.md "Breadcrumbs"): a
// folder under home starts at a Home chip, the current folder is in `secondary_container`. When a path is wider
// than the bar, earlier ancestors collapse cleanly into a `…` overflow pill with an M3E MenuGroup dropdown so no
// pill is ever half-clipped. Clicking a chip goes there; clicking the empty part or Ctrl+L turns the bar into a
// field to type a path (Finder's Go to Folder).
Item {
    id: bar

    required property var tab
    property bool editing: false
    property bool overflowOpen: false
    property point _overflowPos: Qt.point(0, 0)
    property Item popupHost: Window.contentItem
    property string error: ""
    property bool _layoutDirty: false
    property var _layout: ({ items: [], hidden: [] })
    signal go(string path)
    signal done()
    // the drop target the window found ("crumb:<path>" lights that chip)
    property string dropKey: ""
    // the chip under (x, y) as a drop target, or null
    function dropAt(x, y) {
        if (editing)
            return null;
        for (let i = 0; i < crumbsRep.count; i++) {
            const it = crumbsRep.itemAt(i);
            if (!it || it.isOverflow)
                continue;
            const c = it.chip;
            const p = mapToItem(c, x, y);
            if (p.x >= 0 && p.y >= 0 && p.x < c.width && p.y < c.height)
                return { key: "crumb:" + it.crumbData.path, path: it.crumbData.path, label: it.crumbData.path === "/" ? "Computer" : it.crumbData.label,
                         spring: !it.last, here: it.last };
        }
        return null;
    }

    implicitHeight: 40

    readonly property var crumbs: {
        const p = tab.path, home = Places.home;
        const out = [];
        if (tab.isRecents)
            return [{ label: "Recents", path: p, icon: "schedule" }];
        if (tab.isDevice) {
            const d = Nearby.known.find(x => x.fingerprint === tab.deviceFp) || Nearby.devices.find(x => x.fingerprint === tab.deviceFp);
            return [{ label: tab.deviceName, path: p, icon: Nearby.iconOf(d ? d.deviceType : "") }];
        }
        if (tab.isTag)
            return [{ label: tab.tagName, path: p, icon: "label", tint: Tags.colorOf(tab.tagName) }];
        let base, rest;
        if (p === home || p.startsWith(home + "/")) {
            out.push({ label: "Home", path: home, icon: "home" });
            base = home;
            rest = p.slice(home.length);
        } else {
            out.push({ label: "/", path: "/", icon: "computer" });
            base = "";
            rest = p === "/" ? "" : p;
        }
        for (const part of rest.split("/").filter(x => x)) {
            base += "/" + part;
            out.push({ label: part, path: base, icon: "" });
        }
        return out;
    }

    onCrumbsChanged: {
        overflowOpen = false;
        _scheduleLayout();
    }
    onWidthChanged: _scheduleLayout()
    onEditingChanged: if (editing) overflowOpen = false
    Component.onCompleted: _scheduleLayout()

    function _scheduleLayout() {
        if (_layoutDirty)
            return;
        _layoutDirty = true;
        Qt.callLater(_recomputeLayout);
    }

    // hidden text measurer using the exact StyledText font/axes so pill widths are pixel-accurate
    Item {
        id: measureBox
        visible: false
        Repeater {
            id: measureRep
            model: bar.crumbs
            onCountChanged: bar._scheduleLayout()
            delegate: StyledText {
                required property var modelData
                required property int index
                role: "labelLarge"
                emphasized: index === bar.crumbs.length - 1
                text: modelData.path === "/" ? "Computer" : modelData.label
                onImplicitWidthChanged: bar._scheduleLayout()
            }
        }
    }

    // compute visible pills + collapsed ancestors so no pill is ever clipped mid-way
    function _recomputeLayout() {
        _layoutDirty = false;
        const list = crumbs;
        const n = list.length;
        const avail = Math.max(0, bar.width);
        if (n === 0) {
            _layout = { items: [], hidden: [] };
            overflowOpen = false;
            return;
        }

        const chevW = 22; // 2 + 18 + 2
        const ellipW = 36;
        const rootIconW = 36;
        const fullW = [];
        for (let i = 0; i < n; i++) {
            const m = measureRep.itemAt(i);
            const label = list[i].path === "/" ? "Computer" : list[i].label;
            const tw = m ? Math.ceil(m.implicitWidth) : (label.length * 8);
            const iw = list[i].icon !== "" ? 24 : 0; // 18 icon + 6 spacing
            fullW.push(tw + iw + 24);
        }

        if (n === 1) {
            _layout = {
                items: [{ kind: "crumb", data: list[0], index: 0, last: true, iconOnly: false, fullW: fullW[0], maxW: avail > 0 ? avail : fullW[0] }],
                hidden: []
            };
            overflowOpen = false;
            return;
        }

        let total = 0;
        for (let i = 0; i < n; i++)
            total += fullW[i] + (i > 0 ? chevW : 0);
        if (avail <= 0 || total <= avail) {
            const items = [];
            for (let i = 0; i < n; i++)
                items.push({ kind: "crumb", data: list[i], index: i, last: i === n - 1, iconOnly: false, fullW: fullW[i], maxW: fullW[i] });
            _layout = { items, hidden: [] };
            overflowOpen = false;
            return;
        }

        const hasRootIcon = list[0].icon !== "";
        if (hasRootIcon) {
            let totalIconRoot = rootIconW;
            for (let i = 1; i < n; i++)
                totalIconRoot += chevW + fullW[i];
            if (totalIconRoot <= avail) {
                const items = [{ kind: "crumb", data: list[0], index: 0, last: false, iconOnly: true, fullW: rootIconW, maxW: rootIconW }];
                for (let i = 1; i < n; i++)
                    items.push({ kind: "crumb", data: list[i], index: i, last: i === n - 1, iconOnly: false, fullW: fullW[i], maxW: fullW[i] });
                _layout = { items, hidden: [] };
                overflowOpen = false;
                return;
            }
        }

        if (n === 2 && hasRootIcon) {
            const rem = Math.max(48, avail - rootIconW - chevW);
            _layout = {
                items: [
                    { kind: "crumb", data: list[0], index: 0, last: false, iconOnly: true, fullW: rootIconW, maxW: rootIconW },
                    { kind: "crumb", data: list[1], index: 1, last: true, iconOnly: false, fullW: fullW[1], maxW: rem }
                ],
                hidden: []
            };
            overflowOpen = false;
            return;
        }

        const keepRoot = hasRootIcon && (avail - rootIconW - chevW - ellipW - chevW >= Math.min(fullW[n - 1], 120));
        const prefixW = (keepRoot ? rootIconW + chevW : 0) + ellipW + chevW;
        const startPool = keepRoot ? 1 : 0;

        let used = prefixW;
        let firstShown = n - 1;
        const lastMax = Math.max(48, avail - prefixW);
        used += Math.min(fullW[n - 1], lastMax);

        for (let i = n - 2; i >= startPool; i--) {
            if (i > startPool && used + chevW + fullW[i] <= avail) {
                used += chevW + fullW[i];
                firstShown = i;
            } else {
                break;
            }
        }

        const hidden = list.slice(startPool, firstShown);
        const items = [];
        if (keepRoot)
            items.push({ kind: "crumb", data: list[0], index: 0, last: false, iconOnly: true, fullW: rootIconW, maxW: rootIconW });
        items.push({ kind: "overflow", count: hidden.length, fullW: ellipW, maxW: ellipW });
        for (let i = firstShown; i < n; i++) {
            const isLast = i === n - 1;
            items.push({
                kind: "crumb",
                data: list[i],
                index: i,
                last: isLast,
                iconOnly: false,
                fullW: fullW[i],
                maxW: isLast ? lastMax : fullW[i]
            });
        }
        _layout = { items, hidden };
        if (hidden.length === 0)
            overflowOpen = false;
    }

    function edit() {
        overflowOpen = false;
        error = "";
        editing = true;
        field.text = tab.isVirtual || tab.path === Places.home ? "~" : tab.path.startsWith(Places.home + "/") ? "~" + tab.path.slice(Places.home.length) : tab.path;
        field.forceActiveFocus();
        field.input.selectAll();
    }
    function cancel() {
        overflowOpen = false;
        editing = false;
        done();
    }
    function _submit(t) {
        let p = t.trim();
        if (p === "~" || p.startsWith("~/"))
            p = Places.home + p.slice(1);
        else if (!p.startsWith("/"))
            p = (tab.isVirtual ? Places.home : tab.path) + "/" + p;
        p = p.replace(/\/+$/, "") || "/";
        Fs.request({ op: "stat", path: p }, r => {
            if (!r.exists) {
                error = "No such folder";
                return;
            }
            editing = false;
            if (r.dir) {
                go(p);
            } else {
                // a file: open its folder with it selected
                tab.go(p.slice(0, p.lastIndexOf("/")) || "/", "in");
                tab.current = p;
            }
            done();
        });
    }

    // breadcrumb row: every visible pill is complete; overflowed ancestors live in the `…` menu
    Item {
        id: strip
        anchors.fill: parent
        opacity: bar.editing ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }

        // the empty part: start typing a path
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.IBeamCursor
            onClicked: bar.edit()
        }

        Row {
            id: chips
            height: parent.height
            spacing: 2
            Repeater {
                id: crumbsRep
                model: bar._layout.items
                delegate: Row {
                    id: crumb
                    required property var modelData
                    required property int index
                    readonly property bool isOverflow: modelData.kind === "overflow"
                    readonly property var crumbData: isOverflow ? null : modelData.data
                    readonly property bool last: !isOverflow && modelData.last
                    readonly property bool iconOnly: !isOverflow && modelData.iconOnly
                    readonly property alias chip: chip
                    readonly property bool dropping: !isOverflow && bar.dropKey === "crumb:" + crumbData.path
                    height: chips.height
                    spacing: 2
                    Icon {
                        visible: crumb.index > 0
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chevron_right"
                        size: 18
                        color: Colors.on_surface_variant
                    }
                    Clickable {
                        id: chip
                        anchors.verticalCenter: parent.verticalCenter
                        height: 32
                        width: crumb.isOverflow || crumb.iconOnly ? 36 : Math.min(crumb.modelData.maxW, crumb.modelData.fullW)
                        restRadius: height / 2
                        pressedRadius: Motion.shapeSmall
                        color: crumb.isOverflow && bar.overflowOpen ? Colors.secondary_container
                             : crumb.last ? Colors.secondary_container : Colors.surface_container_high
                        contentColor: crumb.dropping ? Colors.on_primary_container
                                    : (crumb.last || (crumb.isOverflow && bar.overflowOpen)) ? Colors.on_secondary_container
                                    : Colors.on_surface_variant
                        // a drag over this chip: a primary_container fill swells in (Appear owns the chip's own scale)
                        Rectangle {
                            visible: !crumb.isOverflow
                            anchors.fill: parent
                            radius: height / 2
                            color: Colors.primary_container
                            opacity: crumb.dropping ? 1 : 0
                            Behavior on opacity { Fade {} }
                            SpringValue {
                                id: swell
                                target: crumb.dropping ? 1.06 : 0.9
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.001
                            }
                            scale: swell.value
                        }
                        onClicked: {
                            if (crumb.isOverflow) {
                                const host = bar.popupHost;
                                if (host)
                                    bar._overflowPos = chip.mapToItem(host, 0, chip.height + 6);
                                bar.overflowOpen = !bar.overflowOpen;
                            } else if (!crumb.last) {
                                bar.overflowOpen = false;
                                bar.go(crumb.crumbData.path);
                            } else {
                                bar.edit();
                            }
                        }
                        Icon {
                            visible: crumb.isOverflow || crumb.iconOnly
                            anchors.centerIn: parent
                            name: crumb.isOverflow ? "more_horiz" : crumb.crumbData.icon
                            size: 18
                            color: !crumb.isOverflow && crumb.crumbData.tint && crumb.crumbData.tint !== "transparent" ? crumb.crumbData.tint : chip.contentColor
                        }
                        Row {
                            id: inner
                            visible: !crumb.isOverflow && !crumb.iconOnly
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6
                            Icon {
                                visible: !crumb.isOverflow && crumb.crumbData.icon !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                name: crumb.isOverflow ? "" : crumb.crumbData.icon
                                size: 18
                                // a tag's crumb wears the tag's colour
                                color: !crumb.isOverflow && crumb.crumbData.tint && crumb.crumbData.tint !== "transparent" ? crumb.crumbData.tint : chip.contentColor
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(0, chip.width - 24 - (!crumb.isOverflow && crumb.crumbData.icon !== "" ? 24 : 0))
                                elide: Text.ElideMiddle
                                role: "labelLarge"
                                emphasized: crumb.last
                                text: crumb.isOverflow ? "" : (crumb.crumbData.path === "/" ? "Computer" : crumb.crumbData.label)
                                color: chip.contentColor
                            }
                        }
                        Tooltip {
                            below: true
                            text: crumb.isOverflow ? "Parent folders"
                                : crumb.iconOnly ? (crumb.crumbData.path === "/" ? "Computer" : crumb.crumbData.label)
                                : ""
                        }
                        Appear { lift: 0; from: 0.85; frameSpring: true }
                    }
                }
            }
        }
    }

    // M3E MenuGroup popup for collapsed ancestor folders, hosted on popupHost (Window.contentItem) so pane clip never cuts it
    Item {
        id: overflowHost
        parent: bar.popupHost
        anchors.fill: parent
        z: 160
        visible: overflowCard.opacity > 0.01

        MouseArea {
            anchors.fill: parent
            enabled: bar.overflowOpen
            acceptedButtons: Qt.AllButtons
            onPressed: bar.overflowOpen = false
        }

        Item {
            id: overflowCard
            width: Math.min(248, Math.max(112, overflowHost.width - 16))
            height: overflowGroup.implicitHeight
            x: Math.max(8, Math.min(overflowHost.width - width - 8, bar._overflowPos.x))
            y: Math.max(8, Math.min(overflowHost.height - height - 8, bar._overflowPos.y))
            transformOrigin: Item.TopLeft
            opacity: bar.overflowOpen ? 1 : 0
            scale: overflowScale.value
            Behavior on opacity { Fade {} }
            SpringValue {
                id: overflowScale
                target: bar.overflowOpen ? 1 : 0.9
                stiffness: 800
                ratio: 0.6
                epsilon: 0.001
            }
            MouseArea { anchors.fill: parent }

            MenuGroup {
                id: overflowGroup
                width: overflowCard.width
                position: "only"
                Repeater {
                    model: bar._layout.hidden
                    delegate: MenuItem {
                        required property var modelData
                        required property int index
                        x: 4
                        width: parent.width - 8
                        grouped: true
                        position: bar._layout.hidden.length === 1 ? "only"
                                : index === 0 ? "first"
                                : index === bar._layout.hidden.length - 1 ? "last"
                                : "middle"
                        icon: modelData.icon !== "" ? modelData.icon : "folder"
                        text: modelData.path === "/" ? "Computer" : modelData.label
                        onClicked: {
                            bar.overflowOpen = false;
                            bar.go(modelData.path);
                        }
                    }
                }
            }
        }
    }

    TextField {
        id: field
        anchors.fill: parent
        compact: true
        leadingIcon: "folder_open"
        label: "Go to folder"
        opacity: bar.editing ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        onAccepted: t => bar._submit(t)
        onEdited: bar.error = ""
    }
    // clicking away gives up; Esc reaches the window's keys, which call cancel()
    Connections {
        target: field.input
        function onActiveFocusChanged() {
            if (!field.input.activeFocus && bar.editing)
                bar.cancel();
        }
    }
    StyledText {
        anchors.right: parent.right
        anchors.rightMargin: 52
        anchors.verticalCenter: parent.verticalCenter
        role: "labelMedium"
        color: Colors.error
        text: bar.error
        opacity: bar.editing && bar.error !== "" ? 1 : 0
        Behavior on opacity { Fade {} }
    }
}
