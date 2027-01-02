// The Games page's scene (ShelfScene.qml), one game's: its art across the screen, whole and sharp; under it its own reflection, far out
// of focus, sinking into the page's dark; and the shades the words need (the title's, the top bar's, the clock's), only as strong as
// this art asks. All in one pass.
// Depth: `near` says how near every part of the art is (1 = nearest; atom/depth.py). As you look from elsewhere (`par`) what's near goes
// one way and what's far a little the other; where the art gives way to the shelf, the background melts first and who's in front last.
// Build (both files are committed; Qt loads the .qsb):
//   /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o shelf.frag.qsb shelf.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;              // the scene (px)
    vec2 tiny;              // the reflection's picture (texels)
    vec2 melt;              // where the art starts to give way and where it's gone (shares of its height)
    vec2 par;               // how far near and far are apart (px)
    vec4 veil;              // the page's dark (or its light)
    vec4 shades;            // how strong the title's shade, the corner's and the top bar's are; w: 1 on a light theme
    float artH;             // the art's height (px)
    float deep;             // 1 with a depth map
    float u;                // a design px
};
layout(binding = 1) uniform sampler2D art;
layout(binding = 2) uniform sampler2D near;
layout(binding = 3) uniform sampler2D soft;

float noise(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

// a tiny picture read as a smooth one (a cubic B-spline in four reads: no squares, no diamonds)
vec3 smoothly(vec2 uv) {
    vec2 p = uv * tiny - 0.5, f = fract(p); p -= f;
    vec2 f2 = f * f, f3 = f2 * f;
    vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0, w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0, w3 = f3 / 6.0, w2 = 1.0 - w0 - w1 - w3;
    vec2 a = w0 + w1, b = w2 + w3, pa = (p - 0.5 + w1 / a) / tiny, pb = (p + 1.5 + w3 / b) / tiny;
    return (texture(soft, vec2(pa.x, pa.y)).rgb * a.x + texture(soft, vec2(pb.x, pa.y)).rgb * b.x) * a.y
         + (texture(soft, vec2(pa.x, pb.y)).rgb * a.x + texture(soft, vec2(pb.x, pb.y)).rgb * b.x) * b.y;
}
// straight lines through four values, at 0, x1, x2, x3 and 1 (where it's 0)
float fall(float t, float x1, float x2, float x3, float a0, float a1, float a2, float a3) {
    if (t < x1) return mix(a0, a1, t / x1);
    if (t < x2) return mix(a1, a2, (t - x1) / (x2 - x1));
    if (t < x3) return mix(a2, a3, (t - x2) / (x3 - x2));
    return mix(a3, 0.0, min(1.0, (t - x3) / (1.0 - x3)));
}

void main() {
    vec2 q = qt_TexCoord0, p = q * size;
    float v = p.y / artH;
    bool light = shades.w > 0.5;

    // the reflection
    vec3 s = smoothly(vec2(q.x, clamp(v < 1.0 ? v : 2.0 - v, 0.02, 0.98)));
    float sink = smoothstep(0.55, 1.75, v), lum = dot(s, vec3(0.3, 0.59, 0.11));
    if (!light) s = mix(vec3(lum), s, mix(1.0, 0.72, lum)) / (1.0 + 1.1 * lum);
    vec3 c = mix(s, veil.rgb, light ? mix(0.52, 0.74, sink) : mix(0.50, 0.80, sink));

    // the art. Where a point of it came from is found by asking a few times over; its own borders hold still, so it stays whole
    if (v < 1.0) {
        vec2 o = vec2(q.x, v), uv = o;
        float n = 0.0;
        if (deep > 0.5) {
            vec2 give = par / vec2(size.x, artH) * vec2(smoothstep(0.0, 0.07, q.x) * (1.0 - smoothstep(0.93, 1.0, q.x)), smoothstep(0.0, 0.12, v));
            for (int i = 0; i < 5; i++) { n = textureLod(near, clamp(uv, 0.0, 1.0), 0.0).r; uv = o - give * (n - 0.3); }
        }
        float stay = deep > 0.5 ? smoothstep(0.45, 0.8, n) : 0.0;
        float a = 1.0 - smoothstep(melt.x + 0.14 * stay * (melt.y - melt.x) / 0.31, mix(melt.y, min(1.0, melt.y + 0.03), stay), v);
        a *= a * (3.0 - 2.0 * a);
        c = mix(c, texture(art, clamp(uv, 0.0, 1.0)).rgb, a);
    }

    // the shades
    float t = length((q - vec2(0.0, 0.36)) / vec2(0.56, 0.74));
    c = mix(c, veil.rgb, fall(t, 0.26, 0.50, 0.76, 0.92, 0.82, 0.52, 0.18) * shades.x);
    t = length((p - vec2(size.x, 0.0)) / (vec2(900.0, 260.0) * u));
    c = mix(c, veil.rgb, (1.0 - smoothstep(0.0, 1.0, t)) * 0.86 * shades.y);
    t = p.y / (190.0 * u);
    c = mix(c, veil.rgb, (t < 0.46 ? mix(1.0, 0.5, t / 0.46) : 0.5 * clamp(1.0 - (t - 0.46) / 0.54, 0.0, 1.0)) * shades.z);

    c += (noise(p) - 0.5) / 170.0;
    fragColor = vec4(clamp(c, 0.0, 1.0), 1.0) * qt_Opacity;
}
