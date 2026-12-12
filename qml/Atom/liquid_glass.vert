// Atom's Liquid Glass: the vertex stage (Qt's default one, plus the same uniform block as liquid_glass.frag).
// Built with the fragment's GLSL versions: Qt's own default vertex shader has only GLSL ES 100, the fragment
// needs 300 es (textureLod, fwidth), and a pipeline with no ES version in common fails to link on OpenGL ES.
// The block must stay identical to the fragment's (tests/test_liquid_glass.py checks it).
//
// Build (both files are committed; Qt loads the .qsb):
//   /usr/lib/qt6/bin/qsb --glsl "300 es,150,330" --hlsl 50 --msl 12 -o liquid_glass.vert.qsb liquid_glass.vert
#version 440

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // Where things are
    vec2 itemSize;          // this item (logical px)
    vec2 itemPos;           // its top-left on the screen (logical px): where the backdrop is read
    float unit;             // logical px per u
    float dpr;              // device px per logical px
    vec2 center;            // the body's centre, from the item's top-left (u)
    vec2 halfSize;          // the body's half size (u)
    vec4 corners;           // corner radii: top left, top right, bottom right, bottom left (u)
    vec4 fieldCorners;      // the radii the lens's bend follows: at least as round as `band` (u)
    float bevel;            // width of the lit bevel (u)
    float band;             // width of the band that bends, when it must not follow the corners (u; 0 = it does)
    // What shows through
    float bendMode;         // 0 = lens, 1 = radial, 2 = tinted (no backdrop: the tint's colour)
    float refraction;       // lens: the pull at the rim (u)
    float magnify;          // lens: magnification of the middle (0 = none)
    float dispersion;       // how far apart the colours are read along the bend
    float blurCenter;       // lens: blur in the middle, in mip levels at the reference density
    float blurEdge;         // ... and at the rim
    vec2 radial;            // radial: the pull at the rim, per axis (u)
    float bendCurve;        // falloff of the bend from the rim inwards (an exponent)
    float edgeBand;         // how far in the bend reaches (x bevel; radial: x the shorter half / 0.35)
    float frostBlur;        // frost: gaussian deviation (u; 0 = sharp)
    float frostEdge;        // x the frost at the rim
    float frostMix;         // how much of the frost shows over the sharp bend
    float saturation;       // vibrancy of what shows through
    vec4 tint;              // tint colour (rgb) and how much of it covers the glass (a)
    float edgeClear;        // tinted: how much the rim thins towards the page colour
    vec4 surface;           // the page under it all (rgb): where the pictures are empty
    // Light
    float rim;              // rim light
    float rimWidth;         // x its line's width
    float fresnel;          // fresnel glow on the lit side
    float inner;            // inner shading
    float topReflection;    // the darker top reflection
    float topBase;          // ... its floor
    float caustic;          // warm light gathering inside the bottom edge
    vec2 lightDir;          // where the rim light leans to (a unit vector, y down)
    float lightMix;         // how much it leans (0 = the studio light alone)
    // The rim mirrors what surrounds the glass
    vec4 mirror;            // on the rim's line, in the band inside it, that band's depth (u), how much a darker neighbour dims
    vec4 seen;              // shares of the look's near, middle and far part, the gain
    vec2 bounce;            // the rim light's far side: its brightness, how much it takes the surroundings' colour
    float mirrorFall;       // how fast the picture fades from the rim inwards (an exponent)
    float mirrorSoft;       // the patch each point gathers (u)
    float mirrorReach;      // how far the rim's edge looks (u)
    vec2 underCount;        // from what difference the picture under the glass counts, and counts in full
    // Lines
    vec4 line;              // a line just inside the rim: rgb, alpha
    float lineSize;         // its width (u; 0 = none)
    vec4 outline;           // a line on the very edge: rgb, alpha
    float outlineSize;      // its width (u; 0 = none)
    // Drop shadow
    float shadowAmount;
    float shadowSoft;       // (u)
    float shadowOffset;     // (u, downwards)
    float shadowFlush;      // 1 = whole from the edge on
    // The pictures and where each lies on the screen (logical px)
    vec4 backRect;          // what lies behind the glass (mipmapped)
    vec4 aroundRect;        // what surrounds it, for the mirror (mipmapped; may be the same picture)
};

out gl_PerVertex { vec4 gl_Position; };

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = qt_Matrix * qt_Vertex;
}
