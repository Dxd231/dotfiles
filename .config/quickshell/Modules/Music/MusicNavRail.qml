pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Material 3 Expressive Collapsible Navigation Rail (96 px collapsed <-> 248 px expanded).
// Follows MDC NavigationRail.md: flat `surface` container, 56x32 pill indicator (collapsed) /
// 56 px pill (expanded), filled icon on active destination, connected source filter, and
// quick-jump playlists when expanded.
Item {
    id: rail

    required property QtObject pal
    property bool expanded: Music.railExpanded
    property string currentPage: Music.page
    property string sourceFilter: Music.sourceFilter
    property bool supportingOpen: Music.supportingPaneOpen

    signal toggleExpanded()
    signal selectPage(string pageId)
    signal selectSource(string src)
    signal toggleSupporting()
    signal toggleKeys()
    signal openItem(var item)
    signal requestClose()

    SpringValue {
        id: widthSpring
        target: rail.expanded ? 248 : 96
        stiffness: 380
        ratio: 0.82
        epsilon: 0.2
    }
    SpringValue {
        id: expandT
        target: rail.expanded ? 1 : 0
        stiffness: 420
        ratio: 0.85
        epsilon: 0.005
    }

    implicitWidth: Math.round(widthSpring.value)
    width: implicitWidth

    readonly property var destinations: [
        { id: "home",    label: "Home",    icon: "home",          key: "Ctrl+1" },
        { id: "explore", label: "Explore", icon: "explore",       key: "Ctrl+2" },
        { id: "library", label: "Library", icon: "library_music", key: "Ctrl+3" },
        { id: "search",  label: "Search",  icon: "search",        key: "Ctrl+4" }
    ]

    readonly property var sourceOptions: [
        { id: "all",     label: "All" },
        { id: "spotify", label: "Spotify" },
        { id: "ytmusic", label: "YTM" }
    ]

    // Quick-jump playlists combining Spotify & YouTube Music (top 6)
    readonly property var quickPlaylists: {
        const out = [];
        if (sourceFilter !== "ytmusic" && Spotify.playlists) {
            for (let i = 0; i < Math.min(4, Spotify.playlists.length); i++) {
                const p = Spotify.playlists[i];
                if (p && (p.id || p.uri)) {
                    const pid = p.id || String(p.uri).split(":").pop();
                    out.push({ source: "spotify", kind: "playlist", id: pid, uri: p.uri || ("spotify:playlist:" + pid), title: p.name || "", name: p.name || "", cover: p.cover || "" });
                }
            }
        }
        if (sourceFilter !== "spotify" && YtMusic.playlists) {
            for (let i = 0; i < Math.min(4, YtMusic.playlists.length); i++) {
                const p = YtMusic.playlists[i];
                if (p && p.id)
                    out.push(Object.assign({ name: p.title || p.name || "Playlist" }, p));
            }
        }
        return out.slice(0, 6);
    }

    Rectangle {
        anchors.fill: parent
        color: rail.pal.surface
        radius: Motion.shapeExtraLarge
        clip: true

        // ---- Top Header: Rail Toggle + Wordmark ----
        Item {
            id: topHeader
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 12 }
            height: 48

            Clickable {
                id: railToggle
                anchors.verticalCenter: parent.verticalCenter
                x: Math.round((parent.width - width) / 2 * (1 - expandT.value) + 4 * expandT.value)
                width: 40
                height: 40
                restRadius: Motion.shapeFull
                pressedRadius: Motion.shapeSmall
                color: "transparent"
                contentColor: rail.pal.on_surface_variant
                onClicked: rail.toggleExpanded()

                Icon {
                    anchors.centerIn: parent
                    name: rail.expanded ? "menu_open" : "menu"
                    size: 24
                    color: rail.pal.on_surface
                }
                Tooltip {
                    text: rail.expanded ? "Collapse navigation" : "Expand navigation"
                    keys: "["
                    below: true
                }
            }

            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: 52
                spacing: 8
                opacity: expandT.value
                visible: expandT.value > 0.05

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Music"
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    color: rail.pal.on_surface
                }
            }
        }

        // ---- Primary Destinations (with gliding M3E SelectionFill active indicator) ----
        Item {
            id: navHost
            anchors { top: topHeader.bottom; topMargin: 8; left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 12 }
            height: navCol.implicitHeight

            readonly property int activeIdx: {
                if (Music.detailItem || Music.artistItem || Music.nowExpanded)
                    return -1;
                for (let i = 0; i < rail.destinations.length; i++) {
                    if (rail.destinations[i].id === rail.currentPage)
                        return i;
                }
                return -1;
            }
            property int _lastIdx: 0
            property bool _goingDown: true
            onActiveIdxChanged: {
                if (activeIdx >= 0) {
                    _goingDown = activeIdx >= _lastIdx;
                    _lastIdx = activeIdx;
                }
            }

            readonly property real _t: expandT.value
            function _mix(a, b) { return Math.round(a + (b - a) * _t); }
            readonly property real _rowH: _mix(60, 52)
            readonly property real _pillH: _mix(32, _rowH)
            readonly property real _targetTop: _lastIdx * (_rowH + 4) + _mix(4, 0)
            readonly property real _targetBot: _targetTop + _pillH

            SpringValue {
                id: pillTopS
                target: navHost._targetTop
                stiffness: navHost._goingDown ? 380 : 620
                ratio: navHost._goingDown ? 0.82 : 0.78
                epsilon: 0.2
                Component.onCompleted: value = target
            }
            SpringValue {
                id: pillBotS
                target: navHost._targetBot
                stiffness: navHost._goingDown ? 620 : 380
                ratio: navHost._goingDown ? 0.78 : 0.82
                epsilon: 0.2
                Component.onCompleted: value = target
            }

            // Gliding active indicator pill (stretches along travel direction on per-edge springs)
            Rectangle {
                id: glidePill
                x: navHost._mix((navHost.width - 56) / 2, 0)
                y: Math.min(pillTopS.value, pillBotS.value)
                width: navHost._mix(56, navHost.width)
                height: Math.max(navHost._pillH, Math.abs(pillBotS.value - pillTopS.value))
                radius: Math.min(height, navHost._pillH) / 2
                color: rail.pal.secondary_container
                opacity: navHost.activeIdx >= 0 ? 1 : 0
                Behavior on opacity { Fade { speed: "fast" } }
            }

            Column {
                id: navCol
                anchors { left: parent.left; right: parent.right }
                spacing: 4

                Repeater {
                    model: rail.destinations
                    delegate: Clickable {
                        id: navItem
                        required property var modelData
                        readonly property bool active: rail.currentPage === modelData.id && !Music.detailItem && !Music.artistItem && !Music.nowExpanded

                        // 0 = collapsed, 1 = expanded: icon and labels follow the rail's spring instead of jumping
                        readonly property real t: expandT.value
                        function mix(a, b) { return Math.round(a + (b - a) * t); }

                        width: parent.width
                        height: mix(60, 52)
                        restRadius: rail.expanded ? 26 : Motion.shapeLarge
                        pressedRadius: Motion.shapeMedium
                        color: "transparent"
                        contentColor: active ? rail.pal.on_secondary_container : rail.pal.on_surface_variant
                        onClicked: rail.selectPage(modelData.id)

                        // Icon
                        Icon {
                            x: navItem.mix((navItem.width - width) / 2, 16)
                            y: navItem.mix(8, (navItem.height - height) / 2)
                            name: navItem.modelData.icon
                            filled: navItem.active
                            size: 24
                            color: navItem.active ? rail.pal.on_secondary_container : rail.pal.on_surface_variant
                        }

                        // Collapsed label (below 56x32 pill)
                        StyledText {
                            visible: opacity > 0.01
                            opacity: Math.max(0, 1 - navItem.t * 2)
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 39
                            text: navItem.modelData.label
                            role: "labelMedium"
                            emphasized: navItem.active
                            color: navItem.active ? rail.pal.secondary : rail.pal.on_surface_variant
                        }

                        // Expanded label (inline)
                        StyledText {
                            visible: expandT.value > 0.15
                            opacity: expandT.value
                            anchors.verticalCenter: parent.verticalCenter
                            x: 52
                            width: parent.width - 64
                            elide: Text.ElideRight
                            text: navItem.modelData.label
                            role: "labelLarge"
                            emphasized: navItem.active
                            color: navItem.active ? rail.pal.on_secondary_container : rail.pal.on_surface_variant
                        }

                        Tooltip {
                            visible: !rail.expanded
                            text: navItem.modelData.label
                            keys: navItem.modelData.key
                        }
                    }
                }
            }
        }

        // ---- Connected Source Filter (All | Spotify | YTM) ----
        Item {
            id: sourceBox
            anchors { top: navHost.bottom; topMargin: 16; left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 12 }
            height: rail.expanded ? 36 : 40

            // Expanded: 3-segment connected M3E button group
            Row {
                visible: expandT.value > 0.25
                opacity: expandT.value
                anchors.fill: parent
                spacing: 2

                Repeater {
                    model: rail.sourceOptions
                    delegate: Clickable {
                        id: seg
                        required property var modelData
                        required property int index
                        readonly property bool sel: rail.sourceFilter === modelData.id
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === rail.sourceOptions.length - 1

                        width: Math.floor((parent.width - 4) / 3)
                        height: 36
                        readonly property real outerR: 18
                        SpringValue {
                            id: innerRadS
                            target: seg.sel ? 18 : seg.pressed ? Motion.shapeExtraSmall : Motion.shapeSmall
                            stiffness: 680
                            ratio: 0.78
                            epsilon: 0.15
                            Component.onCompleted: value = target
                        }
                        readonly property real innerR: innerRadS.value
                        topLeftRadius: isFirst ? outerR : innerR
                        bottomLeftRadius: isFirst ? outerR : innerR
                        topRightRadius: isLast ? outerR : innerR
                        bottomRightRadius: isLast ? outerR : innerR
                        color: sel ? rail.pal.secondary : rail.pal.secondary_container
                        contentColor: sel ? rail.pal.on_secondary : rail.pal.on_secondary_container
                        Behavior on color { ColorFade { speed: "fast" } }
                        onClicked: rail.selectSource(modelData.id)

                        StyledText {
                            anchors.centerIn: parent
                            text: seg.modelData.label
                            role: "labelMedium"
                            emphasized: seg.sel
                            color: seg.contentColor
                            Behavior on color { ColorFade { speed: "fast" } }
                        }
                    }
                }
            }

            // Collapsed: compact tonal cycle pill with tooltip
            Clickable {
                visible: expandT.value < 0.75
                opacity: Math.max(0, 1 - expandT.value * 1.6)
                anchors.centerIn: parent
                width: 56
                height: 36
                restRadius: Motion.shapeFull
                pressedRadius: Motion.shapeMedium
                color: rail.sourceFilter === "all" ? rail.pal.surface_container_high : rail.pal.tertiary_container
                contentColor: rail.sourceFilter === "all" ? rail.pal.on_surface_variant : rail.pal.on_tertiary_container
                onClicked: {
                    const order = ["all", "spotify", "ytmusic"];
                    const next = order[(order.indexOf(rail.sourceFilter) + 1) % order.length];
                    rail.selectSource(next);
                }

                StyledText {
                    anchors.centerIn: parent
                    text: rail.sourceFilter === "all" ? "All" : rail.sourceFilter === "spotify" ? "SP" : "YT"
                    role: "labelMedium"
                    emphasized: true
                    color: parent.contentColor
                }
                Tooltip {
                    text: rail.sourceFilter === "all" ? "All sources" : rail.sourceFilter === "spotify" ? "Spotify only" : "YouTube Music only"
                }
            }
        }

        // ---- Quick-Jump Library Section (Expanded only) ----
        SpringValue {
            id: quickVisT
            target: rail.quickPlaylists.length > 0 ? 1 : 0
            stiffness: 400
            ratio: 0.84
            epsilon: 0.005
            Component.onCompleted: value = target
        }
        SpringValue {
            id: quickRevealT
            value: 1
            target: 1
            stiffness: 400
            ratio: 0.84
            epsilon: 0.005
        }
        Connections {
            target: rail
            function onSourceFilterChanged() {
                quickRevealT.jump(0);
                quickRevealT.target = 1;
            }
        }

        Column {
            id: quickCol
            visible: expandT.value > 0.35 && quickVisT.value > 0.01
            opacity: expandT.value * quickVisT.value * Math.min(1, quickRevealT.value * 1.15)
            transform: Translate { y: (1 - quickRevealT.value) * 8 }
            anchors {
                top: sourceBox.bottom
                topMargin: 20
                left: parent.left
                right: parent.right
                bottom: bottomBar.top
                bottomMargin: 12
                leftMargin: 12
                rightMargin: 12
            }
            spacing: 4
            clip: true

            StyledText {
                x: 12
                text: "QUICK JUMP"
                role: "labelSmall"
                preset: "eyebrow"
                emphasized: true
                color: rail.pal.on_surface_variant
            }

            Item { width: 1; height: 4 }

            Repeater {
                model: rail.quickPlaylists
                delegate: Clickable {
                    id: qRow
                    required property var modelData
                    width: parent.width
                    height: 44
                    restRadius: Motion.shapeMedium
                    pressedRadius: Motion.shapeSmall
                    color: "transparent"
                    contentColor: rail.pal.on_surface
                    onClicked: rail.openItem(modelData)

                    Row {
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        spacing: 10

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 30
                            height: 30
                            radius: Motion.shapeSmall
                            color: rail.pal.surface_container_high
                            clip: true

                            Image {
                                anchors.fill: parent
                                source: qRow.modelData.cover || ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                visible: status === Image.Ready
                            }
                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 16
                                color: rail.pal.on_surface_variant
                                visible: !(qRow.modelData.cover)
                            }
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 74
                            text: qRow.modelData.name || "Playlist"
                            role: "labelLarge"
                            elide: Text.ElideRight
                            color: rail.pal.on_surface
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24
                            height: 18
                            radius: height / 2
                            color: qRow.modelData.source === "ytmusic" ? rail.pal.tertiary_container : rail.pal.primary_container
                            StyledText {
                                anchors.centerIn: parent
                                text: qRow.modelData.source === "ytmusic" ? "YT" : "SP"
                                role: "labelSmall"
                                emphasized: true
                                color: qRow.modelData.source === "ytmusic" ? rail.pal.on_tertiary_container : rail.pal.on_primary_container
                            }
                        }
                    }
                }
            }
        }

        // ---- Bottom Utility Controls (Supporting Pane, Keys, Close) ----
        Item {
            id: bottomBar
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: 12 }
            height: rail.expanded ? 44 : 132

            Grid {
                anchors.centerIn: parent
                columns: rail.expanded ? 3 : 1
                spacing: 6

                Clickable {
                    width: 40; height: 40
                    restRadius: rail.supportingOpen ? Motion.shapeMedium : 20
                    pressedRadius: Motion.shapeSmall
                    color: rail.supportingOpen ? rail.pal.secondary_container : "transparent"
                    contentColor: rail.supportingOpen ? rail.pal.on_secondary_container : rail.pal.on_surface_variant
                    Behavior on color { ColorFade { speed: "fast" } }
                    onClicked: rail.toggleSupporting()
                    Icon {
                        anchors.centerIn: parent
                        name: "queue_music"
                        filled: rail.supportingOpen
                        size: 22
                        color: parent.contentColor
                    }
                    Tooltip { text: rail.supportingOpen ? "Hide lyrics & queue" : "Show lyrics & queue"; keys: "]" }
                }

                Clickable {
                    width: 40; height: 40
                    restRadius: Motion.shapeFull
                    pressedRadius: Motion.shapeSmall
                    color: "transparent"
                    contentColor: rail.pal.on_surface_variant
                    onClicked: rail.toggleKeys()
                    Icon {
                        anchors.centerIn: parent
                        name: "keyboard"
                        size: 22
                        color: parent.contentColor
                    }
                    Tooltip { text: "Keyboard shortcuts"; keys: "?" }
                }

                Clickable {
                    width: 40; height: 40
                    restRadius: Motion.shapeFull
                    pressedRadius: Motion.shapeSmall
                    color: "transparent"
                    contentColor: rail.pal.on_surface_variant
                    onClicked: rail.requestClose()
                    Icon {
                        anchors.centerIn: parent
                        name: "close"
                        size: 22
                        color: parent.contentColor
                    }
                    Tooltip { text: "Close music"; keys: "Esc" }
                }
            }
        }
    }
}
