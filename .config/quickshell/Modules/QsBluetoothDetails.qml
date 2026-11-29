pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Bluetooth
import qs
import qs.Components

// Bluetooth detail view (SystemUI bluetooth_tile_details.xml + BluetoothDetailsContentManager.kt): the
// Bluetooth switch row (48 high, tile_details_toggle_row_height), every device as one segmented run (connected
// ones `on` = primary, the rest primary_container), then the "Pair new device" button row (40 high,
// settingslib_entry_bg_off, 20 icon), here a scan toggle since pairing happens in this list. Device rows: 72 high,
// icon 36, text 20 after it (bluetooth_device_item.xml); the trailing slot (the source's gear) forgets a paired
// device or cancels pairing. Tap: connect / pair; a connected device disconnects (DeviceItemActionInteractor).
QsDetails {
    id: page

    required property var cc

    title: "Bluetooth"
    subtitle: !cc.bluetoothOn ? "Off" : cc.activeBtDevice ? (cc.activeBtDevice.name || "Connected") : "On"
    busy: cc.bluetoothOn && cc.btDiscovering

    readonly property var devices: cc.bluetoothOn ? cc.btDevices : []

    function segmentOf(i, n) {
        return n === 1 ? "single" : i === 0 ? "start" : i === n - 1 ? "end" : "middle";
    }
    // BlueZ icon name -> a symbol we ship
    function iconFor(name, connected) {
        const i = String(name || "");
        if (i.startsWith("audio-headphones") || i.startsWith("audio-headset")) return "headphones";
        if (i.startsWith("audio-card")) return "speaker_group";
        if (i.startsWith("input-keyboard")) return "keyboard";
        if (i.startsWith("input-mouse")) return "mouse";
        if (i.startsWith("input-gaming")) return "gamepad";
        if (i.startsWith("input-tablet")) return "tablet";
        if (i.startsWith("phone")) return "mobile";
        if (i.startsWith("computer")) return "computer";
        if (i.startsWith("video-display")) return "tv";
        return connected ? "bluetooth_connected" : "bluetooth";
    }

    Item {
        width: parent.width
        height: 48
        StateLayer {
            radius: Motion.shapeLarge
            hovered: btRow.containsMouse
            pressed: btRow.pressed
        }
        MouseArea {
            id: btRow
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: page.cc.toggleBluetooth()
        }
        StyledText {
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            role: "titleSmall"
            text: "Bluetooth"
            color: Colors.on_surface
        }
        Switch {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            checked: page.cc.bluetoothOn
            onToggled: page.cc.toggleBluetooth()
        }
    }

    Item { width: 1; height: page.devices.length > 0 ? 6 : 0 }

    Column {
        width: parent.width
        spacing: 2
        Repeater {
            model: page.devices
            delegate: QsDetailEntry {
                id: row
                required property var modelData
                required property int index
                readonly property var device: modelData
                // devices can drop out of a scan just before their row goes, hence the `?.`
                readonly property bool connected: !!device?.connected
                readonly property bool pairing: !!device?.pairing
                readonly property bool working: pairing || device?.state === BluetoothDeviceState.Connecting
                    || device?.state === BluetoothDeviceState.Disconnecting
                readonly property int battery: Math.round((device?.battery ?? 0) * 100)

                width: parent.width
                segment: page.segmentOf(index, page.devices.length)
                active: connected
                icon: page.iconFor(device?.icon, connected)
                iconSize: 24
                textGap: 14
                title: device?.name || device?.address || "Device"
                subtitle: pairing ? "Pairing…"
                    : working ? (connected ? "Disconnecting…" : "Connecting…")
                    : connected ? (device?.batteryAvailable ? "Connected · " + battery + "% battery" : "Connected")
                    : device?.paired ? "Paired" : "Available to pair"
                padEnd: 12

                onClicked: {
                    if (working)
                        return;
                    if (connected) {
                        device.disconnect();
                    } else if (device.paired) {
                        device.connect();
                    } else {
                        device.trusted = true;
                        device.pair();
                    }
                }

                Collapse {
                    horizontal: true
                    open: row.pairing
                    IconButton {
                        size: "xs"
                        widthMode: "narrow"
                        icon: "close"
                        iconSize: 18
                        contentColor: row.contentColor
                        onClicked: row.device.cancelPair()
                        Tooltip { text: "Cancel pairing" }
                    }
                }
                Collapse {
                    horizontal: true
                    open: !!row.device?.paired && !row.working
                    IconButton {
                        size: "xs"
                        widthMode: "narrow"
                        icon: "delete"
                        iconSize: 18
                        contentColor: row.contentColor
                        onClicked: row.device.forget()
                        Tooltip { text: "Forget device" }
                    }
                }
            }
        }
    }

    // Scan / pair button pill (matches QsDetailEntry offColor)
    Collapse {
        width: parent.width
        open: page.cc.bluetoothOn
        gap: 12
        Rectangle {
            height: 40
            radius: Motion.shapeFull
            color: Colors.surface_container_highest
            StateLayer {
                radius: Motion.shapeFull
                tint: Colors.on_surface
                hovered: scanArea.containsMouse
                pressed: scanArea.pressed
            }
            MouseArea {
                id: scanArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: page.cc.toggleBtDiscover()
            }
            Row {
                x: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: page.cc.btDiscovering ? "bluetooth_searching" : "add"
                    size: 20
                    color: Colors.on_surface
                }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleSmall"
                    color: Colors.on_surface
                    value: page.cc.btDiscovering ? "Stop scanning" : "Scan for devices"
                }
            }
        }
    }
}
