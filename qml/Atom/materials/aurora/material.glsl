// Aurora: four soft lobes of the accents and a ribbon across the diagonal over the darkest surface, woven with a
// gentle fold (static: nothing moves). It takes the launcher's ripple as a glow at the circle's edge, and only a
// share of a surface's veil (the manifest's "veilScale"), so its colours stay. On a dark palette the whole of it is
// brought down until its brightest spot leaves text readable (tests/test_materials.py measures it); "glow" is how
// bright that is.
const vec3 AURORA_LUMA = vec3(0.2126, 0.7152, 0.0722);

vec3 boostSat(vec3 c, float sat) {
    return clamp(mix(vec3(dot(c, AURORA_LUMA)), c, sat), 0.0, 1.0);
}

vec3 auroraField(AtomMaterial m, vec2 s, float ar, vec3 a, vec3 b, vec3 c3) {
    vec2 w = vec2((s.x - 0.5) * ar, s.y - 0.5);
    vec2 q = w + vec2(sin(w.y * 3.1 + w.x * 1.4) * 0.10, cos(w.x * 2.6 - w.y * 1.7) * 0.09);
    vec2 d1 = (q - vec2(0.42, -0.26)) * vec2(0.85, 1.25);
    vec2 d2 = (q - vec2(-0.46, 0.30)) * vec2(0.80, 1.20);
    vec2 d3 = (q - vec2(-0.22, -0.34)) * vec2(0.95, 1.30);
    vec2 d4 = (q - vec2(0.32, 0.36)) * vec2(0.90, 1.35);
    float g1 = exp(-dot(d1, d1) * 2.35);
    float g2 = exp(-dot(d2, d2) * 2.15);
    float g3 = exp(-dot(d3, d3) * 2.50);
    float g4 = exp(-dot(d4, d4) * 2.80);
    float r = (q.y + q.x * 0.44 - sin(q.x * 2.4) * 0.16) * 3.1;
    float ribbon = exp(-r * r);
    float strength = m.light > 0.5 ? 0.38 : 0.48;
    vec3 c = m.base;
    c = mix(c, a, clamp(g1 * strength + ribbon * 0.16, 0.0, 0.64));
    c = mix(c, c3, clamp(g2 * strength * 0.96 + ribbon * 0.12, 0.0, 0.60));
    c = mix(c, b, clamp(g3 * strength * 0.84 + g4 * strength * 0.55, 0.0, 0.54));
    float vig = smoothstep(1.30, 0.22, length(w));
    c = mix(m.base, c, 0.64 + 0.36 * vig);
    c += mix(vec3(1.0), a, 0.4) * (ribbon * (m.light > 0.5 ? 0.09 : 0.08));
    return c + vec3(smoothstep(0.75, 0.0, s.y) * (m.light > 0.5 ? 0.07 : 0.03));
}

// Dark-mode peak at s = (0.575, 0.35): for ar = min(aspect, 2.0) in [0, 2], length(w) < 0.22 so vig == 1.0
// and none of the lobe clamps saturate, making peak an exact linear combination of (base, a, c3, b, 1) whose
// weights depend only on ar. Degree-3 Chebyshev fit in u = ar - 1.0 matches auroraField() to < 1e-5 across [0, 2].
vec3 auroraDarkPeak(vec3 base, vec3 a, vec3 b, vec3 c3, float ar) {
    float u = ar - 1.0;
    vec4 k = ((vec4(-0.0000385, -0.0000716,  0.0000768,  0.0000424) * u
             + vec4( 0.0015206,  0.0024900,  0.0001580, -0.0042181)) * u
             + vec4(-0.0022675,  0.0310370, -0.0144999, -0.0143773)) * u
             + vec4( 0.2293062,  0.2438032,  0.2173023,  0.3402486);
    float kc = (-0.0000744 * u - 0.0001511) * u + 0.0624883;
    return base * k.x + a * k.y + c3 * k.z + b * k.w + vec3(kc);
}

float auroraLight(vec3 c) { return sqrt(dot(c * c, AURORA_LUMA)); }      // (about the square root of its luminance)

vec4 atomMaterial(AtomMaterial m) {
    float ar = clamp(m.screen.x / max(m.screen.y, 1.0), 0.0, 2.0);
    vec3 a = boostSat(m.primary, 1.38);
    vec3 b = boostSat(m.secondary, 1.38);
    vec3 c3 = boostSat(m.tertiary, 1.38);
    vec3 c = auroraField(m, m.uv, ar, a, b, c3);
    if (m.light < 0.5) {
        vec3 peak = auroraDarkPeak(m.base, a, b, c3, ar);                // (its brightest spot, whatever the colours)
        float most = 0.32 * m.glow;
        float sat = mix(1.25, 1.0, min(1.0, most / max(auroraLight(peak), 0.01)));      // (darker, so a little richer)
        c = boostSat(c, sat) * min(1.0, most / max(auroraLight(boostSat(peak, sat)), 0.01));
    }
    return vec4(c + vec3(m.ripple), 1.0);
}
