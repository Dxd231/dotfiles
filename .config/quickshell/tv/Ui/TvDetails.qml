import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The details page pushed over a section (Back pops it): the same backdrop, a displaySmall title, meta pills,
// a filled Play pill + a tonal action, and an expressive list on a surface_container card: 72 px rows with 2 px
// gaps, corners 4 inside / 16 at the ends, the focused row 16 all round; the current one secondary_container
// with a wavy progress bar, watched ones with a check. On open the title springs down from the hero's spot
// while the list rises. An item can bring a description (three lines, under the pills; it folds in when it
// arrives later, e.g. a YouTube video's) and a label over its list (listTitle); alt "" drops the second pill.
// A YouTube video's page is the head, its "More videos" shelf, then its top comments (TvYouTube `comments`): the
// first five as connected cards (avatar, name, age, text, likes; the focused one opens up to its whole text), then
// a "Show more" pill for the rest. Going down into them scrolls the whole page.
Item {
    id: det

    property var page: null
    // an own game reads live from TvGames (Change art swaps its pictures while this page waits under it)
    readonly property var _it: !page ? ({}) : page.item && page.item.kind === "game" && page.item.source === "own" ? TvGames.byId(page.item.gid) || page.item : page.item
    readonly property var _list: _it.list || []
    readonly property bool _keys: !!page && TvState.page === page
    // the action pills (TvState.detailsActions) and a YouTube video's account state (read as the page opens)
    readonly property var _acts: TvState.detailsActions(_it)
    readonly property string _accVid: _acts.indexOf("like") >= 0 ? _it.vid : ""
    on_AccVidChanged: if (_accVid !== "") TvYouTube.accountFor(_accVid)
    readonly property var _acct: _accVid !== "" ? TvYouTube.acct[_accVid] || null : null

    // the push motion: 0 at the hero's spot, 1 in place
    SpringValue {
        id: arrive
        stiffness: 300
        ratio: 0.85
        epsilon: 0.002
    }
    SpringValue {
        id: badgeSpin
        stiffness: 220
        ratio: 0.78
        epsilon: 0.2
    }
    onPageChanged: if (page) {
        arrive.jump(0);
        arrive.target = 1;
        badgeSpin.jump(-120);
        badgeSpin.target = 0;
    }
    // total runtime computed from the list's lengths (m:ss or h:mm:ss)
    readonly property string _totalLen: {
        let secs = 0;
        for (const e of _list) {
            const p = String(e.len || "").split(":").map(Number);
            if (p.length === 2 && !isNaN(p[0]) && !isNaN(p[1]))
                secs += p[0] * 60 + p[1];
            else if (p.length === 3 && !isNaN(p[0]) && !isNaN(p[1]) && !isNaN(p[2]))
                secs += p[0] * 3600 + p[1] * 60 + p[2];
        }
        if (secs <= 0)
            return "";
        const m = Math.round(secs / 60);
        return m >= 60 ? Math.floor(m / 60) + " h " + (m % 60) + " min" : m + " min";
    }
    readonly property string _kicker: _talk ? "" : _game ? _lastPlayed : (_it.detail || _it.channel || "")
    // ---- a game: logo, Japanese title, year pill, developer · play time, synopsis and box art in the head ----
    readonly property bool _game: _it.kind === "game"
    readonly property string _lastPlayed: {
        const t = _it.played || 0;
        if (!t)
            return "Not played yet";
        const d = new Date(t * 1000), n = new Date();
        const k = Math.round((new Date(n.getFullYear(), n.getMonth(), n.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000);
        return k <= 0 ? "Played today" : k === 1 ? "Played yesterday" : k < 7 ? "Played " + k + " days ago" : "Played " + Qt.formatDate(d, "d MMM yyyy");
    }
    // (play time moves to the line under the pills)
    readonly property var _gamePills: (_it.pills || []).filter(p => !/ played$/.test(p)).concat(_it.released ? [String(_it.released).slice(0, 4)] : [])
    readonly property string _gameMeta: (_it.meta || []).filter(m => !(_it.pills || []).includes(m) && m !== "Not played yet").join("  ·  ")
    readonly property bool _boxArt: _game && (_it.poster || "") !== "" && !!_it.backdropWide
    readonly property string _listHeading: _it.listTitle || (_it.kind === "music" ? "Tracks" : "")
    readonly property real _posterW: Math.round(TvMetrics.posterH * (_it.posterAspect || (2 / 3)))
    readonly property real _posterX: TvMetrics.posterRight - _posterW
    // a video page: clear of the top bar by more than its own gap (its title is two displaySmall lines)
    readonly property real _titleY: _talk ? 140 : 108
    readonly property real _from: Typography.size("displayMedium") / Typography.size("displaySmall")

    // ---- a video's page scrolls as a whole: to the focused comment, or up to the list ----
    readonly property bool _talk: !!_it.vid
    readonly property var _comments: _it.comments || []
    // where the content goes below the head: the list (a video's shelf), then a video's comments under it (room
    // for the shelf's loading line while it comes, so the comments don't jump down when it lands)
    readonly property real _below: head.y + head.height + 40
    readonly property real _talkY: vshelf.visible ? vshelf.y + vshelf.height + TvMetrics.tileCaptionH + 24
        : !!_it.lazy && _list.length === 0 ? _below + 96 : _below
    readonly property real _pageWant: {
        if (!_talk || !page)
            return 0;
        let at = 0;
        const k = TvState.detailsComment;
        if (k >= 0) {
            talkRep.count;
            const c = k < talkRep.count ? talkRep.itemAt(k) : morePill;
            at = c ? talk.y + talkCol.y + c.y - 320 : 0;
        } else if (TvState.detailsRow >= 0) {
            at = vshelf.y - 260;
        }
        return Math.max(0, Math.min(_pageEnd - det.height, at));
    }
    // the bottom of a video page's content (the shelf's tiles keep their captions under them)
    readonly property real _pageEnd: talk.y + talk.height + 48
    // the pointer drives: the page holds where it is (hovering cards must not scroll it under the pointer)
    property real _pageHeld: 0
    readonly property bool _pageHolding: TvState.pointerMode
    on_PageHoldingChanged: if (_pageHolding) _pageHeld = pageY.value
    SpringValue {
        id: pageY
        target: det._pageHolding ? det._pageHeld : det._pageWant
        stiffness: 380
        ratio: 0.85
        epsilon: 0.3
    }
    // a scrolled video page runs out under the top bar's edge, not through its pills
    Item {
        id: viewport
        y: det._talk ? 96 : 0
        width: det.width
        height: det.height - y
        clip: det._talk

        Item {
            id: content
            width: det.width
            height: det.height
            y: -pageY.value - viewport.y

            Column {
                id: head
                x: TvMetrics.safeX
                y: det._titleY + (TvMetrics.heroTop - det._titleY) * (1 - arrive.value)
                width: TvMetrics.listWidth
                spacing: 16

                // accent kicker (artist / creator / subtitle) above the title
                Row {
                    visible: !det._talk && det._kicker !== ""
                    opacity: arrive.value
                    spacing: 10
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 8
                        height: 8
                        radius: width / 2
                        color: TvState.accent
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleMedium"
                        preset: "eyebrow"
                        emphasized: true
                        jp: /[぀-ヿ一-鿿]/.test(det._kicker)
                        color: TvState.accent
                        text: det._kicker
                    }
                }

                Item {
                    id: titleBox
                    readonly property bool useLogo: det._game && (det._it.logo || "") !== "" && logo.status !== Image.Error
                    width: parent.width
                    height: useLogo ? Math.max(1, Math.min(160, logo.paintedHeight)) : title.height
                    Image {
                        id: logo
                        width: Math.min(parent.width, 600)
                        height: 160
                        transformOrigin: Item.TopLeft
                        scale: det._from + (1 - det._from) * arrive.value
                        source: det._game ? det._it.logo || "" : ""
                        fillMode: Image.PreserveAspectFit
                        horizontalAlignment: Image.AlignLeft
                        verticalAlignment: Image.AlignTop
                        sourceSize: Qt.size(1200, 320)
                        asynchronous: true
                        smooth: true
                        visible: titleBox.useLogo
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                    StyledText {
                        id: title
                        visible: !titleBox.useLogo
                        width: parent.width
                        transformOrigin: Item.TopLeft
                        scale: det._from + (1 - det._from) * arrive.value
                        role: "displaySmall"
                        preset: "hero"
                        emphasized: true
                        jp: det._game ? /[぀-ヿ一-鿿]/.test(text) : !!det._it.jp
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        text: det._it.title || ""
                    }
                }
                // under a game's logo its title (logos are often Japanese), else its Japanese title
                StyledText {
                    visible: det._game && text !== ""
                    width: parent.width
                    opacity: arrive.value
                    role: "titleLarge"
                    jp: /[぀-ヿ一-鿿]/.test(text)
                    elide: Text.ElideRight
                    color: Colors.on_surface_variant
                    text: titleBox.useLogo ? det._it.title || "" : det._it.jpTitle || ""
                }
                // a video's channel, the YouTube TV way: avatar, name, subscribers. Up from the pills focuses it (a
                // tonal pill grows behind it, 1.1 from its left end, a chevron comes in) and OK opens the channel's page
                Item {
                    id: chanLine
                    readonly property bool _focus: det._keys && TvState.detailsChannel
                    visible: det._talk && (det._it.channel || "") !== ""
                    opacity: arrive.value
                    width: chanRow.width
                    height: 64
                    z: _focus ? 2 : 0

                    SpringValue {
                        id: chanGrow
                        target: chanLine._focus ? (TvState.pressing ? TvMetrics.pressScale : TvMetrics.focusScale) : 1
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.0005
                    }
                    SpringValue {
                        id: chanOn
                        target: chanLine._focus ? 1 : 0
                        stiffness: 600
                        ratio: 0.8
                        epsilon: 0.002
                    }
                    transform: Scale {
                        origin.x: 0
                        origin.y: chanLine.height / 2
                        xScale: chanGrow.value
                        yScale: chanGrow.value
                    }
                    Elevation {
                        x: -8
                        width: chanRow.width + 8 + 20 + 32 * chanOn.value
                        height: parent.height
                        level: chanLine._focus ? 3 : 0
                        radius: height / 2
                        opacity: chanOn.value
                    }
                    Rectangle {
                        x: -8
                        width: chanRow.width + 8 + 20 + 32 * chanOn.value
                        height: parent.height
                        radius: height / 2
                        color: TvState.accentContainer
                        opacity: chanOn.value
                        visible: opacity > 0.01
                    }
                    Icon {
                        x: chanRow.width + 4 + 8 * chanOn.value
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chevron_right"
                        size: 28
                        color: TvState.onAccentContainer
                        opacity: chanOn.value
                        visible: opacity > 0.01
                    }
                    Row {
                        id: chanRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 16
                        ClippingRectangle {
                            width: 48
                            height: 48
                            radius: width / 2
                            color: TvState.accentContainer
                            StyledText {
                                anchors.centerIn: parent
                                role: "titleMedium"
                                emphasized: true
                                color: TvState.onAccentContainer
                                text: (det._it.channel || "?").charAt(0).toUpperCase()
                            }
                            Image {
                                anchors.fill: parent
                                source: { TvYouTube.thumbsRev; return TvYouTube.thumbOf("ch-" + (det._it.channelId || "")); }
                                sourceSize.width: 96
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                opacity: status === Image.Ready ? 1 : 0
                                Behavior on opacity { Fade {} }
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            StyledText {
                                role: "titleMedium"
                                emphasized: true
                                jp: /[぀-ヿ一-鿿]/.test(det._it.channel || "")
                                text: det._it.channel || ""
                            }
                            SwapText {
                                role: "labelLarge"
                                color: Colors.on_surface_variant
                                value: det._it.followers || ""
                            }
                        }
                    }
                    HoverHandler { onPointChanged: if (hovered && !chanLine._focus && TvState.pointerLive()) TvState.focusChannelLine() }
                    TapHandler {
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: {
                            TvState.focusChannelLine();
                            TvState.ok();
                        }
                    }
                }
                Row {
                    spacing: 8
                    opacity: arrive.value
                    Repeater {
                        // (a video's channel and subscribers are on the line above)
                        model: {
                            if (det._game)
                                return det._gamePills;
                            const base = (det._it.pills || []).filter(x => !det._talk || x !== det._it.channel && !/subscribers$/.test(x));
                            return det._totalLen !== "" && !det._talk ? base.concat([det._totalLen]) : base;
                        }
                        InfoPill {
                            required property string modelData
                            required property int index
                            text: modelData
                            jp: det._game ? /[぀-ヿ一-鿿]/.test(modelData) : !!det._it.jp
                            container: index === 0 ? TvState.accentContainer : Qt.alpha(Colors.surface_container_highest, 0.9)
                            content: index === 0 ? TvState.onAccentContainer : Colors.on_surface_variant
                        }
                    }
                }
                StyledText {
                    visible: det._game && text !== ""
                    width: parent.width
                    opacity: arrive.value
                    role: "titleMedium"
                    jp: /[぀-ヿ一-鿿]/.test(text)
                    elide: Text.ElideRight
                    color: Colors.on_surface_variant
                    text: det._gameMeta
                }
                StyledText {
                    visible: det._game && text !== ""
                    width: parent.width
                    opacity: arrive.value
                    role: "bodyLarge"
                    jp: /[぀-ヿ一-鿿]/.test(text)
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    color: Qt.alpha(Colors.on_surface, 0.88)
                    text: det._game ? (det._it.summary || "").replace(/\s+/g, " ").trim() : ""
                }
                Row {
                    spacing: 24
                    topPadding: 8
                    opacity: arrive.value
                    TvPill {
                        id: playPill
                        filled: true
                        // a game's loading screen grows out of it
                        onFocusedChanged: if (focused) TvState.playPill = playPill
                        icon: det._it.primaryIcon || "play_arrow"
                        text: {
                            const cur = det._it.vid ? null : det._list.find(e => e.current);
                            return (det._it.primary || "Play") + (cur ? " · " + cur.title : "");
                        }
                        focused: det._keys && TvState.detailsRow < 0 && !TvState.detailsChannel && TvState.detailsAction === 0
                        pressed: focused && TvState.pressing
                        onHovered: if (det._keys && TvState.pointerLive()) TvState.focusDetails(0, -1)
                        onClicked: if (det._keys) { TvState.focusDetails(0, -1); TvState.ok(); }
                    }
                    TvPill {
                        visible: det._it.alt !== ""
                        filled: false
                        icon: det._it.altIcon || "check"
                        text: det._it.alt || (det._list.length > 0 ? "Mark watched" : "Save")
                        focused: det._keys && TvState.detailsRow < 0 && !TvState.detailsChannel && TvState.detailsAction === 1
                        pressed: focused && TvState.pressing
                        onHovered: if (det._keys && TvState.pointerLive()) TvState.focusDetails(1, -1)
                        onClicked: if (det._keys) { TvState.focusDetails(1, -1); TvState.ok(); }
                    }
                    // an own game's Change art (Ui/TvGameArt)
                    TvPill {
                        readonly property int at: det._acts.indexOf("art")
                        visible: at >= 0
                        filled: false
                        icon: "imagesmode"
                        text: "Change art"
                        focused: det._keys && TvState.detailsRow < 0 && !TvState.detailsChannel && TvState.detailsAction === at
                        pressed: focused && TvState.pressing
                        onHovered: if (det._keys && TvState.pointerLive()) TvState.focusDetails(at, -1)
                        onClicked: if (det._keys) { TvState.focusDetails(at, -1); TvState.ok(); }
                    }
                    // a YouTube video's Like and Save to Watch later (toggles on the account)
                    Repeater {
                        model: det._acts.filter(k => k === "like" || k === "save")
                        TvPill {
                            id: accPill
                            required property string modelData
                            readonly property int at: det._acts.indexOf(modelData)
                            readonly property bool on: !!det._acct && (modelData === "like" ? det._acct.liked : det._acct.saved)
                            filled: false
                            off: !det._acct
                            iconFilled: on
                            icon: modelData === "like" ? "thumb_up" : on ? "bookmark_added" : "bookmark_add"
                            text: modelData === "like" ? (on ? "Liked" : "Like") : (on ? "Saved" : "Save")
                            focused: det._keys && TvState.detailsRow < 0 && !TvState.detailsChannel && TvState.detailsAction === at
                            pressed: focused && TvState.pressing
                            onHovered: if (det._keys && !off && TvState.pointerLive()) TvState.focusDetails(at, -1)
                            onClicked: if (det._keys && !off) { TvState.focusDetails(at, -1); TvState.ok(); }
                        }
                    }
                }
                Collapse {
                    width: parent.width
                    open: (det._it.description || "") !== ""
                    frameSpring: true
                    opacity: arrive.value
                    StyledText {
                        width: parent.width
                        topPadding: 4
                        role: "bodyLarge"
                        jp: /[぀-ヿ一-鿿]/.test(det._it.description || "")
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        color: Qt.alpha(Colors.on_surface, 0.88)
                        text: (det._it.description || "").replace(/\n{2,}/g, "\n")
                    }
                }

                // G-D2: Game Screenshots 16:9 shelf (Down from pills enters TvState.detailsRow 0..N-1)
                Column {
                    id: shotsShelf
                    visible: det._it.kind === "game" && !!(det._it.shots && det._it.shots.length > 0)
                    width: det.width - 2 * TvMetrics.safeX
                    spacing: 12
                    topPadding: 14

                    StyledText {
                        role: "titleLarge"
                        preset: "editorial"
                        emphasized: true
                        color: TvState.detailsRow >= 0 ? Colors.on_surface : Colors.on_surface_variant
                        text: "Screenshots"
                    }

                    Row {
                        spacing: 16
                        Repeater {
                            model: (det._it.kind === "game" && det._it.shots) ? det._it.shots.slice(0, 6) : []
                            delegate: Item {
                                id: sh
                                required property string modelData
                                required property int index
                                readonly property bool focused: det._keys && TvState.detailsRow === index
                                width: 280
                                height: 158

                                SpringValue {
                                    id: shScale
                                    target: sh.focused ? 1.06 : 1.0
                                    stiffness: 800
                                    ratio: 0.65
                                }
                                SpringValue {
                                    id: shRad
                                    target: sh.focused ? Motion.shapeExtraLarge : Motion.shapeLarge
                                    stiffness: 800
                                    ratio: 0.6
                                    epsilon: 0.1
                                }

                                Item {
                                    anchors.fill: parent
                                    scale: shScale.value

                                    Elevation {
                                        anchors.fill: parent
                                        radius: shRad.value
                                        level: sh.focused ? 3 : 1
                                    }

                                    ClippingRectangle {
                                        anchors.fill: parent
                                        radius: shRad.value
                                        color: Colors.surface_container_high

                                        Image {
                                            anchors.fill: parent
                                            source: sh.modelData
                                            fillMode: Image.PreserveAspectCrop
                                            sourceSize.width: 560
                                            asynchronous: true
                                            smooth: true
                                        }

                                        StateLayer {
                                            tint: Colors.on_surface
                                            hovered: shH.hovered
                                            radius: shRad.value
                                        }
                                    }
                                }

                                HoverHandler {
                                    id: shH
                                    onHoveredChanged: if (hovered && det._keys && TvState.pointerLive()) TvState.focusDetails(0, sh.index)
                                }
                                TapHandler {
                                    gesturePolicy: TapHandler.WithinBounds
                                    onTapped: TvState.openShotViewer(det._it, sh.index)
                                }
                            }
                        }
                    }
                }
            }

            // ---- a video's comments ----
            Column {
                id: talk
                visible: det._talk
                x: TvMetrics.safeX
                y: det._talkY + 48 * (1 - arrive.value)
                width: TvMetrics.listWidth
                spacing: 16
                opacity: arrive.value

                Row {
                    spacing: 12
                    leftPadding: 8
                    StyledText {
                        id: talkTitle
                        role: "titleLarge"
                        preset: "editorial"
                        emphasized: true
                        text: "Comments"
                    }
                    SwapText {
                        anchors.baseline: talkTitle.baseline
                        role: "titleMedium"
                        color: Colors.on_surface_variant
                        value: det._it.commentCount || ""
                    }
                    // the replies are still coming (a second, slower lookup)
                    LoadingIndicator {
                        visible: det._comments.length > 0 && !det._it.repliesIn && !det._it.commentsOff
                        anchors.verticalCenter: talkTitle.verticalCenter
                        width: 32
                        height: 32
                        color: TvState.accent
                        running: visible && det._keys
                    }
                }
                // still coming, or none to show
                Row {
                    visible: det._comments.length === 0
                    leftPadding: 8
                    spacing: 16
                    LoadingIndicator {
                        visible: det._it.comments === undefined
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48
                        height: 48
                        color: TvState.accent
                        running: visible && det._keys
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleMedium"
                        color: Colors.on_surface_variant
                        text: det._it.comments === undefined ? "Loading the comments…" : det._it.commentsOff ? "Comments didn't load" : "No comments yet"
                    }
                }
                // comments and open threads as one connected group (TvState.talkRows)
                Column {
                    id: talkCol
                    width: parent.width
                    spacing: TvMetrics.listGap
                    Repeater {
                        id: talkRep
                        model: KeyedModel {
                            id: talkModel
                            values: { TvState.detailsThreads; TvState.detailsCommentsAll; return TvState.talkRows(det._it); }
                        }
                        TvComment {
                            id: crow
                            required property string key
                            required property int index
                            width: talkCol.width
                            row: talkModel.byKey[key] || ({})
                            focused: det._keys && TvState.detailsComment === index
                            first: index === 0
                            last: index === talkRep.count - 1 && !morePill.visible
                            open: !!TvState.detailsThreads[key]
                            // a reply's place in its thread, a comment's place after the first five (the stagger)
                            order: row.kind === "r" ? (row.c && talkModel.byKey[row.parent] ? (talkModel.byKey[row.parent].c.replies || []).indexOf(row.c) : 0)
                                : Math.max(0, index - TvState.commentsFirst)
                            onHovered: if (det._keys && TvState.pointerLive()) TvState.focusComment(index)
                            onClicked: if (det._keys) { TvState.focusComment(index); TvState.ok(); }
                        }
                    }
                }
                // the rest of them
                Item {
                    id: morePill
                    visible: !TvState.detailsCommentsAll && det._comments.length > TvState.commentsFirst
                    width: pillItem.width
                    height: visible ? pillItem.height + 8 : 0
                    TvPill {
                        id: pillItem
                        y: 8
                        filled: false
                        icon: "expand_more"
                        text: "Show " + (det._comments.length - TvState.commentsFirst) + " more"
                        focused: det._keys && TvState.detailsComment === talkRep.count
                        pressed: focused && TvState.pressing
                        onHovered: if (det._keys && TvState.pointerLive()) TvState.focusComment(talkRep.count)
                        onClicked: if (det._keys) { TvState.focusComment(talkRep.count); TvState.ok(); }
                    }
                }
            }

            // ---- a video's "More from <channel>": a shelf of big 16:9 tiles, the YouTube TV way ----
            // (the video itself among them, as "On this page"); OK plays one, the list's entries in TvState.act
            TvRow {
                id: vshelf
                visible: det._talk && det._list.length > 0
                x: 0
                y: det._below
                width: det.width
                opacity: arrive.value
                rowData: ({
                    title: det._it.listTitle || "More videos",
                    shape: "tile",
                    items: det._list.map(e => {
                        const v = TvYouTube.itemOf(e);
                        // views · age (the shelf's title already names the channel)
                        return Object.assign(v, { byline: e.current ? "On this page" : e.byline || v.byline });
                    })
                })
                hosted: true
                focused: det._keys && TvState.detailsRow >= 0
                col: Math.max(0, TvState.detailsRow >= 0 ? TvState.detailsRow : det._list.findIndex(e => e.current))
                pressed: TvState.pressing
                follow: !TvState.pointerMode
                onCardHovered: c => { if (det._keys) TvState.focusDetails(0, c); }
                onCardClicked: c => { if (det._keys) { TvState.focusDetails(0, c); TvState.ok(); } }
            }

            // the list's label (a YouTube video's "More from <channel>", or "Tracks" for albums/playlists)
            Row {
                id: listLabel
                visible: (card.visible || !!det._it.lazy && !det._talk) && det._listHeading !== ""
                x: TvMetrics.safeX + 8
                y: det._below + 48 * (1 - arrive.value)
                opacity: arrive.value
                spacing: 12
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    jp: !!det._it.jp
                    color: Colors.on_surface
                    text: det._listHeading
                }
                InfoPill {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: det._list.length > 0 && !det._talk
                    text: det._totalLen !== "" ? det._list.length + " · " + det._totalLen : String(det._list.length)
                    container: Qt.alpha(Colors.surface_container_highest, 0.85)
                }
            }

            // ---- the expressive list ----
            Elevation {
                visible: card.visible
                x: card.x
                y: card.y
                width: card.width
                height: card.height
                level: 2
                radius: card.radius
                opacity: card.opacity
            }
            Rectangle {
                id: card
                visible: det._list.length > 0 && !det._talk
                x: TvMetrics.safeX
                y: det._below + (listLabel.visible ? listLabel.height + 16 : 0) + 48 * (1 - arrive.value)
                width: TvMetrics.listWidth
                height: Math.min(det.height - y - 48, inner.height + 16)
                opacity: arrive.value
                radius: Motion.shapeExtraLarge
                color: Qt.alpha(Colors.surface_container, 0.78)

                readonly property real _view: height - 16
                // centres the focused row (with the keys on the pills: the current entry); holds where it is while the
                // pointer drives over the list (TvState.pointerMode with a row focused), so hovering rows can't scroll it
                readonly property real _want: {
                    const i = TvState.detailsRow >= 0 ? TvState.detailsRow : Math.max(0, det._list.findIndex(e => e.current));
                    const at = i * (TvMetrics.listRowH + TvMetrics.listGap);
                    return Math.max(0, Math.min(inner.height - card._view, at - card._view / 2 + TvMetrics.listRowH / 2));
                }
                property real _held: 0
                readonly property bool _holding: TvState.pointerMode && TvState.detailsRow >= 0
                on_HoldingChanged: if (_holding) _held = scroll.value
                SpringValue {
                    id: scroll
                    target: card._holding ? card._held : card._want
                    stiffness: 380
                    ratio: 0.85
                    epsilon: 0.3
                }

                // the rows scroll inside a viewport inset by the card's pad, rounded one step down, so nothing slides
                // through the pad or past the card's round corners
                ClippingRectangle {
                    x: 8
                    y: 8
                    width: parent.width - 16
                    height: card._view
                    radius: Motion.shapeLarge
                    color: "transparent"

                    Column {
                        id: inner
                        y: -scroll.value
                        width: parent.width
                        spacing: TvMetrics.listGap

                        Repeater {
                            model: det._list
                            Item {
                                id: lrow
                                required property var modelData
                                required property int index
                                readonly property bool focused: det._keys && TvState.detailsRow === index
                                readonly property bool first: index === 0
                                readonly property bool last: index === det._list.length - 1
                                width: inner.width
                                height: TvMetrics.listRowH

                                SpringValue {
                                    id: rc
                                    target: lrow.focused ? 1 : 0
                                    stiffness: 800
                                    ratio: 0.8
                                    epsilon: 0.002
                                }
                                readonly property real _in: Motion.shapeExtraSmall + (Motion.shapeLarge - Motion.shapeExtraSmall) * rc.value
                                readonly property bool _cur: !!lrow.modelData.current
                                readonly property string _thumb: lrow.modelData.thumb || ""
                                readonly property bool _hasThumb: _thumb !== ""
                                readonly property color _bg: lrow.focused ? TvState.accentContainer
                                    : _cur ? Colors.secondary_container : Qt.alpha(Colors.surface_container_high, 0.85)
                                readonly property color _fg: lrow.focused ? TvState.onAccentContainer
                                    : _cur ? Colors.on_secondary_container : Colors.on_surface
                                readonly property color _subFg: lrow.focused ? Qt.alpha(TvState.onAccentContainer, 0.78)
                                    : _cur ? Qt.alpha(Colors.on_secondary_container, 0.78) : Colors.on_surface_variant
                                Rectangle {
                                    anchors.fill: parent
                                    topLeftRadius: lrow.first ? Motion.shapeLarge : lrow._in
                                    topRightRadius: lrow.first ? Motion.shapeLarge : lrow._in
                                    bottomLeftRadius: lrow.last ? Motion.shapeLarge : lrow._in
                                    bottomRightRadius: lrow.last ? Motion.shapeLarge : lrow._in
                                    color: lrow._bg
                                    Behavior on color { ColorFade {} }
                                    StateLayer {
                                        tint: lrow._fg
                                        focused: lrow.focused
                                    }
                                }
                                StyledText {
                                    x: 24 + 4 * rc.value
                                    width: 36
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !lrow._hasThumb && !lrow._cur && !lrow.focused
                                    horizontalAlignment: Text.AlignHCenter
                                    role: "titleMedium"
                                    preset: "clock"
                                    color: lrow._subFg
                                    text: lrow.modelData.n
                                }
                                // current track: expressive cookie9 badge; focused track: tonal play indicator
                                ShapeBadge {
                                    x: 24 + 4 * rc.value
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 36
                                    height: 36
                                    visible: !lrow._hasThumb && lrow._cur
                                    shapeRest: "cookie9"
                                    calmRest: false
                                    color: lrow.focused ? TvState.onAccentContainer : TvState.accent
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "graphic_eq"
                                        size: 20
                                        color: lrow.focused ? TvState.accentContainer : TvState.onAccent
                                    }
                                }
                                Rectangle {
                                    x: 24 + 4 * rc.value
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 36
                                    height: 36
                                    radius: width / 2
                                    visible: !lrow._hasThumb && lrow.focused && !lrow._cur
                                    color: Qt.alpha(TvState.onAccentContainer, 0.14)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "play_arrow"
                                        filled: true
                                        size: 22
                                        color: lrow._fg
                                    }
                                }
                                // track cover when the list carries per-item art (playlists, artist popular): replaces the number
                                ClippingRectangle {
                                    visible: lrow._hasThumb
                                    x: 16 + 4 * rc.value
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 52
                                    height: 52
                                    SpringValue {
                                        id: thumbRad
                                        target: lrow.focused ? Motion.shapeMedium : Motion.shapeSmall
                                        stiffness: 800
                                        ratio: 0.6
                                        epsilon: 0.1
                                    }
                                    radius: thumbRad.value
                                    color: Colors.surface_container_highest
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "music_note"
                                        size: 22
                                        color: Colors.on_surface_variant
                                    }
                                    Image {
                                        anchors.fill: parent
                                        source: lrow._thumb
                                        sourceSize: Qt.size(104, 104)
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        opacity: status === Image.Ready ? 1 : 0
                                        Behavior on opacity { Fade {} }
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        color: Qt.alpha(Colors.scrim, lrow._cur || lrow.focused ? 0.45 : 0)
                                        Behavior on color { ColorFade {} }
                                    }
                                    ShapeBadge {
                                        anchors.centerIn: parent
                                        width: 32
                                        height: 32
                                        visible: lrow._cur
                                        shapeRest: "cookie9"
                                        calmRest: false
                                        color: lrow.focused ? TvState.onAccentContainer : TvState.accent
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "graphic_eq"
                                            size: 18
                                            color: lrow.focused ? TvState.accentContainer : TvState.onAccent
                                        }
                                    }
                                    Icon {
                                        anchors.centerIn: parent
                                        visible: lrow.focused && !lrow._cur
                                        name: "play_arrow"
                                        filled: true
                                        size: 26
                                        color: "#FFFFFF"
                                    }
                                }
                                // rows without a number (a channel's videos) start at the number's place
                                Column {
                                    x: (lrow._hasThumb ? 84 : lrow.modelData.n === "" && !lrow._cur && !lrow.focused ? 24 : 74) + 4 * rc.value
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - x - 148
                                    spacing: 3
                                    StyledText {
                                        width: parent.width
                                        role: "titleMedium"
                                        emphasized: lrow.focused || lrow._cur
                                        jp: !!det._it.jp
                                        elide: Text.ElideRight
                                        color: lrow._fg
                                        text: lrow.modelData.title
                                    }
                                    StyledText {
                                        visible: (lrow.modelData.sub || "") !== ""
                                        width: parent.width
                                        role: "labelMedium"
                                        jp: /[぀-ヿ一-鿿]/.test(lrow.modelData.sub || "")
                                        elide: Text.ElideRight
                                        color: lrow._subFg
                                        text: lrow.modelData.sub || ""
                                    }
                                    // the current entry's, and any other started one (a video YouTube has a position for)
                                    WavyProgress {
                                        visible: lrow.modelData.progress > 0
                                        width: 220
                                        height: 12
                                        thickness: 4
                                        amplitude: 2
                                        value: lrow.modelData.progress
                                        activeColor: lrow.focused ? TvState.onAccentContainer : TvState.accent
                                        trackColor: Qt.alpha(lrow._fg, 0.22)
                                    }
                                }
                                Row {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 24
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 10
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        preset: "clock"
                                        emphasized: lrow.focused || lrow._cur
                                        color: lrow._subFg
                                        text: lrow.modelData.len || ""
                                    }
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !!lrow.modelData.done
                                        name: "check"
                                        size: 24
                                        color: lrow.focused ? TvState.onAccentContainer : TvState.accent
                                    }
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: "chevron_right"
                                        size: 20
                                        color: lrow._fg
                                        opacity: lrow.focused ? 0.85 : 0
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade { speed: "fast" } }
                                    }
                                }

                                // pointer: hover focuses the row (after a real move), a click plays that entry
                                HoverHandler {
                                    onPointChanged: if (hovered && !lrow.focused && det._keys && TvState.pointerLive()) TvState.focusDetails(0, lrow.index)
                                }
                                TapHandler {
                                    gesturePolicy: TapHandler.WithinBounds
                                    onTapped: if (det._keys) { TvState.focusDetails(0, lrow.index); TvState.ok(); }
                                }
                            }
                        }
                    }
                }
            }

            // the list still loading (a playlist's tracks, a channel's videos): an indicator where it will be
            Row {
                visible: opacity > 0.01
                opacity: !!det._it.lazy && det._list.length === 0 ? arrive.value : 0
                Behavior on opacity { Fade { speed: "default" } }
                x: TvMetrics.safeX + 8
                y: det._below + (listLabel.visible ? listLabel.height + 16 : 0)
                spacing: 16
                LoadingIndicator {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 56
                    height: 56
                    color: TvState.accent
                    running: parent.visible
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleMedium"
                    color: Colors.on_surface_variant
                    text: det._it.kind === "music" ? "Loading the tracks…" : "Loading the videos…"
                }
            }

            // right-side companion card under the crisp poster art (shows live track selection or album summary)
            readonly property var _selRow: TvState.detailsRow >= 0 && TvState.detailsRow < det._list.length
                ? det._list[TvState.detailsRow] : null
            readonly property var _curRow: det._list.find(e => e.current) || null
            readonly property bool _showCompanion: !det._talk && det._it.kind !== "youtube" && det._it.backdropWide === false && (det._it.backdrop || "") !== ""
            Elevation {
                visible: content._showCompanion
                x: companion.x
                y: companion.y
                width: companion.width
                height: companion.height
                level: 1
                radius: companion.radius
                opacity: companion.opacity
            }
            Rectangle {
                id: companion
                visible: content._showCompanion
                x: det._posterX
                y: TvMetrics.posterTop + TvMetrics.posterH + 20 + 28 * (1 - arrive.value)
                width: det._posterW
                height: compRow.implicitHeight + 32
                opacity: arrive.value
                radius: Motion.shapeExtraLarge
                color: Qt.alpha(Colors.surface_container_high, 0.88)
                Behavior on color { ColorFade {} }

                Row {
                    id: compRow
                    anchors.verticalCenter: parent.verticalCenter
                    x: 20
                    width: parent.width - 40
                    spacing: 16

                    ShapeBadge {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48
                        height: 48
                        shapeRest: "cookie9"
                        calmRest: false
                        color: TvState.accentContainer
                        rotation: badgeSpin.value
                        Icon {
                            anchors.centerIn: parent
                            name: content._selRow ? "play_arrow" : content._curRow ? "graphic_eq" : (det._it.glyph || "album")
                            filled: !!content._selRow
                            size: 24
                            color: TvState.onAccentContainer
                        }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 64
                        spacing: 3
                        StyledText {
                            width: parent.width
                            role: "labelLarge"
                            emphasized: true
                            color: TvState.accent
                            text: content._selRow ? "Track " + content._selRow.n
                                : content._curRow ? "Now playing"
                                : ((det._it.pills && det._it.pills[0]) || "Collection")
                        }
                        SwapText {
                            width: parent.width
                            role: "titleMedium"
                            emphasized: true
                            jp: !!det._it.jp || /[぀-ヿ一-鿿]/.test(value)
                            color: Colors.on_surface
                            value: content._selRow ? content._selRow.title
                                : content._curRow ? content._curRow.title
                                : (det._it.detail || det._it.title || "")
                        }
                        StyledText {
                            width: parent.width
                            role: "labelMedium"
                            elide: Text.ElideRight
                            jp: /[぀-ヿ一-鿿]/.test(text)
                            color: Colors.on_surface_variant
                            text: {
                                if (content._selRow)
                                    return [content._selRow.sub || det._it.detail || "", content._selRow.len || ""].filter(s => s !== "").join(" · ");
                                if (content._curRow)
                                    return [content._curRow.sub || det._it.detail || "", content._curRow.len || ""].filter(s => s !== "").join(" · ");
                                return [det._list.length > 0 ? det._list.length + (det._it.kind === "music" ? " tracks" : " videos") : "", det._totalLen].filter(s => s !== "").join(" · ");
                            }
                            visible: text !== ""
                        }
                    }
                }
            }

            // a game's box art, crisp on the right over its hero art; it rises in with the page
            Item {
                id: boxArt
                visible: det._boxArt
                x: det._posterX
                y: TvMetrics.posterTop + 36 * (1 - arrive.value)
                width: det._posterW
                height: TvMetrics.posterH
                opacity: arrive.value * (boxImg.status === Image.Ready ? 1 : 0)
                scale: 0.96 + 0.04 * arrive.value
                Behavior on opacity { Fade { speed: "default" } }
                Elevation {
                    anchors.fill: parent
                    level: 3
                    radius: Motion.shapeExtraLarge
                }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container
                    Image {
                        id: boxImg
                        anchors.fill: parent
                        source: det._boxArt ? det._it.poster : ""
                        sourceSize.height: TvMetrics.posterH
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                    }
                }
            }

            // no list and no description (a song without its album): the meta line
            StyledText {
                visible: !det._talk && !det._game && det._list.length === 0 && !det._it.description && !det._it.lazy
                x: TvMetrics.safeX
                y: head.y + head.height + 40
                width: TvMetrics.listWidth
                opacity: arrive.value
                role: "bodyLarge"
                wrapMode: Text.WordWrap
                maximumLineCount: 4
                elide: Text.ElideRight
                color: Colors.on_surface_variant
                text: (det._it.meta || []).join(" · ")
            }
        }
    }
}
