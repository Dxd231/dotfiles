pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Floating Clawd: a pixel mascot you can drag anywhere. It dances while Spotify plays, types while Claude
// thinks, burns when a request fails; a click opens a small chat card beside it (answers come from
// `claude -p`, see Services/Clawd.qml).
//
// The layer window covers the screen and never changes size: the sprite and the card move inside it and
// `mask` keeps everything else click-through.
Scope {
    id: root

    property var player: null

    readonly property bool musicPlaying: !!player && player.playbackState === MprisPlaybackState.Playing
    readonly property string art: Quickshell.shellDir + "/assets/clawd_sprites/"
    readonly property var activitySprites: ({ building: "building", reading: "idle-reading", carrying: "carrying", juggling: "juggling", typing: "typing" })
    readonly property var moodSprites: ({ happy: "happy", excited: "react-double-jump", annoyed: "react-annoyed", sleepy: "sleeping", sweeping: "sweeping" })
    // dragged > error > working (searching, then the tool in use) > mood > box open > music > asleep > idle
    readonly property string spriteName: (drag.active ? "react-annoyed"
        : Clawd.phase === "error" ? "error"
        : Clawd.detective ? "debugger"
        : Clawd.busy ? (activitySprites[Clawd.activity] || "thinking")
        : moodSprites[Clawd.mood] ? moodSprites[Clawd.mood]
        : Clawd.open ? "notification"
        : musicPlaying ? "conducting"
        : Clawd.asleep ? "sleeping"
        : "idle")
    // rendered from the source SVGs: WebP keeps their fades, which GIF can't
    readonly property string spriteFile: "clawd-" + spriteName + ".webp"

    PanelWindow {
        id: win
        WlrLayershell.namespace: "quickshell:clawd"
        WlrLayershell.layer: WlrLayer.Overlay
        // OnDemand always: a click on the sprite is what gives the window focus, then the field takes it
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true
        exclusiveZone: 0
        // hidden for a moment while /screen takes its shot, or when toggled off via IPC
        visible: !Clawd.shooting && !Clawd.hidden
        color: "transparent"
        // Region only listens to x/y/width/height signals, not scale/transform, so mask against
        // unscaled hit items; otherwise the 0.9 entrance scale freezes the mask 10% short on the
        // edge opposite transformOrigin (cutting off the top buttons when the card opens above).
        mask: Region {
            item: spriteHit
            Region { item: cardHit }
        }

        Item {
            id: spriteHit
            x: spriteBox.x
            y: spriteBox.y
            width: spriteBox.visible ? spriteBox.width : 0
            height: spriteBox.visible ? spriteBox.height : 0
        }

        Item {
            id: cardHit
            x: card.x
            y: card.y
            width: card.visible ? card.width : 0
            height: card.visible ? card.height : 0
        }

        // the window has no size yet at Component.onCompleted: place the sprite once it does
        // (first run: bottom-right corner)
        property bool placed: false
        function place() {
            if (placed || width <= 0 || height <= 0)
                return;
            placed = true;
            spriteBox.x = Clawd.posX >= 0 ? Math.min(Clawd.posX, width - spriteBox.width) : width - spriteBox.width - 48;
            spriteBox.y = Clawd.posY >= 0 ? Math.min(Clawd.posY, height - spriteBox.height) : height - spriteBox.height - 96;
        }
        onWidthChanged: place()
        onHeightChanged: place()

        Item {
            id: spriteBox
            width: 176
            height: 176
            z: 1
            visible: win.placed

            // the card needs a stable place to measure from
            readonly property real cx: x + width / 2

            Appear {
                shown: !Clawd.hidden
                from: 0.6
                lift: 16
            }

            ClawdSprite {
                anchors.fill: parent
                source: Qt.resolvedUrl(root.art + root.spriteFile)
                pressed: tap.pressed
            }

            DragHandler {
                id: drag
                target: spriteBox
                xAxis.minimum: 0
                xAxis.maximum: win.width - spriteBox.width
                yAxis.minimum: 0
                yAxis.maximum: win.height - spriteBox.height
                cursorShape: Qt.ClosedHandCursor
                onActiveChanged: {
                    Clawd.poke();
                    if (!active)
                        Clawd.savePosition(spriteBox.x, spriteBox.y);
                }
            }
            TapHandler {
                id: tap
                cursorShape: Qt.PointingHandCursor
                onTapped: {
                    // woken up: a little hop before the box opens
                    if (Clawd.asleep)
                        Clawd.react("excited", 1400);
                    Clawd.poke();
                    Clawd.dismissError();
                    Clawd.open = !Clawd.open;
                    if (Clawd.open)
                        input.forceActiveFocus();
                }
            }
        }

        Rectangle {
            id: card
            readonly property real maxH: 440
            width: 360
            height: Math.min(maxH, col.implicitHeight + 24)
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_highest

            // below the sprite, or above it when the full card doesn't fit; centred on it and kept on screen
            readonly property bool above: spriteBox.y + spriteBox.height + 8 + maxH + 8 > win.height
            x: Math.max(8, Math.min(win.width - width - 8, spriteBox.cx - width / 2))
            y: above ? spriteBox.y - height - 8 : spriteBox.y + spriteBox.height + 8

            opacity: Clawd.open ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            // Esc from the field bubbles up to here
            Keys.onEscapePressed: Clawd.open = false
            scale: Clawd.open ? 1 : 0.9
            Behavior on scale { Spring { expressive: false } }
            transformOrigin: above ? Item.Bottom : Item.Top

            Elevation {
                z: -1
                anchors.fill: parent
                radius: card.radius
                level: 3
            }

            // swallows clicks so they don't fall through to what is under the card
            MouseArea {
                anchors.fill: parent
                z: -1
            }

            ColumnLayout {
                id: col
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 8

                // title row: name + actions as a connected group
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        role: "titleMedium"
                        emphasized: true
                        text: "Clawd"
                        color: Colors.on_surface
                    }
                    Row {
                        spacing: 2
                        ConnectedButton {
                            position: "first"
                            icon: "add"
                            text: "New"
                            enabled: Clawd.turns.length > 0
                            onClicked: Clawd.newChat()
                        }
                        ConnectedButton {
                            position: "last"
                            icon: "close"
                            key: "Esc"
                            onClicked: Clawd.open = false
                        }
                    }
                }

                // conversation
                Flickable {
                    id: flick
                    Layout.fillWidth: true
                    Layout.preferredHeight: Clawd.turns.length > 0 || Clawd.phase === "error" ? Math.min(card.maxH - 140, convo.implicitHeight) : 0
                    Behavior on Layout.preferredHeight { Spring { expressive: false } }
                    contentHeight: convo.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    // keep the newest text in view while it streams
                    onContentHeightChanged: {
                        if (contentHeight > height)
                            contentY = contentHeight - height;
                    }

                    Column {
                        id: convo
                        width: flick.width
                        spacing: 6

                        Repeater {
                            model: Clawd.turns.length
                            delegate: Item {
                                id: row
                                required property int index
                                readonly property var turn: Clawd.turns[index] || { role: "clawd", text: "" }
                                readonly property bool mine: turn.role === "user"
                                width: convo.width
                                height: bubble.height

                                // a code block never wraps, so a long command ran out of the bubble: turn fenced blocks
                                // into inline code, one line each, which does wrap
                                function wrapCode(t) {
                                    let inFence = false;
                                    const out = [];
                                    for (const line of String(t).split("\n")) {
                                        if (/^\s*```/.test(line)) {
                                            inFence = !inFence;
                                            continue;
                                        }
                                        out.push(inFence && line.trim() !== "" ? "`" + line.trim().replace(/`/g, "'") + "`  " : line);
                                    }
                                    return out.join("\n");
                                }

                                Appear {
                                    from: 0.9
                                    lift: 6
                                }

                                // measures the unwrapped line so short messages get a snug bubble
                                StyledText {
                                    id: probe
                                    visible: false
                                    role: "bodyMedium"
                                    emphasized: true
                                    text: row.turn.text
                                }

                                Rectangle {
                                    id: bubble
                                    readonly property real maxW: convo.width - 40
                                    readonly property bool waiting: row.turn.text === ""
                                    width: waiting ? 64 : Math.max(32, Math.min(maxW, probe.implicitWidth + 28))
                                    height: (waiting ? 32 : body.height) + 20
                                    x: row.mine ? row.width - width : 0
                                    radius: Motion.shapeLarge
                                    color: row.mine ? Colors.primary_container : Colors.surface_container_high
                                    Behavior on width { Spring { speed: "fast"; expressive: false } }
                                    Behavior on height { Spring { speed: "fast"; expressive: false } }

                                    // a read-only TextEdit, so the text can be selected with the mouse and copied (Ctrl+C)
                                    TextEdit {
                                        id: body
                                        x: 14
                                        y: 10
                                        width: bubble.width - 28
                                        readOnly: true
                                        selectByMouse: true
                                        wrapMode: TextEdit.Wrap
                                        font.family: Typography.family
                                        font.pixelSize: Typography.size("bodyMedium")
                                        font.variableAxes: Typography.axes(Typography.size("bodyMedium"))
                                        font.weight: Typography.weight("bodyMedium", true)
                                        // Clawd's replies are markdown (bold, lists, code, links); what you type stays plain
                                        textFormat: row.mine ? TextEdit.PlainText : TextEdit.MarkdownText
                                        selectionColor: Colors.primary
                                        selectedTextColor: Colors.on_primary
                                        onLinkActivated: link => Qt.openUrlExternally(link)
                                        text: row.mine ? row.turn.text : row.wrapCode(row.turn.text)
                                        opacity: bubble.waiting ? 0 : 1
                                        Behavior on opacity { Fade {} }
                                        color: row.mine ? Colors.on_primary_container : Colors.on_surface
                                        HoverHandler { cursorShape: body.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor }
                                    }

                                    // before the first words arrive: the shell's morphing loading shapes
                                    LoadingIndicator {
                                        anchors.centerIn: parent
                                        width: 32
                                        height: 32
                                        opacity: bubble.waiting ? 1 : 0
                                        scale: opacity
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                    }
                                }
                            }
                        }

                        // a failed request: shown inline in error colours
                        Rectangle {
                            width: convo.width
                            height: errText.height + 20
                            radius: Motion.shapeLarge
                            color: Colors.error_container
                            visible: opacity > 0.01
                            opacity: Clawd.phase === "error" ? 1 : 0
                            Behavior on opacity { Fade {} }
                            StyledText {
                                id: errText
                                x: 14
                                y: 10
                                width: parent.width - 28
                                role: "bodyMedium"
                                emphasized: true
                                wrapMode: Text.Wrap
                                text: Clawd.errorText
                                color: Colors.on_error_container
                            }
                        }
                    }
                }

                // input pill + send / stop
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: input
                        Layout.fillWidth: true
                        compact: true
                        label: Clawd.busy ? "Clawd is thinking…" : "Ask · /screen"
                        leadingIcon: "edit"
                        key: "Enter"
                        onAccepted: text => {
                            Clawd.ask(text);
                            input.text = "";
                        }
                    }

                    IconButton {
                        icon: Clawd.busy ? "stop" : "send"
                        style: "filled"
                        enabled: Clawd.busy || input.text.trim() !== ""
                        onClicked: {
                            if (Clawd.busy) {
                                Clawd.cancel();
                            } else {
                                Clawd.ask(input.text);
                                input.text = "";
                            }
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "clawd"
        function toggle(): void {
            if (Clawd.hidden) {
                Clawd.setHidden(false);
                Clawd.open = true;
            } else {
                Clawd.open = !Clawd.open;
            }
        }
        function toggleHide(): void { Clawd.toggleHidden(); }
        function hide(): void { Clawd.setHidden(true); }
        function show(): void { Clawd.setHidden(false); }
        function ask(text: string): void { Clawd.setHidden(false); Clawd.open = true; Clawd.ask(text); }
        function memory(): string { return Clawd.memory; }
        function state(): string {
            return JSON.stringify({ phase: Clawd.phase, open: Clawd.open, hidden: Clawd.hidden, turns: Clawd.turns.length, sprite: root.spriteFile, mood: Clawd.mood, activity: Clawd.activity, asleep: Clawd.asleep, music: root.musicPlaying, last: Clawd.turns.length ? Clawd.turns[Clawd.turns.length - 1].text : "", error: Clawd.errorText });
        }
    }
}
