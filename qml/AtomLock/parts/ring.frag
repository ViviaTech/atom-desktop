// The lock screen's orbit: a haze ring, brightest at the minute and thinning out behind it, with the minute's electron
// on it; gone where the wallpaper's foreground (`near`, atom/lock.py's mask for the whole screen) stands in front.
// Build (both files are committed; Qt loads the .qsb):
//   /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o ring.frag.qsb ring.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float cut;          // 1: there is a foreground
    float radius;       // of the ring, in this item's px
    float at;           // the electron, radians clockwise from the top
    float u;            // one design px
    float gain;
    vec2 size;          // this item, px
    vec4 accent;
    vec4 ink;
    vec4 part;          // this item on the screen, shares: x, y, w, h
};
layout(binding = 1) uniform sampler2D near;

float band(float d, float w) { return 1.0 - smoothstep(w * 0.5 - 1.5 * u, w * 0.5 + 1.5 * u, d); }
float haze(float d, float s) { return exp(-d * d / (2.0 * s * s)); }

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * size;
    float r = length(p), d = abs(r - radius);
    float back = fract((at - atan(p.x, -p.y)) / 6.2831853);         // how far behind the electron, 0..1 of a turn
    float t = back < 0.115 ? mix(1.0, 0.8, back / 0.115)
            : back < 0.40 ? mix(0.8, 0.34, (back - 0.115) / 0.285)
            : back < 0.75 ? mix(0.34, 0.14, (back - 0.40) / 0.35) : 0.14;
    t = mix(t, 1.0, smoothstep(0.994, 1.0, back));                  // (in front of the electron it ends softly)
    float glow = clamp((0.24 * haze(d, 30.0 * u) + 0.34 * haze(d, 10.0 * u)) * t * gain, 0.0, 1.0);
    float line = clamp((0.42 * band(d, 6.0 * u) + 0.6 * band(d, 2.6 * u)) * t * gain, 0.0, 1.0);
    vec2 e = radius * vec2(sin(at), -cos(at));
    float q = length(p - e);
    glow = max(glow, clamp(0.62 * haze(q, 24.0 * u), 0.0, 1.0));
    float dot_ = 1.0 - smoothstep(10.0 * u, 12.0 * u, q);
    vec3 c = mix(accent.rgb, ink.rgb, clamp(line + dot_, 0.0, 1.0));
    float a = max(max(glow, line), dot_);
    a += (fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0 * step(0.004, a);
    a = clamp(a, 0.0, 1.0) * (1.0 - cut * texture(near, part.xy + qt_TexCoord0 * part.zw).a) * qt_Opacity;
    fragColor = vec4(c * a, a);
}
