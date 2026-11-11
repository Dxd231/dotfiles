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
    // a themed host (the Spotify player) passes its own
    property color iconColor: tone === "error" ? Colors.error : Colors.on_surface_variant

    readonly property real _outer: Motion.shapeMedium
    property real _inner: pressed ? Motion.shapeSmall : hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
    Behavior on _inner { Spring {} }

    // a label longer than the row (a file name) is cut in the middle
    property int elide: Text.ElideMiddle

    readonly property real _lead: icon !== "" || iconSource !== "" ? 20 + 12 : 0
    readonly property real _trail: key !== "" ? cap.implicitWidth + 16 : submenu ? 20 + 12 : note !== "" ? noteText.implicitWidth + 16 : 0
    implicitHeight: 44
    implicitWidth: _lead + label.implicitWidth + 32 + _trail
    restRadius: _outer
    pressedRadius: _outer
    topLeftRadius: position === "first" || position === "only" ? _outer : _inner
    topRightRadius: topLeftRadius
    bottomLeftRadius: position === "last" || position === "only" ? _outer : _inner
    bottomRightRadius: bottomLeftRadius
    color: Colors.surface_container_high
    contentColor: tone === "error" ? Colors.error : Colors.on_surface

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        x: 16
        spacing: 12
        Image {
            visible: item.iconSource !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: 20
            height: 20
            sourceSize: Qt.size(40, 40)
            fillMode: Image.PreserveAspectFit
            source: item.iconSource
        }
        Icon {
            visible: item.icon !== "" && item.iconSource === ""
            anchors.verticalCenter: parent.verticalCenter
            name: item.icon
            size: 20
            color: item.iconColor
            fadeColor: false
        }
        SwapText {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, Math.min(implicitWidth, item.width - 32 - item._lead - item._trail))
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
        color: Colors.on_surface_variant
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
