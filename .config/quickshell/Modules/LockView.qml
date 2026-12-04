pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Full-canvas Material 3 Expressive poster stage for the lock screen:
// Left hero column: connected Date + Weather + Air pills, editorial Japanese greeting pill,
// monumental morphing AnalogClock with a docked high-chroma digital HH:MM badge.
// Right command deck: kinetic morphing password dock with trailing status medallion + collapsible
// Caps Lock pill, plus today's glance cards (upgraded to full-bleed Now Playing + vivid bento in U3).
// Driven entirely by properties so it can be rendered and tested offscreen in any window.
Item {
    id: view

    property var date: new Date()
    property string buffer: ""
    property bool failed: false
    property bool busy: false
    property bool unlocking: false
    property bool shown: true
    property bool capsOn: false
    property int keyTick: 0
    property string greetName: Quickshell.env("USER") || ""
    // Overrideable for offscreen/scratch testing; defaults to the live active MPRIS/Soloist player
    property var mediaPlayer: Lyrics.player
    property bool mediaPlaying: Lyrics.isPlaying
    property real mediaPosition: Lyrics.position
    property int unreadCount: 0
    property bool dnd: false
    // Cover-art MediaPalette roles (overrideable for offscreen/scratch testing)
    property bool mediaPaletteTint: MediaPalette.hasTint
    property color npAccent: view.hasMedia && view.mediaPaletteTint ? MediaPalette.accent : Colors.primary
    property color npOnAccent: view.hasMedia && view.mediaPaletteTint ? MediaPalette.textOnAccent : Colors.on_primary
    property color npAccentContainer: view.hasMedia && view.mediaPaletteTint ? MediaPalette.accentContainer : Colors.surface_container_high
    property color npOnAccentContainer: view.hasMedia && view.mediaPaletteTint ? MediaPalette.textOnAccentContainer : Colors.on_surface
    readonly property bool hasMedia: !!view.mediaPlayer && (view.mediaPlayer.trackTitle || "") !== ""
    readonly property bool mediaLive: view.shown && view.visible && view.hasMedia && view.mediaPlaying
    readonly property real mediaLength: view.hasMedia && view.mediaPlayer.length > 0 ? view.mediaPlayer.length : 0

    Timer {
        interval: 1000
        repeat: true
        running: view.mediaLive && !(Lyrics.synced && Lyrics.hasLyrics)
        onTriggered: if (view.mediaPlayer && view.mediaPlayer.positionChanged) view.mediaPlayer.positionChanged()
    }

    signal submitRequested
    signal suspendRequested
    signal restartRequested
    signal poweroffRequested
    // "reboot" | "poweroff": chosen here, runs once the session is unlocked
    property string pendingPower: ""

    // ---- entrance and unlock (100 Hz SpringValue) ----
    readonly property real enter: enterSpring.value
    SpringValue {
        id: enterSpring
        target: view.shown ? 1 : 0
        stiffness: 220
        ratio: 0.78
        epsilon: 0.001
    }
    property real unlockT: unlocking ? 1 : 0
    Behavior on unlockT { NumberAnimation { duration: 640; easing.type: Easing.InOutQuad } }
    readonly property real unlockPop: popSpring.value
    SpringValue {
        id: popSpring
        target: view.unlocking ? 1 : 0
        stiffness: 180
        ratio: 0.52
        epsilon: 0.001
    }

    // ---- keystroke pulse ----
    readonly property real amp: ampSpring.value
    SpringValue {
        id: ampSpring
        target: 3
        stiffness: Motion.landingStiffness
        ratio: Motion.landingRatio
    }
    function kick(to) {
        ampSpring.jump(to);
        ampSpring.target = 3;
    }
    onKeyTickChanged: kick(9)
    onFailedChanged: if (failed) kick(14)

    readonly property bool typing: view.buffer.length > 0
    readonly property bool hasAtAGlanceNotif: view.unreadCount > 0 || view.dnd
    readonly property real stageOpacity: Math.min(1, view.enter) * (1 - Math.max(0, Math.min(1, (view.unlockT - 0.3) / 0.7)))

    // ---- Android 16 Dynamic Clock springs (100 Hz SpringValue) ----
    // Gently compresses scale and boosts variable-font weight/width when media, notifications, or typing are active
    SpringValue {
        id: clockDynamicScale
        target: view.typing ? 0.91 : ((view.hasMedia || view.hasAtAGlanceNotif) ? 0.94 : 1.0)
        stiffness: 260
        ratio: 0.72
        epsilon: 0.001
    }
    SpringValue {
        id: clockWeightSpring
        target: view.typing ? 820 : ((view.hasMedia || view.hasAtAGlanceNotif) ? 740 : 640)
        stiffness: 260
        ratio: 0.78
        epsilon: 1
    }
    SpringValue {
        id: clockWidthSpring
        target: view.typing ? 114 : ((view.hasMedia || view.hasAtAGlanceNotif) ? 108 : 100)
        stiffness: 260
        ratio: 0.78
        epsilon: 0.5
    }
    SpringValue {
        id: heroGapSpring
        target: view.hasAtAGlanceNotif ? 14 : 20
        stiffness: 300
        ratio: 0.78
        epsilon: 0.25
    }

    ShapeField {
        anchors.fill: parent
        enter: view.enter
        keyTick: view.keyTick
        failed: view.failed
        unlockT: view.unlockT
    }

    // ---- asymmetric full-canvas poster stage ----
    RowLayout {
        id: stage
        width: Math.min(parent.width - 140, 1280)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -36
        spacing: 56
        opacity: view.stageOpacity
        scale: 0.92 + 0.08 * view.enter

        // ========= LEFT HERO COLUMN =========
        Column {
            id: heroCol
            Layout.preferredWidth: 500
            Layout.alignment: Qt.AlignVCenter
            spacing: heroGapSpring.value

            // ---- date · weather · bad-air connected pill group ----
            Row {
                id: topGroup
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property bool wx: Weather.ready
                readonly property bool badAir: wx && Weather.aqiBand !== null && Weather.aqiBand.tone === "alert"

                Item {
                    height: 44
                    width: datePill.width
                    Elevation { anchors.fill: datePill; radius: datePill.height / 2; level: 2 }
                    Rectangle {
                        id: datePill
                        height: 44
                        width: 18 + dateRow.implicitWidth + 18
                        topLeftRadius: height / 2
                        bottomLeftRadius: height / 2
                        SpringValue { id: dateTrS; target: topGroup.wx ? Motion.shapeSmall : datePill.height / 2; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
                        topRightRadius: dateTrS.value
                        bottomRightRadius: topRightRadius
                        color: Colors.secondary_container
                        Row {
                            id: dateRow
                            anchors.centerIn: parent
                            spacing: 8
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "lock"; size: 20; color: Colors.on_secondary_container }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleMedium"
                                emphasized: true
                                roundness: 85
                                widthAxis: 104
                                color: Colors.on_secondary_container
                                text: Qt.formatDateTime(view.date, "dddd, d MMMM")
                            }
                        }
                    }
                }
                Collapse {
                    horizontal: true
                    open: topGroup.wx
                    gap: 3
                    frameSpring: true
                    Rectangle {
                        implicitHeight: 44
                        implicitWidth: 16 + wxRow.implicitWidth + 16
                        topLeftRadius: Motion.shapeSmall
                        bottomLeftRadius: Motion.shapeSmall
                        SpringValue { id: wxTrS; target: topGroup.badAir ? Motion.shapeSmall : 22; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
                        topRightRadius: wxTrS.value
                        bottomRightRadius: topRightRadius
                        color: Colors.tertiary_container
                        Row {
                            id: wxRow
                            anchors.centerIn: parent
                            spacing: 6
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 20
                                name: Weather.nowCondition.icon
                                color: Colors.on_tertiary_container
                            }
                            SwapText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleMedium"
                                emphasized: true
                                color: Colors.on_tertiary_container
                                value: Weather.ready ? Weather.temp(Weather.now.temp) : ""
                            }
                        }
                    }
                }
                Collapse {
                    horizontal: true
                    open: topGroup.badAir
                    gap: 3
                    frameSpring: true
                    Rectangle {
                        implicitHeight: 44
                        implicitWidth: 16 + airRow.implicitWidth + 16
                        topLeftRadius: Motion.shapeSmall
                        bottomLeftRadius: Motion.shapeSmall
                        topRightRadius: implicitHeight / 2
                        bottomRightRadius: implicitHeight / 2
                        color: Colors.error_container
                        Row {
                            id: airRow
                            anchors.centerIn: parent
                            spacing: 6
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "air"; size: 20; color: Colors.on_error_container }
                            SwapText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleMedium"
                                emphasized: true
                                color: Colors.on_error_container
                                value: Weather.aqiBand ? "AQI " + Math.round(Weather.aqiBand.value) : ""
                            }
                        }
                    }
                }
            }

            // ---- Android 16 At-a-Glance unread notifications / DND tonal pill ----
            Collapse {
                anchors.horizontalCenter: parent.horizontalCenter
                open: view.hasAtAGlanceNotif
                gap: 0
                frameSpring: true

                Row {
                    id: notifGlanceRow
                    spacing: 3

                    Item {
                        visible: view.unreadCount > 0
                        height: 40
                        width: unreadPill.width
                        Elevation { anchors.fill: unreadPill; radius: unreadPill.height / 2; level: 2 }
                        Rectangle {
                            id: unreadPill
                            height: 40
                            width: 8 + unreadContent.implicitWidth + 14
                            topLeftRadius: height / 2
                            bottomLeftRadius: height / 2
                            SpringValue { id: unreadTrS; target: view.dnd ? Motion.shapeSmall : unreadPill.height / 2; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
                            topRightRadius: unreadTrS.value
                            bottomRightRadius: topRightRadius
                            color: Colors.primary_container

                            Row {
                                id: unreadContent
                                anchors.centerIn: parent
                                spacing: 8

                                ShapeBadge {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 26
                                    height: 26
                                    shapeRest: "cookie9"
                                    calmRest: false
                                    color: Colors.primary
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "notifications"
                                        size: 15
                                        color: Colors.on_primary
                                    }
                                }

                                SwapText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    emphasized: true
                                    color: Colors.on_primary_container
                                    value: view.unreadCount === 1
                                        ? "1 unread notification"
                                        : view.unreadCount + " unread notifications"
                                }
                            }
                        }
                    }

                    Item {
                        visible: view.dnd
                        height: 40
                        width: dndPill.width
                        Elevation { anchors.fill: dndPill; radius: dndPill.height / 2; level: 2 }
                        Rectangle {
                            id: dndPill
                            height: 40
                            width: 14 + dndContent.implicitWidth + 14
                            SpringValue { id: dndTlS; target: view.unreadCount > 0 ? Motion.shapeSmall : dndPill.height / 2; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
                            topLeftRadius: dndTlS.value
                            bottomLeftRadius: topLeftRadius
                            topRightRadius: height / 2
                            bottomRightRadius: height / 2
                            color: Colors.surface_container_high

                            Row {
                                id: dndContent
                                anchors.centerIn: parent
                                spacing: 6
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "do_not_disturb_on"
                                    size: 18
                                    color: Colors.on_surface_variant
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    emphasized: true
                                    color: Colors.on_surface_variant
                                    text: view.unreadCount > 0 ? "DND" : "Do Not Disturb"
                                }
                            }
                        }
                    }
                }
            }

            // ---- sculptural morphing AnalogClock + docked digital HH:MM badge ----
            Item {
                id: clockStage
                anchors.horizontalCenter: parent.horizontalCenter
                width: 432
                height: Math.round(432 * clockDynamicScale.value)
                scale: clockDynamicScale.value * (1 + 0.22 * view.unlockPop)

                AnalogClock {
                    anchors.centerIn: parent
                    width: 420
                    height: 420
                    date: view.date
                    pulse: Math.max(0, Math.min(1, (view.amp - 3) / 11))
                    typing: view.typing
                    failed: view.failed
                    unlocking: view.unlocking
                    accent: view.unlocking ? Colors.on_tertiary_container : Colors.on_primary_container
                }

                // Oversized high-chroma digital HH:MM pill docked on the lower-right edge
                Item {
                    id: digitalBadgeHolder
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: -6
                    anchors.bottomMargin: 8
                    width: digitalBadge.width
                    height: digitalBadge.height
                    scale: 1 + 0.04 * Math.max(0, Math.min(1, (view.amp - 3) / 11))

                    Elevation { anchors.fill: digitalBadge; radius: digitalBadge.radius; level: 3 }
                    Rectangle {
                        id: digitalBadge
                        height: 76
                        width: 24 + digitalTimeText.implicitWidth + 24
                        radius: Motion.shapeExtraLarge
                        color: view.failed ? Colors.error
                            : view.unlocking ? Colors.tertiary
                            : view.mediaPlaying && view.mediaPaletteTint ? view.npAccent
                            : Colors.primary
                        Behavior on color { ColorFade {} }

                        StyledText {
                            id: digitalTimeText
                            anchors.centerIn: parent
                            role: "displayMedium"
                            emphasized: true
                            preset: "clock"
                            weightAxis: clockWeightSpring.value
                            widthAxis: clockWidthSpring.value
                            active: view.typing || view.failed || view.unlocking
                            color: view.failed ? Colors.on_error
                                : view.unlocking ? Colors.on_tertiary
                                : view.mediaPlaying && view.mediaPaletteTint ? view.npOnAccent
                                : Colors.on_primary
                            font.features: ({ "tnum": 1 })
                            text: Qt.formatDateTime(view.date, "HH:mm")
                            Behavior on color { ColorFade {} }
                        }
                    }
                }
            }

            // ---- editorial Japanese greeting pill ----
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: greetPill.width
                height: greetPill.height
                Appear { delay: 80; lift: 14 }
                Elevation { anchors.fill: greetPill; radius: greetPill.radius; level: 2 }
                Rectangle {
                    id: greetPill
                    height: greetText.implicitHeight + 22
                    width: 28 + greetText.implicitWidth + 28
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container_high

                    StyledText {
                        id: greetText
                        anchors.centerIn: parent
                        jp: true
                        role: "headlineMedium"
                        emphasized: true
                        color: Colors.on_surface
                        text: {
                            const h = view.date.getHours();
                            const hello = h >= 5 && h < 11 ? "おはよう" : h >= 11 && h < 18 ? "こんにちは" : "こんばんは";
                            return view.greetName ? hello + "、" + view.greetName : hello;
                        }
                    }
                }
            }
        }

        // ========= RIGHT COMMAND & BENTO DECK =========
        ColumnLayout {
            id: rightDeck
            Layout.fillWidth: true
            Layout.maximumWidth: 620
            Layout.alignment: Qt.AlignVCenter
            spacing: 0

            // ---- Kinetic Password Dock ----
            Item {
                id: pwDockHolder
                Layout.fillWidth: true
                Layout.preferredHeight: 76
                Appear { delay: 120; lift: 16 }

                readonly property color dockBg: view.failed ? Colors.error_container
                    : view.unlocking ? Colors.tertiary_container
                    : (view.typing || view.busy) ? Colors.primary_container
                    : Colors.surface_container_high
                readonly property color dockInk: view.failed ? Colors.on_error_container
                    : view.unlocking ? Colors.on_tertiary_container
                    : (view.typing || view.busy) ? Colors.on_primary_container
                    : Colors.on_surface_variant

                SpringValue {
                    id: pwRadiusSpring
                    target: (view.typing || view.busy || view.unlocking) ? Motion.shapeExtraLarge : 38
                    stiffness: 420
                    ratio: 0.72
                }

                Elevation { anchors.fill: pwBox; radius: pwBox.radius; level: 3 }
                Rectangle {
                    id: pwBox
                    anchors.fill: parent
                    radius: pwRadiusSpring.value
                    color: pwDockHolder.dockBg
                    Behavior on color { ColorFade {} }

                    transform: Translate { id: shake }
                    SequentialAnimation {
                        id: shakeAnim
                        NumberAnimation { target: shake; property: "x"; to: -16; duration: 45; easing.type: Easing.OutQuad }
                        NumberAnimation { target: shake; property: "x"; to: 16; duration: 55; easing.type: Easing.InOutQuad }
                        NumberAnimation { target: shake; property: "x"; to: -11; duration: 55; easing.type: Easing.InOutQuad }
                        NumberAnimation { target: shake; property: "x"; to: 11; duration: 55; easing.type: Easing.InOutQuad }
                        NumberAnimation { target: shake; property: "x"; to: 0; duration: 60; easing.type: Easing.OutQuad }
                    }
                    Connections {
                        target: view
                        function onFailedChanged() {
                            if (view.failed)
                                shakeAnim.restart();
                        }
                    }

                    // Clipped left/center content area (leaves room for the trailing status medallion)
                    Item {
                        anchors.left: parent.left
                        anchors.right: statusMedallion.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 28
                        anchors.rightMargin: 16
                        clip: true

                        // Typed M3E shape glyphs: spring in with lively overshoot & spin
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            visible: !view.busy && !view.unlocking
                            Repeater {
                                model: 20
                                delegate: Item {
                                    id: slot
                                    required property int index
                                    readonly property bool active: index < view.buffer.length
                                    property bool inRow: active
                                    onActiveChanged: {
                                        if (active) {
                                            collapse.stop();
                                            inRow = true;
                                        } else {
                                            collapse.restart();
                                        }
                                    }
                                    Timer {
                                        id: collapse
                                        interval: 150
                                        onTriggered: slot.inRow = false
                                    }
                                    SpringValue {
                                        id: wSpring
                                        target: slot.inRow ? 26 : 0
                                        stiffness: 500
                                        ratio: 0.78
                                    }
                                    SpringValue {
                                        id: sSpring
                                        target: slot.active ? 1 : 0.2
                                        stiffness: 520
                                        ratio: 0.52
                                    }
                                    SpringValue {
                                        id: rSpring
                                        target: slot.active ? 0 : -110
                                        stiffness: 420
                                        ratio: 0.65
                                    }
                                    width: wSpring.value
                                    height: 36

                                    MorphShape {
                                        anchors.centerIn: parent
                                        width: 22
                                        height: 22
                                        shape: ["cookie4", "flower", "clover4", "squircle", "softBurst", "cookie9", "clover8", "sunny"][slot.index % 8]
                                        fromShape: shape
                                        color: view.failed ? Colors.on_error_container
                                            : (slot.index % 2 === 0 ? Colors.on_primary_container : Colors.on_tertiary_container)
                                        opacity: slot.active ? 1 : 0
                                        scale: sSpring.value
                                        rotation: rSpring.value
                                        Behavior on opacity { Fade { speed: "fast" } }
                                    }
                                }
                            }
                        }

                        // Prompt / error / unlocking copy
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            spacing: 12
                            visible: (!view.typing && !view.busy) || view.unlocking
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 22
                                name: view.unlocking ? "check" : view.failed ? "error" : "password"
                                color: pwDockHolder.dockInk
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleLarge"
                                emphasized: true
                                color: pwDockHolder.dockInk
                                text: view.unlocking ? "Welcome back"
                                    : view.failed ? "Incorrect password"
                                    : "Enter password"
                            }
                        }

                        // Authenticating copy
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            visible: view.busy && !view.unlocking
                            role: "titleLarge"
                            emphasized: true
                            color: pwDockHolder.dockInk
                            text: "Unlocking…"
                        }
                    }

                    // Trailing kinetic status / submit medallion
                    Item {
                        id: statusMedallion
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: 52
                        height: 52

                        ShapeBadge {
                            anchors.fill: parent
                            shapeRest: view.failed ? "cookie4"
                                : view.unlocking ? "sunny"
                                : view.typing ? "cookie9"
                                : "squircle"
                            shapeActive: "flower"
                            active: view.busy
                            spinning: view.busy || view.unlocking
                            spinSpeed: 40
                            color: view.failed ? Colors.error
                                : view.unlocking ? Colors.tertiary
                                : view.typing ? Colors.primary
                                : Colors.secondary_container

                            Icon {
                                anchors.centerIn: parent
                                visible: !view.busy
                                size: 22
                                name: view.failed ? "error"
                                    : view.unlocking ? "check"
                                    : view.typing ? "arrow_forward"
                                    : "lock"
                                color: view.failed ? Colors.on_error
                                    : view.unlocking ? Colors.on_tertiary
                                    : view.typing ? Colors.on_primary
                                    : Colors.on_secondary_container
                            }
                            LoadingIndicator {
                                anchors.centerIn: parent
                                visible: view.busy
                                running: visible
                                implicitWidth: 28
                                implicitHeight: 28
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: view.typing && !view.busy ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: if (view.typing && !view.busy) view.submitRequested()
                        }
                    }
                }
            }

            // ---- Collapsible high-chroma Caps Lock warning pill ----
            Collapse {
                Layout.fillWidth: true
                open: view.capsOn
                gap: 12
                frameSpring: true

                Item {
                    implicitWidth: capsPill.width
                    implicitHeight: 40
                    Rectangle {
                        id: capsPill
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        height: 40
                        width: 18 + capsRow.implicitWidth + 18
                        radius: height / 2
                        color: Colors.tertiary
                        Row {
                            id: capsRow
                            anchors.centerIn: parent
                            spacing: 8
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "keyboard_capslock"; size: 20; color: Colors.on_tertiary }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: true
                                color: Colors.on_tertiary
                                text: "Caps Lock is on"
                            }
                        }
                    }
                }
            }

            // ---- Android 16 Lock-Screen Now Playing Card (shown when music is active) ----
            Collapse {
                Layout.fillWidth: true
                open: view.hasMedia
                gap: 16
                frameSpring: true

                Item {
                    id: nowPlayingCard
                    implicitWidth: rightDeck.width
                    implicitHeight: 196
                    Appear { delay: 170; lift: 14 }

                    readonly property color fgMain: npArt.visible ? "#FFFFFF" : view.npOnAccentContainer
                    readonly property color fgSub: Qt.alpha(fgMain, 0.80)

                    function fmtTime(sec) {
                        if (!(sec >= 0) || !isFinite(sec))
                            return "0:00";
                        const s = Math.floor(sec);
                        const m = Math.floor(s / 60);
                        const r = s % 60;
                        return m + ":" + (r < 10 ? "0" : "") + r;
                    }

                    SpringValue {
                        id: npArtZoom
                        target: npHover.hovered ? 1.06 : view.mediaPlaying ? 1.02 : 1.0
                        stiffness: 420
                        ratio: 0.76
                    }

                    Elevation { anchors.fill: npClip; radius: npClip.radius; level: 3 }
                    ClippingRectangle {
                        id: npClip
                        anchors.fill: parent
                        radius: Motion.shapeExtraLargeIncreased
                        color: view.npAccentContainer
                        Behavior on color { ColorFade {} }

                        // 1) Full-bleed vivid album art
                        Image {
                            id: npArt
                            anchors.fill: parent
                            source: view.hasMedia && view.mediaPlayer.trackArtUrl ? view.mediaPlayer.trackArtUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            smooth: true
                            sourceSize: Qt.size(512, 512)
                            scale: npArtZoom.value
                            visible: status === Image.Ready
                        }

                        // Uniform flat M3E dimmed scrim over artwork (zero gradients)
                        Rectangle {
                            anchors.fill: parent
                            color: npArt.visible
                                ? Qt.tint(Qt.alpha(Colors.scrim, 0.56), Qt.alpha(view.npAccentContainer, 0.24))
                                : "transparent"
                            Behavior on color { ColorFade {} }
                        }

                        HoverHandler { id: npHover }

                        // 2) Top-left sculptural cookie4 <-> sunny live badge + bare timestamp
                        Row {
                            id: npTopRow
                            anchors { left: parent.left; top: parent.top; leftMargin: 20; topMargin: 16 }
                            spacing: 10

                            Item {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 38
                                height: 38

                                SpringValue {
                                    id: npBadgeMorph
                                    target: view.mediaPlaying ? 1 : 0
                                    stiffness: 380
                                    ratio: 0.78
                                    epsilon: 0.002
                                }

                                MorphShape {
                                    anchors.fill: parent
                                    fromShape: "cookie4"
                                    shape: "sunny"
                                    morph: npBadgeMorph.value
                                    color: view.npAccent
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    size: 18
                                    name: view.mediaPlaying ? "graphic_eq" : "music_note"
                                    color: view.npOnAccent
                                }
                            }

                            StyledText {
                                visible: view.mediaLength > 0
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                emphasized: true
                                preset: "badge"
                                color: nowPlayingCard.fgSub
                                text: nowPlayingCard.fmtTime(view.mediaPosition) + " / " + nowPlayingCard.fmtTime(view.mediaLength)
                            }
                        }

                        // 3) Middle: bold Track Title & Artist on the left, giant 64×64 Android 16 Play/Pause FAB on the right
                        Column {
                            id: npMetaCol
                            anchors {
                                left: parent.left
                                right: npPlayFab.left
                                bottom: npScrubberRow.top
                                leftMargin: 20
                                rightMargin: 16
                                bottomMargin: 14
                            }
                            spacing: 2

                            SwapText {
                                width: parent.width
                                value: view.hasMedia ? (view.mediaPlayer.trackTitle || "Unknown track") : ""
                                role: "headlineSmall"
                                emphasized: true
                                preset: "editorial"
                                jp: true
                                elide: Text.ElideRight
                                color: nowPlayingCard.fgMain
                            }

                            SwapText {
                                width: parent.width
                                value: view.hasMedia ? (view.mediaPlayer.trackArtist || "") : ""
                                role: "bodyMedium"
                                emphasized: true
                                jp: true
                                elide: Text.ElideRight
                                color: nowPlayingCard.fgSub
                            }
                        }

                        // Giant 64×64 Android 16 Play/Pause FAB (circle paused <-> shapeLargeIncreased squircle playing)
                        Rectangle {
                            id: npPlayFab
                            readonly property bool active: view.hasMedia && !!view.mediaPlayer.canTogglePlaying
                            anchors {
                                right: parent.right
                                verticalCenter: npMetaCol.verticalCenter
                                rightMargin: 20
                            }
                            width: 64
                            height: 64
                            radius: npFabRadius.value
                            color: view.npAccent
                            Behavior on color { ColorFade {} }
                            opacity: active ? 1 : 0.45
                            scale: npFabScale.value

                            SpringValue {
                                id: npFabRadius
                                target: npFabArea.pressed ? Motion.shapeMedium
                                    : view.mediaPlaying ? Motion.shapeLargeIncreased : 32
                                stiffness: 760
                                ratio: 0.62
                            }
                            SpringValue {
                                id: npFabScale
                                target: npFabArea.pressed ? 0.92 : npFabArea.containsMouse ? 1.07 : 1.0
                                stiffness: 650
                                ratio: 0.64
                            }

                            Icon {
                                anchors.centerIn: parent
                                size: 32
                                name: view.mediaPlaying ? "pause" : "play_arrow"
                                color: view.npOnAccent
                            }

                            MouseArea {
                                id: npFabArea
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: npPlayFab.active
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (view.mediaPlayer && view.mediaPlayer.togglePlaying) view.mediaPlayer.togglePlaying()
                            }

                            Tooltip {
                                text: view.mediaPlaying ? "Pause" : "Play"
                                hovered: npFabArea.containsMouse && !npFabArea.pressed
                            }
                        }

                        // 4) Bottom Full-Width Scrubber Row: [skip_previous] ~~~ WavyProgress ~~~ [skip_next]
                        Item {
                            id: npScrubberRow
                            anchors {
                                left: parent.left
                                right: parent.right
                                bottom: parent.bottom
                                leftMargin: 14
                                rightMargin: 14
                                bottomMargin: 14
                            }
                            height: 36

                            Rectangle {
                                id: npPrevBtn
                                readonly property bool active: view.hasMedia && !!view.mediaPlayer.canGoPrevious
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                width: 36
                                height: 36
                                radius: npPrevRadius.value
                                color: npPrevArea.containsMouse ? Qt.alpha(nowPlayingCard.fgMain, 0.16) : "transparent"
                                Behavior on color { ColorFade {} }
                                opacity: active ? 1 : 0.4
                                scale: npPrevScale.value

                                SpringValue {
                                    id: npPrevRadius
                                    target: npPrevArea.pressed ? Motion.shapeSmall : 18
                                    stiffness: 800
                                    ratio: 0.65
                                }
                                SpringValue {
                                    id: npPrevScale
                                    target: npPrevArea.pressed ? 0.90 : npPrevArea.containsMouse ? 1.08 : 1.0
                                    stiffness: 650
                                    ratio: 0.68
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    size: 22
                                    name: "skip_previous"
                                    color: nowPlayingCard.fgMain
                                }

                                MouseArea {
                                    id: npPrevArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: npPrevBtn.active
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (view.mediaPlayer && view.mediaPlayer.previous) view.mediaPlayer.previous()
                                }

                                Tooltip {
                                    text: "Previous"
                                    hovered: npPrevArea.containsMouse && !npPrevArea.pressed
                                }
                            }

                            WavyProgress {
                                id: npProgress
                                anchors {
                                    left: npPrevBtn.right
                                    right: npNextBtn.left
                                    verticalCenter: parent.verticalCenter
                                    leftMargin: 8
                                    rightMargin: 8
                                }
                                height: 20
                                thickness: 6
                                amplitude: 3
                                wavelength: 24
                                handle: true
                                value: view.mediaLength > 0 ? Math.max(0, Math.min(1, view.mediaPosition / view.mediaLength)) : 0
                                waving: view.mediaLive
                                activeColor: view.npAccent
                                trackColor: Qt.alpha(nowPlayingCard.fgMain, 0.30)
                            }

                            Rectangle {
                                id: npNextBtn
                                readonly property bool active: view.hasMedia && !!view.mediaPlayer.canGoNext
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                width: 36
                                height: 36
                                radius: npNextRadius.value
                                color: npNextArea.containsMouse ? Qt.alpha(nowPlayingCard.fgMain, 0.16) : "transparent"
                                Behavior on color { ColorFade {} }
                                opacity: active ? 1 : 0.4
                                scale: npNextScale.value

                                SpringValue {
                                    id: npNextRadius
                                    target: npNextArea.pressed ? Motion.shapeSmall : 18
                                    stiffness: 800
                                    ratio: 0.65
                                }
                                SpringValue {
                                    id: npNextScale
                                    target: npNextArea.pressed ? 0.90 : npNextArea.containsMouse ? 1.08 : 1.0
                                    stiffness: 650
                                    ratio: 0.68
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    size: 22
                                    name: "skip_next"
                                    color: nowPlayingCard.fgMain
                                }

                                MouseArea {
                                    id: npNextArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: npNextBtn.active
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (view.mediaPlayer && view.mediaPlayer.next) view.mediaPlayer.next()
                                }

                                Tooltip {
                                    text: "Next"
                                    hovered: npNextArea.containsMouse && !npNextArea.pressed
                                }
                            }
                        }
                    }
                }
            }

            // ---- Vivid Color-Blocked Glance Bento ----
            Item { Layout.preferredHeight: 16; Layout.fillWidth: true }

            // Tasks hero tile (full width, primary_container)
            Item {
                id: taskGlance
                visible: Tasks.count > 0
                Layout.fillWidth: true
                Layout.preferredHeight: 88
                Appear { delay: 210; lift: 14 }

                readonly property real taskFrac: Tasks.dueCount > 0
                    ? Math.max(0, Math.min(1, (Tasks.dueCount - Tasks.pendingCount) / Tasks.dueCount))
                    : 1
                SpringValue {
                    id: taskBarSpring
                    target: taskGlance.taskFrac
                    stiffness: 340
                    ratio: 0.78
                }

                Elevation { anchors.fill: glanceSurface; radius: glanceSurface.radius; level: 2 }
                Rectangle {
                    id: glanceSurface
                    anchors.fill: parent
                    radius: Motion.shapeExtraLarge
                    color: Colors.primary_container

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 14

                        Row {
                            spacing: 6
                            Repeater {
                                model: Math.min(3, Tasks.active.length)
                                delegate: TaskAvatar {
                                    required property int index
                                    width: 40
                                    height: 40
                                    task: Tasks.active[index]
                                    done: Tasks.isDone(Tasks.active[index], Tasks.todayKey)
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 6

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                role: "titleLarge"
                                emphasized: true
                                color: Colors.on_primary_container
                                text: Tasks.dueCount === 0 ? "Nothing due"
                                    : Tasks.pendingCount === 0 ? "All tasks done"
                                    : Tasks.pendingCount + (Tasks.pendingCount === 1 ? " task" : " tasks") + " left"
                            }

                            // Flat M3E tonal progress track + fill
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 7
                                visible: Tasks.dueCount > 0
                                radius: height / 2
                                color: Qt.alpha(Colors.on_primary_container, 0.18)

                                Rectangle {
                                    width: parent.width * taskBarSpring.value
                                    height: parent.height
                                    radius: height / 2
                                    color: Colors.on_primary_container
                                }
                            }
                        }

                        // Solid paired badge
                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            visible: Tasks.dueCount > 0
                            height: 32
                            width: 14 + taskBadgeText.implicitWidth + 14
                            radius: height / 2
                            color: Colors.primary
                            StyledText {
                                id: taskBadgeText
                                anchors.centerIn: parent
                                role: "labelMedium"
                                emphasized: true
                                color: Colors.on_primary
                                text: Tasks.pendingCount === 0 ? "DONE" : (Tasks.dueCount - Tasks.pendingCount) + " / " + Tasks.dueCount
                            }
                        }
                    }
                }
            }

            Item {
                Layout.preferredHeight: Tasks.count > 0 ? 14 : 0
                Layout.fillWidth: true
            }

            // Bottom split bento: Immersion (tertiary_container) + Anki (secondary_container)
            RowLayout {
                id: goalBentoRow
                Layout.fillWidth: true
                Layout.preferredHeight: 96
                spacing: 14

                // Immersion tile (Anime & Manga Rhythm)
                Item {
                    id: immTile
                    Layout.fillWidth: true
                    Layout.preferredHeight: 96
                    Appear { delay: 270; lift: 14 }

                    readonly property var insights: Immersion.insights || ({})
                    readonly property real progress: insights.progress || 0
                    readonly property string tier: Immersion.rhythmTier
                    readonly property bool isOverdrive: tier === "overdrive"
                    readonly property bool inRhythm: tier === "rhythm" || isOverdrive
                    readonly property bool isLive: (Immersion.liveOn && Immersion.liveCounted) || Immersion.kavitaNow
                    readonly property bool isReadingLive: Immersion.kavitaNow && !(Immersion.liveOn && Immersion.liveCounted)

                    Elevation { anchors.fill: immSurface; radius: immSurface.radius; level: 2 }
                    Rectangle {
                        id: immSurface
                        anchors.fill: parent
                        radius: Motion.shapeExtraLarge
                        color: Colors.tertiary_container

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 18
                            spacing: 14

                            GoalBadge {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: 58
                                Layout.preferredHeight: 58
                                wavy: true
                                waving: view.shown && view.visible && immTile.isLive
                                thickness: 3.5
                                amplitude: 1.8
                                waves: 10
                                calmRest: false
                                progress: Math.min(1, immTile.progress)
                                over: Math.min(1, Math.max(0, immTile.progress - 1))
                                color: Colors.tertiary
                                arcColor: Colors.on_tertiary_container
                                overColor: Colors.on_primary_container
                                trackColor: Qt.alpha(Colors.on_tertiary_container, 0.24)
                                Icon {
                                    anchors.centerIn: parent
                                    name: immTile.isLive
                                        ? (immTile.isReadingLive ? "menu_book" : "live_tv")
                                        : immTile.isOverdrive ? "bolt"
                                        : immTile.inRhythm ? "check"
                                        : "live_tv"
                                    size: 23
                                    color: Colors.on_tertiary
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2
                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    role: "titleLarge"
                                    preset: "clock"
                                    emphasized: true
                                    active: immTile.isLive || immTile.inRhythm
                                    color: Colors.on_tertiary_container
                                    text: Immersion.fmt(Immersion.todayMinutes) + " / " + Immersion.fmt(Immersion.rhythmTarget)
                                }
                                Row {
                                    spacing: 8
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        preset: "eyebrow"
                                        color: Qt.alpha(Colors.on_tertiary_container, 0.8)
                                        text: immTile.isLive ? (immTile.isReadingLive ? "Reading" : "Watching") : "Immersion"
                                    }
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: immTile.isLive || immTile.inRhythm || immTile.tier === "started"
                                        height: 22
                                        width: 10 + immDoneLbl.implicitWidth + 10
                                        radius: height / 2
                                        color: Colors.tertiary
                                        StyledText {
                                            id: immDoneLbl
                                            anchors.centerIn: parent
                                            role: "labelSmall"
                                            preset: immTile.isLive || immTile.isOverdrive ? "live" : "badge"
                                            emphasized: true
                                            active: immTile.isLive || immTile.inRhythm
                                            color: Colors.on_tertiary
                                            text: immTile.isLive ? "LIVE"
                                                : immTile.isOverdrive ? "+" + Immersion.fmt(Math.max(1, Immersion.todayMinutes - Immersion.rhythmTarget))
                                                : immTile.inRhythm ? "RHYTHM"
                                                : "STARTED"
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Anki tile
                Item {
                    visible: Anki.online || Anki.minedToday > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 96
                    Appear { delay: 330; lift: 14 }
                    Elevation { anchors.fill: ankiSurface; radius: ankiSurface.radius; level: 2 }
                    Rectangle {
                        id: ankiSurface
                        anchors.fill: parent
                        radius: Motion.shapeExtraLarge
                        color: Colors.secondary_container

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 18
                            spacing: 14

                            GoalBadge {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: 58
                                Layout.preferredHeight: 58
                                wavy: true
                                waving: false
                                thickness: 3.5
                                amplitude: 1.8
                                waves: 10
                                calmRest: false
                                progress: Math.min(1, Anki.minedToday / Math.max(1, Anki.todayGoal))
                                over: Math.min(1, Math.max(0, Anki.minedToday / Math.max(1, Anki.todayGoal) - 1))
                                color: Colors.secondary
                                arcColor: Colors.on_secondary_container
                                overColor: Colors.on_tertiary_container
                                trackColor: Qt.alpha(Colors.on_secondary_container, 0.24)
                                Icon { anchors.centerIn: parent; name: "style"; size: 23; color: Colors.on_secondary }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2
                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    role: "titleLarge"
                                    emphasized: true
                                    color: Colors.on_secondary_container
                                    text: Anki.minedToday + " / " + Anki.todayGoal + " cards"
                                }
                                Row {
                                    spacing: 8
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        color: Qt.alpha(Colors.on_secondary_container, 0.8)
                                        text: "Anki mined"
                                    }
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: Anki.goalMet
                                        height: 22
                                        width: 10 + ankiDoneLbl.implicitWidth + 10
                                        radius: height / 2
                                        color: Colors.secondary
                                        StyledText {
                                            id: ankiDoneLbl
                                            anchors.centerIn: parent
                                            role: "labelSmall"
                                            emphasized: true
                                            color: Colors.on_secondary
                                            text: "MET"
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

    // ---- power actions: floating toolbar ----
    Item {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 36
        anchors.horizontalCenter: parent.horizontalCenter
        width: toolbar.width
        height: toolbar.height
        opacity: view.stageOpacity

        // Pending power choice pill (solid primary role for crisp readability over wallpaper)
        Item {
            id: pendingPillHolder
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: toolbar.top
            anchors.bottomMargin: 12
            width: pendingPill.width
            height: pendingPill.height
            property string shownPower: ""
            property real pop: 1
            opacity: view.pendingPower !== "" ? 1 : 0
            SpringValue { id: pendingScaleS; target: (view.pendingPower !== "" ? 1 : 0.88) * pendingPillHolder.pop; stiffness: 380; ratio: 0.8; epsilon: 0.002 }
            scale: pendingScaleS.value
            transform: Translate { y: (1 - pendingPillHolder.opacity) * 8 }
            Behavior on opacity { Fade { speed: "default" } }

            Connections {
                target: view
                function onPendingPowerChanged() {
                    if (view.pendingPower === "")
                        return;
                    if (pendingPillHolder.shownPower !== "" && pendingPillHolder.shownPower !== view.pendingPower && pendingPillHolder.opacity > 0.5)
                        pendingPop.restart();
                    pendingPillHolder.shownPower = view.pendingPower;
                }
            }
            SequentialAnimation {
                id: pendingPop
                PropertyAction { target: pendingPillHolder; property: "pop"; value: 0.88 }
                NumberAnimation { target: pendingPillHolder; property: "pop"; to: 1; duration: 350; easing.type: Easing.OutBack }
            }

            Elevation { anchors.fill: pendingPill; radius: pendingPill.radius; level: 2 }
            Rectangle {
                id: pendingPill
                height: 36
                width: 18 + pendingText.implicitWidth + 18
                radius: height / 2
                color: pendingPillHolder.shownPower === "poweroff" ? Colors.error : Colors.primary
                Behavior on color { ColorFade {} }
                StyledText {
                    id: pendingText
                    anchors.centerIn: parent
                    role: "labelLarge"
                    emphasized: true
                    color: pendingPillHolder.shownPower === "poweroff" ? Colors.on_error : Colors.on_primary
                    text: pendingPillHolder.shownPower === "reboot" ? "Unlock to restart"
                        : pendingPillHolder.shownPower === "poweroff" ? "Unlock to shut down" : ""
                }
            }
        }

        Elevation { anchors.fill: toolbar; radius: toolbar.radius; level: 3 }
        Rectangle {
            id: toolbar
            width: 8 + actions.implicitWidth + 8
            height: 64
            radius: height / 2
            color: Colors.surface_container_high

            Row {
                id: actions
                anchors.centerIn: parent
                spacing: 4
                IconButton {
                    icon: "bedtime"
                    style: "tonal"
                    color: Colors.tertiary_container
                    contentColor: Colors.on_tertiary_container
                    Tooltip { text: "Suspend" }
                    onClicked: view.suspendRequested()
                }
                IconButton {
                    icon: "restart_alt"
                    style: view.pendingPower === "reboot" ? "filled" : "tonal"
                    Tooltip { text: view.pendingPower === "reboot" ? "Confirm restart" : "Restart" }
                    onClicked: view.restartRequested()
                }
                IconButton {
                    icon: "power_settings_new"
                    style: "tonal"
                    color: view.pendingPower === "poweroff" ? Colors.error : Colors.error_container
                    contentColor: view.pendingPower === "poweroff" ? Colors.on_error : Colors.on_error_container
                    Tooltip { text: view.pendingPower === "poweroff" ? "Confirm power off" : "Power off" }
                    onClicked: view.poweroffRequested()
                }
            }
        }
    }
}
