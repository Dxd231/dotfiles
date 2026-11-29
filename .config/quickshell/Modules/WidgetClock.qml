import QtQuick
import Quickshell
import Quickshell.Widgets
import qs
import qs.Components

// Desktop clock card face (the host's `clock` widget): two Android 16 / M3E faces, digital (interlocking XXL
// HH/mm color blocks with 108 px Google Sans Flex numerals + spinning ShapeBadge seconds jewel + docked At-a-Glance
// weekday/date pill) and analog (sculptural 12-scallop cookie12 dial with bold 12/3/6/9 numerals, chunky pill hands,
// and orbiting clover4 seconds). `analog` picks the face and the two cross-morph on a 100 Hz SpringValue. Neither
// draws a card behind it: the host makes the clock card unplated.
Item {
    id: root

    property bool analog: false
    // the host says when the card can be seen; under the windows the clock stops ticking (each tick's spring
    // re-rendered the full-screen widget layer) and springs to the time when it shows again
    property bool seen: true
    // optional fixed Date override for offscreen visual testing; null uses live SystemClock
    property var previewDate: null

    // 0 = digital, 1 = analog (100 Hz SpringValue)
    SpringValue {
        id: mixSpring
        target: root.analog ? 1 : 0
        stiffness: 320
        ratio: 0.74
    }
    readonly property real mix: mixSpring.value

    SystemClock {
        id: sysClock
        enabled: root.seen && root.previewDate === null
        precision: SystemClock.Seconds
    }
    readonly property var now: previewDate !== null ? previewDate : sysClock.date
    // local seconds since the epoch: continuous across midnight, so the spring angles never wrap backwards
    readonly property real epoch: Math.floor(now.getTime() / 1000) - now.getTimezoneOffset() * 60
    readonly property int secs: now.getSeconds()
    // Hand angles count from when the shell started (no bindings: read once). Raw epoch angles (~1e10°) are
    // past float precision in the scene graph, so a 6° tick rounded away and the seconds dot never moved.
    readonly property real startEpoch: Math.floor(Date.now() / 1000) - new Date().getTimezoneOffset() * 60
    readonly property real run: epoch - startEpoch
    readonly property real secAngle: previewDate !== null ? secs * 6 : (startEpoch % 60) * 6 + run * 6
    readonly property real minAngle: previewDate !== null ? (now.getMinutes() * 6 + secs / 10) : (startEpoch % 3600) / 10 + run / 10
    readonly property real hourAngle: previewDate !== null ? ((now.getHours() % 12) * 30 + now.getMinutes() * 0.5) : (startEpoch % 43200) / 120 + run / 120
    readonly property string jpDay: "日月火水木金土".charAt(now.getDay())
    readonly property string weekdayFull: Qt.formatDateTime(now, "dddd")
    readonly property int isoWeek: {
        const t = new Date(Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()));
        const dayNum = t.getUTCDay() || 7;
        t.setUTCDate(t.getUTCDate() + 4 - dayNum);
        const yearStart = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
        return Math.ceil((((t - yearStart) / 86400000) + 1) / 7);
    }
    readonly property int dayOfYear: {
        const start = new Date(now.getFullYear(), 0, 0);
        return Math.floor((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - start) / 86400000);
    }
    readonly property int daysInYear: {
        const y = now.getFullYear();
        return (y % 4 === 0 && (y % 100 !== 0 || y % 400 === 0)) ? 366 : 365;
    }

    // the size the face wants, between the two faces while they cross-fade; the host sizes the card to it, so
    // the card (and its click zone) hugs what is on screen
    readonly property real pad: 20
    readonly property real contentWidth: 2 * pad + digCol.implicitWidth + (analogFace.dialSize - digCol.implicitWidth) * mix
    readonly property real contentHeight: 2 * pad + digCol.implicitHeight + (analogFace.stackHeight - digCol.implicitHeight) * mix

    // ---- digital ----
    Item {
        id: digital
        anchors.fill: parent
        opacity: Math.max(0, Math.min(1, 1 - root.mix * 1.6))
        scale: 0.9 + 0.1 * (1 - root.mix)
        visible: opacity > 0.01

        Column {
            id: digCol
            anchors.centerIn: parent
            spacing: 14

            // Interlocking XXL HH | mm color blocks (Android 16 expressive two-tone clock)
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 4

                Item {
                    width: Math.max(178, hhDigits.implicitWidth + 36)
                    height: 140

                    Elevation {
                        anchors.fill: parent
                        radius: Motion.shapeExtraExtraLarge
                        level: 2
                    }
                    ClippingRectangle {
                        anchors.fill: parent
                        color: Colors.primary_container
                        topLeftRadius: Motion.shapeExtraExtraLarge
                        bottomLeftRadius: Motion.shapeExtraExtraLarge
                        topRightRadius: Motion.shapeMedium
                        bottomRightRadius: Motion.shapeMedium

                        RollingDigits {
                            id: hhDigits
                            anchors.centerIn: parent
                            pixelSize: 108
                            preset: "clock"
                            color: Colors.on_primary_container
                            text: Qt.formatDateTime(root.now, "HH")
                        }
                    }
                }

                Item {
                    width: Math.max(178, mmDigits.implicitWidth + 36)
                    height: 140

                    Elevation {
                        anchors.fill: parent
                        radius: Motion.shapeExtraExtraLarge
                        level: 2
                    }
                    ClippingRectangle {
                        anchors.fill: parent
                        color: Colors.tertiary_container
                        topLeftRadius: Motion.shapeMedium
                        bottomLeftRadius: Motion.shapeMedium
                        topRightRadius: Motion.shapeExtraExtraLarge
                        bottomRightRadius: Motion.shapeExtraExtraLarge

                        RollingDigits {
                            id: mmDigits
                            anchors.centerIn: parent
                            pixelSize: 108
                            preset: "clock"
                            color: Colors.on_tertiary_container
                            text: Qt.formatDateTime(root.now, "mm")
                        }
                    }
                }
            }

            // Bottom At-a-Glance dock: spinning ShapeBadge seconds jewel + connected weekday & date pills
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8

                // Seconds jewel: ticks once a second, blooms into a sunny at :00, upright numeric readout inside
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 42
                    height: 42

                    SpringValue {
                        id: secMorph
                        target: root.secs < 3 ? 1 : 0
                        stiffness: 380
                        ratio: 0.8
                    }
                    MorphShape {
                        id: secBadge
                        anchors.fill: parent
                        shape: "sunny"
                        fromShape: "cookie9"
                        color: Colors.primary
                        spin: secSpin.value
                        morph: secMorph.value
                        SpringValue {
                            id: secSpin
                            target: root.secAngle
                            stiffness: 300
                            ratio: 0.55
                        }
                    }
                    StyledText {
                        anchors.centerIn: parent
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        active: root.secs < 3
                        color: Colors.on_primary
                        text: Qt.formatDateTime(root.now, "ss")
                    }
                }

                // Connected weekday + date group
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3

                    Item {
                        width: weekday.implicitWidth + 26
                        height: 38

                        Elevation {
                            anchors.fill: parent
                            radius: height / 2
                            level: 1
                        }
                        Rectangle {
                            anchors.fill: parent
                            topLeftRadius: height / 2
                            bottomLeftRadius: height / 2
                            topRightRadius: Motion.shapeSmall
                            bottomRightRadius: Motion.shapeSmall
                            color: Colors.secondary
                            Row {
                                id: weekday
                                anchors.centerIn: parent
                                spacing: 0
                                StyledText {
                                    role: "titleMedium"
                                    emphasized: true
                                    widthAxis: 118
                                    roundness: 100
                                    weightAxis: 880
                                    gradeAxis: 70
                                    color: Colors.on_secondary
                                    text: root.weekdayFull.slice(0, 3)
                                }
                                StyledText {
                                    role: "titleMedium"
                                    emphasized: false
                                    widthAxis: 74
                                    roundness: 25
                                    weightAxis: 340
                                    gradeAxis: 0
                                    color: Qt.alpha(Colors.on_secondary, 0.82)
                                    text: root.weekdayFull.slice(3)
                                }
                            }
                        }
                    }

                    Item {
                        width: dateRow.implicitWidth + 22
                        height: 38

                        Elevation {
                            anchors.fill: parent
                            radius: height / 2
                            level: 1
                        }
                        Rectangle {
                            anchors.fill: parent
                            topLeftRadius: Motion.shapeSmall
                            bottomLeftRadius: Motion.shapeSmall
                            topRightRadius: height / 2
                            bottomRightRadius: height / 2
                            color: Colors.secondary_container

                            Row {
                                id: dateRow
                                anchors.centerIn: parent
                                spacing: 8
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    emphasized: true
                                    preset: "badge"
                                    color: Colors.on_secondary_container
                                    text: Qt.formatDateTime(root.now, "d MMM")
                                }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 24
                                    height: 24
                                    radius: Motion.shapeFull
                                    color: Colors.primary
                                    StyledText {
                                        anchors.centerIn: parent
                                        jp: true
                                        role: "labelSmall"
                                        emphasized: true
                                        color: Colors.on_primary
                                        text: root.jpDay
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Subtle ISO week + day-of-year micro-pill
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: yearMetaLbl.implicitWidth + 22
                height: 24

                Elevation {
                    anchors.fill: parent
                    radius: height / 2
                    level: 1
                }
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: Colors.surface_container_highest

                    StyledText {
                        id: yearMetaLbl
                        anchors.centerIn: parent
                        role: "labelSmall"
                        emphasized: true
                        preset: "badge"
                        color: Colors.on_surface_variant
                        text: "W" + root.isoWeek + " · " + root.dayOfYear + "/" + root.daysInYear
                    }
                }
            }
        }
    }

    // ---- analog ----
    Item {
        id: analogFace
        anchors.fill: parent
        opacity: Math.max(0, Math.min(1, root.mix * 1.6 - 0.6))
        scale: 0.9 + 0.1 * root.mix
        visible: opacity > 0.01

        readonly property real dialSize: 272
        readonly property real ringR: dialSize / 2 * 0.72
        readonly property real secRingR: dialSize / 2 * 0.84
        // dial, gap, date pill
        readonly property real stackHeight: dialSize + 14 + 38

        // Sculptural 12-scallop cookie12 dial in vivid primary_container (Android 16 Pixel Clock)
        MorphShape {
            id: dial
            x: (parent.width - analogFace.dialSize) / 2
            y: root.pad
            width: analogFace.dialSize
            height: analogFace.dialSize
            shape: "cookie12"
            fromShape: "cookie12"
            color: Colors.primary_container
        }

        // Hour markers: bold Google Sans Flex 12 / 3 / 6 / 9 numerals at cardinals, crisp dots at the other 8 hours
        Repeater {
            model: 12
            delegate: Item {
                required property int index
                readonly property bool cardinal: index % 3 === 0
                readonly property real ang: index * Math.PI / 6
                readonly property real r: cardinal ? analogFace.ringR * 0.96 : analogFace.ringR
                x: dial.x + dial.width / 2 + Math.sin(ang) * r
                y: dial.y + dial.height / 2 - Math.cos(ang) * r

                StyledText {
                    anchors.centerIn: parent
                    visible: parent.cardinal
                    role: "headlineSmall"
                    emphasized: true
                    preset: "clock"
                    color: Colors.on_primary_container
                    text: parent.index === 0 ? "12" : String(parent.index)
                }
                Rectangle {
                    anchors.centerIn: parent
                    visible: !parent.cardinal
                    width: 6
                    height: 6
                    radius: Motion.shapeFull
                    color: Colors.on_primary_container
                    opacity: 0.42
                }
            }
        }

        // Hands and orbiting seconds badge pivot on the dial centre
        Item {
            x: dial.x + dial.width / 2
            y: dial.y + dial.height / 2
            width: 0
            height: 0

            // Hour hand (chunky vivid primary pill with counterweight tail)
            Item {
                rotation: hourSpring.value
                SpringValue {
                    id: hourSpring
                    target: root.hourAngle
                    stiffness: 300
                    ratio: 0.8
                }
                Rectangle {
                    x: -8
                    y: -60
                    width: 16
                    height: 60 + 16
                    radius: Motion.shapeFull
                    color: Colors.primary
                }
            }

            // Minute hand (vivid tertiary pill)
            Item {
                rotation: minSpring.value
                SpringValue {
                    id: minSpring
                    target: root.minAngle
                    stiffness: 300
                    ratio: 0.8
                }
                Rectangle {
                    x: -5.5
                    y: -88
                    width: 11
                    height: 88 + 11
                    radius: Motion.shapeFull
                    color: Colors.tertiary
                }
            }

            // Orbiting ShapeBadge seconds jewel (paired high-contrast on_primary_container clover4)
            Item {
                rotation: secSpring.value
                SpringValue {
                    id: secSpring
                    target: root.secAngle
                    stiffness: 300
                    ratio: 0.55
                }
                MorphShape {
                    x: -9
                    y: -analogFace.secRingR - 9
                    width: 18
                    height: 18
                    shape: "clover4"
                    fromShape: "clover4"
                    color: Colors.on_primary_container
                }
            }

            // Center pivot cap + inner pin
            Rectangle {
                x: -10
                y: -10
                width: 20
                height: 20
                radius: Motion.shapeFull
                color: Colors.on_primary_container
            }
            Rectangle {
                x: -4
                y: -4
                width: 8
                height: 8
                radius: Motion.shapeFull
                color: Colors.primary_container
            }
        }

        // Bottom date pill with Japanese weekday seal
        Item {
            x: (parent.width - width) / 2
            y: dial.y + analogFace.dialSize + 14
            width: analogDateRow.implicitWidth + 24
            height: 38

            Elevation {
                anchors.fill: parent
                radius: height / 2
                level: 1
            }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Colors.secondary_container

                Row {
                    id: analogDateRow
                    anchors.centerIn: parent
                    spacing: 8

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        preset: "badge"
                        color: Colors.on_secondary_container
                        text: Qt.formatDateTime(root.now, "ddd, d MMM")
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24
                        height: 24
                        radius: Motion.shapeFull
                        color: Colors.primary
                        StyledText {
                            anchors.centerIn: parent
                            jp: true
                            role: "labelSmall"
                            emphasized: true
                            color: Colors.on_primary
                            text: root.jpDay
                        }
                    }
                }
            }
        }
    }
}
