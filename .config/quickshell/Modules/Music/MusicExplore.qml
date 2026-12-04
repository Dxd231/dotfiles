pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Editorial Explore Page: Moods & Genres tonal chips, inline Mood Playlists shelf,
// New Releases shelf, Trending Chart (2-column ranked connected rows), and Music Videos.
Flickable {
    id: exp

    required property var pal

    contentWidth: width
    contentHeight: contentCol.implicitHeight + 120
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickDeceleration: 3500

    property var moods: YtMusic.moods || []
    property var newReleases: (YtMusic.forYou && YtMusic.forYou.fresh) ? YtMusic.forYou.fresh : []
    property var trendingSongs: (YtMusic.forYou && YtMusic.forYou.deepCuts) ? YtMusic.forYou.deepCuts : []
    property var rediscover: (YtMusic.forYou && YtMusic.forYou.rediscover) ? YtMusic.forYou.rediscover : []
    property var videos: (YtMusic.forYou && YtMusic.forYou.artists) ? YtMusic.forYou.artists : []

    readonly property bool loading: YtMusic.exploreLoading
                                    && moods.length === 0
                                    && newReleases.length === 0
                                    && trendingSongs.length === 0

    function activateItem(it, list, idx) {
        if (!it) return;
        if (it.kind === "track" || it.videoId)
            Music.playTrack(it, list || [it], idx !== undefined ? idx : 0);
        else if (it.kind === "artist")
            Music.openArtist(it);
        else
            Music.openDetail(it);
    }

    // Loading state
    Column {
        anchors.centerIn: parent
        visible: exp.loading
        spacing: 14

        LoadingIndicator {
            anchors.horizontalCenter: parent.horizontalCenter
            running: parent.visible
            contained: true
            containerColor: exp.pal.primary_container
            color: exp.pal.on_primary_container
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Picking music for you…"
            role: "titleMedium"
            color: exp.pal.on_surface_variant
        }
    }

    Column {
        id: contentCol
        width: exp.width
        spacing: 28
        topPadding: 4

        // ============================================================
        // 1. Moods & Genres Tonal Chip Cloud
        // ============================================================
        Repeater {
            model: exp.moods

            delegate: Column {
                id: moodSec
                required property var modelData
                width: contentCol.width
                spacing: 10

                StyledText {
                    text: moodSec.modelData.section || "Moods & genres"
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    color: exp.pal.on_surface
                }

                Flow {
                    width: parent.width
                    spacing: 8

                    Repeater {
                        model: (moodSec.modelData.items || []).slice(0, 18)

                        delegate: Rectangle {
                            id: chip
                            required property var modelData
                            readonly property bool selected: YtMusic.moodTitle === modelData.title
                            readonly property bool hovered: chipMouse.containsMouse

                            SpringValue {
                                id: chipRad
                                target: chip.selected ? Motion.shapeMedium : 18
                                stiffness: 520
                                ratio: 0.78
                                epsilon: 0.2
                                Component.onCompleted: value = target
                            }

                            height: 36
                            width: chipLbl.implicitWidth + 28
                            radius: chipRad.value
                            color: selected
                                   ? exp.pal.secondary_container
                                   : (hovered ? exp.pal.surface_container_highest : exp.pal.surface_container_high)

                            Behavior on color { ColorFade { speed: "fast" } }

                            StyledText {
                                id: chipLbl
                                anchors.centerIn: parent
                                text: chip.modelData.title || ""
                                role: "labelLarge"
                                emphasized: chip.selected
                                active: chip.selected || chip.hovered
                                color: chip.selected ? exp.pal.on_secondary_container : exp.pal.on_surface
                            }

                            MouseArea {
                                id: chipMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (chip.selected) {
                                        YtMusic.moodTitle = "";
                                        YtMusic.moodItems = [];
                                    } else {
                                        YtMusic.loadMood(chip.modelData.title, chip.modelData.params);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ============================================================
        // 2. Active Mood Playlists Shelf (smooth spring Collapse when a mood is selected)
        // ============================================================
        Collapse {
            width: parent.width
            open: YtMusic.moodTitle !== ""

            Rectangle {
                implicitHeight: moodDrawerCol.implicitHeight + 32
                height: implicitHeight
                radius: Motion.shapeExtraLarge
                color: exp.pal.surface_container

                Column {
                    id: moodDrawerCol
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 16
                    }
                    spacing: 12

                    Item {
                        width: parent.width
                        height: 36

                        Row {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            spacing: 10

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "auto_awesome"
                                filled: true
                                size: 20
                                color: exp.pal.tertiary
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: YtMusic.moodTitle + " playlists"
                                role: "titleLarge"
                                preset: "editorial"
                                emphasized: true
                                color: exp.pal.on_surface
                            }
                        }

                        IconButton {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            size: "xs"
                            style: "tonal"
                            icon: "close"
                            color: exp.pal.surface_container_high
                            contentColor: exp.pal.on_surface_variant
                            onClicked: {
                                YtMusic.moodTitle = "";
                                YtMusic.moodItems = [];
                            }
                            Tooltip { text: "Close mood"; below: true }
                        }
                    }

                    ListView {
                        width: parent.width
                        height: 242
                        orientation: ListView.Horizontal
                        spacing: 12
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: YtMusic.moodItems || []

                        delegate: MusicCard {
                            required property var modelData
                            required property int index
                            pal: exp.pal
                            item: modelData
                            variant: "standard"
                            showSource: true
                            restColor: exp.pal.surface_container_high
                            hoverColor: exp.pal.surface_container_highest
                            onClicked: exp.activateItem(modelData, YtMusic.moodItems, index)
                            onQuickPlay: exp.activateItem(modelData, YtMusic.moodItems, index)
                        }
                    }
                }
            }
        }

        // ============================================================
        // 3. New releases from your top artists
        // ============================================================
        Column {
            width: parent.width
            spacing: 12
            visible: exp.newReleases.length > 0

            StyledText {
                text: "New from your artists"
                role: "titleLarge"
                preset: "editorial"
                emphasized: true
                color: exp.pal.on_surface
            }

            ListView {
                width: parent.width
                height: 242
                orientation: ListView.Horizontal
                spacing: 12
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: exp.newReleases

                delegate: MusicCard {
                    required property var modelData
                    required property int index
                    pal: exp.pal
                    item: modelData
                    variant: "standard"
                    showSource: true
                    onClicked: exp.activateItem(modelData, exp.newReleases, index)
                    onQuickPlay: exp.activateItem(modelData, exp.newReleases, index)
                }
            }
        }

        // ============================================================
        // 4. Popular songs from your top artists you haven't played (2-column, unnumbered)
        // ============================================================
        Column {
            width: parent.width
            spacing: 12
            visible: exp.trendingSongs.length > 0

            StyledText {
                text: "Unplayed hits from your artists"
                role: "titleLarge"
                preset: "editorial"
                emphasized: true
                color: exp.pal.on_surface
            }

            Grid {
                id: trendGrid
                width: parent.width
                columns: exp.width >= 760 ? 2 : 1
                columnSpacing: 12
                rowSpacing: 3

                Repeater {
                    model: exp.trendingSongs.slice(0, 12)

                    delegate: Rectangle {
                        id: tRow
                        required property var modelData
                        required property int index

                        readonly property bool isCurrent: Music.currentTrack && modelData.videoId
                                                          && Music.currentTrack.videoId === modelData.videoId
                        readonly property bool hovered: tMouse.containsMouse

                        SpringValue {
                            id: tRad
                            target: tRow.isCurrent ? Motion.shapeLarge : (tRow.hovered ? Motion.shapeMedium : Motion.shapeSmall)
                            stiffness: 520
                            ratio: 0.8
                            epsilon: 0.2
                            Component.onCompleted: value = target
                        }

                        width: trendGrid.columns === 2 ? Math.floor((trendGrid.width - 12) / 2) : trendGrid.width
                        height: 62
                        radius: tRad.value
                        color: isCurrent
                               ? exp.pal.primary_container
                               : (hovered ? exp.pal.surface_container_high : exp.pal.surface_container)

                        Behavior on color { ColorFade { speed: "fast" } }

                        Row {
                            anchors {
                                fill: parent
                                leftMargin: 12
                                rightMargin: 12
                            }
                            spacing: 12

                            // Cover
                            ShapeMask {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 44
                                height: 44
                                source: tRow.modelData.cover || tRow.modelData.coverUrl || ""
                                shape: "square"
                                placeholder: exp.pal.surface_container_highest
                            }

                            // Title + Artist
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 44 - 12
                                spacing: 2

                                StyledText {
                                    width: parent.width
                                    text: tRow.modelData.title || tRow.modelData.name || ""
                                    role: "titleSmall"
                                    emphasized: true
                                    active: tRow.hovered
                                    color: tRow.isCurrent ? exp.pal.on_primary_container : exp.pal.on_surface
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                                StyledText {
                                    width: parent.width
                                    text: tRow.modelData.artist || ""
                                    role: "bodySmall"
                                    color: tRow.isCurrent ? exp.pal.on_primary_container : exp.pal.on_surface_variant
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                            }
                        }

                        MouseArea {
                            id: tMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Music.playTrack(tRow.modelData, exp.trendingSongs, tRow.index)
                        }
                    }
                }
            }
        }

        // ============================================================
        // 5. Rediscover: old plays and old likes you haven't heard lately
        // ============================================================
        Column {
            width: parent.width
            spacing: 12
            visible: exp.rediscover.length > 0

            StyledText {
                text: "Rediscover"
                role: "titleLarge"
                preset: "editorial"
                emphasized: true
                color: exp.pal.on_surface
            }

            ListView {
                width: parent.width
                height: 242
                orientation: ListView.Horizontal
                spacing: 12
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: exp.rediscover

                delegate: MusicCard {
                    required property var modelData
                    required property int index
                    pal: exp.pal
                    item: modelData
                    variant: "standard"
                    showSource: true
                    onClicked: exp.activateItem(modelData, exp.rediscover, index)
                    onQuickPlay: exp.activateItem(modelData, exp.rediscover, index)
                }
            }
        }

        // ============================================================
        // 6. Artists related to yours that you don't follow yet
        // ============================================================
        Column {
            width: parent.width
            spacing: 12
            visible: exp.videos.length > 0

            StyledText {
                text: "Artists you might like"
                role: "titleLarge"
                preset: "editorial"
                emphasized: true
                color: exp.pal.on_surface
            }

            ListView {
                width: parent.width
                height: 242
                orientation: ListView.Horizontal
                spacing: 12
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: exp.videos

                delegate: MusicCard {
                    required property var modelData
                    required property int index
                    pal: exp.pal
                    item: modelData
                    variant: "standard"
                    showSource: true
                    onClicked: exp.activateItem(modelData, exp.videos, index)
                    onQuickPlay: exp.activateItem(modelData, exp.videos, index)
                }
            }
        }
    }
}
