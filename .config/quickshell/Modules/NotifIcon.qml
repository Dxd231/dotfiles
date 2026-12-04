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
    // Extract bare freedesktop icon name from `image://icon/<name>` (or appIcon when iconIsImage).
    readonly property string _themeIcon: {
        if (iconIsImage)
            return appIcon || "";
        const p = "image://icon/";
        return iconSource.indexOf(p) === 0 ? iconSource.slice(p.length) : "";
    }

    function _nativeGlyphFor(name) {
        if (!name)
            return "";
        const n = name.trim().toLowerCase();
        if (n.indexOf("media-optical") === 0 || n.indexOf("drive-optical") === 0)
            return "album";
        if (n.indexOf("drive-removable-media") === 0 || n.indexOf("usb") !== -1)
            return "usb";
        if (n.indexOf("drive-harddisk") === 0)
            return "hard_drive";
        if (n.indexOf("weather-showers") === 0 || n.indexOf("weather-rain") === 0 || n.indexOf("weather-storm") === 0)
            return "rainy";
        if (n.indexOf("weather-") === 0)
            return "partly_cloudy_day";
        if (n.indexOf("dialog-error") === 0 || n === "error")
            return "error";
        if (n.indexOf("dialog-warning") === 0 || n === "warning")
            return "warning";
        if (n.indexOf("dialog-information") === 0)
            return "info";
        if (n.indexOf("dialog-password") === 0 || n.indexOf("security-") === 0)
            return "shield_lock";
        if (n.indexOf("network-wireless") === 0 || n.indexOf("nm-") === 0)
            return "wifi";
        if (n.indexOf("network-wired") === 0)
            return "lan";
        if (n.indexOf("bluetooth") === 0)
            return "bluetooth";
        if (n.indexOf("audio-") === 0)
            return "volume_up";
        if (n.indexOf("battery-") === 0)
            return "battery_full";
        if (n.indexOf("preferences-system") === 0)
            return "settings";
        if (n.indexOf("system-software") === 0 || n.indexOf("package-") === 0)
            return "inventory_2";
        if (n.indexOf("system-suspend") === 0 || n.indexOf("system-hibernate") === 0)
            return "bedtime";
        if (n.indexOf("folder") === 0 || n === "system-file-manager")
            return "folder";
        return "";
    }

    // Standard freedesktop icons and the shell's own notifications wear a Material Symbol
    // instead of a multi-color theme icon or a fallback letter.
    readonly property string glyph: _nativeGlyphFor(_themeIcon)
        || ({
            "Calendar": "event",
            "Tasks": "task_alt",
            "Alarm": "alarm",
            "Focus timer": "timer",
            "Hydration": "water_drop",
            "Finder": "folder",
            "Wallpaper": "wallpaper",
            "Weather": "partly_cloudy_day",
            "Memory watch": "memory"
        })[appName] || ""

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
        source: root.glyph !== "" ? "" : (root.iconIsImage ? (root.appIcon ? "image://icon/" + root.appIcon : "") : root.iconSource)
        sourceSize: Qt.size(48, 48)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
    }
}
