pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs
import qs.Components
import qs.Services

// Phase U7: Unified Search across Spotify & YouTube Music.
// 56 px M3E Pill Search Bar with debounced cross-source search,
// Top Hit hero card, connected Songs list, and Artists / Albums / Playlists shelves.
Item {
    id: root

    required property QtObject pal
    signal trackMenuRequested(var track, Item anchorItem)

    property string query: ""
    // Optional override for offscreen verification:
    // { topHit, tracks, artists, albums, playlists }
    property var resultsOverride: null

    readonly property bool allowSp: Music.sourceFilter !== "ytmusic"
    readonly property bool allowYtm: Music.sourceFilter !== "spotify"
    readonly property bool isSearching: (allowSp && Spotify.searching) || (allowYtm && YtMusic.searchLoading)

    function focusInput() {
        searchInput.forceActiveFocus();
    }

    function runSearch(text) {
        query = text;
        searchInput.text = text;
        debounce.stop();
        if (text.trim().length > 0)
            Music.searchAll(text);
    }

    function activateTopHit() {
        const h = root.topHit;
        if (!h) return;
        if (h.kind === "artist") {
            Music.openArtist(h);
        } else if (h.kind === "album" || h.kind === "playlist") {
            Music.openDetail(h);
        } else {
            const hKey = h.uri || h.videoId || "";
            const rest = root.mergedTracks.filter(t => t && (t.uri || t.videoId || "") !== hKey);
            Music.playTrack(h, [h].concat(rest), 0);
        }
    }

    Timer {
        id: debounce
        interval: 280
        repeat: false
        onTriggered: {
            if (root.query.trim().length > 0)
                Music.searchAll(root.query);
        }
    }

    // Smooth 100 Hz glide when switching All / Spotify / YTM source filter
    SpringValue {
        id: sourceReveal
        value: 1
        target: 1
        stiffness: 380
        ratio: 0.84
        epsilon: 0.005
    }

    // Re-search when source filter changes while a query is active
    Connections {
        target: Music
        function onSourceFilterChanged() {
            if (root.query.trim().length > 0) {
                Music.searchAll(root.query);
                sourceReveal.jump(0);
                sourceReveal.target = 1;
            }
        }
    }

    // Spotify-first tracks: all Spotify matches first, then YTM-only tracks not found in Spotify
    readonly property var mergedTracks: {
        if (resultsOverride !== null) return resultsOverride.tracks || [];
        const sp = [];
        if (allowSp && Spotify.searchResults && Spotify.searchResults.tracks) {
            for (const t of Spotify.searchResults.tracks) {
                const nt = Music.normSpotifyTrack(t);
                if (nt) sp.push(nt);
            }
        }
        const yt = (allowYtm && YtMusic.searchResults && YtMusic.searchResults.tracks)
                   ? YtMusic.searchResults.tracks.filter(t => !sp.some(s => Music.sameSong(s, t))) : [];
        return sp.concat(yt).slice(0, 14);
    }

    // Spotify-first artists: Spotify first, then YTM-only artists
    readonly property var mergedArtists: {
        if (resultsOverride !== null) return resultsOverride.artists || [];
        const out = [];
        const seen = {};
        if (allowSp && Spotify.searchResults && Spotify.searchResults.artists) {
            for (const a of Spotify.searchResults.artists) {
                const k = Music.entityKey(a.name);
                if (k) seen[k] = true;
                out.push({
                    source: "spotify", kind: "artist",
                    id: a.id || "", uri: a.uri || "",
                    name: a.name || "", title: a.name || "",
                    subtitle: "Spotify", cover: a.cover || ""
                });
            }
        }
        if (allowYtm && YtMusic.searchResults && YtMusic.searchResults.artists) {
            for (const a of YtMusic.searchResults.artists) {
                const k = Music.entityKey(a.name || a.title);
                if (!k || !seen[k]) {
                    if (k) seen[k] = true;
                    out.push(a);
                }
            }
        }
        return out.slice(0, 10);
    }

    // Spotify-first albums: Spotify first, then YTM-only albums
    readonly property var mergedAlbums: {
        if (resultsOverride !== null) return resultsOverride.albums || [];
        const out = [];
        const seen = {};
        if (allowSp && Spotify.searchResults && Spotify.searchResults.albums) {
            for (const a of Spotify.searchResults.albums) {
                const k = Music.entityKey(a.name);
                if (k) seen[k] = true;
                out.push({
                    source: "spotify", kind: "album",
                    id: a.id || "", uri: a.uri || "",
                    title: a.name || "", subtitle: a.artist || a.year || "Album",
                    cover: a.cover || ""
                });
            }
        }
        if (allowYtm && YtMusic.searchResults && YtMusic.searchResults.albums) {
            for (const a of YtMusic.searchResults.albums) {
                const k = Music.entityKey(a.title || a.name);
                if (!k || !seen[k]) {
                    if (k) seen[k] = true;
                    out.push(a);
                }
            }
        }
        return out.slice(0, 10);
    }

    readonly property var mergedPlaylists: {
        if (resultsOverride !== null) return resultsOverride.playlists || [];
        if (allowYtm && YtMusic.searchResults && YtMusic.searchResults.playlists)
            return YtMusic.searchResults.playlists.slice(0, 10);
        return [];
    }

    // Spotify-first Top Result; falls back to YTM topResult only when Spotify has no match
    readonly property var topHit: {
        if (resultsOverride !== null) return resultsOverride.topHit || null;
        if (allowSp) {
            const qKey = Music.entityKey(root.query);
            const spArtist = mergedArtists.find(a => a.source === "spotify");
            const spTrack = mergedTracks.find(t => t.source === "spotify");
            const spAlbum = mergedAlbums.find(a => a.source === "spotify");
            if (spArtist && qKey && Music.entityKey(spArtist.name) === qKey)
                return spArtist;
            if (spTrack) return spTrack;
            if (spArtist) return spArtist;
            if (spAlbum) return spAlbum;
        }
        if (allowYtm && YtMusic.searchResults && YtMusic.searchResults.topResult)
            return YtMusic.searchResults.topResult;
        if (mergedTracks.length > 0) return mergedTracks[0];
        if (mergedArtists.length > 0) return mergedArtists[0];
        if (mergedAlbums.length > 0) return mergedAlbums[0];
        return null;
    }

    readonly property bool hasQuery: query.trim().length > 0 || resultsOverride !== null
    readonly property bool hasResults: topHit !== null || mergedTracks.length > 0
                                       || mergedArtists.length > 0 || mergedAlbums.length > 0

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: searchCol.implicitHeight + 136
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: searchCol
            width: scroll.width
            spacing: 24

            // ---- 56 px M3E Search Bar Pill ----
            Rectangle {
                id: barPill
                width: Math.min(parent.width, 720)
                height: 56
                radius: height / 2
                color: searchInput.activeFocus ? root.pal.surface_container_highest : root.pal.surface_container_high
                ColorFade on color {}

                Row {
                    anchors {
                        fill: parent
                        leftMargin: 20
                        rightMargin: 12
                    }
                    spacing: 12

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "search"
                        size: 22
                        color: searchInput.activeFocus ? root.pal.primary : root.pal.on_surface_variant
                        ColorFade on color {}
                    }

                    TextInput {
                        id: searchInput
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 76
                        font.family: Typography.family
                        font.pixelSize: 16
                        font.weight: Font.Medium
                        color: root.pal.on_surface
                        selectionColor: root.pal.primary_container
                        selectedTextColor: root.pal.on_primary_container
                        clip: true
                        onTextEdited: {
                            root.query = text;
                            debounce.restart();
                        }
                        onAccepted: {
                            debounce.stop();
                            if (text.trim().length > 0)
                                Music.searchAll(text);
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !searchInput.text && !searchInput.inputMethodComposing && !searchInput.preeditText
                            text: "Search songs, artists, albums, playlists..."
                            role: "bodyLarge"
                            color: root.pal.on_surface_variant
                        }
                    }

                    // Trailing busy indicator or Clear button
                    Item {
                        width: 34
                        height: 34
                        anchors.verticalCenter: parent.verticalCenter

                        SpringValue {
                            id: spinT
                            target: root.isSearching ? 1.0 : 0.0
                            stiffness: 620
                            ratio: 0.78
                            epsilon: 0.005
                            Component.onCompleted: value = target
                        }
                        SpringValue {
                            id: clearSearchT
                            target: (!root.isSearching && searchInput.text.length > 0) ? 1.0 : 0.0
                            stiffness: 620
                            ratio: 0.78
                            epsilon: 0.005
                            Component.onCompleted: value = target
                        }

                        LoadingIndicator {
                            anchors.centerIn: parent
                            opacity: spinT.value
                            scale: 0.75 + spinT.value * 0.25
                            visible: spinT.value > 0.01
                            running: root.isSearching
                            contained: false
                            width: 24
                            height: 24
                            color: root.pal.primary
                        }

                        IconButton {
                            id: clearBtn
                            anchors.centerIn: parent
                            opacity: clearSearchT.value
                            scale: 0.75 + clearSearchT.value * 0.25
                            visible: clearSearchT.value > 0.01
                            enabled: !root.isSearching && searchInput.text.length > 0
                            icon: "close"
                            size: "xs"
                            style: "standard"
                            contentColor: root.pal.on_surface_variant
                            onClicked: {
                                searchInput.text = "";
                                root.query = "";
                                searchInput.forceActiveFocus();
                            }

                            Tooltip {
                                text: "Clear search"
                                hovered: clearBtn.hovered
                            }
                        }
                    }
                }
            }

            // ---- Empty State: Suggested Quick Chips (smooth 100 Hz spring) ----
            Item {
                id: idleWrap
                SpringValue {
                    id: idleT
                    target: !root.hasQuery ? 1 : 0
                    stiffness: 380
                    ratio: 0.84
                    epsilon: 0.005
                }
                readonly property real t: Math.max(0, Math.min(1, idleT.value))
                visible: t > 0.01
                width: parent.width
                height: visible ? idleCol.implicitHeight : 0
                opacity: t
                transform: Translate { y: (1 - idleWrap.t) * 14 }

                Column {
                    id: idleCol
                    width: parent.width
                    spacing: 14

                    StyledText {
                        text: "Try searching for"
                        role: "titleMedium"
                        preset: "editorial"
                        color: root.pal.on_surface
                    }

                    Flow {
                        width: parent.width
                        spacing: 10

                        Repeater {
                            model: ["YOASOBI", "Kessoku Band", "Yorushika", "City Pop", "Lo-Fi Beats", "Ado", "Eve", "Anisong"]
                            delegate: Rectangle {
                                id: qChip
                                required property string modelData
                                height: 38
                                width: qChipRow.implicitWidth + 28
                                SpringValue {
                                    id: qChipRad
                                    target: qChipMouse.containsMouse ? Motion.shapeMedium : qChip.height / 2
                                    stiffness: 800
                                    ratio: 0.6
                                    epsilon: 0.1
                                }
                                radius: Math.max(0, qChipRad.value)
                                color: qChipMouse.containsMouse ? root.pal.secondary_container : root.pal.surface_container_high
                                ColorFade on color {}

                                Row {
                                    id: qChipRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: "search"
                                        size: 16
                                        color: qChipMouse.containsMouse ? root.pal.on_secondary_container : root.pal.on_surface_variant
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: qChip.modelData
                                        role: "labelLarge"
                                        emphasized: true
                                        color: qChipMouse.containsMouse ? root.pal.on_secondary_container : root.pal.on_surface
                                    }
                                }

                                MouseArea {
                                    id: qChipMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.runSearch(qChip.modelData)
                                }
                            }
                        }
                    }
                }
            }

            // ---- Search Results Container (smooth 100 Hz rise+fade) ----
            Item {
                id: resultsWrap
                SpringValue {
                    id: resultsT
                    target: (root.hasQuery && root.hasResults) ? 1 : 0
                    stiffness: 380
                    ratio: 0.84
                    epsilon: 0.005
                }
                readonly property real t: Math.max(0, Math.min(1, resultsT.value))
                visible: t > 0.01
                width: parent.width
                height: visible ? resultsCol.implicitHeight : 0
                opacity: t
                transform: Translate { y: (1 - resultsWrap.t) * 14 }

                Column {
                    id: resultsCol
                    width: parent.width
                    spacing: 24
                    opacity: Math.min(1, sourceReveal.value * 1.15)
                    transform: Translate { y: (1 - sourceReveal.value) * 14 }

            // ---- Top Hit Hero Card ----
            Column {
                visible: root.hasQuery && root.topHit !== null
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Top Result"
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                Rectangle {
                    id: topCard
                    width: Math.min(parent.width, 620)
                    height: 136
                    radius: Motion.shapeExtraLarge
                    color: topMouse.containsMouse ? root.pal.surface_container_highest : root.pal.surface_container_high
                    ColorFade on color {}

                    readonly property bool isArtistHit: !!(root.topHit && root.topHit.kind === "artist")
                    readonly property bool isYtmHit: !!(root.topHit && root.topHit.source === "ytmusic")

                    MouseArea {
                        id: topMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activateTopHit()
                    }

                    Row {
                        anchors {
                            fill: parent
                            margins: 18
                        }
                        spacing: 18

                        // Cover or Artist Circle
                        Item {
                            width: 100
                            height: 100
                            anchors.verticalCenter: parent.verticalCenter

                            ShapeMask {
                                visible: topCard.isArtistHit
                                anchors.fill: parent
                                source: root.topHit ? (root.topHit.cover || "") : ""
                                shape: "circle"
                                activeShape: "cookie9"
                                active: topMouse.containsMouse
                                placeholder: root.pal.surface_container_highest
                            }

                            Item {
                                visible: !topCard.isArtistHit
                                anchors.fill: parent

                                Rectangle {
                                    anchors.fill: parent
                                    radius: Motion.shapeLarge
                                    color: root.pal.surface_container
                                }
                                Item {
                                    anchors.fill: parent
                                    layer.enabled: true
                                    layer.samples: 4
                                    layer.effect: MultiEffect {
                                        maskEnabled: true
                                        maskSource: topCoverMask
                                        maskThresholdMin: 0.5
                                        maskSpreadAtMin: 1.0
                                    }
                                    Image {
                                        anchors.fill: parent
                                        source: root.topHit ? (root.topHit.cover || "") : ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        mipmap: true
                                    }
                                }
                                Rectangle {
                                    id: topCoverMask
                                    anchors.fill: parent
                                    radius: Motion.shapeLarge
                                    visible: false
                                    layer.enabled: true
                                }
                            }
                        }

                        // Metadata
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(120, parent.width - 100 - 18 - 64 - 18)
                            spacing: 4

                            StyledText {
                                width: parent.width
                                text: (topCard.isYtmHit ? "YOUTUBE MUSIC · " : "SPOTIFY · ")
                                      + (root.topHit ? (root.topHit.kind || "track").toUpperCase() : "")
                                preset: "eyebrow"
                                elide: Text.ElideRight
                                color: topCard.isYtmHit ? root.pal.tertiary : root.pal.primary
                            }

                            StyledText {
                                width: parent.width
                                text: root.topHit ? (root.topHit.title || root.topHit.name || "") : ""
                                role: "headlineSmall"
                                preset: "editorial"
                                active: topMouse.containsMouse
                                elide: Text.ElideRight
                                color: root.pal.on_surface
                            }

                            StyledText {
                                width: parent.width
                                text: root.topHit ? (root.topHit.artist || root.topHit.subtitle || "") : ""
                                role: "bodyMedium"
                                elide: Text.ElideRight
                                color: root.pal.on_surface_variant
                            }
                        }

                        // Instant Play FAB
                        IconButton {
                            id: topPlayBtn
                            anchors.verticalCenter: parent.verticalCenter
                            icon: topCard.isArtistHit ? "arrow_forward" : "play_arrow"
                            iconFilled: true
                            size: "m"
                            style: "filled"
                            color: root.pal.primary
                            contentColor: root.pal.on_primary
                            onClicked: root.activateTopHit()

                            Tooltip {
                                text: topCard.isArtistHit ? "Open artist" : "Play"
                                hovered: topPlayBtn.hovered
                            }
                        }
                    }
                }
            }

            // ---- Songs Connected List ----
            Column {
                id: songSection
                visible: root.hasQuery && root.mergedTracks.length > 0
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Songs"
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                // Rows are all 64 px + 2 px gap, so only those near the viewport are built
                Column {
                    id: songList
                    readonly property int rowStep: 66
                    readonly property real listTop: resultsWrap.y + songSection.y + y
                    readonly property int first: Math.floor((scroll.contentY - listTop) / rowStep) - 6
                    readonly property int last: Math.ceil((scroll.contentY + scroll.height - listTop) / rowStep) + 6
                    width: parent.width
                    spacing: 2

                    Repeater {
                        model: root.mergedTracks
                        delegate: Loader {
                            id: rowSlot
                            required property var modelData
                            required property int index
                            width: songList.width
                            height: 64
                            active: index >= songList.first && index <= songList.last
                            sourceComponent: Component {
                                MusicTrackRow {
                                    pal: root.pal
                                    track: rowSlot.modelData
                                    trackIndex: rowSlot.index
                                    showIndex: false
                                    showSource: true
                                    isFirst: rowSlot.index === 0
                                    isLast: rowSlot.index === root.mergedTracks.length - 1
                                    isPlayingTrack: !!(Music.currentTrack
                                                       && ((rowSlot.modelData.uri && Music.currentTrack.uri === rowSlot.modelData.uri)
                                                           || (rowSlot.modelData.videoId && Music.currentTrack.videoId === rowSlot.modelData.videoId)))
                                    onActivated: t => Music.playTrack(t, root.mergedTracks, rowSlot.index)
                                    onMoreRequested: (t, a) => root.trackMenuRequested(t, a)
                                }
                            }
                        }
                    }
                }
            }

            // ---- Artists Shelf ----
            Column {
                visible: root.hasQuery && root.mergedArtists.length > 0
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Artists"
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                Flickable {
                    width: parent.width
                    height: 214
                    contentWidth: artRow.implicitWidth
                    contentHeight: height
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Row {
                        id: artRow
                        spacing: 16
                        Repeater {
                            model: root.mergedArtists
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

            // ---- Albums Shelf ----
            Column {
                visible: root.hasQuery && root.mergedAlbums.length > 0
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
                    contentWidth: albRow.implicitWidth
                    contentHeight: height
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Row {
                        id: albRow
                        spacing: 14
                        Repeater {
                            model: root.mergedAlbums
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

            // ---- Playlists Shelf ----
            Column {
                visible: root.hasQuery && root.mergedPlaylists.length > 0
                width: parent.width
                spacing: 12

                StyledText {
                    text: "Playlists"
                    role: "titleMedium"
                    preset: "editorial"
                    color: root.pal.on_surface
                }

                Flickable {
                    width: parent.width
                    height: 242
                    contentWidth: plRow.implicitWidth
                    contentHeight: height
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Row {
                        id: plRow
                        spacing: 14
                        Repeater {
                            model: root.mergedPlaylists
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
                }
            }

            // ---- No Results State (72 px ghostish ShapeIcon + smooth 100 Hz spring) ----
            Item {
                id: emptyWrap
                SpringValue {
                    id: emptyT
                    target: (root.hasQuery && !root.isSearching && !root.hasResults) ? 1 : 0
                    stiffness: 380
                    ratio: 0.84
                    epsilon: 0.005
                }
                readonly property real t: Math.max(0, Math.min(1, emptyT.value))
                visible: t > 0.01
                width: parent.width
                height: visible ? emptyCol.implicitHeight : 0
                opacity: t
                transform: Translate { y: (1 - emptyWrap.t) * 14 }

                Column {
                    id: emptyCol
                    width: parent.width
                    topPadding: 44
                    spacing: 12

                    ShapeIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 72
                        height: 72
                        shape: "ghostish"
                        icon: "search_off"
                        iconSize: 32
                        color: root.pal.surface_container_highest
                        iconColor: root.pal.on_surface_variant
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "No results for \"" + root.query + "\""
                        role: "titleMedium"
                        preset: "editorial"
                        color: root.pal.on_surface
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Try another artist, song, or album"
                        role: "bodyMedium"
                        color: root.pal.on_surface_variant
                    }
                }
            }
        }
    }
}
