pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs
import qs.Components
import qs.Services

// Reusable Material 3 Expressive Editorial Artwork Card for Home, Explore, Library & Search.
// Supports three variants:
//   - "standard" : square artwork (shapeLarge 16 px) inside a flat tonal surface card (shapeExtraLarge 28 px)
//   - "artist"   : circular portrait (shapeFull) with centered name & subtitle
//   - "hero"     : full-bleed artwork (shapeExtraLarge 28 px) for the M3E Mask-Not-Scale Hero Carousel
// Zero layout shift on hover: hover only animates artwork scale (inside clip), surface tint, and quick-play FAB.
Item {
    id: card

    required property var pal
    required property var item
    property string variant: "standard" // "standard" | "artist" | "hero"
    property bool showSource: true
    property bool active: false
    property color restColor: pal.surface_container
    property color hoverColor: pal.surface_container_high
    // Hero parallax (AndroidX CarouselParallaxScrollEffect): artwork keeps heroArtWidth
    // inside the clip mask and glides by parallaxOffset instead of squishing as mask narrows.
    property real heroArtWidth: 400
    property real parallaxOffset: 0

    signal clicked()
    signal quickPlay()

    readonly property bool isArtist: variant === "artist" || (item && item.kind === "artist")
    readonly property bool isHero: variant === "hero"
    readonly property bool isYtm: item && item.source === "ytmusic"
    readonly property string titleText: item ? (item.name || item.title || "") : ""
    readonly property string _rawSub: item ? (item.subtitle || item.sub || item.artist || item.owner || "") : ""
    readonly property string subText: {
        const showSrc = showSource && !isArtist && Music.sourceFilter === "all" && !!item && !!item.source;
        const src = isYtm ? "YT Music" : "Spotify";
        if (!showSrc) return _rawSub;
        if (_rawSub && _rawSub.toLowerCase().indexOf(src.toLowerCase()) < 0)
            return _rawSub + " · " + src;
        return _rawSub || src;
    }
    readonly property string coverSource: item ? (item.cover || item.coverUrl || "") : ""
    readonly property bool hovered: cardHover.containsMouse || fabHover.containsMouse

    implicitWidth: isHero ? 400 : (isArtist ? 152 : 176)
    implicitHeight: isHero ? 264 : (isArtist ? 198 : 238)

    SpringValue {
        id: hoverT
        target: card.hovered ? 1 : 0
        stiffness: 420
        ratio: 0.78
        epsilon: 0.005
    }

    SpringValue {
        id: fabScale
        target: fabHover.pressed ? 0.92 : (fabHover.containsMouse ? 1.06 : 1.0)
        stiffness: 800
        ratio: 0.6
        epsilon: 0.002
        Component.onCompleted: value = 1.0
    }

    // ---- Background Card Surface (standard & artist) ----
    Elevation {
        opacity: (!card.isHero && card.hovered) ? 1.0 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "fast" } }
        anchors.fill: bg
        radius: bg.radius
        level: 1
    }

    Rectangle {
        id: bg
        anchors.fill: parent
        visible: !card.isHero
        radius: Motion.shapeExtraLarge
        color: card.active
               ? card.pal.primary_container
               : (card.hovered ? card.hoverColor : card.restColor)

        Behavior on color { ColorFade { speed: "fast" } }
    }

    // ---- Artwork Container ----
    Item {
        id: artBox
        anchors {
            top: parent.top
            topMargin: card.isHero ? 0 : 12
            horizontalCenter: parent.horizontalCenter
        }
        width: card.isHero ? parent.width : (parent.width - 24)
        height: card.isHero ? Math.max(0, parent.height - 54) : width

        // Artist portrait: real Android M3E ShapeMask morphing circle -> cookie9 on hover
        ShapeMask {
            anchors.fill: parent
            visible: card.isArtist
            source: card.coverSource
            shape: "circle"
            activeShape: "cookie9"
            active: card.hovered
            placeholder: card.pal.surface_container_highest

            Icon {
                anchors.centerIn: parent
                visible: !parent.loaded
                name: "person"
                filled: true
                size: 40
                color: card.pal.on_surface_variant
            }
        }

        // Standard & Hero covers: exact M3E shapeLarge (16 px) / shapeExtraLarge (28 px) rounded clip + spring zoom
        Item {
            anchors.fill: parent
            visible: !card.isArtist

            Elevation {
                visible: card.isHero
                anchors.fill: parent
                radius: Motion.shapeExtraLarge
                level: card.hovered ? 3 : 2
            }

            Rectangle {
                id: coverMask
                anchors.fill: parent
                radius: card.isHero ? Motion.shapeExtraLarge : Motion.shapeLarge
                visible: false
                layer.enabled: true
                layer.smooth: true
                layer.samples: 4
            }

            Rectangle {
                id: coverContent
                anchors.fill: parent
                color: card.pal.surface_container_highest
                clip: true
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: coverMask
                    maskThresholdMin: 0.45
                    maskSpreadAtMin: 0.25
                }

                Icon {
                    anchors.centerIn: parent
                    visible: coverImg.status !== Image.Ready
                    name: "music_note"
                    filled: true
                    size: card.isHero ? 56 : 40
                    color: card.pal.on_surface_variant
                }

                Image {
                    id: coverImg
                    width: card.isHero ? Math.max(parent.width, card.heroArtWidth) : parent.width
                    height: parent.height
                    x: card.isHero ? ((parent.width - width) / 2 + card.parallaxOffset) : 0
                    y: 0
                    source: card.coverSource
                    fillMode: Image.PreserveAspectCrop
                    // decode near the shown size (cards are 156-200 px, heroes wider), not the full cover
                    sourceSize: card.isHero ? Qt.size(720, 720) : Qt.size(400, 400)
                    asynchronous: true
                    cache: true
                    smooth: true
                    mipmap: true
                    scale: 1.0 + 0.055 * hoverT.value
                    transformOrigin: Item.Center
                }
            }
        }

        // Smoothly fade hero caption out as carousel mask narrows into a sliver (< 130 px).
        readonly property real heroCaptionAlpha: card.isHero ? Math.max(0, Math.min(1, (card.width - 130) / 70)) : 1.0

        // Quick-Play Floating Action Medallion (clean pop-in on hover; artwork stays unobstructed at rest)
        Rectangle {
            id: heroPlayFab
            anchors {
                right: parent.right
                bottom: parent.bottom
                rightMargin: card.isHero ? 12 : 10
                bottomMargin: card.isHero ? 12 : 10
            }
            width: card.isHero ? 48 : 42
            height: width
            radius: card.isHero ? Motion.shapeMedium : (width / 2)
            color: fabHover.containsMouse ? card.pal.primary : card.pal.primary_container
            opacity: card.isHero ? (card.width >= 150 ? hoverT.value : 0) : hoverT.value
            scale: (0.76 + 0.24 * hoverT.value) * fabScale.value
            visible: opacity > 0.02

            Behavior on color { ColorFade { speed: "fast" } }

            Icon {
                anchors.centerIn: parent
                name: "play_arrow"
                filled: true
                size: card.isHero ? 26 : 22
                color: fabHover.containsMouse ? card.pal.on_primary : card.pal.on_primary_container
            }

            MouseArea {
                id: fabHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    mouse.accepted = true;
                    card.quickPlay();
                }
            }

            Tooltip {
                text: "Play"
                hovered: fabHover.containsMouse
            }
        }
    }

    // ---- Title & Subtitle (clean editorial caption below artwork for all variants) ----
    Column {
        visible: artBox.heroCaptionAlpha > 0.02
        opacity: artBox.heroCaptionAlpha
        anchors {
            top: artBox.bottom
            topMargin: 10
            left: parent.left
            right: parent.right
            leftMargin: card.isHero ? 6 : 14
            rightMargin: card.isHero ? 6 : 14
        }
        spacing: 2

        StyledText {
            width: parent.width
            horizontalAlignment: card.isArtist ? Text.AlignHCenter : Text.AlignLeft
            text: card.titleText
            role: card.isHero ? "titleMedium" : "titleSmall"
            preset: card.isHero ? "editorial" : ""
            emphasized: true
            active: card.hovered
            color: card.active ? card.pal.on_primary_container : card.pal.on_surface
            elide: Text.ElideRight
            maximumLineCount: 1
        }
        StyledText {
            width: parent.width
            visible: card.subText !== ""
            horizontalAlignment: card.isArtist ? Text.AlignHCenter : Text.AlignLeft
            text: card.subText
            role: "bodySmall"
            color: card.active ? card.pal.on_primary_container : card.pal.on_surface_variant
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }

    // Card click / hover handler (below quick-play FAB)
    MouseArea {
        id: cardHover
        anchors.fill: parent
        z: -1
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: card.clicked()
    }
}
