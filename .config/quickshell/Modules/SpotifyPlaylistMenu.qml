pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// The Spotify player's track menu, playlist picker and toast (one layer over every page of Modules/SpotifyView.qml).
//  - menuFor(): right-click on a track row: a small connected menu, Add to queue / Add to playlist….
//  - pickFor(): the playlist picker, a floating card of your own playlists (the ones Spotify lets this app change):
//    a filter field once there are many, New playlist (named after the track or album, Enter makes it), and the
//    list. A pick adds through Services/Spotify; tracks already in the playlist are left out and the toast offers
//    Add anyway.
//  - say(): the bottom toast (Queued, Added, Already in), with one optional action.
// Keys while a card is up (handleKey, called by the view first): ↑/↓ move, Enter picks, Esc steps back / closes;
// typing goes to the filter. A click outside closes.
Item {
    id: pm

    required property var view
    // where the toast sits above the bottom (the library's now-playing pill)
    property real bottomGap: 32

    // "" | "menu" | "picker"
    property string mode: ""
    readonly property bool open: mode !== ""
    // the menu's track, and what the picker adds
    property var track: ({ uri: "", name: "" })
    property var uris: []
    property string what: ""
    // the card's corner, in this item
    property point at: Qt.point(0, 0)
    // a picked playlist waiting for the API, and the new-playlist name field
    property string pendingUri: ""
    property bool naming: false
    property int current: 0

    readonly property var mine: Spotify.playlists.filter(p => p.readable)
    readonly property var shown: {
        const q = filter.text.trim().toLowerCase();
        return q === "" ? mine : mine.filter(p => p.name.toLowerCase().indexOf(q) >= 0);
    }
    readonly property bool needsSignIn: Spotify.canEdit === false

    function _place(item, x, y) {
        at = item ? item.mapToItem(pm, x, y) : Qt.point(width / 2 - 170, height / 2 - 200);
    }
    // a track row was right-clicked at (x, y) in `item`
    function menuFor(uri, name, item, x, y) {
        if (!uri)
            return;
        track = { uri: uri, name: name };
        _place(item, x, y);
        mode = "menu";
    }
    // pick a playlist for these tracks; `what` names them (a track or an album); the card opens at (x, y) in `item`,
    // or mid-screen without one
    function pickFor(list, label, item, x, y) {
        const u = (list || []).filter(s => !!s);
        if (u.length === 0)
            return;
        uris = u;
        what = label;
        if (item)
            _place(item, x === undefined ? item.width : x, y === undefined ? 0 : y);
        else if (mode !== "menu")    // from the menu: the picker takes its place
            _place(null);
        _openPicker();
    }
    function _openPicker() {
        filter.text = "";
        naming = false;
        pendingUri = "";
        current = 0;
        mode = "picker";
        if (Spotify.signedIn && Spotify.playlists.length === 0)
            Spotify.loadPlaylists();
        if (pm.mine.length > pm.manyAt)
            filter.forceActiveFocus();
    }
    function close() {
        mode = "";
        naming = false;
        view.takeKeys();
    }

    // the picker's filter shows from this many playlists on
    readonly property int manyAt: 6

    function pick(pl) {
        if (!pl || pendingUri !== "")
            return;
        pendingUri = pl.uri;
        const list = uris;
        Spotify.addToPlaylist(pl, list, false, d => {
            pm.pendingUri = "";
            pm.close();
            pm._report(pl, list, d);
        }, (m, c) => {
            pm.pendingUri = "";
            // a 403 turns the card into the sign-in notice; anything else is the toast's
            if (c !== 403) {
                pm.close();
                pm.say("error", m);
            }
        });
    }
    function _report(pl, list, d) {
        const dupes = d.dupes || [];
        const again = () => Spotify.addToPlaylist(pl, dupes, true, r => pm.say("playlist_add", "Added to " + pl.name),
            (m, c) => pm.say("error", c === 403 ? "Sign in again to change playlists" : m));
        if (d.added > 0 && dupes.length === 0)
            say("playlist_add", list.length === 1 ? "Added to " + pl.name : "Added " + d.added + " to " + pl.name);
        else if (d.added > 0)
            say("playlist_add", "Added " + d.added + " to " + pl.name + " · " + dupes.length + " already there",
                "Add anyway", again);
        else
            say("queue_music", (list.length === 1 ? "Already in " : "All already in ") + pl.name, "Add anyway", again);
    }
    function create(name) {
        const n = name.trim();
        if (n === "" || pendingUri !== "")
            return;
        pendingUri = "new";
        const list = uris;
        Spotify.createPlaylist(n, list, pl => {
            pm.pendingUri = "";
            pm.close();
            pm.say("playlist_add", "Made " + pl.name);
        }, (m, c) => {
            pm.pendingUri = "";
            if (c !== 403) {
                pm.close();
                pm.say("error", m);
            }
        });
    }
    function startNaming() {
        naming = true;
        nameField.text = what;
        nameField.forceActiveFocus();
        nameField.input.selectAll();
    }

    function handleKey(ev) {
        if (!open)
            return false;
        const k = ev.key;
        if (k === Qt.Key_Escape) {
            if (naming) {
                naming = false;
                if (filter.visible)
                    filter.forceActiveFocus();
                else
                    view.takeKeys();
            } else {
                close();
            }
            return true;
        }
        if (mode === "menu") {
            if (k === Qt.Key_A)
                pickFor([track.uri], track.name, null);
            return true;
        }
        if (naming)
            return false;
        if (k === Qt.Key_Up || k === Qt.Key_Down) {
            if (shown.length > 0)
                current = Math.max(0, Math.min(shown.length - 1, current + (k === Qt.Key_Up ? -1 : 1)));
            return true;
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            pick(shown[current]);
            return true;
        }
        // the rest goes to the filter field when it has the keys, and nowhere when it hasn't
        return !filter.focused;
    }
    onShownChanged: current = Math.min(current, Math.max(0, shown.length - 1))

    // ---- a click outside closes; nothing below gets the pointer while a card is up ----
    MouseArea {
        anchors.fill: parent
        enabled: pm.open
        acceptedButtons: Qt.AllButtons
        onClicked: pm.close()
        onWheel: w => w.accepted = true
    }

    // ================================================================ the right-click menu
    Rectangle {
        id: menuCard
        readonly property bool up: pm.mode === "menu"
        width: 248
        height: menuCol.implicitHeight + 16
        x: Math.max(16, Math.min(pm.at.x, pm.width - width - 16))
        y: Math.max(16, Math.min(pm.at.y, pm.height - height - 16))
        radius: Motion.shapeLarge
        color: pm.view.container
        transformOrigin: Item.TopLeft
        opacity: up ? 1 : 0
        scale: up ? 1 : 0.9
        Behavior on opacity { Fade {} }
        Behavior on scale { Spring { speed: "fast" } }
        visible: opacity > 0.01
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }
        Column {
            id: menuCol
            x: 8
            y: 8
            width: parent.width - 16
            spacing: 2
            Repeater {
                model: [
                    { id: "queue", text: "Add to queue", icon: "queue_music", key: "⇧ Enter" },
                    { id: "playlist", text: "Add to playlist…", icon: "playlist_add", key: "A" }
                ]
                MenuItem {
                    id: entry
                    required property var modelData
                    required property int index
                    width: menuCol.width
                    text: modelData.text
                    icon: modelData.icon
                    key: modelData.key
                    position: index === 0 ? "first" : "last"
                    color: Qt.alpha(pm.view.ink, 0.06)
                    contentColor: pm.view.textOnContainer
                    iconColor: pm.view.accent
                    Appear { shown: menuCard.up; delay: entry.index * 18; lift: 6; from: 0.96 }
                    onClicked: {
                        const t = pm.track;
                        if (modelData.id === "queue") {
                            pm.close();
                            pm.queue(t.uri, t.name);
                        } else {
                            pm.pickFor([t.uri], t.name, null);
                        }
                    }
                }
            }
        }
    }

    function queue(uri, name) {
        Spotify.addToQueue(uri);
        say("queue_music", "Queued · " + name);
    }

    // ================================================================ the playlist picker
    Rectangle {
        id: picker
        readonly property bool up: pm.mode === "picker"
        width: 340
        height: pickCol.implicitHeight + 24
        // only once it's in: a height spring during the open is a relayout per frame
        Behavior on height { enabled: picker.up && picker.opacity > 0.9; Spring {} }
        x: Math.max(16, Math.min(pm.at.x, pm.width - width - 16))
        y: Math.max(16, Math.min(pm.at.y, pm.height - height - 16))
        radius: Motion.shapeExtraLarge
        color: pm.view.container
        clip: true
        transformOrigin: Item.TopLeft
        opacity: up ? 1 : 0
        scale: up ? 1 : 0.92
        Behavior on opacity { Fade { speed: "default" } }
        Behavior on scale { Spring { speed: "default" } }
        visible: opacity > 0.01
        // a filter change rebuilds every row: clear it once hidden, so the next open starts with them built
        onVisibleChanged: if (!visible) filter.text = ""
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: w => w.accepted = true
        }

        Column {
            id: pickCol
            x: 12
            y: 12
            width: parent.width - 24
            spacing: 8

            // what gets added
            Column {
                x: 8
                width: parent.width - 16
                topPadding: 4
                bottomPadding: 4
                Appear { shown: picker.up; delay: 30 }
                StyledText {
                    role: "titleMedium"
                    emphasized: true
                    color: pm.view.textOnContainer
                    text: "Add to playlist"
                }
                SwapText {
                    width: parent.width
                    role: "bodyMedium"
                    jp: true
                    elide: Text.ElideRight
                    color: Qt.alpha(pm.view.textOnContainer, 0.7)
                    value: pm.uris.length > 1 ? pm.what + " · " + pm.uris.length + " songs" : pm.what
                }
            }

            // the sign-in from before playlists could be changed
            Column {
                width: parent.width
                visible: pm.needsSignIn
                spacing: 12
                bottomPadding: 4
                StyledText {
                    x: 8
                    width: parent.width - 16
                    wrapMode: Text.Wrap
                    role: "bodyMedium"
                    color: pm.view.textOnContainer
                    text: "This sign-in can't change playlists. Sign in again to allow it; nothing else changes."
                }
                Button {
                    x: 8
                    size: "s"
                    icon: "login"
                    text: "Sign in again"
                    color: pm.view.accent
                    contentColor: pm.view.textOnAccent
                    onClicked: {
                        pm.close();
                        Spotify.login();
                    }
                }
            }

            TextField {
                id: filter
                width: parent.width
                visible: !pm.needsSignIn && pm.mine.length > pm.manyAt
                compact: true
                leadingIcon: "search"
                label: "Find a playlist"
                color: Qt.alpha(pm.view.ink, 0.08)
                inkColor: pm.view.textOnContainer
                inkDimColor: Qt.alpha(pm.view.textOnContainer, 0.7)
                accentColor: pm.view.accent
                textOnAccentColor: pm.view.textOnAccent
                Appear { shown: picker.up; delay: 50 }
                input.Keys.onPressed: ev => {
                    const k = ev.key;
                    if (k === Qt.Key_Up || k === Qt.Key_Down || k === Qt.Key_Escape)
                        ev.accepted = pm.handleKey(ev);
                }
                onAccepted: pm.pick(pm.shown[pm.current])
                onEdited: pm.current = 0
            }

            // new playlist: a row, then a name field in its place
            Item {
                width: parent.width
                height: 48
                visible: !pm.needsSignIn
                Appear { shown: picker.up; delay: 70; lift: 6; from: 0.96 }
                MenuItem {
                    anchors.fill: parent
                    position: "only"
                    text: "New playlist"
                    icon: "add"
                    color: Qt.alpha(pm.view.ink, 0.06)
                    contentColor: pm.view.textOnContainer
                    iconColor: pm.view.accent
                    opacity: pm.naming ? 0 : 1
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                    onClicked: pm.startNaming()
                }
                TextField {
                    id: nameField
                    anchors.left: parent.left
                    anchors.right: makeBtn.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    compact: true
                    leadingIcon: "add"
                    label: "Name"
                    color: Qt.alpha(pm.view.ink, 0.08)
                    inkColor: pm.view.textOnContainer
                    inkDimColor: Qt.alpha(pm.view.textOnContainer, 0.7)
                    accentColor: pm.view.accent
                    textOnAccentColor: pm.view.textOnAccent
                    opacity: pm.naming ? 1 : 0
                    scale: pm.naming ? 1 : 0.96
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                    Behavior on scale { Spring { speed: "fast" } }
                    input.Keys.onPressed: ev => {
                        if (ev.key === Qt.Key_Escape)
                            ev.accepted = pm.handleKey(ev);
                    }
                    onAccepted: t => pm.create(t)
                }
                IconButton {
                    id: makeBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    size: "s"
                    icon: pm.pendingUri === "new" ? "" : "check"
                    color: pm.view.accent
                    contentColor: pm.view.textOnAccent
                    opacity: pm.naming ? 1 : 0
                    scale: pm.naming ? 1 : 0.5
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                    Behavior on scale { Spring { speed: "fast" } }
                    onClicked: pm.create(nameField.text)
                    LoadingIndicator {
                        anchors.centerIn: parent
                        width: 24
                        height: 24
                        visible: pm.pendingUri === "new"
                        running: visible
                        color: pm.view.textOnAccent
                    }
                }
            }

            // your playlists
            Item {
                width: parent.width
                visible: !pm.needsSignIn
                height: Math.max(56, Math.min(list.contentHeight, 54 * 6.5))
                Behavior on height { enabled: picker.up && picker.opacity > 0.9; Spring {} }

                LoadingIndicator {
                    anchors.centerIn: parent
                    width: 40
                    height: 40
                    visible: !!Spotify.busy.playlists && pm.mine.length === 0
                    running: visible
                    color: pm.view.accent
                }
                StyledText {
                    anchors.centerIn: parent
                    visible: list.count === 0 && !Spotify.busy.playlists
                    role: "bodyMedium"
                    color: Qt.alpha(pm.view.textOnContainer, 0.7)
                    text: filter.text !== "" ? "No playlist by that name" : "No playlists of yours yet"
                }

                ListView {
                    id: list
                    anchors.fill: parent
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    highlightFollowsCurrentItem: false
                    currentIndex: pm.current
                    // built while the player is open, not per open: each row's ShapeMask (shapes, mask layer,
                    // cover load + outline morph) built during the card's spring made the open lag
                    model: Spotify.open ? pm.shown : []
                    onAtYEndChanged: if (atYEnd && count > 0) Spotify.loadMore("playlists")
                    ScrollIntoView { view: list }

                    delegate: Clickable {
                        id: plRow
                        required property var modelData
                        required property int index
                        readonly property bool first: index === 0
                        readonly property bool last: index === list.count - 1
                        readonly property bool focused: pm.current === index
                        readonly property bool busy: pm.pendingUri === modelData.uri
                        width: list.width
                        height: 52
                        // connected list: outer corners large, inner ones extra small, rounding off when hovered
                        readonly property real inner: pressed ? Motion.shapeSmall : hovered || focused ? Motion.shapeMedium
                            : Motion.shapeExtraSmall
                        restRadius: Motion.shapeLarge
                        topLeftRadius: first ? Motion.shapeLarge : inner
                        topRightRadius: topLeftRadius
                        bottomLeftRadius: last ? Motion.shapeLarge : inner
                        bottomRightRadius: bottomLeftRadius
                        Behavior on topLeftRadius { Spring { speed: "fast" } }
                        Behavior on bottomLeftRadius { Spring { speed: "fast" } }
                        color: Qt.alpha(pm.view.ink, 0.06)
                        contentColor: pm.view.textOnContainer
                        highlighted: focused
                        onClicked: pm.pick(modelData)
                        Appear { shown: picker.up; delay: 90 + Math.min(plRow.index, 8) * 20; lift: 6; from: 0.96 }

                        ShapeMask {
                            id: plArt
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            width: 36
                            height: 36
                            source: plRow.modelData.cover || ""
                            sourceWidth: 72
                            placeholder: Qt.alpha(pm.view.ink, 0.1)
                            shape: "squircle"
                        }
                        Column {
                            anchors.left: plArt.right
                            anchors.leftMargin: 12
                            anchors.right: plEnd.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            StyledText {
                                width: parent.width
                                role: "titleSmall"
                                emphasized: true
                                jp: true
                                elide: Text.ElideRight
                                color: pm.view.textOnContainer
                                text: plRow.modelData.name
                            }
                            StyledText {
                                width: parent.width
                                role: "bodySmall"
                                color: Qt.alpha(pm.view.textOnContainer, 0.7)
                                text: plRow.modelData.total + (plRow.modelData.total === 1 ? " song" : " songs")
                            }
                        }
                        Item {
                            id: plEnd
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24
                            height: 24
                            LoadingIndicator {
                                anchors.fill: parent
                                visible: plRow.busy
                                running: visible
                                color: pm.view.accent
                            }
                        }
                    }
                }
            }
        }
    }

    // ================================================================ toast: Queued / Added / Already in, one action
    property string toastIcon: ""
    property string toastText: ""
    property string toastAction: ""
    property var _toastFn: null
    property bool toastUp: false
    function say(icon, text, action, fn) {
        toastIcon = icon;
        toastText = text;
        toastAction = action || "";
        _toastFn = fn || null;
        toastUp = true;
        toastTimer.interval = action ? 5000 : 1800;
        toastTimer.restart();
    }

    Rectangle {
        id: toast
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - (pm.toastUp ? pm.bottomGap : -8)
        Behavior on y { Spring { speed: "fast" } }
        opacity: pm.toastUp ? 1 : 0
        scale: pm.toastUp ? 1 : 0.85
        Behavior on opacity { Fade {} }
        Behavior on scale { Spring { speed: "fast" } }
        visible: opacity > 0.01
        height: 48
        width: Math.min(pm.width * 0.7, toastRow.implicitWidth + (actBtn.visible ? 28 : 40))
        Behavior on width { Spring {} }
        radius: height / 2
        color: pm.view.accent
        Timer {
            id: toastTimer
            interval: 1800
            onTriggered: pm.toastUp = false
        }
        // a hovered toast stays
        HoverHandler {
            onHoveredChanged: hovered ? toastTimer.stop() : toastTimer.restart()
        }
        Row {
            id: toastRow
            anchors.verticalCenter: parent.verticalCenter
            x: 20
            spacing: 8
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: pm.toastIcon
                size: 20
                color: pm.view.textOnAccent
            }
            SwapText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, pm.width * 0.7 - 80 - (actBtn.visible ? actBtn.width + 8 : 0))
                role: "labelLarge"
                emphasized: true
                jp: true
                elide: Text.ElideRight
                color: pm.view.textOnAccent
                value: pm.toastText
            }
            Button {
                id: actBtn
                anchors.verticalCenter: parent.verticalCenter
                visible: pm.toastAction !== ""
                size: "xs"
                text: pm.toastAction
                color: pm.view.textOnAccent
                contentColor: pm.view.accent
                onClicked: {
                    const fn = pm._toastFn;
                    pm.toastUp = false;
                    if (fn)
                        fn();
                }
            }
        }
    }
}
