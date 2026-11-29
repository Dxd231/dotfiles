pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Adaptive Anime & Manga immersion companion popup.
BarPopup {
    id: win

    property var shelf: null
    property int stage: 0

    panelWidth: 392
    padding: 14
    spacing: 0
    followBody: true
    WlrLayershell.namespace: "quickshell:calendar_popup"

    readonly property real maxBodyHeight: Math.max(360, (screen ? screen.height : 1080) - 88)

    function openLog() {
        show();
    }

    onIsOpenChanged: {
        if (isOpen) {
            AniList.refreshGuide(false);
            stageTimer.restart();
        } else {
            stageTimer.stop();
            stage = 0;
        }
    }

    Timer {
        id: stageTimer
        interval: 55
        repeat: true
        onTriggered: {
            if (win.stage < 6)
                win.stage++;
            else
                stop();
        }
    }

    Flickable {
        id: scroll
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentBody.implicitHeight, win.maxBodyHeight)
        contentWidth: width
        contentHeight: contentBody.implicitHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick

        ImmersionPopupBody {
            id: contentBody
            width: scroll.width
            isOpen: win.isOpen
            stage: win.stage
            shelf: win.shelf
            onRequestHide: win.hide()
        }
    }
}
