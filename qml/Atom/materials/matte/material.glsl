// Sanded glass: the screen's wallpaper, frosted (and the manifest's fine grain over it).
vec4 atomMaterial(AtomMaterial m) {
    return vec4(atomFrost(m.uv), 1.0);
}
