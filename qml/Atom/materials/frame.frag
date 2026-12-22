// Atom's material frame: what every material is drawn inside (qml/Atom/materials/README.md has the contract).
// A material is one function, `vec4 atomMaterial(AtomMaterial m)`: the colour of its field at one point of the
// screen. The field is as big as the screen and every surface wearing it shows its own cut of it, so the taskbar's
// islands, the launcher, the sheets and the windows on one screen wear exactly the same material. This frame
// does the rest, the same for every material: the surface's shape (rounded corners, a ripple's circle), the veil
// of the screen's darkest surface, the grain, the light along its top (sheen), the hairline rim (rimA -> rimB)
// and, for opaque fields, a faint dither against banding.
// Coordinates: the item is boxSize logical px at screenPos on a screen of screenSize. The grain is one cell per
// logical px of the screen, so it lines up across surfaces too.
//
// Not a shader on its own: atom/material_kit.py puts each material into it (the lines starting with `// @`) and
// builds the result for Qt (a .qsb per material) and for KWin's atom_glass (plain GLSL: uniforms without the
// block, no layout qualifiers). Keep it to one uniform block, plain types and samplers. Changing it rebuilds
// every material: `python3 -m atom.material_kit build` (the built-ins), `rice.py material sync` (yours).
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 boxSize;           // this surface, logical px
    vec2 screenPos;         // its top-left on its screen, logical px
    vec2 screenSize;        // the screen, logical px
    float dpr;              // device px per logical px
    float isLight;          // 1 on a light palette
    float veil;             // how much of baseColor lies over the field (times the material's veilScale)
    float grain;            // the grain's strength (0 = none)
    float sheen;            // the white light along the surface's top (0 = none)
    float radius;           // the corners, logical px (< 0: square)
    float rimAlpha;         // the hairline rim (0 = none)
    float circle;           // a ripple's radius, logical px (< 0: the whole surface)
    vec2 origin;            // the ripple's centre, logical px in the item
    vec4 baseColor;         // the palette's surfaceLowest
    vec4 highColor;         // its surfaceHigh
    vec4 colA;              // primary
    vec4 colB;              // secondary
    vec4 colC;              // tertiary
    vec4 rimA;              // the rim, left
    vec4 rimB;              // the rim, right
    float time;             // seconds, for materials that move (0 where nothing animates)
    vec4 params;            // the material's parameters, in its manifest's order
    vec4 tint;              // composable local tint/scrim layer (rgb, alpha; a = 0: none)
};
// @samplers

float atomHash(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// "over": paint colour c at alpha a over the premultiplied colour d
vec4 atom_over(vec4 d, vec3 c, float a) {
    return vec4(d.rgb * (1.0 - a) + c * a, d.a * (1.0 - a) + a);
}
// @pictures

struct AtomMaterial {
    vec2 uv;                // where on the screen, 0..1 ((0, 0): its top left)
    vec2 pos;               // the same in logical px
    vec2 screen;            // the screen's size, logical px
    float dpr;              // device px per logical px
    float light;            // 1 on a light palette, else 0
    float time;             // seconds (0 unless the material asks for "time", and where nothing animates)
    float ripple;           // a ripple's glow here (0..0.22: the launcher opening as a growing circle)
    vec3 base;              // the palette: its darkest surface (surface_lowest)
    vec3 high;              // a high surface (surface_high)
    vec3 primary;           // the three accents
    vec3 secondary;
    vec3 tertiary;
// @fields
};

// @material

void main() {
    vec2 p = qt_TexCoord0 * boxSize;                // in the item, logical px
    vec2 sp = screenPos + p;                        // on the screen
    vec2 s = sp / max(screenSize, vec2(1.0));       // on the screen, 0..1
    float px = 1.0 / max(dpr, 1.0);                 // one device px, logical

    // the shape: rounded corners, then a ripple's circle
    float mask = 1.0;
    float d = -1e4;
    if (radius >= 0.0) {
        float r = min(radius, 0.5 * min(boxSize.x, boxSize.y));
        vec2 q = abs(p - 0.5 * boxSize) - (0.5 * boxSize - vec2(r));
        d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
        mask = clamp(0.5 - d / px, 0.0, 1.0);
    }
    float rippleGlow = 0.0;
    if (circle >= 0.0) {
        float dist = length(p - origin);
        mask *= 1.0 - smoothstep(circle - 0.75 * px, circle + 0.75 * px, dist);
        float rw = clamp(min(boxSize.x, boxSize.y) * 0.05, 18.0, 44.0);
        float rt = clamp((circle - dist) / rw, 0.0, 1.0);
        rippleGlow = (1.0 - rt) * (1.0 - rt) * 0.22;
    }
    if (mask < 0.002) { fragColor = vec4(0.0); return; }

    // the field
    AtomMaterial m;
    m.uv = s;
    m.pos = sp;
    m.screen = screenSize;
    m.dpr = dpr;
    m.light = isLight;
    m.time = time;
    m.ripple = rippleGlow;
    m.base = baseColor.rgb;
    m.high = highColor.rgb;
    m.primary = colA.rgb;
    m.secondary = colB.rgb;
    m.tertiary = colC.rgb;
// @fill
    vec4 field = atomMaterial(m);
// @col
// @veil
    // the veil, the grain (a cell per logical px of the screen), and any composable local tint/scrim layer
    if (v > 0.001)
        col = atom_over(col, baseColor.rgb, v);
    if (grain > 0.001)
        col = atom_over(col, vec3(atomHash(floor(sp) + 0.5)), grain);
    if (tint.a > 0.001)
        col = atom_over(col, tint.rgb, tint.a);
    // the edge: the light along the top, the hairline rim
    if (sheen > 0.001)
        col = atom_over(col, vec3(1.0), sheen * max(0.0, 1.0 - p.y / max(1.0, min(boxSize.y * 0.4, 96.0))));
    if (rimAlpha > 0.001 && radius >= 0.0) {
        float rim = clamp(1.0 - abs(d + 0.5) / max(0.5, 0.5 * px + 0.25), 0.0, 1.0);
        vec2 dir = vec2(boxSize.x, boxSize.y * 0.3);
        float t = clamp(dot(p, dir) / max(dot(dir, dir), 1.0), 0.0, 1.0);
        col = atom_over(col, mix(rimA.rgb, rimB.rgb, t), rimAlpha * rim);
    }
// @dither
    fragColor = col * mask * qt_Opacity;
}
