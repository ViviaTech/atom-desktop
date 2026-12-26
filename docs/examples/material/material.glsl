// Ember. The screen's darkest surface, a little lighter towards the top, lit from the bottom edge by a glow that runs from
// one accent to the other across the screen. Its crest drifts slowly where Atom lets a material move (m.time stays 0 on
// the taskbar and under windows, where it rests as a calm gradient).
// What a material is handed and what it may do: qml/Atom/materials/README.md.
//   glow    how bright the glow gets (0: none)
//   height  how far up the screen it reaches
vec4 atomMaterial(AtomMaterial m) {
    vec2 s = m.uv;
    float aspect = m.screen.x / max(m.screen.y, 1.0);
    float drift = 0.035 * sin(m.time * 0.3 + s.x * 2.6 * aspect) * min(1.0, m.time);
    float rise = clamp((s.y - (1.0 - m.height) + drift) / max(m.height, 0.01), 0.0, 1.0);
    float glow = m.glow * rise * rise;
    vec3 c = mix(m.base, m.high, 0.3 * (1.0 - s.y));
    vec3 tint = mix(m.primary, m.tertiary, s.x);
    c = mix(c, tint, glow * 0.7);
    c += tint * glow * glow * 0.12;
    return vec4(c, 1.0);
}
