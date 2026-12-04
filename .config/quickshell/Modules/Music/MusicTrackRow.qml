pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs
import qs.Components
import qs.Services

// Expressive connected M3E track row used in Library Liked Songs, Playlist/Album Detail,
// Artist Popular tracks, and Search results.
// Corner morphing: outer ends 16 px / inner joints 4 px -> 12 px on hover -> 16 px when playing.
Item {
    id: root

    required property QtObject pal
    required property var track
    property int trackIndex: -1
    property bool showIndex: false
    property bool showSource: true
    property bool isFirst: false
    property bool isLast: false
    property bool isPlayingTrack: false

    signal activated(var track)
    signal moreRequested(var track, Item anchorItem)

    implicitHeight: 64
    height: 64

    readonly property bool isLiked: track ? Music.isLiked(track) : false
    readonly property bool isYtm: track && track.source === "ytmusic"
    readonly property bool hovered: rowMouse.containsMouse || likeBtn.hovered || nextBtn.hovered || moreBtn.hovered

    function fmtDur(sec) {
        const s = Math.max(0, Math.floor(sec || 0));
        if (s <= 0) return "";
        const m = Math.floor(s / 60);
        const r = s % 60;
        return m + ":" + (r < 10 ? "0" + r : r);
    }

    // Spring-morphed corner radii (connected list pattern)
    readonly property real targetTopR: root.isPlayingTrack ? Motion.shapeLarge
                                     : root.hovered ? Motion.shapeMedium
                                     : (root.isFirst ? Motion.shapeLarge : 4)
    readonly property real targetBotR: root.isPlayingTrack ? Motion.shapeLarge
                                     : root.hovered ? Motion.shapeMedium
                                     : (root.isLast ? Motion.shapeLarge : 4)

    SpringValue { id: topR; target: root.targetTopR; stiffness: 520; ratio: 0.85; epsilon: 0.1; Component.onCompleted: value = target }
    SpringValue { id: botR; target: root.targetBotR; stiffness: 520; ratio: 0.85; epsilon: 0.1; Component.onCompleted: value = target }
    SpringValue { id: pressScale; target: rowMouse.pressed ? 0.985 : 1.0; stiffness: 900; ratio: 0.72; epsilon: 0.002; Component.onCompleted: value = 1.0 }
    SpringValue { id: idxIconT; target: (root.isPlayingTrack || root.hovered) ? 1.0 : 0.0; stiffness: 620; ratio: 0.78; epsilon: 0.005; Component.onCompleted: value = target }
    SpringValue { id: hoverActT; target: root.hovered ? 1.0 : 0.0; stiffness: 620; ratio: 0.78; epsilon: 0.005; Component.onCompleted: value = target }
    SpringValue { id: likeActT; target: (root.hovered || root.isLiked) ? 1.0 : 0.0; stiffness: 620; ratio: 0.78; epsilon: 0.005; Component.onCompleted: value = target }

    Rectangle {
        id: card
        anchors.fill: parent
        scale: pressScale.value
        topLeftRadius: Math.max(0, topR.value)
        topRightRadius: Math.max(0, topR.value)
        bottomLeftRadius: Math.max(0, botR.value)
        bottomRightRadius: Math.max(0, botR.value)
        color: root.isPlayingTrack ? root.pal.primary_container
             : root.hovered ? root.pal.surface_container_highest
             : root.pal.surface_container_high
        ColorFade on color {}

        MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    root.moreRequested(root.track, root);
                } else {
                    root.activated(root.track);
                }
            }
        }

        Row {
            anchors {
                fill: parent
                leftMargin: 12
                rightMargin: 12
            }
            spacing: 12

            // Optional track number / playing indicator (smooth 100 Hz spring crossfade + scale)
            Item {
                visible: root.showIndex
                width: 26
                height: parent.height

                Icon {
                    anchors.centerIn: parent
                    opacity: idxIconT.value
                    scale: 0.65 + idxIconT.value * 0.35
                    visible: opacity > 0.01
                    name: root.isPlayingTrack ? "graphic_eq" : "play_arrow"
                    filled: true
                    size: 18
                    color: root.isPlayingTrack ? root.pal.on_primary_container : root.pal.primary
                    ColorFade on color {}
                }
                StyledText {
                    anchors.centerIn: parent
                    opacity: 1.0 - idxIconT.value
                    scale: 0.65 + (1.0 - idxIconT.value) * 0.35
                    visible: opacity > 0.01
                    text: root.trackIndex >= 0 ? String(root.trackIndex + 1) : ""
                    role: "labelMedium"
                    color: root.pal.on_surface_variant
                }
            }

            // Cover art (46x46 rounded square via MultiEffect)
            Item {
                width: 46
                height: 46
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    anchors.fill: parent
                    radius: Motion.shapeSmall
                    color: root.pal.surface_container_highest
                    Icon {
                        anchors.centerIn: parent
                        name: "music_note"
                        size: 20
                        color: root.pal.on_surface_variant
                        visible: artImg.status !== Image.Ready
                    }
                }

                Item {
                    id: artWrap
                    anchors.fill: parent
                    layer.enabled: true
                    layer.samples: 4
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: artMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }

                    Image {
                        id: artImg
                        anchors.fill: parent
                        source: root.track && root.track.cover ? root.track.cover : ""
                        fillMode: Image.PreserveAspectCrop
                        // decode at 2x the 46 px slot, not the full 544 px cover
                        sourceSize: Qt.size(92, 92)
                        asynchronous: true
                        mipmap: true
                    }
                }

                Rectangle {
                    id: artMask
                    anchors.fill: parent
                    radius: Motion.shapeSmall
                    visible: false
                    layer.enabled: true
                }
            }

            // Title & artist/album
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(80, parent.width
                                - (root.showIndex ? 38 : 0)
                                - 46 - 12
                                - rightCluster.width - 12)
                spacing: 2

                StyledText {
                    width: parent.width
                    text: root.track ? (root.track.title || "Untitled") : ""
                    role: "bodyLarge"
                    emphasized: true
                    elide: Text.ElideRight
                    color: root.isPlayingTrack ? root.pal.on_primary_container : root.pal.on_surface
                    ColorFade on color {}
                }

                StyledText {
                    width: parent.width
                    text: {
                        if (!root.track) return "";
                        const a = root.track.artist || "";
                        const al = root.track.album || "";
                        let base = (a && al && al !== root.track.title) ? (a + " · " + al) : (a || al);
                        if (root.showSource && Music.sourceFilter === "all") {
                            const s = root.isYtm ? "YT Music" : "Spotify";
                            return base ? (base + " · " + s) : s;
                        }
                        return base;
                    }
                    role: "bodySmall"
                    elide: Text.ElideRight
                    color: root.isPlayingTrack
                           ? Qt.alpha(root.pal.on_primary_container, 0.8)
                           : root.pal.on_surface_variant
                    ColorFade on color {}
                }
            }

            // Right cluster: hover actions, duration
            Row {
                id: rightCluster
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                // Like button (always shown if liked or hovered)
                IconButton {
                    id: likeBtn
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "favorite"
                    iconFilled: root.isLiked
                    size: "xs"
                    style: "standard"
                    // hidden ones keep their space (the row never reflows under the pointer) and can't be clicked
                    opacity: likeActT.value
                    scale: 0.82 + likeActT.value * 0.18
                    enabled: root.hovered || root.isLiked
                    contentColor: root.isLiked
                                  ? (root.isPlayingTrack ? root.pal.on_primary_container : root.pal.primary)
                                  : (root.isPlayingTrack ? root.pal.on_primary_container : root.pal.on_surface_variant)
                    onClicked: Music.toggleLike(root.track)

                    Tooltip {
                        text: root.isLiked ? "Remove from Liked" : "Save to Liked"
                        hovered: likeBtn.hovered
                    }
                }

                // Play next button
                IconButton {
                    id: nextBtn
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "playlist_play"
                    size: "xs"
                    style: "standard"
                    opacity: hoverActT.value
                    scale: 0.82 + hoverActT.value * 0.18
                    enabled: root.hovered
                    contentColor: root.isPlayingTrack ? root.pal.on_primary_container : root.pal.on_surface_variant
                    onClicked: Music.playNext(root.track)

                    Tooltip {
                        text: "Play next"
                        hovered: nextBtn.hovered
                    }
                }

                // More actions button
                IconButton {
                    id: moreBtn
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "more_vert"
                    size: "xs"
                    style: "standard"
                    opacity: hoverActT.value
                    scale: 0.82 + hoverActT.value * 0.18
                    enabled: root.hovered
                    contentColor: root.isPlayingTrack ? root.pal.on_primary_container : root.pal.on_surface_variant
                    onClicked: root.moreRequested(root.track, moreBtn)

                    Tooltip {
                        text: "More actions"
                        hovered: moreBtn.hovered
                    }
                }

                // Duration
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40
                    horizontalAlignment: Text.AlignRight
                    text: root.fmtDur(root.track ? root.track.duration : 0)
                    role: "labelMedium"
                    color: root.isPlayingTrack
                           ? Qt.alpha(root.pal.on_primary_container, 0.85)
                           : root.pal.on_surface_variant
                    ColorFade on color {}
                }
            }
        }
    }
}
