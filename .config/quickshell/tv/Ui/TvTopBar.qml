import QtQuick
import Quickshell.Io
import qs
import qs.Components
import qs.Services

// The TV's top bar (56 px at the top safe edge), grouped like Google TV's 2025 home: on the left a round search button
// (opens YouTube search), the section tabs as one connected pill group (the selected one a full-round pill in the
// tab's colour role, TvState.accent, that glides and stretches to the next: SelectionFill) and a round
// settings button (quick settings; a muted sink shows on it as a second glyph); on the right the shortcut group
// (Ambient, hidden until G2 is built, and power), the weather (read from the main shell's weather.json, never fetched here)
// and the clock last. With the keys on the tabs the selected tab wears the 10 % focus layer and grows a little;
// Left past the first tab steps onto search, Right past the last walks settings → power (TvState.barItem), each
// growing 1.1 with a level-3 lift and the focus layer like a card.
Item {
    id: bar

    readonly property bool keys: TvState.zone === "tabs" && !TvState.page && TvState.barItem === ""
    // a right-side button has the keys
    function barFocus(name) { return TvState.zone === "tabs" && !TvState.page && TvState.barItem === name; }

    x: TvMetrics.safeX
    y: TvMetrics.safeTop
    width: parent.width - 2 * TvMetrics.safeX
    height: TvMetrics.barH

    // ---- left: search, tabs, settings ----
    Row {
        height: parent.height
        spacing: 16

        TvBarButton {
            icon: "search"
            focused: bar.barFocus("search")
            onClicked: TvState.barAct("search")
        }
        TvBarButton {
            icon: "auto_awesome"
            focused: bar.barFocus("ask")
            onClicked: TvState.barAct("ask")
        }
        TvBarButton {
            icon: "live_tv"
            focused: bar.barFocus("guide")
            onClicked: TvState.barAct("guide")
        }

        Rectangle {
            id: group
            height: parent.height
            width: tabs.implicitWidth + 8
            radius: height / 2
            color: Qt.alpha(Colors.surface_container, 0.88)

            SpringValue {
                id: lift
                target: bar.keys ? 1.06 : 1
                stiffness: 800
                ratio: 0.6
                epsilon: 0.0005
            }

            SelectionFill {
                id: fill
                radius: height / 2
                shown: true
                // the tab's colour role (TvState.role) morphs as the pill glides; the role's strong tone, not its
                // container (secondary_container barely stood off the bar's surface on Manga and Games)
                color: TvState.accent
                Behavior on color { ColorFade {} }
                target: tabs.selected ? Qt.rect(tabs.x + tabs.selected.x, tabs.y + tabs.selected.y, tabs.selected.width, tabs.selected.height) : Qt.rect(0, 0, 0, 0)
                transform: Scale {
                    origin.x: fill.width / 2
                    origin.y: fill.height / 2
                    xScale: lift.value
                    yScale: lift.value
                }
                StateLayer {
                    tint: TvState.onAccent
                    focused: bar.keys
                }
            }

            Row {
                id: tabs
                property Item selected: null
                x: 4
                y: 4
                height: parent.height - 8

                Repeater {
                    model: TvState.sections
                    Item {
                        id: tab
                        required property string modelData
                        required property int index
                        readonly property bool on: TvState.section === modelData
                        onOnChanged: if (on) tabs.selected = tab
                        Component.onCompleted: if (on) tabs.selected = tab
                        width: label.implicitWidth + 2 * 24
                        height: tabs.height

                        StyledText {
                            id: label
                            anchors.centerIn: parent
                            role: "titleMedium"
                            emphasized: tab.on
                            active: tab.on
                            text: TvState.sectionNames[tab.modelData]
                            color: tab.on ? TvState.onAccent : Qt.alpha(Colors.on_surface, 0.8)
                            Behavior on color { ColorFade {} }
                        }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: TvState.setSection(tab.modelData)
                        }
                    }
                }
            }
        }
        // quick settings: the sliders, plus volume_off while the sink is muted (the old status pill's one alert worth a glance)
        TvBarButton {
            focused: bar.barFocus("quick")
            glyphs: !TvState.audio || TvState.audio.muted ? ["tune", "volume_off"] : []
            icon: "tune"
            onClicked: TvState.barAct("quick")
        }
        // the Settings page
        TvBarButton {
            focused: bar.barFocus("settings")
            icon: "settings"
            onClicked: TvState.barAct("settings")
        }
    }

    FileView {
        id: weatherFile
        path: Paths.state + "/weather.json"
        watchChanges: true
        onFileChanged: reload()
    }
    readonly property var _now: {
        try {
            const f = JSON.parse(weatherFile.text() || "{}").forecast;
            return f && f.now ? f.now : null;
        } catch (e) {
            return null;
        }
    }
    function _wIcon(code, day) {
        if (code <= 1) return day ? "sunny" : "bedtime";
        if (code === 2) return day ? "partly_cloudy_day" : "partly_cloudy_night";
        if (code === 3) return "cloud";
        if (code === 45 || code === 48) return "foggy";
        if (code >= 71 && code <= 77 || code === 85 || code === 86) return "weather_snowy";
        if (code >= 95) return "thunderstorm";
        if (code >= 51) return "rainy";
        return "cloud";
    }

    property date now: new Date()
    Timer {
        // wake on the minute, not every second
        running: TvState.shown
        triggeredOnStart: true
        interval: (60 - bar.now.getSeconds()) * 1000 + 50
        repeat: true
        onTriggered: bar.now = new Date()
    }


    // ---- right: shortcut group, weather & clock status pill ----
    Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        spacing: 16

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12
            // Notifications bell with unread badge (M3)
            Item {
                width: notifBtn.width
                height: notifBtn.height
                TvBarButton {
                    id: notifBtn
                    icon: "notifications"
                    focused: bar.barFocus("notifs")
                    onClicked: TvState.barAct("notifs")
                }
                Rectangle {
                    visible: TvNotifs.unreadCount > 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: -2
                    anchors.rightMargin: -2
                    height: 22
                    width: Math.max(22, badgeTxt.implicitWidth + 10)
                    radius: height / 2
                    color: TvState.accent
                    StyledText {
                        id: badgeTxt
                        anchors.centerIn: parent
                        role: "labelSmall"
                        preset: "badge"
                        emphasized: true
                        color: TvState.textOnAccent
                        text: TvNotifs.unreadCount > 9 ? "9+" : String(TvNotifs.unreadCount)
                    }
                }
            }
            TvBarButton {
                icon: "wallpaper"
                // Ambient (G2)
                visible: !TvState.barOff.ambient
                focused: bar.barFocus("ambient")
                onClicked: TvState.barAct("ambient")
            }
            TvBarButton {
                icon: "power_settings_new"
                focused: bar.barFocus("power")
                onClicked: TvState.barAct("power")
            }
        }
        Rectangle {
            height: parent.height
            width: statusRow.implicitWidth + 40
            radius: height / 2
            color: Qt.alpha(Colors.surface_container, 0.88)
            anchors.verticalCenter: parent.verticalCenter

            Row {
                id: statusRow
                anchors.centerIn: parent
                spacing: 18

                // Theater mode glyph (S4)
                Icon {
                    visible: TvState.theaterMode
                    anchors.verticalCenter: parent.verticalCenter
                    name: "theaters"
                    size: 22
                    color: TvState.accent
                }

                // Active sleep timer chip (G2)
                Row {
                    visible: TvState.sleepMode !== "off"
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 5
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "bedtime"
                        size: 20
                        color: TvState.accent
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        preset: "live"
                        emphasized: true
                        color: TvState.accent
                        text: TvState.sleepMode === "epEnd" ? "Ep" : (Math.max(1, Math.ceil(TvState.sleepRemainingSec / 60)) + "m")
                    }
                }

                Row {
                    visible: bar._now !== null
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: bar._now ? bar._wIcon(bar._now.code, bar._now.isDay) : "cloud"
                        size: 26
                        color: TvState.accent
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleLarge"
                        preset: "clock"
                        text: bar._now ? Math.round(bar._now.temp) + "°" : ""
                    }
                }
                Rectangle {
                    visible: bar._now !== null
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1
                    height: 22
                    color: Qt.alpha(Colors.outline_variant, 0.45)
                }
                RollingDigits {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleLarge"
                    preset: "clock"
                    emphasized: true
                    text: Qt.formatTime(bar.now, "hh:mm")
                }
            }
        }
    }
}
