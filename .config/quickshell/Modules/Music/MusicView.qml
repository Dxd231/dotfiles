pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Unified Material 3 Expressive Music Client (Spotify + YouTube Music).
// Adaptive 3-pane fullscreen PanelWindow (quickshell:music):
//   Left   : Collapsible Expressive Navigation Rail (96 px <-> 248 px)
//   Center : Editorial Main Stage (Home / Explore / Library / Search / Detail / Now Playing)
//   Right  : Toggleable 360 px Supporting Pane (Synced Lyrics & Unified Mixed Queue)
//   Bottom : Floating Player Toolbar + Detached Play/Pause Toggle FAB (Phase U2)
PanelWindow {
    id: win

    // false while Lazy is still building this view (shell.qml)
    property bool armed: true
    readonly property bool active: Music.open && armed

    screen: Quickshell.screens.find(s => s.name === Music.screenName) ?? Quickshell.screens[0]
    WlrLayershell.namespace: "quickshell:music"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: active || openT.value > 0.01

    SpringValue {
        id: openT
        target: win.active ? 1 : 0
        stiffness: 340
        ratio: 0.86
        epsilon: 0.005
    }

    onActiveChanged: {
        if (active) {
            scene.forceActiveFocus();
        }
    }

    // ---- Eye-Friendly M3E Cover-Tinted Palette (driven by MediaPalette.tintHs, falls back to Colors) ----
    // Gentle chroma caps & dark/light-aware lightness preserve >= 4.5:1 contrast and avoid harsh neon.
    readonly property QtObject pal: musicPal
    QtObject {
        id: musicPal

        readonly property var hs: MediaPalette.tintHs
        readonly property bool tinted: hs !== null
        readonly property bool lightMode: Colors.surface.hslLightness > 0.5
        readonly property real h: tinted ? hs.h : 0
        readonly property real s: tinted ? hs.s : 0
        // Analogous tertiary hue (+32 deg) for expressive Radio & Like accents
        readonly property real h3: (h + 0.09) % 1.0

        // Gentle neutral-variant surface tint (s <= 0.13 dark, <= 0.10 light)
        readonly property real surfS: lightMode ? Math.min(0.10, s * 0.22) : Math.min(0.13, s * 0.24)
        readonly property real priS:  lightMode ? Math.max(0.28, Math.min(0.52, s * 0.78)) : Math.max(0.24, Math.min(0.54, s * 0.78))
        readonly property real secS:  lightMode ? Math.max(0.14, Math.min(0.28, s * 0.42)) : Math.max(0.14, Math.min(0.30, s * 0.45))
        readonly property real terS:  lightMode ? Math.max(0.24, Math.min(0.46, s * 0.68)) : Math.max(0.22, Math.min(0.48, s * 0.68))

        property color surface: tinted
            ? (lightMode ? Qt.hsla(h, surfS, 0.96, 1) : Qt.hsla(h, surfS, 0.08, 1))
            : Colors.surface
        property color surface_container_lowest: tinted
            ? (lightMode ? Qt.hsla(h, surfS * 0.6, 0.99, 1) : Qt.hsla(h, surfS, 0.055, 1))
            : Colors.surface_container_lowest
        property color surface_container_low: tinted
            ? (lightMode ? Qt.hsla(h, surfS, 0.94, 1) : Qt.hsla(h, surfS, 0.105, 1))
            : Colors.surface_container_low
        property color surface_container: tinted
            ? (lightMode ? Qt.hsla(h, surfS, 0.915, 1) : Qt.hsla(h, surfS, 0.13, 1))
            : Colors.surface_container
        property color surface_container_high: tinted
            ? (lightMode ? Qt.hsla(h, surfS * 1.05, 0.885, 1) : Qt.hsla(h, surfS * 1.1, 0.165, 1))
            : Colors.surface_container_high
        property color surface_container_highest: tinted
            ? (lightMode ? Qt.hsla(h, surfS * 1.1, 0.855, 1) : Qt.hsla(h, surfS * 1.15, 0.21, 1))
            : Colors.surface_container_highest

        property color on_surface: Colors.on_surface
        property color on_surface_variant: tinted
            ? (lightMode ? Qt.hsla(h, Math.min(0.12, s * 0.20), 0.30, 1) : Qt.hsla(h, Math.min(0.12, s * 0.22), 0.78, 1))
            : Colors.on_surface_variant

        property color primary: tinted
            ? (lightMode ? Qt.hsla(h, priS, 0.36, 1) : Qt.hsla(h, priS, 0.78, 1))
            : Colors.primary
        property color on_primary: tinted
            ? (lightMode ? Qt.hsla(h, Math.min(0.25, priS * 0.5), 0.97, 1) : Qt.hsla(h, Math.min(0.45, priS * 0.75), 0.15, 1))
            : Colors.on_primary
        property color primary_container: tinted
            ? (lightMode ? Qt.hsla(h, priS * 0.85, 0.86, 1) : Qt.hsla(h, priS * 0.75, 0.28, 1))
            : Colors.primary_container
        property color on_primary_container: tinted
            ? (lightMode ? Qt.hsla(h, priS, 0.16, 1) : Qt.hsla(h, priS * 0.7, 0.92, 1))
            : Colors.on_primary_container

        property color secondary: tinted
            ? (lightMode ? Qt.hsla(h, secS, 0.38, 1) : Qt.hsla(h, secS, 0.76, 1))
            : Colors.secondary
        property color on_secondary: tinted
            ? (lightMode ? Qt.hsla(h, secS * 0.5, 0.97, 1) : Qt.hsla(h, secS, 0.15, 1))
            : Colors.on_secondary
        property color secondary_container: tinted
            ? (lightMode ? Qt.hsla(h, secS * 0.85, 0.86, 1) : Qt.hsla(h, secS * 0.9, 0.24, 1))
            : Colors.secondary_container
        property color on_secondary_container: tinted
            ? (lightMode ? Qt.hsla(h, secS, 0.16, 1) : Qt.hsla(h, secS * 0.6, 0.91, 1))
            : Colors.on_secondary_container

        property color tertiary: tinted
            ? (lightMode ? Qt.hsla(h3, terS, 0.37, 1) : Qt.hsla(h3, terS, 0.78, 1))
            : Colors.tertiary
        property color on_tertiary: tinted
            ? (lightMode ? Qt.hsla(h3, terS * 0.5, 0.97, 1) : Qt.hsla(h3, terS * 0.75, 0.15, 1))
            : Colors.on_tertiary
        property color tertiary_container: tinted
            ? (lightMode ? Qt.hsla(h3, terS * 0.85, 0.86, 1) : Qt.hsla(h3, terS * 0.78, 0.27, 1))
            : Colors.tertiary_container
        property color on_tertiary_container: tinted
            ? (lightMode ? Qt.hsla(h3, terS, 0.16, 1) : Qt.hsla(h3, terS * 0.7, 0.92, 1))
            : Colors.on_tertiary_container

        property color inverse_surface: Colors.inverse_surface
        property color inverse_on_surface: Colors.inverse_on_surface

        Behavior on surface { ColorFade {} }
        Behavior on surface_container_lowest { ColorFade {} }
        Behavior on surface_container_low { ColorFade {} }
        Behavior on surface_container { ColorFade {} }
        Behavior on surface_container_high { ColorFade {} }
        Behavior on surface_container_highest { ColorFade {} }
        Behavior on on_surface_variant { ColorFade {} }
        Behavior on primary { ColorFade {} }
        Behavior on on_primary { ColorFade {} }
        Behavior on primary_container { ColorFade {} }
        Behavior on on_primary_container { ColorFade {} }
        Behavior on secondary { ColorFade {} }
        Behavior on on_secondary { ColorFade {} }
        Behavior on secondary_container { ColorFade {} }
        Behavior on on_secondary_container { ColorFade {} }
        Behavior on tertiary { ColorFade {} }
        Behavior on on_tertiary { ColorFade {} }
        Behavior on tertiary_container { ColorFade {} }
        Behavior on on_tertiary_container { ColorFade {} }
    }

    // Supporting pane width spring (0 <-> 360 px)
    SpringValue {
        id: paneW
        target: Music.supportingPaneOpen && win.width >= 1080 ? 360 : 0
        stiffness: 380
        ratio: 0.84
        epsilon: 0.3
    }

    readonly property string pageTitle: {
        if (Music.artistItem) return Music.artistItem.name || Music.artistItem.title || "Artist";
        if (Music.detailItem) return Music.detailItem.title || Music.detailItem.name || "Collection";
        switch (Music.page) {
        case "explore": return "Explore";
        case "library": return "Library";
        case "search":  return "Search";
        default:        return "Home";
        }
    }

    readonly property bool homeReady: {
        const allowSp = Music.sourceFilter !== "ytmusic";
        const allowYtm = Music.sourceFilter !== "spotify";
        const ytmWait = allowYtm && YtMusic.homeLoading && (!YtMusic.homeShelves || YtMusic.homeShelves.length === 0);
        const spWait = allowSp && Spotify.home && Spotify.home.loading
            && (!Spotify.home.jumpBackIn || Spotify.home.jumpBackIn.length === 0)
            && (!Spotify.home.topTracks || Spotify.home.topTracks.length === 0);
        return !ytmWait && !spWait;
    }

    FocusScope {
        id: scene
        anchors.fill: parent
        opacity: openT.value
        scale: 0.96 + 0.04 * openT.value

        Keys.onPressed: event => {
            if (splash.showing && event.key !== Qt.Key_Escape) {
                splash.skip();
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Escape) {
                if (menus.anyPopupOpen) { menus.closeMenus(); Music.showKeys = false; }
                else if (Music.nowExpanded) Music.nowExpanded = false;
                else if (Music.detailItem || Music.artistItem) Music.closeDetail();
                else Music.close();
                event.accepted = true;
            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_1) {
                Music.closeDetail(); Music.nowExpanded = false; Music.page = "home"; event.accepted = true;
            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_2) {
                Music.closeDetail(); Music.nowExpanded = false; Music.page = "explore"; YtMusic.loadExplore(); event.accepted = true;
            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_3) {
                Music.closeDetail(); Music.nowExpanded = false; Music.page = "library"; YtMusic.loadLibrary(); event.accepted = true;
            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_4) {
                Music.closeDetail(); Music.nowExpanded = false; Music.page = "search"; searchPage.focusInput(); event.accepted = true;
            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
                if (Music.detailItem || Music.artistItem) {
                    detailPage.focusFilter();
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_BracketLeft) {
                Music.railExpanded = !Music.railExpanded; event.accepted = true;
            } else if (event.key === Qt.Key_BracketRight) {
                Music.supportingPaneOpen = !Music.supportingPaneOpen; event.accepted = true;
            } else if (event.key === Qt.Key_Space && !(event.modifiers & Qt.ControlModifier)) {
                Music.togglePlaying(); event.accepted = true;
            } else if ((event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_N) {
                Music.next(); event.accepted = true;
            } else if ((event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_P) {
                Music.previous(); event.accepted = true;
            } else if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) && event.key === Qt.Key_L) {
                Music.toggleLike(); event.accepted = true;
            } else if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) && event.key === Qt.Key_N) {
                if (Music.hasTrack) Music.nowExpanded = !Music.nowExpanded;
                event.accepted = true;
            } else if (event.key === Qt.Key_Question) {
                Music.showKeys = !Music.showKeys; event.accepted = true;
            }
        }

        // Solid M3E root canvas (flat tonal surface, zero gradients)
        Rectangle {
            anchors.fill: parent
            color: win.pal.surface

            // ---- 3-Pane Adaptive Row ----
            Item {
                id: panesHost
                anchors { fill: parent; margins: 12 }
                opacity: Math.min(1, splash.revealProgress * 1.25)
                scale: 0.985 + 0.015 * splash.revealProgress
                transform: Translate { y: (1 - splash.revealProgress) * 20 }

                // Pane 1: Expressive Navigation Rail
                MusicNavRail {
                    id: navRail
                    anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
                    pal: win.pal
                    onToggleExpanded: Music.railExpanded = !Music.railExpanded
                    onSelectPage: pageId => {
                        Music.closeDetail();
                        Music.nowExpanded = false;
                        Music.page = pageId;
                        if (pageId === "explore") YtMusic.loadExplore();
                        else if (pageId === "library") YtMusic.loadLibrary();
                    }
                    onSelectSource: src => Music.sourceFilter = src
                    onToggleSupporting: Music.supportingPaneOpen = !Music.supportingPaneOpen
                    onToggleKeys: Music.showKeys = !Music.showKeys
                    onOpenItem: item => Music.openDetail(item)
                    onRequestClose: Music.close()
                }

                // Pane 2: Editorial Main Stage (surface_container_low, shapeExtraLarge)
                Rectangle {
                    id: mainStage
                    anchors {
                        top: parent.top
                        bottom: parent.bottom
                        left: navRail.right
                        leftMargin: 12
                        right: supportingPane.left
                        rightMargin: paneW.value > 2 ? 12 : 0
                    }
                    radius: Motion.shapeExtraLarge
                    color: win.pal.surface_container_low
                    clip: true

                    // Small M3E App Bar (64 px high)
                    Item {
                        id: stageHeader
                        anchors { top: parent.top; left: parent.left; right: parent.right }
                        height: 64

                        Row {
                            anchors { left: parent.left; leftMargin: 24; verticalCenter: parent.verticalCenter }
                            spacing: 12

                            SwapText {
                                anchors.verticalCenter: parent.verticalCenter
                                value: win.pageTitle
                                role: "headlineSmall"
                                preset: "editorial"
                                emphasized: true
                                color: win.pal.on_surface
                            }
                        }

                        // Trailing Controls (quiet disconnected status text only if needed + Connect devices button)
                        Row {
                            anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                            spacing: 12

                            // "unknown" = the worker hasn't answered yet: no status to show
                            readonly property bool spOut: Spotify.authState === "signed_out" || Spotify.offline
                            readonly property bool ytmOut: YtMusic.authState === "signed_out" || YtMusic.authState === "offline"

                            StyledText {
                                visible: parent.spOut || parent.ytmOut
                                anchors.verticalCenter: parent.verticalCenter
                                text: {
                                    const sp = Spotify.offline ? "Spotify offline" : "Spotify signed out";
                                    const yt = YtMusic.authState === "offline" ? "YT Music offline" : "YT Music signed out";
                                    if (parent.spOut && parent.ytmOut)
                                        return (!Spotify.offline && YtMusic.authState === "signed_out")
                                            ? "Spotify & YT Music signed out" : sp + " · " + yt;
                                    return parent.spOut ? sp : yt;
                                }
                                role: "labelMedium"
                                color: win.pal.on_surface_variant
                            }

                            // read the LibreWolf sign-in again (after signing in there, or once back online)
                            IconButton {
                                id: ytmRetryBtn
                                visible: parent.ytmOut
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "refresh"
                                size: "xs"
                                style: "tonal"
                                color: win.pal.surface_container_high
                                contentColor: win.pal.on_surface_variant
                                onClicked: YtMusic.reauth()

                                Tooltip {
                                    text: "Check YouTube Music sign-in"
                                    below: true
                                    hovered: ytmRetryBtn.hovered
                                }
                            }

                            IconButton {
                                id: devBtn
                                visible: Spotify.signedIn
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "devices"
                                size: "xs"
                                style: "tonal"
                                color: menus.deviceMenuOpen ? win.pal.primary_container : win.pal.surface_container_high
                                contentColor: menus.deviceMenuOpen ? win.pal.on_primary_container : win.pal.on_surface_variant
                                onClicked: menus.openDeviceMenu(devBtn)

                                Tooltip {
                                    text: "Spotify Connect devices"
                                    below: true
                                    hovered: devBtn.hovered
                                }
                            }
                        }
                    }

                    // Stage Body (Pages U5–U7 mount here; scrollable pages clear the floating dock via contentHeight padding)
                    Item {
                        id: stageBody
                        anchors {
                            top: stageHeader.bottom
                            left: parent.left
                            right: parent.right
                            bottom: parent.bottom
                            leftMargin: 24
                            rightMargin: 24
                        }

                        // Phase U5: Editorial Home
                        Item {
                            id: homeSlot
                            readonly property bool active: !Music.detailItem && !Music.artistItem && Music.page === "home"
                            SpringValue { id: homeT; target: homeSlot.active ? 1 : 0; stiffness: 380; ratio: 0.84; epsilon: 0.004; Component.onCompleted: value = target }
                            anchors.fill: parent
                            visible: homeT.value > 0.01
                            enabled: active
                            opacity: Math.min(1, homeT.value * 1.15)
                            scale: 0.985 + 0.015 * homeT.value
                            transform: Translate { y: (1 - homeT.value) * 14 }
                            MusicHome { anchors.fill: parent; pal: win.pal }
                        }

                        // Phase U5: Explore, Moods & Charts
                        Item {
                            id: exploreSlot
                            readonly property bool active: !Music.detailItem && !Music.artistItem && Music.page === "explore"
                            SpringValue { id: exploreT; target: exploreSlot.active ? 1 : 0; stiffness: 380; ratio: 0.84; epsilon: 0.004; Component.onCompleted: value = target }
                            anchors.fill: parent
                            visible: exploreT.value > 0.01
                            enabled: active
                            opacity: Math.min(1, exploreT.value * 1.15)
                            scale: 0.985 + 0.015 * exploreT.value
                            transform: Translate { y: (1 - exploreT.value) * 14 }
                            MusicExplore { anchors.fill: parent; pal: win.pal }
                        }

                        // Phase U6: Unified Library
                        Item {
                            id: librarySlot
                            readonly property bool active: !Music.detailItem && !Music.artistItem && Music.page === "library"
                            SpringValue { id: libraryT; target: librarySlot.active ? 1 : 0; stiffness: 380; ratio: 0.84; epsilon: 0.004; Component.onCompleted: value = target }
                            anchors.fill: parent
                            visible: libraryT.value > 0.01
                            enabled: active
                            opacity: Math.min(1, libraryT.value * 1.15)
                            scale: 0.985 + 0.015 * libraryT.value
                            transform: Translate { y: (1 - libraryT.value) * 14 }
                            MusicLibrary {
                                anchors.fill: parent
                                pal: win.pal
                                onTrackMenuRequested: (t, a) => menus.openTrackMenu(t, a)
                            }
                        }

                        // Phase U6: Editorial Playlist / Album / Artist Detail Page (directional push/pop)
                        Item {
                            id: detailSlot
                            readonly property bool active: Music.detailItem !== null || Music.artistItem !== null
                            SpringValue { id: detailT; target: detailSlot.active ? 1 : 0; stiffness: 380; ratio: 0.82; epsilon: 0.004; Component.onCompleted: value = target }
                            anchors.fill: parent
                            visible: detailT.value > 0.01
                            enabled: active
                            opacity: Math.min(1, detailT.value * 1.15)
                            transform: Translate { x: (1 - detailT.value) * 36 }
                            MusicDetailPage {
                                id: detailPage
                                anchors.fill: parent
                                pal: win.pal
                                onTrackMenuRequested: (t, a) => menus.openTrackMenu(t, a)
                            }
                        }

                        // Phase U7: Unified Search
                        Item {
                            id: searchSlot
                            readonly property bool active: !Music.detailItem && !Music.artistItem && Music.page === "search"
                            SpringValue { id: searchT; target: searchSlot.active ? 1 : 0; stiffness: 380; ratio: 0.84; epsilon: 0.004; Component.onCompleted: value = target }
                            anchors.fill: parent
                            visible: searchT.value > 0.01
                            enabled: active
                            opacity: Math.min(1, searchT.value * 1.15)
                            scale: 0.985 + 0.015 * searchT.value
                            transform: Translate { y: (1 - searchT.value) * 14 }
                            MusicSearch {
                                id: searchPage
                                anchors.fill: parent
                                pal: win.pal
                                onTrackMenuRequested: (t, a) => menus.openTrackMenu(t, a)
                            }
                        }
                    }

                    // Full-Canvas Expressive Now Playing Stage (expands over mainStage when Music.nowExpanded)
                    MusicNowStage {
                        id: nowStage
                        anchors.fill: parent
                        pal: win.pal
                        z: 15
                    }

                    // Bottom Floating Player Dock (HorizontalFloatingToolbarWithFabLayout, 16 px above bottom)
                    MusicFloatingDock {
                        id: floatingDock
                        anchors {
                            horizontalCenter: parent.horizontalCenter
                            bottom: parent.bottom
                            bottomMargin: 16
                        }
                        width: Math.min(parent.width - 32, 760)
                        pal: win.pal
                        z: 20
                    }
                }

                // Pane 3: Supporting Pane (360 px collapsible Lyrics & Unified Mixed Queue)
                Rectangle {
                    id: supportingPane
                    anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                    width: Math.round(paneW.value)
                    visible: width > 2
                    radius: Motion.shapeExtraLarge
                    color: win.pal.surface_container
                    clip: true

                    MusicSupportingPane {
                        anchors.fill: parent
                        pal: win.pal
                        opacity: Math.min(1, supportingPane.width / 220)
                    }
                }
            }

            // Phase U7: Android 16 Track Menus, Device Switcher, Keyboard Shortcuts & Undo Toast
            MusicMenus {
                id: menus
                anchors.fill: parent
                pal: win.pal
                z: 40
            }

            // Vinyl Seal Curtain opening screen (z: 50, above panes & menus; click/key skips)
            MusicSplash {
                id: splash
                anchors.fill: parent
                pal: win.pal
                active: win.active
                ready: win.homeReady
                z: 50
            }
        }
    }
}
