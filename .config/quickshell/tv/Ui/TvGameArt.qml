import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// TV's Change art page (U8, plan let-s-begin-the-tv-streamed-pebble.md; user picks 2026-11-16), pushed over a game's
// details page by its Change art pill (TvState.openGameArt; page kind "gameArt", Back pops it). Left: a live preview,
// the Games tab's banner in small (hero full-bleed, logo, box art, icon), every picture the game's own except the
// kind being chosen, which follows the focused option (a cross-fade; the other three dim). Under it the option's
// source and size. Right: the kinds as a connected button group (Cover · Hero · Logo · Icon; Left / Right switch it
// and load that kind's options) over a grid shaped per kind (2:3 box art, wide heroes, logos fitted on a dark plate,
// square icons). The first card is Automatic (the pick a fresh fetch makes; choosing it clears your pick), then
// SteamGridDB's pictures and the match source's own (VNDB / IGDB) or the exe's icon. The one in use carries a check
// badge; OK / click on another downloads it (a loading indicator on the card), the check springs over, a toast says
// so. The grid scrolls on keys and clicks only; hover focuses. Its own navigator (TvState.pageNav): move, ok, back.
Item {
    id: pa

    property var page: null
    property Item stage: null
    readonly property bool _top: !!page && TvState.page === page

    Binding {
        target: TvState
        property: "pageNav"
        value: pa
        when: pa._top
    }

    // ---- data ----
    readonly property string gid: page ? page.gid || "" : ""
    // the live card item (its art paths change after a pick)
    readonly property var game: gid ? TvGames.byId(gid) : null
    readonly property var kinds: [
        { k: "cover", t: "Cover", i: "crop_portrait" },
        { k: "hero", t: "Hero", i: "panorama" },
        { k: "logo", t: "Logo", i: "title" },
        { k: "icon", t: "Icon", i: "apps" }
    ]
    property int kindI: 0
    readonly property string kind: kinds[kindI].k
    readonly property var names: ({ cover: "Cover", hero: "Hero", logo: "Logo", icon: "Icon" })
    readonly property var sourceNames: ({ sgdb: "SteamGridDB", vndb: "VNDB", igdb: "IGDB", exe: "The game's exe", auto: "Automatic" })
    readonly property var badgeNames: ({ sgdb: "SGDB", vndb: "VNDB", igdb: "IGDB", exe: "EXE" })

    // this kind's options (null while they load)
    readonly property var opts: TvGames.artOptions && TvGames.artOptions.gid === gid && TvGames.artOptions.kind === kind ? TvGames.artOptions : null
    property string err: ""
    // the one in use: "auto" or the picked url ("?" = picked before urls were kept)
    property string cur: "auto"
    readonly property var cells: opts ? [{ auto: true, source: "auto", url: "auto", thumb: "", w: 0, h: 0, style: "" }].concat(opts.options) : []
    // the picture a fresh fetch gives: what's there now when nothing is picked, else the top SteamGridDB one
    readonly property var _firstSgdb: opts ? opts.options.find(o => o.source === "sgdb") || opts.options[0] || null : null
    readonly property string autoFull: cur === "auto" ? currentOf(kind) : _firstSgdb ? _firstSgdb.url : ""
    readonly property string autoThumb: cur === "auto" ? currentOf(kind) : _firstSgdb ? _firstSgdb.thumb : ""

    function currentOf(k) {
        if (!game)
            return "";
        return k === "cover" ? game.poster || "" : k === "hero" ? (game.backdropWide ? game.thumb : "") : k === "logo" ? game.logo || "" : game.icon || "";
    }
    function fullOf(c) {
        if (!c)
            return "";
        return c.auto ? autoFull : c.url === "exe:" ? c.thumb : c.url;
    }

    // per kind: the grid card (w × h) and whether the picture is fitted (logos, icons) or cropped
    readonly property var geos: ({
        cover: { w: 168, h: 252, fit: false },
        hero: { w: 312, h: 101, fit: false },
        logo: { w: 312, h: 132, fit: true },
        icon: { w: 120, h: 120, fit: true }
    })
    readonly property var geo: geos[kind]
    readonly property int gap: 24
    // room for the 1.1 focus growth inside the grid's clip
    readonly property int inset: 24
    readonly property int previewW: 720
    readonly property int previewH: 405
    readonly property int bodyY: 236
    readonly property int gridX: TvMetrics.safeX + previewW + 64
    readonly property int gridW: width - gridX - TvMetrics.safeX
    readonly property int cols: Math.max(1, Math.floor((gridW + gap) / (geo.w + gap)))

    // ---- focus ----
    property string zone: "grid"   // chips | grid
    property int index: 0
    property int busy: -1
    readonly property var focusCell: zone === "grid" ? cells[index] || null : null
    // what the preview shows for the kind being chosen
    readonly property string focusFull: focusCell ? fullOf(focusCell) : currentOf(kind)

    onPageChanged: if (page) {
        arrive.jump(0);
        arrive.target = 1;
        zone = "grid";
        kindI = Math.max(0, kinds.findIndex(x => x.k === page.artKind));
        load();
    }

    function load() {
        // (from page, not gid: onPageChanged runs before the gid binding catches up)
        const k = kinds[kindI].k, g = page ? page.gid || "" : "";
        err = "";
        index = 0;
        gscroll.jump(0);
        cellsIn.jump(0);
        TvGames.loadArtOptions(g, k, (ok, d) => {
            if (g !== pa.gid || k !== pa.kind)
                return;
            if (!ok) {
                pa.err = String(d || "failed");
                return;
            }
            pa.cur = d.pinned ? (d.pinnedUrl || "?") : "auto";
            pa.index = Math.max(0, pa.cells.findIndex(c => c.url === pa.cur));
            pa._reveal();
            cellsIn.target = 1;
        });
    }
    function setKind(i) {
        if (i === kindI || i < 0 || i >= kinds.length)
            return;
        kindI = i;
        TvState.playCue("move");
        load();
    }

    function move(dir) {
        if (zone === "chips") {
            if (dir === "left" || dir === "right")
                setKind(kindI + (dir === "right" ? 1 : -1));
            else if (dir === "down" && cells.length > 0) {
                zone = "grid";
                TvState.playCue("move");
            }
            return;
        }
        const n = cells.length;
        let i = index;
        if (dir === "left") {
            if (i % cols > 0)
                i--;
        } else if (dir === "right") {
            if (i % cols < cols - 1 && i + 1 < n)
                i++;
        } else if (dir === "up") {
            if (i - cols >= 0)
                i -= cols;
            else {
                zone = "chips";
                TvState.playCue("move");
                return;
            }
        } else if (dir === "down") {
            if (i + cols < n)
                i += cols;
            else if (Math.floor(i / cols) < Math.floor((n - 1) / cols))
                i = n - 1;
        }
        if (i !== index) {
            index = i;
            _reveal();
            TvState.playCue("move");
        }
    }
    function ok() {
        if (zone === "chips") {
            if (cells.length > 0) {
                zone = "grid";
                TvState.playCue("move");
            }
            return;
        }
        const c = cells[index];
        if (!c || busy >= 0)
            return;
        TvState.playCue("select");
        if (c.url === cur) {
            TvState.say(c.auto ? names[kind] + " is already automatic" : "That " + names[kind].toLowerCase() + " is already in use", "check");
            return;
        }
        busy = index;
        const k = kind, g = gid, url = c.url;
        TvGames.setArt(g, k, url, ok => {
            pa.busy = -1;
            if (!ok)
                return;
            if (g === pa.gid && k === pa.kind)
                pa.cur = url;
            TvState.say(url === "auto" ? pa.names[k] + " back to automatic" : pa.names[k] + " changed", url === "auto" ? "auto_awesome" : "check");
        });
    }
    // nothing to step back through: Back leaves the page
    function back() { return false; }

    // the pointer: hover focuses (never scrolls, never switches the kind), a click focuses + OK
    function pointCell(i, press) {
        if (!_top || !press && !TvState.pointerLive())
            return;
        zone = "grid";
        index = i;
        if (press) {
            _reveal();
            ok();
        }
    }
    function pointChip(i, press) {
        if (!_top || !press && !TvState.pointerLive())
            return;
        zone = "chips";
        if (press)
            setKind(i);
    }

    // ---- scrolling (keys and clicks only) ----
    function _reveal() {
        const top = Math.floor(index / cols) * (geo.h + gap), view = gridView.height - 2 * inset;
        let s = gscroll.target;
        if (top - s < 0)
            s = top;
        if (top + geo.h - s > view)
            s = top + geo.h - view;
        gscroll.target = Math.max(0, s);
    }
    SpringValue { id: gscroll; value: 0; target: 0; stiffness: 420; ratio: 0.9; epsilon: 0.3 }
    // the cards' arrival after each load: each one a little later, rising
    SpringValue { id: cellsIn; value: 1; target: 1; stiffness: 260; ratio: 0.85; epsilon: 0.002 }
    SpringValue { id: arrive; value: 1; target: 1; stiffness: 300; ratio: 0.85; epsilon: 0.002 }

    // a picture that cross-fades to a new source once it has loaded (the old one stays until then)
    component XImage: Item {
        id: xi
        property string src: ""
        property int fill: Image.PreserveAspectCrop
        property int alignH: Image.AlignHCenter
        property bool _b: false
        readonly property bool ready: (_b ? ib : ia).status === Image.Ready && src !== ""
        onSrcChanged: _load()
        Component.onCompleted: _load()
        // a source asked for while the back image was still fading out: it loads once that one has gone
        property bool _waiting: false
        function _load() {
            _waiting = false;
            const front = _b ? ib : ia, back = _b ? ia : ib;
            if (src === front.source.toString())
                return;
            if (src === "" || back.source.toString() === src && back.status === Image.Ready) {
                back.source = src;
                _b = !_b;
                return;
            }
            // (a new source on it mid-fade blanked it: a flash through the one fading in)
            if (back.opacity > 0) {
                _waiting = true;
                return;
            }
            back.source = src;
        }
        function _done(img) {
            if (img.status === Image.Ready && img.source.toString() === src && img !== (_b ? ib : ia))
                _b = !_b;
        }
        Image {
            id: ia
            anchors.fill: parent
            fillMode: xi.fill
            horizontalAlignment: xi.alignH
            asynchronous: true
            smooth: true
            sourceSize: Qt.size(Math.round(xi.width * 1.25), Math.round(xi.height * 1.25))
            opacity: xi._b ? 0 : 1
            Behavior on opacity { Fade { speed: "default" } }
            onStatusChanged: xi._done(ia)
            onOpacityChanged: if (opacity === 0 && xi._waiting) xi._load()
        }
        Image {
            id: ib
            anchors.fill: parent
            fillMode: xi.fill
            horizontalAlignment: xi.alignH
            asynchronous: true
            smooth: true
            sourceSize: Qt.size(Math.round(xi.width * 1.25), Math.round(xi.height * 1.25))
            opacity: xi._b ? 1 : 0
            Behavior on opacity { Fade { speed: "default" } }
            onStatusChanged: xi._done(ib)
            onOpacityChanged: if (opacity === 0 && xi._waiting) xi._load()
        }
    }

    // ---- layout ----
    // eats clicks on the empty page, so nothing under it reacts
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
    }

    Column {
        x: TvMetrics.safeX
        y: 112 + 24 * (1 - arrive.value)
        opacity: arrive.value
        spacing: 4
        StyledText {
            role: "displaySmall"
            preset: "editorial"
            emphasized: true
            color: Colors.on_surface
            text: "Change art"
        }
        StyledText {
            width: pa.width - 2 * TvMetrics.safeX
            role: "titleLarge"
            color: Colors.on_surface_variant
            jp: !!pa.game && !!pa.game.jp
            elide: Text.ElideRight
            text: pa.game ? pa.game.title : ""
        }
    }

    // the live preview: the Games tab's banner in small
    Item {
        id: preview
        x: TvMetrics.safeX
        y: pa.bodyY + 32 * (1 - arrive.value)
        width: pa.previewW
        height: pa.previewH
        opacity: arrive.value

        Elevation {
            anchors.fill: parent
            level: 2
            radius: Motion.shapeExtraLarge
        }
        ClippingRectangle {
            anchors.fill: parent
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high

            Icon {
                anchors.centerIn: parent
                name: "panorama"
                size: 64
                color: Colors.on_surface_variant
                visible: !heroImg.ready
            }
            XImage {
                id: heroImg
                anchors.fill: parent
                src: pa.kind === "hero" ? pa.focusFull : pa.currentOf("hero")
            }
            // the hero steps back (darker, not paler) while another kind is chosen
            Rectangle {
                anchors.fill: parent
                color: Colors.scrim
                opacity: pa.kind === "hero" ? 0 : 0.45
                Behavior on opacity { Fade { speed: "default" } }
            }
            // the banner's own solid M3E scrim, so the logo reads
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colors.scrim, 0.38)
            }
            XImage {
                id: logoImg
                x: 32
                width: 300
                height: 110
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 32
                fill: Image.PreserveAspectFit
                alignH: Image.AlignLeft
                src: pa.kind === "logo" ? pa.focusFull : pa.currentOf("logo")
                opacity: pa.kind === "logo" ? 1 : 0.55
                Behavior on opacity { Fade { speed: "default" } }
            }
            StyledText {
                x: 32
                width: 360
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 32
                visible: !logoImg.ready
                role: "headlineMedium"
                emphasized: true
                color: Colors.on_surface
                jp: !!pa.game && !!pa.game.jp
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: pa.game ? pa.game.title : ""
                opacity: pa.kind === "logo" ? 1 : 0.55
            }
            // the icon, an app tile in the corner
            Rectangle {
                x: 24
                y: 24
                width: 72
                height: 72
                radius: Motion.shapeMedium
                color: Qt.alpha(Colors.surface_container_highest, 0.9)
                opacity: pa.kind === "icon" ? 1 : 0.55
                Behavior on opacity { Fade { speed: "default" } }
                Icon {
                    anchors.centerIn: parent
                    name: "apps"
                    size: 32
                    color: Colors.on_surface_variant
                    visible: !iconImg.ready
                }
                XImage {
                    id: iconImg
                    anchors.fill: parent
                    anchors.margins: 8
                    fill: Image.PreserveAspectFit
                    src: pa.kind === "icon" ? pa.focusFull : pa.currentOf("icon")
                }
            }
        }
        // the box art stands at the right, over the banner's edge
        Item {
            id: boxArt
            width: 150
            height: 225
            anchors.right: parent.right
            anchors.rightMargin: 32
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 32
            opacity: pa.kind === "cover" ? 1 : 0.55
            Behavior on opacity { Fade { speed: "default" } }
            Elevation {
                anchors.fill: parent
                level: 3
                radius: Motion.shapeMedium
            }
            ClippingRectangle {
                anchors.fill: parent
                radius: Motion.shapeMedium
                color: Colors.surface_container_highest
                Icon {
                    anchors.centerIn: parent
                    name: "crop_portrait"
                    size: 40
                    color: Colors.on_surface_variant
                    visible: !coverImg.ready
                }
                XImage {
                    id: coverImg
                    anchors.fill: parent
                    src: pa.kind === "cover" ? pa.focusFull : pa.currentOf("cover")
                }
            }
        }
    }

    // under the preview: the focused option's source, then its size and style
    Column {
        x: TvMetrics.safeX + 8
        y: preview.y + pa.previewH + 28
        width: pa.previewW - 16
        opacity: arrive.value
        spacing: 6
        StyledText {
            width: parent.width
            role: "titleMedium"
            emphasized: true
            color: Colors.on_surface
            elide: Text.ElideRight
            text: {
                const c = pa.focusCell;
                if (!c)
                    return pa.names[pa.kind] + " · " + (pa.cur === "auto" ? "Automatic" : "Your pick");
                return pa.names[pa.kind] + " · " + (pa.sourceNames[c.source] || c.source) + (c.url === pa.cur ? " · In use" : "");
            }
        }
        StyledText {
            width: parent.width
            role: "bodyLarge"
            color: Colors.on_surface_variant
            elide: Text.ElideRight
            text: {
                const c = pa.focusCell;
                if (!c)
                    return "Down to choose another";
                if (c.auto)
                    return "The top-voted SteamGridDB picture, else the match's own; refreshes keep following it";
                return [c.w && c.h ? c.w + " × " + c.h : "", c.style ? c.style.charAt(0).toUpperCase() + c.style.slice(1) : ""].filter(s => s).join(" · ");
            }
        }
    }

    // the kinds, a connected button group; focused, it grows from its left end
    Row {
        id: chips
        readonly property bool focusedHere: pa._top && pa.zone === "chips"
        x: pa.gridX
        y: pa.bodyY + 32 * (1 - arrive.value)
        spacing: 2
        opacity: arrive.value * (focusedHere ? 1 : 0.85)
        transformOrigin: Item.Left
        scale: chipGrow.value
        SpringValue {
            id: chipGrow
            target: chips.focusedHere ? (TvState.pressing ? TvMetrics.pressScale : TvMetrics.focusScale) : 1
            stiffness: 800
            ratio: 0.6
            epsilon: 0.0005
        }
        Repeater {
            model: pa.kinds
            ConnectedButton {
                required property var modelData
                required property int index
                height: 48
                position: index === 0 ? "first" : index === pa.kinds.length - 1 ? "last" : "middle"
                icon: modelData.i
                text: modelData.t
                selected: pa.kindI === index
                tone: selected && chips.focusedHere ? "primary" : "tonal"
                onHoveredChanged: if (hovered) pa.pointChip(index, false)
                onClicked: pa.pointChip(index, true)
            }
        }
    }

    // the options; the clip leaves `inset` all round for the focus growth
    Item {
        id: gridView
        x: pa.gridX - pa.inset
        y: pa.bodyY + 48 + 32 - pa.inset
        width: pa.gridW + 2 * pa.inset
        height: pa.height - y - 24
        clip: true

        LoadingIndicator {
            x: (parent.width - width) / 2
            y: 120
            color: TvState.accent
            visible: !pa.opts && pa.err === ""
            running: visible
        }
        StyledText {
            x: pa.inset
            y: pa.inset + 8
            width: pa.gridW
            visible: pa.err !== ""
            role: "bodyLarge"
            color: Colors.on_surface_variant
            wrapMode: Text.Wrap
            text: "Couldn't load pictures: " + pa.err
        }
        // only Automatic: say why
        StyledText {
            x: pa.inset
            y: pa.inset + pa.geo.h + pa.gap + 8
            width: pa.gridW
            visible: !!pa.opts && pa.opts.options.length === 0
            role: "bodyLarge"
            color: Colors.on_surface_variant
            wrapMode: Text.Wrap
            text: TvGames.keys.sgdb ? "SteamGridDB has no other " + pa.names[pa.kind].toLowerCase() + " for this game"
                                    : "No SteamGridDB key: add one in Settings › Games for more pictures"
        }

        Repeater {
            model: pa.cells.length
            delegate: Item {
                id: cell
                required property int index
                readonly property var c: pa.cells[index] || null
                readonly property bool lit: pa._top && pa.zone === "grid" && pa.index === index
                readonly property bool inUse: !!c && c.url === pa.cur
                readonly property real _in: Math.max(0, Math.min(1, cellsIn.value * 1.6 - Math.min(index, 12) * 0.05))
                x: pa.inset + (index % pa.cols) * (pa.geo.w + pa.gap)
                y: pa.inset + Math.floor(index / pa.cols) * (pa.geo.h + pa.gap) - gscroll.value + 24 * (1 - _in)
                width: pa.geo.w
                height: pa.geo.h
                opacity: _in * (pa.zone === "grid" && pa._top && !lit ? TvMetrics.dimOthers : 1)
                visible: opacity > 0.01 && y + height > 0 && y < gridView.height
                z: lit ? 2 : 0

                SpringValue {
                    id: grow
                    target: cell.lit ? (TvState.pressing ? TvMetrics.pressScale : TvMetrics.focusScale) : 1
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.0005
                }
                SpringValue {
                    id: corner
                    target: cell.lit ? (TvState.pressing ? TvMetrics.pressRadius : TvMetrics.focusRadius) : TvMetrics.restRadius
                    stiffness: 800
                    ratio: 0.8
                    epsilon: 0.05
                }

                Item {
                    id: face
                    anchors.fill: parent
                    scale: grow.value

                    Elevation {
                        anchors.fill: parent
                        level: cell.lit ? 3 : 0
                        radius: corner.value
                    }
                    ClippingRectangle {
                        anchors.fill: parent
                        radius: corner.value
                        // logos stand on a dark plate, like the banner they go on
                        color: pa.kind === "logo" ? Colors.surface_container_lowest : Colors.surface_container_high

                        Icon {
                            anchors.centerIn: parent
                            name: cell.c && cell.c.auto ? "auto_awesome" : "image"
                            size: 40
                            color: Colors.on_surface_variant
                            visible: pic.status !== Image.Ready
                        }
                        Image {
                            id: pic
                            anchors.fill: parent
                            anchors.margins: pa.geo.fit ? 12 : 0
                            source: !cell.c ? "" : cell.c.auto ? pa.autoThumb : cell.c.thumb || ""
                            fillMode: pa.geo.fit ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                            asynchronous: true
                            smooth: true
                            sourceSize: pa.geo.fit ? Qt.size(Math.round(width * 1.25), Math.round(height * 1.25))
                                                   : Qt.size(Math.round(pa.geo.w * 1.25), 0)
                            opacity: status === Image.Ready ? 1 : 0
                            Behavior on opacity { Fade { speed: "default" } }
                        }
                        // Automatic: the picture under a scrim, its name over it
                        Rectangle {
                            anchors.fill: parent
                            visible: !!(cell.c && cell.c.auto) && pic.status === Image.Ready
                            color: Qt.alpha(Colors.scrim, 0.55)
                        }
                        Column {
                            anchors.centerIn: parent
                            visible: !!(cell.c && cell.c.auto) && pic.status === Image.Ready
                            spacing: 4
                            Icon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                name: "auto_awesome"
                                filled: true
                                size: 24
                                color: Colors.on_surface
                            }
                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                role: "titleMedium"
                                emphasized: true
                                color: Colors.on_surface
                                // (an icon card is too narrow for the long word)
                                text: pa.geo.w < 160 ? "Auto" : "Automatic"
                            }
                        }
                        StateLayer {
                            hovered: hover.containsMouse
                            pressed: hover.pressed
                            tint: Colors.on_surface
                        }
                    }

                    // the source, a small pill in the top-left corner
                    Rectangle {
                        x: 8
                        y: 8
                        visible: !!(cell.c && !cell.c.auto) && pa.geo.h >= 100
                        width: srcText.implicitWidth + 16
                        height: 24
                        radius: height / 2
                        color: cell.lit ? TvState.accentContainer : Qt.alpha(Colors.surface_container_highest, 0.9)
                        Behavior on color { ColorFade {} }
                        StyledText {
                            id: srcText
                            anchors.centerIn: parent
                            role: "labelMedium"
                            preset: "badge"
                            color: cell.lit ? TvState.onAccentContainer : Colors.on_surface_variant
                            text: cell.c ? pa.badgeNames[cell.c.source] || "" : ""
                            Behavior on color { ColorFade {} }
                        }
                    }
                    // in use: a check that springs on
                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 8
                        width: 32
                        height: 32
                        radius: Motion.shapeFull
                        color: TvState.accent
                        scale: checkPop.value
                        visible: scale > 0.01
                        SpringValue { id: checkPop; target: cell.inUse ? 1 : 0; stiffness: 700; ratio: 0.45; epsilon: 0.002 }
                        Icon {
                            anchors.centerIn: parent
                            name: "check"
                            size: 20
                            color: TvState.onAccent
                        }
                    }
                    // fetching it
                    Rectangle {
                        anchors.fill: parent
                        radius: corner.value
                        visible: pa.busy === cell.index
                        color: Qt.alpha(Colors.scrim, 0.5)
                        LoadingIndicator {
                            anchors.centerIn: parent
                            width: Math.min(48, parent.height - 16)
                            height: width
                            color: TvState.accent
                            running: parent.visible
                        }
                    }
                }
                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: if (containsMouse) pa.pointCell(cell.index, false)
                    onClicked: pa.pointCell(cell.index, true)
                }
            }
        }
    }
}
