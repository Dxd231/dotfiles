pragma Singleton
import QtQuick
import qs

// TV's measurements (1920×1080, the 10-foot spec in docs/m3e/surfaces/tv.md "TV"). Every number the Ui/ parts place things
// with comes from here, so the look can be tuned in one file.
QtObject {
    // safe area: rows start at safeX and run off the right edge
    readonly property int safeX: 64
    readonly property int safeTop: 32
    readonly property int barH: 56
    // the hero's title line (full hero), its text column's share of the width
    readonly property int heroTop: 220
    readonly property real heroWidth: 0.46
    // the focused row's label top
    readonly property int pinY: 600
    // the compact hero's last line sits this far above the pinned row
    readonly property int compactGap: 36

    readonly property int labelGap: 16
    readonly property int cardGap: 24
    readonly property int rowGap: 40
    readonly property real rowBelow: 0.6

    // card shapes: wide 16:9, poster 2:3, square cover, round app tile; tile = the YouTube grid's 16:9 (four
    // across, its caption always under it)
    readonly property var cards: ({
        wide: { w: 320, h: 180 },
        tile: { w: 408, h: 230 },
        poster: { w: 160, h: 240 },
        // the Anime tab's library: a bigger 2:3 poster, about seven across
        cover: { w: 200, h: 300 },
        // the Anime tab's library since 2026-11-15: 16:9 banner art, about four across (TV landscape cards)
        banner: { w: 400, h: 225 },
        square: { w: 200, h: 200 },
        app: { w: 120, h: 120 },
        // the Manga tab's shelf: a 2:3 cover standing on the plank
        shelf: { w: 176, h: 264 }
    })
    // the shelf's plank under the covers
    readonly property int plankH: 14
    function card(shape) { return cards[shape] || cards.wide; }
    // the caption under the focused card (labelLarge + labelMedium and their gap)
    readonly property int captionH: 52
    // app tiles always carry their name under the circle
    readonly property int appNameH: 32
    // a tile's caption (titleMedium on two lines + labelLarge and the gaps)
    readonly property int tileCaptionH: 96

    // focus: TV-Material's 1.1 scale, a level-3 lift, corners one step up
    readonly property real focusScale: 1.1
    readonly property real pressScale: 1.04
    readonly property int restRadius: Motion.shapeLarge
    readonly property int focusRadius: Motion.shapeExtraLarge
    readonly property int pressRadius: Motion.shapeMedium
    readonly property real dimOthers: 0.85

    // narrow art: the crisp poster on the right
    readonly property int posterH: 520
    readonly property int posterRight: 1856
    readonly property int posterTop: 112

    // the mini player (G4 picture-in-picture): 16:9 in the bottom-right corner, its edges this far in
    readonly property int miniW: 480
    readonly property int miniH: 270
    readonly property int miniMargin: 64

    // the details page's list
    readonly property int listRowH: 72
    readonly property int listGap: 2
    readonly property int listWidth: 880
}
