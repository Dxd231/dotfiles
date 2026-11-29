import QtQuick
import QtQuick.Effects
import Quickshell.Io
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Interactive Ambient Lounge 2.0 (Arc 2 / G2 + S3):
// - Low-CPU hygiene: NO infinite 100 Hz ParallelAnimation! Dual-layer 25 s periodic re-pan & crossfade
//   across TvState.ambientGallery (local Game heroes, Anime stills, current wallpaper).
// - Lush blurred-cover-wash Now Playing card (with circular album art, live synced Lyrics.activeText,
//   and WavyProgress) paired with crisp high-contrast Glanceable Cards (Weather, Immersion, Continue, Alerts).
// - Mouse wheel steps glanceable cards WITHOUT waking; click a card to jump straight in; click backdrop to wake.
Item {
    id: amb
    anchors.fill: parent

    readonly property bool on: TvState.idleAmbient
    onOnChanged: {
        if (on) {
            hintTimer.restart();
            _syncArt();
            repanTimer.restart();
        } else {
            repanTimer.stop();
            TvState.ambientArtUrl = "";
        }
    }

    SpringValue {
        id: k
        target: amb.on ? 1 : 0
        stiffness: amb.on ? 160 : 420
        ratio: 1
        epsilon: 0.002
    }
    opacity: k.value
    visible: k.value > 0.002

    FileView {
        id: wallFile
        path: Paths.state + "/current-wallpaper"
        watchChanges: true
        onFileChanged: reload()
    }
    readonly property string wallpaper: (wallFile.text() || "").trim()
    readonly property string wallUrl: wallpaper !== "" ? "file://" + wallpaper : ""

    FileView {
        id: weatherFile
        path: Paths.state + "/weather.json"
        watchChanges: true
        onFileChanged: reload()
    }
    readonly property var _weather: {
        try {
            const f = JSON.parse(weatherFile.text() || "{}").forecast;
            return f && f.now ? f.now : null;
        } catch (e) { return null; }
    }
    function _wLabel(code) {
        if (code <= 1) return "Clear";
        if (code === 2) return "Partly cloudy";
        if (code === 3) return "Overcast";
        if (code === 45 || code === 48) return "Foggy";
        if (code >= 71 && code <= 77 || code === 85 || code === 86) return "Snow";
        if (code >= 95) return "Storm";
        if (code >= 51) return "Rain";
        return "Cloudy";
    }

    // Dual-layer low-CPU 25 s periodic re-pan & gallery crossfade
    property int galleryIdx: 0
    property int front: 0
    property string urlA: ""
    property string urlB: ""
    property string captionText: ""
    property real panX: 0
    property real panY: 0
    property real panScale: 1.04

    function _syncArt() {
        const g = TvState.ambientGallery || [];
        let url = wallUrl;
        let cap = "Wallpaper";
        if (g.length > 0) {
            const pick = g[galleryIdx % g.length];
            url = pick.url;
            cap = pick.caption;
        }
        if (front === 0) {
            urlB = url;
            front = 1;
        } else {
            urlA = url;
            front = 0;
        }
        captionText = cap;
        TvState.ambientArtUrl = url;
        panX = ((galleryIdx % 3) - 1) * 18;
        panY = (((galleryIdx + 1) % 3) - 1) * 10;
        panScale = (galleryIdx % 2 === 0) ? 1.05 : 1.08;
    }

    Timer {
        id: repanTimer
        interval: 25000
        repeat: true
        running: amb.on && amb.visible
        onTriggered: {
            amb.galleryIdx = amb.galleryIdx + 1;
            amb._syncArt();
        }
    }

    Rectangle { anchors.fill: parent; color: Colors.surface }

    Item {
        anchors.fill: parent
        clip: true

        Image {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: amb.panX
            anchors.verticalCenterOffset: amb.panY
            width: parent.width; height: parent.height
            id: artA
            source: amb.visible ? amb.urlA : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize: Qt.size(1920, 1080)
            scale: amb.panScale
            // the picture going stays until the new one has loaded (it faded out first: a dip to the bare surface)
            opacity: status === Image.Ready && (amb.front === 0 || artB.status !== Image.Ready) ? 1 : 0
            Behavior on opacity { Fade { speed: "slow" } }
            Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 1400; easing.type: Easing.OutCubic } }
            Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 1400; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 1400; easing.type: Easing.OutCubic } }
        }
        Image {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: amb.panX
            anchors.verticalCenterOffset: amb.panY
            width: parent.width; height: parent.height
            id: artB
            source: amb.visible ? amb.urlB : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize: Qt.size(1920, 1080)
            scale: amb.panScale
            opacity: status === Image.Ready && (amb.front === 1 || artA.status !== Image.Ready) ? 1 : 0
            Behavior on opacity { Fade { speed: "slow" } }
            Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 1400; easing.type: Easing.OutCubic } }
            Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 1400; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 1400; easing.type: Easing.OutCubic } }
        }
    }

    // Solid M3E scrim for crisp legibility over ambient wallpaper
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colors.scrim, 0.44)
    }

    MouseArea {
        anchors.fill: parent
        enabled: amb.on
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: TvState.wakeAmbient()
        onWheel: wheel => {
            const n = TvState.ambientCards.length;
            if (n <= 1) return;
            const d = wheel.angleDelta.y > 0 ? -1 : 1;
            TvState.ambientCardIndex = (TvState.ambientCardIndex + d + n) % n;
        }
    }

    property date now: new Date()
    Timer {
        running: amb.visible
        triggeredOnStart: true
        interval: (60 - amb.now.getSeconds()) * 1000 + 50
        repeat: true
        onTriggered: amb.now = new Date()
    }

    property real songAt: 0
    Timer {
        running: amb.visible && TvMusic.hasTrack && TvMusic.playing
        triggeredOnStart: true
        interval: 1000
        repeat: true
        onTriggered: amb.songAt = TvMusic.songPos()
    }

    // Bottom-left: large editorial clock + date + gallery caption
    Column {
        anchors.left: parent.left
        anchors.leftMargin: TvMetrics.safeX
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 56
        spacing: 6

        RollingDigits {
            role: "displayLarge"
            preset: "clock"
            pixelSize: 124
            color: Colors.on_surface
            text: Qt.formatTime(amb.now, "hh:mm")
        }
        StyledText {
            role: "headlineSmall"
            preset: "editorial"
            emphasized: true
            leftPadding: 4
            color: Qt.alpha(Colors.on_surface, 0.90)
            text: Qt.formatDate(amb.now, "dddd, MMMM d")
        }
        Row {
            spacing: 12
            leftPadding: 4
            StyledText {
                role: "labelLarge"
                preset: "eyebrow"
                emphasized: true
                color: TvState.accent
                text: amb.captionText
                visible: text !== ""
            }
            StyledText {
                role: "labelLarge"
                color: Qt.alpha(Colors.on_surface, 0.62)
                text: "· Scroll cards or click backdrop to wake"
                opacity: hintTimer.running ? 1 : 0
                Behavior on opacity { Fade { speed: "slow" } }
                Timer { id: hintTimer; interval: 7000 }
            }
        }
    }

    // Bottom-right: Interactive Glanceable Card Dock (Music card gets lush blurred cover wash + circular art + WavyProgress!)
    function _activateCard(c) {
        if (!c) return;
        TvState.wakeAmbient();
        if (c.kind === "music") TvState.openMusicNow("lyrics");
        else if (c.kind === "notifs") TvState.openNotifs();
        else if (c.kind === "continue" && c.item) TvState.act(c.item, null);
    }

    Row {
        id: dock
        anchors.right: parent.right
        anchors.rightMargin: TvMetrics.safeX
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 56
        spacing: 14

        Repeater {
            model: TvState.ambientCards
            delegate: Item {
                id: gcard
                required property var modelData
                required property int index
                readonly property bool focused: TvState.ambientCardIndex === index
                readonly property bool isMusic: modelData.kind === "music"
                readonly property bool isCont: modelData.kind === "continue"
                width: isMusic ? 360 : isCont ? 280 : 196
                height: 118

                SpringValue {
                    id: lift
                    target: gcard.focused ? 1.04 : 1.0
                    stiffness: 700
                    ratio: 0.72
                }

                Item {
                    anchors.fill: parent
                    scale: lift.value

                    Elevation { anchors.fill: parent; radius: Motion.shapeExtraLarge; level: gcard.focused ? 3 : 2 }

                    ClippingRectangle {
                        anchors.fill: parent
                        radius: Motion.shapeExtraLarge
                        color: gcard.focused ? TvState.accentContainer : Colors.surface_container_high
                        Behavior on color { ColorFade {} }

                        // Blurred art wash for Music & Continue cards
                        Image {
                            id: washSrc
                            anchors.fill: parent
                            visible: false
                            source: (gcard.isMusic || gcard.isCont) && gcard.modelData.art ? gcard.modelData.art : ""
                            fillMode: Image.PreserveAspectCrop
                            sourceSize.width: 160
                            asynchronous: true
                        }
                        MultiEffect {
                            anchors.fill: parent
                            source: washSrc
                            visible: washSrc.status === Image.Ready
                            blurEnabled: true
                            blur: 1.0
                            blurMax: 36
                            autoPaddingEnabled: false
                            saturation: 0.25
                            opacity: 0.32
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: washSrc.status === Image.Ready
                            color: gcard.focused ? Qt.alpha(TvState.accentContainer, 0.72) : Qt.alpha(Colors.surface_container_high, 0.70)
                        }

                        Row {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 14

                            // Artwork for Music/Continue, expressive ShapeBadge for Weather/Immersion/Alerts
                            TvShapeArt {
                                visible: gcard.isMusic || (gcard.isCont && !!gcard.modelData.art)
                                anchors.verticalCenter: parent.verticalCenter
                                width: gcard.isMusic ? 76 : 64
                                height: gcard.isMusic ? 76 : 64
                                restShape: gcard.isMusic ? "circle" : "cookie9"
                                focusShape: "cookie9"
                                active: gcard.focused
                                source: gcard.modelData.art || ""
                                glyph: gcard.modelData.icon
                                sourceSize: 160
                            }
                            ShapeBadge {
                                visible: !(gcard.isMusic || (gcard.isCont && !!gcard.modelData.art))
                                anchors.verticalCenter: parent.verticalCenter
                                width: 52; height: 52
                                shapeRest: gcard.modelData.kind === "immersion" ? "cookie9" : "clover4"
                                calmRest: false
                                color: gcard.focused ? TvState.accent : Colors.surface_container_highest
                                Icon {
                                    anchors.centerIn: parent
                                    name: gcard.modelData.icon
                                    size: 24
                                    color: gcard.focused ? TvState.textOnAccent : TvState.accent
                                }
                            }

                            Column {
                                width: parent.width - (gcard.isMusic ? 76 : (gcard.isCont && !!gcard.modelData.art) ? 64 : 52) - 14
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4

                                StyledText {
                                    width: parent.width
                                    role: "titleMedium"
                                    preset: gcard.modelData.kind === "weather" ? "clock" : "editorial"
                                    emphasized: true
                                    active: gcard.focused
                                    jp: /[぀-ヿ一-鿿]/.test(text)
                                    color: gcard.focused ? TvState.textOnAccentContainer : Colors.on_surface
                                    text: gcard.modelData.kind === "weather" && amb._weather
                                        ? (Math.round(amb._weather.temp) + "°")
                                        : gcard.modelData.label
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    width: parent.width
                                    role: "labelMedium"
                                    jp: /[぀-ヿ一-鿿]/.test(text)
                                    color: gcard.focused ? Qt.alpha(TvState.textOnAccentContainer, 0.85) : Colors.on_surface_variant
                                    text: gcard.modelData.kind === "weather" && amb._weather
                                        ? amb._wLabel(amb._weather.code)
                                        : gcard.isMusic && Lyrics.activeText !== ""
                                        ? Lyrics.activeText
                                        : gcard.modelData.kind === "immersion"
                                        ? (TvState.sessionStats.immersionMin >= TvState.sessionStats.immersionGoal ? "Goal hit" : "Today's goal")
                                        : gcard.modelData.sub
                                    elide: Text.ElideRight
                                }
                                WavyProgress {
                                    visible: gcard.isMusic && TvMusic.hasTrack && TvMusic.player.length > 0
                                    width: parent.width
                                    height: 10
                                    thickness: 3.5
                                    amplitude: TvMusic.playing ? 1.4 : 0
                                    waving: amb.visible && TvMusic.playing
                                    value: TvMusic.hasTrack && TvMusic.player.length > 0 ? amb.songAt / TvMusic.player.length : 0
                                    activeColor: gcard.focused ? TvState.textOnAccentContainer : TvState.accent
                                    trackColor: Qt.alpha(gcard.focused ? TvState.textOnAccentContainer : Colors.on_surface, 0.22)
                                }
                            }
                        }

                        StateLayer {
                            tint: gcard.focused ? TvState.textOnAccentContainer : Colors.on_surface
                            hovered: gcH.hovered
                            radius: Motion.shapeExtraLarge
                        }
                    }
                }

                HoverHandler {
                    id: gcH
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: if (hovered) TvState.ambientCardIndex = gcard.index
                }
                TapHandler {
                    gesturePolicy: TapHandler.WithinBounds
                    onTapped: amb._activateCard(gcard.modelData)
                }
            }
        }
    }
}
