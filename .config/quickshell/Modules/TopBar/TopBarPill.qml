pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// Brand-new 36 px M3 Expressive interactive pill for Modules/TopBar.
// Supports standalone pill corners (rest height/2 -> pressed shapeSmall -> checked shapeMedium) and
// connected ButtonGroup segment corners (outer height/2, inner shapeSmall -> shapeExtraSmall pressed -> height/2 checked),
// all driven by 100 Hz SpringValue. Includes built-in Tooltip (below: true), optional ShapeBadge medallion,
// and clipped RollingDigits label box with explicit left + right padding.
Clickable {
    id: pill

    readonly property int pillHeight: 36
    property string segmentPosition: "" // "" (standalone) | "first" | "middle" | "last"
    readonly property bool segmented: segmentPosition !== ""

    // Built-in tooltip (mandatory for icon-only buttons; suppresses automatically when its popup is open)
    property string tip: ""
    property string tipKeys: ""
    property bool suppressTipWhenChecked: true
    property bool forceTip: false

    // Optional built-in icon / medallion / label helpers (leave icon === "" for fully custom children)
    property string icon: ""
    property bool iconFilled: true
    property color iconColor: contentColor
    property string label: ""
    property bool showLabel: label !== ""
    property bool labelEmphasized: false
    property color labelColor: contentColor
    property int extraRight: 0

    property bool badge: false
    property string badgeShape: "circle"
    property string badgeActiveShape: "cookie9"
    property bool badgeActive: false
    property color badgeColor: Colors.secondary_container
    property color badgeIconColor: Colors.on_secondary_container
    property int badgeSize: 26

    readonly property alias glyphItem: glyph
    readonly property alias badgeItem: medallion

    // Keep last non-empty label visible while width springs shut
    property string _shownLabel: label
    onLabelChanged: if (label !== "") _shownLabel = label

    // Auto-size only when using built-in icon/label; custom-content subclasses bind implicitWidth themselves
    readonly property bool _autoSize: icon !== ""
    readonly property real _padLBase: badge ? 5 : 12
    readonly property real _padRBase: 12
    readonly property real _shrinkL: _padLBase - 2
    readonly property real _shrinkR: _padRBase - 4
    // Width delta written by ButtonGroup during press-expansion (> 0) or neighbor squish (< 0).
    // Stays 0 for standalone pills and during showLabel open/close springs.
    property real groupDelta: 0
    readonly property real _livePadL: groupDelta >= 0
        ? _padLBase + groupDelta / 2
        : Math.max(2, _padLBase + groupDelta * (_shrinkL / (_shrinkL + _shrinkR)))
    readonly property real _livePadR: groupDelta >= 0
        ? _padRBase + groupDelta / 2
        : Math.max(4, _padRBase + groupDelta * (_shrinkR / (_shrinkL + _shrinkR)))
    // Floor width when compressed by a sibling in a ButtonGroup so labels never clip.
    property real minGroupWidth: _autoSize && showLabel
        ? Math.max(pillHeight, implicitWidth - _shrinkL - _shrinkR)
        : 0

    SpringValue {
        id: autoW
        target: pill.badge
            ? (pill.showLabel
                ? pill._padLBase + pill.badgeSize + 6 + labelDigits.implicitWidth + (pill.extraRight > 0 ? 6 + pill.extraRight : 0) + pill._padRBase
                : Math.max(pill.pillHeight, pill.badgeSize + 10))
            : (pill.showLabel
                ? pill._padLBase + 20 + 6 + labelDigits.implicitWidth + (pill.extraRight > 0 ? 6 + pill.extraRight : 0) + pill._padRBase
                : pill.pillHeight)
        stiffness: 380
        ratio: 0.8
        instant: !pill._autoSize
    }

    implicitHeight: pillHeight
    height: pillHeight
    implicitWidth: _autoSize ? Math.max(pillHeight, autoW.value) : pillHeight
    clip: true

    checkable: true
    restRadius: height / 2
    pressedRadius: Motion.shapeSmall
    checkedRadius: Motion.shapeMedium

    // Connected segment corner morphing on 100 Hz SpringValue
    readonly property real _outerR: height / 2
    readonly property real _innerR: innerSpring.value
    SpringValue {
        id: innerSpring
        target: pill.checked ? pill.height / 2
            : pill.pressed ? Motion.shapeExtraSmall
            : Motion.shapeSmall
        stiffness: 800
        ratio: 0.6
        epsilon: 0.05
    }
    topLeftRadius: !segmented ? radius : segmentPosition === "first" ? _outerR : _innerR
    bottomLeftRadius: topLeftRadius
    topRightRadius: !segmented ? radius : segmentPosition === "last" ? _outerR : _innerR
    bottomRightRadius: topRightRadius

    color: checked ? Colors.primary : Colors.surface_container_high
    contentColor: checked ? Colors.on_primary : Colors.on_surface

    Tooltip {
        below: true
        hovered: pill.hovered && (!pill.suppressTipWhenChecked || !pill.checked) && (pill.forceTip || !pill.showLabel) && pill.tip !== ""
        text: pill.tip
        keys: pill.tipKeys
    }

    ShapeBadge {
        id: medallion
        visible: pill._autoSize && pill.badge && opacity > 0
        x: pill.showLabel ? pill._livePadL : Math.round((pill.width - pill.badgeSize) / 2)
        anchors.verticalCenter: parent.verticalCenter
        width: pill.badgeSize
        height: pill.badgeSize
        opacity: pill.checked ? 0 : 1
        Behavior on opacity { Fade {} }
        shapeRest: pill.badgeShape
        shapeActive: pill.badgeActiveShape
        calmRest: false
        active: pill.badgeActive
        hovered: false
        ownHover: false
        color: pill.badgeColor
        badgeScale: pill.pressed ? 0.92 : pill.checked ? 0.72 : 1.0
    }

    Icon {
        id: glyph
        visible: pill._autoSize
        x: pill.badge
            ? medallion.x + (medallion.width - width) / 2
            : iconXSpring.value + (pill.showLabel ? (pill._livePadL - pill._padLBase) : pill.groupDelta / 2)
        SpringValue {
            id: iconXSpring
            target: pill.showLabel ? pill._padLBase : Math.round((pill.pillHeight - 20) / 2)
            stiffness: 380
            ratio: 0.8
        }
        anchors.verticalCenter: parent.verticalCenter
        transformOrigin: Item.Top
        size: pill.badge ? Math.round(pill.badgeSize * 0.60) : 20
        name: pill.icon
        filled: pill.iconFilled
        color: pill.badge ? pill.badgeIconColor : pill.iconColor
    }

    Item {
        visible: pill._autoSize && opacity > 0
        x: pill.badge ? (medallion.x + medallion.width + 6) : (glyph.x + glyph.width + 6)
        width: Math.max(0, pill.width - x - pill._livePadR - (pill.extraRight > 0 ? pill.extraRight + 6 : 0))
        height: parent.height
        clip: true
        opacity: pill.showLabel ? 1 : 0
        Behavior on opacity { Fade {} }

        RollingDigits {
            id: labelDigits
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            emphasized: pill.checked || pill.labelEmphasized
            weight: pill.checked ? Typography.weightBold : Typography.weightSemiBold
            color: pill.labelColor
            text: pill._shownLabel
        }
    }
}
