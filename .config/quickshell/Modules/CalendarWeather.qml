pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The weather for the day picked in the calendar, on a card under the day grid. Today: the temperature now, the
// condition and feels-like, the UV · air · rain · sun group and the next six hours. A forecast day (up to 15 ahead,
// and the forecast's past week): its high / low, rain, UV, sunrise and sunset, and that day's hours every three hours.
// An older day from the log: what was recorded. The glyph morphs, the number rolls and the words cross-fade as
// the pick moves. The place pill opens an inline search: a picked place is pinned, "Use my location" unpins.
// `kind` is "none" when there is nothing for the day, so the calendar can fold the card away.
Item {
    id: root

    // the calendar's picked day and today, as local dates
    property var date: new Date()
    property var today: new Date()
    // the popup is up; going false folds the search back
    property bool active: false

    property bool searchOpen: false

    implicitHeight: card.implicitHeight

    // days from today, then the same day in the place's own calendar (a pinned place may sit in another time zone)
    readonly property int offset: {
        const t = new Date(today.getFullYear(), today.getMonth(), today.getDate());
        const d = new Date(date.getFullYear(), date.getMonth(), date.getDate());
        return Math.round((d - t) / 86400000);
    }
    readonly property string key: shiftKey(Weather.todayKey, offset)
    readonly property var day: Weather.dayFor(key)
    readonly property var logged: Weather.log[key] || null
    // now | forecast | past (the forecast's own past days) | logged | none
    readonly property string kind: offset === 0 ? "now" : day ? (offset > 0 ? "forecast" : "past") : logged ? "logged" : "none"
    readonly property bool isNow: kind === "now"
    readonly property var src: isNow ? Weather.today : day || logged
    readonly property bool hasData: isNow ? Weather.ready : src !== null

    function two(n) { return (n < 10 ? "0" : "") + n; }
    function shiftKey(k, days) {
        const d = new Date(k + "T00:00:00Z");
        d.setUTCDate(d.getUTCDate() + days);
        return d.toISOString().slice(0, 10);
    }

    readonly property int code: isNow ? (Weather.ready ? Weather.now.code : -1) : src ? src.code : -1
    readonly property bool isDay: isNow && Weather.ready ? Weather.now.isDay : true
    readonly property var cond: Weather.condition(code, isDay)

    readonly property color kindBg: Weather.status === "offline"
        ? Colors.error_container
        : Weather.status === "stale" ? Colors.tertiary_container
        : Colors.secondary_container
    readonly property color kindFg: Weather.status === "offline"
        ? Colors.on_error_container
        : Weather.status === "stale" ? Colors.on_tertiary_container
        : Colors.on_secondary_container

    readonly property string bigTemp: !hasData ? "" : isNow ? Weather.temp(Weather.now.temp) : Weather.temp(src.max)
    readonly property string kindLabel: {
        if (Weather.status === "offline")
            return "Offline";
        if (isNow)
            return Weather.status === "stale" ? Weather.ageMin + " min ago" : "";
        return kind === "forecast" ? "Forecast" : kind === "none" ? "" : "Recorded";
    }

    // the wettest of the next twelve hours (today), as the widget shows it
    readonly property int popNext: Weather.nextHours.slice(0, 12).reduce((m, h) => Math.max(m, h.pop || 0), 0)
    // the next sunrise or sunset (today)
    readonly property string sunLabel: {
        const t = Weather.today;
        if (!t)
            return "";
        const s = Weather.nowMs / 1000;
        if (s < t.sunrise)
            return t.sunriseLabel;
        if (s <= t.sunset)
            return t.sunsetLabel;
        const next = Weather.dayFor(shiftKey(Weather.todayKey, 1));
        return next ? next.sunriseLabel : t.sunriseLabel;
    }
    readonly property var dayUv: day && day.uvMax !== null && day.uvMax !== undefined ? Weather.uvBandOf(day.uvMax) : null

    // today: now and the five hours after; another day: its hours from 06:00 to 21:00, three apart
    readonly property var hours: {
        if (isNow)
            return Weather.nextHours.slice(0, 6).map((h, i) => item(h, i === 0 ? "Now" : two(h.h) + ":00"));
        if (!day)
            return [];
        return Weather.hourly.filter(h => h.h >= 6 && h.h % 3 === 0 && Weather.dateKey(h.t) === key).map(h => item(h, two(h.h) + ":00"));
    }
    function item(h, label) {
        const c = Weather.condition(h.code, h.isDay);
        return { label: label, icon: c.icon, svg: c.svg, tint: Weather.tintOf(c), value: Weather.temp(h.temp), sub: h.pop >= 20 ? h.pop + "%" : "" };
    }

    function openSearch() {
        Weather.searchResults = [];
        field.text = "";
        searchOpen = true;
        field.input.forceActiveFocus();
    }
    function closeSearch() {
        searchOpen = false;
        searchDebounce.stop();
        root.forceActiveFocus();
    }
    function pick(place) {
        Weather.pin(place);
        closeSearch();
    }

    onActiveChanged: if (!active) searchOpen = false

    // Esc folds the search first; the next one reaches the popup and closes it
    Keys.onEscapePressed: e => {
        if (searchOpen) {
            closeSearch();
            e.accepted = true;
        } else {
            e.accepted = false;
        }
    }

    Timer {
        id: searchDebounce
        interval: 350
        onTriggered: if (field.text.trim() !== "") Weather.search(field.text.trim())
    }

    Rectangle {
        id: card
        width: parent.width
        implicitHeight: col.implicitHeight + 28
        radius: Motion.shapeLargeIncreased
        color: Colors.surface_container_high
        Behavior on color { ColorFade {} }
        clip: true

        Column {
            id: col
            x: 14
            y: 14
            width: parent.width - 28
            // 0: the sections below fold, and their gaps fold with them (a positioner's spacing would snap)
            spacing: 0

            // ---- where, and what kind of figure this is ----
            Item {
                width: parent.width
                height: 30

                Clickable {
                    id: placePill
                    readonly property real maxW: parent.width - (kindPill.visible ? kindPill.width + 10 : 0)
                    height: 30
                    width: placeW.value
                    SpringValue { id: placeW; target: Math.min(placePill.maxW, 12 + 15 + 6 + placeText.implicitWidth + 6 + 15 + 10); stiffness: 800; ratio: 0.6; epsilon: 0.2 }
                    restRadius: height / 2
                    pressedRadius: Motion.shapeSmall
                    color: root.searchOpen ? Colors.secondary_container : Colors.surface_container_highest
                    Behavior on color { ColorFade {} }
                    contentColor: root.searchOpen ? Colors.on_secondary_container : Colors.on_surface
                    clip: true
                    onClicked: root.searchOpen ? root.closeSearch() : root.openSearch()

                    Icon {
                        id: srcIcon
                        anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                        size: 15
                        name: Weather.sourceIcon
                        color: root.searchOpen ? placePill.contentColor : Colors.primary
                    }
                    SwapText {
                        id: placeText
                        anchors { left: srcIcon.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
                        width: Math.min(implicitWidth, Math.max(0, placePill.width - 12 - 15 - 6 - 6 - 15 - 10))
                        elide: Text.ElideRight
                        role: "labelMedium"
                        emphasized: true
                        color: placePill.contentColor
                        value: Weather.placeName || (Weather.busy ? "Finding you…" : "Set a place")
                    }
                    Icon {
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        size: 15
                        name: "expand_more"
                        color: Qt.alpha(placePill.contentColor, 0.78)
                        rotation: searchTurn.value
                        SpringValue { id: searchTurn; target: root.searchOpen ? 180 : 0; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
                    }
                }
                // Status/kind pill (shown for Forecast / Recorded / Offline / stale; hidden when "Now" is already in the strip)
                Rectangle {
                    id: kindPill
                    visible: root.kindLabel !== ""
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    height: 26
                    width: kindW.value
                    radius: height / 2
                    color: root.kindBg
                    Behavior on color { ColorFade {} }
                    clip: true
                    SpringValue { id: kindW; target: 10 + kindText.implicitWidth + 10; stiffness: 800; ratio: 0.6; epsilon: 0.2 }

                    SwapText {
                        id: kindText
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        color: root.kindFg
                        value: root.kindLabel
                    }
                }
            }

            // ---- pin picker: search field, "Use my location", hits ----
            Collapse {
                width: parent.width
                open: root.searchOpen
                gap: 12
                frameSpring: true

                Column {
                    spacing: 0

                    TextField {
                        id: field
                        width: parent.width
                        compact: true
                        leadingIcon: "search"
                        label: "City, or paste coordinates"
                        onEdited: t => {
                            if (t.trim() === "") {
                                searchDebounce.stop();
                                Weather.searchResults = [];
                            } else {
                                searchDebounce.restart();
                            }
                        }
                        onCleared: Weather.searchResults = []
                        onAccepted: t => {
                            if (Weather.searchResults.length > 0 && !searchDebounce.running)
                                root.pick(Weather.searchResults[0]);
                            else if (t.trim() !== "") {
                                searchDebounce.stop();
                                Weather.search(t.trim());
                            }
                        }
                    }

                    Collapse {
                        width: parent.width
                        open: Weather.pinned !== null
                        gap: 8
                        frameSpring: true
                        Item {
                            implicitHeight: 32
                            Chip {
                                icon: "my_location"
                                text: "Use my location"
                                onClicked: {
                                    Weather.unpin();
                                    root.closeSearch();
                                }
                            }
                        }
                    }

                    Collapse {
                        width: parent.width
                        open: Weather.searching || (field.text.trim() !== "" && !searchDebounce.running && Weather.searchResults.length === 0)
                        gap: 8
                        frameSpring: true
                        StyledText {
                            leftPadding: 12
                            role: "bodyMedium"
                            color: Colors.on_surface_variant
                            text: Weather.searching ? "Searching…" : "No places found"
                        }
                    }

                    Item {
                        width: parent.width
                        height: Weather.searchResults.length > 0 ? 8 : 0
                    }
                    MenuGroup {
                        width: parent.width
                        visible: Weather.searchResults.length > 0
                        position: "only"
                        containerColor: Colors.surface_container_low
                        Repeater {
                            model: Weather.searchResults.slice(0, 5)
                            delegate: MenuItem {
                                id: hit
                                required property var modelData
                                required property int index
                                readonly property int count: Math.min(5, Weather.searchResults.length)
                                width: parent.width
                                grouped: true
                                position: count === 1 ? "only" : index === 0 ? "first" : index === count - 1 ? "last" : "middle"
                                icon: "location_on"
                                text: modelData.name + (modelData.admin && modelData.admin !== modelData.name ? ", " + modelData.admin : "")
                                elide: Text.ElideRight
                                note: modelData.country || ""
                                onClicked: root.pick(modelData)
                                Appear { delay: hit.index * 35; frameSpring: true }
                            }
                        }
                    }
                }
            }

            // ---- the day: big hero temp + condition/H/L left, raised weather stage right ----
            Item {
                width: parent.width
                height: 104

                // Left: hero temperature, condition + H/L, and feels-like subtitle
                Column {
                    anchors {
                        left: parent.left
                        right: glyph.left
                        rightMargin: 12
                        verticalCenter: glyph.verticalCenter
                    }
                    spacing: 2

                    RollingDigits {
                        id: tempText
                        role: "displayMedium"
                        pixelSize: 52
                        emphasized: true
                        preset: "hero"
                        active: root.isNow
                        color: Colors.on_surface
                        text: root.bigTemp
                        opacity: root.hasData ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }

                    Row {
                        width: parent.width
                        spacing: 8
                        visible: root.hasData

                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleSmall"
                            emphasized: true
                            preset: "editorial"
                            color: Colors.on_surface
                            value: root.hasData ? root.cond.label : ""
                        }

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            visible: root.isNow ? Weather.today !== null : root.src !== null

                            Icon {
                                visible: root.isNow
                                anchors.verticalCenter: parent.verticalCenter
                                size: 13
                                name: "arrow_upward"
                                color: Colors.primary
                            }
                            SwapText {
                                visible: root.isNow
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                emphasized: true
                                preset: "badge"
                                color: Colors.on_surface
                                value: Weather.today ? Weather.temp(Weather.today.max) : ""
                            }
                            Item { visible: root.isNow; width: 3; height: 1 }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 13
                                name: "arrow_downward"
                                color: Colors.on_surface_variant
                            }
                            SwapText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                emphasized: true
                                preset: "badge"
                                color: Colors.on_surface_variant
                                value: root.isNow
                                    ? (Weather.today ? Weather.temp(Weather.today.min) : "")
                                    : (root.src ? Weather.temp(root.src.min) : "")
                            }
                        }
                    }

                    SwapText {
                        visible: root.isNow || !root.hasData
                        width: parent.width
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        value: !root.hasData
                            ? (Weather.busy ? "Finding the weather…" : "No forecast yet")
                            : "Feels like " + Weather.temp(Weather.now.feels)
                    }
                }

                // Right: raised tonal circle stage holding the authentic Google Weather v4 SVG
                Rectangle {
                    id: glyph
                    anchors {
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        verticalCenterOffset: 4
                    }
                    width: 84
                    height: 84
                    radius: width / 2
                    color: Colors.surface_container_highest
                    Behavior on color { ColorFade {} }

                    SpringValue { id: glyphZoom; target: glyphHover.hovered ? 1.08 : 1.0; stiffness: 500; ratio: 0.66 }
                    SpringValue { id: glyphTilt; target: glyphHover.hovered ? 8 : 0; stiffness: 420; ratio: 0.72 }
                    HoverHandler { id: glyphHover }

                    WeatherIcon {
                        anchors.centerIn: parent
                        size: 56
                        scale: glyphZoom.value
                        rotation: glyphTilt.value
                        name: root.hasData ? root.cond.svg : "cloudy"
                    }
                }
            }

            // ---- UV · air · rain · sun (today), or rain · UV · sunrise · sunset (a forecast day) ----
            Collapse {
                width: parent.width
                open: root.isNow ? Weather.ready : root.day !== null
                gap: 12
                frameSpring: true

                Row {
                    id: segs
                    spacing: 2
                    // spare room is shared evenly; when the words don't fit, only the longest pills give way (down to a
                    // common cap), so a short "UV 1" never elides because "Rain now" is long
                    readonly property var extras: {
                        const n = [p1.natural, p2.natural, p3.natural, p4.natural];
                        const avail = width - 3 * spacing;
                        const sum = n.reduce((a, b) => a + b, 0);
                        if (sum <= avail)
                            return n.map(() => (avail - sum) / 4);
                        const sorted = n.slice().sort((a, b) => a - b);
                        let used = 0, cap = avail / 4;
                        for (let i = 0; i < 4; i++) {
                            const c = (avail - used) / (4 - i);
                            if (sorted[i] > c) {
                                cap = c;
                                break;
                            }
                            used += sorted[i];
                        }
                        return n.map(v => Math.min(v, cap) - v);
                    }
                    readonly property bool soon: Weather.rainIn !== null

                    WeatherPill {
                        id: p1
                        extra: segs.extras[0]
                        first: true
                        icon: root.isNow ? "wb_sunny" : "water_drop"
                        text: root.isNow ? (Weather.uvBand ? "UV " + Math.round(Weather.uvBand.value) + (Weather.uvBand.tone === "calm" ? "" : " " + Weather.shortBand(Weather.uvBand)) : "UV –")
                            : !root.day ? "" : root.offset < 0 ? Math.round(root.day.precipSum || 0) + " mm" : (root.day.popMax || 0) + "%"
                        tone: root.isNow && Weather.uvBand ? Weather.uvBand.tone : "calm"
                    }
                    WeatherPill {
                        id: p2
                        extra: segs.extras[1]
                        icon: root.isNow ? "air" : "wb_sunny"
                        text: root.isNow ? (Weather.aqiBand ? "AQI " + Math.round(Weather.aqiBand.value) + (Weather.aqiBand.tone === "calm" ? "" : " " + Weather.shortBand(Weather.aqiBand)) : "AQI –")
                            : root.dayUv ? "UV " + Math.round(root.dayUv.value) + (root.dayUv.tone === "calm" ? "" : " " + Weather.shortBand(root.dayUv)) : "UV –"
                        tone: root.isNow ? (Weather.aqiBand ? Weather.aqiBand.tone : "calm") : root.dayUv ? root.dayUv.tone : "calm"
                    }
                    WeatherPill {
                        id: p3
                        extra: segs.extras[2]
                        icon: root.isNow ? (segs.soon ? "umbrella" : "water_drop") : "wb_twilight"
                        text: root.isNow ? (segs.soon ? (Weather.rainIn < 5 ? "Now" : Weather.rainIn + " min") : root.popNext + "%")
                            : root.day ? root.day.sunriseLabel || "–" : ""
                        tone: root.isNow && segs.soon ? "warn" : "calm"
                    }
                    WeatherPill {
                        id: p4
                        extra: segs.extras[3]
                        last: true
                        icon: root.isNow ? "" : "bedtime"
                        text: root.isNow ? root.sunLabel : root.day ? root.day.sunsetLabel || "–" : ""
                        sunProgress: root.isNow ? Weather.sunProgress : -2
                    }
                }
            }

            // ---- the hours ----
            Collapse {
                width: parent.width
                open: root.hours.length > 0
                gap: 10
                frameSpring: true

                HourlyStrip {
                    implicitHeight: 78
                    items: root.hours
                    selected: root.isNow ? 0 : -1
                    iconSize: 22
                    gap: 3
                    outerRadius: Motion.shapeLarge
                    container: Colors.surface_container
                    content: Colors.on_surface
                    selectedContainer: Colors.secondary_container
                    selectedContent: Colors.on_secondary_container
                }
            }
        }
    }
}
