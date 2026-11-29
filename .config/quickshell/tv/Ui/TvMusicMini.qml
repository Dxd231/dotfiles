import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The song card in the corner (R5): while Spotify plays and nothing of the Music tab shows it (TvState.musicMini),
// a small card sits bottom-right like the video mini player (G4), on surface_container_high, shapeLarge, level 2:
// the cover as a record (circle), title (Zen Maru when Japanese) and artist, and a thin wavy line of where the song
// is (stepped once a second). It is the top bar's last stop ("music"; focus 1.1, level 3): OK / click opens the
// now-playing page, Back / right click pauses it (and the card goes). It springs in from 0.9 and fades; like the
// video mini it slides off the right edge (a 56 px strip stays) while the keys focus a card under it.
Item {
    id: mm

    readonly property bool on: TvState.musicMini
    readonly property bool focused: on && TvState.zone === "tabs" && TvState.barItem === "music" && !TvState.page
    readonly property int w: 440
    readonly property int h: 112
    readonly property int margin: TvMetrics.miniMargin

    SpringValue {
        id: shown
        target: mm.on ? 1 : 0
        stiffness: 420
        ratio: 0.8
        epsilon: 0.002
    }
    SpringValue {
        id: grow
        target: mm.focused ? TvMetrics.focusScale : 1
        stiffness: 800
        ratio: 0.6
        epsilon: 0.0005
    }

    // a key-focused card under the corner: slide away (as TvPlayer's mini does)
    property bool _stash: false
    function _under() {
        const c = TvState.focusedCard;
        if (!c || !c.visible || TvState.pointerMode || TvState.zone === "tabs")
            return false;
        const r = c.mapToItem(mm, 0, 0, c.width, c.height);
        const x0 = width - margin - w, y0 = height - margin - h;
        return r.x < x0 + w && r.x + r.width > x0 && r.y < y0 + h && r.y + r.height > y0;
    }
    Timer {
        interval: 100
        repeat: true
        running: mm.on
        onTriggered: mm._stash = mm._under()
        onRunningChanged: if (!running) mm._stash = false
    }
    SpringValue {
        id: stash
        target: mm._stash ? 1 : 0
        stiffness: 380
        ratio: 0.85
        epsilon: 0.002
    }

    property real at: 0
    Timer {
        running: mm.on && TvState.shown
        triggeredOnStart: true
        interval: 1000
        repeat: true
        onTriggered: mm.at = TvMusic.songPos()
    }
    function _isJp(s) { return /[぀-ヿ一-鿿]/.test(s || ""); }

    Item {
        id: card
        x: mm.width - mm.margin - mm.w + stash.value * (mm.margin + mm.w - 56)
        y: mm.height - mm.margin - mm.h
        width: mm.w
        height: mm.h
        opacity: shown.value
        visible: opacity > 0.01
        scale: (0.9 + 0.1 * shown.value) * grow.value
        transformOrigin: Item.BottomRight

        Elevation {
            anchors.fill: parent
            level: mm.focused ? 3 : 2
            radius: Motion.shapeLarge
        }
        ClippingRectangle {
            anchors.fill: parent
            radius: Motion.shapeLarge
            color: Colors.surface_container_high

            Image {
                id: miniBlurSrc
                anchors.fill: parent
                visible: false
                source: TvMusic.hasTrack ? TvMusic.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 160
                smooth: true
            }
            MultiEffect {
                anchors.fill: parent
                source: miniBlurSrc
                blurEnabled: true
                blur: 1
                blurMax: 36
                autoPaddingEnabled: false
                saturation: 0.25
                opacity: miniBlurSrc.status === Image.Ready ? 0.34 : 0
                Behavior on opacity { Fade {} }
            }
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colors.surface_container_high, 0.72)
            }
            StateLayer {
                tint: Colors.on_surface
                focused: mm.focused
                hovered: miniMouse.containsMouse
                pressed: miniMouse.pressed
            }
        }
        TvShapeArt {
            id: art
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            width: 84
            height: 84
            source: TvMusic.hasTrack ? TvMusic.player.trackArtUrl : ""
            restShape: "circle"
            focusShape: "cookie9"
            active: mm.focused
            sourceSize: 176
        }
        Column {
            anchors.left: art.right
            anchors.leftMargin: 16
            anchors.right: parent.right
            anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            SwapText {
                width: parent.width
                role: "titleMedium"
                emphasized: true
                elide: Text.ElideRight
                jp: mm._isJp(value)
                value: TvMusic.hasTrack ? TvMusic.player.trackTitle : ""
            }
            SwapText {
                width: parent.width
                role: "bodyMedium"
                color: Colors.on_surface_variant
                elide: Text.ElideRight
                jp: mm._isJp(value)
                value: TvMusic.hasTrack ? TvMusic.player.trackArtist : ""
            }
            Item { width: 1; height: 6 }
            WavyProgress {
                width: parent.width
                height: 12
                thickness: 4
                amplitude: 1.6
                waving: TvMusic.playing && mm.on && TvState.shown
                value: TvMusic.hasTrack && TvMusic.player.length > 0 ? mm.at / TvMusic.player.length : 0
                activeColor: TvState.accent
                trackColor: TvState.tonal
            }
        }
        // the pointer: it never reaches the rows under the card
        MouseArea {
            id: miniMouse
            anchors.fill: parent
            enabled: mm.on
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton)
                    TvMusic.toggle();
                else
                    TvState.openMusicNow("lyrics");
            }
        }
    }
}
