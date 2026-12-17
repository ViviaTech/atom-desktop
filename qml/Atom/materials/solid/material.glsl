// Solid: the palette's tonal gradient down the screen (the top a little towards the primary, the middle between
// the darkest and a high surface, the bottom towards the tertiary), a soft tone across it (primary on the left,
// tertiary on the right) and a light over the screen's upper part.
vec4 atomMaterial(AtomMaterial m) {
    vec2 s = m.uv;
    float L = m.light;
    vec3 top = mix(m.high, m.primary, mix(0.10, 0.08, L));
    vec3 mid = mix(m.base, m.high, mix(0.34, 0.50, L));
    vec3 bot = mix(m.base, m.tertiary, mix(0.05, 0.06, L));
    vec3 c = s.y < 0.55 ? mix(top, mid, s.y / 0.55) : mix(mid, bot, (s.y - 0.55) / 0.45);
    c = mix(c, mix(m.primary, m.tertiary, s.x), mix(mix(0.08, 0.06, L), mix(0.06, 0.05, L), s.x));
    float reach = 0.36;
    float light = mix(0.045, 0.16, L);
    return vec4(mix(c, vec3(1.0), light * max(0.0, 1.0 - s.y / reach)), 1.0);
}
