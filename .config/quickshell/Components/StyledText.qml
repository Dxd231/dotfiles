import QtQuick
import qs

// Text set in an M3 type-scale role, e.g. `StyledText { role: "titleMedium"; emphasized: true }`.
// Optional `preset` ("hero" | "clock" | "editorial" | "eyebrow" | "badge" | "live") unlocks
// Google Sans Flex's variable axes; `active: true` triggers a layout-safe tactile GRAD+ROND lift.
Text {
    id: styled

    property string role: "bodyMedium"
    property bool emphasized: false
    // Optional expressive variable-font preset (ignored for jp and classic fontSet)
    property string preset: ""
    // Tactile state morph (layout-safe GRAD + ROND lift on press/select/focus)
    property bool active: false
    // Optional per-instance axis overrides (-1 = use role/preset default)
    property real roundness: -1
    property real widthAxis: -1
    property real gradeAxis: -1
    property real slantAxis: 0
    property real weightAxis: -1
    // Rounded-X Mgen+ 1c (Typography.familyJp), for text that is often Japanese (track titles, artists, lyrics)
    property bool jp: false
    // fast | default | slow, for the colour fade
    property string colorSpeed: "fast"

    property real _emphT: emphasized ? 1 : 0
    Behavior on _emphT {
        enabled: styled.visible && Typography.flex
        NumberAnimation {
            duration: Motion.expressiveDefaultEffectsDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.expressiveDefaultEffects
        }
    }

    property real _activeT: active ? 1 : 0
    Behavior on _activeT {
        enabled: styled.visible && Typography.flex
        NumberAnimation {
            duration: Motion.expressiveDefaultEffectsDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.expressiveDefaultEffects
        }
    }

    readonly property int _px: Typography.size(role)

    color: Colors.on_surface
    // Google Sans Flex merges Rounded-X Mgen+ 1c via fontconfig; variableAxes drives Flex while
    // font.weight picks the static Mgen+ weight whose stems match those axes (Typography.fallbackWeight);
    // Japanese text instead sets Flex to that Mgen+ step (Typography.jpAxes).
    font.family: Typography.flex ? Typography.family : (jp ? Typography.familyJp : Typography.family)
    font.pixelSize: _px
    readonly property var _axes: Typography.roleAxes(role, emphasized, preset, {
        px: _px,
        ROND: roundness,
        wdth: widthAxis,
        GRAD: gradeAxis,
        slnt: slantAxis,
        wght: weightAxis,
        emphT: _emphT,
        activeT: _activeT
    })
    // Any text holding kana, kanji or full-width forms is matched like jp text, wherever it is shown.
    readonly property bool _jpGlyphs: jp || Typography.hasJp(text)
    font.variableAxes: Typography.flex && _jpGlyphs ? Typography.jpAxes(_axes) : _axes
    font.weight: Typography.flex
        ? Typography.fallbackWeight(_axes)
        : Typography.weight(role, emphasized, jp)
    font.letterSpacing: Typography.flex ? Typography.lerpTracking(role, _emphT, preset) : Typography.trackingFor(role, emphasized, preset)
    renderType: Text.QtRendering
    lineHeightMode: wrapMode === Text.NoWrap ? Text.ProportionalHeight : Text.FixedHeight
    lineHeight: wrapMode === Text.NoWrap ? 1 : Typography.lineHeight(role)
    verticalAlignment: Text.AlignVCenter

    property bool fadeColor: true
    Behavior on color { enabled: styled.fadeColor; ColorFade { speed: styled.colorSpeed } }
}
