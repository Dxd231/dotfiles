pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs
import qs.Components

// One wallpaper card of the picker carousel: a local file, the random-online slot, or an online post.
// The switcher (`sw`) owns all state; this only draws it.
Item {
    id: card

    required property var sw
    required property ListView view
    required property bool isFetch      // the "random online" slot (local mode, first card)
    required property bool isOnline     // a post from the online results
    required property string path
    required property string thumb
    required property string hires
    required property string postId
    required property string source
    required property string page
    required property int index

    width: sw.cardWidth
    height: sw.cardHeight
    y: (view.height - height) / 2

    // what the card shows and what it is, whichever kind it is
    readonly property string key: isFetch ? "slot" : isOnline ? source + "-" + postId : path
    readonly property string src: isFetch ? sw.previewThumbUrl : isOnline ? thumb : sw.localSrc(path)
    readonly property string pageUrl: isFetch ? sw.previewPage : page
    readonly property string creditText: isFetch ? (sw.previewId !== "" ? sw.sourceName(sw.previewMeta.source) + " #" + sw.previewId : "Random") : sw.sourceName(source) + " #" + postId
    // palette dots: where the palette of this card is looked up
    readonly property string palSrc: isFetch ? sw.previewThumbUrl : isOnline ? thumb : path
    readonly property var pal: palSrc !== "" ? sw.palettes[sw.palKey(palSrc)] : undefined
    readonly property bool fav: !isFetch && !isOnline && path !== "" && sw.favorites.indexOf(path.split("/").pop()) >= 0
    // Delete was pressed once: the card wobbles and asks for the second press
    readonly property bool armed: path !== "" && sw.armedPath === path
    property real shake: 0
    onArmedChanged: if (armed) shakeAnim.restart()
    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: card; property: "shake"; to: 3; duration: Motion.short1; easing.type: Easing.InOutQuad }
        NumberAnimation { target: card; property: "shake"; to: -3; duration: Motion.short2; easing.type: Easing.InOutQuad }
        NumberAnimation { target: card; property: "shake"; to: 2; duration: Motion.short2; easing.type: Easing.InOutQuad }
        NumberAnimation { target: card; property: "shake"; to: -1; duration: Motion.short2; easing.type: Easing.InOutQuad }
        NumberAnimation { target: card; property: "shake"; to: 0; duration: Motion.short1; easing.type: Easing.InOutQuad }
    }

    // continuous distance from centre so size/fade/spacing follow the slide
    readonly property real dist: (x + width / 2 - view.contentX - view.width / 2) / (width + view.spacing)
    readonly property real a: Math.abs(dist)
    readonly property real fall: Math.min(1, a)
    readonly property real dirSign: dist > 0 ? 1 : -1
    readonly property bool isCenterCard: a < 0.5
    // the centre card is a leaf (two big opposite corners, two small ones) that relaxes to
    // an ordinary rounded card as it slides away
    readonly property real bigR: Motion.shapeExtraLarge + (Motion.shapeExtraExtraLarge - Motion.shapeExtraLarge) * (1 - fall)
    readonly property real smallR: Motion.shapeExtraLarge + (Motion.shapeLargeIncreased - Motion.shapeExtraLarge) * (1 - fall)
    // landing pop: springs (and overshoots) when this card becomes the centre
    property real pop: 1
    property bool popSpring: true
    // the full-size picture of an online post is only fetched once the card has stayed in the centre a moment
    property bool settled: false
    onIsCenterCardChanged: {
        settled = false;
        if (isCenterCard) {
            sw.centerSettled = false;
            settleTimer.restart();
        }
        else
            settleTimer.stop();
        if (!isCenterCard || !sw.isOpen)
            return;
        popSpring = false;
        pop = 0;
        popSpring = true;
        pop = 1;
    }
    onSettledChanged: if (isCenterCard) sw.centerSettled = settled
    Timer {
        id: settleTimer
        interval: Motion.medium2
        onTriggered: card.settled = true
    }
    Behavior on pop {
        enabled: card.popSpring
        SpringAnimation { spring: Motion.springLanding.spring; damping: Motion.springLanding.damping; epsilon: 0.001 }
    }
    // entrance: cards arrive staggered by their distance from the centre (again after a mode switch)
    readonly property real enter: Math.max(0, Math.min(1.2, sw.stageT * sw.modeT * 1.35 - a * 0.2))
    readonly property bool isCurrent: sw.samePath(path, sw.currentWallpaper)
    // pull side cards in so the visible gap stays constant as they shrink
    readonly property real pull: sw.cardWidth * (a <= 1 ? (1 - (sw.centerScale + sw.sideScale) / 2) * a : (1 - (sw.centerScale + sw.sideScale) / 2) + (1 - sw.sideScale) * (a - 1))

    z: 100 - Math.round(a * 10)
    scale: (sw.centerScale - (sw.centerScale - sw.sideScale) * fall) * (1 - (1 - pop) * 0.1) * (0.55 + 0.45 * enter)
    // side cards fan away from the centre; the landing wobbles and the entrance turns in
    rotation: dirSign * 7 * fall + (1 - pop) * 4 * dirSign + (1 - enter) * dirSign * 16 + shake
    opacity: 1 - 0.45 * fall - 0.35 * Math.min(1, Math.max(0, a - 1))
    transform: Translate { x: card.dist > 0 ? -card.pull : card.pull }

    Elevation {
        anchors.fill: frameWrap
        anchors.margins: 3
        radius: (card.bigR + card.smallR) / 2
        level: card.a < 0.5 ? 3 : 1
    }

    // The frame is drawn into a smoothed offscreen layer with a transparent 3px border: Qt doesn't
    // anti-alias the straight edges of a rotated item, so they came out jagged; the border lets the
    // texture filtering soften them. It is rendered at 2x with mipmaps so that shrinking it back down
    // is filtered properly instead of aliasing. The badges are inside it too, or their rotated edges
    // would be the jagged ones.
    Item {
        id: frameWrap
        anchors.fill: parent
        anchors.margins: -3
        layer.enabled: true
        layer.smooth: true
        layer.mipmap: true
        layer.textureSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))

        ClippingRectangle {
            id: frame
            anchors.fill: parent
            anchors.margins: 3
            radius: Motion.shapeExtraLarge
            topLeftRadius: card.bigR
            bottomRightRadius: card.bigR
            topRightRadius: card.smallR
            bottomLeftRadius: card.smallR
            color: Colors.surface_container_high

            // the picture: oversized and shifted against the slide, so it drifts inside its frame
            Image {
                width: parent.width + 120
                height: parent.height
                x: -60 - card.dist * 44
                visible: card.src !== ""
                source: card.src
                sourceSize: Qt.size(Math.round((sw.cardWidth + 120) * 1.25), Math.round(sw.cardHeight * 1.25))
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade { speed: "slow" } }
            }
            // sharper picture for online posts whose thumbnail is small, faded in over the thumbnail
            Image {
                width: parent.width + 120
                height: parent.height
                x: -60 - card.dist * 44
                readonly property bool wanted: card.isOnline && (card.settled || (card.a <= 1.5 && sw.centerSettled)) && card.hires !== "" && card.hires !== card.thumb
                visible: wanted || opacity > 0
                source: wanted ? card.hires : ""
                sourceSize: Qt.size(Math.round((sw.cardWidth + 120) * 1.25), Math.round(sw.cardHeight * 1.25))
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                opacity: wanted && status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade { speed: "slow" } }
            }

            // random slot before a preview has loaded
            Column {
                anchors.centerIn: parent
                opacity: (card.isFetch && sw.previewThumbUrl === "") ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { Fade {} }
                spacing: 16
                LoadingIndicator {
                    anchors.horizontalCenter: parent.horizontalCenter
                    contained: true
                    running: visible && sw.previewFetching
                }
                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "titleMedium"
                    text: sw.previewFetching ? "Finding a wallpaper…" : sw.queueDry ? "Nothing found" : "Random wallpaper"
                }
                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "bodyMedium"
                    color: Colors.on_surface_variant
                    text: sw.previewFetching ? "From Konachan, sharp enough for this screen" : sw.queueDry ? "Check the connection · right-click to retry" : "Click to try it · right-click for another"
                }
            }

            StateLayer {
                pressed: cardMa.pressed
                tint: Colors.on_surface
                radius: card.smallR
            }

            // downloading overlay: progress while it saves, the error with a retry hint if it fails
            Rectangle {
                id: dlOverlay
                anchors.fill: parent
                readonly property bool here: sw.dlKey === card.key
                readonly property bool failed: here && sw.downloadError !== "" && !sw.fetchInProgress
                opacity: (here && sw.fetchInProgress) || failed ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { Fade {} }
                color: Qt.alpha(Colors.surface_container_high, 0.88)
                Column {
                    anchors.centerIn: parent
                    spacing: 14
                    ShapeBadge {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 64
                        height: 64
                        busy: dlOverlay.here && sw.fetchInProgress
                        color: dlOverlay.failed ? Colors.error_container : Colors.primary_container
                        onBusyChanged: if (!busy && dlOverlay.failed) finish(false)
                        Icon {
                            anchors.centerIn: parent
                            name: dlOverlay.failed ? "error" : "public"
                            size: 26
                            color: dlOverlay.failed ? Colors.on_error_container : Colors.on_primary_container
                        }
                    }
                    WavyProgress {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 220
                        value: sw.downloadProgress
                        indeterminate: sw.fetchInProgress && sw.downloadProgress <= 0
                        waving: sw.fetchInProgress
                        opacity: sw.fetchInProgress ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(implicitWidth, card.width - 80)
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        role: "titleSmall"
                        color: dlOverlay.failed ? Colors.error : Colors.on_surface
                        text: dlOverlay.failed ? sw.downloadError : "Downloading… " + Math.round(sw.downloadProgress * 100) + "%"
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        opacity: dlOverlay.failed ? 1 : 0
                        Behavior on opacity { Fade {} }
                        text: card.isFetch ? "Click to retry · right-click for another" : "Click to retry"
                    }
                }
            }
        }

        // active wallpaper: a spinning shape with a check, popping in with a turn
        Item {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: 17
            width: 22 + curPill.width
            height: 44
            opacity: card.isCurrent ? 1 : 0
            scale: card.isCurrent ? 1 : 0.35
            rotation: card.isCurrent ? 0 : -30
            transformOrigin: Item.TopLeft
            Behavior on opacity { Fade {} }
            Behavior on scale { SpringAnimation { spring: Motion.springLanding.spring; damping: Motion.springLanding.damping; epsilon: 0.001 } }
            Behavior on rotation { SpringAnimation { spring: Motion.springLanding.spring; damping: Motion.springLanding.damping; epsilon: 0.01 } }

            Rectangle {
                id: curPill
                x: 22
                y: 8
                height: 28
                width: curLabel.implicitWidth + 40
                radius: Motion.shapeFull
                color: Colors.primary
                StyledText {
                    id: curLabel
                    x: 28
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    emphasized: true
                    color: Colors.on_primary
                    text: "Current"
                }
            }
            MorphShape {
                width: 44
                height: 44
                shape: "cookie9"
                fromShape: "cookie9"
                spin: sw.spin * 3
                color: Colors.primary
            }
            Icon { x: 11; y: 11; name: "check"; size: 22; color: Colors.on_primary }
        }

        // credit chip: source and post id; a click opens the post page
        Rectangle {
            id: creditChip
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 19
            opacity: (card.isFetch ? sw.previewThumbUrl !== "" : card.isOnline) ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            height: 32
            width: onlineRow.implicitWidth + 24
            Behavior on width { Spring { speed: "fast" } }
            radius: Motion.shapeSmall
            color: creditHover.hovered ? Colors.secondary_container : Colors.surface_container_highest
            Behavior on color { ColorFade {} }
            HoverHandler { id: creditHover }
            Row {
                id: onlineRow
                anchors.centerIn: parent
                spacing: 8
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "public"; size: 18; color: Colors.primary }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    color: Colors.on_surface_variant
                    value: card.creditText
                }
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "open_in_new"; size: 16; color: Colors.on_surface_variant; visible: card.pageUrl !== "" }
            }
        }

        // favourite star: dim on the card in the middle, filled once starred; a click toggles it
        ShapeBadge {
            id: favBadge
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 17
            width: 40
            height: 40
            readonly property bool shown: !card.isFetch && !card.isOnline && (card.fav || card.isCenterCard)
            opacity: shown ? 1 : 0
            visible: opacity > 0
            scale: shown ? 1 : 0.5
            Behavior on opacity { Fade {} }
            Behavior on scale { Spring {} }
            shapeRest: "cookie4"
            shapeActive: "sunny"
            active: card.fav
            color: card.fav ? Colors.primary : Colors.surface_container_highest
            Icon {
                anchors.centerIn: parent
                name: "star"
                filled: card.fav
                size: 22
                color: card.fav ? Colors.on_primary : Colors.on_surface_variant
            }
        }

        // second Delete press wanted
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 24
            height: 36
            width: armedLabel.implicitWidth + 32
            radius: Motion.shapeFull
            color: Colors.error_container
            opacity: card.armed ? 1 : 0
            visible: opacity > 0
            scale: card.armed ? 1 : 0.8
            Behavior on opacity { Fade {} }
            Behavior on scale { Spring {} }
            StyledText {
                id: armedLabel
                anchors.centerIn: parent
                role: "labelLarge"
                emphasized: true
                color: Colors.on_error_container
                text: "Delete? Press Del again"
            }
        }

        // the palette this picture would give the shell, in the current mode / scheme / preference
        Rectangle {
            id: palPill
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: 19
            height: 36
            width: palRow.implicitWidth + 20
            radius: Motion.shapeFull
            color: Qt.alpha(Colors.surface_container_highest, 0.92)
            opacity: card.isCenterCard && card.pal !== undefined && !card.armed ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            Row {
                id: palRow
                anchors.centerIn: parent
                spacing: 6
                Repeater {
                    model: sw.palRoles.length
                    delegate: ShapeBadge {
                        id: dot
                        required property int index
                        width: 22
                        height: 22
                        shapeRest: "cookie4"
                        shapeActive: "sunny"
                        active: dotHover.hovered
                        color: card.pal !== undefined ? (card.pal[sw.palRoles[dot.index]] ?? Colors.surface_container_highest) : Colors.surface_container_highest
                        // the dots pop in one after another when a palette arrives
                        property real grow: card.pal !== undefined ? 1 : 0
                        Behavior on grow {
                            SequentialAnimation {
                                PauseAnimation { duration: dot.index * Motion.short1 }
                                SpringAnimation { spring: Motion.springLanding.spring; damping: Motion.springLanding.damping; epsilon: 0.001 }
                            }
                        }
                        scale: Math.max(0, grow)
                        HoverHandler { id: dotHover }
                    }
                }
            }
        }
    }

    MouseArea {
        id: cardMa
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => {
            if (!sw.isOpen)
                return;
            if (creditChip.visible && card.pageUrl !== "" && creditChip.contains(cardMa.mapToItem(creditChip, mouse.x, mouse.y))) {
                Quickshell.execDetached(["xdg-open", card.pageUrl]);
                return;
            }
            if (favBadge.opacity > 0.5 && favBadge.contains(cardMa.mapToItem(favBadge, mouse.x, mouse.y))) {
                sw.toggleFavorite(card.path);
                return;
            }
            if (mouse.button === Qt.RightButton) {
                if (card.isFetch)
                    sw.fetchPreview();
                return;
            }
            if (card.index !== sw.currentIndex)
                view.currentIndex = card.index;
            else if (card.isFetch)
                sw.confirmDownload();
            else if (card.isOnline)
                sw.downloadOnline(card.index);
            else
                sw.applyWallpaper(card.path, card.index);
        }
    }
}
