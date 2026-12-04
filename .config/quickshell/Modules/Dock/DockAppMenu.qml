pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import "../../Components/FileKind.js" as FileKind

// Android 16 M3 Expressive right-click app menu: a column of MenuGroup surfaces (2 px apart, no outer box).
// Groups: [App actions] | [Recent files (when non-empty)] | [Dock & destructive actions].
Column {
    id: menu

    property var appActions: []       // [{ text, icon, run }]
    property var recentFiles: []      // [{ name, path }]
    property var dockActions: []      // [{ text, icon, tone, run }]

    signal actionTriggered(var action)
    signal recentTriggered(var recent)

    readonly property bool hasApp: appActions.length > 0
    readonly property bool hasRecent: recentFiles.length > 0
    readonly property bool hasDock: dockActions.length > 0
    readonly property int groupCount: (hasApp ? 1 : 0) + (hasRecent ? 1 : 0) + (hasDock ? 1 : 0)

    function groupPos(idx) {
        if (groupCount <= 1) return "only"
        if (idx === 0) return "first"
        if (idx === groupCount - 1) return "last"
        return "middle"
    }
    function itemPos(i, len) {
        if (len <= 1) return "only"
        if (i === 0) return "first"
        if (i === len - 1) return "last"
        return "middle"
    }

    spacing: 2
    width: 264

    // Group 1: App actions (desktop actions, New window, Show all windows, Minimize)
    MenuGroup {
        visible: menu.hasApp
        width: parent.width
        position: menu.groupPos(0)

        Repeater {
            model: menu.appActions
            delegate: MenuItem {
                required property var modelData
                required property int index
                width: parent.width
                grouped: true
                position: menu.itemPos(index, menu.appActions.length)
                text: String(modelData.text || "")
                icon: String(modelData.icon || "")
                tone: String(modelData.tone || "normal")
                onClicked: menu.actionTriggered(modelData)
            }
        }
    }

    // Group 2: Recent files (from Services/RecentFiles)
    MenuGroup {
        visible: menu.hasRecent
        width: parent.width
        position: menu.groupPos(menu.hasApp ? 1 : 0)

        Repeater {
            model: menu.recentFiles.slice(0, 5)
            delegate: MenuItem {
                required property var modelData
                required property int index
                width: parent.width
                grouped: true
                position: menu.itemPos(index, Math.min(5, menu.recentFiles.length))
                text: String(modelData.name || "")
                icon: FileKind.glyph(FileKind.of(String(modelData.name || "")))
                elide: Text.ElideMiddle
                onClicked: menu.recentTriggered(modelData)
            }
        }
    }

    // Group 3: Dock & destructive actions (Keep/Remove pin, Forget icon, Close window(s))
    MenuGroup {
        visible: menu.hasDock
        width: parent.width
        position: menu.groupPos((menu.hasApp ? 1 : 0) + (menu.hasRecent ? 1 : 0))

        Repeater {
            model: menu.dockActions
            delegate: MenuItem {
                required property var modelData
                required property int index
                width: parent.width
                grouped: true
                position: menu.itemPos(index, menu.dockActions.length)
                text: String(modelData.text || "")
                icon: String(modelData.icon || "")
                tone: String(modelData.tone || "normal")
                onClicked: menu.actionTriggered(modelData)
            }
        }
    }
}
