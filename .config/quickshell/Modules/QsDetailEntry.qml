pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// One entry in a quick-settings detail list (SystemUI tile details; docs/m3e/surfaces/shade.md). Backgrounds per
// settingslib_entry_bg_{on,off}[_start|_middle|_end]: radius 20 on a lone entry, top corners on the first of a
// segmented run, bottom on the last, none in the middle (gap 2, tile_details_entry_gap); on = primary with
// on_primary text (TextAppearance.TileDetailsEntryTitle.Active), off = primary_container with on_surface /
// on_surface_variant text. Phones run the tonal-spot scheme, where dark primary_container is primary tone 30;
// this shell's matugen "content" scheme makes primary_container the light source colour, so off entries use
// primary tone 30 directly, which the palette names on_primary_fixed_variant (user pick 2026-11-22: match the phone). Row: 72 high (internet_dialog_wifi_network_height, bluetooth_dialog_device_height).
Rectangle {
    id: entry

    property string segment: "single"   // single | start | middle | end
    property bool active: false
    property string icon
    property real iconSize: 20
    property string title
    property string subtitle
    property real rowHeight: 56
    property real padStart: 14
    property real padEnd: 16
    property real textGap: 12
    // trailing slot (the source's gear / end icon)
    default property alias trailing: trail.data
    // opens below the row, inside the same background (a Wi-Fi password)
    property alias extra: extraHolder.data

    signal clicked()

    readonly property color contentColor: active ? Colors.on_primary : Colors.on_surface
    readonly property color subColor: active ? Colors.on_primary : Colors.on_surface_variant
    // matches the control center's off-tile colour on surface_container (user pick 2026-11-22)
    readonly property color offColor: Colors.surface_container_highest

    implicitHeight: rowHeight + extraHolder.childrenRect.height

    // the corners spring as a row moves into or out of an end of its run (16 outer / 4 inner M3E segmented list)
    SpringValue { id: topR; target: entry.segment === "single" || entry.segment === "start" ? Motion.shapeLarge : Motion.shapeExtraSmall; stiffness: 700; ratio: 0.9 }
    SpringValue { id: botR; target: entry.segment === "single" || entry.segment === "end" ? Motion.shapeLarge : Motion.shapeExtraSmall; stiffness: 700; ratio: 0.9 }
    topLeftRadius: topR.value
    topRightRadius: topR.value
    bottomLeftRadius: botR.value
    bottomRightRadius: botR.value

    color: active ? Colors.primary : offColor
    Behavior on color { ColorFade {} }

    Appear { frameSpring: true }

    Item {
        id: rowItem
        width: parent.width
        height: entry.rowHeight

        StateLayer {
            anchors.fill: undefined
            width: entry.width
            height: entry.height
            topLeftRadius: entry.topLeftRadius
            topRightRadius: entry.topRightRadius
            bottomLeftRadius: entry.bottomLeftRadius
            bottomRightRadius: entry.bottomRightRadius
            hovered: mouse.containsMouse
            pressed: mouse.pressed
            tint: entry.contentColor
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: entry.clicked()
        }

        Icon {
            id: lead
            x: entry.padStart
            anchors.verticalCenter: parent.verticalCenter
            name: entry.icon
            size: entry.iconSize
            color: entry.contentColor
            visible: entry.icon !== ""
        }

        Column {
            x: lead.visible ? lead.x + lead.width + entry.textGap : entry.padStart
            width: trail.x - x - 8
            anchors.verticalCenter: parent.verticalCenter
            StyledText {
                width: parent.width
                role: "titleSmall"
                text: entry.title
                color: entry.contentColor
                elide: Text.ElideRight
            }
            SwapText {
                width: parent.width
                role: "bodySmall"
                value: entry.subtitle
                color: entry.subColor
                elide: Text.ElideRight
                visible: entry.subtitle !== ""
            }
        }

        Row {
            id: trail
            x: entry.width - entry.padEnd - width
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
        }
    }

    Item {
        id: extraHolder
        y: entry.rowHeight
        x: 16
        width: entry.width - 32
        height: childrenRect.height
    }
}
