pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Networking
import qs
import qs.Components

// Internet detail view (SystemUI internet_connectivity_details.xml + InternetDetailsContentManager.kt): the Wi-Fi
// switch row, the connected network as its own `on` entry, then every other network as one segmented `off` run
// (saved first). Tap a network to join it (secured new ones ask for a password in place); the trailing slot,
// the source's settings icon, disconnects the current network or forgets a saved one. No "See all" (user
// 2026-11-22: all networks, scrolled).
QsDetails {
    id: page

    required property var cc

    title: "Internet"
    subtitle: !cc.wifiOn ? "Wi-Fi off" : cc.activeNetwork ? cc.activeSsid : "Not connected"
    busy: cc.wifiOn && cc.wifiScanning

    readonly property var others: cc.wifiOn ? cc.savedNetworks.concat(cc.availableNetworks) : []

    function segmentOf(i, n) {
        return n === 1 ? "single" : i === 0 ? "start" : i === n - 1 ? "end" : "middle";
    }
    function signalIcon(n) {
        const s = Math.round((n?.signalStrength ?? 0) * 100);
        return s >= 75 ? "signal_wifi_4_bar" : s >= 50 ? "network_wifi_3_bar" : s >= 25 ? "network_wifi_2_bar" : "network_wifi_1_bar";
    }

    // Wi-Fi toggle row (desktop-proportioned)
    Item {
        width: parent.width
        height: 52
        StateLayer {
            radius: Motion.shapeLarge
            hovered: wifiRow.containsMouse
            pressed: wifiRow.pressed
        }
        MouseArea {
            id: wifiRow
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: page.cc.toggleWifi()
        }
        Column {
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            StyledText { role: "titleSmall"; text: "Wi-Fi"; color: Colors.on_surface }
            SwapText {
                role: "bodySmall"
                color: Colors.on_surface_variant
                value: !page.cc.wifiOn ? "Off" : page.others.length > 0 ? "Networks available" : "Searching…"
            }
        }
        Switch {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            checked: page.cc.wifiOn
            onToggled: page.cc.toggleWifi()
        }
    }

    // the connected network (settingslib_entry_bg_on: a lone primary entry)
    Collapse {
        width: parent.width
        open: !!page.cc.activeNetwork && page.cc.wifiOn
        gap: 6
        QsDetailEntry {
            active: true
            icon: page.signalIcon(page.cc.activeNetwork)
            title: page.cc.activeNetwork?.name || "Hidden network"
            subtitle: "Connected"
            padEnd: 12
            IconButton {
                size: "xs"
                widthMode: "narrow"
                icon: "link_off"
                iconSize: 18
                contentColor: Colors.on_primary
                onClicked: page.cc.activeNetwork?.disconnect()
                Tooltip { text: "Disconnect" }
            }
        }
    }

    Item { width: 1; height: page.others.length > 0 ? 8 : 0 }

    Column {
        width: parent.width
        spacing: 2
        Repeater {
            model: page.others
            delegate: QsDetailEntry {
                id: row
                required property var modelData
                required property int index
                readonly property var network: modelData
                readonly property bool connecting: network?.state === ConnectionState.Connecting
                readonly property bool secured: !!network && network.security !== WifiSecurityType.Open
                property bool askPassword: false

                width: parent.width
                segment: page.segmentOf(index, page.others.length)
                icon: page.signalIcon(network)
                title: network?.name || "Hidden network"
                subtitle: connecting ? "Connecting…" : network?.known ? "Saved" : secured ? "Secured" : "Open"
                padEnd: 12

                onClicked: {
                    if (connecting)
                        return;
                    if (secured && !network.known)
                        askPassword = !askPassword;
                    else
                        page.cc.connectNetwork(network, "");
                }

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.secured && !row.network?.known
                    name: "lock"
                    size: 18
                    color: row.subColor
                }
                Collapse {
                    horizontal: true
                    open: !!row.network?.known && !row.connecting
                    IconButton {
                        size: "xs"
                        widthMode: "narrow"
                        icon: "delete"
                        iconSize: 18
                        contentColor: row.contentColor
                        onClicked: row.network.forget()
                        Tooltip { text: "Forget network" }
                    }
                }

                // the password field slides open inside the entry
                extra: Collapse {
                    width: parent.width
                    open: row.askPassword
                    Row {
                        spacing: 8
                        bottomPadding: 12
                        TextField {
                            id: pass
                            width: parent.parent.width - 8 - go.width
                            label: "Password"
                            password: true
                            onVisibleChanged: if (visible) forceActiveFocus()
                            onAccepted: text => {
                                page.cc.connectNetwork(row.network, text);
                                row.askPassword = false;
                            }
                        }
                        IconButton {
                            id: go
                            anchors.verticalCenter: pass.verticalCenter
                            icon: "arrow_forward"
                            style: "filled"
                            onClicked: {
                                page.cc.connectNetwork(row.network, pass.text);
                                row.askPassword = false;
                            }
                            Tooltip { text: "Connect" }
                        }
                    }
                }
            }
        }
    }
}
