pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Phase U7: Android 16 Action Menus, Spotify Connect Device Switcher,
// Keyboard Shortcuts Sheet, and In-Overlay ExpressiveToast (with Undo).
// Mount full-size at z: 40 inside MusicView so popovers clamp cleanly to window bounds.
Item {
    id: root

    required property QtObject pal

    // ---- Active Popover State ----
    property var menuTrack: null
    property bool playlistPickerOpen: false
    property bool deviceMenuOpen: false
    property real menuX: 0
    property real menuY: 0

    readonly property bool anyPopupOpen: menuTrack !== null || deviceMenuOpen || Music.showKeys

    function closeMenus() {
        menuTrack = null;
        playlistPickerOpen = false;
        deviceMenuOpen = false;
    }

    function _anchorCoords(anchorItem, popupW, popupH) {
        if (!anchorItem) {
            menuX = Math.max(16, (width - popupW) / 2);
            menuY = Math.max(16, (height - popupH) / 2);
            return;
        }
        const pt = anchorItem.mapToItem(root, 0, anchorItem.height);
        menuX = Math.max(16, Math.min(width - popupW - 16, pt.x - popupW + anchorItem.width));
        let y = pt.y + 6;
        if (y + popupH > height - 24)
            y = Math.max(16, pt.y - anchorItem.height - popupH - 6);
        menuY = y;
    }

    function openTrackMenu(track, anchorItem) {
        if (!track) return;
        deviceMenuOpen = false;
        playlistPickerOpen = false;
        menuTrack = track;
        _anchorCoords(anchorItem, 256, 330);
    }

    function openDeviceMenu(anchorItem) {
        menuTrack = null;
        playlistPickerOpen = false;
        deviceMenuOpen = true;
        Spotify.loadDevices();
        _anchorCoords(anchorItem, 280, 260);
    }

    // 100 Hz spring openness for each popup surface (zero hard visible: snaps)
    SpringValue { id: trackMenuT; target: (root.menuTrack !== null && !root.playlistPickerOpen) ? 1.0 : 0.0; stiffness: 560; ratio: 0.78; epsilon: 0.004; Component.onCompleted: value = 0 }
    SpringValue { id: plPickerT; target: (root.menuTrack !== null && root.playlistPickerOpen) ? 1.0 : 0.0; stiffness: 560; ratio: 0.78; epsilon: 0.004; Component.onCompleted: value = 0 }
    SpringValue { id: devMenuT; target: root.deviceMenuOpen ? 1.0 : 0.0; stiffness: 560; ratio: 0.78; epsilon: 0.004; Component.onCompleted: value = 0 }
    SpringValue { id: keysSheetT; target: Music.showKeys ? 1.0 : 0.0; stiffness: 420; ratio: 0.80; epsilon: 0.004; Component.onCompleted: value = 0 }

    // ---- Scrim (swallows clicks & dismisses active menu or keys sheet) ----
    Rectangle {
        anchors.fill: parent
        visible: root.anyPopupOpen || keysSheetT.value > 0.01
        enabled: root.anyPopupOpen
        color: Qt.rgba(0, 0, 0, 0.45 * keysSheetT.value)

        MouseArea {
            anchors.fill: parent
            onClicked: {
                root.closeMenus();
                Music.showKeys = false;
            }
        }
    }

    // =========================================================================
    // 1. Track Action MenuGroup (Android 16 Grouped Menu + Playlist Picker)
    // =========================================================================
    Column {
        id: trackMenuCol
        opacity: trackMenuT.value
        scale: 0.92 + trackMenuT.value * 0.08
        visible: trackMenuT.value > 0.01
        enabled: root.menuTrack !== null && !root.playlistPickerOpen
        transformOrigin: Item.TopLeft
        transform: Translate { y: (1.0 - trackMenuT.value) * -8 }
        x: root.menuX
        y: root.menuY
        width: 256
        spacing: 2

        readonly property bool isLiked: root.menuTrack ? Music.isLiked(root.menuTrack) : false
        readonly property bool hasArtist: !!(root.menuTrack && root.menuTrack.artists && root.menuTrack.artists.length > 0 && root.menuTrack.artists[0].id)
        readonly property bool hasAlbum: !!(root.menuTrack && root.menuTrack.albumId)

        // Group 1: Queue & Radio
        MenuGroup {
            width: parent.width
            position: "first"
            containerColor: root.pal.surface_container_high

            MenuItem {
                width: parent.width
                grouped: true
                position: "first"
                icon: "playlist_play"
                text: "Play next"
                iconColor: root.pal.on_surface_variant
                onClicked: {
                    Music.playNext(root.menuTrack);
                    root.closeMenus();
                }
            }
            MenuItem {
                width: parent.width
                grouped: true
                position: "middle"
                icon: "queue_music"
                text: "Add to queue"
                iconColor: root.pal.on_surface_variant
                onClicked: {
                    Music.enqueue(root.menuTrack);
                    root.closeMenus();
                }
            }
            MenuItem {
                width: parent.width
                grouped: true
                position: "last"
                icon: "radio"
                text: "Start radio"
                iconColor: root.pal.primary
                onClicked: {
                    Music.startRadio(root.menuTrack);
                    root.closeMenus();
                }
            }
        }

        // Group 2: Library & Navigation
        MenuGroup {
            width: parent.width
            position: "middle"
            containerColor: root.pal.surface_container_high

            MenuItem {
                width: parent.width
                grouped: true
                position: "first"
                icon: "favorite"
                text: trackMenuCol.isLiked ? "Remove from Liked" : "Save to Liked"
                iconColor: trackMenuCol.isLiked ? root.pal.primary : root.pal.on_surface_variant
                onClicked: {
                    Music.toggleLike(root.menuTrack);
                    root.closeMenus();
                }
            }
            MenuItem {
                width: parent.width
                grouped: true
                position: (trackMenuCol.hasArtist || trackMenuCol.hasAlbum) ? "middle" : "last"
                icon: "playlist_add"
                text: "Add to playlist"
                submenu: true
                iconColor: root.pal.on_surface_variant
                onClicked: {
                    if (root.menuTrack.source === "ytmusic" && (!YtMusic.playlists || YtMusic.playlists.length === 0))
                        YtMusic.loadLibrary(false);
                    else if (root.menuTrack.source !== "ytmusic" && (!Spotify.playlists || Spotify.playlists.length === 0))
                        Spotify.loadPlaylists();
                    root.playlistPickerOpen = true;
                }
            }
            MenuItem {
                visible: trackMenuCol.hasArtist
                width: parent.width
                grouped: true
                position: trackMenuCol.hasAlbum ? "middle" : "last"
                icon: "person"
                text: "Go to artist"
                iconColor: root.pal.on_surface_variant
                onClicked: {
                    const a = root.menuTrack.artists[0];
                    Music.openArtist({
                        source: root.menuTrack.source,
                        id: a.id,
                        uri: a.uri || "",
                        name: a.name || root.menuTrack.artist || ""
                    });
                    root.closeMenus();
                }
            }
            MenuItem {
                visible: trackMenuCol.hasAlbum
                width: parent.width
                grouped: true
                position: "last"
                icon: "album"
                text: "Go to album"
                iconColor: root.pal.on_surface_variant
                onClicked: {
                    Music.openDetail({
                        source: root.menuTrack.source,
                        kind: "album",
                        id: root.menuTrack.albumId,
                        uri: root.menuTrack.albumUri || "",
                        title: root.menuTrack.album || "Album",
                        cover: root.menuTrack.cover || ""
                    });
                    root.closeMenus();
                }
            }
        }

        // Group 3: hide this artist everywhere (AI uploads the keyword filter misses)
        MenuGroup {
            width: parent.width
            position: "last"
            containerColor: root.pal.surface_container_high

            MenuItem {
                width: parent.width
                grouped: true
                position: "only"
                icon: "block"
                text: "Block artist"
                iconColor: root.pal.on_surface_variant
                onClicked: {
                    Music.blockArtist(root.menuTrack);
                    root.closeMenus();
                }
            }
        }
    }

    // ---- Add to Playlist Picker (same anchor position) ----
    MenuGroup {
        id: plPicker
        opacity: plPickerT.value
        scale: 0.92 + plPickerT.value * 0.08
        visible: plPickerT.value > 0.01
        enabled: root.menuTrack !== null && root.playlistPickerOpen
        transformOrigin: Item.TopLeft
        transform: Translate { y: (1.0 - plPickerT.value) * -8 }
        x: root.menuX
        y: root.menuY
        width: 276
        position: "only"
        containerColor: root.pal.surface_container_high

        readonly property bool isYtm: !!(root.menuTrack && root.menuTrack.source === "ytmusic")
        readonly property var targetPlaylists: {
            if (!root.menuTrack) return [];
            if (isYtm)
                return (YtMusic.playlists || []).filter(p => p.id && p.id !== "LM");
            return Spotify.playlists || [];
        }

        MenuItem {
            width: parent.width
            grouped: true
            position: "first"
            icon: "arrow_back"
            text: plPicker.isYtm ? "YT Music Playlists" : "Spotify Playlists"
            iconColor: root.pal.primary
            onClicked: root.playlistPickerOpen = false
        }

        Flickable {
            width: parent.width
            height: Math.min(260, plListCol.implicitHeight)
            contentWidth: width
            contentHeight: plListCol.implicitHeight
            clip: true

            Column {
                id: plListCol
                width: parent.width

                Repeater {
                    model: plPicker.targetPlaylists
                    delegate: MenuItem {
                        required property var modelData
                        required property int index
                        width: parent.width
                        grouped: true
                        position: index === plPicker.targetPlaylists.length - 1 ? "last" : "middle"
                        icon: "queue_music"
                        text: modelData.title || modelData.name || "Untitled"
                        iconColor: root.pal.on_surface_variant
                        onClicked: {
                            const t = root.menuTrack;
                            if (!t) return;
                            if (plPicker.isYtm) {
                                YtMusic.addToPlaylist(modelData.id, [t.videoId || t.id], res => {
                                    if (res && !res.error)
                                        Music.toast("Added to " + (modelData.title || "playlist"), "", null, false);
                                    else
                                        Music.toast("Couldn't add to playlist", "", null, true);
                                });
                            } else if (t.uri) {
                                Spotify.addToPlaylist(modelData, [t.uri], false, () => {
                                    Music.toast("Added to " + (modelData.name || "playlist"), "", null, false);
                                }, () => {
                                    Music.toast("Couldn't add to playlist", "", null, true);
                                });
                            }
                            root.closeMenus();
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 2. Spotify Connect Device Switcher
    // =========================================================================
    MenuGroup {
        id: devMenu
        opacity: devMenuT.value
        scale: 0.92 + devMenuT.value * 0.08
        visible: devMenuT.value > 0.01
        enabled: root.deviceMenuOpen
        transformOrigin: Item.TopRight
        transform: Translate { y: (1.0 - devMenuT.value) * -8 }
        x: root.menuX
        y: root.menuY
        width: 280
        position: "only"
        containerColor: root.pal.surface_container_high

        MenuItem {
            width: parent.width
            grouped: true
            position: "first"
            icon: "computer"
            text: "Play on Quickshell"
            note: "Soloist"
            iconColor: root.pal.primary
            onClicked: {
                Spotify.transferHere();
                Music.toast("Transferred playback to Quickshell", "", null, false);
                root.closeMenus();
            }
        }

        Repeater {
            model: Spotify.devices || []
            delegate: MenuItem {
                required property var modelData
                required property int index
                width: parent.width
                grouped: true
                position: index === (Spotify.devices.length - 1) ? "last" : "middle"
                selected: !!(modelData.active || modelData.is_active)
                icon: modelData.type === "Smartphone" ? "smartphone"
                    : modelData.type === "Speaker" ? "speaker"
                    : modelData.type === "TV" ? "tv"
                    : "devices"
                text: modelData.name || "Device"
                note: modelData.type || ""
                iconColor: selected ? root.pal.on_tertiary_container : root.pal.on_surface_variant
                onClicked: {
                    Spotify.transferTo(modelData.id, true, () => {
                        Music.toast("Playing on " + (modelData.name || "device"), "", null, false);
                    });
                    root.closeMenus();
                }
            }
        }
    }

    // =========================================================================
    // 3. Keyboard Shortcuts Sheet (Music.showKeys)
    // =========================================================================
    Rectangle {
        id: keysSheet
        opacity: keysSheetT.value
        scale: 0.94 + keysSheetT.value * 0.06
        visible: keysSheetT.value > 0.01
        enabled: Music.showKeys
        transform: Translate { y: (1.0 - keysSheetT.value) * 18 }
        anchors.centerIn: parent
        width: Math.min(root.width - 64, 580)
        height: keysCol.implicitHeight + 48
        radius: Motion.shapeExtraLarge
        color: root.pal.surface_container_high

        Elevation {
            anchors.fill: parent
            radius: keysSheet.radius
            level: 3
        }

        // Swallow clicks inside sheet
        MouseArea { anchors.fill: parent }

        Column {
            id: keysCol
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
                margins: 24
            }
            spacing: 18

            Item {
                width: parent.width
                height: 36

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "keyboard"
                        size: 22
                        color: root.pal.primary
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Keyboard Shortcuts"
                        role: "titleLarge"
                        emphasized: true
                        color: root.pal.on_surface
                    }
                }

                IconButton {
                    id: closeKeysBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "close"
                    size: "xs"
                    style: "standard"
                    contentColor: root.pal.on_surface_variant
                    onClicked: Music.showKeys = false

                    Tooltip {
                        text: "Close"
                        keys: "Esc"
                        hovered: closeKeysBtn.hovered
                    }
                }
            }

            Grid {
                width: parent.width
                columns: 2
                columnSpacing: 24
                rowSpacing: 12

                Repeater {
                    model: [
                        { k: "Space",    d: "Play / Pause" },
                        { k: "Shift+N",  d: "Next track" },
                        { k: "Shift+P",  d: "Previous track" },
                        { k: "Ctrl+1",   d: "Home" },
                        { k: "Ctrl+2",   d: "Explore" },
                        { k: "Ctrl+3",   d: "Library" },
                        { k: "Ctrl+4",   d: "Search" },
                        { k: "Ctrl+F",   d: "Filter tracks" },
                        { k: "[",        d: "Toggle Nav Rail" },
                        { k: "]",        d: "Toggle Lyrics / Queue" },
                        { k: "?",        d: "Shortcuts" },
                        { k: "Esc",      d: "Back / Close" }
                    ]
                    delegate: Item {
                        required property var modelData
                        width: (keysCol.width - 24) / 2
                        height: 32

                        StyledText {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.d
                            role: "bodyMedium"
                            color: root.pal.on_surface
                        }

                        KeyCap {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.k
                            tint: root.pal.primary
                            large: true
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 4. In-Overlay ExpressiveToast (Undo Snackbars)
    // =========================================================================
    property var _toastActionFn: null

    Connections {
        target: Music
        function onToast(text, actionLabel, actionFn, isError) {
            toastPill.title = text || "";
            toastPill.actionLabel = actionLabel || "";
            root._toastActionFn = actionFn || null;
            toastPill.icon = isError ? "error" : "check_circle";
            toastPill.badgeColor = isError ? Colors.error_container : root.pal.primary_container;
            toastPill.badgeIconColor = isError ? Colors.on_error_container : root.pal.on_primary_container;
            toastPill.shown = true;
            toastPill.pulse();
            toastTimer.restart();
        }
    }

    Timer {
        id: toastTimer
        interval: 3600
        repeat: false
        onTriggered: {
            if (!toastPill.hovered)
                toastPill.shown = false;
            else
                toastTimer.restart();
        }
    }

    ExpressiveToast {
        id: toastPill
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: 96
        }
        compact: true
        containerColor: root.pal.surface_container_highest
        contentColor: root.pal.on_surface
        badgeColor: root.pal.primary_container
        badgeIconColor: root.pal.on_primary_container
        shapeRest: "cookie4"
        shapeActive: "clover4"
        onActionClicked: {
            if (typeof root._toastActionFn === "function")
                root._toastActionFn();
            toastPill.shown = false;
            toastTimer.stop();
        }
        onDismissed: {
            toastPill.shown = false;
            toastTimer.stop();
        }
    }
}
