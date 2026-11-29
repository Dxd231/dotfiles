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
    // M PLUS Rounded 1c ("Rounded Mplus 1c"), for text that is often Japanese (track titles, artists, lyrics)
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
    // Google Sans Flex merges M PLUS Rounded 1c via fontconfig; variableAxes drives Flex while
    // font.weight selects the matching static Rounded Mplus 1c weight (Medium 500 / Bold 700) for JP glyphs.
    font.family: Typography.flex ? Typography.family : (jp ? Typography.familyJp : Typography.family)
    font.pixelSize: _px
    font.variableAxes: Typography.roleAxes(role, emphasized, preset, {
        px: _px,
        ROND: roundness,
        wdth: widthAxis,
        GRAD: gradeAxis,
        slnt: slantAxis,
        wght: weightAxis,
        emphT: _emphT,
        activeT: _activeT
    })
    font.weight: Typography.flex
        ? Typography.fallbackWeight(role, _emphT, preset, weightAxis)
        : Typography.weight(role, emphasized, jp)
    font.letterSpacing: Typography.flex ? Typography.lerpTracking(role, _emphT, preset) : Typography.trackingFor(role, emphasized, preset)
    renderType: Text.QtRendering
    lineHeightMode: wrapMode === Text.NoWrap ? Text.ProportionalHeight : Text.FixedHeight
    lineHeight: wrapMode === Text.NoWrap ? 1 : Typography.lineHeight(role)
    verticalAlignment: Text.AlignVCenter

    property bool fadeColor: true
    Behavior on color { enabled: styled.fadeColor; ColorFade { speed: styled.colorSpeed } }
}
