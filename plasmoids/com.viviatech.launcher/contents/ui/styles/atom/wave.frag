// The atom as a wave (Wave.qml; the Atom lab's round 3, the user's pick 2027-01-02): an electron's orbit is a standing wave. Each ring is a handful of fine strands swinging
// between still points, a loop for every item (or a few); the ring you're on opens around the item in focus (that loop is the lens), and
// everywhere else it lies down into a line. In the middle a ball of glass, lit by the focus's colour from below and from the focus's side.
// Build (both files are committed; Qt loads the .qsb):
//   /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o wave.frag.qsb wave.frag
// Everything is in design px (u = one of them on the screen), so it's drawn the same at any size.
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float reach;            // half the box
    float u;
    float t;                // seconds, round and round (2 pi / 0.55 of them)
    float lens;             // the focus's angle (radians, clockwise from 3 o'clock)
    float loopMax;          // how far the loop you're on opens, either way
    float orb;              // the ball's radius
    float glow;             // its light's opacity (the opening)
    vec4 radii;             // each ring's radius; 0 = no ring
    vec4 lits;              // 1 = the one you're on
    vec4 shows;             // opacity
    vec4 counts;            // loops round it
    vec4 turns;             // how far it has turned, in loops
    vec4 col;               // the focus's colour
    vec4 pri;               // the accent
    vec4 ink;               // the text's
    vec4 veil;              // the page's ground; a: 1 on a light theme
};

const float PI = 3.14159265;
vec3 glowing;
float solid;

void under(vec3 c, float a) { glowing += c * a * (1.0 - solid); solid += a * (1.0 - solid); }

void ring(vec2 d, float r, float th, float R, float lit, float show, float n, float turn, float i) {
    float y = r - R;
    if (R < 1.0 || show < 0.004 || abs(y) > loopMax + 34.0) return;
    bool light = veil.a > 0.5;
    float a = lit * lit * (3.0 - 2.0 * lit), st = 2.0 * PI / n;
    float ph = (PI - th) / st + turn, here = (PI - lens) / st + turn;
    float du = (mod(th - lens + PI, 2.0 * PI) - PI) / st, dl = mod(floor(ph + 0.5) - here + n * 0.5, n) - n * 0.5;
    float open = exp(-dl * dl * 1.5), wide = mix(2.5, 8.0 + (loopMax - 8.0) * open, a);
    float near = exp(-du * du * 0.16) * a, back = 0.5 + 0.5 * cos(du * st);

    // the loop's outline: rounder where it's open; its slope held, so the strands stay as fine where two loops meet
    float w = cos(PI * ph), slope = PI * sin(PI * ph) / st / max(r, 1.0), fat = mix(1.0, 0.62, open * a), aw = max(abs(w), 0.004);
    slope = clamp(slope * fat * pow(aw, fat - 1.0), -3.0 / wide, 3.0 / wide);
    w = sign(w) * pow(aw, fat);

    float fine = max(0.0, 0.8 / u - 0.8), sum = 0.0, soft = 0.0;      // (never thinner than the screen's own pixels)
    for (int k = 0; k < 6; k++) {
        float g = wide * cos(t * 0.55 + float(k) * 0.5235988 + i), dd = abs(y - g * w) / sqrt(1.0 + g * g * slope * slope), e = y - g * w;
        sum += (1.0 - smoothstep(0.35, 1.5 + fine, dd)) * mix(0.42, 0.30, open * a);
        soft += exp(-e * e / 42.0) * 0.06;
    }
    // the outline itself holds still: where you are it stands round the item
    float e = abs(y) - wide * abs(w), dd = abs(e) / sqrt(1.0 + wide * wide * slope * slope);
    sum += (1.0 - smoothstep(0.5, 1.7 + 0.7 * open * a + fine, dd)) * mix(0.5, 1.0, open);
    soft += exp(-e * e / 90.0) * mix(0.06, 0.20, exp(-du * du * 1.5) * a);

    float line = mix(0.40, mix(0.46, 1.0, near) * mix(0.85, 1.0, back), a);
    vec3 tone = mix(mix(ink.rgb, pri.rgb, 0.35), mix(mix(pri.rgb, ink.rgb, 0.4), mix(col.rgb, vec3(1.0), light ? 0.0 : 0.55), near * (light ? 0.8 : 0.62)), a);
    under(mix(col.rgb, pri.rgb, 0.4), (1.0 - smoothstep(-18.0, 1.0, e)) * open * a * (light ? 0.30 : 0.26) * show);
    under(tone, clamp(min(sum, 1.0) * line + soft * line * mix(0.5, 1.5, near), 0.0, 1.0) * show);
}

void main() {
    vec2 d = (qt_TexCoord0 * 2.0 - 1.0) * reach;
    float r = length(d), th = atan(d.y, d.x);
    bool light = veil.a > 0.5;
    glowing = vec3(0.0); solid = 0.0;
    ring(d, r, th, radii.x, lits.x, shows.x, counts.x, turns.x, 0.0);
    ring(d, r, th, radii.y, lits.y, shows.y, counts.y, turns.y, 1.0);
    ring(d, r, th, radii.z, lits.z, shows.z, counts.z, turns.z, 2.0);
    ring(d, r, th, radii.w, lits.w, shows.w, counts.w, turns.w, 3.0);

    // the ball
    vec2 e = d / orb;
    float l = r / orb;
    if (l > 1.0) under(col.rgb, exp(-(l - 1.0) * 3.2) * 0.30 * glow);
    float m = (1.0 - smoothstep(1.0 - 1.2 / orb, 1.0 + 1.2 / orb, l)) * glow;
    if (m > 0.0) {
        float z = sqrt(max(0.0, 1.0 - l * l)), fres = pow(1.0 - z, 2.6), pool = exp(-dot(e - vec2(0.0, 0.78), e - vec2(0.0, 0.78)) * 2.4);
        float lit = 0.5 + 0.5 * dot(normalize(e + 0.001), vec2(cos(lens), sin(lens)));
        vec3 b = mix(mix(veil.rgb, col.rgb, light ? 0.22 : 0.10), col.rgb, pool * 0.8);
        b = mix(b, mix(col.rgb, vec3(1.0), 0.55), fres * (0.25 + 0.75 * lit) * 0.85);
        float gloss = 1.0 - smoothstep(0.0, 0.62, length((e - vec2(-0.16, -0.60)) * vec2(0.85, 2.1)));
        b += gloss * gloss * (light ? 0.30 : 0.15);
        float ga = mix(0.82, 0.97, fres);
        glowing = mix(glowing, b * ga, m);
        solid = mix(solid, ga, m);
    }
    if (solid < 0.002) { fragColor = vec4(0.0); return; }
    glowing += (fract(sin(dot(qt_TexCoord0 * 4096.0, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0 * solid;
    fragColor = vec4(clamp(glowing, 0.0, 1.0), clamp(solid, 0.0, 1.0)) * qt_Opacity;
}
