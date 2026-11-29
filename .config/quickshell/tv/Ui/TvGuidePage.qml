import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Arc 4 / G5: Editorial Weekly Airing & Live Schedule Page (TvState.page.kind === "guide").
// Starts cleanly below TvTopBar (zero overlap!), blurs the focused show's poster as a live cinema backdrop,
// pairs a 2-column schedule grid on the left with a lush Preview Spotlight Pane on the right!
Item {
    id: root
    anchors.fill: parent
    readonly property bool active: !!TvState.page && TvState.page.kind === "guide"

    // zone: "days" (header: 0..6 days, 7 All, 8 My Shows, 9 Refresh) | "live" | "grid" | "spotlight"
    property string zone: "grid"
    property int headerIndex: 0
    property int liveIndex: 0
    property int dayIndex: 0
    property int gridIndex: 0
    property int spotlightAction: 0
    // viewIndex is committed ONLY by keys, wheel, day/filter switches, or click — hover NEVER swaps backdrop/spotlight
    property int viewIndex: 0
    readonly property int cols: 2

    readonly property var dayBucket: (TvGuide.days && TvGuide.days[dayIndex]) ? TvGuide.days[dayIndex] : { label: "Today", items: [] }
    readonly property var focusedShow: (dayBucket.items && dayBucket.items.length > 0)
        ? dayBucket.items[Math.max(0, Math.min(dayBucket.items.length - 1, gridIndex))]
        : null
    readonly property var viewShow: (dayBucket.items && dayBucket.items.length > 0)
        ? dayBucket.items[Math.max(0, Math.min(dayBucket.items.length - 1, viewIndex))]
        : null
    readonly property var viewLibraryItem: _libraryItem(viewShow)
    readonly property bool hasLibraryAction: !!viewLibraryItem

    onViewShowChanged: {
        if (viewShow && (viewShow.score || 0) > 0) {
            scoreSpin.jump(-110);
            scoreSpin.target = 0;
        }
    }

    function _libraryItem(show) {
        return show && show.inLibrary ? TvAnime.byAlId(show.id) : null;
    }

    function _openShow(show, forceAniList) {
        if (!show)
            return;
        if (!forceAniList) {
            const lib = _libraryItem(show);
            if (lib) {
                TvState.openAnime(lib);
                return;
            }
        }
        Qt.openUrlExternally("https://anilist.co/anime/" + show.id);
        TvState.say("Opened " + show.title + " on AniList", "open_in_new");
    }

    function _selectDay(idx) {
        dayIndex = Math.max(0, Math.min(6, idx));
        gridIndex = 0;
        viewIndex = 0;
        gridScrollY.target = 0;
        gridIn.jump(0);
        gridIn.target = 1;
    }

    function _scrollGridTo(idx) {
        if (TvState.pointerMode)
            return;
        const rowH = 156;
        const r = Math.floor(Math.max(0, idx) / cols);
        const totalRows = Math.ceil((dayBucket.items || []).length / cols);
        const totalH = totalRows * rowH + 24;
        const maxY = Math.max(0, totalH - gridViewport.height);
        const rowTop = r * rowH;
        const rowBot = rowTop + rowH;
        if (rowTop < gridScrollY.target + 8)
            gridScrollY.target = Math.max(0, rowTop - 8);
        else if (rowBot > gridScrollY.target + gridViewport.height - 16)
            gridScrollY.target = Math.min(maxY, rowBot - gridViewport.height + 24);
    }

    function _scrollLiveTo(idx) {
        const cardStep = 316 + 20;
        const totalW = Math.max(0, TvGuide.liveStreams.length * cardStep - 20 + 28);
        const maxX = Math.max(0, totalW - liveViewport.width);
        const cardX = idx * cardStep;
        if (cardX < liveScrollX.target)
            liveScrollX.target = Math.max(0, cardX);
        else if (cardX + 316 + 28 > liveScrollX.target + liveViewport.width)
            liveScrollX.target = Math.min(maxX, cardX + 316 + 28 - liveViewport.width);
    }

    readonly property var _nav: QtObject {
        function move(dir) {
            const lives = TvGuide.liveStreams || [];
            const items = root.dayBucket.items || [];
            if (root.zone === "days") {
                if (dir === "left") {
                    root.headerIndex = Math.max(0, root.headerIndex - 1);
                    if (root.headerIndex <= 6) root._selectDay(root.headerIndex);
                } else if (dir === "right") {
                    root.headerIndex = Math.min(9, root.headerIndex + 1);
                    if (root.headerIndex <= 6) root._selectDay(root.headerIndex);
                } else if (dir === "down") {
                    if (lives.length > 0) {
                        root.zone = "live";
                        root.liveIndex = Math.min(root.liveIndex, lives.length - 1);
                        root._scrollLiveTo(root.liveIndex);
                    } else if (items.length > 0) {
                        root.zone = "grid";
                        root.gridIndex = Math.min(root.gridIndex, items.length - 1);
                        root.viewIndex = root.gridIndex;
                        root._scrollGridTo(root.gridIndex);
                    }
                }
            } else if (root.zone === "live") {
                if (dir === "left") {
                    root.liveIndex = Math.max(0, root.liveIndex - 1);
                    root._scrollLiveTo(root.liveIndex);
                } else if (dir === "right") {
                    root.liveIndex = Math.min(lives.length - 1, root.liveIndex + 1);
                    root._scrollLiveTo(root.liveIndex);
                } else if (dir === "up") {
                    root.zone = "days";
                    root.headerIndex = root.dayIndex;
                } else if (dir === "down" && items.length > 0) {
                    root.zone = "grid";
                    root.gridIndex = Math.min(root.gridIndex, items.length - 1);
                    root.viewIndex = root.gridIndex;
                    root._scrollGridTo(root.gridIndex);
                }
            } else if (root.zone === "grid") {
                if (dir === "left") {
                    root.gridIndex = Math.max(0, root.gridIndex - 1);
                    root.viewIndex = root.gridIndex;
                    root._scrollGridTo(root.gridIndex);
                } else if (dir === "right") {
                    if ((root.gridIndex % root.cols === root.cols - 1 || root.gridIndex === items.length - 1) && root.viewShow) {
                        root.zone = "spotlight";
                        root.spotlightAction = 0;
                    } else {
                        root.gridIndex = Math.min(items.length - 1, root.gridIndex + 1);
                        root.viewIndex = root.gridIndex;
                        root._scrollGridTo(root.gridIndex);
                    }
                } else if (dir === "down") {
                    root.gridIndex = Math.min(items.length - 1, root.gridIndex + root.cols);
                    root.viewIndex = root.gridIndex;
                    root._scrollGridTo(root.gridIndex);
                } else if (dir === "up") {
                    if (root.gridIndex < root.cols) {
                        if (lives.length > 0) {
                            root.zone = "live";
                            root.liveIndex = Math.min(root.liveIndex, lives.length - 1);
                            root._scrollLiveTo(root.liveIndex);
                        } else {
                            root.zone = "days";
                            root.headerIndex = root.dayIndex;
                        }
                    } else {
                        root.gridIndex -= root.cols;
                        root.viewIndex = root.gridIndex;
                        root._scrollGridTo(root.gridIndex);
                    }
                }
            } else if (root.zone === "spotlight") {
                if (dir === "left") {
                    if (root.spotlightAction > 0) {
                        root.spotlightAction = 0;
                    } else if (items.length > 0) {
                        root.zone = "grid";
                    }
                } else if (dir === "right") {
                    if (root.hasLibraryAction && root.spotlightAction === 0)
                        root.spotlightAction = 1;
                } else if (dir === "up") {
                    if (lives.length > 0) {
                        root.zone = "live";
                        root.liveIndex = Math.min(root.liveIndex, lives.length - 1);
                        root._scrollLiveTo(root.liveIndex);
                    } else {
                        root.zone = "days";
                        root.headerIndex = root.dayIndex;
                    }
                }
            }
            TvState.playCue("move");
        }
        function ok() {
            if (root.zone === "days") {
                if (root.headerIndex <= 6) {
                    root._selectDay(root.headerIndex);
                    if (root.dayBucket.items.length > 0) root.zone = "grid";
                } else if (root.headerIndex === 7) {
                    TvGuide.setFilter("all");
                    root.gridIndex = 0;
                    root.viewIndex = 0;
                    gridScrollY.target = 0;
                    gridIn.jump(0);
                    gridIn.target = 1;
                } else if (root.headerIndex === 8) {
                    TvGuide.setFilter("mine");
                    root.gridIndex = 0;
                    root.viewIndex = 0;
                    gridScrollY.target = 0;
                    gridIn.jump(0);
                    gridIn.target = 1;
                } else if (root.headerIndex === 9) {
                    TvGuide.refresh(true);
                }
            } else if (root.zone === "live") {
                const it = TvGuide.liveStreams[root.liveIndex];
                if (it) TvState.act(it, null);
            } else if (root.zone === "grid" && root.focusedShow) {
                root.viewIndex = root.gridIndex;
                root._openShow(root.focusedShow, false);
            } else if (root.zone === "spotlight" && root.viewShow) {
                if (root.hasLibraryAction)
                    root._openShow(root.viewShow, root.spotlightAction === 1);
                else
                    root._openShow(root.viewShow, true);
            }
        }
        function back() {
            if (root.zone === "spotlight") { root.zone = "grid"; return true; }
            if (root.zone === "grid") { root.zone = "days"; root.headerIndex = root.dayIndex; return true; }
            if (root.zone === "live") { root.zone = "days"; root.headerIndex = root.dayIndex; return true; }
            return false;
        }
    }

    onActiveChanged: {
        if (active) {
            TvState.pageNav = _nav;
            TvGuide.refresh(false);
            dayIndex = 0;
            headerIndex = 0;
            gridIndex = 0;
            viewIndex = 0;
            liveIndex = 0;
            spotlightAction = 0;
            liveScrollX.jump(0);
            gridScrollY.jump(0);
            gridIn.jump(0);
            gridIn.target = 1;
            zone = TvGuide.liveStreams.length > 0 ? "live" : (dayBucket.items.length > 0 ? "grid" : "days");
        } else if (TvState.pageNav === _nav) {
            TvState.pageNav = null;
        }
    }

    SpringValue {
        id: showK
        target: root.active ? 1 : 0
        stiffness: root.active ? 320 : 540
        ratio: 0.88
        epsilon: 0.002
    }

    opacity: showK.value
    visible: showK.value > 0.002
    enabled: active

    // Live blurred cinema backdrop of the committed airing anime (NEVER changes on hover)
    Rectangle { anchors.fill: parent; color: Colors.surface }
    Image {
        id: bgArt
        anchors.fill: parent
        visible: false
        source: root.visible && root.viewShow && (root.viewShow.banner || root.viewShow.cover)
            ? "file://" + (root.viewShow.banner || root.viewShow.cover) : ""
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: 360
        asynchronous: true
    }
    MultiEffect {
        anchors.fill: parent
        source: bgArt
        blurEnabled: true
        blur: 1.0
        blurMax: 56
        autoPaddingEnabled: false
        saturation: 0.2
        brightness: -0.24
        opacity: bgArt.status === Image.Ready ? 0.56 : 0
        Behavior on opacity { Fade { speed: "slow" } }
    }
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colors.surface, 0.72)
    }

    // Swallower + mouse-first wheel & right-click Back
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => { if (mouse.button === Qt.RightButton) TvState.back(); }
        onWheel: wheel => {
            TvState.keysDrive();
            if (wheel.angleDelta.y > 0) root._nav.move("up");
            else if (wheel.angleDelta.y < 0) root._nav.move("down");
        }
    }

    // Content starts cleanly BELOW TvTopBar (safeTop 32 + barH 56 + 28 = 116 px)
    Item {
        x: TvMetrics.safeX
        y: TvMetrics.safeTop + TvMetrics.barH + 28
        width: parent.width - 2 * TvMetrics.safeX
        height: parent.height - y - 48

        // Top row: Guide heading + gliding SelectionFill 7-day dock + All/My Shows filter + focusable Refresh pill
        Item {
            id: guideBar
            width: parent.width
            height: 56

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 14
                Icon {
                    name: "live_tv"
                    size: 28
                    color: TvState.accent
                    anchors.verticalCenter: parent.verticalCenter
                }
                StyledText {
                    role: "headlineSmall"
                    preset: "editorial"
                    emphasized: true
                    color: Colors.on_surface
                    text: "Airing & Live"
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // 7-day connected pill dock with gliding SelectionFill
            Rectangle {
                id: dayDock
                anchors.centerIn: parent
                height: 52
                width: dayRow.implicitWidth + 8
                radius: height / 2
                color: Qt.alpha(Colors.surface_container, 0.86)

                readonly property Item activeItem: dayRep.count > root.dayIndex ? dayRep.itemAt(root.dayIndex) : null

                SelectionFill {
                    z: 0
                    radius: height / 2
                    color: TvState.accentContainer
                    shown: !!dayDock.activeItem
                    target: dayDock.activeItem
                        ? Qt.rect(dayRow.x + dayDock.activeItem.x, dayRow.y + dayDock.activeItem.y,
                            dayDock.activeItem.width, dayDock.activeItem.height)
                        : Qt.rect(0, 0, 0, 0)
                }

                Row {
                    id: dayRow
                    x: 4
                    y: 4
                    spacing: 4
                    Repeater {
                        id: dayRep
                        model: TvGuide.days
                        delegate: Item {
                            id: dp
                            required property var modelData
                            required property int index
                            readonly property bool selected: root.dayIndex === index
                            readonly property bool focused: root.zone === "days" && root.headerIndex === index
                            height: 44
                            width: dayTxt.implicitWidth + 28

                            SpringValue {
                                id: dpScale
                                target: dp.focused ? (TvState.pressing ? 0.96 : 1.05) : 1
                                stiffness: 760
                                ratio: 0.65
                                epsilon: 0.0005
                            }

                            Item {
                                anchors.fill: parent
                                scale: dpScale.value

                                Elevation {
                                    anchors.fill: parent
                                    level: dp.focused ? 3 : 0
                                    radius: height / 2
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: height / 2
                                    color: dp.focused && !dp.selected
                                        ? Qt.alpha(Colors.surface_container_highest, 0.9)
                                        : "transparent"
                                    Behavior on color { ColorFade {} }
                                    StateLayer {
                                        tint: dp.selected ? TvState.textOnAccentContainer : TvState.accent
                                        hovered: dpH.hovered
                                        focused: dp.focused
                                        radius: parent.radius
                                    }
                                }
                                StyledText {
                                    id: dayTxt
                                    anchors.centerIn: parent
                                    role: "titleSmall"
                                    preset: "badge"
                                    emphasized: dp.selected || dp.focused
                                    active: dp.selected || dp.focused
                                    color: dp.selected ? TvState.textOnAccentContainer
                                        : dp.focused ? Colors.on_surface : Colors.on_surface_variant
                                    Behavior on color { ColorFade {} }
                                    text: dp.modelData.label + (dp.modelData.items.length > 0 ? " · " + dp.modelData.items.length : "")
                                }
                            }

                            HoverHandler {
                                id: dpH
                                cursorShape: Qt.PointingHandCursor
                                onHoveredChanged: if (hovered && TvState.pointerLive()) {
                                    root.zone = "days";
                                    root.headerIndex = dp.index;
                                }
                            }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                onTapped: {
                                    root.headerIndex = dp.index;
                                    root._selectDay(dp.index);
                                    if (root.dayBucket.items.length > 0) root.zone = "grid";
                                }
                            }
                        }
                    }
                }
            }

            // Right controls: connected All · My Shows filter toggle + keyboard-focusable Refresh pill
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12

                Rectangle {
                    id: filterDock
                    anchors.verticalCenter: parent.verticalCenter
                    height: 48
                    width: filterRow.implicitWidth + 8
                    radius: height / 2
                    color: Qt.alpha(Colors.surface_container, 0.86)

                    readonly property int activeIdx: TvGuide.filter === "mine" ? 1 : 0
                    readonly property Item activeItem: filterRep.count > activeIdx ? filterRep.itemAt(activeIdx) : null

                    SelectionFill {
                        z: 0
                        radius: height / 2
                        color: TvState.accentContainer
                        shown: !!filterDock.activeItem
                        target: filterDock.activeItem
                            ? Qt.rect(filterRow.x + filterDock.activeItem.x, filterRow.y + filterDock.activeItem.y,
                                filterDock.activeItem.width, filterDock.activeItem.height)
                            : Qt.rect(0, 0, 0, 0)
                    }

                    Row {
                        id: filterRow
                        x: 4
                        y: 4
                        spacing: 4
                        Repeater {
                            id: filterRep
                            model: [
                                { id: "all", label: "All", hIdx: 7 },
                                { id: "mine", label: "My Shows", hIdx: 8 }
                            ]
                            Item {
                                id: fp
                                required property var modelData
                                required property int index
                                readonly property bool selected: TvGuide.filter === modelData.id
                                readonly property bool focused: root.zone === "days" && root.headerIndex === modelData.hIdx
                                width: fpTxt.implicitWidth + 26
                                height: 40

                                SpringValue {
                                    id: fpScale
                                    target: fp.focused ? (TvState.pressing ? 0.96 : 1.05) : 1
                                    stiffness: 760
                                    ratio: 0.65
                                    epsilon: 0.0005
                                }

                                Item {
                                    anchors.fill: parent
                                    scale: fpScale.value
                                    Elevation {
                                        anchors.fill: parent
                                        level: fp.focused ? 3 : 0
                                        radius: height / 2
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: height / 2
                                        color: fp.focused && !fp.selected
                                            ? Qt.alpha(Colors.surface_container_highest, 0.9)
                                            : "transparent"
                                        Behavior on color { ColorFade {} }
                                        StateLayer {
                                            tint: fp.selected ? TvState.textOnAccentContainer : TvState.accent
                                            hovered: fpH.hovered
                                            focused: fp.focused
                                            radius: parent.radius
                                        }
                                    }
                                    StyledText {
                                        id: fpTxt
                                        anchors.centerIn: parent
                                        role: "labelLarge"
                                        preset: "badge"
                                        emphasized: fp.selected || fp.focused
                                        active: fp.selected || fp.focused
                                        text: fp.modelData.label
                                        color: fp.selected ? TvState.textOnAccentContainer
                                            : fp.focused ? Colors.on_surface : Colors.on_surface_variant
                                        Behavior on color { ColorFade {} }
                                    }
                                }

                                HoverHandler {
                                    id: fpH
                                    cursorShape: Qt.PointingHandCursor
                                    onHoveredChanged: if (hovered && TvState.pointerLive()) {
                                        root.zone = "days";
                                        root.headerIndex = fp.modelData.hIdx;
                                    }
                                }
                                TapHandler {
                                    gesturePolicy: TapHandler.WithinBounds
                                    onTapped: {
                                        root.zone = "days";
                                        root.headerIndex = fp.modelData.hIdx;
                                        TvGuide.setFilter(fp.modelData.id);
                                        root.gridIndex = 0;
                                        root.viewIndex = 0;
                                        gridScrollY.target = 0;
                                        gridIn.jump(0);
                                        gridIn.target = 1;
                                    }
                                }
                            }
                        }
                    }
                }

                TvPill {
                    anchors.verticalCenter: parent.verticalCenter
                    text: TvGuide.loading ? "Refreshing…" : "Refresh"
                    icon: "refresh"
                    filled: false
                    focused: root.zone === "days" && root.headerIndex === 9
                    pressed: focused && TvState.pressing
                    onHovered: if (TvState.pointerLive()) { root.zone = "days"; root.headerIndex = 9; }
                    onClicked: { root.zone = "days"; root.headerIndex = 9; TvGuide.refresh(true); }
                }
            }
        }

        // Expressive Live Now on YouTube Cinema Shelf (full-bleed 16:9 cards, radar LIVE pulse, focus cookie9 play medallion)

        SpringValue {
            id: liveH
            target: TvGuide.liveStreams.length > 0 ? 248 : 0
            stiffness: 340
            ratio: 0.86
            epsilon: 0.5
        }
        SpringValue {
            id: liveScrollX
            stiffness: 360
            ratio: 0.88
            epsilon: 0.5
        }

        Item {
            id: liveStrip
            // on liveStrip (an id) so the children can reach them: bare names on the unnamed parent were
            // ReferenceErrors, which left the LIVE pill and its counts blank
            readonly property int liveNowCount: TvGuide.liveStreams.filter(s => !!s.live).length
            readonly property int liveSoonCount: TvGuide.liveStreams.length - liveNowCount
            y: guideBar.height + 16
            width: parent.width
            height: liveH.value
            clip: true
            opacity: Math.min(1, liveH.value / 150)
            visible: liveH.value > 1

            // Shared radar pulse phase (CPU-safe: strictly gated on visible && active && liveStrip.liveNowCount > 0)
            property real radarPhase: 0
            NumberAnimation on radarPhase {
                running: root.visible && root.active && liveStrip.liveNowCount > 0
                from: 0
                to: 1
                duration: 1600
                loops: Animation.Infinite
                easing.type: Easing.OutCubic
                // stopped mid-pulse: the rings settle back instead of freezing there
                onRunningChanged: {
                    if (running)
                        radarRest.stop();
                    else if (liveStrip.radarPhase !== 0)
                        radarRest.restart();
                }
            }
            NumberAnimation {
                id: radarRest
                target: liveStrip
                property: "radarPhase"
                to: 0
                duration: Motion.short4
                easing.type: Easing.OutCubic
            }

            Row {
                id: liveHeader
                spacing: 12
                height: 32

                // Expressive cookie9 live badge
                ShapeBadge {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28
                    height: 28
                    shapeRest: "cookie9"
                    calmRest: false
                    spinning: root.visible && root.active && liveStrip.liveNowCount > 0
                    spinSpeed: 18
                    color: liveStrip.liveNowCount > 0 ? Colors.error : Colors.tertiary_container
                    Rectangle {
                        anchors.centerIn: parent
                        width: 8
                        height: 8
                        radius: Motion.shapeFull
                        color: liveStrip.liveNowCount > 0 ? Colors.on_error : Colors.on_tertiary_container
                    }
                }
                StyledText {
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    color: Colors.on_surface
                    text: "Live Now on YouTube"
                    anchors.verticalCenter: parent.verticalCenter
                }
                Rectangle {
                    visible: liveStrip.liveNowCount > 0
                    anchors.verticalCenter: parent.verticalCenter
                    height: 26
                    width: liveNowLbl.implicitWidth + 18
                    radius: height / 2
                    color: Colors.error_container
                    StyledText {
                        id: liveNowLbl
                        anchors.centerIn: parent
                        role: "labelMedium"
                        preset: "live"
                        emphasized: true
                        color: Colors.on_error_container
                        text: liveStrip.liveNowCount + " live"
                    }
                }
                Rectangle {
                    visible: liveStrip.liveSoonCount > 0
                    anchors.verticalCenter: parent.verticalCenter
                    height: 26
                    width: liveSoonLbl.implicitWidth + 18
                    radius: height / 2
                    color: Colors.tertiary_container
                    StyledText {
                        id: liveSoonLbl
                        anchors.centerIn: parent
                        role: "labelMedium"
                        preset: "clock"
                        emphasized: true
                        color: Colors.on_tertiary_container
                        text: liveStrip.liveSoonCount + " upcoming"
                    }
                }
            }

            Item {
                id: liveViewport
                y: liveHeader.height + 8
                width: parent.width
                height: 206
                clip: true

                readonly property real maxScroll: Math.max(0, liveRow.implicitWidth + 28 - width)

                Row {
                    id: liveRow
                    x: 14 - liveScrollX.value
                    y: 14
                    spacing: 20
                    Repeater {
                        model: TvGuide.liveStreams
                        delegate: Item {
                            id: lc
                            required property var modelData
                            required property int index
                            readonly property bool focused: root.zone === "live" && root.liveIndex === index
                            readonly property bool down: focused && TvState.pressing
                            readonly property bool isLive: !!modelData.live
                            width: 316
                            height: 178

                            opacity: root.zone === "live" && !focused ? 0.74 : 1.0
                            Behavior on opacity { Fade {} }

                            SpringValue {
                                id: lcScale
                                target: lc.focused ? (lc.down ? 0.97 : 1.065) : 1
                                stiffness: 740
                                ratio: 0.62
                                epsilon: 0.0005
                            }
                            SpringValue {
                                id: lcRad
                                target: lc.focused ? Motion.shapeExtraLargeIncreased : Motion.shapeLarge
                                stiffness: 720
                                ratio: 0.78
                                epsilon: 0.05
                            }
                            SpringValue {
                                id: lcArtZoom
                                target: lc.focused ? 1.08 : 1.0
                                stiffness: 320
                                ratio: 0.85
                                epsilon: 0.001
                            }
                            SpringValue {
                                id: lcPlayPop
                                target: lc.focused ? 1 : 0
                                stiffness: lc.focused ? 540 : 680
                                ratio: lc.focused ? 0.60 : 1.0
                                epsilon: 0.002
                            }

                            Item {
                                anchors.fill: parent
                                scale: lcScale.value

                                // Living ON-AIR tonal aura behind actually-live streams (no borders)
                                Rectangle {
                                    visible: lc.isLive
                                    anchors.centerIn: parent
                                    width: parent.width + 12 + 10 * liveStrip.radarPhase
                                    height: parent.height + 12 + 10 * liveStrip.radarPhase
                                    radius: lcRad.value + 8
                                    color: Qt.alpha(Colors.error, (lc.focused ? 0.30 : 0.16) * (1 - liveStrip.radarPhase * 0.7))
                                }

                                Elevation {
                                    anchors.fill: parent
                                    radius: lcRad.value
                                    level: lc.focused ? 3 : 1
                                }

                                ClippingRectangle {
                                    anchors.fill: parent
                                    radius: lcRad.value
                                    color: Colors.surface_container_high

                                    // Full-bleed 16:9 stream artwork with spring zoom on focus
                                    Image {
                                        anchors.fill: parent
                                        source: lc.modelData.thumb || ""
                                        fillMode: Image.PreserveAspectCrop
                                        sourceSize.width: 480
                                        asynchronous: true
                                        smooth: true
                                        scale: lcArtZoom.value
                                    }

                                    // Solid M3E tonal scrim for legible title + chips over live art
                                    Rectangle {
                                        anchors.fill: parent
                                        color: Qt.alpha(Colors.surface_container_lowest, 0.56)
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        color: Qt.alpha(TvState.accent, lc.focused ? 0.14 : 0)
                                        Behavior on color { ColorFade {} }
                                    }

                                    // Top-left LIVE (with radar ping) / UPCOMING pill
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.margins: 12
                                        height: 28
                                        width: liveTagRow.implicitWidth + 18
                                        radius: height / 2
                                        color: lc.isLive ? Colors.error : Qt.alpha(Colors.surface_container_highest, 0.88)

                                        Row {
                                            id: liveTagRow
                                            anchors.centerIn: parent
                                            spacing: 7
                                            Item {
                                                visible: lc.isLive
                                                width: 12
                                                height: 12
                                                anchors.verticalCenter: parent.verticalCenter
                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: 6 + 10 * liveStrip.radarPhase
                                                    height: width
                                                    radius: width / 2
                                                    color: Qt.alpha(Colors.on_error, 0.55 * (1 - liveStrip.radarPhase))
                                                }
                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: 7
                                                    height: 7
                                                    radius: Motion.shapeFull
                                                    color: Colors.on_error
                                                }
                                            }
                                            Icon {
                                                visible: !lc.isLive
                                                anchors.verticalCenter: parent.verticalCenter
                                                name: "schedule"
                                                size: 14
                                                color: Colors.tertiary
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                role: "labelMedium"
                                                preset: lc.isLive ? "live" : "badge"
                                                emphasized: true
                                                color: lc.isLive ? Colors.on_error : Colors.on_surface
                                                text: lc.isLive ? "LIVE" : "UPCOMING"
                                            }
                                        }
                                    }

                                    // Top-right expressive cookie9 Play medallion popping in on focus
                                    Item {
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 10
                                        width: 44
                                        height: 44
                                        scale: lcPlayPop.value
                                        rotation: -45 * (1 - lcPlayPop.value)
                                        opacity: lcPlayPop.value
                                        visible: lcPlayPop.value > 0.01

                                        ShapeBadge {
                                            anchors.fill: parent
                                            shapeRest: "cookie9"
                                            calmRest: false
                                            color: lc.isLive ? Colors.error : TvState.accent
                                            Icon {
                                                anchors.centerIn: parent
                                                name: "play_arrow"
                                                size: 24
                                                filled: true
                                                color: lc.isLive ? Colors.on_error : TvState.textOnAccent
                                            }
                                        }
                                    }

                                    // Bottom text overlay: bold title + channel kicker
                                    Column {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 14
                                        anchors.bottomMargin: 12
                                        spacing: 3

                                        StyledText {
                                            width: parent.width
                                            role: "titleMedium"
                                            emphasized: true
                                            jp: /[぀-ヿ一-鿿]/.test(lc.modelData.title || "")
                                            color: Colors.on_surface
                                            text: lc.modelData.title || ""
                                            maximumLineCount: 2
                                            wrapMode: Text.WordWrap
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            width: parent.width
                                            role: "labelMedium"
                                            emphasized: lc.focused
                                            color: lc.focused ? TvState.accent : Qt.alpha(Colors.on_surface, 0.78)
                                            Behavior on color { ColorFade {} }
                                            text: lc.modelData.detail || ""
                                            elide: Text.ElideRight
                                        }
                                    }

                                    StateLayer {
                                        tint: lc.isLive ? Colors.error : TvState.accent
                                        hovered: lcH.hovered
                                        focused: lc.focused
                                        radius: lcRad.value
                                    }
                                }
                            }

                            HoverHandler {
                                id: lcH
                                cursorShape: Qt.PointingHandCursor
                                onHoveredChanged: if (hovered && TvState.pointerLive()) {
                                    root.zone = "live";
                                    root.liveIndex = lc.index;
                                }
                            }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                onTapped: {
                                    root.zone = "live";
                                    root.liveIndex = lc.index;
                                    TvState.act(lc.modelData, null);
                                }
                            }
                        }
                    }
                }

                // Floating pointer-mode scroll arrows
                Item {
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 46
                    height: 46
                    visible: TvState.pointerMode && liveScrollX.target > 4
                    Elevation { anchors.fill: parent; radius: width / 2; level: 2 }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Colors.surface_container_highest
                        Icon { anchors.centerIn: parent; name: "chevron_left"; size: 24; color: Colors.on_surface }
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: liveScrollX.target = Math.max(0, liveScrollX.target - 672)
                    }
                }
                Item {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 46
                    height: 46
                    visible: TvState.pointerMode && liveScrollX.target < liveViewport.maxScroll - 4
                    Elevation { anchors.fill: parent; radius: width / 2; level: 2 }
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Colors.surface_container_highest
                        Icon { anchors.centerIn: parent; name: "chevron_right"; size: 24; color: Colors.on_surface }
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: liveScrollX.target = Math.min(liveViewport.maxScroll, liveScrollX.target + 672)
                    }
                }
            }
        }

        // Split Body: Left 2/3 Spring-Scrolled Schedule Grid + Right 1/3 Expressive Spotlight Pane
        SpringValue {
            id: gridScrollY
            stiffness: 320
            ratio: 0.90
            epsilon: 0.5
        }
        SpringValue {
            id: gridIn
            stiffness: 280
            ratio: 0.86
            epsilon: 0.002
        }
        SpringValue {
            id: scoreSpin
            stiffness: 180
            ratio: 0.62
            epsilon: 0.1
        }

        Item {
            id: splitBody
            y: guideBar.height + 20 + (liveH.value > 1 ? liveH.value + 16 : 0)
            width: parent.width
            height: parent.height - y

            Item {
                id: gridViewport
                width: parent.width - 456 - 28
                height: parent.height
                clip: true

                WheelHandler {
                    enabled: root.active
                    onWheel: event => {
                        TvState.pointerMoved();
                        const rowH = 156;
                        const totalRows = Math.ceil((root.dayBucket.items || []).length / root.cols);
                        const maxY = Math.max(0, totalRows * rowH + 24 - gridViewport.height);
                        gridScrollY.target = Math.max(0, Math.min(maxY, gridScrollY.target - event.angleDelta.y * 0.9));
                    }
                }

                StyledText {
                    anchors.centerIn: parent
                    visible: root.dayBucket.items.length === 0
                    role: "headlineSmall"
                    color: Colors.on_surface_variant
                    text: TvGuide.loading ? "Loading weekly airing schedule…"
                        : TvGuide.filter === "mine" ? "None of your shows air on " + root.dayBucket.label
                        : "Nothing scheduled for " + root.dayBucket.label
                }

                Grid {
                    id: scheduleGrid
                    x: 8
                    y: 8 - gridScrollY.value
                    width: parent.width - 16
                    columns: root.cols
                    columnSpacing: 16
                    rowSpacing: 16

                    Repeater {
                        model: root.dayBucket.items
                        delegate: Item {
                            id: cell
                            required property var modelData
                            required property int index
                            readonly property bool focused: root.zone === "grid" && root.gridIndex === index
                            readonly property bool committed: root.viewIndex === index
                            readonly property bool down: focused && TvState.pressing
                            readonly property bool soon: TvGuide.airingSoon(modelData.airingAt)
                            readonly property real enterK: Math.max(0, Math.min(1, (gridIn.value - Math.min(index, 7) * 0.055) / 0.55))

                            width: (scheduleGrid.width - 16) / root.cols
                            height: 140
                            opacity: enterK

                            SpringValue {
                                id: cScale
                                target: cell.focused ? (cell.down ? 0.975 : 1.03) : 1
                                stiffness: 760
                                ratio: 0.65
                                epsilon: 0.0005
                            }
                            SpringValue {
                                id: cRad
                                target: cell.focused ? Motion.shapeExtraLarge : Motion.shapeLarge
                                stiffness: 760
                                ratio: 0.8
                                epsilon: 0.05
                            }

                            Item {
                                anchors.fill: parent
                                y: 22 * (1 - cell.enterK)
                                scale: cScale.value

                                Elevation {
                                    anchors.fill: parent
                                    radius: cRad.value
                                    level: cell.focused ? 3 : 1
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: cRad.value
                                    color: cell.focused ? TvState.accentContainer
                                        : cell.committed ? Qt.alpha(Colors.surface_container_highest, 0.92)
                                        : Qt.alpha(Colors.surface_container_high, 0.84)
                                    Behavior on color { ColorFade {} }

                                    Row {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 16

                                        ClippingRectangle {
                                            width: 78
                                            height: parent.height
                                            radius: Motion.shapeMedium
                                            color: Colors.surface_container
                                            Image {
                                                anchors.fill: parent
                                                source: cell.modelData.cover ? "file://" + cell.modelData.cover : ""
                                                fillMode: Image.PreserveAspectCrop
                                                sourceSize.width: 160
                                                asynchronous: true
                                            }
                                        }

                                        Column {
                                            width: parent.width - 78 - 16
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 7

                                            Row {
                                                spacing: 8
                                                Rectangle {
                                                    height: 26
                                                    width: tTxt.implicitWidth + 16
                                                    radius: height / 2
                                                    color: cell.focused ? TvState.accent
                                                        : cell.soon ? Colors.tertiary_container
                                                        : Colors.surface_container_highest
                                                    Behavior on color { ColorFade {} }
                                                    StyledText {
                                                        id: tTxt
                                                        anchors.centerIn: parent
                                                        role: "labelMedium"
                                                        preset: "clock"
                                                        emphasized: true
                                                        color: cell.focused ? TvState.textOnAccent
                                                            : cell.soon ? Colors.on_tertiary_container
                                                            : TvState.accent
                                                        Behavior on color { ColorFade {} }
                                                        text: TvGuide.timeStr(cell.modelData.airingAt) + " · " + TvGuide.countdown(cell.modelData.airingAt)
                                                    }
                                                }
                                                Rectangle {
                                                    visible: cell.modelData.inLibrary || cell.modelData.inPlanning
                                                    height: 26
                                                    width: bTxt.implicitWidth + 16
                                                    radius: height / 2
                                                    color: cell.modelData.inLibrary ? Colors.primary_container : Colors.tertiary_container
                                                    StyledText {
                                                        id: bTxt
                                                        anchors.centerIn: parent
                                                        role: "labelMedium"
                                                        preset: "badge"
                                                        emphasized: true
                                                        color: cell.modelData.inLibrary ? Colors.on_primary_container : Colors.on_tertiary_container
                                                        text: cell.modelData.inLibrary ? "In library" : "Planning"
                                                    }
                                                }
                                            }

                                            StyledText {
                                                width: parent.width
                                                role: "titleLarge"
                                                emphasized: true
                                                jp: /[぀-ヿ一-鿿]/.test(cell.modelData.title || "")
                                                color: cell.focused ? TvState.textOnAccentContainer : Colors.on_surface
                                                Behavior on color { ColorFade {} }
                                                text: cell.modelData.title || ""
                                                elide: Text.ElideRight
                                            }

                                            StyledText {
                                                width: parent.width
                                                role: "bodyLarge"
                                                color: cell.focused ? Qt.alpha(TvState.textOnAccentContainer, 0.82) : Colors.on_surface_variant
                                                Behavior on color { ColorFade {} }
                                                text: "Ep " + cell.modelData.episode
                                                    + (cell.modelData.score ? " · " + cell.modelData.score + "%" : "")
                                                    + (cell.modelData.studio ? " · " + cell.modelData.studio
                                                        : (cell.modelData.genres && cell.modelData.genres.length ? " · " + cell.modelData.genres[0] : ""))
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    StateLayer {
                                        tint: cell.focused ? TvState.textOnAccentContainer : TvState.accent
                                        hovered: cH.hovered
                                        focused: cell.focused
                                        radius: parent.radius
                                    }
                                    HoverHandler {
                                        id: cH
                                        cursorShape: Qt.PointingHandCursor
                                        onHoveredChanged: if (hovered && TvState.pointerLive()) {
                                            root.zone = "grid";
                                            root.gridIndex = cell.index;
                                        }
                                    }
                                    TapHandler {
                                        gesturePolicy: TapHandler.WithinBounds
                                        onTapped: {
                                            root.zone = "grid";
                                            root.gridIndex = cell.index;
                                            if (root.viewIndex !== cell.index) {
                                                root.viewIndex = cell.index;
                                            } else {
                                                root._openShow(cell.modelData, false);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Right 1/3 Expressive Spotlight Pane (banner wash, poster + cookie9 score badge, SwapText, InfoPills, synopsis, smart CTA)
            Elevation {
                anchors.fill: previewPane
                radius: previewPane.radius
                level: 2
                visible: previewPane.visible
            }
            ClippingRectangle {
                id: previewPane
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 8
                anchors.bottomMargin: 8
                width: 456
                radius: Motion.shapeExtraLargeIncreased
                color: Qt.alpha(Colors.surface_container, 0.94)
                visible: !!root.viewShow

                // Subtle editorial banner wash behind the poster when a banner is available
                Image {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 210
                    source: root.viewShow && root.viewShow.banner ? "file://" + root.viewShow.banner : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 520
                    asynchronous: true
                    opacity: status === Image.Ready ? 0.34 : 0
                    Behavior on opacity { Fade { speed: "slow" } }
                }
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 220
                    color: Qt.alpha(Colors.surface_container, 0.68)
                }

                Column {
                    id: pvCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: pvActions.top
                    anchors.leftMargin: 28
                    anchors.rightMargin: 28
                    anchors.topMargin: 24
                    anchors.bottomMargin: 16
                    spacing: 14

                    // Poster + overlapping cookie9 score ShapeBadge
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 196
                        height: 278

                        Elevation {
                            anchors.fill: parent
                            radius: Motion.shapeExtraLarge
                            level: 3
                        }

                        ClippingRectangle {
                            anchors.fill: parent
                            radius: Motion.shapeExtraLarge
                            color: Colors.surface_container_high
                            Image {
                                anchors.fill: parent
                                source: root.viewShow && root.viewShow.cover ? "file://" + root.viewShow.cover : ""
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 400
                                asynchronous: true
                                smooth: true
                            }
                        }

                        Item {
                            visible: !!root.viewShow && (root.viewShow.score || 0) > 0
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.rightMargin: -18
                            anchors.topMargin: -14
                            width: 62
                            height: 62

                            ShapeBadge {
                                anchors.fill: parent
                                shapeRest: "cookie9"
                                calmRest: false
                                color: TvState.accentContainer
                                turn: scoreSpin.value
                                StyledText {
                                    anchors.centerIn: parent
                                    role: "titleMedium"
                                    preset: "clock"
                                    emphasized: true
                                    color: TvState.textOnAccentContainer
                                    text: root.viewShow && root.viewShow.score ? root.viewShow.score + "%" : ""
                                }
                            }
                        }
                    }

                    // Airing time + countdown pill
                    Rectangle {
                        height: 32
                        width: pvTimeRow.implicitWidth + 24
                        radius: height / 2
                        color: root.viewShow && TvGuide.airingSoon(root.viewShow.airingAt)
                            ? Colors.tertiary_container : TvState.accentContainer
                        Behavior on color { ColorFade {} }

                        Row {
                            id: pvTimeRow
                            anchors.centerIn: parent
                            spacing: 7
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "schedule"
                                size: 16
                                color: root.viewShow && TvGuide.airingSoon(root.viewShow.airingAt)
                                    ? Colors.on_tertiary_container : TvState.textOnAccentContainer
                            }
                            SwapText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: true
                                color: root.viewShow && TvGuide.airingSoon(root.viewShow.airingAt)
                                    ? Colors.on_tertiary_container : TvState.textOnAccentContainer
                                value: root.viewShow
                                    ? ("Ep " + root.viewShow.episode + " · " + TvGuide.timeStr(root.viewShow.airingAt) + " · " + TvGuide.countdown(root.viewShow.airingAt))
                                    : ""
                            }
                        }
                    }

                    // Title + Studio / Format metadata (SwapText)
                    Column {
                        width: parent.width
                        spacing: 4
                        SwapText {
                            width: parent.width
                            role: "headlineSmall"
                            emphasized: true
                            jp: /[぀-ヿ一-鿿]/.test(root.viewShow ? root.viewShow.title : "")
                            color: Colors.on_surface
                            value: root.viewShow ? root.viewShow.title : ""
                            maximumLineCount: 2
                            wrapMode: Text.WordWrap
                            elide: Text.ElideRight
                        }
                        SwapText {
                            width: parent.width
                            role: "titleSmall"
                            color: Colors.on_surface_variant
                            elide: Text.ElideRight
                            value: {
                                const s = root.viewShow;
                                if (!s) return "";
                                const parts = [];
                                if (s.studio) parts.push(s.studio);
                                if (s.format) parts.push(s.format);
                                if (s.episodes > 0) parts.push(s.episodes + " eps");
                                return parts.join(" · ");
                            }
                        }
                    }

                    // Genre InfoPills (up to 3)
                    Flow {
                        width: parent.width
                        spacing: 8
                        visible: !!root.viewShow && (root.viewShow.genres || []).length > 0
                        Repeater {
                            model: root.viewShow && root.viewShow.genres ? root.viewShow.genres.slice(0, 3) : []
                            InfoPill {
                                required property string modelData
                                text: modelData
                                container: Colors.surface_container_highest
                                content: Colors.on_surface_variant
                            }
                        }
                    }

                    // 3-line synopsis
                    StyledText {
                        width: parent.width
                        visible: !!root.viewShow && (root.viewShow.desc || "") !== ""
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        text: root.viewShow ? (root.viewShow.desc || "") : ""
                        maximumLineCount: 3
                        wrapMode: Text.WordWrap
                        elide: Text.ElideRight
                    }
                }

                // Keyboard-focusable primary & secondary action pills
                Row {
                    id: pvActions
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 24
                    spacing: 12

                    TvPill {
                        text: root.hasLibraryAction ? "Open in Library" : "Open on AniList"
                        icon: root.hasLibraryAction ? "movie" : "open_in_new"
                        filled: true
                        focused: root.zone === "spotlight" && root.spotlightAction === 0
                        pressed: focused && TvState.pressing
                        onHovered: if (TvState.pointerLive()) { root.zone = "spotlight"; root.spotlightAction = 0; }
                        onClicked: {
                            root.zone = "spotlight";
                            root.spotlightAction = 0;
                            root._openShow(root.viewShow, !root.hasLibraryAction);
                        }
                    }
                    TvPill {
                        visible: root.hasLibraryAction
                        text: "AniList"
                        icon: "open_in_new"
                        filled: false
                        focused: root.zone === "spotlight" && root.spotlightAction === 1
                        pressed: focused && TvState.pressing
                        onHovered: if (TvState.pointerLive()) { root.zone = "spotlight"; root.spotlightAction = 1; }
                        onClicked: {
                            root.zone = "spotlight";
                            root.spotlightAction = 1;
                            root._openShow(root.viewShow, true);
                        }
                    }
                }
            }
        }
    }
}
