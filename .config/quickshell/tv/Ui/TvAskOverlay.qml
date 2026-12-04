import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Arc 5 / G6: "Ask Gemini" Luminous Spotlight Concierge (TvState.sheet === "ask", hotkey G).
// Full-bleed cinema scrim + tonal ambient glow, Spotlight floating 68 px search capsule,
// suggested prompt chips, expressive LoadingIndicator, and 4 large luminous playable cards
// with crisp non-truncated reason chips.
Item {
    id: root
    anchors.fill: parent
    readonly property bool open: TvState.sheet === "ask"

    // zone: "input" | "chips" | "picks"
    property string zone: "input"
    property int chipIndex: 0
    property int pickIndex: 0
    property Item _before: null

    function _leaveInput() {
        inputField.focus = false;
        if (_before)
            _before.forceActiveFocus();
    }

    onOpenChanged: {
        if (open) {
            _before = Window.activeFocusItem;
            zone = "input";
            chipIndex = 0;
            pickIndex = 0;
            inputField.forceActiveFocus();
        } else if (_before) {
            _before.forceActiveFocus();
            _before = null;
        }
    }

    Connections {
        target: TvState
        function onAskKey(name) {
            if (name === "down") {
                if (root.zone === "input") root.zone = "chips";
                else if (root.zone === "chips" && TvAsk.picks.length > 0) { root.zone = "picks"; root.pickIndex = 0; }
                TvState.playCue("move");
            } else if (name === "up") {
                if (root.zone === "picks") root.zone = "chips";
                else if (root.zone === "chips") { root.zone = "input"; inputField.forceActiveFocus(); }
                TvState.playCue("move");
            } else if (name === "left" || name === "right") {
                const d = name === "right" ? 1 : -1;
                if (root.zone === "chips") {
                    root.chipIndex = Math.max(0, Math.min(TvAsk.suggestions.length - 1, root.chipIndex + d));
                    TvState.playCue("move");
                } else if (root.zone === "picks") {
                    root.pickIndex = Math.max(0, Math.min(TvAsk.picks.length - 1, root.pickIndex + d));
                    TvState.playCue("move");
                }
            } else if (name === "ok") {
                if (root.zone === "input") {
                    if (inputField.text.trim() !== "") {
                        TvAsk.ask(inputField.text);
                        root.zone = "picks";
                        root.pickIndex = 0;
                    }
                } else if (root.zone === "chips") {
                    const q = TvAsk.suggestions[root.chipIndex];
                    if (q) {
                        inputField.text = q;
                        TvAsk.ask(q);
                        root.zone = "picks";
                        root.pickIndex = 0;
                    }
                } else if (root.zone === "picks") {
                    const p = TvAsk.picks[root.pickIndex];
                    if (p && p.item) {
                        TvState.closeSheet();
                        TvState.playCue("open");
                        TvState.openDetails(p.item);
                    }
                }
            }
        }
    }

    SpringValue {
        id: showK
        target: root.open ? 1 : 0
        stiffness: root.open ? 340 : 580
        ratio: 0.86
        epsilon: 0.002
    }

    opacity: showK.value
    visible: showK.value > 0.002
    enabled: open

    // Full-bleed solid M3E backdrop scrim
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colors.surface, 0.92)
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => { if (mouse.button === Qt.RightButton) TvState.closeSheet(); }
        onWheel: wheel => {
            TvState.keysDrive();
            if (wheel.angleDelta.y > 0) TvState.sheetKey("left");
            else if (wheel.angleDelta.y < 0) TvState.sheetKey("right");
        }
    }

    // Main centered Spotlight column (open cinema layout, not a cramped dark box!)
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: TvMetrics.safeTop + 36
        width: Math.min(parent.width - 2 * TvMetrics.safeX, 1520)
        spacing: 26
        transform: Translate { y: (1 - showK.value) * 28 }

        // Header row
        Item {
            width: parent.width
            height: 52

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 14

                ShapeBadge {
                    width: 46; height: 46
                    shapeRest: "softBurst"
                    calmRest: false
                    color: TvState.accentContainer
                    anchors.verticalCenter: parent.verticalCenter
                    Icon {
                        anchors.centerIn: parent
                        name: "auto_awesome"
                        size: 24
                        color: TvState.textOnAccentContainer
                    }
                }
                StyledText {
                    role: "headlineMedium"
                    preset: "editorial"
                    emphasized: true
                    color: Colors.on_surface
                    text: "Ask Gemini"
                    anchors.verticalCenter: parent.verticalCenter
                }
                Rectangle {
                    height: 30
                    width: modeTxt.implicitWidth + 24
                    radius: height / 2
                    color: TvAsk.hasKey ? TvState.accentContainer : Colors.surface_container_high
                    anchors.verticalCenter: parent.verticalCenter
                    StyledText {
                        id: modeTxt
                        anchors.centerIn: parent
                        role: "labelMedium"
                        emphasized: true
                        color: TvAsk.hasKey ? TvState.textOnAccentContainer : Colors.on_surface_variant
                        text: TvAsk.hasKey ? TvAsk.model : "Local matcher · add API key in Settings"
                    }
                }
            }

            TvBarButton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                icon: "close"
                onClicked: TvState.closeSheet()
            }
        }

        // Spotlight 70 px full-round search capsule
        Item {
            id: searchPill
            width: parent.width
            height: 70

            Elevation {
                anchors.fill: parent
                radius: height / 2
                level: root.zone === "input" ? 3 : 2
            }

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: root.zone === "input" ? Colors.surface_container_highest : Colors.surface_container_high
                Behavior on color { ColorFade {} }

                // Subtle tonal wash when focused
                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: Qt.alpha(TvState.accent, root.zone === "input" ? 0.08 : 0.0)
                    Behavior on color { ColorFade {} }
                }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 28
                    anchors.rightMargin: 10
                    spacing: 16

                    Icon {
                        name: "auto_awesome"
                        size: 26
                        color: TvState.accent
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    TextInput {
                        id: inputField
                        width: parent.width - 26 - 140 - 32
                        anchors.verticalCenter: parent.verticalCenter
                        color: Colors.on_surface
                        selectionColor: TvState.accent
                        selectedTextColor: TvState.textOnAccent
                        font.family: Typography.family
                        font.pixelSize: 22
                        font.weight: Font.Medium
                        clip: true

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: inputField.text === ""
                            role: "titleLarge"
                            color: Colors.on_surface_variant
                            text: TvWatchlist.vibeMeta.askPlaceholder
                        }

                        Keys.onReturnPressed: {
                            TvAsk.ask(inputField.text);
                            root.zone = "picks";
                            root.pickIndex = 0;
                            root._leaveInput();
                        }
                        Keys.onEscapePressed: TvState.closeSheet()
                        Keys.onDownPressed: {
                            root.zone = "chips";
                            root._leaveInput();
                        }
                    }

                    TvPill {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Ask"
                        icon: "auto_awesome"
                        filled: true
                        onClicked: {
                            TvAsk.ask(inputField.text);
                            root.zone = "picks";
                            root.pickIndex = 0;
                            root._leaveInput();
                        }
                    }
                }
            }
        }

        // Suggested prompt pills
        Row {
            spacing: 12
            Repeater {
                model: TvAsk.suggestions
                delegate: Rectangle {
                    id: ch
                    required property string modelData
                    required property int index
                    readonly property bool focused: root.zone === "chips" && root.chipIndex === index
                    height: 44
                    width: chTxt.implicitWidth + 36
                    radius: height / 2
                    color: focused ? TvState.accentContainer : Qt.alpha(Colors.surface_container_high, 0.85)
                    Behavior on color { ColorFade {} }

                    StyledText {
                        id: chTxt
                        anchors.centerIn: parent
                        role: "labelLarge"
                        preset: "badge"
                        emphasized: ch.focused
                        active: ch.focused
                        color: ch.focused ? TvState.textOnAccentContainer : Colors.on_surface
                        text: ch.modelData
                    }

                    StateLayer {
                        tint: ch.focused ? TvState.textOnAccentContainer : Colors.on_surface
                        hovered: chH.hovered
                        radius: parent.radius
                    }
                    HoverHandler {
                        id: chH
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: if (hovered && TvState.pointerMode) { root.zone = "chips"; root.chipIndex = ch.index; }
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: {
                            inputField.text = ch.modelData;
                            TvAsk.ask(ch.modelData);
                            root.zone = "picks";
                            root.pickIndex = 0;
                            root._leaveInput();
                        }
                    }
                }
            }
        }

        // Thinking indicator (> 5 s AI query: M3E indeterminate circular wavy progress)
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            topPadding: 80
            spacing: 18
            visible: TvAsk.loading
            WavyRing {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 64
                height: 64
                thickness: 6
                amplitude: 2.5
                waves: 0
                indeterminate: true
                waving: TvAsk.loading
                activeColor: TvState.accent
                trackColor: TvState.accentContainer
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "titleLarge"
                color: Colors.on_surface_variant
                text: "Scanning your library…"
            }
        }

        // Response + 4 Large Luminous Playable Cards
        Column {
            width: parent.width
            topPadding: 14
            spacing: 22
            visible: !TvAsk.loading && (TvAsk.reply !== "" || TvAsk.picks.length > 0)

            Row {
                width: parent.width
                spacing: 14
                visible: TvAsk.reply !== ""

                Rectangle {
                    visible: TvAsk.mood !== ""
                    height: 34
                    width: mLbl.implicitWidth + 24
                    radius: height / 2
                    color: TvState.accent
                    anchors.verticalCenter: parent.verticalCenter
                    StyledText {
                        id: mLbl
                        anchors.centerIn: parent
                        role: "labelLarge"
                        preset: "badge"
                        emphasized: true
                        color: TvState.textOnAccent
                        text: TvAsk.mood
                    }
                }
                StyledText {
                    width: parent.width - 180
                    anchors.verticalCenter: parent.verticalCenter
                    role: "headlineSmall"
                    color: Colors.on_surface
                    text: TvAsk.reply
                    maximumLineCount: 2
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                }
            }

            Row {
                width: parent.width
                spacing: 22
                visible: TvAsk.picks.length > 0

                Repeater {
                    model: TvAsk.picks.slice(0, 4)
                    delegate: Item {
                        id: pk
                        required property var modelData
                        required property int index
                        readonly property bool focused: root.zone === "picks" && root.pickIndex === index
                        width: (parent.width - 3 * 22) / 4
                        height: 368

                        SpringValue {
                            id: pkScale
                            target: pk.focused ? 1.07 : 1.0
                            stiffness: 700
                            ratio: 0.65
                        }
                        SpringValue {
                            id: pkRad
                            target: pk.focused ? Motion.shapeExtraLargeIncreased : Motion.shapeExtraLarge
                            stiffness: 700
                            ratio: 0.65
                            epsilon: 0.1
                        }

                        Item {
                            anchors.fill: parent
                            scale: pkScale.value
                            opacity: root.zone === "picks" && !pk.focused ? TvMetrics.dimOthers : 1.0
                            Behavior on opacity { Fade {} }

                            Elevation {
                                anchors.fill: parent
                                radius: pkRad.value
                                level: pk.focused ? 3 : 1
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: pkRad.value
                                color: pk.focused ? TvState.accentContainer : Colors.surface_container_high
                                Behavior on color { ColorFade {} }

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 14

                                    ClippingRectangle {
                                        width: parent.width
                                        height: 204
                                        radius: Motion.shapeLarge
                                        color: Colors.surface_container
                                        Image {
                                            anchors.fill: parent
                                            source: pk.modelData.item.backdrop || pk.modelData.item.thumb || pk.modelData.item.poster || ""
                                            fillMode: Image.PreserveAspectCrop
                                            sourceSize.width: 420
                                            asynchronous: true
                                        }
                                        // Crisp reason badge floating bottom-left on artwork
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.bottom: parent.bottom
                                            anchors.margins: 10
                                            height: 28
                                            width: Math.min(parent.width - 20, rsnTxt.implicitWidth + 20)
                                            radius: height / 2
                                            color: pk.focused ? TvState.accent : Qt.alpha(Colors.surface_container_lowest, 0.86)
                                            StyledText {
                                                id: rsnTxt
                                                anchors.centerIn: parent
                                                width: Math.min(implicitWidth, pk.width - 68)
                                                role: "labelMedium"
                                                emphasized: true
                                                color: pk.focused ? TvState.textOnAccent : TvState.accent
                                                text: pk.modelData.reason || pk.modelData.item.detail || ""
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    Column {
                                        width: parent.width
                                        spacing: 4
                                        StyledText {
                                            width: parent.width
                                            role: "titleLarge"
                                            emphasized: true
                                            jp: !!pk.modelData.item.jp
                                            color: pk.focused ? TvState.textOnAccentContainer : Colors.on_surface
                                            text: pk.modelData.item.title || ""
                                            maximumLineCount: 2
                                            wrapMode: Text.WordWrap
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            width: parent.width
                                            role: "bodyMedium"
                                            color: pk.focused ? Qt.alpha(TvState.textOnAccentContainer, 0.82) : Colors.on_surface_variant
                                            text: pk.modelData.item.detail || ""
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                StateLayer {
                                    tint: pk.focused ? TvState.textOnAccentContainer : Colors.on_surface
                                    hovered: pkH.hovered
                                    radius: pkRad.value
                                }
                            }
                        }

                        HoverHandler {
                            id: pkH
                            cursorShape: Qt.PointingHandCursor
                            onHoveredChanged: if (hovered && TvState.pointerMode) { root.zone = "picks"; root.pickIndex = pk.index; }
                        }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: {
                                TvState.closeSheet();
                                TvState.openDetails(pk.modelData.item);
                            }
                        }
                    }
                }
            }
        }
    }
}
