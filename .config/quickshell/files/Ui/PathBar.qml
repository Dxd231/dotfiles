import QtQuick
import qs
import qs.Components
import qs.Services

// Where you are, as breadcrumb chips with chevrons (M3 has no breadcrumb; docs/m3e/components.md "Breadcrumbs"): a
// folder under home starts at a Home chip, the current folder is in `primary`. Clicking a chip goes there;
// clicking the empty part or Ctrl+L turns the bar into a field to type a path (Finder's Go to Folder).
Item {
    id: bar

    required property var tab
    property bool editing: false
    property string error: ""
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
            if (!it)
                continue;
            const c = it.chip;
            const p = mapToItem(c, x, y);
            if (p.x >= 0 && p.y >= 0 && p.x < c.width && p.y < c.height)
                return { key: "crumb:" + it.modelData.path, path: it.modelData.path, label: it.modelData.path === "/" ? "Computer" : it.modelData.label,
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

    function edit() {
        error = "";
        editing = true;
        field.text = tab.isVirtual || tab.path === Places.home ? "~" : tab.path.startsWith(Places.home + "/") ? "~" + tab.path.slice(Places.home.length) : tab.path;
        field.forceActiveFocus();
        field.input.selectAll();
    }
    function cancel() {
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

    // chips, scrolled so the end (the current folder) always shows
    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: chips.width
        interactive: false
        clip: true
        contentX: Math.max(0, chips.width - width)
        Behavior on contentX { Spring { speed: "default" } }
        opacity: bar.editing ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }

        // the empty part: start typing a path
        MouseArea {
            width: Math.max(flick.width, chips.width)
            height: flick.height
            cursorShape: Qt.IBeamCursor
            onClicked: bar.edit()
        }

        Row {
            id: chips
            height: parent.height
            spacing: 2
            Repeater {
                id: crumbsRep
                model: bar.crumbs
                delegate: Row {
                    id: crumb
                    required property var modelData
                    required property int index
                    readonly property bool last: index === bar.crumbs.length - 1
                    readonly property alias chip: chip
                    readonly property bool dropping: bar.dropKey === "crumb:" + modelData.path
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
                        width: inner.implicitWidth + 24
                        restRadius: height / 2
                        color: crumb.last ? Colors.primary_container : Colors.surface_container_high
                        contentColor: crumb.dropping || crumb.last ? Colors.on_primary_container : Colors.on_surface_variant
                        // a drag over this chip: a primary_container fill swells in (Appear owns the chip's own scale)
                        Rectangle {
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
                        onClicked: if (!crumb.last) bar.go(crumb.modelData.path); else bar.edit()
                        Row {
                            id: inner
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6
                            Icon {
                                visible: crumb.modelData.icon !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                name: crumb.modelData.icon
                                size: 18
                                // a tag's crumb wears the tag's colour
                                color: crumb.modelData.tint && crumb.modelData.tint !== "transparent" ? crumb.modelData.tint : chip.contentColor
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: crumb.last
                                text: crumb.modelData.path === "/" ? "Computer" : crumb.modelData.label
                                color: chip.contentColor
                            }
                        }
                        Appear { lift: 0; from: 0.85; frameSpring: true }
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
