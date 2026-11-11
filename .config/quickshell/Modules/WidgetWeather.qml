import QtQuick
import QtQuick.Shapes
import qs
import qs.Components
import qs.Services

// Weather card face. Front: where the forecast is for (a location pill: my_location for a Wi-Fi/IP fix, keep for a
// pinned place), the temperature in display type beside the condition's shape (WeatherGlyph), the condition with
// feels-like and today's high and low, a connected group of UV, air quality, rain and sun pills (UV and AQI take
// their colour role from the band; the sun pill carries a small arc with the sun's place in the day), and the next
// twelve hours as a strip. Tap turns the card over (a spring turn, as WidgetWord) to the highs-and-lows graph for
// the week behind and ahead, and the next seven days as a strip. Everything redraws only when the data changes.
Item {
    id: root

    property bool flipped: false

    readonly property bool ready: Weather.ready
    readonly property var now: Weather.now
    readonly property var today: Weather.today
    readonly property int pad: 24

    function flip() {
        if (ready)
            flipped = !flipped;
    }
    onReadyChanged: if (!ready) flipped = false

    // 0 = front, 1 = back; overshoots a little on the spring
    SpringValue {
        id: turn
        target: root.flipped ? 1 : 0
        stiffness: 380
        ratio: 0.8
        epsilon: 0.002
    }
    readonly property real angle: turn.value * 180
    readonly property bool backUp: Math.cos(angle * Math.PI / 180) < 0

    // ---- derived rows ----
    function two(n) { return (n < 10 ? "0" : "") + n; }
    function shiftKey(key, days) {
        const d = new Date(key + "T00:00:00Z");
        d.setUTCDate(d.getUTCDate() + days);
        return d.toISOString().slice(0, 10);
    }
    function dayName(key, fmt) {
        const js = new Date(key + "T00:00:00Z").getUTCDay();
        return Qt.locale().dayName(js === 0 ? 7 : js, fmt);
    }
    // the hour we are in and the eleven after it
    readonly property var hours: Weather.nextHours.slice(0, 12).map((h, i) => {
        const c = Weather.condition(h.code, h.isDay);
        return { label: i === 0 ? "Now" : two(h.h), icon: c.icon, value: Weather.temp(h.temp), sub: h.pop >= 20 ? h.pop + "%" : "" };
    })
    // the wettest of the next twelve hours
    readonly property int popNext: Weather.nextHours.slice(0, 12).reduce((m, h) => Math.max(m, h.pop || 0), 0)
    readonly property var days: Weather.daily.filter(d => d.date >= Weather.todayKey).slice(0, 7).map((d, i) => {
        const c = Weather.condition(d.code, true);
        return { label: i === 0 ? "Today" : dayName(d.date, Locale.ShortFormat), icon: c.icon, value: Weather.temp(d.max), sub: Weather.temp(d.min) };
    })
    // a week back (the forecast's past days, else the log) and a week ahead
    readonly property var graphPoints: {
        const out = [];
        for (let k = -7; k <= 7; k++) {
            const key = shiftKey(Weather.todayKey, k);
            const d = Weather.dayFor(key) || Weather.log[key];
            if (!d || d.max === null || d.max === undefined || d.min === null || d.min === undefined)
                continue;
            out.push({ max: d.max, min: d.min, label: dayName(key, Locale.NarrowFormat), k: k });
        }
        return out;
    }
    readonly property int graphNow: graphPoints.findIndex(p => p.k === 0)

    // the next sunrise or sunset, for the sun pill
    readonly property string sunLabel: {
        if (!today)
            return "";
        const t = Weather.nowMs / 1000;
        if (t < today.sunrise)
            return today.sunriseLabel;
        if (t <= today.sunset)
            return today.sunsetLabel;
        const next = Weather.dayFor(shiftKey(Weather.todayKey, 1));
        return next ? next.sunriseLabel : today.sunriseLabel;
    }
    readonly property string placeLabel: {
        if (Weather.status === "locating" && !Weather.placeName)
            return "Finding you…";
        const name = Weather.placeName || "Weather";
        if (Weather.status === "offline")
            return name + " · offline";
        if (Weather.status === "stale")
            return name + " · " + Weather.ageMin + " min ago";
        return name;
    }
    function shortBand(b) {
        return b.label === "Unhealthy for some" ? "Sensitive" : b.label === "Very unhealthy" ? "Very bad" : b.label;
    }

    // ---- front ----
    Item {
        id: front
        anchors.fill: parent
        visible: !root.backUp
        transform: Rotation {
            origin.x: front.width / 2
            origin.y: front.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: root.angle
        }

        // where this is for (kept out of the top-right corner, where the card's grip shows)
        Rectangle {
            id: placePill
            anchors { left: parent.left; top: parent.top; leftMargin: root.pad; topMargin: 20 }
            height: 32
            width: 12 + placeRow.implicitWidth + 14
            Behavior on width { Spring { speed: "fast" } }
            radius: Motion.shapeFull
            color: Qt.alpha(Colors.on_surface, 0.08)
            clip: true

            Row {
                id: placeRow
                anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 6
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    size: 16
                    name: Weather.sourceIcon
                    color: Colors.on_surface_variant
                }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelMedium"
                    emphasized: true
                    color: Colors.on_surface
                    value: root.placeLabel
                }
            }
        }

        // hero: the shape, the temperature, the words
        WeatherGlyph {
            id: glyph
            anchors { left: parent.left; top: parent.top; leftMargin: root.pad; topMargin: 60 }
            size: 84
            code: root.ready ? root.now.code : -1
            isDay: root.ready ? root.now.isDay : true
            color: root.ready ? Colors.primary : Colors.surface_container_highest
            iconColor: root.ready ? Colors.on_primary : Colors.on_surface_variant
        }
        RollingDigits {
            id: tempText
            anchors { left: glyph.right; leftMargin: 14; verticalCenter: glyph.verticalCenter }
            role: "displayLarge"
            emphasized: true
            color: Colors.on_surface
            text: root.ready ? Weather.temp(root.now.temp) : ""
            opacity: root.ready ? 1 : 0
            Behavior on opacity { Fade {} }
        }
        Column {
            anchors { left: tempText.right; leftMargin: 14; right: parent.right; rightMargin: root.pad; verticalCenter: glyph.verticalCenter }
            spacing: 0
            opacity: root.ready ? 1 : 0
            Behavior on opacity { Fade {} }

            SwapText {
                width: parent.width
                role: "titleMedium"
                emphasized: true
                elide: Text.ElideRight
                color: Colors.on_surface
                value: root.ready ? Weather.nowCondition.label : ""
            }
            SwapText {
                width: parent.width
                role: "bodyMedium"
                elide: Text.ElideRight
                color: Colors.on_surface_variant
                value: root.ready ? "Feels like " + Weather.temp(root.now.feels) : ""
            }
            SwapText {
                width: parent.width
                role: "bodyMedium"
                elide: Text.ElideRight
                color: Colors.on_surface_variant
                value: root.today ? "H " + Weather.temp(root.today.max) + "   L " + Weather.temp(root.today.min) : ""
            }
        }
        // no forecast yet
        StyledText {
            anchors { left: glyph.right; leftMargin: 14; right: parent.right; rightMargin: root.pad; verticalCenter: glyph.verticalCenter }
            role: "titleMedium"
            wrapMode: Text.Wrap
            color: Colors.on_surface_variant
            opacity: root.ready ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            text: Weather.busy ? "Finding the weather…" : Weather.error !== "" ? "No forecast: " + Weather.error : "No forecast yet."
        }

        // UV · air · rain · sun, one connected group
        Row {
            anchors { left: parent.left; top: parent.top; leftMargin: root.pad; topMargin: 156 }
            spacing: 2
            opacity: root.ready ? 1 : 0
            Behavior on opacity { Fade {} }

            Seg {
                first: true
                icon: "wb_sunny"
                text: Weather.uvBand ? "UV " + Math.round(Weather.uvBand.value) + (Weather.uvBand.tone === "calm" ? "" : " " + root.shortBand(Weather.uvBand)) : "UV –"
                tone: Weather.uvBand ? Weather.uvBand.tone : "calm"
            }
            Seg {
                icon: "air"
                text: Weather.aqiBand ? "AQI " + Math.round(Weather.aqiBand.value) + (Weather.aqiBand.tone === "calm" ? "" : " " + root.shortBand(Weather.aqiBand)) : "AQI –"
                tone: Weather.aqiBand ? Weather.aqiBand.tone : "calm"
            }
            Seg {
                readonly property bool soon: Weather.rainIn !== null
                icon: soon ? "umbrella" : "water_drop"
                text: soon ? (Weather.rainIn < 5 ? "Rain now" : "Rain in " + Weather.rainIn + " min") : root.popNext + "%"
                tone: soon ? "warn" : "calm"
            }
            Seg {
                last: true
                icon: "wb_twilight"
                text: root.sunLabel
                sunProgress: Weather.sunProgress
            }
        }

        HourlyStrip {
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.pad; topMargin: 196 }
            height: 76
            items: root.hours
            selected: 0
            opacity: root.ready ? 1 : 0
            Behavior on opacity { Fade {} }
        }
    }

    // ---- back ----
    Item {
        id: back
        anchors.fill: parent
        visible: root.backUp
        transform: Rotation {
            origin.x: back.width / 2
            origin.y: back.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: root.angle - 180
        }

        Column {
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: root.pad; rightMargin: 60; topMargin: 20 }
            spacing: 0
            StyledText {
                width: parent.width
                role: "titleMedium"
                emphasized: true
                elide: Text.ElideRight
                text: "Highs and lows"
            }
            StyledText {
                width: parent.width
                role: "bodyMedium"
                elide: Text.ElideRight
                color: Colors.on_surface_variant
                text: "The week behind and the week ahead"
            }
        }
        TempGraph {
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.pad; topMargin: 68 }
            height: 116
            points: root.graphPoints
            nowIndex: root.graphNow
        }
        HourlyStrip {
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.pad; topMargin: 196 }
            height: 76
            items: root.days
            selected: 0
            iconSize: 20
        }
    }

    // one pill of the connected group: an icon, words, and for the sun pill a small arc with the day's progress
    component Seg: Rectangle {
        id: seg

        property string icon
        property string text
        // calm | warn | alert (the band's tone; the colour role follows it)
        property string tone: "calm"
        property bool first: false
        property bool last: false
        // -2 = no arc; -1 = night (arc shown, no dot); 0..1 = the sun's place in the day
        property real sunProgress: -2

        readonly property color fg: tone === "alert" ? Colors.on_error_container : tone === "warn" ? Colors.on_tertiary_container : Colors.on_surface_variant
        readonly property real outer: height / 2

        height: 32
        width: 12 + row.implicitWidth + 12
        Behavior on width { Spring { speed: "fast" } }
        color: tone === "alert" ? Colors.error_container : tone === "warn" ? Colors.tertiary_container : Colors.surface_container_highest
        Behavior on color { ColorFade {} }
        topLeftRadius: first ? outer : Motion.shapeSmall
        bottomLeftRadius: first ? outer : Motion.shapeSmall
        topRightRadius: last ? outer : Motion.shapeSmall
        bottomRightRadius: last ? outer : Motion.shapeSmall
        clip: true

        Row {
            id: row
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 6

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                size: 16
                name: seg.icon
                color: seg.fg
            }
            // the sun's arc: dawn at the left end, dusk at the right, the dot where the sun is now
            Item {
                visible: seg.sunProgress > -2
                anchors.verticalCenter: parent.verticalCenter
                width: 24
                height: 14
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Qt.alpha(seg.fg, 0.45)
                        strokeWidth: 2
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: 12
                            centerY: 12
                            radiusX: 9
                            radiusY: 9
                            startAngle: 180
                            sweepAngle: 180
                        }
                    }
                }
                Rectangle {
                    readonly property real a: (180 + 180 * Math.max(0, Math.min(1, seg.sunProgress))) * Math.PI / 180
                    visible: seg.sunProgress >= 0
                    width: 6
                    height: 6
                    radius: 3
                    color: seg.fg
                    x: 12 + 9 * Math.cos(a) - width / 2
                    y: 12 + 9 * Math.sin(a) - height / 2
                }
            }
            SwapText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelMedium"
                emphasized: true
                color: seg.fg
                value: seg.text
            }
        }
    }
}
