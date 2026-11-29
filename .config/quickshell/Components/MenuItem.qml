import QtQuick
import qs

// One row of an M3 Expressive menu, a vertical connected group: place the rows of a group in a Column with
// spacing 2. Outer corners are medium, inner ones extra small; a pressed row tightens, a hovered one rounds
// off on a spring. `tone: "error"` marks a destructive action.
Clickable {
    id: item

    property string text
    property string icon
    // an app's picture instead of a glyph (a file path or image URL)
    property string iconSource
    // ends in a chevron: the row opens a sub-menu
    property bool submenu: false
    property string position: "middle" // first | middle | last | only
    // normal | error
    property string tone: "normal"
    // the key that does the same, as a KeyCap at the end of the row
    property string key
    // a short word at the end of the row ("Default"), in the quieter colour
    property string note
    // a chosen option in a pick-one/toggle menu (androidx SelectableDropdownMenuItem, StandardMenuTokens):
    // tertiary_container fill, on_tertiary_container content, every corner medium (SegmentedMenuTokens
    // ItemSelectedShape), and the leading icon becomes a check
    property bool selected: false
    // a themed host (the Spotify player) passes its own
    property color iconColor: selected ? Colors.on_tertiary_container : tone === "error" ? Colors.error : Colors.on_surface_variant
    readonly property string _icon: selected ? "check" : icon

    readonly property real _outer: Motion.shapeMedium
    // inside a MenuGroup (androidx DropdownMenuItem with MenuDefaults.itemShape): no fill of its own, only the
    // state layer, and the corners stay put on hover (leading = medium top, trailing = medium bottom, else xs)
    property bool grouped: false
    // optional custom inner corner radius override (>= 0), animated through the 100 Hz innerSpring
    property real innerRadius: -1
    SpringValue {
        id: innerSpring
        target: item.innerRadius >= 0 ? item.innerRadius : item.selected ? item._outer : item.grouped ? Motion.shapeExtraSmall : item.pressed ? Motion.shapeSmall : item.hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
        stiffness: 800
        ratio: 0.6
        epsilon: 0.05
        instant: !item.animate
    }
    readonly property real _inner: Math.max(0, innerSpring.value)

    // a label longer than the row (a file name) is cut in the middle
    property int elide: Text.ElideMiddle

    readonly property bool _hasLead: _icon !== "" || iconSource !== ""
    readonly property real _lead: _hasLead ? 20 + 12 : 0
    // the leading slot opens and closes (a check on a row with no icon of its own slides in: androidx
    // SelectableDropdownMenuItem expandHorizontally + fadeIn)
    SpringValue {
        id: leadGrowSpring
        target: item._hasLead ? 1 : 0
        stiffness: 800
        ratio: 0.6
        epsilon: 0.005
        instant: !item.animate
    }
    readonly property real _leadGrow: leadGrowSpring.value
    readonly property real _trail: key !== "" ? cap.implicitWidth + 16 : submenu ? 20 + 12 : note !== "" ? noteText.implicitWidth + 16 : 0
    implicitHeight: 44
    implicitWidth: _lead + label.implicitWidth + 32 + _trail
    restRadius: _outer
    pressedRadius: _outer
    topLeftRadius: position === "first" || position === "only" ? _outer : _inner
    topRightRadius: topLeftRadius
    bottomLeftRadius: position === "last" || position === "only" ? _outer : _inner
    bottomRightRadius: bottomLeftRadius
    color: selected ? Colors.tertiary_container : grouped ? "transparent" : Colors.surface_container_high
    contentColor: selected ? Colors.on_tertiary_container : tone === "error" ? Colors.error : Colors.on_surface

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        x: 16
        Item {
            id: leadSlot
            anchors.verticalCenter: parent.verticalCenter
            width: (20 + 12) * Math.max(0, item._leadGrow)
            height: 20
            clip: item._leadGrow < 0.999
            opacity: Math.max(0, Math.min(1, item._leadGrow))
            visible: item._leadGrow > 0.01
            Image {
                visible: item.iconSource !== "" && !item.selected
                width: 20
                height: 20
                sourceSize: Qt.size(40, 40)
                fillMode: Image.PreserveAspectFit
                source: item.iconSource
            }
            Icon {
                visible: item.iconSource === "" || item.selected
                // keeps its last glyph while the slot closes
                name: item._icon !== "" ? item._icon : "check"
                size: 20
                color: item.iconColor
                // iconColor isn't faded by Clickable, so the icon fades its own colour on select
            }
        }
        SwapText {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, Math.min(implicitWidth, item.width - 32 - leadSlot.width - item._trail))
            elide: item.elide
            role: "labelLarge"
            value: item.text
            color: item.contentColor
            fadeColor: false
        }
    }
    Icon {
        visible: item.submenu && item.key === ""
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        name: "chevron_right"
        size: 20
        color: item.contentColor
        fadeColor: false
    }
    SwapText {
        id: noteText
        visible: item.note !== "" && item.key === "" && !item.submenu
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        role: "labelMedium"
        value: item.note
        color: item.selected ? Colors.on_tertiary_container : Colors.on_surface_variant
        fadeColor: false
    }
    KeyCap {
        id: cap
        visible: item.key !== ""
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        tint: item.contentColor
        text: item.key
    }
}
