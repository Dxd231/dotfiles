pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Mixer: output device + per-app streams as an M3 Expressive segmented list.
BarPopup {
    id: win

    WlrLayershell.namespace: "quickshell:volume_popup"
    panelWidth: 392
    spacing: 12

    // 150% boost ceiling, toggled from the bar chip (right-click); shared with the OSD
    property bool boostEnabled: false
    readonly property real maxVolume: boostEnabled ? 1.5 : 1.0

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property var masterAudio: sink ? sink.audio : null
    readonly property real masterVol: masterAudio ? masterAudio.volume : 0
    readonly property bool masterMuted: !!masterAudio && masterAudio.muted
    readonly property bool masterOverdrive: !masterMuted && masterVol > 1.005

    readonly property color heroBg: masterMuted ? Colors.error_container
        : masterOverdrive ? Colors.tertiary_container : Colors.primary_container
    readonly property color heroFg: masterMuted ? Colors.on_error_container
        : masterOverdrive ? Colors.on_tertiary_container : Colors.on_primary_container
    readonly property color heroSubFg: Qt.alpha(heroFg, 0.8)
    readonly property color heroAccent: masterMuted ? Colors.error
        : masterOverdrive ? Colors.tertiary : Colors.primary
    readonly property color textOnHeroAccent: masterMuted ? Colors.on_error
        : masterOverdrive ? Colors.on_tertiary : Colors.on_primary
    readonly property color heroTrack: Qt.alpha(heroFg, 0.18)

    // hide streams whose app / binary / node name contains any of these (case-insensitive)
    property var blacklist: ["virtual source", "speech-dispatcher"]
    property var iconOverrides: ({
        "zalocall.exe": "../assets/zalo.svg",
        "spotify": "../assets/spotify-color-svgrepo-com.svg",
        "wine-preloader": "../assets/wine.svg"
    })

    function props(n) {
        return n && n.properties ? n.properties : ({});
    }
    function isBlacklisted(n) {
        if (!n)
            return true;
        const p = props(n);
        const hay = [p["application.name"], p["application.process.binary"], n.name, n.nickname, n.description].filter(s => s).join("|").toLowerCase();
        return blacklist.some(b => hay.includes(b));
    }
    function appName(n) {
        if (!n)
            return "";
        return props(n)["application.name"] || n.nickname || n.description || n.name || "Unknown";
    }
    function appIcon(n) {
        if (!n)
            return "";
        const p = props(n);
        for (const k of [p["application.name"], p["application.process.binary"], n.name].filter(s => s).map(s => s.toLowerCase()))
            if (iconOverrides[k])
                return iconOverrides[k];
        return Quickshell.iconPath(p["application.icon-name"] || p["application.process.binary"] || "", "audio-x-generic");
    }

    // playback streams, from what the registry already knows. Binding a node fills in its properties, so a
    // list that reads them would change under the tracker mid-bind and unbind the node inside its own
    // first info callback (a crash while a recorder's capture stream was around)
    readonly property var outStreams: Pipewire.nodes.values.filter(n => n && n.type === PwNodeType.AudioOutStream)
    // shown only once bound (ready), so rows never appear half-filled (wrong name/icon, 0%) and then correct themselves
    readonly property var streams: outStreams.filter(n => n.ready && !isBlacklisted(n))

    // streams stay bound even while closed, so the first open already has their properties and volumes
    PwObjectTracker { objects: [win.sink] }
    PwObjectTracker { objects: win.outStreams }

    IpcHandler {
        target: "volumePopup"
        function toggle(): void { win.toggle(); }
    }

    // ---- master output hero card ----
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: masterCol.implicitHeight + 28
        radius: Motion.shapeLargeIncreased
        color: win.heroBg
        Behavior on color { ColorFade {} }

        Appear { shown: win.isOpen; frameSpring: true }

        ColumnLayout {
            id: masterCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                // interactive ShapeBadge mute toggle
                Item {
                    id: muteWell
                    Layout.preferredWidth: 52
                    Layout.preferredHeight: 52
                    readonly property bool hovered: muteMouse.containsMouse

                    ShapeBadge {
                        anchors.fill: parent
                        shapeRest: "cookie4"
                        shapeActive: win.masterMuted ? "boom" : "sunny"
                        calmRest: false
                        ownHover: false
                        hovered: muteWell.hovered
                        active: win.masterMuted || win.masterOverdrive
                        spinning: win.masterOverdrive && win.isOpen
                        spinSpeed: 24
                        badgeScale: muteMouse.pressed ? 0.9 : muteWell.hovered ? 1.05 : 1.0
                        color: win.heroAccent
                        Behavior on color { ColorFade {} }
                        Icon {
                            anchors.centerIn: parent
                            size: 24
                            name: win.masterMuted ? "volume_off" : win.masterVol <= 0 ? "volume_mute" : win.masterVol < 0.5 ? "volume_down" : "volume_up"
                            color: win.textOnHeroAccent
                        }
                    }
                    MouseArea {
                        id: muteMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (win.masterAudio) {
                            const nextMuted = !win.masterAudio.muted;
                            UiCues.play(nextMuted ? "toggle_off" : "toggle_on");
                            win.masterAudio.muted = nextMuted;
                        }
                    }
                    Tooltip { text: win.masterMuted ? "Unmute output" : "Mute output" }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        StyledText {
                            role: "titleLarge"
                            emphasized: true
                            preset: "editorial"
                            color: win.heroFg
                            text: "Sound"
                        }
                        Rectangle {
                            visible: win.boostEnabled
                            implicitHeight: 22
                            implicitWidth: boostLabel.implicitWidth + 14
                            radius: height / 2
                            color: win.heroAccent
                            Behavior on color { ColorFade {} }
                            StyledText {
                                id: boostLabel
                                anchors.centerIn: parent
                                role: "labelSmall"
                                emphasized: true
                                preset: "badge"
                                color: win.textOnHeroAccent
                                text: "150% boost"
                            }
                        }
                    }
                    SwapText {
                        Layout.fillWidth: true
                        role: "bodySmall"
                        color: win.heroSubFg
                        elide: Text.ElideRight
                        value: win.sink ? (win.sink.description || win.sink.name || "") : "No output device"
                    }
                }

                // live volume readout
                Row {
                    spacing: 1
                    RollingDigits {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "headlineSmall"
                        preset: "clock"
                        color: win.heroFg
                        text: String(Math.round(win.masterVol * 100))
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: 2
                        role: "labelLarge"
                        emphasized: true
                        preset: "badge"
                        color: win.heroSubFg
                        text: "%"
                    }
                }
            }

            Slider {
                Layout.fillWidth: true
                size: "m"
                to: win.maxVolume
                stepSize: 0.05
                value: win.masterVol
                icon: win.masterMuted ? "volume_off" : win.masterVol <= 0 ? "volume_mute" : win.masterVol < 0.5 ? "volume_down" : "volume_up"
                activeColor: win.heroAccent
                inactiveColor: win.heroTrack
                iconColor: win.textOnHeroAccent
                inactiveIconColor: win.heroFg
                onMoved: v => {
                    if (win.masterAudio)
                        win.masterAudio.volume = v;
                }
            }
        }
    }

    // ---- per-app streams header ----
    Collapse {
        open: win.streams.length > 0
        frameSpring: true
        Layout.fillWidth: true
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            StyledText {
                Layout.leftMargin: 4
                role: "labelLarge"
                emphasized: true
                preset: "eyebrow"
                color: Colors.on_surface_variant
                text: "Apps"
            }
            Item { Layout.fillWidth: true }
            Rectangle {
                implicitHeight: 22
                implicitWidth: streamCountLabel.implicitWidth + 14
                radius: height / 2
                color: Colors.secondary_container
                StyledText {
                    id: streamCountLabel
                    anchors.centerIn: parent
                    role: "labelSmall"
                    emphasized: true
                    preset: "badge"
                    color: Colors.on_secondary_container
                    text: win.streams.length + (win.streams.length === 1 ? " stream" : " streams")
                }
            }
        }
    }

    // ---- per-app stream rows ----
    ColumnLayout {
        Layout.fillWidth: true
        visible: win.streams.length > 0
        spacing: 2

        Repeater {
            model: ScriptModel { values: win.streams }
            delegate: SegmentedItem {
                id: item
                required property PwNode modelData
                required property int index
                readonly property var audio: modelData ? modelData.audio : null
                readonly property real vol: audio ? audio.volume : 0
                readonly property bool muted: !!audio && audio.muted
                readonly property bool over: !muted && vol > 1.005

                first: index === 0
                last: index === win.streams.length - 1
                hovered: rowHover.hovered
                Layout.fillWidth: true
                implicitHeight: itemRow.implicitHeight + 14
                Appear { shown: win.isOpen; delay: 40 + item.index * 36; frameSpring: true }
                HoverHandler { id: rowHover }

                RowLayout {
                    id: itemRow
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 14
                    spacing: 12

                    // 44px tactile mute well
                    Clickable {
                        implicitWidth: 44
                        implicitHeight: 44
                        restRadius: item.muted ? height / 2 : Motion.shapeLarge
                        pressedRadius: Motion.shapeSmall
                        color: item.muted ? Colors.error_container : Colors.surface_container_highest
                        contentColor: item.muted ? Colors.on_error_container : Colors.on_surface
                        onClicked: if (item.audio) {
                            const nextMuted = !item.audio.muted;
                            UiCues.play(nextMuted ? "toggle_off" : "toggle_on");
                            item.audio.muted = nextMuted;
                        }

                        Image {
                            anchors.centerIn: parent
                            width: 26
                            height: 26
                            sourceSize: Qt.size(26, 26)
                            source: win.appIcon(item.modelData)
                            opacity: item.muted ? 0 : 1
                            Behavior on opacity { Fade {} }
                        }
                        Icon {
                            anchors.centerIn: parent
                            size: 20
                            name: "volume_off"
                            color: Colors.on_error_container
                            opacity: item.muted ? 1 : 0
                            Behavior on opacity { Fade {} }
                        }
                        Tooltip { text: item.muted ? "Unmute " + win.appName(item.modelData) : "Mute " + win.appName(item.modelData) }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            StyledText {
                                Layout.fillWidth: true
                                role: "titleSmall"
                                emphasized: true
                                elide: Text.ElideRight
                                text: win.appName(item.modelData)
                            }
                            Rectangle {
                                implicitHeight: 22
                                implicitWidth: appPctRow.implicitWidth + 14
                                radius: height / 2
                                color: item.muted ? Colors.error_container
                                    : item.over ? Colors.tertiary_container : Colors.surface_container_highest
                                Behavior on color { ColorFade {} }
                                Row {
                                    id: appPctRow
                                    anchors.centerIn: parent
                                    RollingDigits {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelSmall"
                                        preset: "clock"
                                        color: item.muted ? Colors.on_error_container
                                            : item.over ? Colors.on_tertiary_container : Colors.on_surface_variant
                                        text: String(Math.round(item.vol * 100))
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelSmall"
                                        emphasized: true
                                        color: item.muted ? Colors.on_error_container
                                            : item.over ? Colors.on_tertiary_container : Colors.on_surface_variant
                                        text: "%"
                                    }
                                }
                            }
                        }
                        Slider {
                            Layout.fillWidth: true
                            size: "xs"
                            to: win.maxVolume
                            stepSize: 0.05
                            value: item.vol
                            activeColor: item.muted ? Colors.outline : item.over ? Colors.tertiary : Colors.primary
                            onMoved: v => {
                                if (item.audio)
                                    item.audio.volume = v;
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- quiet empty state ----
    Collapse {
        open: win.streams.length === 0
        frameSpring: true
        Layout.fillWidth: true
        Rectangle {
            implicitHeight: 52
            radius: Motion.shapeLargeIncreased
            color: Colors.surface
            Row {
                anchors.centerIn: parent
                spacing: 8
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 18
                    name: "volume_mute"
                    color: Colors.on_surface_variant
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    color: Colors.on_surface_variant
                    text: "No active app streams"
                }
            }
        }
    }
}
