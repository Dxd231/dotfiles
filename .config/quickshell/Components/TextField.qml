import QtQuick
import qs

// M3 filled text field: 56px, surface-container-highest, floating label, optional leading icon
// and password visibility toggle. Drawn without the bottom active-indicator line (design
// preference); focus shows through the primary label and a focus state layer.
Rectangle {
    id: field

    property alias text: input.text
    property alias input: input
    property string label
    property string leadingIcon
    property bool password: false
    property bool revealed: false
    // a 40px fully round search bar for toolbars: the label stays put and fades once there is text
    // instead of floating, and the trailing slot shows `key` (while idle) or a clear button (with text)
    property bool compact: false
    // a search bar (androidx SearchBarTokens: surface_container_high); other fields are filled text fields
    // (FilledTextFieldTokens: surface_container_highest). Defaults on for a compact field with the search icon.
    property bool search: compact && leadingIcon === "search"
    // palette: the shell's by default; a themed host (the Spotify player) passes its own
    property color inkColor: Colors.on_surface
    property color inkDimColor: Colors.on_surface_variant
    property color accentColor: Colors.primary
    property color textOnAccentColor: Colors.on_primary
    property string key
    readonly property bool focused: input.activeFocus
    readonly property bool floated: !compact && (focused || input.text.length > 0)

    signal accepted(string text)
    // user edits only (not programmatic text changes)
    signal edited(string text)
    // the compact field's clear button
    signal cleared()

    function forceActiveFocus() { input.forceActiveFocus(); }

    implicitWidth: 240
    implicitHeight: compact ? 40 : 56
    color: search ? Colors.surface_container_high : Colors.surface_container_highest
    Behavior on color { ColorFade {} }
    SpringValue { id: radS; target: field.compact ? field.height / 2 : Motion.shapeLarge; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
    radius: radS.value

    StateLayer {
        hovered: hover.hovered
        focused: field.focused
        tint: field.focused ? field.accentColor : field.inkColor
    }
    HoverHandler {
        id: hover
        cursorShape: Qt.IBeamCursor
    }
    TapHandler { onTapped: input.forceActiveFocus() }

    Icon {
        id: lead
        visible: field.leadingIcon !== ""
        color: field.inkDimColor
        anchors.verticalCenter: parent.verticalCenter
        x: field.compact ? 14 : 12
        name: field.leadingIcon
        size: field.compact ? 20 : 24
    }

    readonly property real _textX: leadingIcon !== "" ? (compact ? 46 : 52) : 16

    StyledText {
        id: labelText
        x: field._textX
        // one font size, scaled down as the label floats, so it shrinks smoothly instead of snapping
        role: "bodyLarge"
        transformOrigin: Item.TopLeft
        SpringValue { id: lblScale; target: field.floated ? Typography.size("bodySmall") / Typography.size("bodyLarge") : 1; stiffness: 1400; ratio: 0.9; epsilon: 0.002 }
        scale: lblScale.value
        SpringValue { id: lblY; target: field.floated ? 6 : (field.height - labelText.height) / 2; stiffness: 1400; ratio: 0.9; epsilon: 0.1 }
        y: lblY.value
        color: field.focused ? field.accentColor : field.inkDimColor
        text: field.label
        opacity: field.compact && input.text.length > 0 ? 0 : 1
        Behavior on opacity { Fade {} }
    }

    TextInput {
        id: input
        // both edges anchored: `x` plus a right anchor would leave the text flush right
        anchors.left: parent.left
        anchors.leftMargin: field._textX
        anchors.right: trail.visible ? trail.left : parent.right
        anchors.rightMargin: trail.visible ? 4 : field.compact ? slot.reserve : 16
        y: field.label !== "" && !field.compact ? 24 : (field.height - height) / 2
        color: field.inkColor
        selectionColor: field.accentColor
        selectedTextColor: field.textOnAccentColor
        font.family: Typography.family
        font.pixelSize: Typography.size("bodyLarge")
        font.variableAxes: Typography.axes(Typography.size("bodyLarge"))
        font.weight: Typography.weight("bodyLarge")
        echoMode: field.password && !field.revealed ? TextInput.Password : TextInput.Normal
        clip: true
        onAccepted: field.accepted(text)
        onTextEdited: field.edited(text)
    }

    // compact trailing slot: the shortcut keycap while idle, a clear button once there is text.
    // Both sit right-aligned with the cap's vertical gap as their inset, so the cap keeps an even
    // gap on all sides inside the round end however wide its label is ("Ctrl F" spilled before);
    // the clear button keeps the spot it always had (10 px in from the end of a 40 px field).
    Item {
        id: slot
        visible: field.compact
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        readonly property bool hasText: input.text.length > 0
        readonly property bool showCap: !hasText && !field.focused && field.key !== ""
        readonly property real inset: Math.max(4, (field.height - cap.implicitHeight) / 2)
        // what the text keeps clear: the cap while it shows, else the clear button
        readonly property real reserve: inset + (showCap ? cap.implicitWidth : clear.width) + 6
        width: reserve
        KeyCap {
            id: cap
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: slot.inset
            text: field.key
            tint: field.inkDimColor
            opacity: slot.showCap ? 1 : 0
            scale: opacity
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
        }
        IconButton {
            id: clear
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: slot.inset
            size: "xs"
            icon: "close"
            contentColor: field.inkDimColor
            opacity: slot.hasText ? 1 : 0
            scale: 0.6 + 0.4 * opacity
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            Tooltip { text: "Clear" }
            onClicked: {
                input.text = "";
                field.cleared();
            }
        }
    }

    IconButton {
        id: trail
        visible: field.password
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: 4
        icon: field.revealed ? "visibility_off" : "visibility"
        Tooltip { text: field.revealed ? "Hide password" : "Show password" }
        onClicked: field.revealed = !field.revealed
    }
}
