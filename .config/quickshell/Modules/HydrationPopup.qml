pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.Components

// The hydration panel's handle, always built: the bar chip uses it to open and prewarm the popup.
// The panel itself (HydrationPopupView) is built on first open and freed 2 min after it closes.
Scope {
    id: root

    property Item anchorItem: null
    property alias isOpen: panel.isOpen

    function prewarm() { panel.prewarm(); }
    function toggle() { panel.toggle(); }
    function show() { panel.show(); }
    function hide() { panel.hide(); }

    LazyPanel {
        id: panel
        HydrationPopupView {
            anchorItem: root.anchorItem
            onIsOpenChanged: panel.isOpen = isOpen
        }
    }
}
