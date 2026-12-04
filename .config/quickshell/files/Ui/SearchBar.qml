import QtQuick
import qs
import qs.Components

// The search pill in the content headline: the shell's compact search field (40 px, full round) that widens
// when it has the keys or a query. Typing filters the open folder at once; Enter walks the folders below too.
// Esc clears the search and gives the keys back; Down or Tab hands them to the results. Ctrl+T/W/Tab/1-4
// and Alt+1-9 keep working while typing (forwarded to the window).
Item {
    id: bar

    required property var tab
    // the window takes the keys back (Esc, Down, Enter on a finished search)
    signal release()
    // a window shortcut pressed inside the field
    signal shortcut(var event)

    readonly property bool focused: field.focused
    // a narrow headline: at rest the pill folds into a round search button, so the folder's name keeps its room
    property bool collapsed: false
    readonly property bool _folded: collapsed && !focused && tab.query === ""
    // the width while searching (the window gives it the whole headline row when the name wouldn't fit beside it)
    property real openWidth: 360
    readonly property bool active: focused || tab.query !== ""
    implicitHeight: 40
    height: 40
    width: wide.value

    SpringValue {
        id: wide
        target: bar.active ? bar.openWidth : bar._folded ? 40 : 216
        stiffness: 600
        ratio: 0.85
        epsilon: 0.05
    }

    // Ctrl+F: open, take the keys, select what is there
    function open() {
        tab.searchOpen = true;
        field.forceActiveFocus();
        field.input.selectAll();
    }

    Elevation {
        anchors.fill: parent
        level: bar.active ? 2 : 1
        radius: height / 2
    }
    TextField {
        id: field
        anchors.fill: parent
        compact: true
        opacity: bar._folded ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        label: "Search"
        leadingIcon: "search"
        key: "Ctrl F"
        onEdited: t => bar.tab.setQuery(t)
        onCleared: bar.tab.setQuery("")
        onAccepted: {
            if (bar.tab.filtering && !bar.tab.deepActive && !bar.tab.isVirtual)
                bar.tab.startDeep();
            else
                bar.release();
        }
        onFocusedChanged: {
            if (!focused && !bar.tab.filtering)
                bar.tab.searchOpen = false;
        }
        input.Keys.onPressed: e => {
            const ctrl = e.modifiers & Qt.ControlModifier, alt = e.modifiers & Qt.AltModifier;
            if (e.key === Qt.Key_Escape) {
                bar.tab.clearSearch(true);
                bar.release();
                e.accepted = true;
            } else if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab && !ctrl) {
                bar.release();
                e.accepted = true;
            } else if (ctrl && !alt && (e.key === Qt.Key_T || e.key === Qt.Key_W || e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab
                                          || e.key === Qt.Key_1 || e.key === Qt.Key_2 || e.key === Qt.Key_3 || e.key === Qt.Key_4 || e.key === Qt.Key_H)
                       || alt && e.key >= Qt.Key_1 && e.key <= Qt.Key_9
                       || ctrl && (e.modifiers & Qt.ShiftModifier) && e.key === Qt.Key_P) {
                bar.shortcut(e);
                e.accepted = true;
            }
        }
    }

    // the folded pill: a round icon button of the same colour, the field's own icon left in place
    Clickable {
        anchors.fill: parent
        restRadius: height / 2
        color: Colors.surface_container_high
        contentColor: Colors.on_surface_variant
        opacity: bar._folded ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        onClicked: bar.open()
        Icon {
            anchors.centerIn: parent
            name: "search"
            size: 20
            color: Colors.on_surface_variant
        }
        Tooltip { text: "Search"; keys: "Ctrl F"; below: true }
    }

    // the tab changed or the query was set from outside: the field shows this tab's
    Connections {
        target: bar.tab
        function onQueryChanged() {
            if (field.text !== bar.tab.query)
                field.text = bar.tab.query;
        }
    }
    onTabChanged: field.text = tab.query
    Component.onCompleted: field.text = tab.query
}
