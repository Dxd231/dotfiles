import QtQuick
import QtQuick.Shapes
import qs
import qs.Components
import qs.Services

// Android 16 Pixel Weather Widget — dark tonal M3E surfaces + authentic Google Weather v4 SVGs:
// Full face (front): two stacked floating dark M3E pill modules (no outer box):
//   1) Top oversized Hero Pill (448×204, shapeExtraExtraLarge 48 px) in dark surface_container,
//      with a giant 76 px Google Sans Flex temperature, crisp condition + H/L, top-left location/fold pill,
//      quiet inline telemetry, and an overlapping dark tonal circle stage holding a 96 px Android Weather v4 SVG.
//   2) Bottom docked Forecast Pill (448×96, shapeExtraLargeIncreased 32 px) carrying the 6-hour HourlyStrip
//      with real Android Weather v4 SVGs.
// Tap outside the location pill to 3D-flip to the 14-day TempGraph + 7-day forecast pill stack.
// Simple face: dark overlapping double-circle Android weather widget — large dark circle with giant 72 px
// temperature + H/L tucked inside, interlocked with a raised dark circle carrying the 72 px Android Weather v4 SVG.
Item {
    id: root

    property bool flipped: false
    property bool simple: false

    readonly property bool ready: Weather.ready
    readonly property var now: Weather.now
    readonly property var today: Weather.today
    readonly property int pad: 24
    readonly property real fullWidth: 448
    readonly property real fullHeight: 312

    // Dark tonal M3E palette (strictly paired roles, never blinding light containers on dark desktops)
    readonly property color heroBg: Colors.surface_container
    readonly property color heroFg: Colors.on_surface
    readonly property color heroFgSub: Colors.on_surface_variant
    readonly property color accentBg: Colors.secondary_container
    readonly property color accentFg: Colors.on_secondary_container
    readonly property color iconCircleBg: Colors.surface_container_highest

    // the host flips `simple`
    signal toggleFace()

    function flip() {
        if (ready)
            flipped = !flipped;
    }
    onReadyChanged: if (!ready) flipped = false
    onSimpleChanged: if (simple) flipped = false

    function tapAt(x, y) {
        if (simple) {
            toggleFace();
            return;
        }
        if (!backUp) {
            const p = placePill.mapToItem(root, 0, 0);
            if (x >= p.x && x <= p.x + placePill.width && y >= p.y && y <= p.y + placePill.height) {
                toggleFace();
                return;
            }
        }
        flip();
    }

    // 0 = full, 1 = simple
    SpringValue {
        id: faceMix
        target: root.simple ? 1 : 0
        stiffness: 380
        ratio: 0.85
        epsilon: 0.002
    }
    readonly property real mix: faceMix.value
    readonly property real contentWidth: fullWidth + (simpleFace.implicitWidth - fullWidth) * mix
    readonly property real contentHeight: fullHeight + (simpleFace.implicitHeight - fullHeight) * mix

    // 0 = front, 1 = back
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
    readonly property var hours: Weather.nextHours.slice(0, 6).map((h, i) => {
        const c = Weather.condition(h.code, h.isDay);
        return { label: i === 0 ? "Now" : two(h.h) + ":00", icon: c.icon, svg: c.svg, tint: Weather.tintOf(c), value: Weather.temp(h.temp), sub: h.pop >= 20 ? h.pop + "%" : "" };
    })
    readonly property int popNext: Weather.nextHours.slice(0, 12).reduce((m, h) => Math.max(m, h.pop || 0), 0)
    readonly property var days: Weather.daily.filter(d => d.date >= Weather.todayKey).slice(0, 7).map((d, i) => {
        const c = Weather.condition(d.code, true);
        return { label: i === 0 ? "Today" : dayName(d.date, Locale.ShortFormat), icon: c.icon, svg: c.svg, tint: Weather.tintOf(c), value: Weather.temp(d.max), sub: Weather.temp(d.min) };
    })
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

    readonly property string sunLabel: {
        if (!today)
            return "–";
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
            return name + " · " + Weather.ageMin + "m";
        return name;
    }

    readonly property var telemetryItems: {
        const soon = Weather.rainIn !== null;
        return [
            {
                icon: "wb_sunny",
                text: Weather.uvBand ? "UV " + Math.round(Weather.uvBand.value) : "UV –",
                tone: Weather.uvBand ? Weather.uvBand.tone : "calm"
            },
            {
                icon: "air",
                text: Weather.aqiBand ? "AQI " + Math.round(Weather.aqiBand.value) : "AQI –",
                tone: Weather.aqiBand ? Weather.aqiBand.tone : "calm"
            },
            {
                icon: soon ? "umbrella" : "water_drop",
                text: soon ? (Weather.rainIn < 5 ? "Rain now" : "Rain " + Weather.rainIn + "m") : root.popNext + "%",
                tone: soon ? "warn" : "calm"
            }
        ];
    }

    // ---- FULL UNPLATED PILL STACK ----
    Item {
        id: full
        width: root.fullWidth
        height: root.fullHeight
        visible: root.mix < 0.99
        opacity: 1 - Math.min(1, root.mix * 1.6)
        scale: 1 - 0.18 * root.mix
        transformOrigin: Item.TopLeft

        // ---- FRONT: Two stacked floating dark M3E pills (Hero Pill + Forecast Dock Pill) ----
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

            // 1) TOP HERO PILL (448×204, 48 px corners, dark tonal surface + raised weather circle)
            Elevation {
                anchors.fill: heroPill
                level: 2
                radius: heroPill.radius
            }

            Rectangle {
                id: heroPill
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 204
                radius: Motion.shapeExtraExtraLarge
                color: root.heroBg
                Behavior on color { ColorFade {} }
                clip: true

                // Raised dark tonal circle stage holding the authentic Android Weather v4 SVG
                Rectangle {
                    id: glyphStage
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: 22 }
                    width: 142
                    height: 142
                    radius: width / 2
                    color: root.iconCircleBg
                    Behavior on color { ColorFade {} }

                    SpringValue {
                        id: glyphZoom
                        target: glyphHover.hovered ? 1.08 : 1.0
                        stiffness: 500
                        ratio: 0.66
                    }
                    SpringValue {
                        id: glyphTilt
                        target: glyphHover.hovered ? 8 : 0
                        stiffness: 420
                        ratio: 0.72
                    }

                    WeatherIcon {
                        anchors.centerIn: parent
                        size: 94
                        scale: glyphZoom.value
                        rotation: glyphTilt.value
                        name: root.ready ? Weather.nowCondition.svg : "cloudy"
                    }

                    HoverHandler { id: glyphHover }
                }

                // Location + fold pill (top-left, clear of right grip)
                SpringValue {
                    id: placePillW
                    target: Math.min(heroPill.width - root.pad - 178, 12 + placeRow.implicitWidth + 12)
                    stiffness: 800
                    ratio: 0.6
                }
                Rectangle {
                    id: placePill
                    readonly property color pillBg: Weather.status === "offline"
                        ? Colors.error_container
                        : Weather.status === "stale" ? Colors.primary_container : Colors.surface_container_high
                    readonly property color pillFg: Weather.status === "offline"
                        ? Colors.on_error_container
                        : Weather.status === "stale" ? Colors.on_primary_container : Colors.on_surface

                    anchors { left: parent.left; top: parent.top; leftMargin: root.pad; topMargin: 16 }
                    height: 30
                    width: placePillW.value
                    radius: Motion.shapeFull
                    color: pillBg
                    Behavior on color { ColorFade {} }
                    clip: true

                    SpringValue {
                        id: placeScale
                        target: placeHover.hovered ? 1.04 : 1.0
                        stiffness: 520
                        ratio: 0.72
                    }
                    scale: placeScale.value
                    HoverHandler { id: placeHover }

                    Tooltip {
                        text: "Collapse to double circle"
                        hovered: placeHover.hovered
                    }

                    Row {
                        id: placeRow
                        anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 14
                            name: Weather.sourceIcon
                            color: Weather.status === "ok" ? Colors.primary : placePill.pillFg
                        }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            emphasized: true
                            color: placePill.pillFg
                            value: root.placeLabel
                        }
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 14
                            name: "collapse_content"
                            color: Qt.alpha(placePill.pillFg, 0.72)
                        }
                    }
                }

                // Left Giant Temperature + Condition + H/L
                Column {
                    anchors {
                        left: parent.left
                        right: glyphStage.left
                        top: placePill.bottom
                        leftMargin: root.pad
                        rightMargin: 14
                        topMargin: -2
                    }
                    spacing: -2
                    opacity: root.ready ? 1 : 0
                    Behavior on opacity { Fade {} }

                    RollingDigits {
                        role: "displayLarge"
                        pixelSize: 74
                        emphasized: true
                        preset: "hero"
                        color: root.heroFg
                        text: root.ready ? Weather.temp(root.now.temp) : ""
                    }

                    Row {
                        spacing: 8

                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleMedium"
                            emphasized: true
                            preset: "editorial"
                            color: root.heroFg
                            value: root.ready ? Weather.nowCondition.label : ""
                        }
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            visible: root.today !== null
                            Icon { anchors.verticalCenter: parent.verticalCenter; size: 14; name: "arrow_upward"; color: Colors.primary }
                            SwapText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: true
                                preset: "badge"
                                color: root.heroFg
                                value: root.today ? Weather.temp(root.today.max) : ""
                            }
                            Item { width: 3; height: 1 }
                            Icon { anchors.verticalCenter: parent.verticalCenter; size: 14; name: "arrow_downward"; color: root.heroFgSub }
                            SwapText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: true
                                preset: "badge"
                                color: root.heroFgSub
                                value: root.today ? Weather.temp(root.today.min) : ""
                            }
                        }
                    }
                }

                // Empty / locating state
                StyledText {
                    anchors { left: parent.left; top: placePill.bottom; leftMargin: root.pad; topMargin: 22; right: glyphStage.left; rightMargin: 12 }
                    role: "titleMedium"
                    wrapMode: Text.Wrap
                    color: root.heroFgSub
                    opacity: root.ready ? 0 : 1
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }
                    text: Weather.busy ? "Finding the weather…" : Weather.error !== "" ? "No forecast: " + Weather.error : "No forecast yet."
                }

                // Quiet telemetry strip tucked at bottom-left of hero pill
                Row {
                    anchors {
                        left: parent.left
                        bottom: parent.bottom
                        leftMargin: root.pad
                        bottomMargin: 16
                    }
                    spacing: 12
                    opacity: root.ready ? 1 : 0
                    Behavior on opacity { Fade {} }

                    Repeater {
                        model: 3
                        delegate: Rectangle {
                            id: chip
                            required property int index
                            readonly property var item: root.telemetryItems[index]
                            readonly property bool alert: item.tone === "alert"
                            readonly property bool warn: item.tone === "warn"
                            readonly property bool pill: alert || warn

                            height: 22
                            width: pill ? (8 + chipRow.implicitWidth + 8) : chipRow.implicitWidth
                            radius: Motion.shapeFull
                            color: alert ? Colors.error_container : warn ? Colors.primary_container : "transparent"
                            Behavior on color { ColorFade {} }

                            Row {
                                id: chipRow
                                anchors.centerIn: parent
                                spacing: 4
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    size: 14
                                    name: chip.item.icon
                                    color: chip.alert ? Colors.on_error_container
                                        : chip.warn ? Colors.on_primary_container
                                        : Colors.primary
                                }
                                SwapText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    emphasized: chip.pill
                                    color: chip.alert ? Colors.on_error_container
                                        : chip.warn ? Colors.on_primary_container
                                        : root.heroFgSub
                                    value: chip.item.text
                                }
                            }
                        }
                    }

                    // Mini daylight arc + sunrise/sunset time
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22
                            height: 13
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: Qt.alpha(root.heroFgSub, 0.45)
                                    strokeWidth: 2
                                    fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap
                                    PathAngleArc {
                                        centerX: 11; centerY: 11
                                        radiusX: 8; radiusY: 8
                                        startAngle: 180; sweepAngle: 180
                                    }
                                }
                            }
                            Rectangle {
                                readonly property real a: (180 + 180 * Math.max(0, Math.min(1, Weather.sunProgress))) * Math.PI / 180
                                visible: Weather.sunProgress >= 0
                                width: 5; height: 5
                                radius: Motion.shapeFull
                                color: Colors.primary
                                x: 11 + 8 * Math.cos(a) - width / 2
                                y: 11 + 8 * Math.sin(a) - height / 2
                            }
                        }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            color: root.heroFgSub
                            value: root.sunLabel
                        }
                    }
                }
            }

            // 2) BOTTOM DOCKED FORECAST PILL (dark tonal M3E module below hero pill)
            Elevation {
                anchors.fill: forecastPill
                level: 2
                radius: forecastPill.radius
            }

            Rectangle {
                id: forecastPill
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 96
                radius: Motion.shapeExtraLargeIncreased
                color: Colors.surface_container
                Behavior on color { ColorFade {} }

                HourlyStrip {
                    id: hourlyDock
                    anchors {
                        fill: parent
                        leftMargin: 10; rightMargin: 10
                        topMargin: 10; bottomMargin: 10
                    }
                    items: root.hours
                    selected: 0
                    iconSize: 22
                    outerRadius: Motion.shapeLargeIncreased
                    container: Colors.surface_container_high
                    content: Colors.on_surface
                    selectedContainer: root.accentBg
                    selectedContent: root.accentFg
                    opacity: root.ready ? 1 : 0
                    Behavior on opacity { Fade {} }
                }
            }
        }

        // ---- BACK: Matching Dark Two-Pill Stack (14-Day Trend Pill + 7-Day Dock Pill) ----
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

            // 1) TOP TREND PILL (448×204, 48 px corners, dark surface_container)
            Elevation {
                anchors.fill: trendPill
                level: 2
                radius: trendPill.radius
            }

            Rectangle {
                id: trendPill
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 204
                radius: Motion.shapeExtraExtraLarge
                color: Colors.surface_container
                clip: true

                Row {
                    anchors { left: parent.left; top: parent.top; leftMargin: root.pad; topMargin: 14 }
                    spacing: 8

                    Rectangle {
                        height: 28
                        width: 12 + trendRow.implicitWidth + 12
                        radius: Motion.shapeFull
                        color: Colors.primary_container
                        clip: true

                        Row {
                            id: trendRow
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            spacing: 6
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 14
                                name: "trending_up"
                                color: Colors.on_primary_container
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                emphasized: true
                                preset: "badge"
                                color: Colors.on_primary_container
                                text: "14-day trend"
                            }
                        }
                    }

                    Rectangle {
                        visible: root.today !== null
                        height: 28
                        width: 12 + rangeRow.implicitWidth + 12
                        radius: Motion.shapeFull
                        color: Colors.secondary_container
                        clip: true

                        Row {
                            id: rangeRow
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            spacing: 4
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                emphasized: true
                                preset: "badge"
                                color: Colors.on_secondary_container
                                text: root.today ? Weather.temp(root.today.max) + " / " + Weather.temp(root.today.min) : ""
                            }
                        }
                    }
                }

                // TempGraph well (nested shapeExtraLarge 28 px inside 48 px pill)
                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; leftMargin: root.pad; rightMargin: root.pad; topMargin: 48; bottomMargin: 14 }
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container_low

                    TempGraph {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12; topMargin: 4; bottomMargin: 4 }
                        points: root.graphPoints
                        nowIndex: root.graphNow
                    }
                }
            }

            // 2) BOTTOM 7-DAY FORECAST PILL (dark tonal M3E module below trend pill)
            Elevation {
                anchors.fill: daysPill
                level: 2
                radius: daysPill.radius
            }

            Rectangle {
                id: daysPill
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 96
                radius: Motion.shapeExtraLargeIncreased
                color: Colors.surface_container
                Behavior on color { ColorFade {} }

                HourlyStrip {
                    anchors {
                        fill: parent
                        leftMargin: 10; rightMargin: 10
                        topMargin: 10; bottomMargin: 10
                    }
                    items: root.days
                    selected: 0
                    outerRadius: Motion.shapeLargeIncreased
                    container: Colors.surface_container_high
                    content: Colors.on_surface
                    selectedContainer: root.accentBg
                    selectedContent: root.accentFg
                    iconSize: 20
                }
            }
        }
    }

    // ---- SIMPLE FACE: Dark Overlapping Double-Circle Android Weather Widget ----
    Item {
        id: simpleFace

        readonly property real mainSize: 176
        readonly property real badgeSize: 120
        readonly property real badgeX: 142
        readonly property real badgeY: 0
        readonly property real mainY: 16
        readonly property var cond: Weather.condition(root.ready ? root.now.code : -1, root.ready ? root.now.isDay : true)

        implicitWidth: badgeX + badgeSize
        implicitHeight: mainY + mainSize
        width: implicitWidth
        height: implicitHeight
        visible: root.mix > 0.01
        opacity: Math.max(0, Math.min(1, root.mix * 1.6 - 0.3))
        scale: (0.85 + 0.15 * root.mix) * simpleLift.value
        transformOrigin: Item.TopLeft

        SpringValue {
            id: simpleLift
            target: simpleHover.hovered ? 1.04 : 1.0
            stiffness: 520
            ratio: 0.72
        }
        SpringValue {
            id: simpleIconTilt
            target: simpleHover.hovered ? 8 : 0
            stiffness: 420
            ratio: 0.72
        }
        SpringValue {
            id: simpleIconZoom
            target: simpleHover.hovered ? 1.08 : 1.0
            stiffness: 500
            ratio: 0.66
        }
        HoverHandler { id: simpleHover }

        // Back-left shadow for main dark temperature circle
        Elevation {
            anchors.fill: tempCircle
            level: simpleHover.hovered ? 3 : 2
            radius: tempCircle.radius
            z: 0
        }

        // Back-right shadow for overlapping icon circle
        Elevation {
            anchors.fill: iconCircle
            level: simpleHover.hovered ? 3 : 2
            radius: iconCircle.radius
            z: 0
        }

        // Circle 1 (Primary, front-left): Deep dark tonal circle with giant Android temperature + H/L tucked inside
        Rectangle {
            id: tempCircle
            x: 0
            y: simpleFace.mainY
            width: simpleFace.mainSize
            height: simpleFace.mainSize
            radius: width / 2
            color: root.heroBg
            Behavior on color { ColorFade {} }
            z: 2

            Column {
                anchors { centerIn: parent; verticalCenterOffset: 2 }
                spacing: 0

                RollingDigits {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "displayLarge"
                    pixelSize: 70
                    emphasized: true
                    preset: "hero"
                    color: root.heroFg
                    text: root.ready ? Weather.temp(root.now.temp) : "–"
                }

                // Compact H/L tucked cleanly beneath the giant temperature
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 2
                    visible: root.today !== null

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 13
                        name: "arrow_upward"
                        color: Colors.primary
                    }
                    SwapText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        color: root.heroFg
                        value: root.today ? Weather.temp(root.today.max) : ""
                    }
                    Item { width: 6; height: 1 }
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 13
                        name: "arrow_downward"
                        color: root.heroFgSub
                    }
                    SwapText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        color: root.heroFgSub
                        value: root.today ? Weather.temp(root.today.min) : ""
                    }
                }
            }
        }

        // Circle 2 (Secondary, interlocked top-right): Raised dark tonal circle carrying the real Android Weather v4 SVG
        Rectangle {
            id: iconCircle
            x: simpleFace.badgeX
            y: simpleFace.badgeY
            width: simpleFace.badgeSize
            height: simpleFace.badgeSize
            radius: width / 2
            color: root.iconCircleBg
            Behavior on color { ColorFade {} }
            z: 1

            WeatherIcon {
                anchors {
                    centerIn: parent
                    horizontalCenterOffset: 8
                    verticalCenterOffset: -3
                }
                size: 68
                scale: simpleIconZoom.value
                rotation: simpleIconTilt.value
                name: simpleFace.cond.svg
            }
        }
    }
}
