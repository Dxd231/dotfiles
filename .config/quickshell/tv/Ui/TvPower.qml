import QtQuick
import qs
import qs.Components
import qs.Services

// TV's power menu (TvState.sheet "power"): a centre sheet over the dimmed screen (the player too). One row of big
// tiles: Desktop, Sleep, Lock, Restart, Shut down. A resting tile is a circle in its role's container colour; the
// focused one morphs to its own shape (the desktop power menu's: Lock cookie9, Sleep cookie4, Restart sunny, Shut
// down boom) in the role's full colour, grows 1.1 and its label goes bold; the line under the row says what it
// does. Left/Right + OK, Back closes; the pointer hovers and clicks. It opens with the scrim fading in and the
// card rising 24 px from 0.92 on the default spatial spring; it closes the same way, faster. It takes the keys
// while up and gives them back to whatever had them (the home, the player).
Item {
    id: sheet

    anchors.fill: parent

    readonly property bool up: TvState.sheet === "power"
    readonly property var current: TvState.powerActions[TvState.powerIndex]
    Connections {
        target: TvState
        function onPowerIndexChanged() { if (sheet.up) TvState.playCue("move"); }
    }

    SpringValue {
        id: k
        target: sheet.up ? 1 : 0
        stiffness: sheet.up ? 380 : 600
        ratio: sheet.up ? 0.8 : 1
        epsilon: 0.002
    }
    visible: k.value > 0.002

    // the keys: taken on open, handed back on close
    property Item _before: null
    onUpChanged: {
        if (up) {
            _last = Qt.point(-1, -1);
            _before = Window.activeFocusItem;
            keys.forceActiveFocus();
        } else if (keys.activeFocus) {
            if (_before && _before.visible)
                _before.forceActiveFocus();
            _before = null;
        }
    }

    // the scrim; a click on it closes the sheet, and nothing under it gets the pointer
    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.6 * k.value
    }
    MouseArea {
        anchors.fill: parent
        enabled: sheet.up
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onClicked: {
            TvState.playCue("back");
            TvState.closeSheet();
        }
        onWheel: wheel => wheel.accepted = true
    }

    Item {
        id: keys
        focus: false
        Keys.onPressed: event => {
            if (!sheet.up)
                return;
            switch (event.key) {
            case Qt.Key_Left: TvState.sheetKey("left"); break;
            case Qt.Key_Right: TvState.sheetKey("right"); break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
            case Qt.Key_Select:
                if (!event.isAutoRepeat)
                    sheet.pressing = true;
                break;
            case Qt.Key_Escape:
            case Qt.Key_Back:
            case Qt.Key_Backspace:
                TvState.playCue("back");
                TvState.sheetKey("back");
                break;
            case Qt.Key_HomePage: TvState.home(); break;
            }
            // nothing leaks to the home or mpv below
            event.accepted = true;
        }
        Keys.onReleased: event => {
            event.accepted = true;
            if (event.isAutoRepeat || !sheet.pressing)
                return;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space || event.key === Qt.Key_Select) {
                sheet.pressing = false;
                TvState.playCue("select");
                TvState.sheetKey("ok");
            }
        }
    }
    property bool pressing: false
    // hover takes the focus only after a real pointer move: the card opening under a resting pointer must not
    // pull the focus off Desktop (the first position seen after opening is only remembered)
    property point _last: Qt.point(-1, -1)
    function pointerMoved(p) {
        const moved = _last.x >= 0 && (p.x !== _last.x || p.y !== _last.y);
        _last = p;
        return moved;
    }
    onVisibleChanged: if (!visible) pressing = false

    // ---- the card ----
    Item {
        id: card
        width: tiles.width + 2 * 56
        height: col.height + 2 * 48
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 24 * (1 - k.value)
        opacity: Math.min(1, k.value * 1.6)
        scale: 0.92 + 0.08 * k.value

        Elevation {
            anchors.fill: parent
            level: 3
            radius: bg.radius
        }
        Rectangle {
            id: bg
            anchors.fill: parent
            radius: Motion.shapeExtraExtraLarge
            color: Qt.alpha(Colors.surface_container_high, 0.92)
        }
        // clicks on the card itself don't fall through to the scrim
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
        }

        Column {
            id: col
            anchors.centerIn: parent
            spacing: 32

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "headlineMedium"
                preset: "editorial"
                emphasized: true
                text: "Power"
            }

            Row {
                id: tiles
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 24

                Repeater {
                    model: TvState.powerActions
                    delegate: Item {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property bool focused: TvState.powerIndex === index
                        readonly property string role: modelData.role
                        width: 160
                        height: 128 + 16 + 28

                        SpringValue {
                            id: morph
                            target: tile.focused ? 1 : 0
                            stiffness: 420
                            ratio: 0.7
                            epsilon: 0.002
                        }
                        SpringValue {
                            id: grow
                            target: tile.focused ? (sheet.pressing ? TvMetrics.pressScale : TvMetrics.focusScale) : 1
                            stiffness: 800
                            ratio: 0.6
                            epsilon: 0.0005
                        }

                        Item {
                            id: badge
                            width: 128
                            height: 128
                            anchors.horizontalCenter: parent.horizontalCenter
                            scale: grow.value

                            // soft role-colored halo behind the focused power shape
                            Rectangle {
                                anchors.centerIn: parent
                                width: 148
                                height: 148
                                radius: width / 2
                                color: Qt.alpha(sheet.full(tile.role), 0.18)
                                opacity: morph.value
                                visible: opacity > 0.01
                            }
                            MorphShape {
                                anchors.fill: parent
                                fromShape: "circle"
                                shape: tile.modelData.shape
                                morph: morph.value
                                color: tile.focused ? sheet.full(tile.role) : sheet.container(tile.role)
                            }
                            Icon {
                                anchors.centerIn: parent
                                name: tile.modelData.icon
                                size: 48
                                color: tile.focused ? sheet.onFull(tile.role) : sheet.onContainer(tile.role)
                                Behavior on color { ColorFade {} }
                            }
                        }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            role: "titleMedium"
                            emphasized: tile.focused
                            text: tile.modelData.label
                            color: tile.focused ? Colors.on_surface : Colors.on_surface_variant
                        }

                        HoverHandler {
                            cursorShape: Qt.PointingHandCursor
                            onPointChanged: if (hovered && sheet.up && sheet.pointerMoved(point.scenePosition)) TvState.powerIndex = tile.index
                        }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: if (sheet.up) {
                                TvState.playCue("select");
                                TvState.power(tile.modelData.kind);
                            }
                        }
                    }
                }
            }

            SwapText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "bodyLarge"
                color: Colors.on_surface_variant
                value: sheet.current ? sheet.current.desc : ""
            }

            // S3: Calm time-of-day session recap pill
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                height: 42
                width: recapRow.implicitWidth + 32
                radius: height / 2
                color: Colors.surface_container_high

                Row {
                    id: recapRow
                    anchors.centerIn: parent
                    spacing: 12

                    Icon {
                        name: "translate"
                        size: 18
                        color: TvState.accent
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        color: Colors.on_surface_variant
                        text: {
                            const s = TvState.sessionStats;
                            const parts = [];
                            if (s.animeSec >= 60) parts.push(Math.round(s.animeSec / 60) + "m Anime");
                            if (s.gameSec >= 60) parts.push(Math.round(s.gameSec / 60) + "m Games");
                            if (s.ytSec >= 60) parts.push(Math.round(s.ytSec / 60) + "m YouTube");
                            parts.push("Immersion " + s.immersionMin + "/" + s.immersionGoal + "m"
                                + (s.immersionMin >= s.immersionGoal ? " · Goal hit" : ""));
                            return TvWatchlist.vibeMeta.couchPrefix + " · " + parts.join(" · ");
                        }
                    }
                }
            }
        }
    }

    // colour pairs per role: a resting tile wears the container, the focused one the full colour
    function container(role) { return role === "error" ? Colors.error_container : role === "tertiary" ? Colors.tertiary_container : Colors.secondary_container; }
    function onContainer(role) { return role === "error" ? Colors.on_error_container : role === "tertiary" ? Colors.on_tertiary_container : Colors.on_secondary_container; }
    function full(role) { return role === "error" ? Colors.error : role === "tertiary" ? Colors.tertiary : Colors.primary; }
    function onFull(role) { return role === "error" ? Colors.on_error : role === "tertiary" ? Colors.on_tertiary : Colors.on_primary; }
}
