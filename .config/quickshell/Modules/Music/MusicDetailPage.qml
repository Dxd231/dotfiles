pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs
import qs.Components
import qs.Services

// Phase U6: Full-width Editorial Detail Page for Playlists, Albums, and Artist pages.
// Supports both Spotify and YouTube Music, inline Ctrl+F track filtering,
// Play All / Shuffle / Radio / Follow-Subscribe actions, and connected MusicTrackRow lists.
Item {
    id: root

    required property QtObject pal
    signal trackMenuRequested(var track, Item anchorItem)

    // Optional overrides for offscreen verification
    property var detailOverride: null
    property var artistOverride: null

    readonly property bool isArtistMode: artistOverride !== null || Music.artistItem !== null
    readonly property var metaItem: isArtistMode ? (artistOverride || Music.artistItem) : (detailOverride || Music.detailItem)
    readonly property bool isYtm: metaItem && metaItem.source === "ytmusic"

    // Normalized detail payload
    readonly property var detailData: {
        if (detailOverride !== null) return detailOverride;
        if (!Music.detailItem) return null;
        if (Music.detailItem.source === "ytmusic") {
            const d = YtMusic.detail;
            return {
                loading: YtMusic.detailLoading,
                busy: false,
                hasMore: false,
                title: (d && (d.name || d.title)) || Music.detailItem.name || Music.detailItem.title || "Playlist",
                subtitle: (d && (d.author || d.subtitle)) || Music.detailItem.sub || Music.detailItem.subtitle || "",
                cover: (d && (d.cover || d.coverUrl)) || Music.detailItem.cover || Music.detailItem.coverUrl || "",
                kind: (d && d.kind) || Music.detailItem.kind || "playlist",
                tracks: (d && d.tracks) ? d.tracks : []
            };
        } else {
            const d = Spotify.detail;
            const raw = (d && d.items) ? d.items : [];
            const tracks = [];
            for (const t of raw) {
                const nt = Music.normSpotifyTrack(t);
                if (nt) tracks.push(nt);
            }
            return {
                loading: !!(d && d.loading),
                busy: !!(d && d.busy),
                hasMore: !!(d && d.kind === "playlist" && d.next > 0 && d.next < d.total),
                title: Music.detailItem.title || Music.detailItem.name || "Playlist",
                subtitle: Music.detailItem.subtitle || "",
                cover: Music.detailItem.cover || "",
                kind: Music.detailItem.kind || "playlist",
                tracks: tracks
            };
        }
    }

    // Normalized artist payload
    readonly property var artistData: {
        if (artistOverride !== null) return artistOverride;
        if (!Music.artistItem) return null;
        if (Music.artistItem.source === "ytmusic") {
            const a = YtMusic.artist;
            return {
                loading: YtMusic.artistLoading,
                id: (a && a.id) || Music.artistItem.id || "",
                uri: "",
                name: (a && a.name) || Music.artistItem.name || Music.artistItem.title || "Artist",
                cover: (a && (a.cover || a.coverUrl)) || Music.artistItem.cover || Music.artistItem.coverUrl || "",
                subtitle: (a && a.subscribers) ? (a.subscribers + " subscribers") : "YT Music Artist",
                subscribed: !!(a && a.subscribed),
                popular: (a && a.popular) ? a.popular : [],
                albums: (a && a.albums) ? a.albums : [],
                singles: (a && a.singles) ? a.singles : [],
                related: (a && a.related) ? a.related : []
            };
        } else {
            const a = Spotify.artist;
            const pop = [];
            if (a && a.popular) {
                for (const t of a.popular) {
                    const nt = Music.normSpotifyTrack(t);
                    if (nt) pop.push(nt);
                }
            }
            const normCard = (list, kind) => {
                const res = [];
                for (const x of (list || [])) {
                    res.push({
                        source: "spotify", kind: kind,
                        id: x.id || "", uri: x.uri || "",
                        title: x.name || x.title || "",
                        subtitle: x.year || x.releaseDate || kind,
                        cover: x.cover || ""
                    });
                }
                return res;
            };
            const auri = (a && a.uri) || Music.artistItem.uri || ("spotify:artist:" + (Music.artistItem.id || ""));
            return {
                loading: !!(a && a.loading && pop.length === 0),
                id: (a && a.id) || Music.artistItem.id || "",
                uri: auri,
                name: (a && a.name) || Music.artistItem.name || Music.artistItem.title || "Artist",
                cover: (a && a.cover) || Music.artistItem.cover || "",
                subtitle: (a && a.genres && a.genres.length > 0) ? a.genres.slice(0, 3).join(" · ") : "Spotify Artist",
                subscribed: !!(Spotify.followedSet && Spotify.followedSet[auri]),
                popular: pop,
                albums: normCard(a ? a.albums : [], "album"),
                singles: normCard(a ? a.singles : [], "album"),
                related: []
            };
        }
    }

    property string filterText: ""
    property bool playMenuOpen: false

    readonly property var filteredTracks: {
        const list = isArtistMode
                     ? (artistData ? artistData.popular : [])
                     : (detailData ? detailData.tracks : []);
        const q = filterText.trim().toLowerCase();
        if (!q) return list;
        return list.filter(t =>
            (t.title && t.title.toLowerCase().indexOf(q) >= 0) ||
            (t.artist && t.artist.toLowerCase().indexOf(q) >= 0) ||
            (t.album && t.album.toLowerCase().indexOf(q) >= 0)
        );
    }

    function focusFilter() {
        filterInput.forceActiveFocus();
    }

    // a whole Spotify playlist / album in its own order: Spotify can play it as the real context
    function spotifyContext() {
        if (isArtistMode || isYtm || filterText.trim() || !Music.detailItem || detailOverride !== null)
            return null;
        const d = Spotify.detail;
        const it = Music.detailItem;
        if (!d || !d.uri || d.uri !== (it.uri || ("spotify:" + (it.kind || "playlist") + ":" + it.id)))
            return null;
        return { uri: d.uri, more: d.total > (d.items || []).length };
    }

    function playAll(shuffled) {
        const list = filteredTracks;
        if (!list || list.length === 0) return;
        // Shuffle turns the queue's shuffle on, so it can be turned off again to the list's order
        const at = shuffled ? Math.floor(Math.random() * list.length) : 0;
        Music.playTrack(list[at], list, at, !!shuffled, spotifyContext());
    }

    function playAllNext() {
        const list = filteredTracks;
        if (!list || list.length === 0) return;
        const count = Math.min(list.length, 50);
        for (let i = count - 1; i >= 0; i--)
            Music.playNext(list[i]);
        Music.toast("Playing " + count + (count === 1 ? " track next" : " tracks next"), "", null, false);
    }

    function addAllToQueue() {
        const list = filteredTracks;
        if (!list || list.length === 0) return;
        const count = Math.min(list.length, 50);
        for (let i = 0; i < count; i++)
            Music.enqueue(list[i]);
        Music.toast("Added " + count + (count === 1 ? " track to queue" : " tracks to queue"), "", null, false);
    }

    // Reset filter and menu whenever opened item changes
    onMetaItemChanged: {
        filterText = "";
        playMenuOpen = false;
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: pageCol.implicitHeight + 136
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: pageCol
            width: scroll.width
            spacing: 22

            // ---- Top Nav Bar: Back Pill + Inline Filter Pill ----
            Item {
                width: parent.width
                height: 44

                IconButton {
                    id: backBtn
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    size: "s"
                    style: "tonal"
                    icon: "arrow_back"
                    color: root.pal.surface_container_high
                    contentColor: root.pal.on_surface
                    onClicked: Music.closeDetail()
                    Tooltip { text: "Back"; keys: "Esc"; below: true }
                }

                // Inline Track Filter Pill (Ctrl+F)
                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(280, Math.max(180, parent.width * 0.3))
                    height: 38
                    radius: height / 2
                    color: root.pal.surface_container_high

                    Row {
                        anchors {
                            fill: parent
                            leftMargin: 12
                            rightMargin: 8
                        }
                        spacing: 8

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "search"
                            size: 18
                            color: root.pal.on_surface_variant
                        }

                        TextInput {
                            id: filterInput
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 52
                            text: root.filterText
                            onTextEdited: root.filterText = text
                            font.family: Typography.family
                            font.pixelSize: 13
                            color: root.pal.on_surface
                            selectionColor: root.pal.primary_container
                            selectedTextColor: root.pal.on_primary_container
                            clip: true

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !filterInput.text && !filterInput.inputMethodComposing && !filterInput.preeditText
                                text: "Filter tracks..."
                                role: "bodySmall"
                                color: root.pal.on_surface_variant
                            }
                        }

                        SpringValue {
                            id: clearFilterT
                            target: root.filterText.length > 0 ? 1.0 : 0.0
                            stiffness: 620
                            ratio: 0.78
                            epsilon: 0.005
                            Component.onCompleted: value = target
                        }
                        IconButton {
                            id: clearFilterBtn
                            anchors.verticalCenter: parent.verticalCenter
                            opacity: clearFilterT.value
                            scale: 0.75 + clearFilterT.value * 0.25
                            visible: clearFilterT.value > 0.01
                            enabled: root.filterText.length > 0
                            icon: "close"
                            size: "xs"
                            style: "standard"
                            contentColor: root.pal.on_surface_variant
                            onClicked: root.filterText = ""

                            Tooltip {
                                text: "Clear filter"
                                hovered: clearFilterBtn.hovered
                            }
                        }
                    }
                }
            }

            // ---- Editorial Hero Card ----
            Rectangle {
                width: parent.width
                height: Math.max(236, heroMetaCol.implicitHeight + 44)
                radius: Motion.shapeExtraLarge
                color: root.pal.surface_container_high

                Row {
                    anchors {
                        fill: parent
                        margins: 22
                    }
                    spacing: 24

                    // Cover / Artist Portrait
                    Item {
                        width: 180
                        height: 180
                        anchors.verticalCenter: parent.verticalCenter

                        // Artist circular portrait (morphs to cookie9 on hover)
                        ShapeMask {
                            visible: root.isArtistMode
                            anchors.fill: parent
                            source: root.artistData ? root.artistData.cover : ""
                            shape: "circle"
                            activeShape: "cookie9"
                            active: heroArtMouse.containsMouse
                            placeholder: root.pal.surface_container_highest
                        }

                        // Playlist / Album rounded square cover
                        Item {
                            visible: !root.isArtistMode
                            anchors.fill: parent

                            Rectangle {
                                anchors.fill: parent
                                radius: Motion.shapeLarge
                                color: root.pal.surface_container_highest
                                Icon {
                                    anchors.centerIn: parent
                                    name: "album"
                                    size: 48
                                    color: root.pal.on_surface_variant
                                    visible: detailCoverImg.status !== Image.Ready
                                }
                            }

                            Item {
                                anchors.fill: parent
                                layer.enabled: true
                                layer.samples: 4
                                layer.effect: MultiEffect {
                                    maskEnabled: true
                                    maskSource: detailCoverMask
                                    maskThresholdMin: 0.5
                                    maskSpreadAtMin: 1.0
                                }
                                Image {
                                    id: detailCoverImg
                                    anchors.fill: parent
                                    source: root.detailData ? root.detailData.cover : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    mipmap: true
                                }
                            }
                            Rectangle {
                                id: detailCoverMask
                                anchors.fill: parent
                                radius: Motion.shapeLarge
                                visible: false
                                layer.enabled: true
                            }
                        }

                        MouseArea {
                            id: heroArtMouse
                            anchors.fill: parent
                            hoverEnabled: true
                        }
                    }

                    // Metadata & Action Buttons
                    Column {
                        id: heroMetaCol
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(160, parent.width - 180 - 24)
                        spacing: 8

                        StyledText {
                            text: (root.isArtistMode
                                   ? "ARTIST"
                                   : ((root.detailData ? root.detailData.kind : "playlist").toUpperCase()))
                                  + " · " + (root.isYtm ? "YOUTUBE MUSIC" : "SPOTIFY")
                            preset: "eyebrow"
                            color: root.pal.primary
                        }

                        StyledText {
                            width: parent.width
                            text: root.isArtistMode
                                  ? (root.artistData ? root.artistData.name : "")
                                  : (root.detailData ? root.detailData.title : "")
                            role: "displaySmall"
                            preset: "cinematic"
                            elide: Text.ElideRight
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            color: root.pal.on_surface
                        }

                        StyledText {
                            width: parent.width
                            text: {
                                if (root.isArtistMode)
                                    return root.artistData ? root.artistData.subtitle : "";
                                const sub = root.detailData ? root.detailData.subtitle : "";
                                const n = root.detailData ? root.detailData.tracks.length : 0;
                                return (sub ? sub + " · " : "") + (n > 0 ? n + " songs" : "");
                            }
                            role: "bodyMedium"
                            elide: Text.ElideRight
                            color: root.pal.on_surface_variant
                        }

                        // Action Row: Primary SplitButton + Tonal Shuffle IconButton + Artist Follow
                        Row {
                            spacing: 12
                            topPadding: 6

                            SplitButton {
                                id: playSplit
                                anchors.verticalCenter: parent.verticalCenter
                                size: "m"
                                style: "filled"
                                icon: "play_arrow"
                                iconFilled: true
                                text: "Play"
                                enabled: root.filteredTracks.length > 0
                                checked: root.playMenuOpen
                                color: enabled ? root.pal.primary : root.pal.surface_container_highest
                                contentColor: enabled ? root.pal.on_primary : root.pal.on_surface_variant
                                trailingTip: "More playback options"
                                onClicked: {
                                    root.playMenuOpen = false;
                                    root.playAll(false);
                                }
                                onTrailingClicked: root.playMenuOpen = !root.playMenuOpen
                            }

                            IconButton {
                                id: shufBtn
                                anchors.verticalCenter: parent.verticalCenter
                                size: "m"
                                style: "tonal"
                                icon: "shuffle"
                                enabled: root.filteredTracks.length > 0
                                color: enabled ? root.pal.secondary_container : root.pal.surface_container_highest
                                contentColor: enabled ? root.pal.on_secondary_container : root.pal.on_surface_variant
                                onClicked: {
                                    root.playMenuOpen = false;
                                    root.playAll(true);
                                }

                                Tooltip {
                                    text: "Shuffle play"
                                    hovered: shufBtn.hovered
                                }
                            }

                            // Artist Follow / Subscribe Pill (springing corner morph on toggle)
                            Rectangle {
                                id: followBtn
                                visible: root.isArtistMode && root.artistData !== null
                                anchors.verticalCenter: parent.verticalCenter
                                height: 56
                                width: subRow.implicitWidth + 32
                                readonly property bool isSub: !!(root.artistData && root.artistData.subscribed)
                                SpringValue {
                                    id: followRad
                                    target: followBtn.isSub ? Motion.shapeMedium : followBtn.height / 2
                                    stiffness: 800
                                    ratio: 0.6
                                    epsilon: 0.1
                                }
                                radius: Math.max(0, followRad.value)
                                color: isSub
                                       ? (followMouse.containsMouse ? Qt.lighter(root.pal.tertiary_container, 1.06) : root.pal.tertiary_container)
                                       : (followMouse.containsMouse ? root.pal.surface_container_highest : root.pal.surface_container)
                                ColorFade on color {}

                                Row {
                                    id: subRow
                                    anchors.centerIn: parent
                                    spacing: 8
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: followBtn.isSub ? "check" : "person_add"
                                        size: 20
                                        color: followBtn.isSub ? root.pal.on_tertiary_container : root.pal.on_surface
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.isYtm
                                              ? (followBtn.isSub ? "Subscribed" : "Subscribe")
                                              : (followBtn.isSub ? "Following" : "Follow")
                                        role: "labelLarge"
                                        emphasized: true
                                        color: followBtn.isSub ? root.pal.on_tertiary_container : root.pal.on_surface
                                    }
                                }

                                MouseArea {
                                    id: followMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!root.artistData) return;
                                        const next = !root.artistData.subscribed;
                                        if (root.isYtm) {
                                            YtMusic.setSubscribed(root.artistData.id, next);
                                        } else if (root.artistData.uri) {
                                            Spotify.setFollowed(root.artistData.uri, next);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- Loading State ----
            Item {
                id: detailLoadBox
                readonly property bool showLoad: root.isArtistMode
                                                 ? !!(root.artistData && root.artistData.loading)
                                                 : !!(root.detailData && root.detailData.loading)
                opacity: showLoad ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }
                width: parent.width
                height: showLoad ? 160 : 0
                clip: true

                LoadingIndicator {
                    anchors.centerIn: parent
                    running: detailLoadBox.showLoad
                    contained: true
                    containerColor: root.pal.primary_container
                    color: root.pal.on_primary_container
                }
            }

            // ---- Connected Track List (Playlist/Album tracks OR Artist Popular tracks) ----
            Column {
                id: trackSection
                visible: root.filteredTracks.length > 0
                width: parent.width
                spacing: 12

                StyledText {
                    text: root.isArtistMode
                          ? "Popular"
                          : (root.filterText.trim()
                             ? ("Matching Tracks · " + root.filteredTracks.length)
                             : ("Tracks · " + root.filteredTracks.length))
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                // Rows are all 64 px + 2 px gap, so only those near the viewport are built: a long
                // playlist keeps a placeholder per song instead of a full row (layer, mask, cover).
                Column {
                    id: trackList
                    readonly property int rowStep: 66
                    readonly property real listTop: trackSection.y + y
                    readonly property int first: Math.floor((scroll.contentY - listTop) / rowStep) - 6
                    readonly property int last: Math.ceil((scroll.contentY + scroll.height - listTop) / rowStep) + 6
                    width: parent.width
                    spacing: 2

                    Repeater {
                        model: root.filteredTracks
                        delegate: Loader {
                            id: rowSlot
                            required property var modelData
                            required property int index
                            width: trackList.width
                            height: 64
                            active: index >= trackList.first && index <= trackList.last
                            sourceComponent: Component {
                                MusicTrackRow {
                                    pal: root.pal
                                    track: rowSlot.modelData
                                    trackIndex: rowSlot.index
                                    showIndex: true
                                    showSource: false
                                    isFirst: rowSlot.index === 0
                                    isLast: rowSlot.index === root.filteredTracks.length - 1
                                    isPlayingTrack: !!(Music.currentTrack
                                                       && ((rowSlot.modelData.uri && Music.currentTrack.uri === rowSlot.modelData.uri)
                                                           || (rowSlot.modelData.videoId && Music.currentTrack.videoId === rowSlot.modelData.videoId)))
                                    onActivated: t => Music.playTrack(t, root.filteredTracks, rowSlot.index, false, root.spotifyContext())
                                    onMoreRequested: (t, a) => root.trackMenuRequested(t, a)
                                }
                            }
                        }
                    }
                }

                // Spotify Playlist Load More Pill
                Rectangle {
                    visible: !root.isArtistMode && root.detailData !== null && root.detailData.hasMore
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 38
                    width: 140
                    radius: height / 2
                    color: root.pal.surface_container_high

                    StyledText {
                        anchors.centerIn: parent
                        text: root.detailData && root.detailData.busy ? "Loading..." : "Load more"
                        role: "labelLarge"
                        emphasized: true
                        color: root.pal.on_surface
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: !(root.detailData && root.detailData.busy)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Spotify.loadDetailMore()
                    }
                }
            }

            // ---- Artist Albums Shelf ----
            Column {
                visible: root.isArtistMode && root.artistData && root.artistData.albums.length > 0
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Albums"
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                Flickable {
                    width: parent.width
                    height: 242
                    contentWidth: albumsRow.implicitWidth
                    contentHeight: height
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Row {
                        id: albumsRow
                        spacing: 14
                        Repeater {
                            model: root.artistData ? root.artistData.albums : []
                            delegate: MusicCard {
                                required property var modelData
                                pal: root.pal
                                variant: "standard"
                                item: modelData
                                restColor: root.pal.surface_container_high
                                hoverColor: root.pal.surface_container_highest
                                width: 172
                                onClicked: Music.openDetail(modelData)
                                onQuickPlay: Music.openDetail(modelData)
                            }
                        }
                    }
                }
            }

            // ---- Artist Singles & EPs Shelf ----
            Column {
                visible: root.isArtistMode && root.artistData && root.artistData.singles.length > 0
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Singles & EPs"
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                Flickable {
                    width: parent.width
                    height: 242
                    contentWidth: singlesRow.implicitWidth
                    contentHeight: height
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Row {
                        id: singlesRow
                        spacing: 14
                        Repeater {
                            model: root.artistData ? root.artistData.singles : []
                            delegate: MusicCard {
                                required property var modelData
                                pal: root.pal
                                variant: "standard"
                                item: modelData
                                restColor: root.pal.surface_container_high
                                hoverColor: root.pal.surface_container_highest
                                width: 172
                                onClicked: Music.openDetail(modelData)
                                onQuickPlay: Music.openDetail(modelData)
                            }
                        }
                    }
                }
            }

            // ---- Artist Related Artists Shelf ----
            Column {
                visible: root.isArtistMode && root.artistData && root.artistData.related.length > 0
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Fans Also Like"
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                Flickable {
                    width: parent.width
                    height: 214
                    contentWidth: relatedRow.implicitWidth
                    contentHeight: height
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Row {
                        id: relatedRow
                        spacing: 16
                        Repeater {
                            model: root.artistData ? root.artistData.related : []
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

    // ---- SplitButton Dropdown Menu (M3E MenuGroup) ----
    Item {
        id: splitMenuLayer
        anchors.fill: parent
        z: 30

        SpringValue {
            id: menuOpenT
            target: root.playMenuOpen ? 1 : 0
            stiffness: 650
            ratio: 0.78
            epsilon: 0.005
        }
        readonly property real t: Math.max(0, Math.min(1, menuOpenT.value))
        visible: t > 0.01

        // Click-away dismiss scrim
        MouseArea {
            anchors.fill: parent
            enabled: root.playMenuOpen
            onClicked: root.playMenuOpen = false
        }

        MenuGroup {
            id: playMenu
            position: "only"
            containerColor: root.pal.surface_container_highest
            width: 224
            readonly property point anchorPt: {
                // Re-evaluate when playMenuOpen toggles or scroll moves
                const _open = root.playMenuOpen;
                const _sy = scroll.contentY;
                return playSplit.mapToItem(splitMenuLayer, 0, playSplit.height + 6);
            }
            x: Math.max(12, Math.min(splitMenuLayer.width - width - 12, anchorPt.x))
            y: Math.max(12, Math.min(splitMenuLayer.height - height - 12, anchorPt.y)) + (1 - splitMenuLayer.t) * -8
            opacity: splitMenuLayer.t
            scale: 0.92 + 0.08 * splitMenuLayer.t
            transformOrigin: Item.TopLeft

            MenuItem {
                width: parent.width
                grouped: true
                position: "first"
                icon: "shuffle"
                text: "Shuffle play"
                contentColor: root.pal.on_surface
                iconColor: root.pal.on_surface_variant
                onClicked: {
                    root.playMenuOpen = false;
                    root.playAll(true);
                }
            }
            MenuItem {
                width: parent.width
                grouped: true
                position: "middle"
                icon: "radio"
                text: "Start radio"
                contentColor: root.pal.on_surface
                iconColor: root.pal.on_surface_variant
                onClicked: {
                    root.playMenuOpen = false;
                    if (root.filteredTracks.length > 0)
                        Music.startRadio(root.filteredTracks[0]);
                }
            }
            MenuItem {
                width: parent.width
                grouped: true
                position: "middle"
                icon: "queue_play_next"
                text: "Play next"
                contentColor: root.pal.on_surface
                iconColor: root.pal.on_surface_variant
                onClicked: {
                    root.playMenuOpen = false;
                    root.playAllNext();
                }
            }
            MenuItem {
                width: parent.width
                grouped: true
                position: "last"
                icon: "add_to_queue"
                text: "Add all to queue"
                contentColor: root.pal.on_surface
                iconColor: root.pal.on_surface_variant
                onClicked: {
                    root.playMenuOpen = false;
                    root.addAllToQueue();
                }
            }
        }
    }
}
