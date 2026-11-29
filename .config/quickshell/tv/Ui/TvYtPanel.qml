import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The YouTube player's "About & comments" panel (Y5; Up next's About / Comments tabs open it). The video keeps
// playing: it springs to the left into a rounded frame (TvYtView scales its screen to `videoRect` by `side`), the
// panel stands on the right like the settings sheet (surface_container, shapeExtraExtraLarge, level 3) and holds one
// list: the title, the channel, the numbers, the description (a card: OK opens it whole, a long one then scrolls a
// page per Down), then the comments with their reply threads (TvComment rows, one connected group, the first five +
// "Show more"). Under the video: a slim progress line with the time. The view routes its keys here while up:
// Up/Down move, OK opens, Left/Back close; the wheel = Up/Down, a click focuses and opens, a right click or a click
// on the video closes. Its data is the details page's (TvYouTube.expand: description, comments, then replies).
Item {
    id: panel

    // the TvYtView it sits in
    required property Item view
    readonly property var mp: view.player
    property bool up: false
    // 0 = the description card, 1.. = the comment rows, then the Show more pill
    property int index: 0
    property bool descOpen: false
    // a long open description scrolls a page per Down before the focus moves on
    property real _descOff: 0
    property bool commentsAll: false
    // the comments whose thread is open (id → true)
    property var threads: ({})
    // the expanded item (description, comments); its video id
    property var info: null
    property string _for: ""
    // "comments": the focus moves to the first comment once they are in
    property bool _wantComments: false
    readonly property int commentsFirst: 5

    anchors.fill: parent

    // ---- geometry: the panel on the right, the video in what is left ----
    readonly property real side: k.value
    readonly property real panelW: Math.round(width / 3)
    readonly property real panelX: width - 24 - panelW
    readonly property rect videoRect: {
        const w = Math.max(1, panelX - 2 * 48), h = w * height / Math.max(1, width);
        return Qt.rect(48, Math.round((height - h) / 2 - 32), w, h);
    }

    function open(where) {
        load();
        descOpen = false;
        _descOff = 0;
        _wantComments = where === "comments";
        index = _wantComments && talk.length > 0 ? 1 : 0;
        if (index > 0)
            _wantComments = false;
        up = true;
        resetScroll();
    }
    function close() { up = false; }

    function load() {
        const v = view.vid;
        if (v === "" || v === _for && info)
            return;
        _for = v;
        // a playlist's queue plays videos other than the item: a bare item for this one
        const it = view.item && view.item.vid === v ? view.item : { kind: "youtube", vid: v, title: view.title || mp.title };
        info = it;
        threads = {};
        commentsAll = false;
        TvYouTube.expand(it, full => {
            if (panel._for === v)
                panel.info = full;
        });
    }
    // the next video (autoplay, a queue) while up: its own text
    Connections {
        target: panel.view
        function onVidChanged() {
            if (panel.up) {
                panel.index = 0;
                panel.descOpen = false;
                panel._descOff = 0;
                panel.load();
            }
        }
    }

    // ---- the rows ----
    readonly property var comments: info && info.comments ? info.comments : []
    readonly property bool hasMore: !commentsAll && comments.length > commentsFirst
    // { key, kind: "c" | "r", c, parent?, last? } (TvState.talkRows, with the panel's own threads)
    readonly property var talk: {
        const rows = [];
        for (const c of comments.slice(0, commentsAll ? comments.length : commentsFirst)) {
            rows.push({ key: c.id, kind: "c", c: c });
            const rs = threads[c.id] ? c.replies || [] : [];
            rs.forEach((r, i) => rows.push({ key: r.id, kind: "r", c: r, parent: c.id, last: i === rs.length - 1 }));
        }
        return rows;
    }
    readonly property int count: 1 + talk.length + (hasMore ? 1 : 0)
    onCountChanged: {
        if (_wantComments && talk.length > 0 && index === 0) {
            _wantComments = false;
            index = 1;
        }
        index = Math.max(0, Math.min(index, count - 1));
    }
    readonly property var meta: {
        const it = info || {};
        return (it.pills || []).filter(p => p !== "YouTube" && p !== it.channel && p !== it.followers);
    }
    readonly property var channel: {
        TvYouTube.channels;
        const id = info ? info.channelId : "";
        return id ? TvYouTube.channels.find(c => c.id === id) || null : null;
    }

    function act() {
        if (index === 0) {
            if (descText.truncated || descOpen) {
                descOpen = !descOpen;
                _descOff = 0;
            }
            return;
        }
        const row = talk[index - 1];
        if (!row) {
            commentsAll = true;
        } else if (row.kind === "c" && (row.c.replies || []).length > 0) {
            const next = Object.assign({}, threads);
            if (next[row.c.id])
                delete next[row.c.id];
            else
                next[row.c.id] = true;
            threads = next;
        }
    }
    // up | down | left | right | ok | back
    function key(name) {
        if (name === "down") {
            // an open description longer than the panel: a page at a time first
            if (index === 0 && descOpen && descCard.y + descCard.height - _descOff > viewport.height - 24) {
                _descOff = Math.min(_descOff + viewport.height * 0.6, descCard.y + descCard.height - viewport.height + 24);
                return;
            }
            index = Math.min(count - 1, index + 1);
        } else if (name === "up") {
            if (index === 0 && _descOff > 0)
                _descOff = Math.max(0, _descOff - viewport.height * 0.6);
            else
                index = Math.max(0, index - 1);
        } else if (name === "ok") {
            act();
        } else if (name === "back" || name === "left") {
            close();
        }
    }

    SpringValue {
        id: k
        target: panel.up ? 1 : 0
        stiffness: panel.up ? 300 : 500
        ratio: panel.up ? 0.85 : 1
        epsilon: 0.001
    }
    visible: k.value > 0.002

    // the pointer: a click on the video (or anywhere off the card) closes, right click / the back button too
    MouseArea {
        anchors.fill: parent
        enabled: panel.up
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.ArrowCursor
        onClicked: panel.close()
        onWheel: wheel => wheel.accepted = true
    }

    // under the video: a slim progress line, play state and the time
    Item {
        x: panel.videoRect.x
        y: panel.videoRect.y + panel.videoRect.height + 20 + 16 * (1 - k.value)
        width: panel.videoRect.width
        height: 40
        opacity: Math.max(0, k.value * 1.4 - 0.4)
        readonly property bool live: !!(panel.view.item && panel.view.item.live)

        Rectangle {
            width: parent.width
            height: 6
            radius: height / 2
            color: Qt.alpha(Colors.on_surface, 0.16)
            Rectangle {
                width: parent.parent.live ? parent.width : parent.width * Math.max(0, Math.min(1, panel.mp.duration > 0 ? panel.mp.timePos / panel.mp.duration : 0))
                height: parent.height
                radius: height / 2
                color: TvState.accent
            }
        }
        Row {
            y: 18
            spacing: 10
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: panel.mp.paused ? "pause" : "play_arrow"
                size: 22
                color: Colors.on_surface_variant
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "titleSmall"
                preset: parent.parent.live ? "live" : "clock"
                emphasized: true
                color: Colors.on_surface_variant
                text: parent.parent.live ? "LIVE" : panel.view.fmt(panel.mp.timePos) + " / " + panel.view.fmt(panel.mp.duration)
            }
        }
    }

    Item {
        id: card
        x: panel.panelX + 64 * (1 - k.value)
        y: 24
        width: panel.panelW
        height: parent.height - 48
        opacity: Math.min(1, k.value * 1.6)

        Elevation {
            anchors.fill: parent
            level: 3
            radius: bg.radius
        }
        Rectangle {
            id: bg
            anchors.fill: parent
            radius: Motion.shapeExtraExtraLarge
            color: Qt.alpha(Colors.surface_container, 0.90)
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.BackButton
            onClicked: m => { if (m.button !== Qt.LeftButton) panel.close(); }
            onWheel: wheel => {
                if (Math.abs(wheel.angleDelta.y) >= Math.abs(wheel.angleDelta.x) && wheel.angleDelta.y !== 0)
                    panel.key(wheel.angleDelta.y < 0 ? "down" : "up");
            }
        }

        // where the focused slot puts the list (its top a little under the viewport's; the description at the top)
        function slotItem(i) {
            if (i === 0)
                return descCard;
            return i - 1 < talkRep.count ? talkRep.itemAt(i - 1) : morePill;
        }
        readonly property real _want: {
            list.height;
            talkRep.count;
            const max = Math.max(0, list.height - viewport.height);
            if (panel.index === 0)
                return Math.min(max, panel._descOff);
            const it = slotItem(panel.index);
            return it ? Math.max(0, Math.min(max, it.mapToItem(list, 0, 0).y - 96)) : 0;
        }
        SpringValue {
            id: scroll
            target: card._want
            stiffness: 380
            ratio: 0.85
            epsilon: 0.3
        }

        ClippingRectangle {
            id: viewport
            x: 24
            y: 24
            width: parent.width - 48
            height: parent.height - 48
            radius: Motion.shapeExtraLarge
            color: "transparent"

            Column {
                id: list
                y: -scroll.value
                width: parent.width

                Item { width: 1; height: 16 }
                StyledText {
                    x: 8
                    width: parent.width - 16
                    role: "headlineSmall"
                    preset: "editorial"
                    emphasized: true
                    jp: /[぀-ヿ一-鿿]/.test(text)
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    color: Colors.on_surface
                    text: panel.info && panel.info.title || panel.view.title || panel.mp.title || ""
                }
                Item { width: 1; height: 16 }
                // the channel: its avatar (a subscription's), name and subscribers
                Row {
                    x: 8
                    spacing: 12
                    visible: chName.text !== ""
                    ClippingRectangle {
                        width: 44
                        height: 44
                        radius: width / 2
                        color: TvState.accentContainer
                        StyledText {
                            anchors.centerIn: parent
                            role: "titleMedium"
                            emphasized: true
                            color: TvState.onAccentContainer
                            text: chName.text.charAt(0).toUpperCase()
                        }
                        Image {
                            anchors.fill: parent
                            source: panel.channel ? panel.channel.thumb || "" : ""
                            sourceSize.width: 88
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            opacity: status === Image.Ready ? 1 : 0
                            Behavior on opacity { Fade {} }
                        }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        StyledText {
                            id: chName
                            role: "titleMedium"
                            emphasized: true
                            color: Colors.on_surface
                            text: panel.info ? panel.info.channel || "" : ""
                        }
                        SwapText {
                            role: "labelLarge"
                            color: Colors.on_surface_variant
                            value: panel.info ? panel.info.followers || "" : ""
                        }
                    }
                }
                Item { width: 1; height: 12 }
                SwapText {
                    x: 8
                    role: "bodyLarge"
                    color: Colors.on_surface_variant
                    value: panel.meta.join("  ·  ")
                }
                Item { width: 1; height: 24 }

                // ---- the description (slot 0) ----
                Item {
                    id: descCard
                    readonly property bool focused: panel.index === 0
                    readonly property bool loading: !(panel.info && panel.info.full)
                    width: parent.width
                    height: dh.value
                    clip: true
                    SpringValue {
                        id: dh
                        target: descCol.height + 40
                        stiffness: 500
                        ratio: 0.9
                        epsilon: 0.3
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Motion.shapeLarge
                        color: Qt.alpha(Colors.surface_container_high, 0.92)
                        StateLayer {
                            tint: Colors.on_surface
                            focused: descCard.focused
                            hovered: descHover.hovered
                            pressed: descTap.pressed
                        }
                    }
                    Column {
                        id: descCol
                        x: 20
                        y: 20
                        width: parent.width - 40
                        spacing: 8
                        Row {
                            visible: descCard.loading
                            spacing: 12
                            LoadingIndicator {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 32
                                height: 32
                                color: TvState.accent
                                running: descCard.loading && panel.up
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "bodyLarge"
                                color: Colors.on_surface_variant
                                text: "Loading the description…"
                            }
                        }
                        StyledText {
                            id: descText
                            visible: !descCard.loading
                            width: parent.width
                            role: "bodyLarge"
                            jp: /[぀-ヿ一-鿿]/.test(text)
                            wrapMode: Text.Wrap
                            maximumLineCount: panel.descOpen ? 400 : 5
                            elide: Text.ElideRight
                            color: Colors.on_surface
                            text: (panel.info && panel.info.description || "No description").replace(/\n{3,}/g, "\n\n")
                        }
                        Row {
                            visible: !descCard.loading && (descText.truncated || panel.descOpen)
                            spacing: 6
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: true
                                color: TvState.accent
                                text: panel.descOpen ? "Show less" : "Show more"
                            }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "expand_more"
                                size: 20
                                color: TvState.accent
                                rotation: chev.value
                                SpringValue {
                                    id: chev
                                    target: panel.descOpen ? 180 : 0
                                    stiffness: 500
                                    ratio: 0.8
                                    epsilon: 0.2
                                }
                            }
                        }
                    }
                    HoverHandler {
                        id: descHover
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        id: descTap
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: {
                            panel.index = 0;
                            panel.act();
                        }
                    }
                }
                Item { width: 1; height: 32 }

                // ---- the comments ----
                Row {
                    x: 8
                    spacing: 12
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
                        value: panel.info ? panel.info.commentCount || "" : ""
                    }
                    // the replies are still coming (a second, slower lookup)
                    LoadingIndicator {
                        visible: panel.comments.length > 0 && !panel.info.repliesIn && !panel.info.commentsOff
                        anchors.verticalCenter: talkTitle.verticalCenter
                        width: 32
                        height: 32
                        color: TvState.accent
                        running: visible && panel.up
                    }
                }
                Item { width: 1; height: 16 }
                Row {
                    visible: panel.comments.length === 0
                    x: 8
                    spacing: 16
                    LoadingIndicator {
                        visible: !!panel.info && panel.info.comments === undefined
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48
                        height: 48
                        color: TvState.accent
                        running: visible && panel.up
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleMedium"
                        color: Colors.on_surface_variant
                        text: !panel.info || panel.info.comments === undefined ? "Loading the comments…" : panel.info.commentsOff ? "Comments didn't load" : "No comments yet"
                    }
                }
                Column {
                    id: talkCol
                    width: parent.width
                    spacing: TvMetrics.listGap
                    Repeater {
                        id: talkRep
                        model: KeyedModel {
                            id: talkModel
                            values: panel.talk
                        }
                        TvComment {
                            required property string key
                            required property int index
                            width: talkCol.width
                            row: talkModel.byKey[key] || ({})
                            focused: panel.index === index + 1
                            first: index === 0
                            last: index === talkRep.count - 1 && !panel.hasMore
                            open: !!panel.threads[key]
                            order: row.kind === "r" ? (row.c && talkModel.byKey[row.parent] ? (talkModel.byKey[row.parent].c.replies || []).indexOf(row.c) : 0)
                                : Math.max(0, index - panel.commentsFirst)
                            onClicked: {
                                panel.index = index + 1;
                                panel.act();
                            }
                        }
                    }
                }
                Item {
                    id: morePill
                    visible: panel.hasMore
                    // inset: the focused pill grows 1.1 from its centre and the viewport clips its left edge
                    x: 16
                    width: pillItem.width
                    height: visible ? pillItem.height + 16 : 0
                    TvPill {
                        id: pillItem
                        y: 16
                        filled: false
                        icon: "expand_more"
                        text: "Show " + (panel.comments.length - panel.commentsFirst) + " more"
                        focused: panel.index === panel.count - 1 && panel.hasMore
                        onClicked: {
                            panel.index = panel.count - 1;
                            panel.act();
                        }
                    }
                }
                Item { width: 1; height: 32 }
            }
        }
    }

    // the list starts at the top (or at the comments)
    function resetScroll() {
        scroll.jump(card._want);
        scroll.target = Qt.binding(() => card._want);
    }
}
