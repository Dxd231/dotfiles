import QtQuick
import QtQuick.Shapes
import qs
import qs.Components

// Material Symbols Rounded glyph drawn as a vector path (see scripts/gen_icons.py).
// Recoloring is a plain fill change, so no offscreen layer or colorize shader is needed.
Item {
    id: icon

    property string name
    property real size: 24
    property color color: Colors.on_surface
    // M3: filled for selected/active, outlined for unselected toggle states.
    property bool filled: true
    // fast | default | slow, for the colour fade
    property string colorSpeed: "fast"
    // a new glyph pops in from small instead of swapping in place; off for callers that run their own kick
    property bool kick: true

    // at 20 px or less use the font's opsz-20 drawing: its strokes hold up at 1x instead of aliasing
    readonly property bool _small: size <= 20
    readonly property string _path: (_small ? (filled ? IconPaths.filledSmall[name] : IconPaths.outlinedSmall[name]) : "")
        || (filled ? IconPaths.filled[name] : IconPaths.outlined[name]) || ""

    implicitWidth: size
    implicitHeight: size

    property bool fadeColor: true
    Behavior on color { enabled: icon.fadeColor; ColorFade { speed: icon.colorSpeed } }

    property bool _ready: false
    property real _pop: 1
    Behavior on _pop { id: popBehavior; Spring { speed: "fast" } }
    Component.onCompleted: _ready = true
    on_PathChanged: {
        if (!_ready || !kick || !visible)
            return;
        popBehavior.enabled = false;
        _pop = 0.4;
        popBehavior.enabled = true;
        _pop = 1;
    }

    // Default (geometry) renderer in a layer drawn at 4x the icon's size with 4x MSAA, then mipmapped
    // down: 64 samples a pixel, box-filtered. Measured against a 16x reference on the GTX 1660
    // (2026-11-13, /tmp/claude-icons2): edge error ~1% (worst pixel <= 6%), against ~8% (worst ~30%,
    // stair-stepped big glyphs) for a plain 4x MSAA layer. CurveRenderer is off by up to 50% on thin
    // strokes (two edges inside one pixel, overlaps merged or not) and the CPU-drawn SVG went soft at
    // half-pixel positions. 16x MSAA = 8x on this driver; no mipmap = aliased. Redraws only on a fade or pop.
    Item {
        anchors.fill: parent
        visible: icon._path !== "" && icon._pop > 0
        layer.enabled: visible
        layer.samples: 4
        layer.textureSize: Qt.size(Math.ceil(width * 4), Math.ceil(height * 4))
        layer.mipmap: true
        layer.smooth: true

        Shape {
            width: 960
            height: 960
            x: (icon.width - icon.size * Math.max(0, icon._pop)) / 2
            // glyph grid spans y ∈ [-960, 0]
            y: (icon.height + icon.size * Math.max(0, icon._pop)) / 2
            scale: icon.size / 960 * Math.max(0, icon._pop)
            transformOrigin: Item.TopLeft

            ShapePath {
                // glyphs are font outlines, drawn non-zero like a font: crossing strokes (the slash of
                // link_off, the middle of x) are separate contours, and the default OddEvenFill cut holes there
                fillRule: ShapePath.WindingFill
                strokeWidth: -1
                strokeColor: "transparent"
                fillColor: icon.color
                PathSvg { path: icon._path }
            }
        }
    }
}
