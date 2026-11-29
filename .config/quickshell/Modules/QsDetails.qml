pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// The frame of a quick-settings detail view (SystemUI qs/panels/ui/compose/TileDetails.kt): it takes the whole
// panel. Title row padded 2 / 14 / 8 / 2 with a back icon button and a centred titleMedium title (the settings
// gear is dropped, user 2026-11-22: there is no Settings app; an empty 48 slot keeps the title centred), a
// centred bodySmall subtitle, then the scrolling content. 300 to 600 high (DetailsMinHeight / MaxHeight).
// A thin progress line under the header runs while the page scans (wifi_searching_progress /
// bluetooth_tile_dialog_progress_animation); the content's rows sit 16 in from the sides
// (internet_dialog_network_layout_margin) and the view ends with 14 (tile_details_bottom_padding).
Item {
    id: details

    property string title
    property string subtitle
    property bool busy: false
    // rows go here; the column has no spacing, so pages set their own gaps
    default property alias content: list.data

    signal back()

    readonly property real _headerHeight: 10 + 40 + 2 + sub.implicitHeight
    readonly property real _chrome: _headerHeight + 12 + 14
    implicitHeight: Math.max(260, Math.min(540, _chrome + list.implicitHeight))

    Item {
        id: titleRow
        y: 10
        x: 12
        width: parent.width - 24
        height: 40

        IconButton {
            anchors.verticalCenter: parent.verticalCenter
            x: 0
            size: "xs"
            icon: "arrow_back"
            iconSize: 18
            onClicked: details.back()
            Tooltip { text: "Back" }
        }
        StyledText {
            anchors.centerIn: parent
            width: parent.width - 2 * 40
            horizontalAlignment: Text.AlignHCenter
            role: "titleMedium"
            text: details.title
            color: Colors.on_surface
            elide: Text.ElideRight
        }
    }

    SwapText {
        id: sub
        y: titleRow.y + titleRow.height + 2
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        role: "bodySmall"
        color: Colors.on_surface_variant
        value: details.subtitle
    }

    // scanning: a short segment walks along the track while busy, and the line fades out when done
    LinearProgress {
        id: scan
        y: details._headerHeight + 4
        x: 16
        width: parent.width - 32
        stepping: true
        showStop: false
        opacity: details.busy ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { Fade {} }
        Timer {
            running: details.busy && details.visible
            interval: 260
            repeat: true
            onTriggered: scan.tick++
        }
    }

    Flickable {
        id: flick
        y: details._headerHeight + 12
        x: 16
        width: parent.width - 32
        height: details.height - y - 14
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: list
            width: flick.width
        }
    }
}
