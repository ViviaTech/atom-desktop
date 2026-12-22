// The screen's own colours, for what Atom's KWin effect draws (src/screen.h works the numbers out): the glass and the
// materials are worked out in sRGB, whatever the frame is stored in (HDR, wide colours, a screen KWin dims).
// glass_shader.py puts this in the glass's shader in place of liquid_glass.frag's own two functions, and
// material_shader.py after every material's.
uniform float atomWhite;        // sRGB's white as the frame stores it (1: an ordinary screen)
uniform vec2 atomRange;         // the darkest and brightest the glass goes, white = 1
uniform float atomWide;         // 1: the frame's primaries aren't sRGB's
uniform mat4 atomToSrgb;        // linear light, white = 1
uniform mat4 atomFromSrgb;

// (a colour outside sRGB has parts below 0)
vec3 atomPower(vec3 c, float by) { return sign(c) * pow(abs(c), vec3(by)); }
vec3 fromScreen(vec3 c) {
    c /= atomWhite;
    if (atomWide > 0.5) c = atomPower(mat3(atomToSrgb) * atomPower(c, 2.2), 1.0 / 2.2);
    return clamp(c, atomRange.x, atomRange.y);
}
vec3 toScreen(vec3 c) {
    c = clamp(c, atomRange.x, atomRange.y);
    if (atomWide > 0.5) c = atomPower(max(mat3(atomFromSrgb) * atomPower(c, 2.2), 0.0), 1.0 / 2.2);
    return c * atomWhite;
}
