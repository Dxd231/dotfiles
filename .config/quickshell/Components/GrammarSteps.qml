import QtQuick
import QtQuick.Layouts
import qs

// How the looked-up word is built from its dictionary form (helper `define` -> grammar), as one connected group:
// the base word, then a segment per Yomitan rule in the order they apply. A tap on a step springs its meanings and
// usage open below the group. "Built from" when the word is a dictionary entry of its own that is also a derived
// form (欲しがる = 欲しい + がる).
Collapse {
    id: root

    property var grammar: null
    property bool shown: true       // the card is open
    property int expanded: -1       // the step unfolded, -1 none

    readonly property var steps: grammar ? grammar.steps : []
    readonly property var current: expanded >= 0 && expanded < steps.length ? steps[expanded] : null
    // the last opened step stays in the panel while it closes
    property var shownStep: null
    onCurrentChanged: if (current) shownStep = current
    onGrammarChanged: expanded = -1
    onShownChanged: if (!shown) expanded = -1

    gap: 12
    animate: shown
    open: grammar !== null && steps.length > 0

    ColumnLayout {
        spacing: 0

        Flow {
            Layout.fillWidth: true
            spacing: 2

            StyledText {
                visible: root.grammar !== null && root.grammar.built
                height: 36
                rightPadding: 6
                verticalAlignment: Text.AlignVCenter
                role: "labelLarge"
                color: Colors.on_surface_variant
                text: "Built from"
            }

            // ---- the dictionary form: first segment, not a button ----
            Rectangle {
                height: 36
                width: baseRow.implicitWidth + 28
                topLeftRadius: height / 2
                bottomLeftRadius: height / 2
                topRightRadius: Motion.shapeSmall
                bottomRightRadius: Motion.shapeSmall
                color: Colors.surface_container_highest
                Row {
                    id: baseRow
                    x: 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        jp: true
                        role: "bodyLarge"
                        emphasized: true
                        text: root.grammar ? root.grammar.base.term : ""
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: text !== ""
                        role: "labelSmall"
                        color: Colors.on_surface_variant
                        text: root.grammar ? root.grammar.base.cls : ""
                    }
                }
            }

            // ---- one segment per rule ----
            Repeater {
                model: root.steps
                Clickable {
                    id: seg

                    required property var modelData
                    required property int index
                    readonly property bool last: index === root.steps.length - 1
                    readonly property bool selected: root.expanded === index
                    readonly property real _outer: height / 2
                    readonly property real _inner: selected ? height / 2 : pressed ? Motion.shapeExtraSmall : Motion.shapeSmall
                    SpringValue { id: rIn; stiffness: 800; ratio: 0.6; epsilon: 0.05; instant: !root.shown; target: seg._inner }
                    SpringValue { id: turn; stiffness: 700; ratio: 0.7; epsilon: 0.5; instant: !root.shown; target: seg.selected ? 180 : 0 }

                    height: 36
                    width: segRow.implicitWidth + 28
                    animate: root.shown
                    cursorShape: Qt.PointingHandCursor
                    topLeftRadius: rIn.value
                    bottomLeftRadius: rIn.value
                    topRightRadius: last ? _outer : rIn.value
                    bottomRightRadius: last ? _outer : rIn.value
                    color: selected ? Colors.secondary : Colors.secondary_container
                    contentColor: selected ? Colors.on_secondary : Colors.on_secondary_container
                    onClicked: root.expanded = selected ? -1 : index

                    Row {
                        id: segRow
                        x: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            jp: true
                            role: "bodyLarge"
                            emphasized: true
                            color: seg.contentColor
                            fadeColor: false
                            text: "＋" + seg.modelData.name.replace(/^-/, "")
                        }
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "expand_more"
                            size: 18
                            color: seg.contentColor
                            fadeColor: false
                            rotation: turn.value
                        }
                    }
                }
            }
        }

        // ---- the opened step: every meaning, then the usage ----
        Collapse {
            Layout.fillWidth: true
            gap: 6
            animate: root.shown
            frameSpring: true
            open: root.current !== null
            Rectangle {
                implicitHeight: detail.implicitHeight + 24
                radius: Motion.shapeLarge
                color: Colors.surface_container_highest
                ColumnLayout {
                    id: detail
                    x: 16
                    y: 12
                    width: parent.width - 32
                    spacing: 4
                    Repeater {
                        model: root.shownStep ? root.shownStep.meanings : []
                        StyledText {
                            required property string modelData
                            required property int index
                            Layout.fillWidth: true
                            role: "bodyMedium"
                            wrapMode: Text.Wrap
                            text: (root.shownStep.meanings.length > 1 ? (index + 1) + ".  " : "") + modelData
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        visible: root.shownStep !== null && root.shownStep.usage !== ""
                        jp: true
                        role: "bodySmall"
                        wrapMode: Text.Wrap
                        color: Colors.on_surface_variant
                        textFormat: Text.StyledText
                        text: "<b>Usage</b>  " + (root.shownStep ? root.shownStep.usage : "")
                    }
                }
            }
        }
    }
}
