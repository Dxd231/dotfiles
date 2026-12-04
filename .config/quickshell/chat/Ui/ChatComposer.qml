import QtQuick
import qs
import qs.Components
import qs.Services

// Bottom composer dock for the center chat stage:
//   - Collapsible M3E error banner (error_container, Retry + dismiss)
//   - Auto-growing pill TextEdit (56 px -> 168 px on 100 Hz SpringValue, Enter send / Shift+Enter newline)
//   - Detached 56x56 Toggle Fab (primary_container send -> circular error stop while CharChat.busy)
Item {
    id: comp

    property alias text: input.text
    readonly property bool hasFocus: input.activeFocus

    signal sent()

    function focusInput() {
        input.forceActiveFocus();
    }

    function submit() {
        if (CharChat.busy || !CharChat.chat)
            return;
        const body = input.text.trim();
        if (body === "")
            return;
        input.text = "";
        CharChat.send(body);
        comp.sent();
    }

    readonly property real colWidth: Math.min(width - 32, 760)
    implicitHeight: dockCol.implicitHeight + 24
    height: implicitHeight

    Column {
        id: dockCol
        x: Math.max(16, (parent.width - comp.colWidth) / 2)
        y: 8
        width: comp.colWidth
        spacing: 0

        // ---- Collapsible Error Banner ----
        Collapse {
            width: parent.width
            open: CharChat.error !== ""
            gap: 0

            Item {
                width: dockCol.width
                implicitHeight: errBanner.implicitHeight + 10
                height: implicitHeight

                Rectangle {
                    id: errBanner
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    implicitHeight: Math.max(44, errText.implicitHeight + 20)
                    height: implicitHeight
                    radius: Motion.shapeLarge
                    color: Colors.error_container

                    StyledText {
                        id: errText
                        anchors.left: parent.left
                        anchors.leftMargin: 16
                        anchors.right: errActions.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        role: "bodyMedium"
                        color: Colors.on_error_container
                        wrapMode: Text.WordWrap
                        text: CharChat.error
                    }

                    Row {
                        id: errActions
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Button {
                            anchors.verticalCenter: parent.verticalCenter
                            size: "xs"
                            style: "text"
                            text: "Retry"
                            contentColor: Colors.on_error_container
                            enabled: !CharChat.busy && !!CharChat.chat
                            onClicked: CharChat.regenerate()
                        }

                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            size: "xs"
                            style: "standard"
                            icon: "close"
                            contentColor: Colors.on_error_container
                            onClicked: CharChat.error = ""

                            Tooltip { text: "Dismiss error" }
                        }
                    }
                }
            }
        }

        // ---- Pill Input + Detached Send/Stop Toggle FAB ----
        Item {
            width: parent.width
            implicitHeight: Math.max(56, pillH.value)
            height: implicitHeight

            SpringValue {
                id: pillH
                target: Math.max(56, Math.min(168, input.contentHeight + 32))
                stiffness: 700
                ratio: 0.85
                epsilon: 0.5
            }

            Rectangle {
                id: pill
                anchors.left: parent.left
                anchors.right: sendFab.left
                anchors.rightMargin: 10
                anchors.bottom: parent.bottom
                height: Math.max(56, pillH.value)
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high

                StateLayer {
                    hovered: pillHover.hovered
                    focused: input.activeFocus
                    tint: input.activeFocus ? Colors.primary : Colors.on_surface
                }

                HoverHandler {
                    id: pillHover
                    cursorShape: Qt.IBeamCursor
                }

                TapHandler {
                    gesturePolicy: TapHandler.WithinBounds
                    onTapped: input.forceActiveFocus()
                }

                StyledText {
                    anchors.left: parent.left
                    anchors.leftMargin: 20
                    anchors.right: parent.right
                    anchors.rightMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    visible: input.text.length === 0
                    role: "bodyLarge"
                    color: Colors.on_surface_variant
                    elide: Text.ElideRight
                    text: CharChat.character
                        ? ("Message " + CharChat.character.short + "…")
                        : "Write a message…"
                }

                Flickable {
                    id: inputScroll
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 20
                    anchors.topMargin: 16
                    anchors.bottomMargin: 16
                    contentWidth: width
                    contentHeight: input.contentHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    TextEdit {
                        id: input
                        width: inputScroll.width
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

                        onCursorRectangleChanged: {
                            if (cursorRectangle.y < inputScroll.contentY)
                                inputScroll.contentY = cursorRectangle.y;
                            else if (cursorRectangle.y + cursorRectangle.height > inputScroll.contentY + inputScroll.height)
                                inputScroll.contentY = cursorRectangle.y + cursorRectangle.height - inputScroll.height;
                        }

                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                                if (!shift) {
                                    comp.submit();
                                    event.accepted = true;
                                }
                            } else if (event.key === Qt.Key_Escape && CharChat.busy) {
                                CharChat.stop();
                                event.accepted = true;
                            }
                        }
                    }
                }
            }

            Fab {
                id: sendFab
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                size: "s"
                role: "primary"
                icon: "send"
                checked: CharChat.busy
                checkedRole: "error"
                checkedIcon: "stop"
                enabled: CharChat.busy || (!!CharChat.chat && input.text.trim().length > 0)
                onClicked: CharChat.busy ? CharChat.stop() : comp.submit()

                Tooltip {
                    text: CharChat.busy ? "Stop reply" : "Send message"
                    keys: CharChat.busy ? "Esc" : "Enter"
                }
            }
        }
    }
}
