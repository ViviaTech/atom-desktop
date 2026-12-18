// Neutrino's light in the top strip (Horizon.qml): a filament in the middle of the strip's black, three strands
// that lie together as one hot line in silence and ripple apart with a voice. The voice's loudness travels along
// it: the user's flows IN to the centre (the far ends hear it first), its own flows OUT from it (the centre speaks
// first), from a 16-step history of the talk level (h0..h3, 75 ms apart, newest first). While it thinks the strands
// twist slowly. A soft aura inside the strip follows the talk's energy; a faint echo lights the strip's rim below;
// two sparks run in from the corners when it wakes. Colours: the rim's (the wallpaper's top edge) around the
// centre, turning to its own colour (`prim`) while it speaks. Lengths are design px (a 2226 px wide screen with a
// 14 px strip) scaled by `wide` and `unit`. Premultiplied light (alpha = its brightest channel).
// Build (both files are committed; Qt loads the .qsb):
//   /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o horizon.frag.qsb horizon.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 boxSize;       // px: the screen's width x the strip's height
    float cx;           // px: the light's centre
    float spread;       // px: its half-length
    float level;        // 0..1+: how bright
    float presence;     // 0..1: how much a voice may move it
    float rin;          // 0..1: the voice flows in (the user's)
    float rout;         // 0..1: the voice flows out (its own)
    float twist;        // 0..1: thinking
    float energy;       // 0..1: the talk's energy (the aura)
    float hue;          // 0..1: its own colour
    float time;         // s (wraps at 20: every motion repeats whole within it)
    float unit;         // strip px per design px (the strip's height / 14)
    float wide;         // px per design px along the strip (the screen's width / 2226)
    float spark;        // px from the centre to each wake spark
    float sparkA;       // their strength
    float hcur;         // the talk level now
    float hphase;       // 0..1: how far into the history's current step
    vec4 h0;            // the talk level at each step, newest first
    vec4 h1;
    vec4 h2;
    vec4 h3;
    vec4 colL;          // the rim's colour left of the centre, at it, right of it (lifted into lights)
    vec4 colC;
    vec4 colR;
    vec4 prim;          // its own colour
    float overlay;      // 0 = over the desktop bezel strip, 1 = super-positioned over fullscreen content
};

const float HSTEP = 0.075;
const float TAU = 6.2831853;

float pick(vec4 v, float k) { return k < 0.5 ? v.x : (k < 1.5 ? v.y : (k < 2.5 ? v.z : v.w)); }
float hat(float i) {
    return i < 3.5 ? pick(h0, i) : (i < 7.5 ? pick(h1, i - 4.0) : (i < 11.5 ? pick(h2, i - 8.0)
         : (i < 15.5 ? pick(h3, i - 12.0) : 0.0)));
}
// the talk level d seconds ago
float talk(float d) {
    float u = d / HSTEP - hphase;
    if (u < 0.0)
        return mix(hcur, h0.x, clamp(d / max(hphase * HSTEP, 1e-4), 0.0, 1.0));
    float i = floor(u);
    return mix(hat(i), hat(i + 1.0), u - i);
}

