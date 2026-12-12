// LiquidGlass in live mode (LiquidGlass.live): KWin draws the glass under the window (pkg/atom-glass),
// so the item itself draws nothing.
//
// Build (both files are committed; Qt loads the .qsb; Qt's default vertex stage, so its GLSL versions):
//   /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o liquid_glass_live.frag.qsb liquid_glass_live.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};
void main() {
    fragColor = vec4(0.0);
}
