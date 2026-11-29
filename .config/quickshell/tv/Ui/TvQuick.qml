import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// TV's quick settings (TvState.sheet "quick"): a right side sheet over the dimmed screen, opened from the top bar's
// status pill, `q` / the Menu key, or IPC `tv quick`. One expressive list in groups: Sound (a volume track, then
// the outputs with a check on the current one), Wi-Fi (switch, then up to six networks), Bluetooth (switch, then
// the paired devices), the main shell's Keep awake and Do not disturb, and Help (opens the cheat sheet, TvHelp). Rows are 72 high on
// surface_container_high, 2 px apart, corners 4 inside a group and 16 at its ends, the focused row 16 all round
// on TvState.accentContainer with the focus layer. Up/Down move, OK acts (Left/Right step the volume), Back closes; the list scrolls to keep
// the focused row in view. It slides in 48 px from the right edge and fades; it takes the keys while up and hands
// them back on close. Scanning for networks and devices runs only while it is open (TvSystem.scanning).
Item {
    id: quick

    anchors.fill: parent

    readonly property bool up: TvState.sheet === "quick"
    Binding {
        target: TvSystem
        property: "scanning"
        value: quick.up
    }

    SpringValue {
        id: k
        target: quick.up ? 1 : 0
        stiffness: quick.up ? 380 : 600
        ratio: quick.up ? 0.85 : 1
        epsilon: 0.002
    }
    visible: k.value > 0.002

    // ---- the rows: { kind, group (label over the group's first row), ... } ----
    readonly property var rows: {
        const r = [];
        r.push({ key: "volume", kind: "volume", group: "Sound" });
        for (const n of TvSystem.sinks)
            r.push({ key: "sink:" + n.id, kind: "sink", node: n });
        r.push({ key: "wifi", kind: "wifi", group: "Wi-Fi" });
        for (const n of TvSystem.networks)
            r.push({ key: "net:" + n.name, kind: "net", net: n });
        r.push({ key: "bt", kind: "bt", group: "Bluetooth" });
        for (const d of TvSystem.devices)
            r.push({ key: "dev:" + d.address, kind: "dev", dev: d });
        r.push({ key: "awake", kind: "awake", group: "Screen" });
        r.push({ key: "theater", kind: "theater" });
        r.push({ key: "sleep", kind: "sleep" });
        r.push({ key: "dnd", kind: "dnd" });
        r.push({ key: "uiSounds", kind: "uiSounds" });
        r.push({ key: "ambient", kind: "ambient" });
        r.push({ key: "remote", kind: "remote", group: "Remote" });
        r.push({ key: "help", kind: "help", group: "Help" });
        r.push({ key: "settings", kind: "settings" });
        return r;
    }
    readonly property var sleepChoices: [
        { mode: "off", label: "Off" },
        { mode: "epEnd", label: "Ep" },
        { mode: "15", label: "15m" },
        { mode: "30", label: "30m" },
        { mode: "60", label: "60m" }
    ]
    readonly property int sleepIndex: {
        const i = sleepChoices.findIndex(c => c.mode === TvState.sleepMode);
        return i >= 0 ? i : 0;
    }
    readonly property var ambientChoices: [
        { sec: 0, label: "Off" },
        { sec: 60, label: "1m" },
        { sec: 120, label: "2m" },
        { sec: 300, label: "5m" },
        { sec: 600, label: "10m" }
    ]
    readonly property int ambientIndex: {
        const i = ambientChoices.findIndex(c => c.sec === TvState.ambientTimeoutSec);
        return i >= 0 ? i : 2;
    }

    property int index: 0
    // the focus a hover gave holds the list's scroll where it is (the list never scrolls under the pointer); a
    // key or wheel step lets it follow the focus again
    property bool _hovering: false
    property bool hoverHeld: false
    onIndexChanged: {
        hoverHeld = _hovering;
        if (up)
            TvState.playCue("move");
    }
    function hoverPick(i) {
        _hovering = true;
        index = i;
        _hovering = false;
    }
    onUpChanged: {
        if (up) {
            index = 0;
            hoverHeld = false;
            _last = Qt.point(-1, -1);
            _before = Window.activeFocusItem;
            keys.forceActiveFocus();
        } else if (keys.activeFocus) {
            if (_before && _before.visible)
                _before.forceActiveFocus();
            _before = null;
        }
    }
    onRowsChanged: index = Math.min(index, rows.length - 1)

    function act(r, how) {
        switch (r.kind) {
        case "volume":
            if (how === "left" || how === "right")
                TvState.volume(how === "right" ? "up" : "down");
            else
                TvState.volume("mute");
            break;
        case "sink": TvSystem.setSink(r.node); break;
        case "wifi": TvSystem.setWifi(!TvSystem.wifiOn); break;
        case "net":
            if (!TvSystem.canJoin(r.net))
                TvState.say("Join new networks from the desktop", "wifi_lock");
            else
                TvSystem.join(r.net);
            break;
        case "bt": TvSystem.setBluetooth(!TvSystem.btOn); break;
        case "dev": TvSystem.toggleDevice(r.dev); break;
        case "awake": TvSystem.setKeepAwake(!TvSystem.keepAwake); break;
        case "theater": TvState.setTheaterMode(!TvState.theaterMode); break;
        case "sleep": {
            const d = how === "left" ? -1 : 1;
            const n = sleepChoices.length;
            const next = how === "left" || how === "right"
                ? Math.max(0, Math.min(n - 1, sleepIndex + d))
                : (sleepIndex + 1) % n;
            TvState.setSleepTimer(sleepChoices[next].mode);
            break;
        }
        case "dnd": TvSystem.setDnd(!TvSystem.dnd); break;
        case "uiSounds": TvState.setUiSounds(!TvState.uiSounds); break;
        case "ambient": {
            const d = how === "left" ? -1 : 1;
            const n = ambientChoices.length;
            const next = how === "left" || how === "right"
                ? Math.max(0, Math.min(n - 1, ambientIndex + d))
                : (ambientIndex + 1) % n;
            TvState.setAmbientTimeout(ambientChoices[next].sec);
            break;
        }
        // the phone remote pairing card takes over: close this sheet first so focus hands off cleanly
        case "remote":
            TvState.playCue("select");
            TvState.closeSheet();
            Qt.callLater(() => TvState.openPair(false));
            return;
        // the cheat sheet takes over: this sheet closes first (it hands the keys back), then help opens
        case "help":
            TvState.playCue("select");
            TvState.closeSheet();
            Qt.callLater(() => TvState.openSheet("help"));
            return;
        // the Settings page (it closes this sheet itself)
        case "settings":
            TvState.playCue("select");
            TvState.openSettings("general");
            return;
        }
        TvState.playCue("select");
    }
    Connections {
        target: TvState
        function onQuickKey(name) {
            if (name === "up")
                quick.index = Math.max(0, quick.index - 1);
            else if (name === "down")
                quick.index = Math.min(quick.rows.length - 1, quick.index + 1);
            else if (name === "ok")
                quick.act(quick.rows[quick.index], "ok");
            else if (quick.rows[quick.index].kind === "volume" || quick.rows[quick.index].kind === "ambient")
                quick.act(quick.rows[quick.index], name);
        }
    }

    // the keys: taken on open, handed back on close
    property Item _before: null
    property bool pressing: false
    onVisibleChanged: if (!visible) pressing = false
    Item {
        id: keys
        Keys.onPressed: event => {
            if (!quick.up)
                return;
            TvState.keysDrive();
            switch (event.key) {
            case Qt.Key_Up: TvState.sheetKey("up"); break;
            case Qt.Key_Down: TvState.sheetKey("down"); break;
            case Qt.Key_Left: TvState.sheetKey("left"); break;
            case Qt.Key_Right: TvState.sheetKey("right"); break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
            case Qt.Key_Select:
                if (!event.isAutoRepeat)
                    quick.pressing = true;
                break;
            case Qt.Key_Escape:
            case Qt.Key_Back:
            case Qt.Key_Backspace:
            case Qt.Key_Q:
            case Qt.Key_Menu:
                TvState.playCue("back");
                TvState.sheetKey("back");
                break;
            case Qt.Key_HomePage: TvState.home(); break;
            }
            event.accepted = true;
        }
        Keys.onReleased: event => {
            event.accepted = true;
            if (event.isAutoRepeat || !quick.pressing)
                return;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space || event.key === Qt.Key_Select) {
                quick.pressing = false;
                TvState.sheetKey("ok");
            }
        }
    }
    // hover takes the focus only after a real pointer move (not the sheet sliding in under a resting pointer)
    property point _last: Qt.point(-1, -1)
    function pointerMoved(p) {
        const moved = _last.x >= 0 && (p.x !== _last.x || p.y !== _last.y);
        _last = p;
        return moved;
    }

    // the scrim; a click on it closes the sheet
    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.4 * k.value
    }
    MouseArea {
        anchors.fill: parent
        enabled: quick.up
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onClicked: {
            TvState.playCue("back");
            TvState.closeSheet();
        }
        onWheel: wheel => wheel.accepted = true
    }

    // ---- the sheet ----
    Item {
        id: sheet
        width: 600
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: 24
        x: parent.width - width - 24 + 48 * (1 - k.value)
        opacity: Math.min(1, k.value * 1.6)

        Elevation {
            anchors.fill: parent
            level: 3
            radius: bg.radius
        }
        Rectangle {
            id: bg
            anchors.fill: parent
            radius: Motion.shapeExtraExtraLarge
            color: Colors.surface_container
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onWheel: wheel => {
                quick.index = Math.max(0, Math.min(quick.rows.length - 1, quick.index + (wheel.angleDelta.y < 0 ? 1 : -1)));
            }
        }

        StyledText {
            id: title
            x: 40
            y: 40
            role: "headlineSmall"
            preset: "editorial"
            emphasized: true
            text: "Quick settings"
        }

        // where each row sits (a group's first row carries its label above it)
        readonly property int labelH: 48
        readonly property int groupGap: 16
        function rowY(i) {
            let y = 0;
            for (let j = 0; j < i; j++)
                y += (quick.rows[j].group && j > 0 ? sheet.groupGap : 0) + (quick.rows[j].group ? sheet.labelH : 0) + TvMetrics.listRowH + TvMetrics.listGap;
            return y + (quick.rows[i] && quick.rows[i].group ? (i > 0 ? sheet.groupGap : 0) + sheet.labelH : 0);
        }
        readonly property real _want: {
            const at = rowY(quick.index);
            return Math.max(0, Math.min(list.height - view.height, at - view.height / 2 + TvMetrics.listRowH / 2));
        }
        property real _held: 0
        Connections {
            target: quick
            function onHoverHeldChanged() { if (quick.hoverHeld) sheet._held = scroll.value; }
        }
        SpringValue {
            id: scroll
            target: quick.hoverHeld ? sheet._held : sheet._want
            stiffness: 380
            ratio: 0.85
            epsilon: 0.3
        }

        ClippingRectangle {
            id: view
            x: 24
            y: title.y + title.height + 16
            width: parent.width - 48
            height: parent.height - y - 24
            radius: Motion.shapeLarge
            color: "transparent"

            Column {
                id: list
                y: -scroll.value
                width: parent.width
                spacing: TvMetrics.listGap

                Repeater {
                    // keyed: a scan reply re-sorting the networks moves rows instead of rebuilding the list
                    model: KeyedModel {
                        id: rowModel
                        values: quick.rows
                    }
                    delegate: Item {
                        id: row
                        required property string key
                        required property int index
                        readonly property var modelData: rowModel.byKey[key] || ({ kind: "" })
                        readonly property string kind: modelData.kind
                        readonly property bool focused: quick.index === index
                        readonly property bool first: !!modelData.group
                        readonly property bool last: index === quick.rows.length - 1 || !!(quick.rows[index + 1] || {}).group
                        readonly property int head: first ? (index > 0 ? sheet.groupGap : 0) + sheet.labelH : 0
                        width: list.width
                        height: head + TvMetrics.listRowH

                        // what the row says: the title, a line under it, a leading glyph, the trailing control
                        readonly property bool selected: kind === "sink" ? TvSystem.sink === modelData.node
                            : kind === "net" ? TvSystem._isActive(modelData.net)
                            : kind === "dev" ? modelData.dev.connected : false
                        readonly property var switchOn: kind === "wifi" ? TvSystem.wifiOn : kind === "bt" ? TvSystem.btOn
                            : kind === "awake" ? TvSystem.keepAwake : kind === "theater" ? TvState.theaterMode
                            : kind === "dnd" ? TvSystem.dnd : kind === "uiSounds" ? TvState.uiSounds : null
                        readonly property string label: {
                            switch (kind) {
                            case "volume": return "Volume";
                            case "sink": return TvSystem.sinkName(modelData.node);
                            case "wifi": return "Wi-Fi";
                            case "net": return modelData.net.name;
                            case "bt": return "Bluetooth";
                            case "dev": return modelData.dev.name || modelData.dev.deviceName;
                            case "awake": return "Keep awake";
                            case "theater": return "Theater mode";
                            case "sleep": return "Sleep timer";
                            case "dnd": return "Do not disturb";
                            case "uiSounds": return "UI sounds";
                            case "ambient": return "Idle ambient";
                            case "remote": return "Phone remote";
                            case "help": return "Keys and mouse";
                            case "settings": return "All settings";
                            }
                            return "";
                        }
                        readonly property string sub: {
                            switch (kind) {
                            case "wifi": return !TvSystem.wifiOn ? "Off" : TvSystem.activeNetwork ? TvSystem.activeNetwork.name : "Not connected";
                            case "net": return row.selected ? "Connected" : modelData.net.known ? "Saved" : TvSystem.canJoin(modelData.net) ? "Open" : "Needs a password";
                            case "bt": {
                                if (!TvSystem.btOn)
                                    return "Off";
                                const c = TvSystem.devices.filter(d => d.connected);
                                return c.length > 0 ? c.map(d => d.name).join(", ") : "Not connected";
                            }
                            case "dev": return (row.selected ? "Connected" : "Paired") + (modelData.dev.batteryAvailable ? " · " + Math.round(modelData.dev.battery * 100) + " %" : "");
                            case "awake": return "The screen stays on";
                            case "theater": return "DND, quiet cues, deeper cinema dim";
                            case "sleep": return TvState.sleepMode === "off" ? "Pause & sleep later"
                                : TvState.sleepMode === "epEnd" ? "At end of episode"
                                : Math.max(1, Math.ceil(TvState.sleepRemainingSec / 60)) + " min remaining";
                            case "dnd": return "Notifications stay quiet";
                            case "uiSounds": return "Subtle focus and action cues";
                            case "ambient": return "After inactivity";
                            case "remote":
                                if (!TvRemote.up)
                                    return "Not running";
                                if (TvRemote.clients > 0)
                                    return TvRemote.clients === 1 ? "1 phone connected" : TvRemote.clients + " phones connected";
                                if (TvRemote.paired.length > 0)
                                    return TvRemote.paired.length === 1 ? "1 paired phone" : TvRemote.paired.length + " paired phones";
                                return "Scan a QR code to pair";
                            case "help": return "Every key and mouse way, here and in the player";
                            }
                            return "";
                        }
                        readonly property string glyph: {
                            switch (kind) {
                            case "sink": return /head/i.test(label) ? "headphones" : "speaker";
                            case "wifi": return TvSystem.wifiIcon(TvSystem.activeNetwork);
                            case "net": return TvSystem.wifiIcon(modelData.net);
                            case "bt": return TvSystem.btIcon();
                            case "dev": return /head|audio|ear/i.test(modelData.dev.icon || "") ? "headphones" : "bluetooth";
                            case "awake": return "coffee";
                            case "theater": return "theaters";
                            case "sleep": return "bedtime";
                            case "dnd": return "do_not_disturb_on";
                            case "uiSounds": return TvState.uiSounds ? "volume_up" : "volume_off";
                            case "ambient": return "wallpaper";
                            case "remote": return "mobile";
                            case "help": return "keyboard";
                            }
                            return "";
                        }

                        StyledText {
                            visible: row.first
                            x: 16
                            y: row.head - sheet.labelH + 12
                            role: "titleSmall"
                            preset: "eyebrow"
                            emphasized: true
                            color: Colors.on_surface_variant
                            text: row.modelData.group || ""
                        }

                        Item {
                            id: plate
                            y: row.head
                            width: parent.width
                            height: TvMetrics.listRowH

                            SpringValue {
                                id: rc
                                target: row.focused ? 1 : 0
                                stiffness: 800
                                ratio: 0.8
                                epsilon: 0.002
                            }
                            readonly property real _in: Motion.shapeExtraSmall + (Motion.shapeLarge - Motion.shapeExtraSmall) * rc.value
                            // focused = M3E accentContainer fill with its own content colour, outshouting selected cleanly without stark white
                            readonly property bool _lit: row.focused && quick.up
                            readonly property color _bg: _lit ? TvState.accentContainer : row.selected ? Colors.secondary_container : Colors.surface_container_high
                            readonly property color _fg: _lit ? TvState.textOnAccentContainer : row.selected ? Colors.on_secondary_container : Colors.on_surface
                            readonly property color _fg2: _lit || row.selected ? Qt.alpha(_fg, 0.8) : Colors.on_surface_variant
                            Rectangle {
                                anchors.fill: parent
                                topLeftRadius: row.first ? Motion.shapeLarge : plate._in
                                topRightRadius: row.first ? Motion.shapeLarge : plate._in
                                bottomLeftRadius: row.last ? Motion.shapeLarge : plate._in
                                bottomRightRadius: row.last ? Motion.shapeLarge : plate._in
                                color: plate._bg
                                Behavior on color { ColorFade {} }
                                StateLayer {
                                    tint: plate._fg
                                    focused: row.focused && quick.up
                                    pressed: row.focused && quick.pressing
                                }
                            }

                            // ---- the volume row: glyph, a track, the level ----
                            Item {
                                id: vol
                                visible: row.kind === "volume"
                                anchors.fill: parent
                                readonly property var audio: TvState.audio
                                readonly property real level: audio ? Math.max(0, Math.min(1, audio.volume)) : 0
                                readonly property bool muted: audio ? audio.muted : false
                                SpringValue {
                                    id: volFill
                                    target: vol.muted ? 0 : vol.level
                                    stiffness: 700
                                    ratio: 0.9
                                    epsilon: 0.002
                                }
                                Icon {
                                    x: 24
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: vol.muted ? "volume_off" : vol.level < 0.4 ? "volume_down" : "volume_up"
                                    size: 28
                                    color: plate._fg
                                }
                                Rectangle {
                                    id: track
                                    x: 72
                                    width: parent.width - x - 88
                                    height: 24
                                    anchors.verticalCenter: parent.verticalCenter
                                    radius: height / 2
                                    color: plate._lit ? Qt.alpha(TvState.textOnAccentContainer, 0.22) : Colors.secondary_container
                                    Behavior on color { ColorFade {} }
                                    Rectangle {
                                        width: Math.max(height, parent.width * volFill.value)
                                        height: parent.height
                                        radius: height / 2
                                        color: vol.muted ? (plate._lit ? Qt.alpha(TvState.textOnAccentContainer, 0.35) : Colors.surface_container_highest) : (plate._lit ? TvState.accent : Colors.primary)
                                        Behavior on color { ColorFade {} }
                                    }
                                    TapHandler {
                                        gesturePolicy: TapHandler.WithinBounds
                                        onTapped: (ev, button) => {
                                            if (!vol.audio)
                                                return;
                                            vol.audio.muted = false;
                                            vol.audio.volume = Math.max(0, Math.min(1, ev.position.x / track.width));
                                        }
                                    }
                                }
                                StyledText {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 24
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 48
                                    horizontalAlignment: Text.AlignRight
                                    role: "titleMedium"
                                    preset: "clock"
                                    emphasized: true
                                    color: plate._fg
                                    text: vol.muted ? "Off" : Math.round(vol.level * 100)
                                }
                            }

                            // ---- every other row: glyph, title + line, trailing switch / check / lock ----
                            Icon {
                                visible: row.kind !== "volume"
                                x: 24
                                anchors.verticalCenter: parent.verticalCenter
                                name: row.glyph || "tune"
                                size: 28
                                color: plate._fg2
                            }
                            Column {
                                visible: row.kind !== "volume"
                                x: 72
                                width: parent.width - x - (row.kind === "ambient" ? ambientRow.width + 32 : row.kind === "sleep" ? sleepRow.width + 32 : 104)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                StyledText {
                                    width: parent.width
                                    role: "titleMedium"
                                    emphasized: row.focused || row.selected
                                    elide: Text.ElideRight
                                    color: plate._fg
                                    text: row.label
                                }
                                SwapText {
                                    visible: row.sub !== ""
                                    width: parent.width
                                    role: "bodyMedium"
                                    elide: Text.ElideRight
                                    color: plate._fg2
                                    value: row.sub
                                }
                            }
                            Row {
                                id: sleepRow
                                visible: row.kind === "sleep"
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Repeater {
                                    model: quick.sleepChoices
                                    delegate: ConnectedButton {
                                        required property var modelData
                                        required property int index
                                        height: 40
                                        position: index === 0 ? "first" : index === quick.sleepChoices.length - 1 ? "last" : "middle"
                                        text: modelData.label
                                        showCheck: false
                                        selected: TvState.sleepMode === modelData.mode
                                        onClicked: {
                                            quick.index = row.index;
                                            TvState.setSleepTimer(modelData.mode);
                                            TvState.playCue("select");
                                        }
                                    }
                                }
                            }
                            Row {
                                id: ambientRow
                                visible: row.kind === "ambient"
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Repeater {
                                    model: quick.ambientChoices
                                    delegate: ConnectedButton {
                                        required property var modelData
                                        required property int index
                                        height: 40
                                        position: index === 0 ? "first" : index === quick.ambientChoices.length - 1 ? "last" : "middle"
                                        text: modelData.label
                                        showCheck: false
                                        selected: TvState.ambientTimeoutSec === modelData.sec
                                        onClicked: {
                                            quick.index = row.index;
                                            TvState.setAmbientTimeout(modelData.sec);
                                            TvState.playCue("select");
                                        }
                                    }
                                }
                            }
                            Switch {
                                visible: row.switchOn !== null
                                anchors.right: parent.right
                                anchors.rightMargin: 24
                                anchors.verticalCenter: parent.verticalCenter
                                checked: row.switchOn === true
                                onToggled: quick.act(row.modelData, "ok")
                            }
                            Icon {
                                visible: row.switchOn === null && row.kind !== "volume" && (row.selected || row.kind === "remote" || row.kind === "help" || row.kind === "settings" || row.kind === "net" && !TvSystem.canJoin(row.modelData.net))
                                anchors.right: parent.right
                                anchors.rightMargin: 24
                                anchors.verticalCenter: parent.verticalCenter
                                name: row.selected ? "check" : row.kind === "remote" || row.kind === "help" || row.kind === "settings" ? "chevron_right" : "lock"
                                size: 24
                                color: plate._fg2
                            }

                            HoverHandler {
                                cursorShape: Qt.PointingHandCursor
                                onPointChanged: if (hovered && quick.up && quick.pointerMoved(point.scenePosition)) quick.hoverPick(row.index)
                            }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                enabled: row.kind !== "volume" && row.kind !== "ambient"
                                onTapped: {
                                    quick.index = row.index;
                                    quick.act(row.modelData, "ok");
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