void main() {
    vec2 p = qt_TexCoord0 * boxSize;
    float S = max(spread, 0.5);
    float dx = p.x - cx, ad = abs(dx);
    float ax = exp(-pow(ad / S, 2.8));                          // along the line: a flat top, soft ends
    float V = 420.0 * wide;                                     // how fast the loudness travels (px/s)
    float eIn = rin > 0.01 ? talk(max(0.0, 1.45 * S - ad) / V) : 0.0;
    float eOut = rout > 0.01 ? talk(ad / V) : 0.0;
    float breathe = 1.0 + 0.14 * twist * sin(TAU * 0.6 * time); // gentle living pulse while thinking/working
    float ix = ax * (level * breathe + (0.75 * rin * eIn + 0.85 * rout * eOut) * presence);

    // three strands: a carrier wave travelling in or out (a point source at the centre, smoothed), and a twist
    float r = sqrt(dx * dx + 400.0 * wide * wide), taper = sqrt(ax);
    float kk = TAU / (140.0 * wide), om = TAU * 1.6, kt = TAU / (150.0 * wide), ot = TAU * 0.45;
    float aIn = 3.9 * unit * rin * eIn * taper * presence;
    float aOut = 4.1 * unit * rout * eOut * taper * presence;
    float aTw = 2.7 * unit * twist * taper;
    float yc = mix((boxSize.y - unit) * 0.5, 8.5 * unit, overlay);
    float sig = 1.05 * unit;
    float y = p.y;
    float line = 0.0;
    for (int s = 0; s < 3; s++) {
        float ph = float(s) * 2.0943951;
        float off = aIn * sin(kk * r + om * time + ph) + aOut * sin(kk * r - om * time + ph)
                  + aTw * sin(kt * dx + ot * time + ph);
        float a = (y - yc - off) / sig;
        float e = exp(-a * a);
        line += (s == 0 ? 0.68 : 0.55) * e;
    }

    float inBezel = mix(
        clamp((boxSize.y - 0.5 * unit - y) / (1.5 * unit), 0.0, 1.0),
        clamp((boxSize.y - y) / (2.4 * unit), 0.0, 1.0),
        overlay
    );
    float inner = 0.52 * exp(-abs(y - yc) / (2.8 * unit)) * inBezel;
    float aura = exp(-abs(y - yc) / (5.2 * unit)) * inBezel;
    float au = exp(-pow(ad / (1.95 * S), 2.0)) * (0.28 + 0.62 * energy) * presence;
    float ey = (y - (boxSize.y - 0.6 * unit)) / (0.65 * unit);
    float echo = 0.36 * (1.0 - overlay) * exp(-ey * ey);        // caught by the desktop strip's rim below
    float fy = (y - yc) / (1.35 * unit);
    float grow = exp(-fy * fy) + 0.45 * inner;

    float g = 0.0;                                              // the wake's two sparks
    if (sparkA > 0.001) {
        float e1 = (p.x - (cx - spark)) / (76.0 * wide), e2 = (p.x - (cx + spark)) / (76.0 * wide);
        g = sparkA * 1.35 * (exp(-e1 * e1) + exp(-e2 * e2));
    }

    float l = (line + inner + echo) * ix + aura * au + grow * g;
    float wm = min(1.0, 0.72 * line * min(1.0, ix) + 0.85 * grow * g);      // a hotter, whiter core
    float f = clamp(dx / (0.2 * boxSize.x), -1.0, 1.0);
    vec3 c = f < 0.0 ? mix(colC.rgb, colL.rgb, -f) : mix(colC.rgb, colR.rgb, f);
    c = mix(c, prim.rgb, 0.78 * hue);
    vec3 col = min(vec3(1.0), (c + (vec3(1.0) - c) * wm) * l);
    float lightA = max(col.r, max(col.g, col.b));

    // In fullscreen (overlay = 1, no black bar behind it), add a soft localized dark contrast halo ONLY
    // directly beneath the filament and wake sparks so the light stays vivid even over bright/white video.
    float backA = 0.0;
    if (overlay > 0.001) {
        float backCore = exp(-pow(ad / (1.30 * S), 2.4))
                       * exp(-pow((y - yc) / (4.2 * unit), 2.0))
                       * clamp(level * 1.05, 0.0, 1.0);
        float backSpark = 0.0;
        if (sparkA > 0.001) {
            float b1 = (p.x - (cx - spark)) / (92.0 * wide), b2 = (p.x - (cx + spark)) / (92.0 * wide);
            backSpark = sparkA * (exp(-b1 * b1) + exp(-b2 * b2))
                      * exp(-pow((y - yc) / (4.0 * unit), 2.0));
        }
        backA = overlay * clamp(0.80 * max(backCore, backSpark), 0.0, 0.84) * inBezel;
    }
    float outA = lightA + backA * (1.0 - lightA);
    fragColor = vec4(col, outA) * qt_Opacity;
}
