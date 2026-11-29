import QtQuick
import QtQuick.Effects
import Quickshell.Io
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The full-bleed art behind everything. Wide art fills the screen; narrow art (a poster, a cover) fills it
// blurred and darkened, with the crisp poster standing on the right; so does wide art with `blur` (an AniList
// banner), its `poster` standing on the right; `soft` blurs wide art with no poster. With no art, the blurred wallpaper. A new
// picture loads into the hidden layer and cross-fades in over ~400 ms, settling 1.03 → 1 once. Two scrims keep
// the text on the left and the rows at the bottom readable; `compact` adds an even veil. `settle` is the open motion's 1.04 → 1.
Item {
    id: bd

    property url source
    property bool wide: true
    // wide art shown like narrow art: blurred, with `poster` (a separate picture) on the right
    property bool blur: false
    property url poster
    // wide art blurred and darkened over the whole screen, like the wallpaper (a YouTube channel's banner: its
    // lettering would fight the page's text)
    property bool soft: false
    // the crisp poster's shape (width / height): the card's, not the picture's (a square cover stays square)
    property real aspect: 2 / 3
    property real settle: 1
    // a new picture settles from this scale to 1 once (the Anime page's cut: 1.06)
    property real settleFrom: 1.03
    // a row below the hero has the focus: the hero folded to its title, so the art steps back further
    property bool compact: false
    // the focus is down in rows that aren't about the hero (the Anime library): wide art blurs and darkens too, so
    // it only sets the mood; it sharpens again when the focus goes back up
    property bool deep: false
    SpringValue {
        id: blurK
        target: bd.deep ? 1 : 0
        stiffness: 180
        ratio: 1
        epsilon: 0.002
    }
    SpringValue {
        id: deepK
        target: bd.compact ? 1 : 0
        stiffness: 180
        ratio: 1
        epsilon: 0.002
    }

    // the wallpaper (the no-art look)
    FileView {
        id: wallFile
        path: Paths.state + "/current-wallpaper"
        watchChanges: true
        onFileChanged: reload()
    }
    readonly property string wallpaper: (wallFile.text() || "").trim()

    readonly property url _want: source.toString() !== "" ? source : (wallpaper !== "" ? "file://" + wallpaper : "")
    readonly property bool _wantWide: source.toString() !== "" ? wide && !(blur && poster.toString() !== "") : true
    readonly property url _wantPoster: source.toString() !== "" && wide && blur && poster.toString() !== "" ? poster : source
    readonly property bool _wantBlur: source.toString() === "" || soft

    Rectangle {
        anchors.fill: parent
        color: Colors.surface
        Behavior on color { ColorFade {} }
    }

    // two layers take turns: `front` is the one showing
    property int front: 0
    function _holds(lay) {
        return lay.src.toString() === _want.toString() && lay.blurAll === _wantBlur && lay.wideArt === _wantWide && lay.aspect === aspect
                && lay.posterSrc.toString() === _wantPoster.toString();
    }
    // a picture asked for while the other layer was still fading out: it loads once that layer has gone
    property bool _waiting: false
    function _load() {
        _waiting = false;
        const cur = front === 0 ? a : b;
        if (_holds(cur))
            return;
        const next = front === 0 ? b : a;
        // Still fading out (focus moving card to card faster than the cross-fade): swapping its picture blanked
        // it mid-fade, a dark flash through the layer fading in. Back to the picture it holds: fade back to it.
        if (next.visible) {
            if (_holds(next) && next.ready)
                _swap(true);
            else
                _waiting = true;
            return;
        }
        next.wideArt = _wantWide;
        next.posterSrc = _wantPoster;
        next.blurAll = _wantBlur;
        next.aspect = aspect;
        next.src = _want;
        if (next.ready || _want.toString() === "")
            _swap();
    }
    // (`back`: to the layer still fading out, which is on screen at its scale: no settle jump)
    function _swap(back) {
        front = front === 0 ? 1 : 0;
        const cur = front === 0 ? a : b;
        if (!back)
            cur.kick();
    }
    on_WantChanged: Qt.callLater(_load)
    on_WantWideChanged: Qt.callLater(_load)
    on_WantPosterChanged: Qt.callLater(_load)
    on_WantBlurChanged: Qt.callLater(_load)
    onAspectChanged: Qt.callLater(_load)
    Component.onCompleted: _load()

    component Layer: Item {
        id: lay

        property url src
        property url posterSrc
        property bool wideArt: true
        property bool blurAll: false
        property real aspect: 2 / 3
        property bool showing: false
        readonly property bool ready: src.toString() === "" || (wideArt && !blurAll ? sharp.status === Image.Ready : softArt.status === Image.Ready)
        onReadyChanged: if (ready && !showing && src.toString() === bd._want.toString()) bd._swap()
        onVisibleChanged: if (!visible && bd._waiting) bd._load()

        anchors.fill: parent
        opacity: showing ? 1 : 0
        visible: opacity > 0.001
        Behavior on opacity { NumberAnimation { duration: 400; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveDefaultEffects } }

        SpringValue {
            id: zoom
            stiffness: 120
            ratio: 1
            epsilon: 0.0005
        }
        function kick() {
            zoom.jump(bd.settleFrom);
            zoom.target = 1;
        }
        scale: zoom.value * bd.settle

        // wide art, sharp
        Image {
            id: sharp
            anchors.fill: parent
            source: lay.wideArt && !lay.blurAll ? lay.src : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize: Qt.size(1920, 1080)
            visible: status === Image.Ready
        }
        // deep: a blurred, darker copy of the wide art fades in over it (decoded small; loaded only while wanted)
        Image {
            id: deepArt
            anchors.fill: parent
            source: lay.wideArt && !lay.blurAll && (bd.deep || blurK.value > 0.002) ? lay.src : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize: Qt.size(480, 270)
            opacity: status === Image.Ready ? blurK.value : 0
            visible: opacity > 0.002
            layer.enabled: visible
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1
                blurMax: 48
                brightness: -0.24
                saturation: -0.2
            }
        }
        // narrow art (or the wallpaper): blurred and darkened over the whole screen
        Image {
            id: softArt
            anchors.fill: parent
            source: !lay.wideArt || lay.blurAll ? lay.src : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize: Qt.size(480, 270)
            visible: status === Image.Ready
            layer.enabled: visible
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1
                blurMax: 48
                brightness: -0.18
                saturation: 0.1
            }
        }
        // the crisp poster on the right
        Item {
            visible: !lay.wideArt && !lay.blurAll && softArt.status === Image.Ready
            x: TvMetrics.posterRight - width
            y: TvMetrics.posterTop
            height: TvMetrics.posterH
            width: Math.round(height * lay.aspect)

            // subtle ambient accent halo behind the cover
            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 40
                height: parent.height + 40
                radius: Motion.shapeExtraLarge + 20
                color: Qt.alpha(TvState.accent, 0.14)
                Behavior on color { ColorFade {} }
            }
            // sleek tonal bezel framing the cover
            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 8
                height: parent.height + 8
                radius: Motion.shapeExtraLarge + 4
                color: Qt.alpha(Colors.surface_container_lowest, 0.78)
                Behavior on color { ColorFade {} }
            }
            Elevation {
                anchors.fill: parent
                level: 3
                radius: Motion.shapeExtraLarge
            }
            ClippingRectangle {
                anchors.fill: parent
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high
                Image {
                    id: poster
                    anchors.fill: parent
                    source: !lay.wideArt ? lay.posterSrc : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.height: TvMetrics.posterH
                }
            }
        }
    }

    Layer { id: a; showing: bd.front === 0 }
    Layer { id: b; showing: bd.front === 1 }

    // solid M3E tonal scrim over backdrop artwork
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colors.surface, 0.52)
    }
    // compact + Theater mode extra cinema dim (S4)
    Rectangle {
        anchors.fill: parent
        color: Colors.surface
        opacity: Math.min(0.82, 0.45 * deepK.value + TvState.cinemaDim)
        Behavior on opacity { Fade {} }
        visible: opacity > 0.002
    }
}
