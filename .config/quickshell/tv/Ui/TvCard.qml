import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// One card of a TV row. The shape follows the content (TvMetrics.cards: wide 16:9, poster 2:3, square cover,
// round app tile). Focus is TV-Material's: scale 1.1 on the fast spatial spring, a level-3 lift and corners
// 16 → 28, no border; the caption shows under the focused card only (a `tile` always shows its title, two lines,
// and byline, like YouTube's grid; focus makes the title emphasized). OK held squeezes it to 1.04 and corners 12.
// The layout size never changes (focus only scales), so the row doesn't reflow.
Item {
    id: card

    property var item: ({})
    property string shape: "wide"
    property bool focused: false
    property bool pressed: false
    // the focused one tells TvState where the focus is (the mini player stashes itself off a card under it)
    onFocusedChanged: if (focused) TvState.focusedCard = card; else if (TvState.focusedCard === card) TvState.focusedCard = null
    Component.onCompleted: if (focused) TvState.focusedCard = card
    Component.onDestruction: if (TvState.focusedCard === card) TvState.focusedCard = null
    // OK held (pressed) or the mouse held down on the focused card: the press squeeze
    readonly property bool _down: pressed || focused && tap.pressed
    // another card of this row has the focus
    property bool dimmed: false
    signal hovered
    signal clicked

    readonly property var _m: TvMetrics.card(shape)
    readonly property bool _app: shape === "app"
    readonly property bool _tile: shape === "tile"
    // a book standing on the Manga tab's shelf: it grows up from the plank and tips its top towards you on focus
    // (pulled out of the shelf), book corners (12 → 16), a shaded spine on the left
    readonly property bool _shelf: shape === "shelf"
    // 16:9 art: progress bar, length badge, narrow posters, spreads
    readonly property bool _wide: shape === "wide" || shape === "banner" || _tile
    // a poster in a 16:9 card: a blurred, darkened copy fills it (decoded tiny and scaled up, no shader) and the
    // crisp poster stands on the right, like the backdrop's narrow art
    readonly property bool _narrow: _wide && !!item.thumbNarrow
    // a YouTube channel (search results): its avatar, round, over a blurred copy; it morphs to a cookie on focus, as
    // on the YouTube page's channel strip
    readonly property bool _chan: _wide && !!item.ytChannel
    // a manga volume being read: the open spread (page thumbs left to right), the fill behind the cover
    readonly property var _spread: _wide && item.spread ? item.spread : null
    // a cover cropped to an M3E shape (item.artShape; music: a playlist's own shape, an artist's circle) that morphs
    // on focus (to item.artFocus, else a record's circle) instead of the rounded face and its lift
    readonly property bool _shaped: !!item.artShape
    width: _m.w
    height: _m.h

    SpringValue {
        id: grow
        target: card.focused ? (card._down ? TvMetrics.pressScale : TvMetrics.focusScale) : 1
        stiffness: 800
        ratio: 0.6
        epsilon: 0.0005
    }
    SpringValue {
        id: corner
        target: card._shelf ? (card.focused && !card._down ? Motion.shapeLarge : Motion.shapeMedium)
            : card.focused ? (card._down ? TvMetrics.pressRadius : TvMetrics.focusRadius) : TvMetrics.restRadius
        stiffness: 800
        ratio: 0.8
        epsilon: 0.05
    }
    // a franchise stack's fan: 0 stacked, 1 fanned out (focus)
    SpringValue {
        id: fan
        target: card.focused && !card._down ? 1 : 0
        stiffness: 420
        ratio: 0.7
        epsilon: 0.002
    }
    // the shelf book's pull: 0 standing, 1 pulled out (tipped and raised)
    SpringValue {
        id: pull
        target: card._shelf && card.focused ? (card._down ? 0.4 : 1) : 0
        stiffness: 600
        ratio: 0.65
        epsilon: 0.002
    }

    opacity: dimmed ? TvMetrics.dimOthers : 1
    Behavior on opacity { Fade {} }

    Item {
        id: face
        width: card.width
        height: card.height
        scale: grow.value
        // grow from the middle of the card, so neighbours keep their gaps on both sides (a book from the plank)
        transformOrigin: card._shelf ? Item.Bottom : Item.Center
        transform: Rotation {
            origin.x: card.width / 2
            origin.y: card.height
            axis { x: 1; y: 0; z: 0 }
            angle: -10 * pull.value
        }
        z: 1

        // a franchise poster (item.stack > 1): the next covers stand behind it, hidden at rest (a calm row); focus
        // slides them out flat to the right, each a step smaller (no tilt; the caption names the count)
        Repeater {
            model: (card.shape === "poster" || card.shape === "cover") && (card.item.stack || 0) > 1 ? Math.min(2, card.item.stack - 1) : 0
            Item {
                id: plate
                required property int index
                readonly property int n: index + 1
                width: card.width
                height: card.height
                z: -n
                opacity: fan.value
                visible: opacity > 0.01
                scale: 1 - 0.08 * n
                // shrunk from its right edge, so at rest it hides behind the card; focus slides it out to the right
                transformOrigin: Item.Right
                transform: Translate { x: 16 * plate.n * fan.value }
                Elevation {
                    anchors.fill: parent
                    level: 1
                    radius: corner.value
                }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: corner.value
                    color: Colors.surface_container_highest
                    Image {
                        anchors.fill: parent
                        source: (card.item.stackArt || [])[plate.index] || ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize: Qt.size(card.width, card.height)
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: Colors.scrim
                        opacity: 0.22 * plate.n
                    }
                }
            }
        }

        TvShapeArt {
            visible: card._shaped
            anchors.fill: parent
            source: card._shaped ? card.item.thumb || "" : ""
            restShape: card.item.artShape || "circle"
            focusShape: card.item.artFocus || "circle"
            active: card.focused
            glyph: card.item.glyph || "image"
            sourceSize: Math.round(card.width * 1.25)
        }
        Elevation {
            visible: !card._shaped
            anchors.fill: parent
            level: card.focused ? 3 : 0
            radius: card._app ? width / 2 : corner.value
        }
        ClippingRectangle {
            id: clip
            visible: !card._shaped
            anchors.fill: parent
            radius: card._app ? width / 2 : corner.value
            color: Colors.surface_container_high

            // placeholder (and the app tile's icon); an episode waiting for its frame shows its number
            Icon {
                anchors.centerIn: parent
                name: card.item.glyph || "image"
                size: card._app ? 64 : 48
                color: card._app ? Colors.on_surface : Colors.on_surface_variant
                visible: card._app || !card._chan && !card.item.numeral && !card.item.centerIcon && art.status !== Image.Ready
            }
            // item.centerIcon: a small picture (a game with only its 128 px icon) sits in the middle at its own size
            // instead of being blown up to fill the card
            Image {
                anchors.centerIn: parent
                width: 96
                height: 96
                source: card.item.centerIcon || ""
                visible: !!card.item.centerIcon
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                sourceSize: Qt.size(128, 128)
            }
            StyledText {
                anchors.centerIn: parent
                role: "displayMedium"
                preset: "hero"
                emphasized: true
                color: Colors.on_surface_variant
                text: card.item.numeral || ""
                opacity: !!card.item.numeral && art.status !== Image.Ready ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "default" } }
            }
            // a poster in a 16:9 card: a blurred, darkened copy fills it (decoded small and blurred with MultiEffect)
            // and the crisp poster stands on the right (or centered when square), like the backdrop's narrow art
            Image {
                id: art
                anchors.fill: parent
                source: card._app ? "" : (card.item.thumb || "")
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                sourceSize: card._narrow || card._chan ? Qt.size(160, 90) : Qt.size(card.width * 1.25, card.height * 1.25)
                layer.enabled: card._narrow || card._chan
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1
                    blurMax: 48
                    autoPaddingEnabled: false
                }
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade { speed: "default" } }
            }
            // a manga volume being read: the open spread, sharp, fills the card behind the cover instead of the
            // blurred cover; it fades in once every page has decoded
            Row {
                id: spreadRow
                // by value: a refresh hands over an equal spread in a new array, which must not rebuild the pages
                readonly property string _pagesKey: card._spread ? card._spread.pages.join("\n") : ""
                readonly property var pages: _pagesKey ? _pagesKey.split("\n") : []
                readonly property real _sum: card._spread ? (card._spread.aspects || []).reduce((x, y) => x + y, 0) || 1 : 1
                // itemAt() isn't watched: without this tick a check made while the pages were being (re)built read
                // no items and stayed false for good, and the spread faded back to the blurred cover
                property int _built: 0
                readonly property bool ready: {
                    _built;
                    if (pages.length === 0 || pageRep.count !== pages.length)
                        return false;
                    for (let i = 0; i < pageRep.count; i++)
                        if (!pageRep.itemAt(i) || !pageRep.itemAt(i).ok)
                            return false;
                    return true;
                }
                anchors.centerIn: parent
                // cover the card: the spread is narrower than 16:9, so it fills the width and crops top and bottom
                height: Math.max(parent.height, parent.width / _sum)
                visible: opacity > 0.01
                opacity: ready ? 1 : 0
                Behavior on opacity { Fade { speed: "default" } }
                Repeater {
                    id: pageRep
                    model: spreadRow.pages
                    onItemAdded: spreadRow._built++
                    onItemRemoved: spreadRow._built++
                    Image {
                        required property string modelData
                        required property int index
                        readonly property bool ok: status === Image.Ready
                        height: spreadRow.height
                        width: Math.ceil(height * ((card._spread.aspects || [])[index] || 0.7))
                        source: modelData
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        sourceSize: Qt.size(width * 1.25, height * 1.25)
                    }
                }
            }
            Rectangle {
                anchors.fill: parent
                visible: card._narrow || card._chan
                color: Colors.scrim
                // over the cover's blur: 35 %; over a sharp spread: light at rest, a touch deeper on focus
                opacity: 0.35 + (0.12 + 0.14 * lift.value - 0.35) * inset.value
            }
            // the poster on the right. Over a manga spread it floats: inset 12 px with concentric corners and a
            // shadow, like a book lying on the open pages; it springs there from flush once the pages are in, and
            // on focus it lifts 6 px and grows 1.06
            SpringValue {
                id: inset
                target: spreadRow.ready ? 1 : 0
                stiffness: 380
                ratio: 0.7
                epsilon: 0.002
            }
            SpringValue {
                id: lift
                target: card.focused ? (card._down ? 0.4 : 1) : 0
                stiffness: 800
                ratio: 0.6
                epsilon: 0.002
            }
            Item {
                id: posterBox
                visible: card._narrow
                readonly property bool _square: !card._spread && (card.item.posterAspect || 2 / 3) >= 0.95
                readonly property real _pad: _square ? 10 : 12 * inset.value
                readonly property real _r: _square
                    ? Math.max(Motion.shapeSmall, corner.value - 10)
                    : Math.max(Motion.shapeSmall, corner.value - 12) * inset.value
                height: parent.height - 2 * _pad
                width: Math.round(height * (card.item.posterAspect || 2 / 3))
                x: _square ? Math.round((parent.width - width) / 2) : parent.width - width - _pad
                y: _pad
                transform: Translate { y: -6 * lift.value * inset.value }
                scale: 1 + 0.06 * lift.value * inset.value
                transformOrigin: Item.Center

                Elevation {
                    anchors.fill: parent
                    visible: posterBox._square || inset.value > 0.01
                    opacity: posterBox._square ? 1 : inset.value
                    level: card.focused ? 3 : 2
                    radius: posterBox._r
                }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: posterBox._r
                    color: "transparent"
                    Image {
                        anchors.fill: parent
                        source: card._narrow ? (card.item.thumb || "") : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize: Qt.size(width * 1.25, height * 1.25)
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                }
            }
            TvShapeArt {
                visible: card._chan
                anchors.centerIn: parent
                width: Math.round(parent.height * 0.72)
                height: width
                source: card._chan ? card.item.thumb || "" : ""
                restShape: "circle"
                focusShape: "cookie9"
                active: card.focused
                glyph: "person"
                sourceSize: 176
            }
            // the book's spine: a flat tonal band down the left edge
            Rectangle {
                visible: card._shelf
                width: 6
                height: parent.height
                color: Qt.alpha(Colors.scrim, 0.28)
            }
            // item.onCardTitle (the Anime library): solid M3E tonal footer band for legible title
            Rectangle {
                visible: !!card.item.onCardTitle
                anchors.bottom: parent.bottom
                width: parent.width
                height: 64
                color: Qt.alpha(Colors.surface_container_lowest, 0.84)
                StyledText {
                    x: 20
                    width: parent.width - 40
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleLarge"
                    emphasized: true
                    jp: !!card.item.jp
                    text: card.item.title || ""
                    color: Colors.on_surface
                    elide: Text.ElideRight
                }
            }
            // local heart medallion on hearted anime/franchise library cards (top-left, springs in on toggle)
            readonly property bool _hearted: (card.item.kind === "anime" || card.item.kind === "franchise")
                && !String(card.item.key || "").startsWith("ep:")
                && !String(card.item.key || "").startsWith("pt:")
                && TvGuide.itemFavorite(card.item)
            SpringValue {
                id: heartPop
                target: clip._hearted ? 1 : 0
                stiffness: clip._hearted ? 580 : 680
                ratio: clip._hearted ? 0.54 : 0.9
                epsilon: 0.002
            }
            ShapeIcon {
                visible: heartPop.value > 0.01
                opacity: Math.min(1, heartPop.value * 1.4)
                scale: heartPop.value
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: 10
                width: 34
                height: 34
                shape: "heart"
                iconShown: false
                color: Colors.tertiary
            }
            // a volume read to the end, an episode or a part watched
            Rectangle {
                visible: card._shelf && !!card.item.finished || card._wide && !!card.item.watched
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                width: 32
                height: 32
                radius: width / 2
                color: TvState.accentContainer
                Icon {
                    anchors.centerIn: parent
                    name: "check"
                    size: 20
                    color: TvState.onAccentContainer
                }
            }
            // 4 px progress along the bottom (16:9 cards, books being read)
            Rectangle {
                visible: (card._wide || card._shelf) && (card.item.progress ?? -1) > 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 4
                color: Qt.alpha(Colors.surface, 0.6)
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, card.item.progress ?? 0))
                    height: parent.height
                    color: TvState.accent
                }
            }
            // length badge (dark translucent cinematic pill, no inverse_surface flash)
            Rectangle {
                visible: card._wide && (card.item.duration || "") !== ""
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 10
                width: badge.implicitWidth + 14
                height: 22
                radius: Motion.shapeExtraSmall
                color: Qt.alpha(Colors.surface_container_lowest, 0.86)
                StyledText {
                    id: badge
                    anchors.centerIn: parent
                    role: "labelSmall"
                    preset: "clock"
                    emphasized: true
                    color: Colors.on_surface
                    text: card.item.duration || ""
                }
            }
            // M3E StateLayer over the card face (focus, hover, press)
            StateLayer {
                tint: Colors.on_surface
                focused: card.focused
                hovered: cardHover.hovered
                pressed: card._down
            }
        }
    }

    // app tiles carry their name; other cards show a caption only while focused
    Column {
        id: caption
        readonly property bool on: card._app || card._tile || card.focused
        x: card._app ? (card.width - width) / 2 : 0
        // an app's name and a tile's caption ride the focus growth (18 px under the face); a focus caption sits
        // under the fully grown card
        // a book's caption sits under the plank
        y: card._shelf ? card.height + TvMetrics.plankH + 14
            : card._app || card._tile ? card.height * (1 + (grow.value - 1) / 2) + 18 : card.height * (1 + TvMetrics.focusScale) / 2 + 16
        // an app's name keeps to its slot (tile + the gap), so long names elide instead of meeting the next one
        width: card._app ? card.width + TvMetrics.cardGap - 8 : card._tile ? card.width : Math.max(card.width * TvMetrics.focusScale, 360)
        spacing: 4
        opacity: on ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }
        transform: Translate { y: rise.value }
        SpringValue {
            id: rise
            target: caption.on ? 0 : -6
            stiffness: 800
            ratio: 0.8
        }

        StyledText {
            visible: card._tile
            width: parent.width
            role: "titleMedium"
            emphasized: card.focused
            jp: !!card.item.jp
            text: card.item.title || ""
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: Colors.on_surface
        }
        StyledText {
            visible: card._tile
            width: parent.width
            role: "labelLarge"
            color: card.focused ? Colors.on_surface : Colors.on_surface_variant
            opacity: card.focused ? 0.85 : 0.78
            text: card.item.byline || card.item.detail || ""
            elide: Text.ElideRight
        }
        StyledText {
            visible: !card._tile && !card.item.onCardTitle
            width: parent.width
            role: "labelLarge"
            emphasized: card.focused
            jp: !!card.item.jp
            text: card._app ? card.item.title || "" : card.item.caption || card.item.title || ""
            elide: Text.ElideRight
            horizontalAlignment: card._app ? Text.AlignHCenter : Text.AlignLeft
            color: card.focused || !card._app ? Colors.on_surface : Colors.on_surface_variant
        }
        StyledText {
            visible: !card._app && !card._tile
            width: parent.width
            role: card.item.onCardTitle ? "labelLarge" : "labelMedium"
            color: Colors.on_surface_variant
            text: card.item.detail || ""
            elide: Text.ElideRight
        }
    }

    HoverHandler {
        id: cardHover
        // every move over the card asks (the stage's pointer guard decides)
        onPointChanged: if (hovered && !card.focused) card.hovered()
    }
    TapHandler {
        id: tap
        gesturePolicy: TapHandler.WithinBounds
        onTapped: card.clicked()
    }
}
