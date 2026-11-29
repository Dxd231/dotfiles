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
    SpringValue {
        id: autoW
        target: pill.badge
            ? (pill.showLabel
                ? 5 + pill.badgeSize + 6 + labelDigits.implicitWidth + (pill.extraRight > 0 ? 6 + pill.extraRight : 0) + 12
                : Math.max(pill.pillHeight, pill.badgeSize + 10))
            : (pill.showLabel
                ? 12 + 20 + 6 + labelDigits.implicitWidth + (pill.extraRight > 0 ? 6 + pill.extraRight : 0) + 12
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
        visible: pill._autoSize && pill.badge
        x: pill.showLabel ? 5 : Math.round((pill.width - pill.badgeSize) / 2)
        anchors.verticalCenter: parent.verticalCenter
        width: pill.badgeSize
        height: pill.badgeSize
        shapeRest: pill.badgeShape
        shapeActive: pill.badgeActiveShape
        calmRest: false
        active: pill.badgeActive || pill.hovered || pill.checked
        hovered: pill.hovered
        color: pill.badgeColor
        badgeScale: pill.pressed ? 0.92 : pill.hovered ? 1.07 : 1.0
    }

    Icon {
        id: glyph
        visible: pill._autoSize
        x: pill.badge ? medallion.x + (medallion.width - width) / 2 : iconXSpring.value
        SpringValue {
            id: iconXSpring
            target: pill.showLabel ? 12 : Math.round((pill.pillHeight - 20) / 2)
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
        width: Math.max(0, pill.width - x - 12 - (pill.extraRight > 0 ? pill.extraRight + 6 : 0))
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
