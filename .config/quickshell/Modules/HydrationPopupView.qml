pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland
import qs.Components

// 384 px BarPopup shell wrapping HydrationPopupBody with staggered entrance.
BarPopup {
    id: win

    WlrLayershell.namespace: "quickshell:calendar_popup"
    panelWidth: 384
    spacing: 0
    followBody: true

    property int stage: 0

    onIsOpenChanged: {
        if (isOpen) {
            stageTimer.restart();
        } else {
            stageTimer.stop();
            stage = 0;
            contentBody.page = "today";
            contentBody.pickedDay = "";
        }
    }

    Timer {
        id: stageTimer
        interval: 60
        repeat: true
        onTriggered: {
            if (win.stage < 4)
                win.stage++;
            else
                stop();
        }
    }

    HydrationPopupBody {
        id: contentBody
        Layout.fillWidth: true
        Layout.preferredWidth: win.panelWidth - win.padding * 2
        Layout.maximumWidth: win.panelWidth - win.padding * 2
        isOpen: win.isOpen
        stage: win.stage
    }
}
