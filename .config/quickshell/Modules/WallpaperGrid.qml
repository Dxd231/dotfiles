pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import qs
import qs.Components

// Every wallpaper at once: the tiles are sized so the whole list fits on screen with no scrolling.
// Arrows move, Enter or a click jumps the carousel to that one, G or Esc closes it.
Item {
    id: g

    required property var sw
    required property var model
    property bool open: false
    property real topInset: 190
    property real sideInset: 80
    property real bottomInset: 56

    readonly property alias view: view
    property real t: open ? 1 : 0
    Behavior on t {
        NumberAnimation {
            duration: g.open ? Motion.expressiveDefaultSpatialDuration : Motion.short4
            easing.type: Easing.BezierSpline
            easing.bezierCurve: g.open ? Motion.expressiveDefaultSpatial : Motion.emphasizedAccelerate
        }
    }
    opacity: Math.min(1, t)
    visible: t > 0.001

    // the column count that gives the biggest 16:9 tiles for this many of them in this much room
    readonly property int n: model.count
    readonly property real availW: width - sideInset * 2
    readonly property real availH: height - topInset - bottomInset
    readonly property var lay: {
        let best = { "cols": 1, "w": 0 };
        for (let c = 1; c <= Math.max(1, n); c++) {
            const rows = Math.ceil(n / c);
            const w = Math.min(availW / c, availH / rows * 16 / 9);
            if (w > best.w)
                best = { "cols": c, "w": w };
        }
        return best;
    }
    readonly property real cellW: Math.floor(lay.w)
    readonly property real cellH: Math.floor(lay.w * 9 / 16)

    function pick(i) {
        g.sw.gridOpen = false;
        g.sw.focusIndex(i, true);
    }

    // empty space around the tiles: close the grid, not the whole picker
    MouseArea {
        anchors.fill: parent
        enabled: g.open
        onClicked: g.sw.gridOpen = false
    }

    // the wheel moves the selection, one tile per notch
    Timer { id: wheelReset; interval: Motion.short3; onTriggered: wheelH.accum = 0 }
    WheelHandler {
        id: wheelH
        enabled: g.open
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property int accum: 0
        onWheel: event => {
            const d = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
            if (d === 0)
                return;
            accum += d;
            wheelReset.restart();
            if (Math.abs(accum) >= 60) {
                view.currentIndex = Math.max(0, Math.min(g.n - 1, view.currentIndex + (accum > 0 ? -1 : 1)));
                accum = 0;
            }
        }
    }

    GridView {
        id: view
        anchors.horizontalCenter: parent.horizontalCenter
        y: g.topInset + (g.availH - height) / 2
        width: g.lay.cols * g.cellW
        height: Math.ceil(g.n / g.lay.cols) * g.cellH
        cellWidth: g.cellW
        cellHeight: g.cellH
        model: g.model
        interactive: false
        keyNavigationEnabled: true
        highlightFollowsCurrentItem: false
        // open on the card that is in the middle of the carousel
        Connections {
            target: g
            function onOpenChanged() {
                if (g.open) {
                    view.currentIndex = Math.max(0, g.sw.currentIndex);
                    view.forceActiveFocus();
                }
            }
        }

        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Return:
            case Qt.Key_Enter:
                g.pick(view.currentIndex);
                break;
            case Qt.Key_F:
                if (!event.isAutoRepeat && !g.sw.online) {
                    const fp = g.model.get(view.currentIndex).path;
                    if (fp !== "")
                        g.sw.toggleFavorite(fp);
                }
                break;
            case Qt.Key_Delete:
                if (!event.isAutoRepeat) {
                    g.sw.focusIndex(view.currentIndex, true);
                    g.sw.deleteSelected();
                }
                break;
            case Qt.Key_Tab:
                if (!event.isAutoRepeat) {
                    g.sw.gridOpen = false;
                    g.sw.setOnline(!g.sw._modeTarget);
                }
                break;
            case Qt.Key_G:
            case Qt.Key_Escape:
                g.sw.gridOpen = false;
                break;
            default:
                return;
            }
            event.accepted = true;
        }

        delegate: Item {
            id: tile
            required property int index
            required property string path
            required property bool isFetch
            required property bool isOnline
            required property string thumb
            required property string hires

            width: g.cellW
            height: g.cellH

            readonly property bool sel: GridView.isCurrentItem
            readonly property bool armed: path !== "" && g.sw.armedPath === path
            property real shake: 0
            onArmedChanged: if (armed) shakeAnim.restart()
            SequentialAnimation {
                id: shakeAnim
                NumberAnimation { target: tile; property: "shake"; to: 3; duration: Motion.short1; easing.type: Easing.InOutQuad }
                NumberAnimation { target: tile; property: "shake"; to: -3; duration: Motion.short2; easing.type: Easing.InOutQuad }
                NumberAnimation { target: tile; property: "shake"; to: 2; duration: Motion.short2; easing.type: Easing.InOutQuad }
                NumberAnimation { target: tile; property: "shake"; to: 0; duration: Motion.short1; easing.type: Easing.InOutQuad }
            }
            readonly property bool cur: g.sw.samePath(path, g.sw.currentWallpaper)
            readonly property bool fav: path !== "" && g.sw.favorites.indexOf(path.split("/").pop()) >= 0
            readonly property string src: isFetch ? g.sw.previewThumbUrl : isOnline ? thumb : g.sw.localSrc(path)

            Item {
                id: body
                anchors.fill: parent
                // tiles come in one after another (capped, so a long list doesn't take all night)
                Appear { shown: g.open; delay: Math.min(tile.index * Motion.short1 / 2, Motion.medium4) }

                ClippingRectangle {
                    id: tileClip
                    anchors.fill: parent
                    anchors.margins: 6
                    radius: tile.sel ? Motion.shapeExtraLarge : Motion.shapeLarge
                    Behavior on radius { Spring {} }
                    scale: tile.sel ? 1.05 : 1
                    rotation: tile.shake
                    Behavior on scale { Spring {} }
                    color: Colors.surface_container_high

                    Image {
                        anchors.fill: parent
                        visible: tile.src !== "file://" && tile.src !== ""
                        source: tile.src
                        sourceSize: Qt.size(Math.round(g.cellW * 1.25), Math.round(g.cellH * 1.25))
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "slow" } }
                    }
                    // sharper picture over the small preview once the grid is open
                    Image {
                        anchors.fill: parent
                        readonly property bool wanted: tile.isOnline && g.t > 0.95 && tile.hires !== "" && tile.hires !== tile.thumb
                        visible: wanted || opacity > 0
                        source: wanted ? tile.hires : ""
                        sourceSize: Qt.size(Math.round(g.cellW * 1.25), Math.round(g.cellH * 1.25))
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        opacity: wanted && status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "slow" } }
                    }
                    // the random slot before it has a preview
                    Icon {
                        anchors.centerIn: parent
                        name: "public"
                        size: 28
                        color: Colors.on_surface_variant
                        opacity: tile.isFetch && g.sw.previewThumbUrl === "" ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }

                    StateLayer {
                        hovered: tileMa.containsMouse
                        pressed: tileMa.pressed
                        tint: Colors.on_surface
                        radius: tileClip.radius
                    }

                    // the active wallpaper and the starred ones
                    ShapeBadge {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 8
                        width: 28
                        height: 28
                        shapeRest: "cookie9"
                        spinning: tile.cur
                        color: Colors.primary
                        opacity: tile.cur ? 1 : 0
                        scale: tile.cur ? 1 : 0.4
                        Behavior on opacity { Fade {} }
                        Behavior on scale { Spring {} }
                        Icon { anchors.centerIn: parent; name: "check"; size: 16; color: Colors.on_primary }
                    }
                    ShapeBadge {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 8
                        width: 28
                        height: 28
                        color: Colors.tertiary_container
                        opacity: tile.fav ? 1 : 0
                        scale: tile.fav ? 1 : 0.4
                        Behavior on opacity { Fade {} }
                        Behavior on scale { Spring {} }
                        Icon { anchors.centerIn: parent; name: "star"; filled: true; size: 16; color: Colors.on_tertiary_container }
                    }
                }
            }

            MouseArea {
                id: tileMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                // only a real pointer move selects, so a pointer resting where the grid opens doesn't
                onPositionChanged: if (view.currentIndex !== tile.index) view.currentIndex = tile.index
                onClicked: g.pick(tile.index)
            }
        }
    }
}
