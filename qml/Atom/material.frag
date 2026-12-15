// Atom's materials (atom/materials.py): each one is a field as big as the screen, and every surface wearing it
// shows its own cut of that field, so the taskbar's islands, the launcher, the sheets and the windows on one
// screen wear exactly the same material.
//   mode 0 solid   the palette's tonal gradient, top-lit (opaque)
//   mode 1 satin   the same with a brighter light and fine grain (opaque)
//   mode 2 aurora  the palette's three accents as a soft mesh over its darkest surface (opaque)
//   mode 3 frost   the wallpaper blurred (picTex = the palette's _glassFull), under the veil  (Sanded glass)
//   mode 4 sharp   the wallpaper itself (picTex = _wallFit), under the veil                   (Clear)
//   mode 5 tint    the veil alone, over KWin's live blur                                     (Blur)
// Then the surface's own edge: a light along its top (sheen), a hairline rim (rimA -> rimB), rounded corners
// (radius < 0: square) and, for a ripple, a circle (origin, circle >= 0; < 0: none).
// Coordinates: the item is boxSize logical px at screenPos on a screen of screenSize; picTex covers that screen.
// The grain is one cell per logical px of the screen, so it lines up across surfaces too.
//
// Shared with KWin: pkg/atom-glass/material_shader.py makes the window underlay's shader from this file
// (plain uniforms, no block): keep it to one uniform block, plain types and the one sampler.
//
// Build (both files are committed; Qt loads the .qsb):
//   /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o material.frag.qsb material.frag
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
    float mode;             // see above
    float isLight;          // 1 on a light palette
    float veil;             // how much of baseColor lies over the field (aurora: x 0.42)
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
};
layout(binding = 1) uniform sampler2D picTex;

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 boostSat(vec3 c, float sat) {
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    return clamp(mix(vec3(l), c, sat), 0.0, 1.0);
}

// "over": paint colour c at alpha a over the premultiplied colour d
vec4 over(vec4 d, vec3 c, float a) {
    return vec4(d.rgb * (1.0 - a) + c * a, d.a * (1.0 - a) + a);
}

// Solid and Satin: the tonal gradient down the screen (the top a little towards the primary, the middle
// between the darkest and a high surface, the bottom towards the tertiary), a soft tone across it (primary
// on the left, tertiary on the right) and a light over the screen's upper part.
vec3 solidField(vec2 s, float satin) {
    vec3 low = baseColor.rgb, high = highColor.rgb, pri = colA.rgb, ter = colC.rgb;
    float L = isLight;
    vec3 top = mix(high, pri, mix(0.10, 0.08, L));
    vec3 mid = mix(low, high, mix(0.34, 0.50, L));
    vec3 bot = mix(low, ter, mix(0.05, 0.06, L));
    vec3 c = s.y < 0.55 ? mix(top, mid, s.y / 0.55) : mix(mid, bot, (s.y - 0.55) / 0.45);
    c = mix(c, mix(pri, ter, s.x), mix(mix(0.08, 0.06, L), mix(0.06, 0.05, L), s.x));
    float reach = satin > 0.5 ? 0.48 : 0.36;
    float light = satin > 0.5 ? mix(0.08, 0.24, L) : mix(0.045, 0.16, L);
    return mix(c, vec3(1.0), light * max(0.0, 1.0 - s.y / reach));
}

// Aurora: four soft lobes of the accents and a ribbon across the diagonal over the darkest surface, woven
// with a gentle fold (static: nothing moves).
vec3 auroraField(vec2 s) {
    float aspect = screenSize.x / max(screenSize.y, 1.0);
    vec2 w = vec2((s.x - 0.5) * min(aspect, 2.0), s.y - 0.5);
    vec2 q = w + vec2(sin(w.y * 3.1 + w.x * 1.4) * 0.10, cos(w.x * 2.6 - w.y * 1.7) * 0.09);
    float d1 = length((q - vec2(0.42, -0.26)) * vec2(0.85, 1.25));
    float d2 = length((q - vec2(-0.46, 0.30)) * vec2(0.80, 1.20));
    float d3 = length((q - vec2(-0.22, -0.34)) * vec2(0.95, 1.30));
    float d4 = length((q - vec2(0.32, 0.36)) * vec2(0.90, 1.35));
    float g1 = exp(-d1 * d1 * 2.35);
    float g2 = exp(-d2 * d2 * 2.15);
    float g3 = exp(-d3 * d3 * 2.50);
    float g4 = exp(-d4 * d4 * 2.80);
    float ribbon = exp(-pow((q.y + q.x * 0.44 - sin(q.x * 2.4) * 0.16) * 3.1, 2.0));
    vec3 a = boostSat(colA.rgb, 1.38), b = boostSat(colB.rgb, 1.38), c3 = boostSat(colC.rgb, 1.38);
    float strength = isLight > 0.5 ? 0.38 : 0.48;
    vec3 c = baseColor.rgb;
    c = mix(c, a, clamp(g1 * strength + ribbon * 0.16, 0.0, 0.64));
    c = mix(c, c3, clamp(g2 * strength * 0.96 + ribbon * 0.12, 0.0, 0.60));
    c = mix(c, b, clamp(g3 * strength * 0.84 + g4 * strength * 0.55, 0.0, 0.54));
    float top = smoothstep(0.75, 0.0, s.y) * (isLight > 0.5 ? 0.07 : 0.03);
    float vig = smoothstep(1.30, 0.22, length(w));
    c = mix(baseColor.rgb, c, 0.64 + 0.36 * vig);
    c += mix(vec3(1.0), a, 0.4) * (ribbon * (isLight > 0.5 ? 0.09 : 0.08));
    return c + vec3(top);
}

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
    vec4 col = vec4(0.0);
    float v = veil;
    if (mode < 0.5) {
        col = vec4(solidField(s, 0.0), 1.0);
    } else if (mode < 1.5) {
        col = vec4(solidField(s, 1.0), 1.0);
    } else if (mode < 2.5) {
        col = vec4(auroraField(s), 1.0);
        col.rgb += vec3(rippleGlow);
        v = clamp(veil * 0.42, 0.0, 0.42);
    } else if (mode < 4.5) {
        col = vec4(texture(picTex, s).rgb, 1.0);
    }
    // the veil, the grain (a cell per logical px of the screen)
    if (v > 0.001)
        col = over(col, baseColor.rgb, v);
    if (grain > 0.001)
        col = over(col, vec3(hash12(floor(sp) + 0.5)), grain);
    // the edge: the light along the top, the hairline rim
    if (sheen > 0.001)
        col = over(col, vec3(1.0), sheen * max(0.0, 1.0 - p.y / max(1.0, min(boxSize.y * 0.4, 96.0))));
    if (rimAlpha > 0.001 && radius >= 0.0) {
        float rim = clamp(1.0 - abs(d + 0.5) / max(0.5, 0.5 * px + 0.25), 0.0, 1.0);
        vec2 dir = vec2(boxSize.x, boxSize.y * 0.3);
        float t = clamp(dot(p, dir) / max(dot(dir, dir), 1.0), 0.0, 1.0);
        col = over(col, mix(rimA.rgb, rimB.rgb, t), rimAlpha * rim);
    }
    // (opaque fields: a faint dither against banding)
    if (mode < 2.5)
        col.rgb += vec3((hash12(sp * dpr) + hash12(sp * dpr + 13.7) - 1.0) / 255.0) * col.a;
    fragColor = col * mask * qt_Opacity;
}
