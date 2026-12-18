// Aurora: four soft lobes of the accents and a ribbon across the diagonal over the darkest surface, woven with a
// gentle fold (static: nothing moves). It takes the launcher's ripple as a glow at the circle's edge, and only a
// share of a surface's veil (the manifest's "veilScale"), so its colours stay.
vec3 boostSat(vec3 c, float sat) {
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    return clamp(mix(vec3(l), c, sat), 0.0, 1.0);
}

vec4 atomMaterial(AtomMaterial m) {
    vec2 s = m.uv;
    float aspect = m.screen.x / max(m.screen.y, 1.0);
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
    vec3 a = boostSat(m.primary, 1.38), b = boostSat(m.secondary, 1.38), c3 = boostSat(m.tertiary, 1.38);
    float strength = m.light > 0.5 ? 0.38 : 0.48;
    vec3 c = m.base;
    c = mix(c, a, clamp(g1 * strength + ribbon * 0.16, 0.0, 0.64));
    c = mix(c, c3, clamp(g2 * strength * 0.96 + ribbon * 0.12, 0.0, 0.60));
    c = mix(c, b, clamp(g3 * strength * 0.84 + g4 * strength * 0.55, 0.0, 0.54));
    float top = smoothstep(0.75, 0.0, s.y) * (m.light > 0.5 ? 0.07 : 0.03);
    float vig = smoothstep(1.30, 0.22, length(w));
    c = mix(m.base, c, 0.64 + 0.36 * vig);
    c += mix(vec3(1.0), a, 0.4) * (ribbon * (m.light > 0.5 ? 0.09 : 0.08));
    return vec4(c + vec3(top) + vec3(m.ripple), 1.0);
}
