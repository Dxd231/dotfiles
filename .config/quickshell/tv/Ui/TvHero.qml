import QtQuick
import qs
import qs.Components
import qs.Services

// The hero's text column (left, at most 46 % of the width): the title, the meta line, the progress and two
// action pills. It follows TvState.item. Compact (from the second row down): the meta, progress and pills fold
// away and the title springs down to headlineLarge, its last line just above the pinned row. `enter` staggers
// the open motion (40 ms per line).
Item {
    id: hero

    property var item: null
    property bool compact: false
    property bool enter: true

    readonly property real _w: Math.round(parent.width * TvMetrics.heroWidth) - TvMetrics.safeX
    readonly property var _it: item || ({})

    x: TvMetrics.safeX
    width: _w
    height: col.height

    // full: the title line at heroTop; compact: the column ends compactGap above the pinned row
    SpringValue {
        id: ypos
        target: hero.compact ? TvMetrics.pinY - TvMetrics.compactGap - col.height : TvMetrics.heroTop
        stiffness: 380
        ratio: 0.8
        epsilon: 0.3
    }
    y: ypos.value

    // the title's size: displayMedium, or headlineLarge when compact (scaled, so the text doesn't re-wrap per frame)
    readonly property real _small: Typography.size("headlineLarge") / Typography.size("displayMedium")
    SpringValue {
        id: tscale
        target: hero.compact ? hero._small : 1
        stiffness: 380
        ratio: 0.8
        epsilon: 0.002
    }

    Column {
        id: col
        width: hero._w

        Item {
            width: parent.width
            height: title.height * tscale.value
            Appear { shown: hero.enter; delay: 0; lift: 12; from: 1; frameSpring: true }
            SwapText {
                id: title
                width: hero._w
                transformOrigin: Item.TopLeft
                scale: tscale.value
                role: "displayMedium"
                preset: "hero"
                emphasized: true
                jp: !!hero._it.jp
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                value: hero._it.title || ""
            }
        }
        Collapse {
            width: parent.width
            open: !hero.compact
            frameSpring: true
            gap: 12
            Item {
                implicitHeight: meta.implicitHeight
                Appear { shown: hero.enter; delay: 40; lift: 12; from: 1; frameSpring: true }
                SwapText {
                    id: meta
                    width: parent.width
                    role: "titleMedium"
                    color: Colors.on_surface_variant
                    jp: !!hero._it.jp
                    elide: Text.ElideRight
                    value: (hero._it.meta || []).join(" · ")
                }
            }
        }
        Collapse {
            width: parent.width
            open: !hero.compact && (hero._it.progress ?? -1) > 0
            frameSpring: true
            gap: 20
            Item {
                implicitHeight: 16
                Appear { shown: hero.enter; delay: 80; lift: 12; from: 1; frameSpring: true }
                WavyProgress {
                    width: 360
                    height: 16
                    value: hero._it.progress ?? 0
                    activeColor: TvState.accent
                }
            }
        }
        Collapse {
            id: pills
            width: parent.width
            open: !hero.compact
            frameSpring: true
            gap: 28
            // clip only while folding: a focused pill grows 1.1 from its centre and lifts past the edges
            clip: pills.reveal < 0.999
            Item {
                implicitHeight: 56
                Appear { shown: hero.enter; delay: 120; lift: 12; from: 1; frameSpring: true }
                Row {
                    spacing: 24
                    TvPill {
                        filled: true
                        icon: hero._it.primaryIcon || "play_arrow"
                        text: hero._it.primary || "Play"
                        focused: TvState.zone === "hero" && TvState.heroAction === 0
                        pressed: focused && TvState.pressing
                        onHovered: if (TvState.pointerLive()) TvState.focusHero(0)
                        onClicked: { TvState.focusHero(0); TvState.ok(); }
                    }
                    TvPill {
                        filled: false
                        text: hero._it.secondary || "Details"
                        focused: TvState.zone === "hero" && TvState.heroAction === 1
                        pressed: focused && TvState.pressing
                        onHovered: if (TvState.pointerLive()) TvState.focusHero(1)
                        onClicked: { TvState.focusHero(1); TvState.ok(); }
                    }
                }
            }
        }
    }
}
