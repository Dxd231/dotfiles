pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Floating Synced Lyric Pill (M3 Expressive Two-Tier Cinema Stage):
// Off by default (toggled via MprisPopupView or `qs ipc call lyrics toggle`).
// Anchored top-center directly beneath the TopBar, MediaPalette-tinted, strictly click-through (`mask: Region {}`),
// hover-ghost transparency, rotating cookie9/clover4 ShapeBadge with music_note + beat-pop kick on line changes,
// dual-slot 100 Hz SpringValue stage-slide current line, dimmed upcoming line preview,
// expressive corner morph (full pill ↔ shapeLargeIncreased on interludes), and live bottom-edge line progress.
PanelWindow {
    id: win

    readonly property bool inGap: !!Lyrics.activeLine && !!Lyrics.activeLine.gap
    readonly property bool hasContent: Lyrics.activeText !== "" || inGap
    readonly property bool hasSubLine: Lyrics.nextText !== ""
    readonly property bool active: Lyrics.pillEnabled
        && Lyrics.hasLyrics
        && Lyrics.synced
        && Lyrics.isPlaying
        && !Tv.gameWs
        && !Spotify.open
        && hasContent

    WlrLayershell.namespace: "quickshell:lyric_pill"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true }
    // TopBar ends at 8 + 46 = 54 px; 66 px pill centered inside 96 px window (+15 px),
    // so margins.top = 48 puts the pill top at 63 px (9 px breathing room below TopBar).
    margins.top: 48
    implicitWidth: 740
    implicitHeight: 96
    color: "transparent"
    visible: active || openS.value > 0.01
    // Strictly click-through: never blocks windows or interactions underneath
    mask: Region {}

    // ---- 100 Hz Springs ----
    // Ghost-transparency on pointer hover (keeps mask: Region {} strictly click-through)
    property bool pointerNear: false
    onActiveChanged: if (!active) pointerNear = false

    SpringValue {
        id: ghostS
        target: win.pointerNear ? 0.14 : 1.0
        stiffness: 380
        ratio: 0.92
        epsilon: 0.004
    }

    Timer {
        id: cursorPoll
        interval: 90
        repeat: true
        running: win.visible && win.active
        onTriggered: if (!cursorProc.running) cursorProc.running = true
    }

    Process {
        id: cursorProc
        command: ["/usr/bin/hyprctl", "-j", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = JSON.parse(text);
                    const sx = win.screen ? win.screen.x : 0;
                    const sy = win.screen ? win.screen.y : 0;
                    const sw = win.screen ? win.screen.width : 1920;
                    const pad = 12;
                    const left = sx + (sw - pill.width) / 2 - pad;
                    const right = sx + (sw + pill.width) / 2 + pad;
                    const top = sy + win.margins.top + (win.height - pill.height) / 2 - pad;
                    const bottom = top + pill.height + pad * 2;
                    win.pointerNear = p.x >= left && p.x <= right && p.y >= top && p.y <= bottom;
                } catch (e) {}
            }
        }
    }

    SpringValue {
        id: openS
        target: win.active ? 1 : 0
        stiffness: win.active ? 420 : 840
        ratio: win.active ? 0.74 : 1.0
        epsilon: 0.002
    }

    readonly property real targetPillHeight: (win.hasSubLine || win.inGap) ? 66 : 54
    SpringValue {
        id: heightS
        target: win.targetPillHeight
        stiffness: 420
        ratio: 0.80
        epsilon: 0.4
    }

    // Expressive corner morph: full capsule on vocal lines ↔ shapeLargeIncreased (20 px) on instrumental interludes
    SpringValue {
        id: radiusS
        target: win.inGap ? Motion.shapeLargeIncreased : win.targetPillHeight / 2
        stiffness: 360
        ratio: 0.74
        epsilon: 0.25
    }

    // Dual-slot kinetic stage transition (0 → 1 on each new line)
    property int activeSlot: 0
    property string slot0Text: ""
    property string slot1Text: ""
    SpringValue {
        id: stageS
        target: 1
        stiffness: 460
        ratio: 0.74
        epsilon: 0.002
    }

    // Tactile medallion beat-pop on each new vocal line
    SpringValue {
        id: medallionKick
        target: 1.0
        stiffness: Motion.landingStiffness
        ratio: Motion.landingRatio
        epsilon: 0.002
    }

    // Smooth live line progress (snaps to 0 on line change so it never rewinds visibly)
    SpringValue {
        id: lineProgS
        target: win.inGap ? 0 : Lyrics.lineProgress
        stiffness: 260
        ratio: 1.0
        epsilon: 0.001
    }

    function _pushLine(txt) {
        if (!txt)
            return;
        if (!win.visible || (slot0Text === "" && slot1Text === "")) {
            slot0Text = txt;
            slot1Text = "";
            activeSlot = 0;
            stageS.jump(1);
            stageS.target = 1;
            return;
        }
        const nextSlot = activeSlot === 0 ? 1 : 0;
        if (nextSlot === 0)
            slot0Text = txt;
        else
            slot1Text = txt;
        activeSlot = nextSlot;
        stageS.jump(0);
        stageS.target = 1;
        medallionKick.jump(1.13);
        medallionKick.target = 1.0;
    }

    Component.onCompleted: {
        if (Lyrics.activeText)
            _pushLine(Lyrics.activeText);
    }

    Connections {
        target: Lyrics
        function onActiveTextChanged() {
            if (Lyrics.activeText !== "")
                win._pushLine(Lyrics.activeText);
        }
        function onActiveIndexChanged() {
            lineProgS.snap();
        }
    }

    // Hidden exact text measurers so the capsule width springs cleanly to content + padding
    StyledText {
        id: activeMeasure
        visible: false
        text: Lyrics.activeText
        role: "titleLarge"
        emphasized: true
        jp: true
        font.pixelSize: 20
        font.weight: Font.Bold
    }
    StyledText {
        id: nextMeasure
        visible: false
        text: Lyrics.nextText
        role: "bodySmall"
        jp: true
        font.pixelSize: 12
        font.weight: Font.Medium
    }

    readonly property real textBlockWidth: {
        if (win.inGap) {
            const topW = gapTopRow.implicitWidth;
            const subW = win.hasSubLine ? Math.min(540, nextMeasure.implicitWidth + 20) : 0;
            return Math.max(196, Math.min(560, Math.max(topW, subW)));
        }
        const curW = Math.min(560, activeMeasure.implicitWidth);
        const nxtW = win.hasSubLine ? Math.min(560, nextMeasure.implicitWidth) : 0;
        return Math.max(104, Math.max(curW, nxtW));
    }

    // Left pad (11) + medallion (44) + gap (14) = 69; right pad = 26 (keeps CJK glyphs well clear of pill curve)
    readonly property real targetPillWidth: Math.max(204, Math.min(700, 69 + textBlockWidth + 26))

    SpringValue {
        id: widthS
        target: win.targetPillWidth
        stiffness: 400
        ratio: 0.82
        epsilon: 0.5
    }

    // Grounded elevation shadow behind the springing cinema pill
    Elevation {
        anchors.fill: pill
        radius: pill.radius
        level: 3
        opacity: Math.max(0, Math.min(1, openS.value * 1.18)) * ghostS.value * ghostS.value
        scale: pill.scale
        transform: Translate { y: (1 - openS.value) * -16 }
    }

    Rectangle {
        id: pill
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        width: Math.round(widthS.value)
        height: Math.round(heightS.value)
        radius: Math.min(height / 2, radiusS.value)
        clip: true
        color: Qt.alpha(MediaPalette.accentContainer, 0.96)
        Behavior on color { ColorFade { speed: "slow" } }

        opacity: Math.max(0, Math.min(1, openS.value * 1.18)) * ghostS.value
        scale: 0.88 + 0.12 * openS.value
        transformOrigin: Item.Top
        transform: Translate { y: (1 - openS.value) * -16 }

        // ---- Rotating M3E Shape Badge (concentric left anchor) ----
        Item {
            id: medallionWrap
            readonly property int sizePx: win.targetPillHeight >= 60 ? 44 : 40
            x: Math.round((pill.height - sizePx) / 2)
            anchors.verticalCenter: parent.verticalCenter
            width: sizePx
            height: sizePx
            scale: medallionKick.value

            ShapeBadge {
                anchors.fill: parent
                calmRest: false
                shapeRest: "cookie9"
                shapeActive: "clover4"
                active: win.inGap
                spinning: win.visible && win.active && !win.inGap
                spinSpeed: 14
                color: MediaPalette.accent

                Icon {
                    anchors.centerIn: parent
                    name: "music_note"
                    size: 22
                    filled: true
                    color: MediaPalette.textOnAccent
                }
            }
        }

        // ---- Two-Tier Lyric Stage (vocal lines) ----
        Item {
            id: lyricStage
            visible: !win.inGap
            x: 69
            width: Math.max(0, pill.width - 69 - 22)
            height: win.hasSubLine ? 46 : 28
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -2
            clip: true

            // Top tier: dual-slot kinetic stage-slide current line
            Item {
                id: lineViewport
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 28
                clip: true

                StyledText {
                    id: slot0
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: win.activeSlot === 0
                        ? (1 - stageS.value) * 18
                        : -stageS.value * 16
                    height: 28
                    verticalAlignment: Text.AlignVCenter
                    text: win.slot0Text
                    color: MediaPalette.textOnAccentContainer
                    role: "titleLarge"
                    emphasized: true
                    jp: true
                    font.pixelSize: 20
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    opacity: win.activeSlot === 0
                        ? Math.max(0, Math.min(1, stageS.value * 1.35))
                        : Math.max(0, 1 - stageS.value * 1.55)
                    scale: win.activeSlot === 0
                        ? 0.94 + 0.06 * Math.min(1.05, stageS.value)
                        : 1.0 - 0.05 * Math.min(1, stageS.value)
                    transformOrigin: Item.Left
                }

                StyledText {
                    id: slot1
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: win.activeSlot === 1
                        ? (1 - stageS.value) * 18
                        : -stageS.value * 16
                    height: 28
                    verticalAlignment: Text.AlignVCenter
                    text: win.slot1Text
                    color: MediaPalette.textOnAccentContainer
                    role: "titleLarge"
                    emphasized: true
                    jp: true
                    font.pixelSize: 20
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    opacity: win.activeSlot === 1
                        ? Math.max(0, Math.min(1, stageS.value * 1.35))
                        : Math.max(0, 1 - stageS.value * 1.55)
                    scale: win.activeSlot === 1
                        ? 0.94 + 0.06 * Math.min(1.05, stageS.value)
                        : 1.0 - 0.05 * Math.min(1, stageS.value)
                    transformOrigin: Item.Left
                }
            }

            // Bottom tier: dimmed upcoming line tucked underneath
            SwapText {
                id: upcomingLine
                visible: win.hasSubLine
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 17
                verticalAlignment: Text.AlignVCenter
                value: Lyrics.nextText
                color: Qt.alpha(MediaPalette.textOnAccentContainer, 0.58)
                role: "bodySmall"
                jp: true
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
        }

        // ---- Instrumental Interlude Stage ----
        Item {
            id: gapStage
            visible: win.inGap
            x: 69
            width: Math.max(0, pill.width - 69 - 22)
            height: win.hasSubLine ? 44 : 24
            anchors.verticalCenter: parent.verticalCenter
            clip: true

            Row {
                id: gapTopRow
                anchors.top: parent.top
                spacing: 10
                height: 22

                WavyProgress {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 112
                    height: 12
                    thickness: 4.5
                    amplitude: 2.2
                    value: win.inGap ? Lyrics.gapProgress(Lyrics.activeLine) : 0
                    waving: win.visible && win.active && win.inGap
                    activeColor: MediaPalette.accent
                    trackColor: Qt.alpha(MediaPalette.textOnAccentContainer, 0.22)
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelSmall"
                    preset: "eyebrow"
                    color: Qt.alpha(MediaPalette.textOnAccentContainer, 0.84)
                    text: "INSTRUMENTAL"
                }
            }

            Row {
                id: gapNextRow
                visible: win.hasSubLine
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 18
                spacing: 4

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron_right"
                    size: 14
                    color: MediaPalette.accent
                }

                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - 18)
                    value: Lyrics.nextText
                    color: Qt.alpha(MediaPalette.textOnAccentContainer, 0.66)
                    role: "bodySmall"
                    jp: true
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
            }
        }

        // ---- Live Bottom-Edge Line-Progress Track (aligned cleanly under the lyric column) ----
        Rectangle {
            id: progressTrack
            visible: !win.inGap
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 5
            x: 69
            width: Math.max(24, pill.width - 69 - 26)
            height: 3
            radius: Motion.shapeFull
            color: Qt.alpha(MediaPalette.textOnAccentContainer, 0.16)
            clip: true

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.round(parent.width * Math.max(0, Math.min(1, lineProgS.value)))
                radius: Motion.shapeFull
                color: MediaPalette.accent
            }
        }
    }
}
