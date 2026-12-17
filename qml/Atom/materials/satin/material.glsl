// Satin: Solid's tonal gradient with a brighter, longer light over the screen's upper part (and fine grain: the
// manifest's "grain").
vec4 atomMaterial(AtomMaterial m) {
    vec2 s = m.uv;
    float L = m.light;
    vec3 top = mix(m.high, m.primary, mix(0.10, 0.08, L));
    vec3 mid = mix(m.base, m.high, mix(0.34, 0.50, L));
    vec3 bot = mix(m.base, m.tertiary, mix(0.05, 0.06, L));
    vec3 c = s.y < 0.55 ? mix(top, mid, s.y / 0.55) : mix(mid, bot, (s.y - 0.55) / 0.45);
    c = mix(c, mix(m.primary, m.tertiary, s.x), mix(mix(0.08, 0.06, L), mix(0.06, 0.05, L), s.x));
    float reach = 0.48;
    float light = mix(0.08, 0.24, L);
    return vec4(mix(c, vec3(1.0), light * max(0.0, 1.0 - s.y / reach)), 1.0);
}
