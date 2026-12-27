// LiquidGlass in live mode (LiquidGlass.live): KWin draws the glass under the window (pkg/atom-glass),
// so the item itself draws nothing.
//
// Its vertex stage is the other one's (liquid_glass.vert), in the same GLSL versions: Qt loads the two stages one after the other, and a
// frame drawn in between, as the glass goes live or stops, has to find a pair that links. It has no block of its own, which would have to
// match that one's.
//
// Build (both files are committed; Qt loads the .qsb):
//   /usr/lib/qt6/bin/qsb --glsl "300 es,150,330" --hlsl 50 --msl 12 -o liquid_glass_live.frag.qsb liquid_glass_live.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
void main() {
    fragColor = vec4(0.0);
}
