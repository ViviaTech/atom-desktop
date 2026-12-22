// A soft dark round the edges of the lock screen's picture, so light ink reads over it.
// Build (both files are committed; Qt loads the .qsb):
//   /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o shade.frag.qsb shade.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float depth;        // how dark at the edges
    vec2 centre;        // the clear middle, shares
};

void main() {
    float r = length((qt_TexCoord0 - centre) / vec2(0.9, 0.7));
    float a = depth * smoothstep(0.25, 1.05, r);
    a += (fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0 * step(0.004, a);
    a *= qt_Opacity;
    fragColor = vec4(0.0, 0.0, 0.0, a);
}
