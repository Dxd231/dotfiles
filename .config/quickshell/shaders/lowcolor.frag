#version 300 es
// Low colour screen mode: keeps 30% of the saturation around Rec.709 luma. Second step of the
// Grayscale tile in Modules/ControlCenter.qml; stacks on top of hyprsunset's colour matrix.
precision highp float;
in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;

void main() {
    vec4 c = texture(tex, v_texcoord);
    vec3 luma = vec3(dot(c.rgb, vec3(0.2126, 0.7152, 0.0722)));
    fragColor = vec4(mix(luma, c.rgb, 0.3), c.a);
}
