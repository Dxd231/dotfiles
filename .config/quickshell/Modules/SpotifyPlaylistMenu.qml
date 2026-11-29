pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// The Spotify player's track menu, playlist picker and toast (one layer over every page of Modules/SpotifyView.qml).
//  - menuFor(): right-click on a track row: a small connected menu, Add to queue / Add to playlist… / Like song, and
//    in your own playlist Remove from playlist (opts.remove). playlistMenuFor(): right-click on a playlist card,
//    Edit details (your own) / Delete playlist (or Remove from library for someone else's).
//  - editDetails(): the name + description card for one of your playlists.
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

    // "" | "menu" | "picker" | "details"
    property string mode: ""
    // the menu's rows ({id, text, icon, key}), set as it opens; `opts.remove` = the sheet's remove for this track
    property var rows: []
    property var opts: ({})
    // the playlist the menu or the details card is about
    property var playlist: null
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
    function menuFor(uri, name, item, x, y, options) {
        if (!uri)
            return;
        track = { uri: uri, name: name };
        opts = options || {};
        const tInfo = opts.artistId ? opts : (Spotify._trackOf(uri) || {});
        if (tInfo.artistId)
            opts = Object.assign({}, opts, { artistId: tInfo.artistId, artistUri: tInfo.artistUri || ("spotify:artist:" + tInfo.artistId), artistName: tInfo.artistName || tInfo.artist || "" });
        const r = [
            { id: "queue", text: "Add to queue", icon: "queue_music", key: "⇧ Enter" },
            { id: "playlist", text: "Add to playlist…", icon: "playlist_add", key: "A" },
            { id: "like", text: "Like song", icon: "favorite", key: "L" }
        ];
        if (opts.artistId)
            r.push({ id: "artist", text: "Go to artist", icon: "person" });
        if (opts.remove)
            r.push({ id: "remove", text: "Remove from playlist", icon: "delete", key: "Del" });
        rows = r;
        Spotify.checkLiked([uri]);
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
    // a playlist card was right-clicked: `p` is the playlist ({uri, id, name, mine, desc, ...})
    function playlistMenuFor(p, item, x, y) {
        if (!p)
            return;
        playlist = p;
        opts = {};
        track = { uri: "", name: "" };
        const r = [];
        if (p.mine)
            r.push({ id: "edit", text: "Edit details", icon: "edit", key: "E" });
        r.push({ id: "delete", text: p.mine ? "Delete playlist" : "Remove from library", icon: "delete", key: "Del" });
        rows = r;
        _place(item, x, y);
        mode = "menu";
    }
    function _menuDo(id) {
        const t = track;
        if (id === "queue") {
            close();
            queue(t.uri, t.name);
        } else if (id === "like") {
            close();
            like(t.uri, t.name);
        } else if (id === "playlist") {
            pickFor([t.uri], t.name, null);
        } else if (id === "artist") {
            const a = opts;
            close();
            if (a.artistId)
                pm.view.openArtist(a.artistId, a.artistUri, a.artistName, "");
        } else if (id === "remove") {
            const fn = opts.remove;
            close();
            if (fn) fn();
        } else if (id === "edit") {
            editDetails(playlist, null);
        } else if (id === "delete") {
            close();
            deletePlaylist(playlist);
        }
    }
    // a 403: the sign-in from before playlist editing
    function _editFailed(m, c) {
        if (c === 403)
            say("edit", "Sign in again to edit playlists", "Sign in", () => Spotify.login());
        else
            say("edit", "Couldn't change the playlist");
    }
    function deletePlaylist(p) {
        if (!p)
            return;
        Spotify.deletePlaylist(p, (was, at) => {
            say("delete", (p.mine ? "Deleted · " : "Removed · ") + p.name, "Undo", () => Spotify.restorePlaylist(was, at, null, pm._editFailed));
        }, pm._editFailed);
    }
    // ---- the details card: name and description of one of your playlists ----
    function editDetails(p, item) {
        if (!p || !p.mine)
            return;
        playlist = p;
        nameEdit.text = p.name || "";
        descEdit.text = p.desc || "";
        if (item)
            _place(item, 0, item.height + 8);
        else if (mode !== "menu")
            _place(null);
        mode = "details";
        Qt.callLater(() => nameEdit.forceActiveFocus());
    }
    // ---- create a brand-new playlist from Library's "+ New playlist" button ----
    function createNew(item) {
        playlist = null;
        nameEdit.text = "";
        descEdit.text = "";
        if (item)
            _place(item, item.width - 340, item.height + 8);
        else
            _place(null);
        mode = "details";
        Qt.callLater(() => nameEdit.forceActiveFocus());
    }
    function saveDetails() {
        const p = playlist;
        const name = nameEdit.text.trim();
        const desc = descEdit.text.trim();
        if (name === "")
            return;
        close();
        if (!p) {
            Spotify.createPlaylist(name, [], d => {
                if (desc !== "")
                    Spotify.editPlaylist(d, name, desc);
                pm.say("playlist_add", "Created · " + name);
                pm.view.openContext({ uri: d.uri, sid: d.id, name: d.name, sub: "", cover: d.cover || "", kind: "playlist", readable: true });
            }, pm._editFailed);
            return;
        }
        if (name === p.name && desc === (p.desc || ""))
            return;
        Spotify.editPlaylist(p, name, desc, () => say("edit", "Saved · " + name), pm._editFailed);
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
            const byKey = { [Qt.Key_A]: "playlist", [Qt.Key_L]: "like", [Qt.Key_Delete]: rows.some(r => r.id === "remove") ? "remove" : "delete",
                [Qt.Key_E]: "edit" };
            const id = byKey[k];
            if (id && rows.some(r => r.id === id))
                _menuDo(id);
            return true;
        }
        if (mode === "details") {
            // the fields take typing; Enter in a field saves (their onAccepted)
            return false;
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
    Item {
        id: menuCard
        readonly property bool up: pm.mode === "menu"
        readonly property var normalRows: pm.rows.filter(r => r.id !== "remove" && r.id !== "delete")
        readonly property var dangerRows: pm.rows.filter(r => r.id === "remove" || r.id === "delete")
        readonly property bool hasBoth: normalRows.length > 0 && dangerRows.length > 0
        width: 292
        height: menuCol.implicitHeight
        x: Math.max(16, Math.min(pm.at.x, pm.width - width - 16))
        y: Math.max(16, Math.min(pm.at.y, pm.height - height - 16))
        transformOrigin: Item.TopLeft
        opacity: up ? 1 : 0
        SpringValue {
            id: menuScaleSv
            target: menuCard.up ? 1 : 0.9
            stiffness: 800
            ratio: 0.6
            epsilon: 0.002
            Component.onCompleted: jump(target)
        }
        scale: menuScaleSv.value
        Behavior on opacity { Fade {} }
        visible: opacity > 0.01

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }

        Column {
            id: menuCol
            width: parent.width
            spacing: 2

            MenuGroup {
                visible: menuCard.normalRows.length > 0
                width: parent.width
                position: menuCard.hasBoth ? "first" : "only"
                containerColor: pm.view.container

                Repeater {
                    id: normalRep
                    model: menuCard.normalRows
                    MenuItem {
                        id: entry
                        required property var modelData
                        required property int index
                        width: menuCol.width
                        grouped: true
                        readonly property bool unlike: modelData.id === "like" && Spotify.likedSet[pm.track.uri] === true
                        text: unlike ? "Unlike song" : modelData.text
                        icon: modelData.icon
                        key: modelData.key
                        position: normalRep.count === 1 ? "only" : index === 0 ? "first" : index === normalRep.count - 1 ? "last" : "middle"
                        contentColor: pm.view.textOnContainer
                        iconColor: pm.view.accent
                        Appear { shown: menuCard.up; delay: entry.index * 18; lift: 6; from: 0.96 }
                        onClicked: pm._menuDo(modelData.id)
                    }
                }
            }

            MenuGroup {
                visible: menuCard.dangerRows.length > 0
                width: parent.width
                position: menuCard.hasBoth ? "last" : "only"
                containerColor: pm.view.container

                Repeater {
                    id: dangerRep
                    model: menuCard.dangerRows
                    MenuItem {
                        id: dEntry
                        required property var modelData
                        required property int index
                        width: menuCol.width
                        grouped: true
                        tone: "error"
                        text: modelData.text
                        icon: modelData.icon
                        key: modelData.key
                        position: dangerRep.count === 1 ? "only" : index === 0 ? "first" : index === dangerRep.count - 1 ? "last" : "middle"
                        Appear { shown: menuCard.up; delay: (menuCard.normalRows.length + dEntry.index) * 18; lift: 6; from: 0.96 }
                        onClicked: pm._menuDo(modelData.id)
                    }
                }
            }
        }
    }

    function queue(uri, name) {
        Spotify.addToQueue(uri);
        say("queue_music", "Queued · " + name);
    }
    // save a song to Liked Songs, or take it out (with an Undo); an old sign-in without the scope says so
    function like(uri, name) {
        if (!uri)
            return;
        if (Spotify.canLike === false) {
            say("favorite", "Sign in again to save songs", "Sign in", () => Spotify.login());
            return;
        }
        const on = !Spotify.likedSet[uri];
        const fail = (m, c) => c === 403 ? say("favorite", "Sign in again to save songs", "Sign in", () => Spotify.login())
            : say("favorite", "Couldn't change Liked Songs");
        Spotify.setLiked(uri, on, null, fail);
        if (on)
            say("favorite", "Saved to Liked Songs · " + name);
        else
            say("favorite", "Removed from Liked Songs · " + name, "Undo", () => Spotify.setLiked(uri, true, null, fail));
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
                    Tooltip { text: "Create playlist"; keys: "Enter" }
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

    // ================================================================ details: a playlist's name and description
    Rectangle {
        id: details
        readonly property bool up: pm.mode === "details"
        width: 360
        height: detCol.implicitHeight + 40
        x: Math.max(16, Math.min(pm.at.x, pm.width - width - 16))
        y: Math.max(16, Math.min(pm.at.y, pm.height - height - 16))
        radius: Motion.shapeExtraLarge
        color: pm.view.container
        transformOrigin: Item.TopLeft
        opacity: up ? 1 : 0
        scale: up ? 1 : 0.92
        Behavior on opacity { Fade { speed: "default" } }
        Behavior on scale { Spring { speed: "default" } }
        visible: opacity > 0.01
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }
        Column {
            id: detCol
            x: 20
            y: 20
            width: parent.width - 40
            spacing: 12
            StyledText {
                role: "titleLarge"
                emphasized: true
                color: pm.view.textOnContainer
                text: pm.playlist ? "Edit details" : "New playlist"
                Appear { shown: details.up; delay: 30 }
            }
            TextField {
                id: nameEdit
                width: parent.width
                label: "Name"
                color: Qt.alpha(pm.view.ink, 0.08)
                inkColor: pm.view.textOnContainer
                inkDimColor: Qt.alpha(pm.view.textOnContainer, 0.7)
                accentColor: pm.view.accent
                textOnAccentColor: pm.view.textOnAccent
                Appear { shown: details.up; delay: 60 }
                input.Keys.onPressed: ev => {
                    if (ev.key === Qt.Key_Escape)
                        ev.accepted = pm.handleKey(ev);
                    else if (ev.key === Qt.Key_Tab) {
                        descEdit.forceActiveFocus();
                        ev.accepted = true;
                    }
                }
                onAccepted: pm.saveDetails()
            }
            TextField {
                id: descEdit
                width: parent.width
                label: "Description"
                color: Qt.alpha(pm.view.ink, 0.08)
                inkColor: pm.view.textOnContainer
                inkDimColor: Qt.alpha(pm.view.textOnContainer, 0.7)
                accentColor: pm.view.accent
                textOnAccentColor: pm.view.textOnAccent
                Appear { shown: details.up; delay: 90 }
                input.Keys.onPressed: ev => {
                    if (ev.key === Qt.Key_Escape)
                        ev.accepted = pm.handleKey(ev);
                    else if (ev.key === Qt.Key_Backtab) {
                        nameEdit.forceActiveFocus();
                        ev.accepted = true;
                    }
                }
                onAccepted: pm.saveDetails()
            }
            // one filled action; Cancel is a text button
            Item {
                width: parent.width
                height: saveBtn.height
                Appear { shown: details.up; delay: 120 }
                Button {
                    anchors.right: saveBtn.left
                    anchors.rightMargin: 8
                    style: "text"
                    text: "Cancel"
                    contentColor: pm.view.accent
                    onClicked: pm.close()
                }
                Button {
                    id: saveBtn
                    anchors.right: parent.right
                    text: pm.playlist ? "Save" : "Create"
                    enabled: nameEdit.text.trim() !== ""
                    color: pm.view.accent
                    contentColor: pm.view.textOnAccent
                    onClicked: pm.saveDetails()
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
        // left pad 20 | icon 20 | 8 | label | right: 20 bare, or 8 + Undo + 8 (a button sits closer to the edge).
        // The width springs, so nothing may hang off its target size: the action rides the pill's live right
        // edge and the label sits in a clipped box between, so a growing pill reveals the words (docs/m3e/README.md,
        // "Sizing a pill around its content"; this toast spilled twice)
        readonly property bool hasAction: pm.toastAction !== ""
        readonly property real cap: pm.width * 0.7
        readonly property real endPad: hasAction ? 8 + actBtn.implicitWidth + 8 : 20
        readonly property real labelMax: cap - 48 - endPad
        width: Math.min(cap, 48 + Math.min(toastLabel.implicitWidth, labelMax) + endPad)
        Behavior on width { Spring {} }
        radius: height / 2
        color: pm.view.accent
        clip: true
        Timer {
            id: toastTimer
            interval: 1800
            onTriggered: pm.toastUp = false
        }
        // a hovered toast stays
        HoverHandler {
            onHoveredChanged: hovered ? toastTimer.stop() : toastTimer.restart()
        }
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            x: 20
            name: pm.toastIcon
            size: 20
            color: pm.view.textOnAccent
        }
        Item {
            anchors.left: parent.left
            anchors.leftMargin: 48
            anchors.right: parent.right
            anchors.rightMargin: toast.endPad
            height: parent.height
            clip: true
            SwapText {
                id: toastLabel
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, toast.labelMax)
                role: "labelLarge"
                emphasized: true
                jp: true
                elide: Text.ElideRight
                color: pm.view.textOnAccent
                value: pm.toastText
            }
        }
        Button {
            id: actBtn
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            opacity: toast.hasAction ? 1 : 0
            scale: toast.hasAction ? 1 : 0.6
            Behavior on opacity { Fade {} }
            Behavior on scale { Spring { speed: "fast" } }
            visible: opacity > 0.01
            enabled: toast.hasAction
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
