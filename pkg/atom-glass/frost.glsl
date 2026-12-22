// The frost of a big glass, drawn ahead by KWin's effect (src/frost.h says how) in the glass's own space: what lies
// behind, bent as the glass bends it, gathered on a grid of 1, 2, 4... device px and blurred there. glass_shader.py puts
// this in the glass's shader in place of liquid_glass.frag's own two functions; the shader that draws the frost is the
// same one with the main() at the end here in place of the glass's.
uniform sampler2D frostTex;     // the frost: colour x how much of the glass is there, and that
uniform vec4 atomFrost;         // where it is: texels per u, the texel it starts at, 1 = there is one
uniform vec2 atomFrostSize;     // the texture's size (texels)

vec4 frostRead(vec2 d) { return texture(frostTex, (d * atomFrost.x - atomFrost.yz) / atomFrostSize); }
vec3 lensFrost(vec2 p, float sigma) {
    return atomFrost.w > 0.5 ? frostRead(p).rgb : frosted(p, sigma);
}
vec3 radialFrost(vec2 q, float dq, float sigma) {
    if (atomFrost.w < 0.5) return frostedRadial(q, dq, sigma);
    vec4 c = frostRead(center + q);
    return c.rgb / max(c.a, 1e-3);
}
// @main
uniform int atomStage;          // 0: gather what shows through; 1: blur it across; 2: and down
uniform int atomPoints;         // so many points across a texel (1, 2, 3) ...
uniform float atomLod;          // ... each from this mip level
uniform float atomSigma;        // the blur's deviation (texels)
uniform int atomReach;          // how far its taps go (texels, even)

void main() {
    vec2 d = (gl_FragCoord.xy + atomFrost.yz) / atomFrost.x;    // this texel's middle, a point of the item (u)
    vec2 local = d - center;
    if (atomStage == 0) {
        // Points across the texel. A card's are each bent on their own, and left out where they fall outside the glass;
        // a lens bends the frosted picture: nothing to bend yet, and it takes in what lies around.
        float apart = (atomPoints == 2 ? 0.75 : 0.5) / atomFrost.x, total = 0.0;
        vec4 sum = vec4(0.0);
        for (int i = 0; i < atomPoints * atomPoints; i++) {
            vec2 at = vec2(float(i % atomPoints), float(i / atomPoints)) - 0.5 * float(atomPoints - 1);
            float w = (2.0 - abs(at.x)) * (2.0 - abs(at.y));    // (three across: 1 2 1)
            vec2 t = local + apart * at;
            float dt = bendMode < 0.5 ? 0.0 : shape(t);
            vec2 bend = bendMode < 0.5 ? vec2(0.0) : radialBend(t, dt);
            if (dt <= 0.0) sum += vec4(backdrop(toUv(center + t + bend), atomLod), 1.0) * w;
            total += w;
        }
        fragColor = sum / total;
        return;
    }
    float sigma = atomSigma;
    if (bendMode > 0.5 && frostEdge != 1.0) sigma *= mix(1.0, frostEdge, pow(radialRatio(shape(local)), 1.3));
    float k = -0.5 / (sigma * sigma);
    vec2 at = gl_FragCoord.xy / atomFrostSize;
    vec2 along = (atomStage == 1 ? vec2(1.0, 0.0) : vec2(0.0, 1.0)) / atomFrostSize;
    vec4 sum = texture(frostTex, at);
    float total = 1.0;
    // (two texels per read, between them at their shares)
    for (int i = 1; i <= atomReach; i += 2) {
        float a = float(i), near = exp(k * a * a), far = exp(k * (a + 1.0) * (a + 1.0));
        float w = near + far;
        vec2 off = along * (a + far / w);
        sum += (texture(frostTex, at + off) + texture(frostTex, at - off)) * w;
        total += 2.0 * w;
    }
    fragColor = sum / total;
}
