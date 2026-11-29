import QtQuick
import qs
import qs.Components
import qs.Services

// Go to folder (Ctrl+Shift+G, Finder's Go menu): a floating card over the content with a path field and,
// under it, the folders that complete what was typed as a connected list. Tab completes (one match: all of
// it; several: their common start, then the highlighted one), Up/Down move the highlight, Enter goes to the
// typed path (or to the highlighted folder once the arrows or the pointer chose one), Esc or a click outside
// closes. A path may start with ~. A file path opens its folder with the file selected.
Item {
    id: card

    property bool open: false
    property var tab: null
    signal closed()

    property var dirs: []
    property string parentTyped: ""
    property int hi: 0
    // the highlight was chosen (arrows, pointer), so Enter takes it
    property bool picked: false
    property string error: ""
    property int _seq: 0

    function show(t) {
        tab = t;
        error = "";
        picked = false;
        hi = 0;
        dirs = [];
        field.text = t.isVirtual || t.path === Places.home ? "~/" : t.path.startsWith(Places.home + "/") ? "~" + t.path.slice(Places.home.length) + "/" : t.path === "/" ? "/" : t.path + "/";
        open = true;
        field.forceActiveFocus();
        field.input.cursorPosition = field.text.length;
        ask();
    }
    function close() {
        if (!open)
            return;
        open = false;
        closed();
    }
    function _real(t) {
        return t === "~" ? Places.home : t.startsWith("~/") ? Places.home + t.slice(1) : t;
    }
    // folders that complete the last part of what was typed (the helper lists them)
    function ask() {
        const typed = field.text;
        const id = ++_seq;
        if (typed.indexOf("/") < 0) {
            dirs = [];
            return;
        }
        const cut = typed.lastIndexOf("/");
        Fs.request({ op: "complete", typed: _real(typed.slice(0, cut + 1)) + typed.slice(cut + 1) }, r => {
            if (id !== _seq)
                return;
            parentTyped = typed.slice(0, cut + 1);
            dirs = r.dirs || [];
            hi = 0;
            picked = false;
        });
    }
    function _take(name) {
        field.text = parentTyped + name + "/";
        field.input.cursorPosition = field.text.length;
        error = "";
        ask();
    }
    function _commonStart() {
        if (!dirs.length)
            return "";
        let c = dirs[0];
        dirs.forEach(d => {
            let i = 0;
            while (i < c.length && i < d.length && c[i].toLowerCase() === d[i].toLowerCase())
                i++;
            c = c.slice(0, i);
        });
        return c;
    }
    function complete() {
        if (!dirs.length)
            return;
        const part = field.text.slice(parentTyped.length);
        if (dirs.length === 1 || picked) {
            _take(dirs[hi]);
            return;
        }
        const c = _commonStart();
        if (c.length > part.length) {
            field.text = parentTyped + c;
            field.input.cursorPosition = field.text.length;
            ask();
        } else {
            _take(dirs[hi]);
        }
    }
    function go() {
        if (picked && dirs.length) {
            _goTo(_real(parentTyped) + dirs[hi]);
            return;
        }
        let p = _real(field.text.trim());
        if (!p.startsWith("/"))
            p = (tab.isVirtual ? Places.home : tab.path) + "/" + p;
        p = p.replace(/\/+$/, "") || "/";
        _goTo(p);
    }
    function _goTo(p) {
        Fs.request({ op: "stat", path: p }, r => {
            if (!r.exists) {
                error = "No such folder";
                return;
            }
            close();
            if (r.dir) {
                tab.go(p, "in");
            } else {
                // a file: its folder, with it selected
                tab.go(p.slice(0, p.lastIndexOf("/")) || "/", "in");
                tab.current = p;
            }
        });
    }

    visible: box.opacity > 0.01

    // outside clicks close it and go no further
    MouseArea {
        anchors.fill: parent
        enabled: card.open
        acceptedButtons: Qt.AllButtons
        onPressed: card.close()
    }

    Rectangle {
        id: box
        width: Math.min(card.width - 32, 520)
        height: content.implicitHeight + 24
        x: (card.width - width) / 2
        y: 72
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
        transformOrigin: Item.Top
        opacity: card.open ? 1 : 0
        Behavior on opacity { Fade {} }
        scale: sc.value
        SpringValue {
            id: sc
            target: card.open ? 1 : 0.9
            stiffness: 800
            ratio: 0.75
            epsilon: 0.001
        }
        Elevation {
            anchors.fill: parent
            z: -1
            level: 2
            radius: parent.radius
        }
        MouseArea { anchors.fill: parent }

        Column {
            id: content
            x: 12
            y: 12
            width: parent.width - 24
            spacing: 10

            // expressive header strip with key hints
            Item {
                width: parent.width
                height: 36
                ShapeBadge {
                    id: headBadge
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 36
                    height: 36
                    shapeRest: "cookie9"
                    shapeActive: "boom"
                    active: card.error !== ""
                    calmRest: false
                    ownHover: false
                    color: card.error !== "" ? Colors.error_container : Colors.primary_container
                    Behavior on color { ColorFade {} }
                    Icon {
                        anchors.centerIn: parent
                        name: card.error !== "" ? "error" : "drive_file_move"
                        size: 18
                        color: card.error !== "" ? Colors.on_error_container : Colors.on_primary_container
                    }
                }
                StyledText {
                    anchors.left: headBadge.right
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleMedium"
                    preset: "editorial"
                    color: card.error !== "" ? Colors.error : Colors.on_surface
                    text: card.error !== "" ? card.error : "Go to folder"
                }
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    KeyCap { text: "Tab" }
                    KeyCap { text: "↵" }
                    KeyCap { text: "Esc" }
                }
            }

            TextField {
                id: field
                width: parent.width
                label: card.error !== "" ? card.error : "Path"
                leadingIcon: "folder_open"
                onEdited: {
                    // a "~" or "/" typed right after a "/" starts the path over ("~/Documents/~/Mu" → "~/Mu")
                    const fresh = field.text.replace(/^.*\/(?=~(\/|$))/, "").replace(/^.*\/(?=\/)/, "");
                    if (fresh !== field.text) {
                        field.text = fresh;
                        field.input.cursorPosition = fresh.length;
                    }
                    card.error = "";
                    card.ask();
                }
                input.Keys.onPressed: e => {
                    if (e.key === Qt.Key_Escape) {
                        card.close();
                    } else if (e.key === Qt.Key_Tab) {
                        card.complete();
                    } else if (e.key === Qt.Key_Down) {
                        card.hi = Math.min(card.dirs.length - 1, card.hi + 1);
                        card.picked = true;
                    } else if (e.key === Qt.Key_Up) {
                        card.hi = Math.max(0, card.hi - 1);
                        card.picked = true;
                    } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                        card.go();
                    } else {
                        return;
                    }
                    e.accepted = true;
                }
            }

            // the folders that complete it, as a connected list
            SpringValue {
                id: dirsH
                target: Math.min(list.implicitHeight, 44 * 6 + 10)
                stiffness: 700
                ratio: 0.85
                epsilon: 0.5
                instant: !card.open
            }
            Flickable {
                width: parent.width
                height: Math.round(dirsH.value)
                contentHeight: list.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: list
                    width: parent.width
                    spacing: 2
                    Repeater {
                        model: card.dirs
                        delegate: Clickable {
                            id: row
                            required property string modelData
                            required property int index
                            readonly property bool first: index === 0
                            readonly property bool last: index === card.dirs.length - 1
                            readonly property bool lit: card.hi === index && (card.picked || card.dirs.length === 1)
                            SpringValue {
                                id: innerR
                                target: row.pressed ? Motion.shapeSmall : row.hovered || row.lit ? Motion.shapeMedium : Motion.shapeExtraSmall
                                stiffness: 800
                                ratio: 0.8
                                epsilon: 0.2
                            }
                            width: list.width
                            height: 44
                            restRadius: Motion.shapeMedium
                            pressedRadius: Motion.shapeMedium
                            topLeftRadius: first ? Motion.shapeMedium : innerR.value
                            topRightRadius: topLeftRadius
                            bottomLeftRadius: last ? Motion.shapeMedium : innerR.value
                            bottomRightRadius: bottomLeftRadius
                            color: lit ? Colors.primary_container : Colors.surface
                            contentColor: lit ? Colors.on_primary_container : Colors.on_surface
                            Behavior on color { ColorFade {} }
                            onClicked: {
                                card.hi = index;
                                card._take(modelData);
                                field.forceActiveFocus();
                            }
                            onHoveredChanged: if (hovered) {
                                card.hi = index;
                                card.picked = true;
                            }
                            Icon {
                                id: lead
                                x: 16
                                anchors.verticalCenter: parent.verticalCenter
                                name: "folder"
                                size: 20
                                color: row.contentColor
                            }
                            StyledText {
                                anchors.left: lead.right
                                anchors.leftMargin: 12
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                elide: Text.ElideMiddle
                                text: row.modelData
                                color: row.contentColor
                            }
                        }
                    }
                }
            }
        }
    }
}
