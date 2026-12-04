import QtQuick
import qs
import qs.Components

// The gallery's Tooltips tab: the tooltip pattern (docs/m3e/layout.md "Tooltips") live. Plain tooltips name
// icon-only buttons (with their shortcut); the four sides with the caret; rich tooltips explain a feature, with
// an optional title and one action. `pinned` (the headless shot) holds them open without a pointer.
Item {
    id: page

    property bool pinned: false
    property string note: "Hover the buttons"
    // the headless grab only sees this page, not the window's content item the bubbles normally go to
    readonly property Item tipHost: pinned ? page : null

    Column {
        x: 32
        spacing: 28

        // 1. plain: every icon-only button names itself
        Column {
            spacing: 12
            StyledText { role: "titleMedium"; emphasized: true; text: "Plain: name an icon-only button" }
            StyledText { role: "bodyMedium"; color: Colors.on_surface_variant; text: "Short noun or verb, no dots, shortcut in parentheses." }
            Toolbar {
                IconButton { icon: "crop_free"; Tooltip { host: page.tipHost; text: "Region"; keys: "R"; hovered: page.pinned || parent.hovered } }
                IconButton { icon: "desktop_windows"; Tooltip { host: page.tipHost; text: "Screen"; keys: "S" } }
                IconButton { icon: "timer"; Tooltip { host: page.tipHost; text: "Delay"; keys: "D" } }
                IconButton { icon: "more_vert"; Tooltip { host: page.tipHost; text: "More options" } }
            }
        }

        // 2. the sides and the caret
        Column {
            spacing: 12
            StyledText { role: "titleMedium"; emphasized: true; text: "Position and caret" }
            StyledText { role: "bodyMedium"; color: Colors.on_surface_variant; text: "Above by default; below near the top edge; left or right beside a rail. Caret opt-in." }
            Item {
                width: 620
                height: 96
                Row {
                    anchors.centerIn: parent
                    spacing: 120
                    IconButton { icon: "arrow_upward"; Tooltip { host: page.tipHost; text: "Above"; caret: true; hovered: page.pinned || parent.hovered } }
                    IconButton { icon: "arrow_downward"; Tooltip { host: page.tipHost; text: "Below"; position: "below"; caret: true; hovered: page.pinned || parent.hovered } }
                    IconButton { icon: "arrow_back"; Tooltip { host: page.tipHost; text: "Left"; position: "left"; caret: true; hovered: page.pinned || parent.hovered } }
                    IconButton { icon: "arrow_forward"; Tooltip { host: page.tipHost; text: "Right"; position: "right"; caret: true } }
                }
            }
        }

        // 3. rich: explain, optionally act
        Column {
            spacing: 12
            StyledText { role: "titleMedium"; emphasized: true; text: "Rich: explain a feature" }
            StyledText { role: "bodyMedium"; color: Colors.on_surface_variant; text: "Title + a sentence or two + at most one action. Stays while the pointer is on it." }
            Item {
                width: 620
                height: 190
                Row {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    x: 120
                    spacing: 32
                    IconButton {
                        icon: "info"
                        RichTooltip {
                            host: page.tipHost
                            caret: true
                            hovered: page.pinned || parent.hovered
                            title: "Grayscale"
                            text: "Turns the whole screen grey to make it less tempting."
                            actionText: "Settings"
                            onActionClicked: page.note = "Action clicked"
                        }
                    }
                    IconButton {
                        icon: "help"
                        RichTooltip { host: page.tipHost; text: "A rich tooltip can be text only, when a plain one would be too short." }
                    }
                }
            }
        }
        StyledText { role: "labelLarge"; color: Colors.primary; text: page.note }
    }
}
