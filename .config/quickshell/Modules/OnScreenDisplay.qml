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

// Unified Kinetic OSD 2.0: one morphing M3E pill hosting Volume, Brightness/Gamma, and compact IME modes.
// Fixed-size PanelWindow (no per-frame layer-shell resize) with a centered spring-width surface + Region mask.
Scope {
    id: osd

    property var volumePopup: null
    property var controlCenter: null

    // Active OSD mode: "volume" | "gamma" | "ime"
    property string mode: "volume"
    property int gammaValue: controlCenter ? controlCenter.sunsetGamma : 100
    readonly property int minGamma: controlCenter ? controlCenter.minGamma : 20
    readonly property int maxGamma: controlCenter ? controlCenter.maxGamma : 100
    property string imeLabel: "English"
    property bool imeJp: false

    PwObjectTracker { objects: [Pipewire.defaultAudioSink] }
    readonly property var audio: Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.audio : null
    // the bar chip's boost ceiling (what the keys may raise the volume to)
    readonly property real ceiling: volumePopup ? volumePopup.maxVolume : 1
    // slider scale: 0-100%, or 0-150% with boost on or a level above 100% set elsewhere
    // (two fixed scales, so the slider doesn't rescale while it's being dragged)
    readonly property real maxVolume: ceiling > 1 || (audio && audio.volume > 1) ? 1.5 : 1
    readonly property real volume: audio ? Math.max(0, Math.min(maxVolume, audio.volume)) : 0
    readonly property bool muted: audio ? audio.muted : false
    // muted or turned all the way down: the badge shows both the same way
    readonly property bool silent: muted || volume <= 0

    property bool shown: false
    property bool ready: false // suppress the OSD for volume events fired during startup

    function show(newMode) {
        // TV mode shows its own volume HUD
        if (Tv.up)
            return;
        // fully hidden: it appears at the new mode's width (the IME pill sprang in from the volume pill's)
        const fromHidden = !shown && surface.opacity < 0.01;
        if (newMode)
            mode = newMode;
        if (fromHidden)
            widthS.snap();
        shown = true;
        hideTimer.restart();
    }
    function setVolume(v) {
        if (!audio)
            return;
        if (v > 0)
            audio.muted = false;
        // never raise past the ceiling, but don't snap down a level that's already above it
        audio.volume = Math.max(0, Math.min(maxVolume, v, Math.max(ceiling, audio.volume)));
    }
    function showGamma(value) {
        if (typeof value === "number" && !isNaN(value)) {
            const clamped = Math.max(minGamma, Math.min(maxGamma, Math.round(value)));
            gammaValue = clamped;
            if (controlCenter) {
                controlCenter.setSunsetGamma(clamped);
                controlCenter.flushGamma();
            }
        } else if (controlCenter) {
            gammaValue = controlCenter.sunsetGamma;
        }
        show("gamma");
    }
    function showIme(label, jp) {
        imeLabel = label || (jp ? "日本語" : "English");
        imeJp = !!jp;
        UiCues.play("tap");
        imeBadge.badgeScale = 1.14;
        imePulseBack.restart();
        show("ime");
    }

    Timer {
        id: hideTimer
        interval: 1800
        onTriggered: if (!panelHover.hovered && !slider.pressed && !gammaSlider.pressed) osd.shown = false
    }
    Timer {
        interval: 1200
        running: true
        onTriggered: osd.ready = true
    }

    Connections {
        target: osd.audio
        function onVolumeChanged() {
            if (!osd.ready)
                return;
            osd.show("volume");
            if (!osd.muted) {
                badge.badgeScale = 1.12;
                pulseBack.restart();
            }
        }
        function onMutedChanged() { if (osd.ready) osd.show("volume"); }
    }

    Connections {
        target: osd.controlCenter
        function onSunsetGammaChanged() {
            if (osd.controlCenter)
                osd.gammaValue = osd.controlCenter.sunsetGamma;
        }
    }

    IpcHandler {
        target: "osd"
        function volumeUp(): void { osd.setVolume(osd.volume + 0.05); osd.show("volume"); }
        function volumeDown(): void { osd.setVolume(osd.volume - 0.05); osd.show("volume"); }
        function mute(): void { if (osd.audio) osd.audio.muted = !osd.audio.muted; osd.show("volume"); }
        function show(): void { osd.show("volume"); }
        function gamma(value: int): void { osd.showGamma(value); }
        function showGamma(): void { osd.showGamma(); }
        function ime(label: string, jp: bool): void { osd.showIme(label, jp); }
        function state(): string {
            return JSON.stringify({
                shown: osd.shown,
                mode: osd.mode,
                volume: Math.round(osd.volume * 100),
                muted: osd.muted,
                gamma: osd.gammaValue,
                imeLabel: osd.imeLabel,
                imeJp: osd.imeJp
            });
        }
    }

    PanelWindow {
        WlrLayershell.namespace: "quickshell:osd"
        WlrLayershell.layer: WlrLayer.Overlay
        anchors.top: true
        exclusiveZone: 0
        visible: osd.shown || surface.opacity > 0
        // Fixed layer-shell window dimensions (never resize a visible layer-shell window per frame)
        implicitWidth: 500
        implicitHeight: 104
        color: "transparent"
        mask: Region { item: surface }

        Elevation {
            anchors.fill: surface
            radius: surface.radius
            level: 3
            opacity: surface.opacity
            scale: surface.scale
            transform: Translate { y: surface.rise }
        }

        Rectangle {
            id: surface
            readonly property real targetW: osd.mode === "ime"
                ? Math.min(340, Math.max(176, imeRow.implicitWidth + 32))
                : 468
            SpringValue {
                id: widthS
                target: surface.targetW
                stiffness: 420
                ratio: 0.80
            }
            width: Math.max(168, widthS.value)
            height: 72
            x: Math.round((parent.width - width) / 2)
            y: 8
            radius: Motion.shapeFull
            color: Colors.surface_container_highest
            clip: true
            transformOrigin: Item.Top
            opacity: osd.shown ? 1 : 0
            readonly property real rise: riseS.value
            SpringValue { id: popS; target: osd.shown ? 1 : 0.9; stiffness: 420; ratio: 0.78 }
            SpringValue { id: riseS; target: osd.shown ? 0 : -10; stiffness: 420; ratio: 0.82 }
            scale: popS.value
            transform: Translate { y: surface.rise }
            Behavior on opacity { Fade { speed: "default" } }

            HoverHandler {
                id: panelHover
                onHoveredChanged: if (!hovered) hideTimer.restart()
            }

            // ---- Mode 1: Volume ----
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 14
                spacing: 12
                opacity: osd.mode === "volume" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }

                // mute: the badge morphs to a calm squircle and shifts to error while muted
                Clickable {
                    id: muteButton
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 48
                    implicitHeight: 48
                    color: "transparent"
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    onClicked: {
                        if (osd.audio)
                            osd.audio.muted = !osd.audio.muted;
                    }
                    Tooltip {
                        text: osd.muted ? "Unmute" : "Mute"
                        below: true
                    }

                    ShapeBadge {
                        id: badge
                        anchors.fill: parent
                        shapeRest: osd.volume > 1 ? "sunny" : "cookie4"
                        shapeActive: "squircle"
                        active: osd.muted
                        color: osd.silent ? Colors.error : osd.volume > 1 ? Colors.tertiary : Colors.primary
                        Behavior on color { ColorFade {} }

                        // the shape turns like a knob with the level (half a turn per 100%), settling with overshoot
                        SpringValue {
                            id: knobS
                            target: osd.silent ? 0 : osd.volume * 180
                            stiffness: 380
                            ratio: 0.75
                        }
                        turn: knobS.value

                        // silent (muted or at 0): keeps turning gently on a 100 Hz spring, gated on visible + volume mode
                        SpringValue {
                            id: spinS
                            target: osd.shown && osd.mode === "volume" && osd.silent ? 90 : 0
                            stiffness: 180
                            ratio: 0.9
                        }
                        spinSpeed: Math.max(0, spinS.value)
                        spinning: osd.shown && osd.mode === "volume" && (osd.silent || spinS.value > 0.5)

                        Timer {
                            id: pulseBack
                            interval: 120
                            onTriggered: badge.badgeScale = 1
                        }

                        Icon {
                            anchors.centerIn: parent
                            size: 24
                            name: osd.muted ? "volume_off" : osd.volume <= 0 ? "volume_mute" : osd.volume < 0.5 ? "volume_down" : "volume_up"
                            color: osd.silent ? Colors.on_error : osd.volume > 1 ? Colors.on_tertiary : Colors.on_primary
                        }
                    }
                }

                Slider {
                    id: slider
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    size: "m"
                    to: osd.maxVolume
                    value: osd.muted ? 0 : osd.volume
                    activeColor: osd.muted ? Colors.outline : osd.volume > 1 ? Colors.tertiary : Colors.primary
                    onMoved: v => {
                        osd.setVolume(v);
                        osd.show("volume");
                    }
                    onPressedChanged: if (!pressed) hideTimer.restart()
                }

                // big percentage in a fixed slot; solid "Off" error pill pops in while muted
                Item {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: 74
                    Layout.preferredHeight: 34

                    Row {
                        anchors.centerIn: parent
                        spacing: 2
                        opacity: osd.muted ? 0 : 1
                        Behavior on opacity { Fade {} }

                        RollingDigits {
                            id: pct
                            role: "titleLarge"
                            preset: "clock"
                            color: osd.volume > 1 ? Colors.tertiary : Colors.on_surface
                            text: String(Math.round(osd.volume * 100))
                        }
                        StyledText {
                            y: pct.height - height - 3
                            role: "labelLarge"
                            preset: "badge"
                            color: Colors.on_surface_variant
                            text: "%"
                        }
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: offText.implicitWidth + 24
                        height: 30
                        radius: Motion.shapeFull
                        color: Colors.error
                        opacity: osd.muted ? 1 : 0
                        SpringValue { id: offS; target: osd.muted ? 1 : 0.78; stiffness: 520; ratio: 0.72 }
                        scale: offS.value
                        Behavior on opacity { Fade {} }

                        StyledText {
                            id: offText
                            anchors.centerIn: parent
                            role: "labelLarge"
                            emphasized: true
                            preset: "badge"
                            color: Colors.on_error
                            text: "Off"
                        }
                    }
                }

                IconButton {
                    Layout.alignment: Qt.AlignVCenter
                    icon: "tune"
                    onClicked: {
                        if (osd.volumePopup)
                            osd.volumePopup.show();
                        osd.shown = false;
                    }
                    Tooltip {
                        text: "Audio mixer"
                        below: true
                    }
                }
            }

            // ---- Mode 2: Brightness / Night Gamma ----
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 14
                spacing: 12
                opacity: osd.mode === "gamma" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }

                readonly property bool dim: osd.gammaValue < 60
                readonly property real norm: osd.maxGamma > osd.minGamma
                    ? (osd.gammaValue - osd.minGamma) / (osd.maxGamma - osd.minGamma)
                    : 1

                Clickable {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 48
                    implicitHeight: 48
                    color: "transparent"
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    onClicked: osd.showGamma(osd.gammaValue < 80 ? osd.maxGamma : 60)
                    Tooltip {
                        text: osd.gammaValue < 80 ? "Reset brightness" : "Dim screen"
                        below: true
                    }

                    ShapeBadge {
                        id: gammaBadge
                        anchors.fill: parent
                        calmRest: false
                        shapeRest: "sunny"
                        shapeActive: "clover4"
                        active: osd.gammaValue < 60
                        color: osd.gammaValue < 60 ? Colors.tertiary : Colors.primary
                        Behavior on color { ColorFade {} }

                        SpringValue {
                            id: gammaKnobS
                            target: (osd.maxGamma > osd.minGamma
                                ? (osd.gammaValue - osd.minGamma) / (osd.maxGamma - osd.minGamma)
                                : 1) * 180
                            stiffness: 380
                            ratio: 0.75
                        }
                        turn: gammaKnobS.value

                        Icon {
                            anchors.centerIn: parent
                            size: 24
                            filled: true
                            name: osd.gammaValue < 60 ? "bedtime" : "light_mode"
                            color: osd.gammaValue < 60 ? Colors.on_tertiary : Colors.on_primary
                        }
                    }
                }

                Slider {
                    id: gammaSlider
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    size: "m"
                    from: osd.minGamma
                    to: osd.maxGamma
                    value: osd.gammaValue
                    activeColor: osd.gammaValue < 60 ? Colors.tertiary : Colors.primary
                    onMoved: v => osd.showGamma(v)
                    onPressedChanged: if (!pressed) hideTimer.restart()
                }

                Item {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: 74
                    Layout.preferredHeight: 34

                    Row {
                        anchors.centerIn: parent
                        spacing: 2

                        RollingDigits {
                            id: gammaPct
                            role: "titleLarge"
                            preset: "clock"
                            color: osd.gammaValue < 60 ? Colors.tertiary : Colors.on_surface
                            text: String(osd.gammaValue)
                        }
                        StyledText {
                            y: gammaPct.height - height - 3
                            role: "labelLarge"
                            preset: "badge"
                            color: Colors.on_surface_variant
                            text: "%"
                        }
                    }
                }

                IconButton {
                    Layout.alignment: Qt.AlignVCenter
                    icon: "tune"
                    onClicked: {
                        if (osd.controlCenter && osd.controlCenter.toggle)
                            osd.controlCenter.toggle();
                        osd.shown = false;
                    }
                    Tooltip {
                        text: "Display controls"
                        below: true
                    }
                }
            }

            // ---- Mode 3: Compact IME Switch Pill ----
            Row {
                id: imeRow
                anchors.centerIn: parent
                spacing: 12
                opacity: osd.mode === "ime" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }

                ShapeBadge {
                    id: imeBadge
                    anchors.verticalCenter: parent.verticalCenter
                    width: 48
                    height: 48
                    calmRest: false
                    hovered: false
                    ownHover: false
                    shapeRest: "circle"
                    shapeActive: "cookie9"
                    active: osd.imeJp
                    color: osd.imeJp ? Colors.tertiary : Colors.primary
                    Behavior on color { ColorFade {} }

                    Timer {
                        id: imePulseBack
                        interval: 140
                        onTriggered: imeBadge.badgeScale = 1
                    }

                    StyledText {
                        anchors.centerIn: parent
                        role: "titleMedium"
                        emphasized: true
                        preset: "badge"
                        color: osd.imeJp ? Colors.on_tertiary : Colors.on_primary
                        text: osd.imeJp ? "あ" : "A"
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1

                    SwapText {
                        role: "titleMedium"
                        emphasized: true
                        color: Colors.on_surface
                        value: osd.imeLabel
                    }
                    StyledText {
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        text: osd.imeJp ? "日本語入力" : "Latin"
                    }
                }
            }
        }
    }
}
