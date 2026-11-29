pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs
import qs.Components

// One wallpaper card of the picker carousel: a local file or an online post.
// The switcher (`sw`) owns all state; this only draws it.
Item {
    id: card

    required property var sw
    required property ListView view
    required property bool isOnline     // a post from the online results
    required property bool isTrial      // the downloaded wallpaper being tried (a cache file, first in Local)
    required property string path
    required property string thumb
    required property string hires
    required property string postId
    required property string source
    required property string page
    required property bool aiPick
    required property string reason
    required property int index

    // a fixed narrow slot in the ListView; the visible item (`body`) is drawn at its keyline instead
    width: sw.slotStride
    height: view.height

    // what the card shows and what it is, whichever kind it is
    readonly property string key: isOnline ? source + "-" + postId : path
    readonly property string src: isOnline ? thumb : sw.localSrc(path)
    readonly property string pageUrl: page
    readonly property string creditText: sw.sourceName(source) + " #" + postId
    // palette dots: where the palette of this card is looked up
    readonly property string palSrc: isOnline ? thumb : path
    readonly property var pal: palSrc !== "" ? sw.palettes[sw.palKey(palSrc)] : undefined
    readonly property bool fav: !isOnline && path !== "" && sw.favorites.indexOf(path.split("/").pop()) >= 0
    // Delete was pressed once: the card shakes sideways (a "no") and asks for the second press
    readonly property bool armed: path !== "" && sw.armedPath === path
    // an underdamped spring kicked sideways: it shakes and settles on its own (px)
    readonly property real shake: shakeSpring.value
    onArmedChanged: if (armed) shakeSpring.fling(0, 260)
    SpringValue { id: shakeSpring; stiffness: 900; ratio: 0.2 }

    // distance from the middle in items: the slot x (which the displaced transition animates) against the
    // carousel's spring position, so a delete closes up smoothly
    readonly property real dist: x / sw.slotStride - sw.carouselPos
    readonly property real a: Math.abs(dist)
    readonly property bool isCenterCard: a < 0.5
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
    }
    onSettledChanged: if (isCenterCard) sw.centerSettled = settled
    Timer {
        id: settleTimer
        interval: Motion.medium2
        onTriggered: card.settled = true
    }
    // entrance: items unmask outward from the hero, staggered by their distance (again after a mode switch)
    readonly property real enter: Math.max(0, Math.min(1, sw.stageT * sw.modeT * 1.8 - a * 0.2))
    readonly property bool isCurrent: sw.samePath(path, sw.currentWallpaper)
    // set by the ListView remove transition: the mask closes to nothing
    property real gone: 0

    // M3 carousel: every item has one height and one shape; only the mask width follows the keylines
    readonly property real maskW: sw.keyWidth(a) * (1 - (1 - enter) * (1 - enter)) * (1 - gone)
    readonly property real centerX: width / 2 - dist * sw.slotStride + (dist < 0 ? -1 : 1) * sw.keyCenter(a)
    // overlays fade with the mask width, so they are gone before the item gets too narrow for them
    function wFade(from, span) { return Math.max(0, Math.min(1, (maskW - from) / span)); }

    z: 100 - Math.round(a * 10)
    opacity: Math.min(1, enter * 2) * (1 - gone)

    Item {
        id: body
        x: card.centerX - width / 2 + card.shake
        y: (card.height - height) / 2
        width: card.maskW
        height: sw.cardHeight
        visible: width > 1.5

        Elevation {
            anchors.fill: frame
            radius: frame.radius
            level: card.isCenterCard ? 3 : 1
        }
        SpringValue {
            id: imgZoom
            target: cardMa.containsMouse && card.isCenterCard ? 1.04 : 1.0
            stiffness: 420
            ratio: 0.82
            epsilon: 0.001
            Component.onCompleted: value = target
        }

        ClippingRectangle {
            id: frame
            anchors.fill: parent
            radius: Math.min(Motion.shapeExtraLarge, width / 2)
            color: Colors.surface_container_high

            // the picture keeps the hero size and stays centred: the mask crops it as the item narrows
            Image {
                x: (parent.width - width) / 2
                width: sw.cardWidth
                height: parent.height
                scale: imgZoom.value
                visible: card.src !== ""
                source: card.src
                sourceSize: Qt.size(Math.round(sw.cardWidth * 1.25), Math.round(sw.cardHeight * 1.25))
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade { speed: "slow" } }
            }
            // sharper picture for online posts whose thumbnail is small, faded in over the thumbnail
            Image {
                x: (parent.width - width) / 2
                width: sw.cardWidth
                height: parent.height
                scale: imgZoom.value
                readonly property bool wanted: card.isOnline && (card.settled || (card.a <= 1.5 && sw.centerSettled)) && card.hires !== "" && card.hires !== card.thumb
                visible: wanted || opacity > 0
                source: wanted ? card.hires : ""
                sourceSize: Qt.size(Math.round(sw.cardWidth * 1.25), Math.round(sw.cardHeight * 1.25))
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                opacity: wanted && status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade { speed: "slow" } }
            }

            StateLayer {
                hovered: cardMa.containsMouse
                pressed: cardMa.pressed
                tint: Colors.on_surface
                radius: frame.radius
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
                        width: Math.min(implicitWidth, Math.max(0, card.maskW - 80))
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        role: "titleSmall"
                        color: dlOverlay.failed ? Colors.error : Colors.on_surface
                        text: dlOverlay.failed ? sw.downloadError : "Downloading… " + Math.round(sw.downloadProgress * 100) + "%"
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        opacity: dlOverlay.failed ? 1 : 0
                        Behavior on opacity { Fade {} }
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        text: "Click to retry"
                    }
                }
            }
        }

        // active wallpaper: a check pill that springs in from its corner ("Trying" on a trial)
        Rectangle {
            id: curPill
            // narrow items keep just the check, slivers drop it
            readonly property bool wide: card.maskW > 300
            // bind x directly rather than toggling anchors.left / anchors.horizontalCenter (which can briefly
            // overlap on a wide transition, causing QQuickAnchors to overwrite width and break the curW binding)
            x: wide ? 16 : (parent.width - width) / 2
            y: 16
            height: 36
            SpringValue {
                id: curW
                target: curPill.wide ? 12 + 20 + 6 + curLabel.implicitWidth + 16 : 36
                stiffness: 700
                ratio: 0.85
                epsilon: 0.5
                Component.onCompleted: value = target
            }
            width: curW.value
            clip: true
            radius: Motion.shapeFull
            color: card.isTrial ? Colors.tertiary : Colors.primary
            // on/off fades in time; the mask-width factor follows the slide frame by frame
            property real shownT: card.isCurrent ? 1 : 0
            Behavior on shownT { Fade {} }
            opacity: shownT * card.wFade(44, 24)
            visible: opacity > 0
            scale: curGrow.value
            transformOrigin: Item.TopLeft
            SpringValue { id: curGrow; target: card.isCurrent ? 1 : 0.6; stiffness: 800; ratio: 0.6; Component.onCompleted: value = target }

            Icon {
                SpringValue {
                    id: curIconX
                    target: curPill.wide ? 12 : 8
                    stiffness: 700
                    ratio: 0.85
                    epsilon: 0.5
                    Component.onCompleted: value = target
                }
                x: curIconX.value
                anchors.verticalCenter: parent.verticalCenter; name: card.isTrial ? "hourglass_bottom" : "check"; size: 20; color: card.isTrial ? Colors.on_tertiary : Colors.on_primary
            }
            StyledText {
                id: curLabel
                x: 12 + 20 + 6
                opacity: curPill.wide ? 1 : 0
                Behavior on opacity { Fade {} }
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                emphasized: true
                color: card.isTrial ? Colors.on_tertiary : Colors.on_primary
                text: card.isTrial ? "Trying" : "Current"
            }
        }

        // credit chip: source and post id; a click opens the post page
        Rectangle {
            id: creditChip
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            // on/off fades in time; the mask-width factor follows the slide frame by frame
            property real shownT: card.isOnline || (card.isTrial && card.postId !== "") ? 1 : 0
            Behavior on shownT { Fade {} }
            opacity: shownT * card.wFade(400, 80)
            visible: opacity > 0
            height: 32
            SpringValue {
                id: creditW
                target: onlineRow.implicitWidth + 24
                stiffness: 700
                ratio: 0.85
                epsilon: 0.5
                Component.onCompleted: value = target
            }
            width: creditW.value
            clip: true
            radius: Motion.shapeFull
            color: creditHover.hovered ? Colors.secondary_container : Colors.surface_container_highest
            Behavior on color { ColorFade {} }
            HoverHandler { id: creditHover }
            Row {
                id: onlineRow
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "public"; size: 18; color: creditHover.hovered ? Colors.on_secondary_container : Colors.primary }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    color: creditHover.hovered ? Colors.on_secondary_container : Colors.on_surface_variant
                    value: card.creditText
                }
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "open_in_new"; size: 16; color: creditHover.hovered ? Colors.on_secondary_container : Colors.on_surface_variant; visible: card.pageUrl !== "" }
            }
        }

        // favourite star: dim on the card in the middle, filled once starred; a click toggles it
        ShapeBadge {
            id: favBadge
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            width: 40
            height: 40
            readonly property bool shown: !card.isOnline && !card.isTrial && (card.fav || card.isCenterCard)
            // on/off fades in time; the mask-width factor follows the slide frame by frame
            property real shownT: shown ? 1 : 0
            Behavior on shownT { Fade {} }
            opacity: shownT * card.wFade(100, 40)
            visible: opacity > 0
            SpringValue {
                id: favScale
                target: favBadge.shown ? 1 : 0.5
                stiffness: 700
                ratio: 0.65
                epsilon: 0.002
                Component.onCompleted: value = target
            }
            scale: favScale.value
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
            SpringValue {
                id: armedScale
                target: card.armed ? 1 : 0.8
                stiffness: 750
                ratio: 0.6
                epsilon: 0.002
                Component.onCompleted: value = target
            }
            scale: armedScale.value
            Behavior on opacity { Fade {} }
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
            anchors.margins: 16
            height: 36
            width: palRow.implicitWidth + 20
            radius: Motion.shapeFull
            color: Qt.alpha(Colors.surface_container_highest, 0.92)
            // on/off fades in time; the mask-width factor follows the slide frame by frame
            property real shownT: card.isCenterCard && card.pal !== undefined && !card.armed ? 1 : 0
            Behavior on shownT { Fade {} }
            opacity: shownT * card.wFade(400, 80)
            visible: opacity > 0
            Row {
                id: palRow
                anchors.centerIn: parent
                spacing: 6
                Repeater {
                    model: sw.palRoles.length
                    // plain round dots: abstract shapes stay off parts this small (docs/m3e/README.md)
                    delegate: Rectangle {
                        id: dot
                        required property int index
                        width: 22
                        height: 22
                        radius: Motion.shapeFull
                        color: card.pal !== undefined ? (card.pal[sw.palRoles[dot.index]] ?? Colors.surface_container_highest) : Colors.surface_container_highest
                        // the dots pop in one after another when a palette arrives
                        readonly property bool want: card.pal !== undefined
                        property bool lit: want
                        onWantChanged: litDelay.restart()
                        Timer {
                            id: litDelay
                            interval: dot.index * Motion.short1
                            onTriggered: dot.lit = dot.want
                        }
                        SpringValue {
                            id: growSpring
                            target: dot.lit ? 1 : 0
                            stiffness: Motion.landingStiffness
                            ratio: Motion.landingRatio
                            epsilon: 0.001
                        }
                        scale: Math.max(0, growSpring.value)
                    }
                }
            }
        }

        // Gemini curation reason pill on the hero card
        Rectangle {
            id: reasonPill
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 16
            height: 36
            readonly property real maxW: Math.max(0, body.width - palPill.width - 48)
            width: Math.min(12 + 16 + 6 + reasonText.implicitWidth + 12, maxW)
            radius: Motion.shapeFull
            color: Qt.alpha(Colors.tertiary_container, 0.94)
            clip: true
            property real shownT: card.isCenterCard && card.aiPick && card.reason !== "" && !card.armed ? 1 : 0
            Behavior on shownT { Fade {} }
            opacity: shownT * card.wFade(460, 80)
            visible: opacity > 0 && width > 48
            Row {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "auto_awesome"
                    size: 16
                    color: Colors.on_tertiary_container
                }
                StyledText {
                    id: reasonText
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, reasonPill.maxW - 46))
                    elide: Text.ElideRight
                    role: "labelLarge"
                    emphasized: true
                    color: Colors.on_tertiary_container
                    text: card.reason
                }
            }
        }
    }

    MouseArea {
        id: cardMa
        x: body.x
        y: body.y
        width: body.width
        height: body.height
        visible: body.visible
        hoverEnabled: true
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
            if (mouse.button === Qt.RightButton)
                return;
            if (card.index !== sw.currentIndex)
                view.currentIndex = card.index;
            else if (card.isOnline)
                sw.downloadOnline(card.index);
            else
                sw.applyWallpaper(card.path, card.index);
        }
    }
}
