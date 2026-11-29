import QtQuick
import qs
import qs.Components
import qs.Services

// One TV section on screen: the host of the section's page. A tab with a layout of its own names its page in
// `pages`; the rest use TvRowsPage (hero + rows). A tab change cross-fades the page with a 24 px slide in the
// direction of travel; the hero (and the backdrop, which reads heroItem) changes to the new section's item at the
// swap, with its page, not while the old one leaves. While its page is the one on screen, the page's navigator
// (if any) drives the keys (TvState.nav).
//
// A page gets `section`, `heroItem` and `enter` (bound where its Component is declared, below), and may expose: `nav` (see TvState.nav), `backdropCompact` (the
// art steps back), `backdropDeep` (wide art blurs too), `backdrop: false` (no full-bleed art behind it; the blurred wallpaper instead) and `art` (an item-like
// object with the backdrop fields to show instead of the hero item's).
Item {
    id: sec

    property bool enter: true

    // the section on screen: it trails TvState.section by the fade-out, so the old page leaves before the new comes
    property string showing: TvState.section
    // the item the hero shows: TvState.item, held through a tab change until the swap, and while the pointer
    // drives (a hovered card shows its focus only: the hero and the backdrop don't swap under the pointer)
    property var heroItem: TvState.item
    function _followItem() {
        if (sec.showing === TvState.section && !TvState.pointerMode)
            sec.heroItem = TvState.item;
    }
    Connections {
        target: TvState
        function onItemChanged() { sec._followItem(); }
        function onPointerModeChanged() { sec._followItem(); }
    }

    // section → page Component, filled in phase by phase (R1 home, R2 youtube, R3 manga, R4 anime, …)
    readonly property var pages: ({ home: homePage, youtube: youtubePage, anime: animePage, manga: mangaPage, music: musicPage, games: gamesPage })

    readonly property var page: loader.item
    // what the backdrop shows: the page's own art, else the hero item's
    readonly property var art: page && page.art !== undefined ? page.art : heroItem
    readonly property bool viewCompact: !!page && !!page.backdropCompact
    readonly property bool viewDeep: !!page && !!page.backdropDeep
    readonly property bool backdrop: !page || page.backdrop !== false
    Binding {
        target: TvState
        property: "nav"
        value: sec.showing === TvState.section && sec.page && sec.page.nav ? sec.page.nav : null
    }

    SpringValue {
        id: slide
        stiffness: 380
        ratio: 0.8
        epsilon: 0.2
    }
    property real fadeK: 1
    Behavior on fadeK { Fade {} }
    Connections {
        target: TvState
        function onSectionChanged() {
            sec.fadeK = 0;
            slide.target = -24 * TvState.sectionDir;
            swap.restart();
        }
    }
    Timer {
        id: swap
        interval: Motion.expressiveFastEffectsDuration
        onTriggered: {
            sec.showing = TvState.section;
            sec.heroItem = TvState.item;
            slide.jump(24 * TvState.sectionDir);
            slide.target = 0;
            sec.fadeK = 1;
        }
    }

    Component {
        id: rowsPage
        TvRowsPage {
            section: sec.showing
            heroItem: sec.heroItem
            enter: sec.enter
        }
    }
    Component {
        id: homePage
        TvHomePage {
            section: sec.showing
            heroItem: sec.heroItem
            enter: sec.enter
        }
    }
    Component {
        id: youtubePage
        TvYouTubePage {
            section: sec.showing
            heroItem: sec.heroItem
            enter: sec.enter
        }
    }
    Component {
        id: animePage
        TvAnimePage {
            section: sec.showing
            heroItem: sec.heroItem
            enter: sec.enter
        }
    }
    Component {
        id: mangaPage
        TvMangaPage {
            section: sec.showing
            heroItem: sec.heroItem
            enter: sec.enter
        }
    }
    Component {
        id: musicPage
        TvMusicPage {
            section: sec.showing
            heroItem: sec.heroItem
            enter: sec.enter
        }
    }
    Component {
        id: gamesPage
        TvGamesPage {
            section: sec.showing
            heroItem: sec.heroItem
            enter: sec.enter
        }
    }
    Loader {
        id: loader
        anchors.fill: parent
        opacity: sec.fadeK
        transform: Translate { x: slide.value }
        // every page Component is declared here with the same three bindings as rowsPage
        sourceComponent: sec.pages[sec.showing] || rowsPage
    }
}
