pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.Services

// Floating panel that blooms from a bar pill: surface-container, 28px corners,
// level-3 elevation, Expressive Anchor Bloom (100 Hz spatial spring scale + Y drop
// from the trigger pill's exact X origin + critically-damped effects fade).
// Citations: androidx ExpressiveMotionTokens.kt, Menu.kt (ClosedScaleTarget 0.8 -> 1.0,
// dynamic calculateTransformOrigin, FastEffects alpha).
// Children go into a padded ColumnLayout.
PanelWindow {
    id: popup

    property Item anchorItem: null
    property bool isOpen: false
    property real panelWidth: 360
    property int padding: 16
    property alias spacing: body.spacing
    property color panelColor: Colors.surface_container
    // springs the panel to a new height when its content changes size, instead of snapping
    property bool animateHeight: true
    // for panels whose content already animates its own height (Collapse sections): the panel tracks the
    // body exactly instead of springing a second time on top, which made it bounce and let text spill out
    property bool followBody: false
    // local X inside `panel` that aligns with the trigger pill's center (dynamic transformOrigin)
    property real anchorOriginX: panelWidth / 2
    // exposed 0..1 spatial bloom progress for optional child choreography
    readonly property real openProgress: openSv.value

    // the window is sized to where the panel is going, not to where it is: resizing a layer surface
    // on every frame of the spring makes the whole panel shake. Growing takes effect at once, shrinking
    // waits for the spring to settle; the headroom covers its overshoot.
    readonly property real _targetBody: body.implicitHeight + padding * 2
    // with followBody the body grows a little every frame and any resize while it shows makes the panel
    // flicker, so the window keeps a lot of headroom, never shrinks while visible, and is trimmed once hidden
    readonly property real _headroom: followBody ? 240 : 40
    property real _windowBody: _targetBody + _headroom
    on_TargetBodyChanged: {
        if (!animateHeight || _targetBody + 32 > _windowBody)
            _windowBody = _targetBody + _headroom;
    }
    onVisibleChanged: if (!visible && followBody) _windowBody = _targetBody + _headroom
    property alias panel: panel
    default property alias content: body.data

    readonly property int _shadowPad: 20
    readonly property int _topGap: 6
    readonly property bool _wide: panelWidth > 460
    readonly property real _alpha: Math.max(0, Math.min(1, alphaSv.value))
    readonly property real _scaleX: 0.84 + 0.16 * openSv.value
    readonly property real _scaleY: 0.78 + 0.22 * openSv.value
    readonly property real _dropY: (1 - openSv.value) * -14

    function toggle() { isOpen = !isOpen; }
    function show() { isOpen = true; }
    function hide() { isOpen = false; }

    function reposition() {
        if (!anchorItem) {
            anchorOriginX = panelWidth / 2;
            return;
        }
        const p = anchorItem.mapToItem(null, anchorItem.width / 2, 0);
        const sw = screen ? screen.width : 1920;
        const edgePad = 8;
        margins.left = Math.max(edgePad, Math.min(sw - implicitWidth - edgePad, Math.round(p.x - implicitWidth / 2)));
        anchorOriginX = Math.max(24, Math.min(panelWidth - 24, p.x - margins.left - _shadowPad));
    }
    onIsOpenChanged: {
        UiCues.play(isOpen ? "bloom" : "dismiss");
        if (isOpen) {
            reposition();
            panel.forceActiveFocus();
        }
    }

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusiveZone: 0
    color: "transparent"
    visible: isOpen || _alpha > 0.01 || openSv.moving || alphaSv.moving
    anchors.top: true
    anchors.left: true
    margins.top: 0
    implicitWidth: panelWidth + _shadowPad * 2
    implicitHeight: (animateHeight ? Math.max(panel.height, _windowBody) : panel.height) + _shadowPad * 2 + _topGap
    // input area follows the panel's size but not its entrance scale, so the bottom edge is
    // clickable from the first frame
    mask: Region { item: hitArea }

    // Spatial bloom spring: FastSpatial-leaning for compact popups, DefaultSpatial for wide two-pane panels;
    // crisp critically-damped snap-away on close.
    SpringValue {
        id: openSv
        target: popup.isOpen ? 1 : 0
        stiffness: popup.isOpen ? (popup._wide ? 380 : 560) : (popup._wide ? 800 : 950)
        ratio: popup.isOpen ? (popup._wide ? 0.78 : 0.72) : 1.0
        epsilon: 0.002
    }

    // Effects opacity spring (androidx ExpressiveMotionTokens FastEffects / DefaultEffects, ζ = 1.0)
    SpringValue {
        id: alphaSv
        target: popup.isOpen ? 1 : 0
        stiffness: popup.isOpen ? 2200 : 3200
        ratio: 1.0
        epsilon: 0.005
    }

    SpringValue {
        id: heightSv
        target: popup._targetBody
        instant: !popup.animateHeight || !popup.isOpen || popup.followBody
        stiffness: 380
        ratio: 0.8
        epsilon: 0.5
        onMovingChanged: if (!moving && popup.animateHeight && !popup.followBody) popup._windowBody = popup._targetBody + 32
    }

    Item {
        id: hitArea
        x: panel.x
        y: panel.y
        width: panel.width
        height: panel.height
    }

    HyprlandFocusGrab {
        windows: [popup]
        active: popup.visible && popup.isOpen
        onCleared: popup.isOpen = false
    }

    Elevation {
        x: panel.x
        y: panel.y
        width: panel.width
        height: panel.height
        radius: panel.radius
        level: 3
        opacity: popup._alpha
        transform: [
            Scale {
                origin.x: popup.anchorOriginX
                origin.y: 0
                xScale: popup._scaleX
                yScale: popup._scaleY
            },
            Translate {
                y: popup._dropY
            }
        ]
    }

    Rectangle {
        id: panel
        x: popup._shadowPad
        y: popup._topGap
        width: popup.panelWidth
        height: heightSv.value
        radius: Math.max(Motion.shapeExtraLarge, Motion.shapeExtraLarge + (1 - openSv.value) * 10)
        color: popup.panelColor
        opacity: popup._alpha
        focus: popup.isOpen
        Keys.onEscapePressed: popup.hide()
        transform: [
            Scale {
                origin.x: popup.anchorOriginX
                origin.y: 0
                xScale: popup._scaleX
                yScale: popup._scaleY
            },
            Translate {
                y: popup._dropY
            }
        ]

        // Swallow stray pointer events on empty popup padding
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }

        ColumnLayout {
            id: body
            x: popup.padding
            y: popup.padding
            width: parent.width - popup.padding * 2
            spacing: 12
            transform: Translate { y: (1 - openSv.value) * 6 }
        }
    }
}
