import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Right-hand Character Stage pane (Phase U5):
//   - Full-bleed portrait with dual-layer opacity crossfade + 100 Hz SpringValue settle scale
//   - Graceful fallback chain: expressionImage -> character.avatar -> cookie9 monogram
//   - Flat tonal footer card (surface_container_high, shapeLarge, zero gradients/borders)
//     with character name, SwapText expression + busy LoadingIndicator, and a Collapse
//     details drawer (available expressions pills, summarized turns, last reply token usage).
Item {
    id: stage

    property bool detailsOpen: false

    readonly property string activeSource: {
        void CharChat.rev;
        if (!CharChat.character)
            return "";
        const p = CharChat.expressionImage || CharChat.character.avatar || "";
        return p !== "" ? "file://" + p : "";
    }
    readonly property string activeExpr: CharChat.expression !== "" ? CharChat.expression : "neutral"
    readonly property var expressions: (CharChat.character && CharChat.character.expressions) ? CharChat.character.expressions : []
    readonly property int summarizedCount: {
        void CharChat.rev;
        return (CharChat.chat && CharChat.chat.summarized > 0) ? CharChat.chat.summarized : 0;
    }
    readonly property string usageLabel: {
        const u = CharChat.lastUsage;
        if (!u || typeof u !== "object")
            return "";
        const inp = u.input_tokens ?? u.prompt_tokens ?? u.inputTokens ?? 0;
        const out = u.output_tokens ?? u.completion_tokens ?? u.outputTokens ?? 0;
        if (inp > 0 || out > 0)
            return "Last reply: " + inp + " in / " + out + " out tokens";
        const tot = u.total_tokens ?? u.totalTokens ?? 0;
        return tot > 0 ? ("Last reply: " + tot + " tokens") : "";
    }

    property bool _useA: true
    property string _srcA: ""
    property string _srcB: ""
    property bool _ready: false

    SpringValue {
        id: settleScale
        target: 1.0
        stiffness: 420
        ratio: 0.82
        epsilon: 0.001
    }

    function _syncImage(animate) {
        const next = stage.activeSource;
        if (next === "") {
            _srcA = "";
            _srcB = "";
            return;
        }
        const current = _useA ? _srcA : _srcB;
        if (next === current)
            return;
        if (!animate || current === "") {
            _srcA = next;
            _srcB = "";
            _useA = true;
            settleScale.jump(1.0);
            return;
        }
        if (_useA) {
            _srcB = next;
            _useA = false;
        } else {
            _srcA = next;
            _useA = true;
        }
        settleScale.jump(1.045);
        settleScale.target = 1.0;
    }

    Component.onCompleted: {
        _syncImage(false);
        _ready = true;
    }

    onActiveSourceChanged: _syncImage(_ready)

    ClippingRectangle {
        id: clipBox
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_low

    // ---- Dual-layer crossfading full-bleed portrait ----
    Item {
        id: artHost
        anchors.fill: parent
        scale: settleScale.value
        transformOrigin: Item.Center

        Image {
            id: imgA
            anchors.fill: parent
            source: stage._srcA
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            opacity: (stage.activeSource !== "" && stage._useA) ? 1 : 0
            visible: opacity > 0.005

            Behavior on opacity {
                NumberAnimation {
                    duration: Motion.durationDefaultEffects
                    easing.type: Easing.OutCubic
                }
            }
        }

        Image {
            id: imgB
            anchors.fill: parent
            source: stage._srcB
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            opacity: (stage.activeSource !== "" && !stage._useA) ? 1 : 0
            visible: opacity > 0.005

            Behavior on opacity {
                NumberAnimation {
                    duration: Motion.durationDefaultEffects
                    easing.type: Easing.OutCubic
                }
            }
        }
    }

    // ---- Fallback cookie9 monogram when no expression or avatar image exists ----
    Item {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: footerCard.top
        opacity: (!!CharChat.character && stage.activeSource === "") ? 1 : 0
        visible: opacity > 0.005

        Behavior on opacity {
            NumberAnimation {
                duration: Motion.durationDefaultEffects
                easing.type: Easing.OutCubic
            }
        }

        MaterialShape {
            anchors.centerIn: parent
            width: 136
            height: 136
            shape: "cookie9"
            color: Colors.secondary_container

            StyledText {
                anchors.centerIn: parent
                role: "displayMedium"
                emphasized: true
                color: Colors.on_secondary_container
                text: CharChat.character ? CharChat.character.short.slice(0, 1).toUpperCase() : ""
            }
        }
    }

    // ---- Flat tonal footer card (nested shapeLarge, zero gradients, zero borders) ----
    Rectangle {
        id: footerCard
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 12
        height: footerCol.implicitHeight + 28
        radius: Motion.shapeLarge
        color: Colors.surface_container_high

        Behavior on color { ColorFade {} }

        // Edge-mounted M3E indeterminate wavy progress while LLM is thinking/streaming (> 5 s)
        WavyProgress {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            y: 3
            thickness: 3.5
            amplitude: 1.6
            indeterminate: true
            waving: CharChat.busy
            showStop: false
            opacity: CharChat.busy ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
        }

        Column {
            id: footerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 0

            // Header row: character name + expression + busy indicator + details toggle
            Item {
                width: parent.width
                height: Math.max(nameCol.implicitHeight, detailsBtn.height)

                Column {
                    id: nameCol
                    anchors.left: parent.left
                    anchors.right: detailsBtn.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    StyledText {
                        width: parent.width
                        role: "titleLarge"
                        emphasized: true
                        color: Colors.on_surface
                        elide: Text.ElideRight
                        text: CharChat.character ? CharChat.character.name : "No character"
                    }

                    SwapText {
                        width: parent.width
                        role: "labelLarge"
                        color: Colors.primary
                        value: stage.activeExpr
                    }
                }

                IconButton {
                    id: detailsBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    size: "s"
                    style: "standard"
                    icon: stage.detailsOpen ? "expand_more" : "expand_less"
                    onClicked: stage.detailsOpen = !stage.detailsOpen

                    Tooltip {
                        text: stage.detailsOpen ? "Hide details" : "Character details"
                    }
                }
            }

            // Collapsible details section
            Collapse {
                id: detailsCollapse
                width: parent.width
                open: stage.detailsOpen

                Column {
                    width: parent.width
                    topPadding: 12
                    spacing: 10

                    StyledText {
                        width: parent.width
                        visible: stage.expressions.length > 0
                        role: "labelSmall"
                        color: Colors.on_surface_variant
                        text: "Expressions"
                    }

                    Flow {
                        width: parent.width
                        visible: stage.expressions.length > 0
                        spacing: 6

                        Repeater {
                            model: stage.expressions
                            delegate: Rectangle {
                                id: exprPill
                                required property string modelData
                                readonly property bool active: modelData === stage.activeExpr

                                height: 24
                                width: exprLbl.implicitWidth + 20
                                radius: Motion.shapeFull
                                color: active ? Colors.primary_container : Colors.surface_container

                                Behavior on color { ColorFade {} }

                                StyledText {
                                    id: exprLbl
                                    anchors.centerIn: parent
                                    role: "labelSmall"
                                    emphasized: exprPill.active
                                    color: exprPill.active ? Colors.on_primary_container : Colors.on_surface_variant
                                    text: exprPill.modelData
                                }
                            }
                        }
                    }

                    StyledText {
                        width: parent.width
                        visible: stage.summarizedCount > 0
                        role: "labelSmall"
                        color: Colors.on_surface_variant
                        wrapMode: Text.Wrap
                        text: stage.summarizedCount + " earlier turns summarized"
                    }

                    StyledText {
                        width: parent.width
                        visible: stage.usageLabel !== ""
                        role: "labelSmall"
                        color: Colors.on_surface_variant
                        wrapMode: Text.Wrap
                        text: stage.usageLabel
                    }
                }
            }
        }
    }
    }
}
