import QtQuick
import qs
import qs.Components
import qs.Services

// YouTube's own page (R2, plan tv-tabs-own-character.md): browse a feed. Over the blurred wallpaper (no backdrop,
// no hero: the thumbnails are the pictures), top to bottom:
// - the channel strip: the subscribed channels' round avatars in YouTube's own order (Most relevant), a dot on a channel with a
//   video not looked at yet; OK picks a channel (the avatar morphs to a cookie and the grid shows its latest
//   uploads), OK again or Back shows the feed again;
// - the feed chips: a round search chip, the picked channel's chip (its ✕ clears it), then Recommended ·
//   Subscriptions · Continue · Watch later · History · Playlists (Recommended first, the default);
// - a 4-column grid of 16:9 tiles, each with its title (two lines) and channel · age · views under it.
// Strip and chips scroll away with the grid once its second line is passed. The page is its own navigator
// (TvState.nav): strip → chips → grid down, back up; Up off the strip goes to the tabs.
Item {
    id: pg

    // the page contract (TvSection)
    property string section: "youtube"
    property var heroItem: null
    property bool enter: true
    readonly property bool backdrop: false
    readonly property var nav: pg

    // ---- data ----
    property string feed: "rec"
    readonly property bool picked: TvYouTube.channelId !== ""
    readonly property var chips: {
        const out = [{ key: "search", icon: "search", label: "" }];
        if (picked)
            out.push({ key: "channel", icon: "close", label: TvYouTube.channelTitle, channelId: TvYouTube.channelId });
        return out.concat([
            { key: "rec", icon: "explore", label: "Recommended" },
            { key: "subs", icon: "subscriptions", label: "Subscriptions" },
            { key: "continue", icon: "play_circle", label: "Continue" },
            { key: "later", icon: "schedule", label: "Watch later" },
            { key: "history", icon: "history", label: "History" },
            { key: "playlists", icon: "playlist_play", label: "Playlists" }
        ]);
    }
    readonly property string selectedChip: picked ? "channel" : feed
    readonly property var feedItems: {
        if (picked)
            return TvYouTube.channelItems;
        switch (feed) {
        case "rec": return TvYouTube.rec;
        case "continue": return TvYouTube.resumeItems;
        case "later": return TvYouTube.later;
        case "history": return TvYouTube.history;
        case "playlists": return TvYouTube.playlists;
        default: return TvYouTube.subs;
        }
    }
    // signed out / no answer: the status card leads every feed (OK tries again)
    readonly property var items: picked ? feedItems : TvData.ytStatusCards.concat(feedItems)
    // a channel's videos or a fresh Recommended batch still coming: the cards fade out for a loading indicator and
    // come in with the grid's entrance once they're here (no entrance played on an empty grid, then a pop)
    readonly property bool loading: picked ? TvYouTube.channelLoading
        : feed === "rec" && TvYouTube.recFresh || !TvYouTube.loaded && feed !== "continue" && feedItems.length === 0
    onLoadingChanged: if (!loading) grid.restart()
    readonly property string emptyText: {
        if (!picked && feed === "rec" && TvYouTube.recFresh)
            return "Finding new recommendations…";
        if (picked)
            return TvYouTube.channelLoading ? "Loading " + TvYouTube.channelTitle + "…"
                : TvYouTube.channelError !== "" ? "YouTube didn't answer: " + TvYouTube.channelError : "No videos on this channel";
        if (!TvYouTube.loaded && feed !== "continue")
            return "Loading YouTube…";
        const c = chips.find(x => x.key === feed);
        return feed === "continue" ? "Nothing to continue" : "Nothing in " + (c ? c.label : "this feed") + " yet";
    }

    // ---- navigator (see TvState.nav) ----
    // spot: strip | chips | grid
    property string spot: items.length > 0 ? "grid" : "chips"
    property int stripIndex: 0
    property int chipIndex: 0
    readonly property bool keys: TvState.zone === "rows" && !TvState.page && TvState.nav === pg
    readonly property var strip: TvYouTube.strip
    readonly property var item: spot === "grid" ? grid.item : null
    readonly property bool atStart: spot === "grid" && grid.index <= 0 && !picked && feed === "rec"
    function toStart() {
        TvYouTube.pickChannel(null);
        _setFeed("rec");
        spot = items.length > 0 ? "grid" : "chips";
        chipIndex = _chipOf(selectedChip);
    }
    function _chipOf(key) { return Math.max(0, chips.findIndex(c => c.key === key)); }
    function _stripOf(id) { return Math.max(0, strip.findIndex(c => c.id === id)); }
    function _setFeed(key) {
        const changed = key !== feed;
        feed = key;
        grid.index = 0;
        grid.resetScroll();
        if (changed)
            grid.restart();
    }
    function move(dir) {
        if (spot === "strip") {
            if (dir === "left")
                stripIndex = Math.max(0, stripIndex - 1);
            else if (dir === "right")
                stripIndex = Math.min(strip.length - 1, stripIndex + 1);
            else if (dir === "down") {
                spot = "chips";
                chipIndex = _chipOf(selectedChip);
            } else
                return false;
        } else if (spot === "chips") {
            if (dir === "left")
                chipIndex = Math.max(0, chipIndex - 1);
            else if (dir === "right")
                chipIndex = Math.min(chips.length - 1, chipIndex + 1);
            else if (dir === "down") {
                if (items.length > 0) {
                    spot = "grid";
                    grid.index = Math.min(Math.max(0, grid.index), grid.cols - 1, items.length - 1);
                }
            } else {
                if (strip.length === 0)
                    return false;
                spot = "strip";
                stripIndex = picked ? _stripOf(TvYouTube.channelId) : Math.min(stripIndex, strip.length - 1);
            }
        } else {
            if (!grid.move(dir))
                spot = "chips";
        }
        return true;
    }
    function ok() {
        if (spot === "strip") {
            const c = strip[stripIndex];
            if (!c)
                return;
            TvYouTube.pickChannel(c.id === TvYouTube.channelId ? null : c);
            grid.index = 0;
            grid.resetScroll();
            grid.restart();
        } else if (spot === "chips") {
            const c = chips[chipIndex];
            if (!c)
                return;
            if (c.key === "search") {
                TvState.openSearch("", "youtube");
            } else if (c.key === "channel") {
                TvYouTube.pickChannel(null);
                chipIndex = _chipOf(feed);
                grid.index = 0;
                grid.resetScroll();
                grid.restart();
            } else if (c.key === "rec" && feed === "rec" && !picked) {
                // Recommended again: a fresh batch
                TvYouTube.reloadRec(fine => {
                    TvState.say(fine ? "New recommendations" : "YouTube didn't answer", fine ? "refresh" : "error");
                    if (fine && pg.feed === "rec") {
                        grid.index = 0;
                        grid.resetScroll();
                        grid.restart();
                    }
                });
            } else {
                const wasPicked = picked;
                TvYouTube.pickChannel(null);
                _setFeed(c.key);
                if (wasPicked)
                    grid.restart();
                chipIndex = _chipOf(c.key);
            }
        } else if (grid.item) {
            // the YouTube status card: OK tries again (its details' second pill opens the browser)
            if (grid.item.kind === "ytstatus")
                TvState.act(grid.item, null);
            else
                TvState.openDetails(grid.item);
        }
    }
    // the pointer takes a spot (hover), or takes it and presses OK (click)
    function point(s, i, press) {
        if (TvState.page)
            return;
        if (!press && !TvState.pointerLive())
            return;
        spot = s;
        if (s === "strip")
            stripIndex = i;
        else if (s === "chips")
            chipIndex = i;
        else
            grid.index = i;
        TvState.zone = "rows";
        if (press)
            ok();
    }
    // a refresh that shortens the list keeps the focus on a card that is there
    onItemsChanged: {
        if (grid.index >= items.length)
            grid.index = Math.max(0, items.length - 1);
        if (spot === "grid" && items.length === 0)
            spot = "chips";
    }
    onStripChanged: if (stripIndex >= strip.length) stripIndex = Math.max(0, strip.length - 1)
    onChipsChanged: chipIndex = Math.min(chipIndex, chips.length - 1)
    Component.onCompleted: {
        chipIndex = _chipOf(selectedChip);
        grid.restart();
    }
    onEnterChanged: if (enter) grid.restart()

    // ---- layout ----
    readonly property int _avatar: 88
    readonly property int _avatarPitch: _avatar + 32
    readonly property int _stripTop: 24
    readonly property int _chipsTop: _stripTop + _avatar + 44
    readonly property int _chipH: 48
    readonly property int _gridTop: _chipsTop + _chipH + 40

    // under the top bar; the cards' focus growth stays inside
    Item {
        id: viewport
        y: TvMetrics.safeTop + TvMetrics.barH + 24
        width: parent.width
        height: parent.height - y
        clip: true

        // ---- strip + chips: they ride the grid's scroll and fade as they go ----
        Item {
            id: head
            width: parent.width
            height: pg._gridTop
            y: -grid.scrollY
            opacity: Math.max(0, 1 - grid.scrollY / pg._gridTop * 1.4)
            visible: opacity > 0.01

            // the channel strip
            Item {
                id: stripBox
                width: parent.width
                height: pg._avatar + 40
                y: pg._stripTop
                visible: pg.strip.length > 0
                Appear { shown: pg.enter && pg.strip.length > 0; delay: 0; lift: 16; from: 1; frameSpring: true }

                // keeps the focused avatar one in from the left; holds still under the pointer
                readonly property real _want: Math.max(0, Math.min(pg.stripIndex - 1, pg.strip.length - 1) * pg._avatarPitch)
                property real _held: 0
                // keys or the wheel taking over keep the strip where the pointer left it until a step along it
                property bool _anchored: false
                Connections {
                    target: TvState
                    function onPointerModeChanged() {
                        if (TvState.pointerMode) {
                            if (!stripBox._anchored)
                                stripBox._held = stripBox._want;
                        } else {
                            stripBox._anchored = Math.abs(stripBox._held - stripBox._want) > 0.5;
                        }
                    }
                }
                Connections {
                    target: pg
                    function onStripIndexChanged() { if (!TvState.pointerMode) stripBox._anchored = false; }
                }
                SpringValue {
                    id: stripScroll
                    target: TvState.pointerMode || stripBox._anchored ? stripBox._held : stripBox._want
                    stiffness: 380
                    ratio: 0.85
                    epsilon: 0.3
                }

                Repeater {
                    model: KeyedModel {
                        id: stripModel
                        values: pg.strip
                    }
                    Item {
                        id: av
                        required property string key
                        required property int index
                        readonly property var modelData: stripModel.byKey[key] || ({})
                        readonly property bool _focus: pg.keys && pg.spot === "strip" && pg.stripIndex === index
                        readonly property bool _picked: modelData.id === TvYouTube.channelId
                        x: TvMetrics.safeX + 8 + index * pg._avatarPitch - stripScroll.value
                        width: pg._avatar
                        height: pg._avatar
                        z: _focus ? 2 : 0
                        // only the ones on screen (a strip of 60 channels runs far off the right edge)
                        visible: x > -width - 40 && x < pg.width + 40
                        opacity: pg.keys && pg.spot === "strip" && !_focus && !_picked ? TvMetrics.dimOthers : 1
                        Behavior on opacity { Fade {} }

                        SpringValue {
                            id: avGrow
                            target: av._focus ? (TvState.pressing ? TvMetrics.pressScale : TvMetrics.focusScale) : 1
                            stiffness: 800
                            ratio: 0.6
                            epsilon: 0.0005
                        }
                        Item {
                            anchors.fill: parent
                            scale: avGrow.value
                            Elevation {
                                anchors.fill: parent
                                level: av._focus ? 3 : 0
                                radius: width / 2
                            }
                            TvShapeArt {
                                anchors.fill: parent
                                source: av.modelData.thumb || ""
                                restShape: "circle"
                                focusShape: "cookie9"
                                active: av._picked
                                glyph: "person"
                                sourceSize: 176
                            }
                            // a video in Subscriptions not looked at yet
                            Rectangle {
                                readonly property bool on: !!av.modelData.fresh && !av._picked
                                width: 16
                                height: 16
                                radius: width / 2
                                x: parent.width - 14
                                y: -2
                                color: TvState.accent
                                SpringValue {
                                    id: freshScale
                                    target: parent.on ? 1 : 0
                                    stiffness: 800
                                    ratio: 0.6
                                    epsilon: 0.002
                                }
                                scale: freshScale.value
                                visible: scale > 0.01
                            }
                        }
                        // the name under the focused or picked avatar
                        StyledText {
                            readonly property bool on: av._focus || av._picked
                            width: 180
                            x: (parent.width - width) / 2
                            y: parent.height + 14
                            horizontalAlignment: Text.AlignHCenter
                            role: "labelLarge"
                            emphasized: true
                            jp: /[぀-ヿ一-鿿]/.test(av.modelData.title || "")
                            text: av.modelData.title || ""
                            elide: Text.ElideRight
                            color: av._picked ? TvState.accent : Colors.on_surface
                            opacity: on ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { Fade { speed: "default" } }
                        }

                        HoverHandler { onPointChanged: if (hovered && !av._focus) pg.point("strip", av.index, false) }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: pg.point("strip", av.index, true)
                        }
                    }
                }
            }

            // the feed chips: laid out by hand, so a chip coming or going slides the rest on a spring
            Item {
                id: chipBox
                y: pg._chipsTop
                x: TvMetrics.safeX + 8
                width: parent.width - x
                height: pg._chipH
                Appear { shown: pg.enter; delay: 60; lift: 16; from: 1; frameSpring: true }

                property var widths: ({})
                function xOf(i) {
                    let x = 0;
                    for (let j = 0; j < i; j++)
                        x += (widths[pg.chips[j].key] || 0) + 12;
                    return x;
                }

                Repeater {
                    model: KeyedModel {
                        id: chipModel
                        values: pg.chips
                    }
                    Item {
                        id: chip
                        required property string key
                        required property int index
                        readonly property var modelData: chipModel.byKey[key] || ({})
                        readonly property bool _focus: pg.keys && pg.spot === "chips" && pg.chipIndex === index
                        readonly property bool _sel: pg.selectedChip === key
                        readonly property bool _round: modelData.label === ""
                        readonly property color _fg: _sel ? TvState.onAccentContainer : Colors.on_surface
                        width: _round ? pg._chipH : chipRow.implicitWidth + 2 * 20
                        height: pg._chipH
                        z: _focus ? 2 : 0
                        onWidthChanged: chipBox.widths = Object.assign({}, chipBox.widths, { [key]: width })
                        Component.onCompleted: chipBox.widths = Object.assign({}, chipBox.widths, { [key]: width })

                        SpringValue {
                            id: chipX
                            target: chipBox.xOf(chip.index)
                            stiffness: 380
                            ratio: 0.8
                            epsilon: 0.3
                        }
                        x: chipX.value
                        // the picked channel's chip pops in where it lands
                        Appear { shown: true; lift: 0; from: 0.8; frameSpring: true }

                        SpringValue {
                            id: chipGrow
                            target: chip._focus ? (TvState.pressing ? TvMetrics.pressScale : TvMetrics.focusScale) : 1
                            stiffness: 800
                            ratio: 0.6
                            epsilon: 0.0005
                        }
                        Item {
                            anchors.fill: parent
                            scale: chipGrow.value
                            Elevation {
                                anchors.fill: parent
                                level: chip._focus ? 3 : 0
                                radius: height / 2
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: height / 2
                                color: chip._sel ? TvState.accentContainer : Qt.alpha(Colors.surface_container_high, 0.85)
                                Behavior on color { ColorFade {} }
                                StateLayer {
                                    tint: chip._fg
                                    focused: chip._focus
                                }
                            }
                            Row {
                                id: chipRow
                                anchors.verticalCenter: parent.verticalCenter
                                x: chip._round ? (parent.width - implicitWidth) / 2 : 20
                                spacing: 8
                                // the picked channel's avatar leads its chip
                                TvShapeArt {
                                    visible: chip.key === "channel"
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 28
                                    height: 28
                                    source: {
                                        const c = pg.strip.find(x => x.id === chip.modelData.channelId);
                                        return c ? c.thumb || "" : "";
                                    }
                                    glyph: "person"
                                    sourceSize: 88
                                }
                                // the shown Recommended chip offers a fresh batch (it turns while one loads)
                                Icon {
                                    id: chipIcon
                                    readonly property bool _again: chip.key === "rec" && chip._sel
                                    visible: chip.key !== "channel"
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: _again ? "refresh" : chip.modelData.icon || ""
                                    RotationAnimation on rotation {
                                        running: chip.key === "rec" && TvYouTube.recBusy
                                        loops: Animation.Infinite
                                        from: 0
                                        to: 360
                                        duration: 900
                                        // the batch arrived mid-turn: it finishes the turn at the same pace
                                        onRunningChanged: {
                                            if (running) {
                                                chipSettle.stop();
                                            } else if (chipIcon.rotation % 360 !== 0) {
                                                chipSettle.duration = Math.max(1, (360 - chipIcon.rotation % 360) / 360 * 900);
                                                chipSettle.restart();
                                            }
                                        }
                                    }
                                    NumberAnimation {
                                        id: chipSettle
                                        target: chipIcon
                                        property: "rotation"
                                        to: 360
                                        easing.type: Easing.OutCubic
                                    }
                                    size: 22
                                    color: chip._fg
                                    Behavior on color { ColorFade {} }
                                }
                                StyledText {
                                    visible: !chip._round
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    emphasized: chip._sel
                                    jp: /[぀-ヿ一-鿿]/.test(chip.modelData.label || "")
                                    text: chip.modelData.label || ""
                                    color: chip._fg
                                    Behavior on color { ColorFade {} }
                                }
                                // the channel chip ends in its ✕
                                Icon {
                                    visible: chip.key === "channel"
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "close"
                                    size: 20
                                    color: chip._fg
                                }
                            }
                        }

                        HoverHandler { onPointChanged: if (hovered && !chip._focus) pg.point("chips", chip.index, false) }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: pg.point("chips", chip.index, true)
                        }
                    }
                }
            }
        }

        // ---- the grid ----
        Item {
            anchors.fill: parent
            Appear { shown: pg.enter; delay: 120; lift: 0; from: 1; frameSpring: true }

            // more Recommended as the focus nears the end of what's there
            Connections {
                target: grid
                function onIndexChanged() {
                    if (pg.feed === "rec" && !pg.picked && grid.index >= pg.items.length - 2 * grid.cols)
                        TvYouTube.moreRec();
                }
            }
            TvGrid {
                id: grid
                anchors.fill: parent
                items: pg.items
                shape: "tile"
                cols: 4
                keepLine: 1
                padTop: pg._gridTop
                padTopScrolled: 16
                keys: pg.keys && pg.spot === "grid"
                pressed: TvState.pressing
                opacity: pg.loading ? 0 : 1
                Behavior on opacity { Fade {} }
                onHoveredIndex: i => pg.point("grid", i, false)
                onClickedIndex: i => pg.point("grid", i, true)
            }
        }

        // nothing in the feed (yet): one calm line where the grid starts. Appear only plays the entrance; the
        // holder fades it out when the cards come
        Row {
            id: emptyLine
            readonly property bool on: pg.items.length === 0 || pg.loading
            // the indicator, held like the words while the line fades out
            property bool spin: pg.loading
            readonly property bool _spinNow: pg.loading
            on_SpinNowChanged: if (_spinNow || pg.items.length === 0) spin = _spinNow
            x: TvMetrics.safeX + 8
            y: pg._gridTop + 8
            spacing: 20
            opacity: on ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }

            LoadingIndicator {
                anchors.verticalCenter: parent.verticalCenter
                visible: emptyLine.spin
                width: 56
                height: 56
                color: TvState.accent
                running: visible && emptyLine.visible
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "headlineSmall"
                emphasized: true
                color: Colors.on_surface_variant
                // the last words stay while the line fades out (the list arriving must not swap them mid-fade)
                property string held: ""
                text: emptyLine.on ? pg.emptyText : held
                onTextChanged: () => held = text
                Appear { shown: emptyLine.on && pg.enter; delay: 160; lift: 16; from: 1; frameSpring: true }
            }
        }
    }
}
