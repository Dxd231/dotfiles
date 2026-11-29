import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The search page (TvState page kind "search"): a big pill field where the details title sits, a connected M3E
// scope switcher underneath (YouTube · Spotify · Library), separate persisted recents per service, and results.
// Enter searches the active scope (Library filters as you type); Tab cycles scopes; Down moves field → scopes →
// recents/results; Esc (or Backspace on an empty field) goes back.
Item {
    id: sp

    property var page: null
    // where the keys go back to when the field lets go of them
    property Item stage: null
    readonly property bool _keys: !!page && TvState.page === page
    readonly property bool fieldFocus: _keys && TvState.searchFocus === "field"
    readonly property var _res: TvState.searchItems
    readonly property var _scopes: [
        { id: "youtube", label: "YouTube", icon: "smart_display" },
        { id: "spotify", label: "Spotify", icon: "music_note" },
        { id: "library", label: "Library", icon: "video_library" }
    ]

    on_KeysChanged: {
        if (_keys)
            TvState.searchNav = spotifyNav;
        else if (TvState.searchNav === spotifyNav)
            TvState.searchNav = null;
    }
    Component.onDestruction: if (TvState.searchNav === spotifyNav) TvState.searchNav = null
    onFieldFocusChanged: {
        if (fieldFocus)
            input.forceActiveFocus();
        else if (input.activeFocus && stage)
            stage.forceActiveFocus();
    }
    onPageChanged: if (page) {
        input.text = TvState.searchText;
        spotifyNav.reset();
        arrive.jump(0);
        arrive.target = 1;
        if (fieldFocus)
            input.forceActiveFocus();
    }

    // structured 2D navigator for Spotify results (artists row → 2-col songs → albums row)
    QtObject {
        id: spotifyNav
        property string section: ""
        property int index: -1

        readonly property var _secs: {
            const out = [];
            if (TvMusic.artistResults.length > 0) out.push("artists");
            if (TvMusic.trackResults.length > 0) out.push("tracks");
            if (TvMusic.albumResults.length > 0) out.push("albums");
            return out;
        }
        function _list(sec) {
            return sec === "artists" ? TvMusic.artistResults
                : sec === "tracks" ? TvMusic.trackResults
                : sec === "albums" ? TvMusic.albumResults : [];
        }
        readonly property var item: {
            const list = _list(section);
            return index >= 0 && index < list.length ? list[index] : null;
        }
        function reset() {
            section = "";
            index = -1;
            spScroll.target = 0;
        }
        function enter() {
            const secs = _secs;
            if (secs.length === 0)
                return;
            section = secs[0];
            index = 0;
            _ensureVisible();
        }
        function focusAt(sec, i) {
            TvState.searchFocus = "results";
            section = sec;
            index = i;
            if (!TvState.pointerMode)
                _ensureVisible();
        }
        function move(dir) {
            const secs = _secs;
            if (secs.length === 0)
                return false;
            let si = secs.indexOf(section);
            if (si < 0) {
                enter();
                return true;
            }
            const list = _list(section);
            const n = list.length;
            if (section === "tracks") {
                if (dir === "left") {
                    index = Math.max(0, index - 1);
                } else if (dir === "right") {
                    index = Math.min(n - 1, index + 1);
                } else if (dir === "up") {
                    if (index >= 2) {
                        index -= 2;
                    } else if (si > 0) {
                        section = secs[si - 1];
                        index = Math.min(index, _list(section).length - 1);
                    } else {
                        section = "";
                        index = -1;
                        return false;
                    }
                } else if (dir === "down") {
                    if (index + 2 < n) {
                        index += 2;
                    } else if (si + 1 < secs.length) {
                        section = secs[si + 1];
                        index = 0;
                    }
                }
            } else {
                if (dir === "left") {
                    index = Math.max(0, index - 1);
                } else if (dir === "right") {
                    index = Math.min(n - 1, index + 1);
                } else if (dir === "up") {
                    if (si > 0) {
                        section = secs[si - 1];
                        const prev = _list(section);
                        index = section === "tracks" ? Math.max(0, prev.length - (prev.length % 2 === 0 ? 2 : 1)) : 0;
                    } else {
                        section = "";
                        index = -1;
                        return false;
                    }
                } else if (dir === "down") {
                    if (si + 1 < secs.length) {
                        section = secs[si + 1];
                        index = 0;
                    }
                }
            }
            _ensureVisible();
            return true;
        }
        function ok() {
            const it = item;
            if (!it)
                return;
            if (section === "tracks")
                TvState.act(it, null);
            else
                TvState.openDetails(it);
        }
        function _ensureVisible() {
            if (TvState.pointerMode)
                return;
            const targetItem = section === "artists" ? artistsSec
                : section === "tracks" ? tracksSec
                : section === "albums" ? albumsSec : null;
            if (!targetItem)
                return;
            let y = targetItem.y;
            if (section === "tracks" && index >= 0)
                y += 44 + Math.floor(index / 2) * 94;
            const maxY = Math.max(0, spContent.height - spotifyView.height);
            spScroll.target = Math.max(0, Math.min(maxY, y - 32));
        }
    }

    SpringValue {
        id: arrive
        stiffness: 300
        ratio: 0.85
        epsilon: 0.002
    }

    // ---- the field ----
    Item {
        id: field
        x: TvMetrics.safeX
        y: 112 + 48 * (1 - arrive.value)
        width: TvMetrics.listWidth
        height: 80
        opacity: arrive.value

        SpringValue {
            id: grow
            target: sp.fieldFocus ? 1.03 : 1
            stiffness: 800
            ratio: 0.6
            epsilon: 0.0005
        }
        Item {
            anchors.fill: parent
            scale: grow.value
            Elevation {
                anchors.fill: parent
                level: sp.fieldFocus ? 3 : 1
                radius: height / 2
            }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: sp.fieldFocus ? Qt.alpha(Colors.surface_container_highest, 0.92) : Qt.alpha(Colors.surface_container_high, 0.80)
                Behavior on color { ColorFade {} }
                StateLayer {
                    tint: TvState.accent
                    focused: sp.fieldFocus
                }
            }
            Icon {
                id: glass
                x: 28
                anchors.verticalCenter: parent.verticalCenter
                name: "search"
                size: 32
                color: sp.fieldFocus ? TvState.accent : Colors.on_surface_variant
            }
            TextInput {
                id: input
                anchors.left: glass.right
                anchors.leftMargin: 20
                anchors.right: busy.left
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                readonly property bool _jp: /[぀-ヿ一-鿿]/.test(text)
                font.family: _jp ? Typography.familyJp : Typography.family
                font.pixelSize: Typography.size("headlineSmall")
                font.weight: Typography.weight("headlineSmall", true, _jp)
                color: Colors.on_surface
                selectionColor: TvState.accentContainer
                selectedTextColor: TvState.textOnAccentContainer
                cursorVisible: activeFocus
                clip: true
                onTextChanged: () => TvState.searchText = text
                // a recent search picked fills the field
                Connections {
                    target: TvState
                    function onSearchTextChanged() { if (input.text !== TvState.searchText) input.text = TvState.searchText; }
                }
                onAccepted: {
                    TvState.runSearch(text);
                    view.restart();
                }
                // Backspace on an empty field leaves the page; Tab / Shift+Tab cycles the active search scope
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Backspace && text === "") {
                        event.accepted = false;
                        return;
                    }
                    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                        const n = TvState.searchScopes.length;
                        const cur = TvState.searchScopes.indexOf(TvState.searchScope);
                        const next = (cur + (event.key === Qt.Key_Backtab ? n - 1 : 1)) % n;
                        TvState.setSearchScope(TvState.searchScopes[next]);
                        event.accepted = true;
                    }
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: input.text === "" && !input.inputMethodComposing
                    role: "headlineSmall"
                    color: Colors.on_surface_variant
                    text: TvState.searchScope === "spotify" ? "Search Spotify"
                        : TvState.searchScope === "library" ? "Filter your library"
                        : "Search YouTube"
                }
            }
            LoadingIndicator {
                id: busy
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                width: TvState.searchBusy ? 48 : 0
                color: TvState.accent
                visible: TvState.searchBusy
            }
            TapHandler {
                gesturePolicy: TapHandler.WithinBounds
                onTapped: TvState.focusSearchField()
            }
        }
    }

    // ---- connected scope switcher dock + inline status ----
    Item {
        id: scopeBar
        x: TvMetrics.safeX
        y: field.y + field.height + 16
        width: TvMetrics.listWidth
        height: 52
        opacity: arrive.value

        Rectangle {
            id: scopeDock
            height: 52
            width: scopeRow.implicitWidth + 8
            radius: height / 2
            color: Qt.alpha(Colors.surface_container_high, 0.78)

            readonly property int activeIdx: Math.max(0, TvState.searchScopes.indexOf(TvState.searchScope))
            readonly property Item activeItem: scopeRep.count > activeIdx ? scopeRep.itemAt(activeIdx) : null

            SelectionFill {
                z: 0
                radius: height / 2
                color: TvState.accentContainer
                shown: !!scopeDock.activeItem
                target: scopeDock.activeItem
                    ? Qt.rect(scopeRow.x + scopeDock.activeItem.x, scopeRow.y + scopeDock.activeItem.y,
                        scopeDock.activeItem.width, scopeDock.activeItem.height)
                    : Qt.rect(0, 0, 0, 0)
            }

            Row {
                id: scopeRow
                x: 4
                y: 4
                spacing: 4
                Repeater {
                    id: scopeRep
                    model: sp._scopes
                    Item {
                        id: seg
                        required property var modelData
                        required property int index
                        readonly property bool isActive: TvState.searchScope === modelData.id
                        readonly property bool isKeyFocused: sp._keys && TvState.searchFocus === "scopes" && TvState.searchScopeIndex === index
                        width: segRow.implicitWidth + 36
                        height: 44

                        SpringValue {
                            id: segScale
                            target: seg.isKeyFocused ? (TvState.pressing ? 0.96 : 1.05) : 1
                            stiffness: 750
                            ratio: 0.65
                            epsilon: 0.0005
                        }

                        Item {
                            anchors.fill: parent
                            scale: segScale.value

                            Elevation {
                                anchors.fill: parent
                                level: seg.isKeyFocused ? 3 : 0
                                radius: height / 2
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: height / 2
                                color: seg.isKeyFocused && !seg.isActive
                                    ? Qt.alpha(Colors.surface_container_highest, 0.9)
                                    : "transparent"
                                Behavior on color { ColorFade {} }
                                StateLayer {
                                    tint: seg.isActive ? TvState.textOnAccentContainer : TvState.accent
                                    focused: seg.isKeyFocused
                                    hovered: segHover.hovered
                                }
                            }
                            Row {
                                id: segRow
                                anchors.centerIn: parent
                                spacing: 8
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: seg.modelData.icon
                                    size: 20
                                    filled: seg.isActive
                                    color: seg.isActive ? TvState.textOnAccentContainer
                                        : seg.isKeyFocused ? Colors.on_surface : Colors.on_surface_variant
                                    Behavior on color { ColorFade {} }
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    preset: "badge"
                                    emphasized: seg.isActive || seg.isKeyFocused
                                    active: seg.isActive || seg.isKeyFocused
                                    text: seg.modelData.label
                                    color: seg.isActive ? TvState.textOnAccentContainer
                                        : seg.isKeyFocused ? Colors.on_surface : Colors.on_surface_variant
                                    Behavior on color { ColorFade {} }
                                }
                            }
                        }

                        HoverHandler {
                            id: segHover
                            onHoveredChanged: if (hovered && sp._keys && TvState.pointerLive()) TvState.focusSearchScope(seg.index)
                        }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: if (sp._keys) {
                                TvState.focusSearchScope(seg.index);
                                TvState.setSearchScope(seg.modelData.id);
                            }
                        }
                    }
                }
            }
        }

        // inline status text to the right of the scope dock
        SwapText {
            anchors.left: scopeDock.right
            anchors.leftMargin: 24
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            role: "titleMedium"
            color: Colors.on_surface_variant
            value: {
                const sc = TvState.searchScope;
                const q = TvState.searchText.trim();
                const browse = TvState.searchFocus !== "results" && sp._res.length > 0 ? " · Down to browse" : "";
                if (sc === "youtube") {
                    if (TvState.searchEmpty)
                        return "Enter searches YouTube · Tab switches source";
                    if (TvYouTube.searching)
                        return "Searching YouTube…";
                    if (TvYouTube.query !== q)
                        return "Enter searches YouTube";
                    if (TvYouTube.searchError !== "")
                        return "YouTube didn't answer: " + TvYouTube.searchError;
                    return (TvYouTube.results.length > 0 ? TvYouTube.results.length + " on YouTube" : "Nothing on YouTube") + browse;
                }
                if (sc === "spotify") {
                    if (TvState.searchEmpty)
                        return "Enter searches Spotify artists, songs & albums · Tab switches source";
                    if (TvMusic.searching)
                        return "Searching Spotify…";
                    if (TvMusic.query !== q)
                        return "Enter searches Spotify";
                    if (TvMusic.searchError !== "")
                        return TvMusic.searchError;
                    return (TvMusic.results.length > 0 ? TvMusic.results.length + " on Spotify" : "Nothing on Spotify") + browse;
                }
                if (TvState.searchEmpty)
                    return "Your anime, manga, games & playlists filter as you type";
                const loc = TvState.searchLocal.length;
                return (loc > 0 ? loc + " in your library" : "Nothing in your library") + browse;
            }
        }
    }

    // ---- the recent searches (an empty field) ----
    Column {
        id: recents
        readonly property bool on: TvState.searchEmpty && TvState.searchRecents.length > 0
        x: TvMetrics.safeX
        y: 288 + 24 * (1 - shown.value)
        width: TvMetrics.listWidth
        spacing: 20
        opacity: arrive.value * shown.value
        visible: opacity > 0.01
        SpringValue {
            id: shown
            target: recents.on ? 1 : 0
            stiffness: recents.on ? 380 : 600
            ratio: recents.on ? 0.85 : 1
            epsilon: 0.002
        }
        StyledText {
            leftPadding: 8
            role: "titleLarge"
            preset: "editorial"
            emphasized: true
            text: TvState.searchScope === "spotify" ? "Recent Spotify searches" : "Recent YouTube searches"
        }
        // (a pill's 1.1 focus growth needs room at the ends: the Flow is inset)
        Flow {
            x: 8
            width: parent.width - 16
            spacing: 16
            Repeater {
                model: TvState.searchRecents
                TvPill {
                    required property string modelData
                    required property int index
                    filled: false
                    icon: "history"
                    text: modelData
                    focused: sp._keys && TvState.searchFocus === "recents" && TvState.searchRecent === index
                    pressed: focused && TvState.pressing
                    onHovered: if (sp._keys && TvState.pointerLive()) TvState.focusRecent(index)
                    onClicked: if (sp._keys) { TvState.focusRecent(index); TvState.ok(); }
                }
            }
        }
    }

    // ---- the results (YouTube & Library: 4-col 16:9 TvGrid) ----
    TvGrid {
        id: view
        y: 276
        width: parent.width
        height: parent.height - y
        opacity: arrive.value * gridShown.value
        visible: opacity > 0.01
        SpringValue {
            id: gridShown
            target: !TvState.searchEmpty && TvState.searchScope !== "spotify" ? 1 : 0
            stiffness: 600
            ratio: 1
            epsilon: 0.002
        }
        items: sp._res
        // the YouTube tab's tiles: every result keeps its title and channel under it
        shape: "tile"
        cols: TvState.searchCols
        index: TvState.searchIndex
        keys: sp._keys && TvState.searchFocus === "results" && TvState.searchScope !== "spotify"
        pressed: TvState.pressing
        onHoveredIndex: i => { if (TvState.pointerLive()) TvState.focusSearch(i); }
        onClickedIndex: i => {
            TvState.focusSearch(i);
            TvState.ok();
        }
        // a new search or scope switch: the results fill in again from the top
        Connections {
            target: TvYouTube
            function onResultsChanged() { if (!TvYouTube.searching && TvState.searchScope === "youtube") view.restart(); }
            function onQueryChanged() { if (TvState.searchScope === "youtube") view.resetScroll(); }
        }
        Connections {
            target: TvMusic
            function onResultsChanged() { if (!TvMusic.searching && TvState.searchScope === "spotify") spotifyNav.reset(); }
            function onQueryChanged() { if (TvState.searchScope === "spotify") spotifyNav.reset(); }
        }
        Connections {
            target: TvState
            function onSearchScopeChanged() { view.resetScroll(); spotifyNav.reset(); }
        }
    }

    // ---- tailored Spotify results (circular artists · 2-col expressive tracks · square albums) ----
    Item {
        id: spotifyView
        y: 276
        width: parent.width
        height: parent.height - y
        clip: true
        opacity: arrive.value * spShown.value
        visible: opacity > 0.01

        readonly property bool on: !TvState.searchEmpty && TvState.searchScope === "spotify"
            && TvMusic.query === TvState.searchText.trim() && TvMusic.results.length > 0

        SpringValue {
            id: spShown
            target: spotifyView.on ? 1 : 0
            stiffness: spotifyView.on ? 420 : 620
            ratio: spotifyView.on ? 0.88 : 1
            epsilon: 0.002
        }
        SpringValue {
            id: spScroll
            stiffness: 320
            ratio: 0.92
            epsilon: 0.5
        }
        WheelHandler {
            enabled: spotifyView.visible
            onWheel: event => {
                TvState.pointerMoved();
                const maxY = Math.max(0, spContent.height - spotifyView.height);
                spScroll.target = Math.max(0, Math.min(maxY, spScroll.target - event.angleDelta.y * 0.9));
            }
        }

        Column {
            id: spContent
            x: TvMetrics.safeX
            y: -spScroll.value
            width: TvMetrics.listWidth
            spacing: 36
            topPadding: 12
            bottomPadding: 72

            // 1. Artists (circular TvCards morphing to cookie9 on focus)
            Column {
                id: artistsSec
                width: parent.width
                spacing: 20
                visible: TvMusic.artistResults.length > 0

                StyledText {
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    text: "Artists"
                }
                Row {
                    x: 12
                    spacing: 24
                    Repeater {
                        model: TvMusic.artistResults
                        TvCard {
                            required property var modelData
                            required property int index
                            item: modelData
                            shape: "square"
                            focused: sp._keys && TvState.searchFocus === "results" && TvState.searchScope === "spotify"
                                && spotifyNav.section === "artists" && spotifyNav.index === index
                            pressed: focused && TvState.pressing
                            onHovered: if (sp._keys && TvState.pointerLive()) spotifyNav.focusAt("artists", index)
                            onClicked: if (sp._keys) { spotifyNav.focusAt("artists", index); spotifyNav.ok(); }
                        }
                    }
                }
            }

            // 2. Songs (2-column expressive grouped track rows)
            Column {
                id: tracksSec
                width: parent.width
                spacing: 18
                visible: TvMusic.trackResults.length > 0

                StyledText {
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    text: "Songs"
                }
                Grid {
                    width: parent.width
                    columns: 2
                    columnSpacing: 20
                    rowSpacing: 14
                    Repeater {
                        model: TvMusic.trackResults
                        Item {
                            id: trRow
                            required property var modelData
                            required property int index
                            readonly property bool focused: sp._keys && TvState.searchFocus === "results" && TvState.searchScope === "spotify"
                                && spotifyNav.section === "tracks" && spotifyNav.index === index
                            readonly property bool down: focused && TvState.pressing
                            width: (tracksSec.width - 20) / 2
                            height: 80

                            SpringValue {
                                id: trScale
                                target: trRow.focused ? (trRow.down ? 0.98 : 1.025) : 1
                                stiffness: 760
                                ratio: 0.65
                                epsilon: 0.0005
                            }
                            SpringValue {
                                id: trRad
                                target: trRow.focused ? Motion.shapeLarge : Motion.shapeMedium
                                stiffness: 760
                                ratio: 0.8
                                epsilon: 0.05
                            }

                            Item {
                                anchors.fill: parent
                                scale: trScale.value

                                Elevation {
                                    anchors.fill: parent
                                    level: trRow.focused ? 3 : 0
                                    radius: trRad.value
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: trRad.value
                                    color: trRow.focused ? TvState.accentContainer : Qt.alpha(Colors.surface_container_high, 0.72)
                                    Behavior on color { ColorFade {} }
                                    StateLayer {
                                        tint: trRow.focused ? TvState.textOnAccentContainer : TvState.accent
                                        focused: trRow.focused
                                        hovered: trHover.hovered
                                    }
                                }

                                ClippingRectangle {
                                    id: trArt
                                    x: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 56
                                    height: 56
                                    radius: Motion.shapeSmall
                                    color: Colors.surface_container_highest
                                    Image {
                                        anchors.fill: parent
                                        source: trRow.modelData.thumb || ""
                                        fillMode: Image.PreserveAspectCrop
                                        sourceSize.width: 112
                                        sourceSize.height: 112
                                        asynchronous: true
                                    }
                                    Icon {
                                        anchors.centerIn: parent
                                        visible: !trRow.modelData.thumb
                                        name: "music_note"
                                        size: 24
                                        color: Colors.on_surface_variant
                                    }
                                }

                                Column {
                                    anchors.left: trArt.right
                                    anchors.leftMargin: 16
                                    anchors.right: trMeta.left
                                    anchors.rightMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2

                                    StyledText {
                                        width: parent.width
                                        role: "titleMedium"
                                        emphasized: true
                                        elide: Text.ElideRight
                                        text: trRow.modelData.title || ""
                                        color: trRow.focused ? TvState.textOnAccentContainer : Colors.on_surface
                                        Behavior on color { ColorFade {} }
                                    }
                                    StyledText {
                                        width: parent.width
                                        role: "bodyMedium"
                                        elide: Text.ElideRight
                                        text: [trRow.modelData.byline || trRow.modelData.detail || "", trRow.modelData.albumName || ""]
                                            .filter((s, i, a) => s !== "" && a.indexOf(s) === i).join(" · ")
                                        color: trRow.focused ? Qt.alpha(TvState.textOnAccentContainer, 0.82) : Colors.on_surface_variant
                                        Behavior on color { ColorFade {} }
                                    }
                                }

                                Row {
                                    id: trMeta
                                    anchors.right: parent.right
                                    anchors.rightMargin: 18
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 10
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        preset: "clock"
                                        text: trRow.modelData.duration || ""
                                        color: trRow.focused ? TvState.textOnAccentContainer : Colors.on_surface_variant
                                        Behavior on color { ColorFade {} }
                                    }
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: "play_arrow"
                                        size: 22
                                        filled: true
                                        visible: trRow.focused
                                        color: TvState.textOnAccentContainer
                                    }
                                }
                            }

                            HoverHandler {
                                id: trHover
                                onHoveredChanged: if (hovered && sp._keys && TvState.pointerLive()) spotifyNav.focusAt("tracks", trRow.index)
                            }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                onTapped: if (sp._keys) { spotifyNav.focusAt("tracks", trRow.index); spotifyNav.ok(); }
                            }
                        }
                    }
                }
            }

            // 3. Albums (square TvCards)
            Column {
                id: albumsSec
                width: parent.width
                spacing: 20
                visible: TvMusic.albumResults.length > 0

                StyledText {
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    text: "Albums"
                }
                Row {
                    x: 12
                    spacing: 24
                    Repeater {
                        model: TvMusic.albumResults
                        TvCard {
                            required property var modelData
                            required property int index
                            item: modelData
                            shape: "square"
                            focused: sp._keys && TvState.searchFocus === "results" && TvState.searchScope === "spotify"
                                && spotifyNav.section === "albums" && spotifyNav.index === index
                            pressed: focused && TvState.pressing
                            onHovered: if (sp._keys && TvState.pointerLive()) spotifyNav.focusAt("albums", index)
                            onClicked: if (sp._keys) { spotifyNav.focusAt("albums", index); spotifyNav.ok(); }
                        }
                    }
                }
            }
        }
    }
}
