pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// The shutdown screen. While Power waits for windows to close: a role-tinted cinema card on the Top layer
// (the apps' own save prompts stay usable around it) over a flat tonal tint on the Bottom layer, which lies
// under every window. Once they are all gone: a full-screen role-tinted goodbye veil, then the command runs.
Scope {
    id: root

    readonly property int maxRows: 6
    readonly property var info: Power.labels[Power.kind] || Power.labels.poweroff
    // exact role & shape parity with PowerMenu.qml so the handoff is seamless
    readonly property string role: Power.kind === "poweroff"
        ? "error"
        : Power.kind === "reboot" && Power.rebootPending
            ? "attention"
            : "tertiary"
    readonly property color heroColor: role === "error"
        ? Colors.error_container
        : role === "attention"
            ? Colors.primary_container
            : Colors.tertiary_container
    readonly property color onHero: role === "error"
        ? Colors.on_error_container
        : role === "attention"
            ? Colors.on_primary_container
            : Colors.on_tertiary_container
    readonly property color fullColor: role === "error"
        ? Colors.error
        : role === "attention"
            ? Colors.primary
            : Colors.tertiary
    readonly property color onFull: role === "error"
        ? Colors.on_error
        : role === "attention"
            ? Colors.on_primary
            : Colors.on_tertiary
    readonly property var heroShape: Power.kind === "poweroff"
        ? "boom"
        : Power.kind === "logout"
            ? "clover4"
            : "sunny"
    readonly property string eyebrow: Power.kind === "poweroff"
        ? "POWER OFF"
        : Power.kind === "logout"
            ? "SESSION"
            : Power.rebootPending ? "UPDATES READY" : "SYSTEM"

    readonly property bool closing: Power.phase === "closing"
    readonly property bool leaving: Power.phase === "leaving"

    property real spin: 0
    FrameAnimation {
        running: Power.closing
        onTriggered: root.spin = (root.spin + frameTime * (root.leaving ? 48 : 16)) % 360
    }

    // rows: the windows being closed, kept a moment after they vanish so each can tick off and collapse
    property var rows: []
    function _describe(t) {
        const de = DesktopEntries.byId(t.appId) ?? DesktopEntries.byId(t.appId + ".desktop") ?? DesktopEntries.heuristicLookup(t.appId);
        return {
            t: t,
            gone: false,
            name: de ? de.name : (t.appId || t.title || "Window"),
            title: t.title || "",
            icon: de && de.icon ? AppIcons.url(de.icon) : ""
        };
    }
    function sync() {
        if (!Power.closing) {
            rows = [];
            return;
        }
        const live = Power.remaining;
        const next = rows.map(r => live.includes(r.t) ? r : Object.assign({}, r, { gone: true }));
        for (const t of live) {
            if (!next.some(r => r.t === t))
                next.push(_describe(t));
        }
        rows = next;
        prune.restart();
    }
    Timer {
        id: prune
        interval: 900
        onTriggered: root.rows = root.rows.filter(r => !r.gone)
    }
    Connections {
        target: Power
        function onRemainingChanged() { root.sync(); }
        function onPhaseChanged() {
            // arriving from the power menu: carry on turning from where its hero stopped
            if (Power.phase === "closing") {
                root.spin = Power.handoffSpin;
                Power.handoffSpin = 0;
            }
            root.sync();
        }
        function onStuckChanged() { if (Power.stuck) wobble.restart(); }
    }

    // the hero gives a short jolt when a window starts waiting for the user
    readonly property real wob: wobble.value
    SpringValue {
        id: wobble
        target: 1
        stiffness: 600
        ratio: 0.3
        // a push that peaks about 14% over rest
        function restart() { fling(1, 0.16 * Math.sqrt(stiffness)); }
    }

    // ---- flat tonal scrim, under all windows ----
    Variants {
        model: Quickshell.screens
        PanelWindow {
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "quickshell:closing_tint"
            WlrLayershell.layer: WlrLayer.Bottom
            exclusiveZone: -1
            anchors { top: true; bottom: true; left: true; right: true }
            visible: root.closing || tint.opacity > 0
            color: "transparent"
            mask: Region {}
            Rectangle {
                id: tint
                anchors.fill: parent
                color: Qt.alpha(Colors.surface_container_lowest, 0.72)
                opacity: root.closing ? 1 : 0
                Behavior on opacity { Fade { speed: "slow" } }
            }
        }
    }

    // ---- cinema closing card (Top layer so save prompts remain usable around it) ----
    PanelWindow {
        id: cardWindow
        WlrLayershell.namespace: "quickshell:closing_apps"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: root.closing ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusiveZone: 0
        visible: root.closing || card.opacity > 0
        // fixed size: the card's height springs, and resizing the layer surface every frame is what jerks
        implicitWidth: card.width + 64
        implicitHeight: 820
        mask: Region { item: card }
        color: "transparent"

        Item {
            anchors.fill: parent
            focus: root.closing
            Keys.onEscapePressed: Power.cancel()
        }

        SpringValue {
            id: cardScale
            target: root.closing ? 1 : root.leaving ? 1.06 : 0.92
            stiffness: 380
            ratio: 0.78
            epsilon: 0.001
        }
        SpringValue {
            id: cardHeight
            target: col.implicitHeight + 64
            stiffness: 420
            ratio: 0.82
            epsilon: 0.5
        }
        SpringValue {
            id: heroScale
            target: root.closing ? 1 : 1.08
            stiffness: 380
            ratio: 0.78
            epsilon: 0.001
        }

        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 3
            opacity: card.opacity
            scale: card.scale
        }

        Rectangle {
            id: card
            anchors.centerIn: parent
            width: 520
            height: Math.max(240, cardHeight.value)
            radius: Motion.shapeExtraExtraLarge
            color: Colors.surface_container_high
            Behavior on color { ColorFade {} }
            opacity: root.closing ? 1 : 0
            scale: cardScale.value
            Behavior on opacity { Fade { speed: "default" } }

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: col
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 32
                spacing: 8

                // Spinning MorphShape in the action's paired container role (matches PowerMenu handoff)
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 152
                    implicitHeight: 152
                    scale: heroScale.value * root.wob

                    MorphShape {
                        anchors.fill: parent
                        shape: root.heroShape
                        fromShape: root.heroShape
                        morph: 1
                        spin: root.spin
                        color: root.heroColor
                    }
                    Icon {
                        anchors.centerIn: parent
                        name: root.info.icon
                        size: Math.min(58, Math.round(Shapes.glyphMax(root.heroShape, 152)))
                        color: root.onHero
                        Behavior on color { ColorFade {} }
                    }
                }

                // Editorial category eyebrow (no decorative pill)
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 8
                    role: "labelMedium"
                    emphasized: true
                    preset: "eyebrow"
                    color: root.fullColor
                    text: root.eyebrow
                    Appear { shown: root.closing; delay: 40; lift: 6; frameSpring: true }
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    role: "displayMedium"
                    emphasized: true
                    preset: "hero"
                    color: Colors.on_surface
                    text: root.info.title
                    Appear { shown: root.closing; delay: 70; lift: 8; frameSpring: true }
                }

                // the line cross-fades (and lifts a little) when its words change
                StyledText {
                    id: reasonText
                    readonly property string wanted: Power.stuck ? "Answer the window that came forward" : Power.reason
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    role: "titleMedium"
                    color: Colors.on_surface_variant
                    text: wanted
                    transform: Translate { y: (1 - reasonText.opacity) * 6 }
                    onWantedChanged: if (root.closing) swap.restart()
                    // changes made while the card was away must not leave the old words showing
                    Connections {
                        target: root
                        function onClosingChanged() { if (root.closing) reasonText.text = reasonText.wanted; }
                    }
                    SequentialAnimation {
                        id: swap
                        Fade { target: reasonText; property: "opacity"; to: 0 }
                        ScriptAction { script: reasonText.text = reasonText.wanted }
                        Fade { target: reasonText; property: "opacity"; to: 1; speed: "default" }
                    }
                }

                WavyProgress {
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    Layout.bottomMargin: 8
                    thickness: 7
                    value: Power.progress
                    waving: root.closing
                    activeColor: root.fullColor
                    trackColor: Colors.surface_container_highest
                    Appear { shown: root.closing; delay: 110; lift: 6 }
                }

                // Segmented M3E list for the windows still being asked (2 px seams, shapeLarge / shapeExtraSmall)
                ColumnLayout {
                    visible: root.rows.length > 0
                    Layout.fillWidth: true
                    spacing: 2
                    Appear { shown: root.closing; delay: 140; lift: 10; frameSpring: true }

                    Repeater {
                        id: rowRep
                        model: ScriptModel { values: root.rows.slice(0, root.maxRows); objectProp: "t" }
                        delegate: Item {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool isFirst: index === 0
                            readonly property bool isLast: index === rowRep.count - 1
                            Layout.fillWidth: true
                            // 1 -> 0 once the window is gone: the row ticks off, then collapses
                            SpringValue {
                                id: aliveSpring
                                target: row.modelData.gone ? 0 : 1
                                stiffness: 420
                                ratio: 0.82
                                epsilon: 0.005
                            }
                            SpringValue {
                                id: iconPop
                                target: row.modelData.gone ? 1 : 0.9
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.002
                            }
                            SpringValue {
                                id: waitPop
                                target: Power.stuck && !row.modelData.gone ? 1 : 0
                                stiffness: 380
                                ratio: 0.8
                                epsilon: 0.002
                            }
                            readonly property real alive: aliveSpring.value
                            implicitHeight: Math.max(0, 52 * alive)
                            opacity: Math.max(0, Math.min(1, alive * 2 - 0.3))
                            clip: true

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                height: 52
                                topLeftRadius: row.isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                                topRightRadius: row.isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                                bottomLeftRadius: row.isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                                bottomRightRadius: row.isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                                color: Colors.surface_container

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    spacing: 12

                                    Item {
                                        Layout.preferredWidth: 32
                                        Layout.preferredHeight: 32
                                        Image {
                                            anchors.fill: parent
                                            opacity: row.modelData.icon !== "" && !row.modelData.gone ? 1 : 0
                                            visible: opacity > 0
                                            Behavior on opacity { Fade {} }
                                            source: row.modelData.icon
                                            sourceSize: Qt.size(64, 64)
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                        }
                                        Icon {
                                            anchors.centerIn: parent
                                            opacity: row.modelData.icon === "" || row.modelData.gone ? 1 : 0
                                            scale: iconPop.value
                                            visible: opacity > 0
                                            Behavior on opacity { Fade {} }
                                            name: row.modelData.gone ? "check_circle" : "web_asset"
                                            size: 24
                                            color: row.modelData.gone ? root.fullColor : Colors.on_surface_variant
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        StyledText {
                                            Layout.fillWidth: true
                                            role: "titleSmall"
                                            emphasized: true
                                            color: Colors.on_surface
                                            elide: Text.ElideRight
                                            text: row.modelData.name
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            visible: row.modelData.title !== "" && row.modelData.title !== row.modelData.name
                                            role: "bodySmall"
                                            color: Colors.on_surface_variant
                                            elide: Text.ElideRight
                                            text: row.modelData.title
                                        }
                                    }

                                    // still open well after being asked: it is waiting on its user
                                    StyledText {
                                        visible: waitPop.value > 0.02
                                        opacity: Math.min(1, waitPop.value)
                                        scale: 0.75 + 0.25 * waitPop.value
                                        role: "labelMedium"
                                        emphasized: true
                                        color: root.fullColor
                                        text: "Waiting for you"
                                    }
                                }
                            }
                        }
                    }

                    Collapse {
                        open: root.rows.length > root.maxRows
                        frameSpring: true
                        Layout.topMargin: 4
                        StyledText {
                            leftPadding: 14
                            role: "labelMedium"
                            color: Colors.on_surface_variant
                            text: "+" + Math.max(0, root.rows.length - root.maxRows) + " more"
                        }
                    }
                }

                // Footer action buttons (androidx ButtonMediumTokens via Components/Button)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    spacing: 12

                    Item { Layout.fillWidth: true }

                    Button {
                        size: "m"
                        style: "tonal"
                        text: "Cancel"
                        onClicked: Power.cancel()
                    }

                    Button {
                        size: "m"
                        style: "filled"
                        icon: "arrow_forward"
                        text: root.info.word + " now"
                        color: root.heroColor
                        contentColor: root.onHero
                        onClicked: Power.force()
                    }
                }
            }
        }
    }

    // ---- full-screen cinema goodbye veil: nothing is open any more, so this covers everything ----
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: bye
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "quickshell:closing_goodbye"
            WlrLayershell.layer: WlrLayer.Overlay
            exclusiveZone: -1
            anchors { top: true; bottom: true; left: true; right: true }
            visible: root.leaving || reveal > 0
            color: "transparent"

            // the goodbye blooms out of the screen centre into a calm dark flat surface
            property real reveal: root.leaving ? 1 : 0
            Behavior on reveal {
                NumberAnimation {
                    duration: Motion.durationSlowSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Motion.emphasizedDecelerate
                }
            }

            SpringValue {
                id: byeHeroScale
                target: root.leaving ? 1 : 0.72
                stiffness: 340
                ratio: 0.76
                epsilon: 0.001
            }

            Item {
                id: veil
                anchors.fill: parent
                clip: true

                Rectangle {
                    anchors.centerIn: parent
                    width: bye.reveal * Math.hypot(veil.width, veil.height)
                    height: width
                    radius: width / 2
                    color: Colors.surface_container_lowest
                    Behavior on color { ColorFade {} }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.leaving
                    onClicked: Power.cancel()
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 20
                    opacity: root.leaving ? 1 : 0
                    Behavior on opacity { Fade { speed: "default" } }

                    // Giant spinning MorphShape sculpture in paired container role
                    Item {
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: 232
                        implicitHeight: 232
                        scale: byeHeroScale.value

                        MorphShape {
                            anchors.fill: parent
                            shape: root.heroShape
                            fromShape: root.heroShape
                            morph: 1
                            spin: root.spin
                            color: root.heroColor
                        }
                        Icon {
                            anchors.centerIn: parent
                            name: root.info.icon
                            size: Math.min(84, Math.round(Shapes.glyphMax(root.heroShape, 232)))
                            color: root.onHero
                            Behavior on color { ColorFade {} }
                        }
                    }

                    // Editorial category eyebrow
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        role: "labelMedium"
                        emphasized: true
                        preset: "eyebrow"
                        color: root.fullColor
                        text: root.eyebrow
                        Appear { shown: root.leaving; delay: 120; lift: 8; frameSpring: true }
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        role: "displayLarge"
                        emphasized: true
                        preset: "hero"
                        color: Colors.on_surface
                        text: root.info.title + "…"
                        Appear { shown: root.leaving; delay: 160; lift: 14; frameSpring: true }
                    }

                    // Subtle cancel hint
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 8
                        role: "labelLarge"
                        color: Colors.on_surface_variant
                        text: "Click anywhere to cancel"
                        Appear { shown: root.leaving; delay: 220; lift: 10; frameSpring: true }
                    }
                }
            }
        }
    }
}
