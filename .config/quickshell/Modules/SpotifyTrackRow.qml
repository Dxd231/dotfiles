import QtQuick
import qs
import qs.Components
import qs.Services

// One row of the Spotify player's track lists (library Liked / Recent, the side sheet, search results): a connected
// list item with a cover (or a number), title, subtitle and length. `view` is Modules/SpotifyView.qml, which
// supplies the cover palette. Inner corners follow the M3 Expressive list states (4 rest, 12 hovered, 16 focused,
// pressed or playing); the list's own outer corners stay 16.
Clickable {
    id: tr
    required property var view
    required property int index
    property int count: 0
    property string art: ""
    property bool numbered: false
    property string title: ""
    property string subtitle: ""
    property int duration: 0
    property string trackUri: ""
    property bool focused: false
    property color rowColor
    readonly property bool here: trackUri !== "" && trackUri === Soloist.trackUri
    // a small heart when the song is in Liked Songs (off in the Liked list itself, where every row would have one)
    property bool showLiked: true
    // optional drag-to-reorder handle on editable playlist sheets
    property bool reorderable: false
    property bool dragging: false
    readonly property bool liked: showLiked && Spotify.likedSet[trackUri] === true
    onTrackUriChanged: if (showLiked) Spotify.checkLiked([trackUri])
    Component.onCompleted: if (showLiked) Spotify.checkLiked([trackUri])
    signal play
    // right-click at (x, y) in the row: the track menu (queue / playlist)
    signal menu(real x, real y)
    signal dragStarted(real sceneY)
    signal dragMoved(real sceneY)
    signal dragEnded()

    height: 68
    readonly property bool childHovered: likeBtn.hovered || addBtn.hovered || moreBtn.hovered || (reorderable && dragHit.containsMouse)
    readonly property bool lit: hovered || childHovered || focused || dragging
    readonly property bool playingHere: here && view.active && view.playing
    readonly property bool first: index === 0
    readonly property bool last: index === count - 1
    restRadius: Motion.shapeSmall
    // M3 expressive list states: inner corners 4 at rest, 12 hovered, 16 focused / pressed / playing (all round);
    // the list's own outer corners stay 16
    readonly property real stateRadius: here || pressed || focused ? Motion.shapeLarge
        : hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
    topLeftRadius: first ? Motion.shapeLarge : stateRadius
    topRightRadius: first ? Motion.shapeLarge : stateRadius
    bottomLeftRadius: last ? Motion.shapeLarge : stateRadius
    bottomRightRadius: last ? Motion.shapeLarge : stateRadius
    Behavior on topLeftRadius { Spring { speed: "fast" } }
    Behavior on topRightRadius { Spring { speed: "fast" } }
    Behavior on bottomLeftRadius { Spring { speed: "fast" } }
    Behavior on bottomRightRadius { Spring { speed: "fast" } }
    color: here ? Qt.alpha(view.accent, 0.20) : lit ? Qt.alpha(view.accent, 0.14) : rowColor
    contentColor: view.textOnContainer
    highlighted: focused
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: m => m.button === Qt.RightButton ? tr.menu(m.x, m.y) : tr.play()

    // ---- springs ----
    SpringValue {
        id: artScale
        target: tr.lit || tr.here ? 1.06 : 1.0
        stiffness: 620
        ratio: 0.68
        epsilon: 0.001
    }
    SpringValue {
        id: playPop
        target: !tr.here && tr.lit ? 1.0 : 0.0
        stiffness: 680
        ratio: 0.68
        epsilon: 0.002
    }
    SpringValue {
        id: heartPop
        target: tr.showLiked && tr.trackUri !== "" && (tr.liked || tr.lit) ? 1.0 : 0.0
        stiffness: 680
        ratio: 0.68
        epsilon: 0.002
    }
    SpringValue {
        id: actionsPop
        target: tr.lit && tr.trackUri !== "" && !tr.dragging ? 1.0 : 0.0
        stiffness: 640
        ratio: 0.72
        epsilon: 0.002
    }

    // solid M3E tonal highlight across the currently playing row
    Rectangle {
        anchors.fill: parent
        topLeftRadius: tr.topLeftRadius
        topRightRadius: tr.topRightRadius
        bottomLeftRadius: tr.bottomLeftRadius
        bottomRightRadius: tr.bottomRightRadius
        opacity: tr.here ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        color: Qt.alpha(tr.view.accent, 0.14)
    }

    // optional drag-to-reorder handle (shown on editable playlists when not filtered/sorted)
    Item {
        id: dragGrip
        visible: tr.reorderable
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: tr.reorderable ? 24 : 0
        height: 44
        opacity: tr.dragging ? 1 : tr.lit ? 0.85 : 0.22
        Behavior on opacity { Fade {} }
        Icon {
            anchors.centerIn: parent
            name: "drag_indicator"
            size: 18
            color: tr.dragging || dragHit.containsMouse ? tr.view.accent : tr.view.inkDim
        }
        MouseArea {
            id: dragHit
            anchors.fill: parent
            enabled: tr.reorderable
            hoverEnabled: true
            preventStealing: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: m => {
                const pt = mapToItem(null, 0, m.y);
                tr.dragStarted(pt.y);
            }
            onPositionChanged: m => {
                if (!pressed)
                    return;
                const pt = mapToItem(null, 0, m.y);
                tr.dragMoved(pt.y);
            }
            onReleased: tr.dragEnded()
            onCanceled: tr.dragEnded()
        }
    }

    Item {
        id: lead
        anchors.left: tr.reorderable ? dragGrip.right : parent.left
        anchors.leftMargin: tr.reorderable ? 6 : 16
        anchors.verticalCenter: parent.verticalCenter
        width: 50
        height: 50
        // no cover: a note or live eq on the same shape
        MorphShape {
            anchors.fill: parent
            visible: !tr.numbered && tr.art === ""
            scale: artScale.value
            shape: "squircle"
            color: tr.here ? Qt.alpha(tr.view.accent, 0.26) : Qt.alpha(tr.view.ink, 0.1)
            Icon {
                anchors.centerIn: parent
                visible: !tr.here
                name: tr.lit ? "play_arrow" : "music_note"
                filled: tr.lit
                size: 22
                color: tr.lit ? tr.view.accent : tr.view.inkDim
            }
        }
        ShapeMask {
            id: coverMask
            anchors.fill: parent
            visible: !tr.numbered && tr.art !== ""
            scale: artScale.value
            source: tr.art
            sourceWidth: 100
            placeholder: tr.view.container
            shape: "squircle"
            activeShape: "squircle"
            active: tr.lit || tr.here
            scrimColor: tr.here ? Qt.alpha(tr.view.base, 0.62) : Qt.alpha(tr.view.base, 0.42)
            scrimOpacity: tr.here || tr.lit ? 1 : 0
            // crisp M3E circular play badge on hover
            Rectangle {
                anchors.centerIn: parent
                width: 28
                height: 28
                radius: 14
                color: tr.view.accent
                opacity: playPop.value
                scale: 0.65 + 0.35 * playPop.value
                visible: playPop.value > 0.02
                Icon {
                    anchors.centerIn: parent
                    name: "play_arrow"
                    filled: true
                    size: 18
                    color: tr.view.textOnAccent
                }
            }
        }
        StyledText {
            anchors.centerIn: parent
            visible: tr.numbered && !tr.here && !tr.lit
            role: "labelLarge"
            color: tr.view.inkDim
            text: (tr.index + 1 < 10 ? "0" : "") + (tr.index + 1)
        }
        // hover play badge on numbered album tracks
        Rectangle {
            anchors.centerIn: parent
            width: 32
            height: 32
            radius: 16
            visible: tr.numbered && !tr.here && tr.lit
            color: tr.view.accent
            Icon {
                anchors.centerIn: parent
                name: "play_arrow"
                filled: true
                size: 18
                color: tr.view.textOnAccent
            }
        }
        // spinning cookie9 medallion on numbered playing track
        ShapeBadge {
            anchors.centerIn: parent
            width: 38
            height: 38
            visible: tr.numbered && tr.here
            shapeRest: "cookie9"
            shapeActive: "cookie9"
            calmRest: false
            ownHover: false
            spinning: tr.numbered && tr.playingHere && tr.visible
            spinSpeed: 24
            color: tr.view.accent
        }
        // live moving 4-bar equalizer (CPU-gated on playing && visible)
        Row {
            id: eqBars
            anchors.centerIn: parent
            z: 2
            visible: tr.here
            readonly property real maxH: tr.numbered ? 15 : 18
            readonly property color barColor: tr.numbered ? tr.view.textOnAccent : tr.view.accent
            spacing: 2.5
            height: maxH

            Repeater {
                model: [
                    { lo: 0.25, hi: 0.95, d1: 260, d2: 310, rest: 0.45 },
                    { lo: 0.30, hi: 1.00, d1: 190, d2: 240, rest: 0.75 },
                    { lo: 0.20, hi: 0.88, d1: 300, d2: 210, rest: 0.55 },
                    { lo: 0.28, hi: 0.92, d1: 230, d2: 280, rest: 0.35 }
                ]
                delegate: Rectangle {
                    id: eqBar
                    required property var modelData
                    width: 3
                    radius: 1.5
                    // bottom-aligned by y, not anchors: a Repeater delegate's parent is null while it is
                    // created and destroyed, and `parent.bottom` threw on every row (thousands of log lines)
                    y: eqBars.maxH - height
                    color: eqBars.barColor
                    height: Math.max(4, eqBars.maxH * (tr.playingHere ? frac : modelData.rest))
                    property real frac: modelData.rest
                    Behavior on height {
                        enabled: !tr.playingHere
                        Spring { speed: "fast" }
                    }
                    SequentialAnimation on frac {
                        running: tr.playingHere && tr.visible
                        loops: Animation.Infinite
                        NumberAnimation { to: eqBar.modelData.hi; duration: eqBar.modelData.d1; easing.type: Easing.InOutSine }
                        NumberAnimation { to: eqBar.modelData.lo; duration: eqBar.modelData.d2; easing.type: Easing.InOutSine }
                    }
                }
            }
        }
    }
    Column {
        anchors.left: lead.right
        anchors.leftMargin: 16
        anchors.right: inlineActions.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        StyledText {
            width: parent.width
            role: "titleMedium"
            emphasized: true
            jp: true
            elide: Text.ElideRight
            color: tr.here || tr.lit ? tr.view.accent : tr.view.ink
            text: tr.title
        }
        StyledText {
            width: parent.width
            role: "bodyMedium"
            jp: true
            elide: Text.ElideRight
            color: tr.here ? Qt.alpha(tr.view.ink, 0.85) : tr.view.inkDim
            text: tr.subtitle
        }
    }
    // inline hover actions: clickable Like heart (stays when liked) + Add to playlist + More menu
    Row {
        id: inlineActions
        anchors.right: durPill.visible ? durPill.left : parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: 32 * heartPop.value
            height: 32
            visible: heartPop.value > 0.02
            clip: false
            IconButton {
                id: likeBtn
                anchors.centerIn: parent
                size: "xs"
                icon: "favorite"
                iconSize: 18
                iconFilled: tr.liked
                scale: 0.55 + 0.45 * heartPop.value
                opacity: heartPop.value
                color: tr.liked ? Qt.alpha(tr.view.accent, 0.16) : "transparent"
                contentColor: tr.liked ? tr.view.accent : tr.view.inkDim
                onClicked: if (tr.trackUri !== "") tr.view.plMenu.like(tr.trackUri, tr.title)
                Tooltip { text: tr.liked ? "Unlike song" : "Like song"; keys: "L" }
            }
        }
        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: 32 * actionsPop.value
            height: 32
            visible: actionsPop.value > 0.02
            IconButton {
                id: addBtn
                anchors.centerIn: parent
                size: "xs"
                icon: "playlist_add"
                iconSize: 18
                scale: 0.55 + 0.45 * actionsPop.value
                opacity: actionsPop.value
                color: "transparent"
                contentColor: tr.view.ink
                onClicked: if (tr.trackUri !== "") tr.view.plMenu.pickFor([tr.trackUri], tr.title, addBtn, 0, addBtn.height + 6)
                Tooltip { text: "Add to playlist"; keys: "A" }
            }
        }
        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: 32 * actionsPop.value
            height: 32
            visible: actionsPop.value > 0.02
            IconButton {
                id: moreBtn
                anchors.centerIn: parent
                size: "xs"
                icon: "more_vert"
                iconSize: 18
                scale: 0.55 + 0.45 * actionsPop.value
                opacity: actionsPop.value
                color: "transparent"
                contentColor: tr.view.ink
                onClicked: {
                    const p = moreBtn.mapToItem(tr, moreBtn.width / 2, moreBtn.height);
                    tr.menu(p.x, p.y);
                }
                Tooltip { text: "More options" }
            }
        }
    }
    Rectangle {
        id: durPill
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        visible: tr.duration > 0
        height: 28
        width: dur.implicitWidth + 18
        radius: height / 2
        color: tr.here ? tr.view.accent : tr.lit ? tr.view.tertiary : tr.view.pillBg
        Behavior on color { ColorFade {} }
        StyledText {
            id: dur
            anchors.centerIn: parent
            role: "labelMedium"
            emphasized: true
            color: tr.here ? tr.view.textOnAccent : tr.lit ? tr.view.textOnTertiary : tr.view.textOnPill
            text: tr.view.formatTime(tr.duration / 1000)
        }
    }
}
