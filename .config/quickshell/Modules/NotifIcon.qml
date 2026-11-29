import QtQuick
import qs
import qs.Components

// A notification's app icon circle (notification_2025_icon_circle_size 40, padding 8 -> 24 icon):
// primary_container, error_container when critical. Shows the shell's own glyph, else the app's theme icon,
// else the app name's initial. Used by NotifCard and NotifGroupHeader.
Rectangle {
    id: root

    property string appName: ""
    property string iconSource: ""
    // the notification's icon is a picture (it shows as the card's right icon): use the app's icon here
    property bool iconIsImage: false
    property string appIcon: ""
    property bool critical: false
    // the shell's own notifications wear a Material symbol instead of a theme icon or a letter
    readonly property string glyph: ({ "Calendar": "event", "Tasks": "task_alt", "Alarm": "alarm", "Focus timer": "timer" })[appName] || ""

    width: 40
    height: 40
    radius: Motion.shapeFull
    color: critical ? Colors.error_container : Colors.primary_container
    Behavior on color { ColorAnimation { duration: Motion.short4 } }

    StyledText {
        anchors.centerIn: parent
        opacity: iconImage.status !== Image.Ready && root.glyph === "" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { Fade {} }
        role: "titleMedium"
        color: root.critical ? Colors.on_error_container : Colors.on_primary_container
        text: root.appName.length > 0 ? root.appName.charAt(0).toUpperCase() : "?"
    }
    Icon {
        anchors.centerIn: parent
        visible: root.glyph !== ""
        name: root.glyph
        size: 24
        color: root.critical ? Colors.on_error_container : Colors.on_primary_container
    }
    Image {
        id: iconImage
        anchors.centerIn: parent
        width: 24
        height: 24
        opacity: status === Image.Ready && root.glyph === "" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { Fade {} }
        source: root.iconIsImage ? (root.appIcon ? "image://icon/" + root.appIcon : "") : root.iconSource
        sourceSize: Qt.size(48, 48)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
    }
}
