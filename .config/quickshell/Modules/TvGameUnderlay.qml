import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Under a TV game: while a monitor shows the game's workspace (`tvgame`, tv/scripts/game_watch.py), a full-screen
// layer on the Bottom layer covers the wallpaper there, and the bar, dock and desktop widgets step away (Tv.gameWs:
// the widgets' window remaps as cards come and go, which put it above this one). It shows the game's loading-screen look (tv/Ui/TvGameLaunch: the hero art deep-blurred under
// a dark scrim, the logo, else the title, in the middle; Tv.game from TV), on black. Under every window: on the Top
// layer it covered gamescope's window before that went fullscreen (2026-11-16). A game quitting leaves this picture,
// not the desktop, until TV fades in over it; TV's switch back to the workspace left (under TV) takes it away.
// Mapped as the workspace is switched to, before the game's window goes fullscreen: Hyprland 0.57 draws a layer
// mapped over a fullscreen window at alpha 0. Static: nothing animates under the game.
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: under
        required property var modelData
        screen: modelData
        visible: (Hyprland.monitorFor(modelData)?.activeWorkspace?.name ?? "") === "tvgame"
        anchors { left: true; right: true; top: true; bottom: true }
        exclusionMode: ExclusionMode.Ignore
        color: "black"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.namespace: "quickshell:tvgame"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        readonly property var game: Tv.game

        // past the edges: the blur reads transparent outside the picture and would darken them
        Image {
            anchors.fill: parent
            anchors.margins: -96
            source: under.visible && under.game && under.game.backdrop || ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize: Qt.size(480, 270)
            visible: status === Image.Ready
            layer.enabled: visible
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1
                blurMax: 64
                brightness: -0.4
                saturation: -0.1
            }
        }
        Rectangle {
            anchors.fill: parent
            color: Colors.scrim
            opacity: 0.55
        }

        Image {
            id: logo
            anchors.centerIn: parent
            width: 720
            height: 220
            source: under.visible && under.game && under.game.logo || ""
            fillMode: Image.PreserveAspectFit
            sourceSize: Qt.size(1440, 440)
            asynchronous: true
            smooth: true
            visible: status === Image.Ready
        }
        StyledText {
            anchors.centerIn: parent
            width: 880
            visible: !!under.game && logo.status !== Image.Ready && logo.status !== Image.Loading
            horizontalAlignment: Text.AlignHCenter
            role: "displayMedium"
            jp: /[぀-ヿ一-鿿]/.test(under.game && under.game.title || "")
            text: under.game && under.game.title || ""
            color: Colors.on_surface
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
    }
}
