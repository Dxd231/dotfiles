import QtQuick
import qs
import qs.Components
import qs.Services

// What a search covers, under the path chips while a search is open: the scope as a connected pair (This
// folder / Home), then filter chips for the kind (pictures, videos, documents, audio, folders), the tags in
// use (Tags) and hidden files. Scrolls sideways when the pane is narrower than the row.
Flickable {
    id: chips

    required property var tab
    implicitHeight: 44
    contentWidth: row.width + 4
    contentHeight: height
    interactive: contentWidth > width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Row {
        id: row
        x: 0
        y: 6
        spacing: 8

        // a list (Recents, a tag's files) has no folders below to walk
        Row {
            spacing: 2
            visible: !chips.tab.isVirtual
            ConnectedButton {
                position: "first"
                icon: "folder"
                showCheck: false
                iconFilled: selected
                text: "This folder"
                selected: chips.tab.scope === "folder"
                onClicked: chips.tab.setScope("folder")
            }
            ConnectedButton {
                position: "last"
                icon: "home"
                showCheck: false
                iconFilled: selected
                text: "Home"
                selected: chips.tab.scope === "home"
                onClicked: chips.tab.setScope("home")
            }
        }
        Item { width: 4; height: 1 }
        Repeater {
            model: [
                { id: "image", label: "Pictures" },
                { id: "video", label: "Videos" },
                { id: "doc", label: "Documents" },
                { id: "audio", label: "Audio" },
                { id: "folder", label: "Folders" }
            ]
            delegate: Chip {
                required property var modelData
                kind: "filter"
                text: modelData.label
                selected: chips.tab.chips[modelData.id] === true
                onClicked: chips.tab.toggleChip(modelData.id)
            }
        }
        // the tags in use, each a filter chip led by its dot (a tag's own view doesn't offer itself)
        Item { width: 4; height: 1; visible: tagChips.count > 0 }
        Repeater {
            id: tagChips
            model: Tags.all.filter(d => (Tags.counts[d.name] || 0) > 0 && d.name !== chips.tab.tagName)
            delegate: TagChip {
                required property var modelData
                tag: modelData.name
                selected: chips.tab.chips["tag:" + modelData.name] === true
                onClicked: chips.tab.toggleChip("tag:" + modelData.name)
            }
        }
        Item { width: 4; height: 1 }
        Chip {
            kind: "filter"
            text: "Hidden files"
            selected: Places.prefs.hidden
            onClicked: Places.set("hidden", !Places.prefs.hidden)
        }
    }
}
