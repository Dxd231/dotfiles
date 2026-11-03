#version 300 es
// Black & white screen mode: Rec.709 luma. Applied by Modules/ControlCenter.qml through
// decoration:screen_shader; stacks on top of hyprsunset's colour matrix.
precision highp float;
in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;

void main() {
    vec4 c = texture(tex, v_texcoord);
    fragColor = vec4(vec3(dot(c.rgb, vec3(0.2126, 0.7152, 0.0722))), c.a);
}
