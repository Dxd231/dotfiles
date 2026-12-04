pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Vinyl Seal Curtain opening screen for the unified Music Client.
// Plays a crisp 100 Hz M3E morphing seal with a centered music_note icon on open:
//   - Warm open : quick 340 ms entrance flourish, then reveals the 3-pane workspace
//   - Cold open : holds cleanly while Spotify / YT Music home shelves arrive (capped at 1600 ms)
//   - Skip      : clicking anywhere or pressing a non-Escape key dismisses immediately
// Zero gradients, zero pulsing rings, zero decorative status pills; all animations CPU-gated on visible.
Item {
    id: splash

    required property var pal
    property bool active: false
    property bool ready: true
    property bool holdForShot: false

    // True while the curtain is actively holding (before exit begins)
    property bool showing: false
    // 0 while covered, springs 0 -> 1 as the curtain dissolves so MusicView can rise underneath
    readonly property real revealProgress: (!visible || (!showing && exitT.value >= 0.99)) ? 1 : (showing ? 0 : exitT.value)

    property bool _hasOpenedOnce: false
    property bool _minDone: false
    property bool _capDone: false
    property bool _skipped: false

    readonly property bool _wantHide: !holdForShot && (!active || _skipped || _capDone || (_minDone && ready))

    visible: showing || exitT.value < 0.995

    // Entrance spring (0 -> 1)
    SpringValue {
        id: enterT
        stiffness: 300
        ratio: 0.78
        epsilon: 0.002
    }

    // Exit spring (0 -> 1)
    SpringValue {
        id: exitT
        stiffness: 340
        ratio: 0.92
        epsilon: 0.002
    }

    // Seal morph spring (0 -> 1 per shape step)
    SpringValue {
        id: morphT
        stiffness: 210
        ratio: 0.74
        epsilon: 0.002
    }

    function start(): void {
        _skipped = false;
        _minDone = false;
        _capDone = false;
        showing = true;
        exitT.jump(0);
        enterT.jump(0);
        enterT.target = 1;

        // Reset shape cycle to a fresh signature start
        _shapeIdx = 0;
        sealShape.fromShape = "clover4";
        sealShape.shape = "cookie9";
        morphT.jump(0);
        morphT.target = 1;

        minTimer.interval = _hasOpenedOnce ? 340 : 520;
        minTimer.restart();
        capTimer.restart();
        _hasOpenedOnce = true;
    }

    function skip(): void {
        if (!showing)
            return;
        _skipped = true;
        _beginExit();
    }

    function _beginExit(): void {
        if (!showing)
            return;
        showing = false;
        minTimer.stop();
        capTimer.stop();
        exitT.target = 1;
    }

    Component.onCompleted: {
        exitT.jump(1);
        enterT.jump(0);
        morphT.jump(1);
        if (active || holdForShot)
            start();
    }

    onActiveChanged: {
        if (active) {
            start();
        } else {
            minTimer.stop();
            capTimer.stop();
            showing = false;
            exitT.jump(1);
        }
    }

    on_WantHideChanged: {
        if (_wantHide && showing)
            _beginExit();
    }

    Timer {
        id: minTimer
        repeat: false
        onTriggered: splash._minDone = true
    }

    Timer {
        id: capTimer
        interval: 1600
        repeat: false
        onTriggered: splash._capDone = true
    }

    readonly property var _shapeSeq: ["cookie9", "softBurst", "sunny", "clover4", "flower"]
    property int _shapeIdx: 0

    Timer {
        id: morphTimer
        interval: 620
        repeat: true
        running: splash.visible && splash.showing
        onTriggered: {
            sealShape.fromShape = sealShape.shape;
            splash._shapeIdx = (splash._shapeIdx + 1) % splash._shapeSeq.length;
            sealShape.shape = splash._shapeSeq[splash._shapeIdx];
            morphT.jump(0);
            morphT.target = 1;
        }
    }

    // Swallows pointer events while up; clicking anywhere skips immediately
    MouseArea {
        anchors.fill: parent
        enabled: splash.showing
        cursorShape: Qt.PointingHandCursor
        onClicked: splash.skip()
    }

    // Flat tonal canvas (zero gradients)
    Rectangle {
        anchors.fill: parent
        color: splash.pal.surface
        opacity: Math.max(0, 1 - Math.max(0, (exitT.value - 0.12) / 0.88))
    }

    // Center hero stack: morphing seal + music_note + editorial headline
    Item {
        id: hero
        anchors.centerIn: parent
        width: Math.min(parent.width - 128, 880)
        height: mark.height + 28 + titleText.implicitHeight
            + (subTitle.visible ? 12 + subTitle.implicitHeight : 0)
            + (subArtist.visible ? 4 + subArtist.implicitHeight : 0)
        opacity: Math.min(1, enterT.value * 1.4) * Math.max(0, 1 - exitT.value * 1.35)

        readonly property var tr: Music.hasTrack ? Music.currentTrack : null

        Item {
            id: mark
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            width: 240
            height: 240
            scale: (0.58 + 0.42 * enterT.value) * (1 + 0.12 * exitT.value)
            rotation: -24 * (1 - enterT.value)

            MorphShape {
                id: sealShape
                anchors.fill: parent
                color: splash.pal.primary_container
                fromShape: "clover4"
                shape: "cookie9"
                morph: morphT.value
            }

            Icon {
                anchors.centerIn: parent
                name: "music_note"
                size: 108
                color: splash.pal.on_primary_container
                kick: false
            }
        }

        StyledText {
            id: titleText
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: mark.bottom
            anchors.topMargin: 28 + 18 * (1 - enterT.value)
            text: "Music"
            role: "displayLarge"
            preset: "hero"
            emphasized: true
            color: splash.pal.on_surface
        }

        StyledText {
            id: subTitle
            readonly property string cueText: {
                if (hero.tr && hero.tr.title)
                    return hero.tr.title;
                if (!splash.ready)
                    return "Tuning in…";
                return "";
            }
            visible: cueText.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: titleText.bottom
            anchors.topMargin: 12 + 10 * (1 - enterT.value)
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: cueText
            role: "titleMedium"
            jp: hero.tr !== null
            color: splash.pal.on_surface_variant
        }

        StyledText {
            id: subArtist
            readonly property string artText: (hero.tr && hero.tr.artist) ? hero.tr.artist : ""
            visible: subTitle.visible && artText.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: subTitle.bottom
            anchors.topMargin: 4 + 6 * (1 - enterT.value)
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            maximumLineCount: 1
            elide: Text.ElideRight
            text: artText
            role: "bodyMedium"
            jp: true
            color: splash.pal.on_surface_variant
            opacity: 0.78
        }
    }
}
