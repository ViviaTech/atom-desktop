// The lock screen's time cut out of the picture: the digits' shape filled with ink that thins out downward, gone where
// the wallpaper's foreground (`near`, atom/lock.py's mask for the whole screen) stands in front.
// Build (both files are committed; Qt loads the .qsb):
//   /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o cut.frag.qsb cut.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float cut;          // 1: there is a foreground
    float thin;         // the ink's alpha at its thinnest
    vec2 fall;          // where the ink starts and where it's thinnest, shares of this item's height
    vec4 ink;
    vec4 part;          // this item on the screen, shares: x, y, w, h
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D near;

void main() {
    vec2 uv = qt_TexCoord0;
    float y = clamp((uv.y - fall.x) / max(fall.y - fall.x, 0.0001), 0.0, 1.0);
    float mid = mix(0.95, thin, 0.42);
    float g = y < 0.6 ? mix(0.95, mid, y / 0.6) : mix(mid, thin, (y - 0.6) / 0.4);
    float a = texture(source, uv).a * g * ink.a * (1.0 - cut * texture(near, part.xy + uv * part.zw).a) * qt_Opacity;
    fragColor = vec4(ink.rgb * a, a);
}
