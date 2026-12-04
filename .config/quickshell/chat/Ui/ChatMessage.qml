import QtQuick
import Quickshell
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// One message turn in the roleplay transcript:
//   - Character turn: left-aligned editorial surface card (surface_container_low, shapeLarge)
//     with mini avatar, character name, mood label, selectable rich narration/dialogue,
//     LoadingIndicator while waiting for first token, and swipe + regenerate controls.
//   - User turn: right-aligned primary_container bubble (shapeExtraLarge, subtle tail).
//   - Non-shifting action row (always reserves 34 px height) + inline edit mode (Ctrl+Enter).
Item {
    id: root

    required property int messageIndex
    property bool isLast: false
    property bool editing: false
    property bool menuOpen: false
    property bool copied: false

    signal requestEdit(int idx)
    signal cancelEdit()
    signal requestMenu(int idx, var anchorItem)

    readonly property var msg: {
        void CharChat.rev;
        const ms = CharChat.chat ? CharChat.chat.messages : null;
        return ms && messageIndex >= 0 && messageIndex < ms.length ? ms[messageIndex] : null;
    }
    readonly property bool isChar: !!msg && msg.role === "char"
    readonly property bool isStreaming: CharChat.busy && CharChat.streamIndex === messageIndex

    readonly property string rawText: {
        if (!msg)
            return "";
        if (isStreaming)
            return CharChat.streamText;
        if (isChar) {
            const sw = msg.swipes || [];
            const i = msg.swipe || 0;
            return i >= 0 && i < sw.length ? (sw[i] || "") : "";
        }
        return msg.text || "";
    }
    readonly property string expr: {
        if (!msg || !isChar)
            return "";
        const ex = msg.exprs || [];
        const i = msg.swipe || 0;
        return i >= 0 && i < ex.length ? (ex[i] || "") : "";
    }
    readonly property int swipeIndex: msg && isChar ? (msg.swipe || 0) : 0
    readonly property int swipeCount: msg && isChar && msg.swipes ? msg.swipes.length : 0

    readonly property real colWidth: Math.min(width, 760)
    readonly property real colX: Math.max(0, (width - colWidth) / 2)

    implicitHeight: contentCol.implicitHeight
    height: implicitHeight

    HoverHandler { id: msgHover }

    Timer {
        id: copyTimer
        interval: 1500
        onTriggered: root.copied = false
    }

    function commitEdit() {
        const next = editBox.text.trim();
        root.cancelEdit();
        if (next !== "" && next !== root.rawText)
            CharChat.edit(root.messageIndex, next);
    }

    Column {
        id: contentCol
        x: root.colX
        width: root.colWidth
        spacing: 4

        // ---- Character Turn Card ----
        Rectangle {
            id: charCard
            visible: root.isChar
            width: Math.min(parent.width, 680)
            implicitHeight: charInner.implicitHeight + 28
            height: implicitHeight
            radius: Motion.shapeLarge
            color: Colors.surface_container_low

            Column {
                id: charInner
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                anchors.topMargin: 14
                spacing: 10

                // Card header: mini avatar + name + expression + timestamp
                Item {
                    width: parent.width
                    height: 28

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        Item {
                            width: 28
                            height: 28
                            anchors.verticalCenter: parent.verticalCenter

                            ShapeMask {
                                anchors.fill: parent
                                visible: !!CharChat.character && CharChat.character.avatar !== ""
                                source: CharChat.character && CharChat.character.avatar !== "" ? ("file://" + CharChat.character.avatar) : ""
                                shape: "circle"
                                sourceWidth: 56
                                placeholder: Colors.surface_container_high
                            }

                            MaterialShape {
                                anchors.fill: parent
                                visible: !CharChat.character || CharChat.character.avatar === ""
                                shape: "circle"
                                color: Colors.secondary_container

                                StyledText {
                                    anchors.centerIn: parent
                                    role: "labelMedium"
                                    emphasized: true
                                    color: Colors.on_secondary_container
                                    text: CharChat.character ? (CharChat.character.short || "?").slice(0, 1).toUpperCase() : "?"
                                }
                            }
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleSmall"
                            emphasized: true
                            color: Colors.primary
                            text: CharChat.character ? CharChat.character.short : ""
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.expr !== "" && !root.isStreaming
                            role: "labelMedium"
                            color: Colors.on_surface_variant
                            text: root.expr
                        }
                    }

                    StyledText {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.isStreaming && !!root.msg && (root.msg.ts || 0) > 0
                        role: "labelSmall"
                        color: Colors.on_surface_variant
                        opacity: 0.7
                        text: root.msg ? Format.formatTimestamp(root.msg.ts || 0) : ""
                    }
                }

                // Waiting for first streaming token (> 5 s LLM wait: M3E indeterminate WavyRing)
                Row {
                    visible: root.isStreaming && root.rawText === ""
                    spacing: 10
                    height: 32

                    WavyRing {
                        width: 28
                        height: 28
                        anchors.verticalCenter: parent.verticalCenter
                        thickness: 3.5
                        amplitude: 1.5
                        waves: 0
                        indeterminate: true
                        waving: root.isStreaming && root.rawText === ""
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        text: "Writing…"
                    }
                }

                // Selectable rich narration + dialogue body
                TextEdit {
                    id: charBody
                    visible: !root.editing && !(root.isStreaming && root.rawText === "")
                    width: parent.width
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.RichText
                    renderType: Text.QtRendering
                    color: Colors.on_surface
                    selectionColor: Colors.primary_container
                    selectedTextColor: Colors.on_primary_container
                    font.family: Typography.family
                    font.pixelSize: Typography.size("bodyLarge")
                    font.weight: Typography.weight("bodyLarge")
                    font.variableAxes: Typography.axes(Typography.size("bodyLarge"))
                    text: Format.formatMessage(root.rawText, Colors.on_surface_variant.toString())
                }
            }
        }

        // ---- User Turn Bubble ----
        Item {
            visible: !root.isChar
            width: parent.width
            height: userBubble.height

            Rectangle {
                id: userBubble
                anchors.right: parent.right
                readonly property real maxW: Math.min(parent.width * 0.78, 560)
                width: root.editing ? maxW : Math.max(88, Math.min(maxW, userBodyMeasure.implicitWidth + 36))
                implicitHeight: userBody.visible ? (userBody.implicitHeight + 24) : 44
                height: root.editing ? 0 : implicitHeight
                visible: !root.editing
                radius: Motion.shapeExtraLarge
                bottomRightRadius: Motion.shapeSmall
                color: Colors.primary_container

                // Invisible single-line measurer so short user lines stay compact
                Text {
                    id: userBodyMeasure
                    visible: false
                    renderType: Text.QtRendering
                    font.family: Typography.family
                    font.pixelSize: Typography.size("bodyLarge")
                    font.weight: Typography.weight("bodyLarge")
                    font.variableAxes: Typography.axes(Typography.size("bodyLarge"))
                    text: root.rawText
                }

                TextEdit {
                    id: userBody
                    visible: !root.editing
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    anchors.topMargin: 12
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.RichText
                    renderType: Text.QtRendering
                    color: Colors.on_primary_container
                    selectionColor: Colors.primary
                    selectedTextColor: Colors.on_primary
                    font.family: Typography.family
                    font.pixelSize: Typography.size("bodyLarge")
                    font.weight: Typography.weight("bodyLarge")
                    font.variableAxes: Typography.axes(Typography.size("bodyLarge"))
                    text: Format.formatMessage(root.rawText, Qt.alpha(Colors.on_primary_container, 0.78).toString())
                }
            }
        }

        // ---- Inline Edit Surface (shared for both character & user turns) ----
        Rectangle {
            id: editCard
            visible: root.editing
            anchors.right: root.isChar ? undefined : parent.right
            width: root.isChar ? Math.min(parent.width, 680) : Math.min(parent.width * 0.85, 580)
            implicitHeight: editCol.implicitHeight + 24
            height: implicitHeight
            radius: Motion.shapeLarge
            color: Colors.surface_container_high

            Column {
                id: editCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 10

                Rectangle {
                    width: parent.width
                    implicitHeight: Math.max(64, Math.min(240, editBox.contentHeight + 20))
                    height: implicitHeight
                    radius: Motion.shapeMedium
                    color: Colors.surface_container_highest
                    clip: true

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: 10
                        contentWidth: width
                        contentHeight: editBox.contentHeight
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true

                        TextEdit {
                            id: editBox
                            width: parent.width
                            wrapMode: TextEdit.Wrap
                            selectByMouse: true
                            renderType: Text.QtRendering
                            color: Colors.on_surface
                            selectionColor: Colors.primary_container
                            selectedTextColor: Colors.on_primary_container
                            font.family: Typography.family
                            font.pixelSize: Typography.size("bodyLarge")
                            font.weight: Typography.weight("bodyLarge")
                            font.variableAxes: Typography.axes(Typography.size("bodyLarge"))
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Escape) {
                                    root.cancelEdit();
                                    event.accepted = true;
                                } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                           && (event.modifiers & Qt.ControlModifier)) {
                                    root.commitEdit();
                                    event.accepted = true;
                                }
                            }
                        }
                    }
                }

                Item {
                    width: parent.width
                    height: 32

                    StyledText {
                        anchors.left: parent.left
                        anchors.leftMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelSmall"
                        color: Colors.on_surface_variant
                        text: "Ctrl+Enter to save"
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Button {
                            size: "xs"
                            style: "text"
                            text: "Cancel"
                            onClicked: root.cancelEdit()
                        }

                        Button {
                            size: "xs"
                            style: "filled"
                            text: "Save"
                            onClicked: root.commitEdit()
                        }
                    }
                }
            }

            Connections {
                target: root
                function onEditingChanged() {
                    if (root.editing) {
                        editBox.text = root.rawText;
                        editBox.forceActiveFocus();
                        editBox.cursorPosition = editBox.text.length;
                    }
                }
            }
        }

        // ---- Non-shifting Action Row (always reserves 34 px height) ----
        Item {
            id: actionSlot
            width: parent.width
            height: 34

            readonly property bool revealed: !root.editing && !root.isStreaming
                && (msgHover.hovered || root.isLast || root.menuOpen || (root.isChar && root.swipeCount > 1))

            Row {
                anchors.left: root.isChar ? parent.left : undefined
                anchors.right: root.isChar ? undefined : parent.right
                anchors.leftMargin: root.isChar ? 4 : 0
                anchors.rightMargin: root.isChar ? 0 : 4
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                opacity: actionSlot.revealed ? 1 : 0
                enabled: opacity > 0.1
                Behavior on opacity { Fade {} }

                // Swipe controls for character turns
                Row {
                    visible: root.isChar && (root.swipeCount > 1 || root.isLast)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    IconButton {
                        size: "xs"
                        style: "tonal"
                        icon: "chevron_left"
                        enabled: !CharChat.busy && root.swipeIndex > 0
                        onClicked: CharChat.swipe(root.messageIndex, -1)

                        Tooltip { text: "Previous reply" }
                    }

                    IconButton {
                        size: "xs"
                        style: "tonal"
                        icon: "chevron_right"
                        enabled: !CharChat.busy && (root.swipeIndex < root.swipeCount - 1 || root.isLast)
                        onClicked: CharChat.swipe(root.messageIndex, 1)

                        Tooltip { text: root.swipeIndex < root.swipeCount - 1 ? "Next reply" : "Generate another reply" }
                    }
                }

                // Quiet swipe counter (only when > 1 version exists)
                StyledText {
                    visible: root.isChar && root.swipeCount > 1
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 4
                    rightPadding: 4
                    role: "labelMedium"
                    color: Colors.on_surface_variant
                    text: (root.swipeIndex + 1) + " / " + root.swipeCount
                }

                IconButton {
                    visible: root.isChar && root.isLast
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    style: "standard"
                    icon: "refresh"
                    enabled: !CharChat.busy
                    onClicked: CharChat.regenerate()

                    Tooltip { text: "Regenerate reply" }
                }

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    style: "standard"
                    icon: root.copied ? "check" : "content_copy"
                    enabled: root.rawText !== ""
                    onClicked: {
                        Quickshell.execDetached(["wl-copy", "-t", "text/plain;charset=utf-8", "--", root.rawText]);
                        root.copied = true;
                        copyTimer.restart();
                    }

                    Tooltip { text: root.copied ? "Copied" : "Copy message" }
                }

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    style: "standard"
                    icon: "edit"
                    enabled: !CharChat.busy
                    onClicked: root.requestEdit(root.messageIndex)

                    Tooltip { text: "Edit message" }
                }

                IconButton {
                    id: msgMoreBtn
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    style: "standard"
                    icon: "more_vert"
                    enabled: !CharChat.busy
                    onClicked: root.requestMenu(root.messageIndex, msgMoreBtn)

                    Tooltip { text: "Message options" }
                }
            }
        }
    }
}
