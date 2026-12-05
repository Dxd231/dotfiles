import QtQuick
import QtQuick.Shapes
import qs
import qs.Components
import qs.Services

// Android 16 Pixel Weather Widget — color-blocked M3E card + authentic Google Weather v4 SVGs:
// Full face (front): unified Android 16 weather card (448×312, shapeExtraLargeIncreased 32 px) in
//   secondary_container: top-left morphing collapse icon stage, giant Google Sans Flex temperature + H/L,
//   top-right location & condition over a 4-hour open forecast strip, a nested surface_container pill well
//   (shapeLargeIncreased 20 px) with the next 2 days, and a quiet live telemetry footer (UV/AQI/Rain/Sun).
// Full face (back): matching unified card in primary_container with the 14-day TempGraph on top, a nested
//   surface_container 7-day forecast well below, and a quiet location/source footer.
// Tap the top-left weather icon stage to collapse to the pebble; tap anywhere else to 3D-flip.
// Simple face: Android 16 Material 3 Expressive reimagining of the iconic Android slanted pebble /
// overlapping-circles weather widget — a -38° organic tonal pebble uniting two interlocked circles:
// a lower-left surface_container circle (morphing to the live weather's M3E MaterialShape on hover)
// carrying the Android Weather v4 SVG, overlapped by an upper-right primary_container circle holding
// the giant Google Sans Flex temperature and compact H/L.
Item {
    id: root

    property bool flipped: false
    property bool simple: false

    readonly property bool ready: Weather.ready
    readonly property var now: Weather.now
    readonly property var today: Weather.today
    readonly property int pad: 22
    readonly property real fullWidth: 448
    readonly property real fullHeight: 312

    // Color-blocked Android 16 M3E palette (strictly paired roles)
    readonly property color frontBg: Colors.secondary_container
    readonly property color frontFg: Colors.on_secondary_container
    readonly property color frontFgSub: Qt.alpha(Colors.on_secondary_container, 0.74)
    readonly property color backBg: Colors.primary_container
    readonly property color backFg: Colors.on_primary_container
    readonly property color backFgSub: Qt.alpha(Colors.on_primary_container, 0.74)
    readonly property color wellBg: Colors.surface_container
    readonly property color wellFg: Colors.on_surface
    readonly property color wellFgSub: Colors.on_surface_variant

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
            const p = collapseStage.mapToItem(root, 0, 0);
            if (x >= p.x && x <= p.x + collapseStage.width && y >= p.y && y <= p.y + collapseStage.height) {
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
    readonly property var hours: Weather.nextHours.slice(0, 4).map((h, i) => {
        const c = Weather.condition(h.code, h.isDay);
        return { label: i === 0 ? "Now" : two(h.h) + ":00", icon: c.icon, svg: c.svg, tint: Weather.tintOf(c), value: Weather.temp(h.temp), sub: h.pop >= 20 ? h.pop + "%" : "" };
    })
    readonly property int popNext: Weather.nextHours.slice(0, 12).reduce((m, h) => Math.max(m, h.pop || 0), 0)
    readonly property var upcomingDays: Weather.daily.filter(d => d.date > Weather.todayKey).slice(0, 2).map(d => {
        const c = Weather.condition(d.code, true);
        return { label: dayName(d.date, Locale.LongFormat), svg: c.svg, high: Weather.temp(d.max), low: Weather.temp(d.min) };
    })
    readonly property var days: Weather.daily.filter(d => d.date >= Weather.todayKey).slice(0, 7).map((d, i) => {
        const c = Weather.condition(d.code, true);
        return { label: i === 0 ? "Now" : dayName(d.date, Locale.ShortFormat), icon: c.icon, svg: c.svg, tint: Weather.tintOf(c), value: Weather.temp(d.max), sub: Weather.temp(d.min) };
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

    // ---- FULL UNIFIED ANDROID 16 CARD (3D FLIP FRONT / BACK) ----
    Item {
        id: full
        width: root.fullWidth
        height: root.fullHeight
        visible: root.mix < 0.99
        opacity: 1 - Math.min(1, root.mix * 1.6)
        scale: 1 - 0.18 * root.mix
        transformOrigin: Item.TopLeft

        // ---- FRONT: Unified Android 16 Weather Card (secondary_container + surface_container well) ----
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

            Elevation {
                anchors.fill: frontCard
                level: 2
                radius: frontCard.radius
            }

            Rectangle {
                id: frontCard
                anchors.fill: parent
                radius: Motion.shapeExtraLargeIncreased
                color: root.frontBg
                Behavior on color { ColorFade {} }
                clip: true

                // Top-left interactive collapse weather icon stage (tap to collapse to pebble)
                Item {
                    id: collapseStage
                    anchors { left: parent.left; top: parent.top; leftMargin: root.pad; topMargin: 16 }
                    width: 46
                    height: 46

                    SpringValue {
                        id: collapseScale
                        target: collapseHover.hovered ? 1.08 : 1.0
                        stiffness: 500
                        ratio: 0.68
                    }
                    SpringValue {
                        id: collapseTilt
                        target: collapseHover.hovered ? 8 : 0
                        stiffness: 420
                        ratio: 0.72
                    }

                    MaterialShape {
                        anchors.fill: parent
                        shape: collapseHover.hovered ? simpleFace.hoverShape : "circle"
                        color: root.wellBg
                        scale: collapseScale.value
                    }

                    WeatherIcon {
                        anchors.centerIn: parent
                        size: 30
                        scale: collapseScale.value
                        rotation: collapseTilt.value
                        name: root.ready ? Weather.nowCondition.svg : "cloudy"
                    }

                    HoverHandler { id: collapseHover }

                    Tooltip {
                        text: "Compact pebble"
                        hovered: collapseHover.hovered
                    }
                }

                // Left Giant Temperature + H/L (directly below weather icon, matching Android 16 card)
                Column {
                    anchors {
                        left: parent.left
                        top: collapseStage.bottom
                        leftMargin: root.pad
                        topMargin: 4
                    }
                    spacing: 0
                    opacity: root.ready ? 1 : 0
                    Behavior on opacity { Fade {} }

                    RollingDigits {
                        role: "displayLarge"
                        pixelSize: 56
                        emphasized: true
                        preset: "hero"
                        color: root.frontFg
                        text: root.ready ? Weather.temp(root.now.temp) : ""
                    }

                    Row {
                        spacing: 8
                        visible: root.today !== null

                        SwapText {
                            role: "titleSmall"
                            emphasized: true
                            preset: "badge"
                            color: root.frontFg
                            value: root.today ? Weather.temp(root.today.max) : ""
                        }
                        SwapText {
                            role: "titleSmall"
                            preset: "badge"
                            color: root.frontFgSub
                            value: root.today ? Weather.temp(root.today.min) : ""
                        }
                    }
                }

                // Top-right City + Condition (right-aligned, matching Android 16 card)
                Column {
                    id: headerRight
                    anchors {
                        right: parent.right
                        top: parent.top
                        rightMargin: root.pad
                        topMargin: 16
                    }
                    spacing: 0

                    Rectangle {
                        anchors.right: parent.right
                        readonly property bool alertPill: Weather.status === "offline" || Weather.status === "stale"
                        height: alertPill ? 22 : placeLabelText.implicitHeight
                        width: alertPill ? (8 + placeLabelText.implicitWidth + 8) : placeLabelText.implicitWidth
                        radius: Motion.shapeFull
                        color: Weather.status === "offline"
                            ? Colors.error_container
                            : Weather.status === "stale" ? Colors.primary_container : "transparent"
                        Behavior on color { ColorFade {} }

                        SwapText {
                            id: placeLabelText
                            anchors.centerIn: parent
                            role: "labelLarge"
                            emphasized: parent.alertPill
                            color: Weather.status === "offline"
                                ? Colors.on_error_container
                                : Weather.status === "stale" ? Colors.on_primary_container : root.frontFgSub
                            value: root.placeLabel
                        }
                    }

                    SwapText {
                        anchors.right: parent.right
                        role: "titleMedium"
                        emphasized: true
                        preset: "editorial"
                        color: root.frontFg
                        value: root.ready ? Weather.nowCondition.label : ""
                    }
                }

                // Mid-right 4-column open hourly forecast strip (matching Android 16 card)
                Row {
                    id: hourlyRow
                    anchors {
                        right: parent.right
                        top: headerRight.bottom
                        rightMargin: 18
                        topMargin: 14
                    }
                    width: 224
                    opacity: root.ready ? 1 : 0
                    Behavior on opacity { Fade {} }

                    Repeater {
                        model: root.hours.length
                        delegate: Item {
                            id: hourCol
                            required property int index
                            readonly property var entry: root.hours[index]
                            width: hourlyRow.width / Math.max(1, root.hours.length)
                            height: 82

                            SpringValue {
                                id: hourIconScale
                                target: hourHover.hovered ? 1.14 : 1.0
                                stiffness: 520
                                ratio: 0.68
                            }

                            Column {
                                anchors.centerIn: parent
                                spacing: 5

                                SwapText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "labelLarge"
                                    emphasized: hourCol.index === 0
                                    preset: "badge"
                                    color: hourCol.index === 0 ? root.frontFg : root.frontFgSub
                                    value: hourCol.entry ? hourCol.entry.value : ""
                                }

                                WeatherIcon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    size: 26
                                    scale: hourIconScale.value
                                    name: hourCol.entry ? hourCol.entry.svg : "cloudy"
                                }

                                SwapText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "labelSmall"
                                    emphasized: hourCol.index === 0
                                    color: hourCol.index === 0 ? root.frontFg : root.frontFgSub
                                    value: hourCol.entry ? hourCol.entry.label : ""
                                }
                            }

                            HoverHandler { id: hourHover }
                        }
                    }
                }

                // Empty / locating state
                StyledText {
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: collapseStage.bottom
                        leftMargin: root.pad
                        rightMargin: root.pad
                        topMargin: 18
                    }
                    role: "titleMedium"
                    wrapMode: Text.Wrap
                    color: root.frontFgSub
                    opacity: root.ready ? 0 : 1
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }
                    text: Weather.busy ? "Finding the weather…" : Weather.error !== "" ? "No forecast: " + Weather.error : "No forecast yet."
                }

                // Lower nested pill well: next 2 daily forecast rows (surface_container, shapeLargeIncreased 20 px)
                Rectangle {
                    id: frontDaysWell
                    anchors {
                        left: parent.left
                        right: parent.right
                        bottom: frontFooter.top
                        leftMargin: 16
                        rightMargin: 16
                        bottomMargin: 8
                    }
                    height: 102
                    radius: Motion.shapeLargeIncreased
                    color: root.wellBg
                    Behavior on color { ColorFade {} }
                    opacity: root.ready ? 1 : 0
                    Behavior on opacity { Fade {} }

                    Column {
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            leftMargin: 18
                            rightMargin: 18
                        }
                        spacing: 4

                        Repeater {
                            model: root.upcomingDays.length
                            delegate: Item {
                                id: dayRow
                                required property int index
                                readonly property var entry: root.upcomingDays[index]
                                width: parent.width
                                height: 42

                                SpringValue {
                                    id: dayIconScale
                                    target: dayHover.hovered ? 1.14 : 1.0
                                    stiffness: 520
                                    ratio: 0.68
                                }

                                SwapText {
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    role: "bodyLarge"
                                    emphasized: true
                                    preset: "editorial"
                                    color: root.wellFg
                                    value: dayRow.entry ? dayRow.entry.label : ""
                                }

                                Row {
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: 10

                                    WeatherIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        size: 26
                                        scale: dayIconScale.value
                                        name: dayRow.entry ? dayRow.entry.svg : "cloudy"
                                    }

                                    Item { width: 4; height: 1 }

                                    SwapText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 40
                                        horizontalAlignment: Text.AlignRight
                                        role: "bodyLarge"
                                        emphasized: true
                                        preset: "badge"
                                        color: root.wellFg
                                        value: dayRow.entry ? dayRow.entry.high : ""
                                    }

                                    SwapText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 40
                                        horizontalAlignment: Text.AlignRight
                                        role: "bodyLarge"
                                        preset: "badge"
                                        color: root.wellFgSub
                                        value: dayRow.entry ? dayRow.entry.low : ""
                                    }
                                }

                                HoverHandler { id: dayHover }
                            }
                        }
                    }
                }

                // Bottom centered quiet telemetry footer (replaces static "Source: weather.com")
                Row {
                    id: frontFooter
                    anchors {
                        horizontalCenter: parent.horizontalCenter
                        bottom: parent.bottom
                        bottomMargin: 8
                    }
                    height: 22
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

                            anchors.verticalCenter: parent.verticalCenter
                            height: 20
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
                                    size: 13
                                    name: chip.item.icon
                                    color: chip.alert ? Colors.on_error_container
                                        : chip.warn ? Colors.on_primary_container
                                        : root.frontFg
                                }
                                SwapText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelSmall"
                                    emphasized: chip.pill
                                    color: chip.alert ? Colors.on_error_container
                                        : chip.warn ? Colors.on_primary_container
                                        : root.frontFgSub
                                    value: chip.item.text
                                }
                            }
                        }
                    }

                    // Mini daylight arc + sunrise/sunset time
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 20
                            height: 12
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: Qt.alpha(root.frontFg, 0.42)
                                    strokeWidth: 2
                                    fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap
                                    PathAngleArc {
                                        centerX: 10; centerY: 10
                                        radiusX: 7; radiusY: 7
                                        startAngle: 180; sweepAngle: 180
                                    }
                                }
                            }
                            Rectangle {
                                readonly property real a: (180 + 180 * Math.max(0, Math.min(1, Weather.sunProgress))) * Math.PI / 180
                                visible: Weather.sunProgress >= 0
                                width: 5; height: 5
                                radius: Motion.shapeFull
                                color: root.frontFg
                                x: 10 + 7 * Math.cos(a) - width / 2
                                y: 10 + 7 * Math.sin(a) - height / 2
                            }
                        }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelSmall"
                            color: root.frontFgSub
                            value: root.sunLabel
                        }
                    }
                }
            }
        }

        // ---- BACK: Matching Unified Android 16 Card (primary_container + 14-day TempGraph + 7-day well) ----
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

            Elevation {
                anchors.fill: backCard
                level: 2
                radius: backCard.radius
            }

            Rectangle {
                id: backCard
                anchors.fill: parent
                radius: Motion.shapeExtraLargeIncreased
                color: root.backBg
                Behavior on color { ColorFade {} }
                clip: true

                // Top header (left-aligned, leaving top-right drag grip completely clear)
                Row {
                    id: backHeader
                    anchors { left: parent.left; top: parent.top; leftMargin: root.pad; topMargin: 16 }
                    spacing: 10

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 18
                            name: "trending_up"
                            color: root.backFg
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleSmall"
                            emphasized: true
                            preset: "editorial"
                            color: root.backFg
                            text: "14-day trend"
                        }
                    }

                    Rectangle {
                        visible: root.today !== null
                        anchors.verticalCenter: parent.verticalCenter
                        height: 24
                        width: 10 + rangeRow.implicitWidth + 10
                        radius: Motion.shapeFull
                        color: root.wellBg
                        clip: true

                        Row {
                            id: rangeRow
                            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            spacing: 5
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                emphasized: true
                                preset: "badge"
                                color: root.wellFg
                                text: root.today ? Weather.temp(root.today.max) : ""
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                preset: "badge"
                                color: root.wellFgSub
                                text: root.today ? Weather.temp(root.today.min) : ""
                            }
                        }
                    }
                }

                // 14-day TempGraph styled directly on the primary_container card
                TempGraph {
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: backHeader.bottom
                        bottom: backDaysWell.top
                        leftMargin: 12
                        rightMargin: 12
                        topMargin: 4
                        bottomMargin: 6
                    }
                    points: root.graphPoints
                    nowIndex: root.graphNow
                    maxColor: root.backFg
                    minColor: Qt.alpha(root.backFg, 0.56)
                    bandColor: Qt.alpha(root.backFg, 0.14)
                    labelColor: root.backFgSub
                }

                // Lower nested pill well: 7-day forecast strip (exact same anchor & radius as front well)
                Rectangle {
                    id: backDaysWell
                    anchors {
                        left: parent.left
                        right: parent.right
                        bottom: backFooter.top
                        leftMargin: 16
                        rightMargin: 16
                        bottomMargin: 8
                    }
                    height: 102
                    radius: Motion.shapeLargeIncreased
                    color: root.wellBg
                    Behavior on color { ColorFade {} }

                    Row {
                        id: weekRow
                        anchors { fill: parent; margins: 8 }
                        spacing: 2

                        Repeater {
                            model: root.days.length
                            delegate: Rectangle {
                                id: weekCell
                                required property int index
                                readonly property var entry: root.days[index]
                                readonly property bool isToday: index === 0

                                width: (weekRow.width - Math.max(0, root.days.length - 1) * weekRow.spacing) / Math.max(1, root.days.length)
                                height: weekRow.height
                                radius: Motion.shapeMedium
                                color: isToday ? Colors.secondary_container : "transparent"
                                Behavior on color { ColorFade {} }

                                SpringValue {
                                    id: weekIconScale
                                    target: weekHover.hovered ? 1.14 : 1.0
                                    stiffness: 520
                                    ratio: 0.68
                                }

                                Column {
                                    anchors.centerIn: parent
                                    spacing: 3

                                    SwapText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        role: "labelSmall"
                                        emphasized: weekCell.isToday
                                        color: weekCell.isToday ? Colors.on_secondary_container : root.wellFgSub
                                        value: weekCell.entry ? weekCell.entry.label : ""
                                    }

                                    WeatherIcon {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        size: 22
                                        scale: weekIconScale.value
                                        name: weekCell.entry ? weekCell.entry.svg : "cloudy"
                                    }

                                    SwapText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        role: "labelMedium"
                                        emphasized: true
                                        preset: "badge"
                                        color: weekCell.isToday ? Colors.on_secondary_container : root.wellFg
                                        value: weekCell.entry ? weekCell.entry.value : ""
                                    }

                                    SwapText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        role: "labelSmall"
                                        preset: "badge"
                                        color: weekCell.isToday ? Qt.alpha(Colors.on_secondary_container, 0.76) : root.wellFgSub
                                        value: weekCell.entry ? weekCell.entry.sub : ""
                                    }
                                }

                                HoverHandler { id: weekHover }
                            }
                        }
                    }
                }

                // Bottom centered quiet caption
                Row {
                    id: backFooter
                    anchors {
                        horizontalCenter: parent.horizontalCenter
                        bottom: parent.bottom
                        bottomMargin: 8
                    }
                    height: 22
                    spacing: 6

                    SwapText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelSmall"
                        color: root.backFgSub
                        value: root.placeLabel + " · Open-Meteo"
                    }
                }
            }
        }
    }

    // ---- SIMPLE FACE: Android 16 Expressive Slanted Overlapping-Circles Pebble ----
    Item {
        id: simpleFace

        readonly property real boxSize: 256
        readonly property real pebbleW: 252
        readonly property real pebbleH: 162
        readonly property real tempSize: 138
        readonly property real iconStageSize: 124
        readonly property var cond: Weather.condition(root.ready ? root.now.code : -1, root.ready ? root.now.isDay : true)
        readonly property string hoverShape: cond.shape && cond.shape !== "circle" && cond.shape !== "pill" ? cond.shape : "cookie9"

        // Expose hover override for headless/offscreen visual verification
        property bool forceHover: false
        readonly property bool activeHover: simpleHover.hovered || forceHover

        implicitWidth: boxSize
        implicitHeight: boxSize
        width: implicitWidth
        height: implicitHeight
        visible: root.mix > 0.01
        opacity: Math.max(0, Math.min(1, root.mix * 1.6 - 0.3))
        scale: (0.85 + 0.15 * root.mix) * simpleLift.value
        transformOrigin: Item.Center

        SpringValue {
            id: simpleLift
            target: simpleFace.activeHover ? 1.045 : 1.0
            stiffness: 520
            ratio: 0.72
        }
        SpringValue {
            id: pebbleAngle
            target: simpleFace.activeHover ? -34 : -38
            stiffness: 380
            ratio: 0.74
        }
        SpringValue {
            id: simpleIconTilt
            target: simpleFace.activeHover ? 7 : 0
            stiffness: 420
            ratio: 0.72
        }
        SpringValue {
            id: simpleIconZoom
            target: simpleFace.activeHover ? 1.10 : 1.0
            stiffness: 500
            ratio: 0.66
        }
        HoverHandler { id: simpleHover }

        // Soft elevation directly behind the rotated organic pebble
        Elevation {
            anchors.centerIn: parent
            width: simpleFace.pebbleW
            height: simpleFace.pebbleH
            radius: height / 2
            rotation: pebbleAngle.value
            level: simpleFace.activeHover ? 3 : 2
            z: 0
        }

        // Base slanted organic pebble (-38° Android weather silhouette) uniting both lobes
        Rectangle {
            id: pebbleBase
            anchors.centerIn: parent
            width: simpleFace.pebbleW
            height: simpleFace.pebbleH
            radius: height / 2
            rotation: pebbleAngle.value
            color: Colors.secondary_container
            Behavior on color { ColorFade {} }
            z: 1
        }

        // Circle 1 (Lower-left overlapping weather stage): rests as a circle inside the bottom-left
        // lobe, morphs smoothly into the live weather's real M3E shape on hover
        Item {
            id: iconStage
            x: 29
            y: 94
            width: simpleFace.iconStageSize
            height: simpleFace.iconStageSize
            z: 2

            MaterialShape {
                anchors.fill: parent
                shape: simpleFace.activeHover ? simpleFace.hoverShape : "circle"
                color: Colors.surface_container
                stiffness: 240
                ratio: 0.62
            }

            WeatherIcon {
                anchors {
                    centerIn: parent
                    horizontalCenterOffset: -6
                    verticalCenterOffset: 5
                }
                size: 60
                scale: simpleIconZoom.value
                rotation: simpleIconTilt.value
                name: simpleFace.cond.svg
            }
        }

        // Circle 2 (Upper-right overlapping temperature circle): vivid paired primary_container
        // interlocked over the weather stage with giant Google Sans Flex temperature + H/L
        Elevation {
            anchors.fill: tempCircle
            radius: tempCircle.radius
            level: simpleFace.activeHover ? 2 : 1
            z: 2
        }

        Rectangle {
            id: tempCircle
            x: 94
            y: 30
            width: simpleFace.tempSize
            height: simpleFace.tempSize
            radius: width / 2
            color: Colors.primary_container
            Behavior on color { ColorFade {} }
            z: 3

            Column {
                anchors { centerIn: parent; verticalCenterOffset: 1 }
                spacing: 2

                RollingDigits {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "displayLarge"
                    pixelSize: 52
                    emphasized: true
                    preset: "hero"
                    color: Colors.on_primary_container
                    text: root.ready ? Weather.temp(root.now.temp) : "–"
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 2
                    visible: root.today !== null

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 12
                        name: "arrow_upward"
                        color: Colors.on_primary_container
                    }
                    SwapText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        color: Colors.on_primary_container
                        value: root.today ? Weather.temp(root.today.max) : ""
                    }
                    Item { width: 5; height: 1 }
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 12
                        name: "arrow_downward"
                        color: Qt.alpha(Colors.on_primary_container, 0.72)
                    }
                    SwapText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        color: Qt.alpha(Colors.on_primary_container, 0.72)
                        value: root.today ? Weather.temp(root.today.min) : ""
                    }
                }
            }
        }
    }
}
