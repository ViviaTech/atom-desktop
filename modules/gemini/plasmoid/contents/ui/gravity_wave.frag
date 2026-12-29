// The gravity waves behind the Gemini star (GravityWave.qml): four closed crests that spread from the star, each stretched along one axis
// and squeezed along the other as a gravitational wave does (a quadrupole, m = 2), turning slowly; a wide soft band with a narrower one on
// it, their light added up. Under them a still aura. Lengths are logical px from the middle. Premultiplied light.
// Build (both files are committed; Qt loads the .qsb):
//   /usr/lib/qt6/bin/qsb --glsl "300 es,150,330" --hlsl 50 --msl 12 -o gravity_wave.frag.qsb gravity_wave.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 boxSize;       // px
    float phase;        // s
    float energy;       // 0..1: how strong the waves are
    float auraMid;      // 0..1: where the aura is auraB
    vec4 auraA;         // its colours at the middle and at auraMid (it ends in nothing), as Qt hands colours over: premultiplied
    vec4 auraB;
    vec4 col0;          // the crests', from one to the next
    vec4 col1;
    vec4 col2;
    vec4 col3;
};

const float PI = 3.14159265;

vec3 crest(int i) {
    int k = i % 4;
    return k == 0 ? col0.rgb : k == 1 ? col1.rgb : k == 2 ? col2.rgb : col3.rgb;
}

void main() {
    vec2 at = (qt_TexCoord0 - 0.5) * boxSize;
    float r = length(at);
    float px = max(fwidth(at.x), 1e-4);         // a device pixel, for the bands' edges
    float reach = min(boxSize.x, boxSize.y) * 0.45;

    float a = clamp((r - 1.0) / max(reach * 0.86 - 1.0, 1e-3), 0.0, 1.0);
    vec4 light = a < auraMid ? mix(auraA, auraB, a / auraMid) : mix(auraB, vec4(0.0), (a - auraMid) / (1.0 - auraMid));

    if (energy > 0.01) {
        // the angle's double and quadruple, without the angle
        vec2 d = at / max(r, 1e-3);
        float c2 = d.x * d.x - d.y * d.y, s2 = 2.0 * d.x * d.y;
        float c4 = c2 * c2 - s2 * s2, s4 = 2.0 * c2 * s2;
        float wide = max(1.8, reach * 0.24) * 0.5, fine = max(1.0, reach * 0.10) * 0.5;
        for (int i = 0; i < 4; i++) {
            float p = fract(phase * 0.30 + float(i) * 0.25);
            float env = sin(p * PI);
            float alpha = env * env * 0.54 * energy;
            float swirl = phase * 1.15 - p * 2.2, turn = swirl * 0.7;
            float strain = 0.18 + 0.09 * env;
            float cs = cos(swirl), sn = sin(swirl), ct = cos(turn), st = sin(turn);
            float base = reach * (0.24 + p * 0.72);
            float ring = base * (1.0 + strain * (c2 * cs + s2 * sn) + 0.04 * (s4 * ct + c4 * st));
            // how far this pixel is from the crest: along the ray, less where the crest runs aslant of it
            float slope = base * (2.0 * strain * (c2 * sn - s2 * cs) + 0.16 * (c4 * ct - s4 * st)) / max(ring, 1e-3);
            float off = abs(r - ring) / sqrt(1.0 + slope * slope);
            float g = clamp(((at.x + at.y) / (2.0 * base) + 1.0) * 0.5, 0.0, 1.0), m = 1.0 - abs(2.0 * g - 1.0);
            float ga = mix(alpha * 0.95, alpha * 0.62, m);
            vec3 col = mix(crest(i), crest(i + 1), m);
            float cover = 0.52 * (1.0 - smoothstep(wide - 0.5 * px, wide + 0.5 * px, off)) + 0.88 * (1.0 - smoothstep(fine - 0.5 * px, fine + 0.5 * px, off));
            light += vec4(col, 1.0) * ga * cover;
        }
    }
    fragColor = clamp(light, 0.0, 1.0) * qt_Opacity;
}
