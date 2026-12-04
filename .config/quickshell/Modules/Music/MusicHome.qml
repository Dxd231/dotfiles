pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Editorial Home Page for the unified Music Client (Spotify + YouTube Music).
// Sections (filtered by Music.sourceFilter: "all" | "spotify" | "ytmusic"):
//   1. M3E Mask-Not-Scale Hero Carousel (Jump Back In + YTM Featured Mixes)
//   2. Quick Picks / On Repeat (2-column connected M3E track grid)
//   3. Top Artists (circular portrait strip)
//   4. Editorial Shelves (YTM Home Shelves + Spotify Playlists)
Flickable {
    id: home

    required property var pal

    contentWidth: width
    contentHeight: contentCol.implicitHeight + 120
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickDeceleration: 3500

    readonly property bool allowSp: Music.sourceFilter !== "ytmusic"
    readonly property bool allowYtm: Music.sourceFilter !== "spotify"

    // ---- Normalized Hero Items (collections/mixes for Mask-Not-Scale Carousel) ----
    property var heroItems: {
        const out = [];
        if (allowSp && Spotify.home && Array.isArray(Spotify.home.jumpBackIn)) {
            for (let i = 0; i < Spotify.home.jumpBackIn.length && out.length < 5; i++) {
                const j = Spotify.home.jumpBackIn[i];
                if (j && j.kind !== "artist")
                    out.push(Object.assign({ source: "spotify" }, j));
            }
        }
        if (allowYtm && Array.isArray(YtMusic.homeShelves)) {
            for (let s = 0; s < YtMusic.homeShelves.length && out.length < 9; s++) {
                const items = YtMusic.homeShelves[s].items || [];
                for (let i = 0; i < items.length && out.length < 9; i++) {
                    const it = items[i];
                    if (it && (it.kind === "playlist" || it.kind === "album"))
                        out.push(it);
                }
            }
        }
        return out;
    }

    // Active focused hero index (changes ONLY on click or Prev/Next buttons — never hover!)
    property int heroIndex: 0
    onHeroItemsChanged: {
        if (heroIndex >= heroItems.length)
            heroIndex = 0;
    }

    // ---- Normalized Quick Picks / On Repeat Tracks (Spotify first; YTM fills remaining slots, deduplicated) ----
    property var quickTracks: {
        const out = [];
        const seen = {};
        if (allowSp) {
            const spSrc = (Spotify.home && Spotify.home.topTracks && Spotify.home.topTracks.length > 0)
                          ? Spotify.home.topTracks : (Spotify.recent || []);
            for (let i = 0; i < spSrc.length && out.length < 8; i++) {
                const nt = Music.normSpotifyTrack(spSrc[i]);
                if (nt) {
                    const sk = Music.songKey(nt) || nt.uri;
                    if (!seen[sk]) { seen[sk] = true; out.push(nt); }
                }
            }
        }
        if (allowYtm && Array.isArray(YtMusic.homeShelves)) {
            for (let s = 0; s < YtMusic.homeShelves.length && out.length < 8; s++) {
                const items = YtMusic.homeShelves[s].items || [];
                for (let i = 0; i < items.length && out.length < 8; i++) {
                    const it = items[i];
                    if (it && (it.kind === "track" || it.videoId)) {
                        const sk = Music.songKey(it) || it.uri || it.videoId;
                        if (!seen[sk] && !out.some(o => Music.sameSong(o, it))) {
                            seen[sk] = true;
                            out.push(it);
                        }
                    }
                }
            }
        }
        return out.slice(0, 8);
    }

    // ---- Normalized Top Artists (Spotify Top Artists first, then deduplicated YTM Subscriptions) ----
    property var topArtists: {
        const out = [];
        const seen = {};
        if (allowSp && Spotify.home && Array.isArray(Spotify.home.topArtists)) {
            for (let i = 0; i < Spotify.home.topArtists.length; i++) {
                const a = Spotify.home.topArtists[i];
                const ek = Music.entityKey(a && a.name);
                if (a && a.id && (!ek || !seen[ek])) {
                    if (ek) seen[ek] = true;
                    out.push({
                        source: "spotify",
                        kind: "artist",
                        id: a.id,
                        uri: a.uri || ("spotify:artist:" + a.id),
                        name: a.name || "",
                        sub: "Spotify",
                        cover: a.cover || ""
                    });
                }
            }
        }
        if (allowYtm && Array.isArray(YtMusic.subscriptions)) {
            for (let i = 0; i < YtMusic.subscriptions.length; i++) {
                const a = YtMusic.subscriptions[i];
                const ek = Music.entityKey(a && (a.name || a.title));
                if (a && a.id && (!ek || !seen[ek])) {
                    if (ek) seen[ek] = true;
                    out.push(Object.assign({ source: "ytmusic", kind: "artist", sub: "YT Music" }, a));
                }
            }
        }
        return out.slice(0, 14);
    }

    // ---- Editorial Shelves (YTM shelves) ----
    property var shelves: {
        const out = [];
        if (allowYtm && Array.isArray(YtMusic.homeShelves)) {
            for (let i = 0; i < YtMusic.homeShelves.length; i++) {
                const sh = YtMusic.homeShelves[i];
                if (sh && sh.items && sh.items.length > 0)
                    out.push(sh);
            }
        }
        return out;
    }

    readonly property bool loading: (allowYtm && YtMusic.homeLoading && shelves.length === 0)
                                    || (allowSp && Spotify.home && Spotify.home.loading && heroItems.length === 0 && quickTracks.length === 0)

    function activateItem(it, list, idx) {
        if (!it) return;
        if (it.kind === "track" || it.videoId)
            Music.playTrack(it, list || [it], idx !== undefined ? idx : 0);
        else if (it.kind === "artist")
            Music.openArtist(it);
        else
            Music.openDetail(it);
    }

    function quickPlayItem(it, list, idx) {
        if (!it) return;
        if (it.kind === "track" || it.videoId) {
            Music.playTrack(it, list || [it], idx !== undefined ? idx : 0);
        } else if (it.source === "spotify" && it.uri) {
            Spotify.playContext(it.uri);
        } else if (it.kind === "artist") {
            Music.openArtist(it);
        } else {
            Music.openDetail(it);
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
    Connections {
        target: Music
        function onSourceFilterChanged() {
            home.contentY = 0;
            sourceReveal.jump(0);
            sourceReveal.target = 1;
        }
    }

    // Loading state
    SpringValue {
        id: loadT
        target: (home.loading && home.heroItems.length === 0 && home.quickTracks.length === 0 && home.shelves.length === 0) ? 1 : 0
        stiffness: 400
        ratio: 0.84
        epsilon: 0.005
        Component.onCompleted: value = target
    }
    Column {
        anchors.centerIn: parent
        visible: loadT.value > 0.01
        opacity: loadT.value
        spacing: 14

        LoadingIndicator {
            anchors.horizontalCenter: parent.horizontalCenter
            running: parent.visible
            contained: true
            containerColor: home.pal.primary_container
            color: home.pal.on_primary_container
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Loading your music…"
            role: "titleMedium"
            color: home.pal.on_surface_variant
        }
    }

    Column {
        id: contentCol
        width: home.width
        spacing: 28
        topPadding: 4
        opacity: Math.min(1, sourceReveal.value * 1.15)
        scale: 0.99 + 0.01 * sourceReveal.value
        transform: Translate { y: (1 - sourceReveal.value) * 14 }

        // ============================================================
        // 1. M3E Mask-Not-Scale Hero Carousel
        // ============================================================
        Column {
            width: parent.width
            spacing: 12
            visible: home.heroItems.length > 0

            // Section header with carousel step arrows
            Item {
                width: parent.width
                height: 36

                StyledText {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    text: "Jump back in"
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    color: home.pal.on_surface
                }

                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 6

                    IconButton {
                        id: heroPrevBtn
                        icon: "chevron_left"
                        size: "xs"
                        style: "tonal"
                        enabled: home.heroIndex > 0
                        color: home.pal.surface_container_high
                        contentColor: enabled ? home.pal.on_surface : Qt.alpha(home.pal.on_surface, Motion.disabledContent)
                        onClicked: {
                            home.heroIndex = Math.max(0, home.heroIndex - 1);
                            heroList.positionViewAtIndex(home.heroIndex, ListView.Contain);
                        }
                        Tooltip { text: "Previous highlight"; below: true }
                    }

                    IconButton {
                        id: heroNextBtn
                        icon: "chevron_right"
                        size: "xs"
                        style: "tonal"
                        enabled: home.heroIndex + 1 < home.heroItems.length
                        color: home.pal.surface_container_high
                        contentColor: enabled ? home.pal.on_surface : Qt.alpha(home.pal.on_surface, Motion.disabledContent)
                        onClicked: {
                            home.heroIndex = Math.min(home.heroItems.length - 1, home.heroIndex + 1);
                            heroList.positionViewAtIndex(home.heroIndex, ListView.Contain);
                        }
                        Tooltip { text: "Next highlight"; below: true }
                    }
                }
            }

            ListView {
                id: heroList
                width: parent.width
                height: 264
                orientation: ListView.Horizontal
                spacing: 10
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: home.heroItems

                delegate: Item {
                    id: heroSlot
                    required property var modelData
                    required property int index

                    // AndroidX Carousel keyline cadence: hero (400) -> medium (220) -> small edge sliver (76)
                    readonly property int dist: Math.abs(index - home.heroIndex)
                    readonly property real targetW: dist === 0 ? 400 : (dist === 1 ? 220 : 76)

                    SpringValue {
                        id: slotW
                        target: heroSlot.targetW
                        stiffness: 360
                        ratio: 0.84
                        epsilon: 0.5
                        Component.onCompleted: value = target
                    }

                    // Inner artwork parallax offset driven by horizontal viewport position
                    readonly property real focalX: heroList.contentX + Math.min(200, heroList.width * 0.25)
                    readonly property real itemParallax: Math.max(-36, Math.min(36, -((x + width / 2) - focalX) * 0.08))

                    width: Math.round(slotW.value)
                    height: 264

                    MusicCard {
                        anchors.fill: parent
                        pal: home.pal
                        item: heroSlot.modelData
                        variant: "hero"
                        showSource: true
                        heroArtWidth: 400
                        parallaxOffset: heroSlot.itemParallax
                        onClicked: {
                            if (home.heroIndex !== heroSlot.index) {
                                home.heroIndex = heroSlot.index;
                            } else {
                                home.activateItem(heroSlot.modelData);
                            }
                        }
                        onQuickPlay: home.quickPlayItem(heroSlot.modelData)
                    }
                }
            }
        }

        // ============================================================
        // 2. Quick Picks / On Repeat (2-Column Connected Track Grid)
        // ============================================================
        Column {
            width: parent.width
            spacing: 12
            visible: home.quickTracks.length > 0

            StyledText {
                text: "Quick picks"
                role: "titleLarge"
                preset: "editorial"
                emphasized: true
                color: home.pal.on_surface
            }

            Grid {
                id: quickGrid
                width: parent.width
                columns: home.width >= 760 ? 2 : 1
                columnSpacing: 12
                rowSpacing: 3

                Repeater {
                    model: home.quickTracks

                    delegate: Rectangle {
                        id: qRow
                        required property var modelData
                        required property int index

                        readonly property bool isYtm: modelData.source === "ytmusic"
                        readonly property bool isCurrent: !!(Music.currentTrack && (
                            (modelData.uri && Music.currentTrack.uri === modelData.uri) ||
                            (modelData.videoId && Music.currentTrack.videoId === modelData.videoId)
                        ))
                        readonly property bool hovered: qMouse.containsMouse

                        SpringValue {
                            id: qRad
                            target: qRow.isCurrent ? Motion.shapeLarge : (qRow.hovered ? Motion.shapeMedium : Motion.shapeSmall)
                            stiffness: 520
                            ratio: 0.8
                            epsilon: 0.2
                            Component.onCompleted: value = target
                        }

                        width: quickGrid.columns === 2 ? Math.floor((quickGrid.width - 12) / 2) : quickGrid.width
                        height: 62
                        radius: qRad.value
                        color: isCurrent
                               ? home.pal.primary_container
                               : (hovered ? home.pal.surface_container_high : home.pal.surface_container)

                        Behavior on color { ColorFade { speed: "fast" } }

                        Row {
                            anchors {
                                fill: parent
                                leftMargin: 10
                                rightMargin: 12
                            }
                            spacing: 12

                            // Cover thumbnail
                            ShapeMask {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 44
                                height: 44
                                source: qRow.modelData.cover || qRow.modelData.coverUrl || ""
                                shape: "square"
                                placeholder: home.pal.surface_container_highest
                            }

                            // Title + Artist
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 44 - 12
                                spacing: 2

                                StyledText {
                                    width: parent.width
                                    text: qRow.modelData.title || qRow.modelData.name || ""
                                    role: "titleSmall"
                                    emphasized: true
                                    active: qRow.hovered
                                    color: qRow.isCurrent ? home.pal.on_primary_container : home.pal.on_surface
                                    Behavior on color { ColorFade { speed: "fast" } }
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                                StyledText {
                                    width: parent.width
                                    text: {
                                        const a = qRow.modelData.artist || "";
                                        if (Music.sourceFilter !== "all") return a;
                                        const s = qRow.isYtm ? "YT Music" : "Spotify";
                                        return a ? (a + " · " + s) : s;
                                    }
                                    role: "bodySmall"
                                    color: qRow.isCurrent ? home.pal.on_primary_container : home.pal.on_surface_variant
                                    Behavior on color { ColorFade { speed: "fast" } }
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                            }
                        }

                        MouseArea {
                            id: qMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Music.playTrack(qRow.modelData, home.quickTracks, qRow.index)
                        }
                    }
                }
            }
        }

        // ============================================================
        // 3. Top Artists Strip (Circular Portraits)
        // ============================================================
        Column {
            width: parent.width
            spacing: 12
            visible: home.topArtists.length > 0

            StyledText {
                text: "Your artists"
                role: "titleLarge"
                preset: "editorial"
                emphasized: true
                color: home.pal.on_surface
            }

            ListView {
                width: parent.width
                height: 202
                orientation: ListView.Horizontal
                spacing: 12
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: home.topArtists

                delegate: MusicCard {
                    required property var modelData
                    pal: home.pal
                    item: modelData
                    variant: "artist"
                    showSource: false
                    onClicked: Music.openArtist(modelData)
                    onQuickPlay: Music.openArtist(modelData)
                }
            }
        }

        // ============================================================
        // 4. Editorial Shelves (YTM Home Shelves)
        // ============================================================
        Repeater {
            model: home.shelves

            delegate: Column {
                id: shelfCol
                required property var modelData
                width: contentCol.width
                spacing: 12

                StyledText {
                    text: shelfCol.modelData.title || "Recommended"
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    color: home.pal.on_surface
                }

                ListView {
                    width: parent.width
                    height: 242
                    orientation: ListView.Horizontal
                    spacing: 12
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: shelfCol.modelData.items || []

                    delegate: MusicCard {
                        required property var modelData
                        required property int index
                        pal: home.pal
                        item: modelData
                        variant: modelData.kind === "artist" ? "artist" : "standard"
                        showSource: true
                        onClicked: home.activateItem(modelData, shelfCol.modelData.items, index)
                        onQuickPlay: home.quickPlayItem(modelData, shelfCol.modelData.items, index)
                    }
                }
            }
        }
    }
}
