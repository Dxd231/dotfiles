pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Phase U6: Unified Library (Spotify + YouTube Music).
// Connected type filter pills (All | Playlists | Albums | Artists | Liked),
// inline M3E New Playlist creator, Liked Songs Hero Duo, and responsive card grids.
Item {
    id: root

    required property QtObject pal
    signal trackMenuRequested(var track, Item anchorItem)

    // "all" | "playlists" | "albums" | "artists" | "liked"
    property string typeFilter: "all"
    property bool createOpen: false
    property string createTarget: Spotify.signedIn ? "spotify" : "ytmusic"
    property bool creating: false

    // Smooth 100 Hz reveal when switching library filter tabs
    SpringValue {
        id: filterReveal
        value: 1
        target: 1
        stiffness: 380
        ratio: 0.84
        epsilon: 0.005
    }
    onTypeFilterChanged: {
        filterReveal.jump(0);
        filterReveal.target = 1;
    }
    Connections {
        target: Music
        function onSourceFilterChanged() {
            filterReveal.jump(0);
            filterReveal.target = 1;
        }
    }

    // Optional test overrides for offscreen verification
    property var playlistsOverride: null
    property var albumsOverride: null
    property var artistsOverride: null
    property var spotifyLikedOverride: null
    property var ytmLikedOverride: null

    readonly property bool allowSp: Music.sourceFilter !== "ytmusic"
    readonly property bool allowYtm: Music.sourceFilter !== "spotify"

    readonly property var mergedPlaylists: {
        if (playlistsOverride !== null) return playlistsOverride;
        const out = [];
        if (allowSp && Spotify.playlists) {
            for (const p of Spotify.playlists) {
                out.push({
                    source: "spotify", kind: "playlist",
                    id: p.id || "", uri: p.uri || "",
                    title: p.name || "Untitled",
                    subtitle: (p.owner ? p.owner + " · " : "") + (p.tracks ? p.tracks + " songs" : "Playlist"),
                    cover: p.cover || ""
                });
            }
        }
        if (allowYtm && YtMusic.playlists) {
            for (const p of YtMusic.playlists) {
                if (p.id === "LM") continue; // shown in Liked Songs hero
                out.push({
                    source: "ytmusic", kind: "playlist",
                    id: p.id || "", uri: "",
                    title: p.title || "Untitled",
                    subtitle: p.subtitle || (p.count ? p.count + " songs" : "YT Music"),
                    cover: p.cover || ""
                });
            }
        }
        return out;
    }

    readonly property var mergedAlbums: {
        if (albumsOverride !== null) return albumsOverride;
        const out = [];
        const seen = {};
        if (allowSp && Spotify.albums) {
            for (const a of Spotify.albums) {
                const k = Music.entityKey(a.name);
                if (k) seen[k] = true;
                out.push({
                    source: "spotify", kind: "album",
                    id: a.id || "", uri: a.uri || "",
                    title: a.name || "Untitled",
                    subtitle: a.artist || a.year || "Album",
                    cover: a.cover || ""
                });
            }
        }
        if (allowYtm && YtMusic.albums) {
            for (const a of YtMusic.albums) {
                const k = Music.entityKey(a.title || a.name);
                if (k && seen[k]) continue;
                if (k) seen[k] = true;
                out.push({
                    source: "ytmusic", kind: "album",
                    id: a.id || "", uri: "",
                    title: a.title || "Untitled",
                    subtitle: a.subtitle || "Album",
                    cover: a.cover || ""
                });
            }
        }
        return out;
    }

    readonly property var mergedArtists: {
        if (artistsOverride !== null) return artistsOverride;
        const out = [];
        const seen = {};
        if (allowSp && Spotify.home && Spotify.home.topArtists) {
            for (const a of Spotify.home.topArtists) {
                const k = Music.entityKey(a.name);
                if (k) seen[k] = true;
                out.push({
                    source: "spotify", kind: "artist",
                    id: a.id || "", uri: a.uri || "",
                    title: a.name || "",
                    name: a.name || "",
                    subtitle: "Spotify",
                    cover: a.cover || ""
                });
            }
        }
        if (allowYtm && YtMusic.subscriptions) {
            for (const a of YtMusic.subscriptions) {
                const k = Music.entityKey(a.title || a.name);
                if (k && seen[k]) continue;
                if (k) seen[k] = true;
                out.push({
                    source: "ytmusic", kind: "artist",
                    id: a.id || "", uri: "",
                    title: a.title || a.name || "",
                    name: a.title || a.name || "",
                    subtitle: a.subtitle || "Subscribed",
                    cover: a.cover || ""
                });
            }
        }
        return out;
    }

    readonly property var spotifyLikedTracks: {
        if (spotifyLikedOverride !== null) return spotifyLikedOverride;
        if (!allowSp || !Spotify.liked) return [];
        const out = [];
        for (const t of Spotify.liked) {
            const nt = Music.normSpotifyTrack(t);
            if (nt) out.push(nt);
        }
        return out;
    }

    readonly property var ytmLikedTracks: {
        if (ytmLikedOverride !== null) return ytmLikedOverride;
        if (!allowYtm || !YtMusic.liked) return [];
        return YtMusic.liked;
    }

    // Spotify liked tracks first; append YTM-only liked tracks not already in Spotify
    readonly property var mergedLikedTracks: {
        const sp = spotifyLikedTracks;
        const yt = ytmLikedTracks;
        const ytOnly = yt.filter(t => !sp.some(s => Music.sameSong(s, t)));
        return sp.concat(ytOnly);
    }

    readonly property bool isLoading: (allowYtm && YtMusic.libraryLoading)
                                      && mergedPlaylists.length === 0
                                      && mergedAlbums.length === 0
                                      && mergedLikedTracks.length === 0

    function _submitCreate() {
        const name = newNameInput.text.trim();
        if (!name || creating) return;
        creating = true;
        if (createTarget === "ytmusic") {
            YtMusic.createPlaylist(name, "", [], res => {
                root.creating = false;
                if (res && !res.error) {
                    newNameInput.text = "";
                    root.createOpen = false;
                    Music.toast("Created YT Music playlist \"" + name + "\"", "", null, false);
                } else {
                    Music.toast("Couldn't create YT Music playlist", "", null, true);
                }
            });
        } else {
            Spotify.createPlaylist(name, [], () => {
                root.creating = false;
                newNameInput.text = "";
                root.createOpen = false;
                Music.toast("Created Spotify playlist \"" + name + "\"", "", null, false);
            }, () => {
                root.creating = false;
                Music.toast("Couldn't create Spotify playlist", "", null, true);
            });
        }
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: bodyCol.implicitHeight + 136
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: bodyCol
            width: scroll.width
            spacing: 24

            // ---- Top Filter Row: Connected Type Pills + New Playlist ----
            Item {
                width: parent.width
                height: 44

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Repeater {
                        model: [
                            { id: "all",       label: "All" },
                            { id: "playlists", label: "Playlists" },
                            { id: "albums",    label: "Albums" },
                            { id: "artists",   label: "Artists" },
                            { id: "liked",     label: "Liked" }
                        ]

                        delegate: Rectangle {
                            id: chip
                            required property var modelData
                            required property int index
                            readonly property bool selected: root.typeFilter === modelData.id
                            readonly property bool isFirst: index === 0
                            readonly property bool isLast: index === 4

                            SpringValue {
                                id: chipLeftRad
                                target: chip.selected || chip.isFirst ? 18 : 6
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.1
                            }
                            SpringValue {
                                id: chipRightRad
                                target: chip.selected || chip.isLast ? 18 : 6
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.1
                            }

                            height: 36
                            width: chipLbl.implicitWidth + 28
                            topLeftRadius: Math.max(0, chipLeftRad.value)
                            bottomLeftRadius: Math.max(0, chipLeftRad.value)
                            topRightRadius: Math.max(0, chipRightRad.value)
                            bottomRightRadius: Math.max(0, chipRightRad.value)
                            color: selected ? root.pal.secondary_container
                                 : chipMouse.containsMouse ? root.pal.surface_container_highest
                                 : root.pal.surface_container_high
                            ColorFade on color {}

                            StyledText {
                                id: chipLbl
                                anchors.centerIn: parent
                                text: chip.modelData.label
                                role: "labelLarge"
                                emphasized: chip.selected
                                color: chip.selected ? root.pal.on_secondary_container : root.pal.on_surface_variant
                            }

                            MouseArea {
                                id: chipMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.typeFilter = chip.modelData.id
                            }
                        }
                    }
                }

                // + New playlist tonal pill button
                Rectangle {
                    id: newPlBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 38
                    width: newPlRow.implicitWidth + 26
                    radius: height / 2
                    color: root.createOpen ? root.pal.primary
                         : newPlMouse.containsMouse ? root.pal.primary_container
                         : root.pal.surface_container_high
                    ColorFade on color {}

                    Row {
                        id: newPlRow
                        anchors.centerIn: parent
                        spacing: 6

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: root.createOpen ? "close" : "add"
                            size: 18
                            color: root.createOpen ? root.pal.on_primary : root.pal.on_surface
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.createOpen ? "Cancel" : "New playlist"
                            role: "labelLarge"
                            emphasized: true
                            color: root.createOpen ? root.pal.on_primary : root.pal.on_surface
                        }
                    }

                    MouseArea {
                        id: newPlMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.createOpen = !root.createOpen;
                            if (root.createOpen) newNameInput.forceActiveFocus();
                        }
                    }
                }
            }

            // ---- Inline Expressive New Playlist Bar (smooth Collapse) ----
            Collapse {
                open: root.createOpen
                width: parent.width

                Rectangle {
                    width: parent.width
                    implicitHeight: 64
                    height: implicitHeight
                    radius: Motion.shapeExtraLarge
                    color: root.pal.surface_container_high

                Row {
                    anchors {
                        fill: parent
                        leftMargin: 16
                        rightMargin: 14
                    }
                    spacing: 12

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "playlist_add"
                        size: 22
                        color: root.pal.primary
                    }

                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        height: 40
                        width: Math.max(160, parent.width - 340)

                        TextInput {
                            id: newNameInput
                            anchors.fill: parent
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: Typography.family
                            font.pixelSize: 15
                            font.weight: Font.Medium
                            color: root.pal.on_surface
                            selectionColor: root.pal.primary_container
                            selectedTextColor: root.pal.on_primary_container
                            clip: true
                            onAccepted: root._submitCreate()

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !newNameInput.text && !newNameInput.inputMethodComposing && !newNameInput.preeditText
                                text: "Playlist title..."
                                role: "bodyLarge"
                                color: root.pal.on_surface_variant
                            }
                        }
                    }

                    // Target service toggle (Spotify / YT Music)
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Repeater {
                            model: [
                                { id: "spotify", label: "Spotify" },
                                { id: "ytmusic", label: "YT Music" }
                            ]
                            delegate: Rectangle {
                                id: tgtPill
                                required property var modelData
                                required property int index
                                readonly property bool sel: root.createTarget === modelData.id
                                height: 34
                                width: tgtLbl.implicitWidth + 20
                                topLeftRadius: index === 0 ? 17 : 6
                                bottomLeftRadius: index === 0 ? 17 : 6
                                topRightRadius: index === 1 ? 17 : 6
                                bottomRightRadius: index === 1 ? 17 : 6
                                color: sel ? (modelData.id === "ytmusic" ? root.pal.tertiary_container : root.pal.secondary_container)
                                     : root.pal.surface_container_highest

                                StyledText {
                                    id: tgtLbl
                                    anchors.centerIn: parent
                                    text: tgtPill.modelData.label
                                    role: "labelMedium"
                                    emphasized: tgtPill.sel
                                    color: tgtPill.sel
                                           ? (tgtPill.modelData.id === "ytmusic" ? root.pal.on_tertiary_container : root.pal.on_secondary_container)
                                           : root.pal.on_surface_variant
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.createTarget = tgtPill.modelData.id
                                }
                            }
                        }
                    }

                    // Create filled pill
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        height: 38
                        width: 88
                        radius: height / 2
                        color: newNameInput.text.trim().length > 0 && !root.creating
                               ? root.pal.primary
                               : root.pal.surface_container_highest

                        StyledText {
                            anchors.centerIn: parent
                            text: root.creating ? "..." : "Create"
                            role: "labelLarge"
                            emphasized: true
                            color: newNameInput.text.trim().length > 0 && !root.creating
                                   ? root.pal.on_primary
                                   : root.pal.on_surface_variant
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: newNameInput.text.trim().length > 0 && !root.creating
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root._submitCreate()
                        }
                    }
                }
                }
            }

            // ---- Loading Indicator ----
            Item {
                visible: root.isLoading
                width: parent.width
                height: 180
                LoadingIndicator {
                    anchors.centerIn: parent
                    running: root.isLoading
                    contained: true
                    containerColor: root.pal.primary_container
                    color: root.pal.on_primary_container
                }
            }

            // ---- Filterable Library Sections (smooth 100 Hz rise+fade on filter switch) ----
            Column {
                id: librarySections
                width: parent.width
                spacing: 24
                opacity: Math.max(0, Math.min(1, filterReveal.value))
                transform: Translate { y: (1 - Math.max(0, Math.min(1, filterReveal.value))) * 10 }

            // ---- Liked Songs Hero Duo (visible on All & Liked) ----
            Row {
                visible: !root.isLoading && (root.typeFilter === "all" || root.typeFilter === "liked")
                         && (root.allowSp || root.allowYtm)
                width: parent.width
                spacing: 14

                readonly property real cardW: (root.allowSp && root.allowYtm) ? Math.floor((width - 14) / 2) : width

                // Spotify Liked Songs Hero
                Rectangle {
                    id: spLikedHero
                    visible: root.allowSp
                    width: parent.cardW
                    height: 112
                    radius: Motion.shapeExtraLarge
                    color: spHeroMouse.containsMouse ? Qt.lighter(root.pal.primary_container, 1.06) : root.pal.primary_container
                    ColorFade on color {}

                    MouseArea {
                        id: spHeroMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.typeFilter = "liked"
                    }

                    Row {
                        anchors {
                            fill: parent
                            leftMargin: 20
                            rightMargin: 20
                        }
                        spacing: 16

                        ShapeIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 62
                            height: 62
                            shape: spHeroMouse.containsMouse ? "heart" : "circle"
                            color: root.pal.primary
                            icon: "favorite"
                            iconSize: 28
                            iconColor: root.pal.on_primary
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(80, parent.width - 62 - 48 - 32)
                            spacing: 4

                            StyledText {
                                width: parent.width
                                text: "Spotify Liked"
                                role: "titleLarge"
                                preset: "editorial"
                                active: spHeroMouse.containsMouse
                                elide: Text.ElideRight
                                color: root.pal.on_primary_container
                            }
                            StyledText {
                                width: parent.width
                                text: root.spotifyLikedTracks.length > 0
                                      ? (root.spotifyLikedTracks.length + " saved songs")
                                      : "Your liked tracks"
                                role: "bodyMedium"
                                elide: Text.ElideRight
                                color: Qt.alpha(root.pal.on_primary_container, 0.8)
                            }
                        }

                        IconButton {
                            id: spLikedPlay
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "play_arrow"
                            iconFilled: true
                            size: "m"
                            style: "filled"
                            color: root.pal.primary
                            contentColor: root.pal.on_primary
                            enabled: root.spotifyLikedTracks.length > 0
                            onClicked: Music.playTrack(root.spotifyLikedTracks[0], root.spotifyLikedTracks, 0)

                            Tooltip {
                                text: "Play Spotify Liked"
                                hovered: spLikedPlay.hovered
                            }
                        }
                    }
                }

                // YT Music Liked Songs Hero
                Rectangle {
                    id: ytmLikedHero
                    visible: root.allowYtm
                    width: parent.cardW
                    height: 112
                    radius: Motion.shapeExtraLarge
                    color: ytHeroMouse.containsMouse ? Qt.lighter(root.pal.tertiary_container, 1.06) : root.pal.tertiary_container
                    ColorFade on color {}

                    MouseArea {
                        id: ytHeroMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Music.openDetail({
                            source: "ytmusic", kind: "playlist", id: "LM",
                            title: "YT Music Liked", subtitle: "Your liked songs"
                        })
                    }

                    Row {
                        anchors {
                            fill: parent
                            leftMargin: 20
                            rightMargin: 20
                        }
                        spacing: 16

                        ShapeIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 62
                            height: 62
                            shape: ytHeroMouse.containsMouse ? "heart" : "circle"
                            color: root.pal.tertiary
                            icon: "favorite"
                            iconSize: 28
                            iconColor: root.pal.on_tertiary
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(80, parent.width - 62 - 48 - 32)
                            spacing: 4

                            StyledText {
                                width: parent.width
                                text: "YT Music Liked"
                                role: "titleLarge"
                                preset: "editorial"
                                active: ytHeroMouse.containsMouse
                                elide: Text.ElideRight
                                color: root.pal.on_tertiary_container
                            }
                            StyledText {
                                width: parent.width
                                text: root.ytmLikedTracks.length > 0
                                      ? (root.ytmLikedTracks.length + " saved songs")
                                      : "Open liked playlist"
                                role: "bodyMedium"
                                elide: Text.ElideRight
                                color: Qt.alpha(root.pal.on_tertiary_container, 0.8)
                            }
                        }

                        IconButton {
                            id: ytmLikedPlay
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "play_arrow"
                            iconFilled: true
                            size: "m"
                            style: "filled"
                            color: root.pal.tertiary
                            contentColor: root.pal.on_tertiary
                            enabled: root.ytmLikedTracks.length > 0
                            onClicked: Music.playTrack(root.ytmLikedTracks[0], root.ytmLikedTracks, 0)

                            Tooltip {
                                text: "Play YT Music Liked"
                                hovered: ytmLikedPlay.hovered
                            }
                        }
                    }
                }
            }

            // ---- Inline Liked Songs Connected List (when typeFilter === "liked") ----
            Column {
                id: likedSection
                visible: !root.isLoading && root.typeFilter === "liked"
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Liked Songs · " + root.mergedLikedTracks.length
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                // Rows are all 64 px + 2 px gap, so only those near the viewport are built
                Column {
                    id: likedList
                    readonly property int rowStep: 66
                    readonly property real listTop: librarySections.y + likedSection.y + y
                    readonly property int first: Math.floor((scroll.contentY - listTop) / rowStep) - 6
                    readonly property int last: Math.ceil((scroll.contentY + scroll.height - listTop) / rowStep) + 6
                    width: parent.width
                    spacing: 2

                    Repeater {
                        model: root.mergedLikedTracks
                        delegate: Loader {
                            id: rowSlot
                            required property var modelData
                            required property int index
                            width: likedList.width
                            height: 64
                            active: index >= likedList.first && index <= likedList.last
                            sourceComponent: Component {
                                MusicTrackRow {
                                    pal: root.pal
                                    track: rowSlot.modelData
                                    trackIndex: rowSlot.index
                                    showIndex: true
                                    showSource: true
                                    isFirst: rowSlot.index === 0
                                    isLast: rowSlot.index === root.mergedLikedTracks.length - 1
                                    isPlayingTrack: !!(Music.currentTrack
                                                       && ((rowSlot.modelData.uri && Music.currentTrack.uri === rowSlot.modelData.uri)
                                                           || (rowSlot.modelData.videoId && Music.currentTrack.videoId === rowSlot.modelData.videoId)))
                                    onActivated: t => Music.playTrack(t, root.mergedLikedTracks, rowSlot.index)
                                    onMoreRequested: (t, a) => root.trackMenuRequested(t, a)
                                }
                            }
                        }
                    }
                }
            }

            // ---- Playlists Grid ----
            Column {
                visible: !root.isLoading && (root.typeFilter === "all" || root.typeFilter === "playlists")
                         && root.mergedPlaylists.length > 0
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Playlists · " + root.mergedPlaylists.length
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                Flow {
                    width: parent.width
                    spacing: 14

                    Repeater {
                        model: root.typeFilter === "all" ? root.mergedPlaylists.slice(0, 12) : root.mergedPlaylists
                        delegate: MusicCard {
                            required property var modelData
                            pal: root.pal
                            variant: "standard"
                            item: modelData
                            restColor: root.pal.surface_container_high
                            hoverColor: root.pal.surface_container_highest
                            width: 172
                            onClicked: Music.openDetail(modelData)
                            onQuickPlay: {
                                if (modelData.source === "spotify" && modelData.uri)
                                    Spotify.playContext(modelData.uri, 0, null);
                                else
                                    Music.openDetail(modelData);
                            }
                        }
                    }
                }
            }

            // ---- Saved Albums Grid ----
            Column {
                visible: !root.isLoading && (root.typeFilter === "all" || root.typeFilter === "albums")
                         && root.mergedAlbums.length > 0
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Albums · " + root.mergedAlbums.length
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                Flow {
                    width: parent.width
                    spacing: 14

                    Repeater {
                        model: root.typeFilter === "all" ? root.mergedAlbums.slice(0, 12) : root.mergedAlbums
                        delegate: MusicCard {
                            required property var modelData
                            pal: root.pal
                            variant: "standard"
                            item: modelData
                            restColor: root.pal.surface_container_high
                            hoverColor: root.pal.surface_container_highest
                            width: 172
                            onClicked: Music.openDetail(modelData)
                            onQuickPlay: {
                                if (modelData.source === "spotify" && modelData.uri)
                                    Spotify.playContext(modelData.uri, 0, null);
                                else
                                    Music.openDetail(modelData);
                            }
                        }
                    }
                }
            }

            // ---- Artists Grid ----
            Column {
                visible: !root.isLoading && (root.typeFilter === "all" || root.typeFilter === "artists")
                         && root.mergedArtists.length > 0
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Artists · " + root.mergedArtists.length
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                Flow {
                    width: parent.width
                    spacing: 16

                    Repeater {
                        model: root.typeFilter === "all" ? root.mergedArtists.slice(0, 12) : root.mergedArtists
                        delegate: MusicCard {
                            required property var modelData
                            pal: root.pal
                            variant: "artist"
                            item: modelData
                            width: 156
                            onClicked: Music.openArtist(modelData)
                            onQuickPlay: Music.openArtist(modelData)
                        }
                    }
                }
            }
            }
        }
    }
}
