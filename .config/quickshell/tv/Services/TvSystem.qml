pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire

// TV's system status for its top bar pill and the quick settings sheet (Ui/TvQuick): Wi-Fi (NetworkManager through
// Quickshell.Networking), Bluetooth (BlueZ), the sound outputs (Pipewire; the volume itself is TvState.audio), and
// two of the main shell's switches read and set over its IPC: Do not disturb (`notifications getDnd/setDnd`) and
// keep awake (`tv getKeepAwake/keepAwake`). Those two are asked again each time the sheet opens (refresh()).
// Scanning (Wi-Fi networks, Bluetooth discovery) runs only while the sheet is open (scanning).
Singleton {
    id: sys

    // the sheet is open: scan for networks and devices
    property bool scanning: false

    // ---- Wi-Fi ----
    readonly property var wifiDevice: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property bool wifiOn: Networking.wifiEnabled
    function _isActive(n) { return n && (n.connected === true || n.state === ConnectionState.Connected); }
    readonly property var activeNetwork: {
        if (!wifiDevice || !wifiDevice.networks)
            return null;
        return Array.from(wifiDevice.networks.values).find(n => sys._isActive(n)) ?? null;
    }
    // the connected one first, then saved ones, then the strongest; at most `max`
    readonly property var networks: {
        if (!wifiDevice || !wifiDevice.networks || !wifiOn)
            return [];
        return Array.from(wifiDevice.networks.values).filter(n => n.name !== "")
            .sort((a, b) => (sys._isActive(b) - sys._isActive(a)) || (b.known - a.known) || (b.signalStrength - a.signalStrength))
            .slice(0, 6);
    }
    function wifiIcon(n) {
        if (!wifiOn)
            return "wifi_off";
        if (!n)
            return "signal_wifi_0_bar";
        const s = n.signalStrength;
        return s > 0.75 ? "signal_wifi_4_bar" : s > 0.5 ? "network_wifi_3_bar" : s > 0.25 ? "network_wifi_2_bar" : "network_wifi_1_bar";
    }
    // open networks and saved ones join from TV; a new secured one needs its password typed on the desktop
    function canJoin(n) { return n.known || n.security === WifiSecurityType.Open || n.security === WifiSecurityType.Owe; }
    function setWifi(on) { Networking.wifiEnabled = on; }
    function join(n) {
        if (_isActive(n))
            n.disconnect();
        else if (canJoin(n))
            n.connect();
    }

    // ---- Bluetooth ----
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool btOn: !!adapter && adapter.enabled
    // paired devices (connected first), then named ones nearby while scanning; at most 6
    readonly property var devices: {
        if (!adapter || !adapter.devices || !btOn)
            return [];
        return Array.from(adapter.devices.values)
            .filter(d => d.connected || d.paired)
            .sort((a, b) => (b.connected - a.connected) || (a.name || "").localeCompare(b.name || ""))
            .slice(0, 6);
    }
    readonly property bool btConnected: devices.some(d => d.connected)
    function setBluetooth(on) {
        if (adapter)
            adapter.enabled = on;
    }
    function toggleDevice(d) {
        if (d.connected)
            d.disconnect();
        else
            d.connect();
    }
    function btIcon() { return !btOn ? "bluetooth_disabled" : btConnected ? "bluetooth_connected" : "bluetooth"; }

    // ---- sound outputs (by node type: bound-only properties must never decide the list) ----
    readonly property var sinks: Pipewire.nodes.values.filter(n => n && n.type === PwNodeType.AudioSink)
    readonly property var sink: Pipewire.defaultAudioSink
    function sinkName(n) { return n ? (n.nickname || n.description || n.name) : ""; }
    function setSink(n) { Pipewire.preferredDefaultAudioSink = n; }

    // scan only while the sheet is open
    onScanningChanged: {
        if (wifiDevice && wifiOn)
            wifiDevice.scannerEnabled = scanning;
        if (adapter && btOn && !scanning && adapter.discovering)
            adapter.discovering = false;
        if (scanning)
            refresh();
    }

    // ---- the main shell's switches ----
    property bool dnd: false
    property bool keepAwake: false
    readonly property string mainShell: Quickshell.env("QS_TV_MAIN") || (Quickshell.env("HOME") + "/.config/quickshell/shell.qml")
    readonly property bool hasMain: mainShell !== "none"
    function refresh() {
        if (!hasMain)
            return;
        dndGet.running = true;
        awakeGet.running = true;
    }
    function setDnd(on) {
        dnd = on;
        if (hasMain)
            Quickshell.execDetached(["qs", "ipc", "-p", mainShell, "call", "notifications", "setDnd", on ? "true" : "false"]);
    }
    function setKeepAwake(on) {
        keepAwake = on;
        if (hasMain)
            Quickshell.execDetached(["qs", "ipc", "-p", mainShell, "call", "tv", "keepAwake", on ? "true" : "false"]);
    }
    Process {
        id: dndGet
        command: ["qs", "ipc", "-p", sys.mainShell, "call", "notifications", "getDnd"]
        stdout: StdioCollector { onStreamFinished: sys.dnd = text.trim() === "true" }
    }
    Process {
        id: awakeGet
        command: ["qs", "ipc", "-p", sys.mainShell, "call", "tv", "getKeepAwake"]
        stdout: StdioCollector { onStreamFinished: sys.keepAwake = text.trim() === "true" }
    }
    Component.onCompleted: refresh()
}
