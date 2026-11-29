import QtQuick
import qs
import qs.Components

// Quick-settings tile, Android 16 (SystemUI qs/panels/ui/compose/infinitegrid; numbers in
// docs/m3e/surfaces/shade.md). Large: a 56 icon box (28 icon) and a label + secondary label, 72 high, start pad 8,
// end pad 12 (8 dual-target), gap 6. Shape: a full pill while off, corner 24 (icon box 16) while on, on the
// Compose default spring (animateDpAsState: stiffness 1500, no bounce). A tap gives the labels a 1.06 bounce
// (BounceableTileViewModel). Dual-target (`dualTarget`): the icon box toggles (`toggled`) and the rest of the tile
// opens details (`clicked`); its background stays the off colour and only the icon box turns primary.
// Small (`iconOnly`): a centred 32 icon on the same pill/24 shape, plain (non-dual) colours; a tap toggles, a
// right-click or long press opens a dual-target tile's details (Tile.kt). Plain tooltip = the label.
// Bounce (BounceableTileViewModel, 167+167 ms): a toggleable tile (not a large dual-target one) bounces its
// container 8 px (`bounce`) into its row neighbours, which shrink to match (Bounceable.kt measure(); QsGrid sets
// prevTile / nextTile / bounceEnd); otherwise the content bounces (text 1.06, small icon 1.1).
Item {
    id: tile

    property string icon
    property string label
    property string secondaryLabel: ""
    property bool active: false
    property bool available: true
    property bool dualTarget: false
    property bool iconOnly: false
    // false for one-shot actions (screenshot, colour picker): content bounce instead of container bounce
    property bool toggleable: true
    // the container bounce in px, 0 -> 8 -> 0 (read by the grid)
    property real bounce: 0
    // marks tiles for QsGrid
    readonly property bool qsTile: true
    // row neighbours (same row only) and whether the tile grows toward its end when it has no next tile
    property QsTile prevTile: null
    property QsTile nextTile: null
    property bool bounceEnd: nextTile !== null
    // Bounceable.kt: grow by own bounce minus the neighbour's on each side, placed at -sizePrevious
    readonly property real _sizePrev: prevTile ? tile.bounce - prevTile.bounce : 0
    readonly property real _sizeNext: nextTile ? tile.bounce - nextTile.bounce : bounceEnd ? tile.bounce : 0
    readonly property bool dualLook: dualTarget && !iconOnly
    readonly property bool bounceContainer: toggleable && (iconOnly || !dualTarget)

    signal clicked()
    signal toggled()

    // surfaceEffect1/2 live in the Android framework, not the clone: mapped to the nearest shell roles
    // (user can revisit). effect1 = off tile, effect2 = a dual-target tile's off icon box.
    readonly property color effect1: Colors.surface_container_highest
    readonly property color effect2: Colors.surface_variant
    // optional paired M3E role override for multi-mode active tiles (e.g. Power mode)
    property color activeBg: Colors.primary
    property color activeFg: Colors.on_primary

    // TileDefaults colour sets (Tile.kt): active / dual-target active / dual-target inactive / inactive / unavailable
    readonly property color bgColor: !available ? Qt.alpha(Colors.surface, 0.18)
        : active && !dualLook ? activeBg : effect1
    readonly property color iconBgColor: !dualLook ? "transparent"
        : !available ? "transparent" : active ? activeBg : effect2
    readonly property color labelColor: !available ? Qt.alpha(Colors.on_surface_variant, 0.38)
        : active && !dualLook ? activeFg : Colors.on_surface
    readonly property color iconColor: !available ? Qt.alpha(Colors.on_surface_variant, 0.38)
        : active ? activeFg : Colors.on_surface

    implicitWidth: iconOnly ? 60 : 192
    implicitHeight: iconOnly ? 46 : 58

    // corner springs: full pill while off, M3E rounded-rect while on (desktop-proportioned)
    SpringValue {
        id: tileCorner
        target: tile.active ? (tile.iconOnly ? Motion.shapeMedium : Motion.shapeLarge) : tile.height / 2
        stiffness: 1500
    }
    SpringValue {
        id: iconCorner
        target: tile.active ? Motion.shapeMedium : 22
        stiffness: 1500
    }

    // text bounce on a tap: 1 -> 1.06 -> 1 over 334 ms (BounceableTileViewModel)
    property real textScale: 1
    SequentialAnimation {
        id: textBounce
        NumberAnimation {
            target: tile; property: "textScale"; to: 1.06; duration: 167
            easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0, 0, 1, 1, 1]
        }
        NumberAnimation {
            target: tile; property: "textScale"; to: 1; duration: 167
            easing.type: Easing.BezierSpline; easing.bezierCurve: [1, 0, 0.95, 1, 1, 1]
        }
    }

    property real iconScale: 1
    readonly property list<real> _bounceStart: [0.05, 0, 0, 1, 1, 1]
    readonly property list<real> _bounceEnd: [1, 0, 0.95, 1, 1, 1]
    SequentialAnimation {
        id: iconBounce
        NumberAnimation {
            target: tile; property: "iconScale"; to: 1.1; duration: 167
            easing.type: Easing.BezierSpline; easing.bezierCurve: tile._bounceStart
        }
        NumberAnimation {
            target: tile; property: "iconScale"; to: 1; duration: 167
            easing.type: Easing.BezierSpline; easing.bezierCurve: tile._bounceEnd
        }
    }
    SequentialAnimation {
        id: containerBounce
        NumberAnimation {
            target: tile; property: "bounce"; to: 6; duration: 167
            easing.type: Easing.BezierSpline; easing.bezierCurve: tile._bounceStart
        }
        NumberAnimation {
            target: tile; property: "bounce"; to: 0; duration: 167
            easing.type: Easing.BezierSpline; easing.bezierCurve: tile._bounceEnd
        }
    }

    function _bounce(): void {
        if (bounceContainer)
            containerBounce.restart();
        else if (iconOnly)
            iconBounce.restart();
        else
            textBounce.restart();
    }

    Rectangle {
        id: container
        // the container bounce grows into the neighbours (they shrink by the same amount)
        x: -tile._sizePrev
        width: parent.width + tile._sizePrev + tile._sizeNext
        height: parent.height
        radius: Math.min(tileCorner.value, height / 2)
        color: tile.bgColor
        Behavior on color { ColorFade {} }

        StateLayer {
            tint: tile.labelColor
            hovered: mainArea.containsMouse && !(tile.dualLook && iconArea.containsMouse)
            pressed: mainArea.pressed
        }

        MouseArea {
            id: mainArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: tile.available
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            // a small dual-target tile: tap toggles, right-click / long press opens details
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    if (tile.iconOnly && tile.dualTarget)
                        tile.clicked();
                    return;
                }
                tile._bounce();
                if (tile.dualLook)
                    tile.clicked();
                else
                    tile.toggled();
            }
            onPressAndHold: {
                if (tile.iconOnly && tile.dualTarget)
                    tile.clicked();
            }
        }

        Tooltip {
            below: true
            hovered: tile.iconOnly && mainArea.containsMouse
            anchorItem: tile
            text: tile.label
        }

        // small tile: the icon alone, centred
        Icon {
            anchors.centerIn: parent
            visible: tile.iconOnly
            name: tile.icon
            size: 22
            filled: tile.active
            color: tile.iconColor
            scale: tile.iconScale
            Behavior on color { ColorFade {} }
        }

        Row {
            visible: !tile.iconOnly
            anchors.fill: parent
            leftPadding: 7
            rightPadding: tile.dualLook ? 8 : 12
            spacing: 8

            // the toggle target: 44 square, its own background and press only when dual-target
            Rectangle {
                id: iconBox
                anchors.verticalCenter: parent.verticalCenter
                width: 44
                height: 44
                radius: iconCorner.value
                color: tile.iconBgColor
                Behavior on color { ColorFade {} }

                StateLayer {
                    visible: tile.dualLook
                    tint: tile.iconColor
                    hovered: iconArea.containsMouse
                    pressed: iconArea.pressed
                }

                MouseArea {
                    id: iconArea
                    anchors.fill: parent
                    enabled: tile.dualLook && tile.available
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        tile._bounce();
                        tile.toggled();
                    }
                }

                Icon {
                    anchors.centerIn: parent
                    name: tile.icon
                    size: 22
                    filled: tile.active
                    color: tile.iconColor
                    Behavior on color { ColorFade {} }
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - parent.leftPadding - parent.rightPadding - iconBox.width - parent.spacing
                transformOrigin: Item.Left
                scale: tile.textScale

                StyledText {
                    width: parent.width
                    role: "titleSmall"
                    active: tile.active
                    elide: Text.ElideRight
                    color: tile.labelColor
                    text: tile.label
                }
                // secondary label: collapses away when empty, cross-fades when its words change
                Collapse {
                    width: parent.width
                    open: tile.secondaryLabel !== ""
                    frameSpring: true
                    SwapText {
                        role: "labelMedium"
                        elide: Text.ElideRight
                        color: tile.labelColor
                        value: tile.secondaryLabel
                    }
                }
            }
        }
    }
}
