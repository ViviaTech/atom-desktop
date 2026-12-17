// Clear: the screen's wallpaper itself, sharp.
vec4 atomMaterial(AtomMaterial m) {
    return vec4(atomWallpaper(m.uv), 1.0);
}
