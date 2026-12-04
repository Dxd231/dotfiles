pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Services

// Shared M3 Expressive floating toast pill / rich card base:
//   - Compact pill (`compact: true`, `Motion.shapeFull`) or rich card (`compact: false`, `Motion.shapeExtraLarge`)
//   - Leading ShapeBadge, SwapText title + optional subtitle (or custom subtitleContent),
//     optional action button + custom trailingContent + extraContent slots
//   - 100 Hz SpringValue bloom entrance/exit, smooth width glide, built-in horizontal swipe-to-dismiss,
//     Elevation level 3, and UiCues audio feedback
Item {
    id: root

    property bool shown: false
    property bool compact: true
    property real pillHeight: 48
    property real badgeSize: compact ? 32 : 44
    property string icon: ""
    property string shapeRest: "cookie4"
    property string shapeActive: "clover4"
    property bool badgeActive: false
    property bool shapeSpin: false
    property real badgeSpinSpeed: 60
    // the badge as the M3E loader (ShapeBadge.busy); finishBadge(ok) lands it on a flower / boom. Set
    // imperatively: ShapeBadge.finish() clears its own busy, which would break a binding.
    property bool badgeBusy: false
    onBadgeBusyChanged: badge.busy = badgeBusy
    function finishBadge(ok) {
        badge.finish(ok);
    }
    property color containerColor: Colors.surface_container_highest
    property color contentColor: Colors.on_surface
    property color subtitleColor: Colors.on_surface_variant
    property color badgeColor: Colors.primary_container
    property color badgeIconColor: Colors.on_primary_container
    property string title: ""
    property bool titleEmphasized: true
    property string subtitle: ""
    property string actionLabel: ""
    property string actionStyle: "tonal" // "tonal" | "filled" | "text" | "inverse"
    property bool swipeable: true
    property bool playCues: true
    // Vertical offset (px) to bloom from: positive rises from below, negative drops from above
    property real riseFrom: 14
    property real maxCardWidth: 560
    property real minCardWidth: 0
    property bool useSubtitleContent: false

    property alias subtitleContent: subSlot.data
    property alias trailingContent: trailingSlot.data
    default property alias extraContent: extraSlot.data

    readonly property bool visibleOnScreen: shown || revealS.value > 0.02
    readonly property bool hovered: toastHover.hovered
    readonly property bool dragging: swipeDrag.active
    readonly property alias surfaceItem: card

    signal actionClicked()
    signal dismissed()
    signal clicked()

    function pulse() {
        pulseS.jump(1);
        pulseS.target = 0;
    }

    implicitWidth: card.width
    implicitHeight: card.implicitHeight

    property bool _dismissing: false
    property real _vx: 0
    property real _lastX: 0
    property double _lastT: 0

    onShownChanged: {
        if (shown) {
            _dismissing = false;
            swipeS.jump(0);
            swipeS.target = 0;
            if (playCues)
                UiCues.play("bloom");
        } else if (!_dismissing && playCues) {
            UiCues.play("dismiss");
        }
    }

    SpringValue {
        id: revealS
        target: root.shown ? 1 : 0
        stiffness: root.shown ? 440 : 960
        ratio: root.shown ? 0.76 : 0.96
    }

    SpringValue {
        id: pulseS
        target: 0
        stiffness: 700
        ratio: 0.6
        epsilon: 0.002
    }

    SpringValue {
        id: swipeS
        target: 0
        instant: swipeDrag.active
        stiffness: root._dismissing ? 1400 : 700
        ratio: 0.9
        onMovingChanged: {
            if (!moving && root._dismissing) {
                root._dismissing = false;
                root.dismissed();
            }
        }
    }

    readonly property real _padL: root.compact ? Math.max(8, (root.pillHeight - root.badgeSize) / 2) : 16
    readonly property real _padR: root.compact ? (trailingSlot.children.length > 0 || root.actionLabel !== "" ? 12 : 20) : 16
    readonly property real _targetW: Math.max(root.minCardWidth, Math.min(root.maxCardWidth, mainCol.implicitWidth + _padL + _padR))

    SpringValue {
        id: widthS
        target: root._targetW
        instant: !root.shown && revealS.value < 0.05
        stiffness: 520
        ratio: 0.84
    }

    readonly property real _swipeProgress: card.width > 0
        ? Math.min(1, Math.abs(swipeS.value) / (card.width * 0.55)) : 0
    readonly property real _rise: root.riseFrom * (1 - revealS.value)
    readonly property real _opacity: Math.max(0, Math.min(1, revealS.value * 1.2) * (1 - _swipeProgress * 0.85))
    readonly property real _scale: (0.86 + 0.14 * revealS.value) * (1 + 0.035 * pulseS.value)

    Elevation {
        anchors.fill: card
        radius: card.radius
        level: 3
        opacity: root._opacity
        scale: root._scale
        transform: Translate { x: swipeS.value; y: root._rise }
    }

    Rectangle {
        id: card
        width: Math.max(root.pillHeight, widthS.value)
        implicitHeight: root.compact
            ? Math.max(root.pillHeight, mainCol.implicitHeight + 16)
            : mainCol.implicitHeight + 28
        radius: root.compact ? Motion.shapeFull : Motion.shapeExtraLarge
        color: root.containerColor
        Behavior on color { ColorFade {} }
        clip: true
        opacity: root._opacity
        scale: root._scale
        transformOrigin: root.riseFrom >= 0 ? Item.Bottom : Item.Top
        transform: Translate { x: swipeS.value; y: root._rise }

        // Swallow clicks so they never fall through to layers below
        MouseArea {
            anchors.fill: parent
            onClicked: root.clicked()
        }

        HoverHandler { id: toastHover }

        // the swipe sits on an item above the swallowing MouseArea but under the content: its handler keeps
        // the press it sees (Qt 6.12), so over the buttons it stopped every click on them. A parent's handlers
        // only see a press after its children took it, so on the card itself it never got one.
        Item {
            anchors.fill: parent

            // the MouseArea below no longer sees the press while the swipe is on, so the card's tap is here
            TapHandler {
                enabled: swipeDrag.enabled
                onTapped: root.clicked()
            }

            DragHandler {
                id: swipeDrag
                target: null
                enabled: root.swipeable && root.shown && !root._dismissing
                yAxis.enabled: false
                onCentroidChanged: {
                    if (!active)
                        return;
                    const dx = centroid.scenePosition.x - centroid.scenePressPosition.x;
                    const now = Date.now();
                    const dt = Math.max(1, now - root._lastT);
                    root._vx = 0.5 * root._vx + 0.5 * (dx - root._lastX) / dt * 1000;
                    root._lastX = dx;
                    root._lastT = now;
                    swipeS.target = dx;
                }
                onActiveChanged: {
                    if (active) {
                        root._vx = 0;
                        root._lastX = 0;
                        root._lastT = Date.now();
                        return;
                    }
                    const x = swipeS.target;
                    const farEnough = card.width > 0 && Math.abs(x) > card.width * 0.4;
                    const fastEnough = Math.abs(root._vx) > 460 && (x === 0 || root._vx * x > 0);
                    if (farEnough || fastEnough) {
                        root._dismissing = true;
                        if (root.playCues)
                            UiCues.play("dismiss");
                        const dir = x !== 0 ? Math.sign(x) : Math.sign(root._vx);
                        swipeS.target = dir * (card.width + 64);
                    } else {
                        swipeS.target = 0;
                    }
                }
            }
        }

        ColumnLayout {
            id: mainCol
            anchors.fill: parent
            anchors.leftMargin: root._padL
            anchors.rightMargin: root._padR
            anchors.topMargin: root.compact ? 8 : 14
            anchors.bottomMargin: root.compact ? 8 : 14
            spacing: root.compact ? 0 : 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ShapeBadge {
                    id: badge
                    visible: root.icon !== ""
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: root.badgeSize
                    Layout.preferredHeight: root.badgeSize
                    shapeRest: root.shapeRest
                    shapeActive: root.shapeActive
                    active: root.badgeActive
                    calmRest: false
                    spinning: root.shapeSpin && root.shown
                    spinSpeed: root.badgeSpinSpeed
                    color: root.badgeColor
                    Behavior on color { ColorFade {} }
                    Icon {
                        anchors.centerIn: parent
                        name: root.icon
                        size: Math.round(root.badgeSize * 0.5)
                        filled: true
                        color: root.badgeIconColor
                        Behavior on color { ColorFade {} }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 2
                    visible: root.title !== "" || root.subtitle !== "" || root.useSubtitleContent

                    SwapText {
                        visible: root.title !== ""
                        Layout.fillWidth: true
                        role: root.compact && root.subtitle === "" && !root.useSubtitleContent ? "bodyMedium" : "titleSmall"
                        emphasized: root.titleEmphasized
                        jp: true
                        color: root.contentColor
                        value: root.title
                        elide: Text.ElideRight
                    }
                    StyledText {
                        visible: root.subtitle !== "" && !root.useSubtitleContent
                        Layout.fillWidth: true
                        role: "labelMedium"
                        jp: true
                        color: root.subtitleColor
                        text: root.subtitle
                        elide: Text.ElideRight
                    }
                    Item {
                        id: subSlot
                        Layout.fillWidth: true
                        visible: root.useSubtitleContent
                        implicitWidth: childrenRect.width
                        implicitHeight: childrenRect.height
                    }
                }

                // Built-in action button (standard M3E Button or inverse snackbar button)
                Button {
                    visible: root.actionLabel !== "" && root.actionStyle !== "inverse"
                    Layout.alignment: Qt.AlignVCenter
                    size: "xs"
                    style: root.actionStyle === "inverse" ? "tonal" : root.actionStyle
                    text: root.actionLabel
                    onClicked: {
                        if (root.playCues)
                            UiCues.play("tap");
                        root.actionClicked();
                    }
                }

                Clickable {
                    visible: root.actionLabel !== "" && root.actionStyle === "inverse"
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredHeight: 32
                    Layout.preferredWidth: invLbl.implicitWidth + 24
                    restRadius: Motion.shapeFull
                    pressedRadius: Motion.shapeSmall
                    contentColor: Colors.inverse_primary
                    onClicked: {
                        if (root.playCues)
                            UiCues.play("tap");
                        root.actionClicked();
                    }
                    StyledText {
                        id: invLbl
                        anchors.centerIn: parent
                        role: "labelLarge"
                        emphasized: true
                        color: Colors.inverse_primary
                        text: root.actionLabel
                    }
                }

                Row {
                    id: trailingSlot
                    Layout.alignment: Qt.AlignVCenter
                    visible: children.length > 0
                    spacing: 8
                }
            }

            ColumnLayout {
                id: extraSlot
                Layout.fillWidth: true
                visible: children.length > 0
                spacing: 8
            }
        }
    }
}
