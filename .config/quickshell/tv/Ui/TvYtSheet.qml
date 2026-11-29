import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The YouTube player's settings (TvYtView's "tune" button): a right side sheet over the video in the quick settings'
// manner (surface_container, shapeExtraExtraLarge, 72 px rows on surface_container_high, 2 px apart, corners 4 inside
// a group and 16 at its ends, the focused row 16 all round on TvState.accentContainer with the focus layer). The root lists Quality, Speed and
// Captions with what each is now; OK opens that list (the current choice checked and focused), Back goes back up,
// then closes. Pages change with a shared-axis slide (in from 48 px on the side it comes from, fading).
// Quality re-resolves the video with a height cap and reloads it at the same spot (TvYtView.setQuality); speed is
// kept for the next videos (TvYouTube.speed); captions = Off, the tracks mpv has, then YouTube's own (made by people,
// then auto-generated in the spoken language), fetched as files when picked. A stream with a chat adds a Danmaku
// switch row (TvDanmaku; OK flips it, the sheet stays). The view routes its keys here while up.
// Anime (TvYtView.anime): Speed (not kept), Subtitles (the file's tracks, kept per part, then Jimaku's files for the
// episode: OK swaps to one, Search again looks anew; m3e-mpv's Jimaku part does the work), Subtitle style (A4: size,
// position, background as connected button groups, one look for all of TV; Left/Right steps the focused one and the
// line behind the sheet follows at once), Audio (with more than one track), Autoplay.
Item {
    id: sheet

    // the TvYtView it sits in
    required property Item view
    readonly property var mp: view.player
    property bool up: false
    // "root" | "quality" | "speed" | "captions" | "audio" | "style"
    property string page: "root"
    property int index: 0
    // the focus a hover gave holds the list's scroll where it is (the list never scrolls under the pointer); a
    // key or wheel step lets it follow the focus again
    property bool _hovering: false
    property bool hoverHeld: false
    onIndexChanged: hoverHeld = _hovering
    function hoverPick(i) {
        _hovering = true;
        index = i;
        _hovering = false;
    }
    property bool pressing: false
    // the video's options (TvYouTube.optionsFor; null while they load)
    property var opts: null
    property bool optsFailed: false
    property string _optsFor: ""

    anchors.fill: parent

    function open() {
        page = "root";
        index = 0;
        hoverHeld = false;
        pageBox.resetScroll();
        up = true;
        _last = Qt.point(-1, -1);
        loadOpts();
    }
    function close() { up = false; }
    function loadOpts() {
        const url = mp.path;
        // (an anime file has no qualities or YouTube captions)
        if (view.anime || url === "" || url === _optsFor && (opts || !optsFailed))
            return;
        _optsFor = url;
        opts = null;
        optsFailed = false;
        TvYouTube.optionsFor(url, o => {
            if (sheet._optsFor !== url)
                return;
            sheet.opts = o;
            sheet.optsFailed = !o;
        });
    }
    // a new video: its own options next time
    Connections {
        target: sheet.mp
        function onPathChanged() {
            if (sheet._optsFor !== sheet.mp.path) {
                sheet._optsFor = "";
                sheet.opts = null;
                if (sheet.up)
                    sheet.loadOpts();
            }
        }
    }

    SpringValue {
        id: k
        target: sheet.up ? 1 : 0
        stiffness: sheet.up ? 380 : 600
        ratio: sheet.up ? 0.85 : 1
        epsilon: 0.002
    }
    visible: k.value > 0.002
    onVisibleChanged: if (!visible) pressing = false

    // ---- what is chosen now ----
    readonly property int videoH: {
        const t = mp.tracks.find(t => t.type === "video" && t.selected);
        return t ? t["demux-h"] || 0 : 0;
    }
    readonly property var subTrack: mp.subVisible && mp.sid !== false ? mp.tracks.find(t => t.type === "sub" && t.id === mp.sid) || null : null
    readonly property var langNames: ({ ja: "Japanese", en: "English", vi: "Vietnamese", ko: "Korean", zh: "Chinese",
        fr: "French", de: "German", es: "Spanish", pt: "Portuguese", ru: "Russian", it: "Italian", th: "Thai", id: "Indonesian" })
    // (files tag tracks with three-letter codes: jpn, eng…)
    readonly property var lang3: ({ jpn: "ja", eng: "en", vie: "vi", kor: "ko", zho: "zh", chi: "zh", fre: "fr", fra: "fr",
        ger: "de", deu: "de", spa: "es", por: "pt", rus: "ru", ita: "it", tha: "th", ind: "id" })
    function langName(l) {
        const c = (l || "").split("-")[0];
        return langNames[lang3[c] || c] || l || "Unknown";
    }
    function trackLabel(t) {
        if (!t)
            return "Off";
        const cap = (opts ? opts.captions : []).find(c => view.capPaths[c.key] && view.capPaths[c.key] === t["external-filename"]);
        return cap ? capLabel(cap) : trackName(t);
    }
    // a file beside the video (an anime's .srt) has no language, and mpv titles it by its extension
    function trackName(t) {
        return t.lang ? langName(t.lang) : t["external-filename"] ? "Subtitle file" : t.title || "Track " + t.id;
    }
    readonly property var audioTracks: mp.tracks.filter(t => t.type === "audio")
    function audioLabel(t) { return !t ? "Off" : t.lang ? langName(t.lang) : t.title || "Track " + t.id; }
    function capLabel(c) { return c.name + (c.kind === "auto" ? " (auto-generated)" : ""); }
    function speedLabel(s) { return Math.abs(s - 1) < 0.01 ? "Normal" : s + "×"; }
    // anime keeps its own Autoplay switch
    readonly property bool autoOn: view.anime ? TvAnime.autoplay : TvYouTube.autoplay
    readonly property var speeds: [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

    // ---- the rows of the page: { key, label, sub, glyph, selected, group?, drill?, busy? } ----
    readonly property var rows: {
        const r = [];
        switch (page) {
        case "root":
            if (!view.anime)
                r.push({ key: "quality", glyph: "high_quality", label: "Quality", drill: true,
                    sub: TvYouTube.quality > 0 ? TvYouTube.quality + "p" : "Auto" + (videoH > 0 ? "  ·  " + videoH + "p" : "") });
            r.push({ key: "speed", glyph: "speed", label: "Speed", drill: true, sub: speedLabel(mp.speed) });
            r.push({ key: "captions", glyph: "subtitles", label: view.anime ? "Subtitles" : "Captions", drill: true, sub: trackLabel(subTrack) });
            if (view.anime)
                r.push({ key: "style", glyph: "text_fields", label: "Subtitle style", drill: true,
                    sub: [TvAnime.subSizes[TvAnime.subSize].label, TvAnime.subPlaces[TvAnime.subPlace].label,
                        TvAnime.subBacks[TvAnime.subBack].label + " background"].join("  ·  ") });
            // an anime with more than one audio track (dual audio releases)
            if (audioTracks.length > 1)
                r.push({ key: "audio", glyph: "music_note", label: "Audio", drill: true, sub: audioLabel(audioTracks.find(t => t.id === mp.aid)) });
            // only on a stream with a chat
            if (view.chatMode !== "")
                r.push({ key: "danmaku", glyph: "chat", label: "Danmaku", switchOn: TvYouTube.danmaku,
                    sub: view.chatMode === "live" ? "Live chat over the video" : "Chat replay over the video" });
            if (!view.item || !view.item.live)
                r.push({ key: "autoplay", glyph: "autoplay", label: "Autoplay", switchOn: autoOn,
                    sub: autoOn ? "Plays the next " + (view.anime ? "episode" : "video") + " after 10 s" : "Stops at the end screen" });
            break;
        case "audio":
            for (const t of audioTracks)
                r.push({ key: "a:" + t.id, label: audioLabel(t), sub: t.title && t.lang ? t.title : "", selected: t.id === mp.aid });
            break;
        case "quality":
            r.push({ key: "q:0", label: "Auto", sub: "Up to 1080p" + (TvYouTube.quality === 0 && videoH > 0 ? ", " + videoH + "p now" : ""),
                selected: TvYouTube.quality === 0 });
            for (const h of opts ? opts.heights : [])
                r.push({ key: "q:" + h, label: h + "p", sub: h >= 720 ? "HD" : "", selected: TvYouTube.quality === h });
            if (!opts)
                r.push({ key: "wait", label: optsFailed ? "Couldn't load the qualities" : "Loading…", busy: !optsFailed });
            break;
        case "style":
            r.push({ key: "subSize", label: "Size", choices: TvAnime.subSizes.map(c => c.label), at: TvAnime.subSize });
            r.push({ key: "subPlace", label: "Position", choices: TvAnime.subPlaces.map(c => c.label), at: TvAnime.subPlace });
            r.push({ key: "subBack", label: "Background", choices: TvAnime.subBacks.map(c => c.label), at: TvAnime.subBack });
            break;
        case "speed":
            for (const s of speeds)
                r.push({ key: "s:" + s, label: speedLabel(s), selected: Math.abs(mp.speed - s) < 0.01 });
            break;
        case "captions": {
            r.push({ key: "off", label: "Off", selected: !subTrack });
            // the tracks mpv has (TV's Japanese one first: lookup and mining read it), minus YouTube's that were picked
            // here before (they show in YouTube's group)
            const picked = Object.values(view.capPaths);
            let first = true;
            for (const t of mp.tracks.filter(t => t.type === "sub" && picked.indexOf(t["external-filename"]) < 0)) {
                r.push({ key: "t:" + t.id, group: first && !view.anime ? "In the player" : "", label: trackName(t),
                    sub: (t.title === "YouTube" || view.anime) && /^(ja|jpn)/.test(t.lang || "") ? "Word lookup works on it"
                        : t.title && t.lang ? t.title : !t.lang && t["external-filename"] ? String(t["external-filename"]).replace(/^.*\//, "") : "",
                    selected: !!subTrack && subTrack.id === t.id });
                first = false;
            }
            // YouTube's: the languages read here first
            const pref = ["ja", "en", "vi"];
            const rank = c => { const i = pref.indexOf(c.lang.split("-")[0]); return (i < 0 ? 9 : i) * 2 + (c.kind === "auto" ? 1 : 0); };
            const caps = (opts ? opts.captions : []).slice().sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name));
            first = true;
            for (const c of caps) {
                const path = view.capPaths[c.key];
                r.push({ key: "c:" + c.key, cap: c, group: first ? "From YouTube" : "", label: capLabel(c),
                    selected: !!path && !!subTrack && subTrack["external-filename"] === path, busy: view.capLoading === c.key });
                first = false;
            }
            if (view.anime) {
                const jk = view.jimaku;
                if (!jk || jk.path === "")
                    break;
                if (!jk.hasKey) {
                    r.push({ key: "wait", group: "From Jimaku", label: "No Jimaku API key", sub: "Add it in m3e-mpv (Alt+j)" });
                    break;
                }
                const cur = jk.current;
                first = true;
                for (const c of jk.candidates) {
                    const here = !!cur && c.name === cur.chosen;
                    r.push({ key: "j:" + c.name, jk: c, group: first ? "From Jimaku" : "", label: c.name.replace(/\.[^.]+$/, ""),
                        sub: c.blocked ? String(c.blocked) : here ? "In use" : c.cls === "bi" ? "中日 · the Chinese is cleaned out" : "",
                        busy: jkPicking === c.name && jk.searching });
                    first = false;
                }
                r.push({ key: "jsearch", glyph: "refresh", group: first ? "From Jimaku" : "",
                    label: jk.candidates.length > 0 ? "Search again" : "Search Jimaku",
                    sub: jk.searching && jkPicking === "" ? "Searching…" : cur && cur.state === "none" ? "Nothing found last time" : "",
                    busy: jk.searching && jkPicking === "" });
                break;
            }
            if (!opts)
                r.push({ key: "wait", group: "From YouTube", label: optsFailed ? "Couldn't load YouTube's captions" : "Loading…", busy: !optsFailed });
            else if (caps.length === 0)
                r.push({ key: "wait", group: "From YouTube", label: "This video has none" });
            break;
        }
        }
        return r;
    }
    onRowsChanged: index = Math.max(0, Math.min(index, rows.length - 1))
    // the Jimaku file being fetched (its row spins)
    property string jkPicking: ""
    Connections {
        target: sheet.view.jimaku
        function onSearchingChanged() { if (!sheet.view.jimaku.searching) sheet.jkPicking = ""; }
    }

    // ---- pages ----
    property int _dir: 1
    function go(p) {
        _dir = p === "root" ? -1 : 1;
        const from = page;
        page = p;
        // on a list: its current choice; back at the root: the row it came from
        const at = p === "root" ? rows.findIndex(r => r.key === from) : rows.findIndex(r => r.selected);
        index = Math.max(0, at);
        hoverHeld = false;
        pageBox.resetScroll();
        pageIn.jump(0);
        pageIn.target = 1;
        _last = Qt.point(-1, -1);
    }
    SpringValue {
        id: pageIn
        target: 1
        stiffness: 500
        ratio: 0.9
        epsilon: 0.002
    }

    function act(r) {
        if (!r || r.key === "wait")
            return;
        if (r.drill)
            return go(r.key);
        // a style row: OK steps to the next choice, round
        if (r.choices)
            return TvAnime.setSubStyle(r.key, (r.at + 1) % r.choices.length);
        if (r.key === "danmaku") {
            TvYouTube.setDanmaku(!TvYouTube.danmaku);
        } else if (r.key === "autoplay") {
            if (view.anime)
                TvAnime.setAutoplay(!TvAnime.autoplay);
            else
                TvYouTube.setAutoplay(!TvYouTube.autoplay);
        } else if (r.key.startsWith("q:")) {
            const h = parseInt(r.key.slice(2));
            if (h !== TvYouTube.quality)
                view.setQuality(h);
            close();
        } else if (r.key.startsWith("s:")) {
            const s = parseFloat(r.key.slice(2));
            mp.setProperty("speed", s);
            // (YouTube's is kept for the next videos)
            if (!view.anime)
                TvYouTube.setSpeed(s);
            go("root");
        } else if (r.key.startsWith("a:")) {
            mp.setProperty("aid", parseInt(r.key.slice(2)));
            go("root");
        } else if (r.key === "off") {
            mp.setProperty("sub-visibility", false);
            if (view.anime)
                view.rememberSub(null);
            go("root");
        } else if (r.key.startsWith("t:")) {
            const id = parseInt(r.key.slice(2));
            mp.setProperty("sid", id);
            mp.setProperty("sub-visibility", true);
            if (view.anime)
                view.rememberSub(mp.tracks.find(t => t.type === "sub" && t.id === id));
            go("root");
        } else if (r.jk) {
            jkPicking = r.jk.name;
            view.jimaku.pick(r.jk);
            // (Jimaku's file comes in as a "jimaku" track; the part keeps it)
            view.rememberSub({ lang: "ja", title: "jimaku", "external-filename": r.jk.name });
        } else if (r.key === "jsearch") {
            jkPicking = "";
            view.jimaku.fetch(true);
        } else if (r.cap) {
            view.pickCaption(r.cap);
        }
    }
    // up | down | left | right | ok | back
    function key(name) {
        if (name === "up")
            index = Math.max(0, index - 1);
        else if (name === "down")
            index = Math.min(rows.length - 1, index + 1);
        else if (name === "ok")
            act(rows[index]);
        else if ((name === "left" || name === "right") && rows[index] && rows[index].choices)
            TvAnime.setSubStyle(rows[index].key, rows[index].at + (name === "left" ? -1 : 1));
        else if (name === "back" || name === "left" && page !== "root")
            page === "root" ? close() : go("root");
        else if (name === "right" && rows[index] && rows[index].drill)
            act(rows[index]);
    }
    // a YouTube track that finished loading: back to the root, like the other picks
    Connections {
        target: sheet.view
        function onCaptionReady() { if (sheet.up && sheet.page === "captions") sheet.go("root"); }
    }

    // hover takes the focus only after a real pointer move (not the sheet sliding in under a resting pointer)
    property point _last: Qt.point(-1, -1)
    function pointerMoved(p) {
        const moved = _last.x >= 0 && (p.x !== _last.x || p.y !== _last.y);
        _last = p;
        return moved;
    }

    // how much of the screen's right side the card covers (springing with it): the subtitle line centres in the rest
    readonly property real cover: k.value * (card.width + 48)

    // the scrim; a click on it closes the sheet
    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.4 * k.value
    }
    MouseArea {
        anchors.fill: parent
        enabled: sheet.up
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onClicked: m => m.button === Qt.RightButton && sheet.page !== "root" ? sheet.go("root") : sheet.close()
        onWheel: wheel => wheel.accepted = true
    }

    Item {
        id: card
        width: 560
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: 24
        x: parent.width - width - 24 + 48 * (1 - k.value)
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
            color: Colors.surface_container
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.RightButton
            onClicked: sheet.key("back")
            onWheel: wheel => sheet.key(wheel.angleDelta.y < 0 ? "down" : "up")
        }

        // the page: its title (with a way back on a list), then its rows
        Item {
            id: pageBox
            anchors.fill: parent
            opacity: pageIn.value
            transform: Translate { x: 48 * sheet._dir * (1 - pageIn.value) }

            Row {
                id: head
                x: sheet.page === "root" ? 40 : 24
                y: 36
                spacing: 8
                Item {
                    visible: sheet.page !== "root"
                    width: 48
                    height: 48
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "transparent"
                        StateLayer {
                            tint: Colors.on_surface
                            hovered: backHover.hovered
                            pressed: backTap.pressed
                        }
                    }
                    Icon {
                        anchors.centerIn: parent
                        name: "arrow_back"
                        size: 24
                        color: Colors.on_surface
                    }
                    HoverHandler {
                        id: backHover
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        id: backTap
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: sheet.go("root")
                    }
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "headlineSmall"
                    preset: "editorial"
                    emphasized: true
                    text: ({ root: "Settings", quality: "Quality", speed: "Speed", captions: view.anime ? "Subtitles" : "Captions", audio: "Audio", style: "Subtitle style" })[sheet.page]
                }
            }

            // where each row sits (a group's first row carries its label above it)
            readonly property int labelH: 48
            readonly property int groupGap: 16
            function rowY(i) {
                let y = 0;
                for (let j = 0; j <= i && j < sheet.rows.length; j++) {
                    if (sheet.rows[j].group)
                        y += (j > 0 ? groupGap : 0) + labelH;
                    if (j < i)
                        y += TvMetrics.listRowH + TvMetrics.listGap;
                }
                return y;
            }
            readonly property real _want: Math.max(0, Math.min(list.height - viewport.height, rowY(sheet.index) - viewport.height / 2 + TvMetrics.listRowH / 2))
            property real _held: 0
            Connections {
                target: sheet
                function onHoverHeldChanged() { if (sheet.hoverHeld) pageBox._held = scroll.value; }
            }
            SpringValue {
                id: scroll
                target: sheet.hoverHeld ? pageBox._held : pageBox._want
                stiffness: 380
                ratio: 0.85
                epsilon: 0.3
            }
            // a new page starts scrolled to its focused row (jump drops the bound target: bind it again)
            function resetScroll() {
                scroll.jump(_want);
                scroll.target = Qt.binding(() => sheet.hoverHeld ? pageBox._held : pageBox._want);
            }

            ClippingRectangle {
                id: viewport
                x: 24
                y: 36 + 48 + 20
                width: parent.width - 48
                height: parent.height - y - 24
                radius: Motion.shapeLarge
                color: "transparent"

                Column {
                    id: list
                    y: -scroll.value
                    width: parent.width
                    spacing: TvMetrics.listGap

                    Repeater {
                        model: sheet.rows
                        delegate: Item {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool focused: sheet.index === index
                            readonly property bool first: index === 0 || !!modelData.group
                            readonly property bool last: index === sheet.rows.length - 1 || !!(sheet.rows[index + 1] || {}).group
                            readonly property int head: modelData.group ? (index > 0 ? pageBox.groupGap : 0) + pageBox.labelH : 0
                            readonly property bool selected: !!modelData.selected
                            readonly property bool idle: modelData.key === "wait"
                            width: list.width
                            height: head + TvMetrics.listRowH

                            StyledText {
                                visible: !!row.modelData.group
                                x: 16
                                y: row.head - pageBox.labelH + 12
                                role: "titleSmall"
                                preset: "eyebrow"
                                emphasized: true
                                color: Colors.on_surface_variant
                                text: row.modelData.group || ""
                            }

                            Item {
                                id: plate
                                y: row.head
                                width: parent.width
                                height: TvMetrics.listRowH

                                SpringValue {
                                    id: rc
                                    target: row.focused ? 1 : 0
                                    stiffness: 800
                                    ratio: 0.8
                                    epsilon: 0.002
                                }
                                readonly property real _in: Motion.shapeExtraSmall + (Motion.shapeLarge - Motion.shapeExtraSmall) * rc.value
                                // focused = M3E accentContainer fill with its own content colour; not an idle row
                                readonly property bool _lit: row.focused && sheet.up && !row.idle
                                readonly property color _bg: _lit ? TvState.accentContainer : row.selected ? Colors.secondary_container : Colors.surface_container_high
                                readonly property color _fg: _lit ? TvState.onAccentContainer : row.selected ? Colors.on_secondary_container : Colors.on_surface
                                readonly property color _fg2: _lit || row.selected ? Qt.alpha(_fg, 0.8) : Colors.on_surface_variant
                                Rectangle {
                                    anchors.fill: parent
                                    topLeftRadius: row.first ? Motion.shapeLarge : plate._in
                                    topRightRadius: row.first ? Motion.shapeLarge : plate._in
                                    bottomLeftRadius: row.last ? Motion.shapeLarge : plate._in
                                    bottomRightRadius: row.last ? Motion.shapeLarge : plate._in
                                    color: plate._bg
                                    Behavior on color { ColorFade {} }
                                    StateLayer {
                                        tint: plate._fg
                                        focused: row.focused && sheet.up && !row.idle
                                        pressed: row.focused && sheet.pressing
                                    }
                                }

                                Icon {
                                    id: lead
                                    visible: !!row.modelData.glyph
                                    x: 24
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: row.modelData.glyph || "tune"
                                    size: 28
                                    color: plate._fg2
                                }
                                Column {
                                    x: lead.visible ? 72 : 24
                                    width: parent.width - x - (choiceRow.visible ? choiceRow.width + 32 : 80)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    StyledText {
                                        width: parent.width
                                        role: "titleMedium"
                                        emphasized: row.focused || row.selected
                                        elide: Text.ElideRight
                                        jp: /[぀-ヿ一-鿿]/.test(text)
                                        color: row.idle ? Colors.on_surface_variant : plate._fg
                                        text: row.modelData.label
                                    }
                                    SwapText {
                                        visible: !!row.modelData.sub
                                        width: parent.width
                                        role: "bodyMedium"
                                        elide: Text.ElideRight
                                        color: plate._fg2
                                        value: row.modelData.sub || ""
                                    }
                                }
                                // trailing: a check on the choice, a chevron on the root's rows, a spinner while loading
                                Icon {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 24
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !row.modelData.busy && (row.selected || !!row.modelData.drill)
                                    name: row.modelData.drill ? "chevron_right" : "check"
                                    size: 24
                                    color: plate._fg2
                                }
                                // a style row: its choices as a connected button group (the current one rounds fully)
                                Row {
                                    id: choiceRow
                                    visible: !!row.modelData.choices
                                    anchors.right: parent.right
                                    anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    Repeater {
                                        model: row.modelData.choices || []
                                        delegate: ConnectedButton {
                                            required property var modelData
                                            required property int index
                                            readonly property int n: (row.modelData.choices || []).length
                                            height: 48
                                            position: index === 0 ? "first" : index === n - 1 ? "last" : "middle"
                                            text: modelData
                                            selected: row.modelData.at === index
                                            onClicked: {
                                                sheet.index = row.index;
                                                TvAnime.setSubStyle(row.modelData.key, index);
                                            }
                                        }
                                    }
                                }
                                Switch {
                                    visible: row.modelData.switchOn !== undefined
                                    anchors.right: parent.right
                                    anchors.rightMargin: 24
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: row.modelData.switchOn === true
                                    onToggled: {
                                        sheet.index = row.index;
                                        sheet.act(row.modelData);
                                    }
                                }
                                LoadingIndicator {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 40
                                    height: 40
                                    color: row.focused ? TvState.onAccentContainer : TvState.accent
                                    visible: !!row.modelData.busy && sheet.visible
                                    running: visible
                                }

                                HoverHandler {
                                    cursorShape: row.idle ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onPointChanged: if (hovered && sheet.up && sheet.pointerMoved(point.scenePosition)) sheet.hoverPick(row.index)
                                }
                                TapHandler {
                                    gesturePolicy: TapHandler.WithinBounds
                                    onTapped: {
                                        sheet.index = row.index;
                                        // (a style row changes by its buttons only)
                                        if (!row.modelData.choices)
                                            sheet.act(row.modelData);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
