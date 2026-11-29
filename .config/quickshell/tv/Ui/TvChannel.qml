import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// A YouTube channel's page (TvState page kind "channel", plan tv-tabs-own-character.md Y8), over its banner blurred
// as the backdrop (TvState._chanArt). Top to bottom, under the top bar:
// - the banner, crisp, as a rounded card across the safe area (it fades in when it arrives);
// - the channel: a big round avatar, its name, "@handle · subscribers · videos", the description's first line, and
//   the Subscribe pill (filled; "Subscribed" = tonal with a check; the glyph pops on a change). Unsubscribing asks
//   first (TvState.askUnsubscribe → Ui/TvConfirm). Dimmed until the state is read; gone when the channel has no
//   button (signed out, one's own);
// - the tab chips the channel has: Videos · Live · Shorts · Playlists;
// - a 4-column grid of tiles, as on the YouTube page; OK opens a video's (or a playlist's) details.
// Banner, channel and chips scroll away with the grid. Its own navigator (TvState.channelNav): Subscribe → chips →
// grid down, back up. The pointer hovers and clicks; right click = Back (the stage's).
Item {
    id: cp

    property var page: null
    readonly property bool _top: !!page && TvState.page === page
    readonly property string cid: page ? page.item.channelId : ""
    readonly property var info: TvYouTube.chan[cid] || ({})
    readonly property bool known: info.title !== undefined
    readonly property string title: info.title || (page ? page.item.title : "")
    readonly property string avatar: { TvYouTube.thumbsRev; return TvYouTube.thumbOf("cha-" + cid) || (page ? page.item.thumb || "" : ""); }
    readonly property string banner: { TvYouTube.thumbsRev; return TvYouTube.thumbOf("chb-" + cid); }

    Binding {
        target: TvState
        property: "channelNav"
        value: cp
        when: cp._top
    }

    // ---- data ----
    readonly property var tabNames: ({ videos: "Videos", streams: "Live", shorts: "Shorts", playlists: "Playlists" })
    readonly property var tabIcons: ({ videos: "smart_display", streams: "live_tv", shorts: "bolt", playlists: "playlist_play" })
    readonly property var tabs: known && (info.tabs || []).length > 0 ? info.tabs : ["videos"]
    property string tab: "videos"
    readonly property var list: TvYouTube.chanTabs[cid + "/" + tab] || ({})
    readonly property var items: list.items || []
    // a tab's videos still coming: a loading indicator where the grid starts; the cards come in with the grid's
    // entrance once they're here (not an entrance on an empty grid, then a pop)
    readonly property bool loading: !(info.error && !known) && items.length === 0 && (!!list.loading || list.items === undefined)
    onLoadingChanged: if (!loading) grid.restart()
    readonly property string emptyText: info.error && !known ? "YouTube didn't answer: " + info.error
        : list.loading || list.items === undefined ? "Loading " + (title || "the channel") + "…"
        : list.error ? "YouTube didn't answer: " + list.error : "Nothing here yet"
    // true / false; null = no Subscribe button; undefined = not read yet
    readonly property var subscribed: info.subscribed
    readonly property bool canSub: subscribed === true || subscribed === false

    onPageChanged: if (page) {
        tab = "videos";
        _moved = false;
        grid.index = 0;
        grid.resetScroll();
        grid.restart();
        arrive.jump(0);
        arrive.target = 1;
        // (from the page itself: `cid` may not have caught up with it yet in this handler)
        TvYouTube.channelTab(page.item.channelId, "videos", page.item.title || "");
    }
    function setTab(t) {
        if (t === tab)
            return;
        tab = t;
        grid.index = 0;
        grid.resetScroll();
        grid.restart();
        TvYouTube.channelTab(cid, t, title);
    }

    // ---- navigator (TvState.channelNav) ----
    // spot: sub | chips | grid. Until a key moves it, it follows the list: the first video once there, else Subscribe
    property bool _moved: false
    property string _spot: "sub"
    readonly property string spot: _moved ? _spot : items.length > 0 ? "grid" : "sub"
    property int chipIndex: 0
    function _go(s) {
        _spot = s;
        _moved = true;
    }
    function move(dir) {
        if (spot === "sub") {
            if (dir === "down")
                _go(tabs.length > 1 ? "chips" : items.length > 0 ? "grid" : "sub");
            if (spot === "chips")
                chipIndex = Math.max(0, tabs.indexOf(tab));
        } else if (spot === "chips") {
            if (dir === "left")
                chipIndex = Math.max(0, chipIndex - 1);
            else if (dir === "right")
                chipIndex = Math.min(tabs.length - 1, chipIndex + 1);
            else if (dir === "up")
                _go("sub");
            else if (items.length > 0) {
                _go("grid");
                grid.index = Math.min(Math.max(0, grid.index), grid.cols - 1, items.length - 1);
            }
        } else if (!grid.move(dir)) {
            _go(tabs.length > 1 ? "chips" : "sub");
            chipIndex = Math.max(0, tabs.indexOf(tab));
        } else {
            _moved = true;
        }
        return true;
    }
    function ok() {
        if (spot === "sub") {
            if (!canSub)
                return;
            if (subscribed)
                TvState.askUnsubscribe(cid, title, avatar);
            else
                TvYouTube.setSubscribed(cid, true);
        } else if (spot === "chips") {
            if (tabs[chipIndex])
                setTab(tabs[chipIndex]);
        } else if (grid.item) {
            TvState.openDetails(grid.item);
        }
    }
    // the pointer takes a spot (hover), or takes it and presses OK (click)
    function point(s, i, press) {
        if (!_top || !press && !TvState.pointerLive())
            return;
        _go(s);
        if (s === "chips")
            chipIndex = i;
        else if (s === "grid")
            grid.index = i;
        if (press)
            ok();
    }
    onItemsChanged: if (grid.index >= items.length) grid.index = Math.max(0, items.length - 1)
    onTabsChanged: chipIndex = Math.min(chipIndex, tabs.length - 1)

    SpringValue {
        id: arrive
        value: 1
        stiffness: 300
        ratio: 0.85
        epsilon: 0.002
    }

    // ---- layout ----
    readonly property int _bannerH: 250
    readonly property int _avatar: 172
    readonly property int _idTop: _bannerH - 24
    readonly property int _chipsTop: _idTop + _avatar + 36
    readonly property int _chipH: 48
    readonly property int _gridTop: _chipsTop + _chipH + 40

    Item {
        id: viewport
        y: TvMetrics.safeTop + TvMetrics.barH + 24
        width: parent.width
        height: parent.height - y
        clip: true

        Item {
            id: head
            width: parent.width
            height: cp._gridTop
            y: -grid.scrollY + 32 * (1 - arrive.value)
            opacity: Math.max(0, 1 - grid.scrollY / cp._gridTop * 1.4) * arrive.value
            visible: opacity > 0.01

            // seamless full-bleed channel banner that dissolves into the backdrop
            Item {
                id: bannerBox
                x: 0
                width: parent.width
                height: cp._bannerH + 48
                Image {
                    anchors.fill: parent
                    source: cp.banner
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    sourceSize.width: 2560
                    opacity: status === Image.Ready ? 0.92 : 0
                    Behavior on opacity { Fade { speed: "default" } }
                }
                // solid M3E tonal scrim over channel banner
                Rectangle {
                    anchors.fill: parent
                    color: Qt.alpha(Colors.surface, 0.38)
                }
            }

            // the avatar, name, numbers, description, Subscribe
            TvShapeArt {
                id: face
                x: TvMetrics.safeX
                y: cp._idTop
                width: cp._avatar
                height: cp._avatar
                source: cp.avatar
                restShape: "circle"
                focusShape: "cookie9"
                active: cp._top && cp.spot === "sub"
                glyph: "person"
                sourceSize: 400
            }
            Column {
                x: face.x + face.width + 36
                y: cp._idTop + 4
                width: head.width - x - TvMetrics.safeX
                spacing: 6

                StyledText {
                    width: parent.width
                    role: "displaySmall"
                    preset: "hero"
                    emphasized: true
                    jp: /[぀-ヿ一-鿿]/.test(cp.title)
                    text: cp.title
                    elide: Text.ElideRight
                }
                SwapText {
                    role: "titleMedium"
                    color: Colors.on_surface_variant
                    value: [cp.info.handle, cp.info.subscribers, cp.info.videos].filter(x => x).join(" · ")
                }
                StyledText {
                    width: Math.min(parent.width, 1100)
                    role: "bodyLarge"
                    color: Colors.on_surface_variant
                    jp: /[぀-ヿ一-鿿]/.test(cp.info.description || "")
                    text: (cp.info.description || "").split("\n").find(l => l.trim() !== "") || ""
                    elide: Text.ElideRight
                    opacity: text !== "" ? 1 : 0
                    Behavior on opacity { Fade {} }
                }
                Item {
                    width: 1
                    height: 8
                }
                TvPill {
                    visible: cp.subscribed !== null
                    text: cp.subscribed ? "Subscribed" : "Subscribe"
                    icon: cp.subscribed ? "check" : "add"
                    filled: !cp.subscribed
                    off: !cp.canSub
                    focused: cp._top && cp.spot === "sub"
                    pressed: focused && TvState.pressing
                    onHovered: if (cp.canSub) cp.point("sub", 0, false)
                    onClicked: if (cp.canSub) cp.point("sub", 0, true)
                }
            }

            // the tab chips
            Row {
                x: TvMetrics.safeX + 8
                y: cp._chipsTop
                spacing: 12
                visible: cp.tabs.length > 1
                Repeater {
                    model: cp.tabs
                    Item {
                        id: chip
                        required property string modelData
                        required property int index
                        readonly property bool _focus: cp._top && cp.spot === "chips" && cp.chipIndex === index
                        readonly property bool _sel: cp.tab === modelData
                        readonly property color _fg: _sel ? TvState.onAccentContainer : Colors.on_surface
                        width: chipRow.implicitWidth + 2 * 20
                        height: cp._chipH
                        z: _focus ? 2 : 0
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
                                x: 20
                                spacing: 8
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: cp.tabIcons[chip.modelData] || "smart_display"
                                    size: 22
                                    color: chip._fg
                                    Behavior on color { ColorFade {} }
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    preset: "badge"
                                    emphasized: chip._sel
                                    active: chip._sel
                                    text: cp.tabNames[chip.modelData] || chip.modelData
                                    color: chip._fg
                                    Behavior on color { ColorFade {} }
                                }
                            }
                        }
                        HoverHandler { onPointChanged: if (hovered && !chip._focus) cp.point("chips", chip.index, false) }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: cp.point("chips", chip.index, true)
                        }
                    }
                }
            }
        }

        // ---- the grid ----
        TvGrid {
            id: grid
            anchors.fill: parent
            opacity: arrive.value
            items: cp.items
            shape: "tile"
            cols: 4
            keepLine: 1
            padTop: cp._gridTop
            padTopScrolled: 16
            keys: cp._top && cp.spot === "grid"
            pressed: TvState.pressing
            onHoveredIndex: i => cp.point("grid", i, false)
            onClickedIndex: i => cp.point("grid", i, true)
        }

        // nothing (yet): one calm line where the grid starts; the holder fades it out when the cards come
        Row {
            id: emptyLine
            readonly property bool on: cp.items.length === 0
            // the indicator, held like the words while the line fades out
            property bool spin: cp.loading
            readonly property bool _spinNow: cp.loading
            on_SpinNowChanged: if (_spinNow || cp.items.length === 0) spin = _spinNow
            x: TvMetrics.safeX + 8
            y: cp._gridTop + 8 - grid.scrollY
            spacing: 20
            opacity: on ? arrive.value : 0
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
                property string held: ""
                text: emptyLine.on ? cp.emptyText : held
                onTextChanged: () => held = text
            }
        }
    }
}
