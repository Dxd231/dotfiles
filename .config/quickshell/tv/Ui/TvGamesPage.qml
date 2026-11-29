import QtQuick
import qs
import qs.Components
import qs.Services
import "../Services/Library.js" as Lib

// The Games tab's own page (U6, plan let-s-begin-the-tv-streamed-pebble.md; user picks 2026-11-16): a banner hero
// over one shelf. The hero is the game the shelf's focus last rested on (keys, wheel, clicks; hover only focuses):
// its hero art full-bleed (the backdrop), its logo (else the title), "last played · play time · kind", and Play
// (filled) + Details pills. The shelf: 2:3 box art sorted by last played, an Add game card at the end. OK on a card
// opens the details page (Play is one more press there); OK on Add game opens the add page. A hero change
// cross-fades the art (the backdrop's own fade) while the logo and the lines swap with a small spring rise.
Item {
    id: pg

    // the page contract (TvSection)
    property string section: "games"
    property var heroItem: null
    property bool enter: true
    readonly property var nav: pg

    // ---- data ----
    readonly property var addCard: ({
        key: "game:add", kind: "gameAddCard", title: "Add game", caption: "Add game", detail: "From a folder",
        glyph: "add", thumb: "", pills: []
    })
    // box art: the cover, else a wide banner cropped; a game with only its icon shows it small in the middle
    readonly property var games: TvGames.items.map(it => {
        const iconOnly = !it.poster && (!it.thumb || it.thumb === it.icon);
        return Object.assign({}, it, { thumb: iconOnly ? "" : it.poster || it.thumb, thumbNarrow: false, centerIcon: iconOnly ? it.icon : "" });
    })
    readonly property var shelf: ({ key: "games", title: "Your games", shape: "cover", items: games.concat([addCard]) })
    readonly property var cards: shelf.items

    // ---- navigator (TvState.nav) ----
    // spot: hero (act = the pill) | row (col)
    property string spot: "row"
    property int act: 0
    property int col: 0
    readonly property int _col: Math.min(col, cards.length - 1)
    readonly property bool keys: TvState.zone === "rows" && !TvState.page && TvState.nav === pg
    readonly property var item: spot === "row" ? cards[_col] || null : shown
    readonly property bool atStart: spot === "row" && _col === 0
    // the hero's pills for the shown card: a game has Play + Details, the Add card one Add game pill
    readonly property var acts: !shown ? [] : shown.kind === "gameAddCard" ? ["add"] : ["play", "details"]
    onActsChanged: act = Math.min(act, Math.max(0, acts.length - 1))
    function toStart() {
        spot = "row";
        act = 0;
        col = 0;
        _follow(true);
    }
    function move(dir) {
        if (spot === "hero") {
            if (dir === "left")
                act = Math.max(0, act - 1);
            else if (dir === "right")
                act = Math.min(acts.length - 1, act + 1);
            else if (dir === "down")
                spot = "row";
            else
                return false;
        } else {
            if (dir === "left")
                col = Math.max(0, _col - 1);
            else if (dir === "right")
                col = Math.min(cards.length - 1, _col + 1);
            else if (dir === "up" && acts.length) {
                spot = "hero";
                act = 0;
            } else
                return false;
        }
        _follow(true);
        return true;
    }
    function ok() {
        if (spot === "hero")
            heroAct(acts[act]);
        else if (item)
            _open(item);
    }
    function heroAct(a) {
        if (!shown)
            return;
        if (a === "play")
            TvState.playGame(shown);
        else if (a === "details")
            TvState.openDetails(shown);
        else if (a === "add")
            TvState.openGameAdd("", "");
    }
    function _open(it) {
        if (it.kind === "gameAddCard")
            TvState.openGameAdd("", "");
        else
            TvState.openDetails(it);
    }
    // the pointer: s = "hero" (i = the pill) or "row" (i = the card); hover focuses, click acts
    function point(s, i, press) {
        if (TvState.page)
            return;
        if (!press && !TvState.pointerLive())
            return;
        spot = s;
        if (s === "hero")
            act = i;
        else
            col = i;
        TvState.zone = "rows";
        if (press) {
            _follow(true);
            ok();
        }
    }

    // ---- what the hero shows: the card the keys, wheel or a click left the focus on (never hover) ----
    property string shownKey: ""
    readonly property var shown: cards.find(c => c.key === shownKey) || cards[0] || null
    function _follow(force) {
        if (!force && TvState.pointerMode)
            return;
        if (spot === "row" && cards[_col])
            shownKey = cards[_col].key;
    }
    on_ColChanged: _follow(false)
    Component.onCompleted: _follow(true)
    readonly property var art: shown && shown.kind !== "gameAddCard" && shown.backdrop ? shown : null

    readonly property bool _isGame: !!shown && shown.kind !== "gameAddCard"
    readonly property string kicker: !shown ? ""
        : !_isGame ? "Your games"
        : shown.played > 0 ? "Last played " + Lib.ago(shown.played, Date.now() / 1000)
        : "Not played yet"
    readonly property string info: !shown ? ""
        : !_isGame ? "Pick a folder on your games disk"
        : [shown.seconds > 0 ? TvGames._hours(shown.seconds) : "", shown.pills[0] || "",
           (shown.genres || []).slice(0, 2).join(", ")].filter(s => !!s).join("  ·  ")
    function _isJp(s) { return /[぀-ヿ一-鿿]/.test(s || ""); }

    // ---- hero: kicker, logo (or title), info line, pills; bottom-aligned 48 px over the shelf's label ----
    Item {
        id: hero
        anchors.fill: parent
        visible: !!pg.shown
        Appear { shown: pg.enter; lift: 16; from: 0.98; frameSpring: true }

        // the logo block swaps on the game: fade out, then the new one rises 16 px on a spring
        property var headItem: pg.shown
        property real headK: 1
        SpringValue {
            id: rise
            stiffness: 380
            ratio: 0.8
            epsilon: 0.2
        }
        Connections {
            target: pg
            function onShownChanged() {
                if (!hero.headItem || !pg.shown || !hero.visible) {
                    hero.headItem = pg.shown;
                    return;
                }
                if (hero.headItem.key !== pg.shown.key)
                    headSwap.restart();
            }
        }
        SequentialAnimation {
            id: headSwap
            NumberAnimation { target: hero; property: "headK"; to: 0; duration: 90; easing.type: Easing.InQuad }
            ScriptAction {
                script: {
                    hero.headItem = pg.shown;
                    rise.value = 16;
                    rise.fling(0, 0);
                }
            }
            NumberAnimation { target: hero; property: "headK"; to: 1; duration: 220; easing.type: Easing.OutQuad }
        }

        Column {
            id: text
            x: TvMetrics.safeX
            y: TvMetrics.pinY - 48 - height
            width: Math.round(pg.width * TvMetrics.heroWidth)
            spacing: 12

            SwapText {
                role: "titleMedium"
                emphasized: true
                color: TvState.accent
                width: parent.width
                elide: Text.ElideRight
                value: pg.kicker
            }
            Item {
                id: head
                width: parent.width
                readonly property var it: hero.headItem
                readonly property bool useLogo: !!it && !!it.logo && logo.status !== Image.Error
                height: useLogo ? Math.max(1, Math.min(180, logo.paintedHeight)) : title.implicitHeight
                opacity: hero.headK
                transform: Translate { y: rise.value }

                Image {
                    id: logo
                    width: Math.min(parent.width, 640)
                    height: 180
                    source: head.it && head.it.logo ? head.it.logo : ""
                    fillMode: Image.PreserveAspectFit
                    horizontalAlignment: Image.AlignLeft
                    verticalAlignment: Image.AlignBottom
                    anchors.bottom: parent.bottom
                    sourceSize: Qt.size(1280, 360)
                    asynchronous: true
                    smooth: true
                    visible: head.useLogo
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { Fade { speed: "default" } }
                }
                StyledText {
                    id: title
                    visible: !head.useLogo
                    anchors.bottom: parent.bottom
                    width: parent.width
                    role: "displayMedium"
                    preset: "hero"
                    emphasized: true
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    jp: head.it ? !!head.it.jp || pg._isJp(head.it.title) : false
                    text: head.it ? head.it.title || "" : ""
                }
            }
            SwapText {
                role: "titleMedium"
                color: Colors.on_surface_variant
                width: parent.width
                elide: Text.ElideRight
                jp: pg._isJp(value)
                value: pg.info
            }
            Item { width: 1; height: 4 }
            Row {
                spacing: 16
                Repeater {
                    model: pg.acts
                    TvPill {
                        id: actPill
                        required property string modelData
                        required property int index
                        filled: index === 0
                        // the loading screen grows out of Play
                        onFocusedChanged: if (focused && modelData === "play") TvState.playPill = actPill
                        icon: modelData === "play" ? (TvGames.running && pg.shown && TvGames.running.item.key === pg.shown.key ? "resume" : "play_arrow")
                            : modelData === "details" ? "info" : "add"
                        text: modelData === "play" ? (TvGames.running && pg.shown && TvGames.running.item.key === pg.shown.key ? "Back to game" : "Play")
                            : modelData === "details" ? "Details" : "Add game"
                        focused: pg.keys && pg.spot === "hero" && pg.act === index
                        pressed: focused && TvState.pressing
                        onHovered: pg.point("hero", index, false)
                        onClicked: pg.point("hero", index, true)
                    }
                }
            }
        }
    }

    // ---- the shelf: its label at pinY; it slides in 240 px from the right once on entering the tab ----
    Item {
        id: shelfBox
        y: TvMetrics.pinY
        width: pg.width
        height: r.height
        opacity: 1 - slideIn.value / 480
        transform: Translate { x: slideIn.value }
        SpringValue {
            id: slideIn
            stiffness: 380
            ratio: 0.85
            epsilon: 0.3
        }
        Timer {
            id: slideWait
            interval: 160
            onTriggered: slideIn.target = 0
        }
        function replay() {
            slideIn.jump(240);
            slideWait.restart();
        }
        Component.onCompleted: if (pg.enter) replay()
        Connections {
            target: pg
            function onEnterChanged() { if (pg.enter) shelfBox.replay(); }
        }

        TvRow {
            id: r
            width: parent.width
            rowData: pg.shelf
            index: 0
            hosted: true
            focused: pg.keys && pg.spot === "row"
            col: pg._col
            pressed: TvState.pressing
            follow: !TvState.pointerMode
            onCardHovered: c => pg.point("row", c, false)
            onCardClicked: c => pg.point("row", c, true)
        }
    }
}
