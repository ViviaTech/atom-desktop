.pragma library
// The islands style's interaction states: hover, expanded popup, attention, and the launcher jewel.
// Base material appearance is owned exclusively by the material shader (Atom Material / LiquidGlass); rest states
// draw zero extra body fill and zero shadow bleed-through so Clear, Blur, Sanded glass, Solid, Satin, Aurora, and
// Liquid glass match every other shell surface identically.
//   glass islands  { lift, fill, edge, glow, red? }
//                  fill = translucent interaction highlight alpha (0 at rest); edge = outline alpha on interaction
//                  states; glow = [size, drop, alpha] of a coloured halo (opaque / jewel only)
//   the jewel      { fill, edge, sheen, glow }  primary -> tertiary jewel-tone fill, edge, light, glow

// Free islands: zero fill at rest; subtle hover/expanded/attention plates and accent outline
var OVER = {
    normal:    { lift: 0,    fill: 0,    edge: 0,    glow: null },
    hovered:   { lift: 0.04, fill: 0.14, edge: 0.58, glow: null },
    expanded:  { lift: 0.06, fill: 0.22, edge: 0.85, glow: [14, 3, 0.26] },
    attention: { lift: 0.04, fill: 0.18, edge: 0.82, glow: [12, 3, 0.22], red: true }
}
// Docked islands: flush over the continuous docked material backdrop; clear at rest, subtle plate on interaction
var DOCK = {
    normal:    { lift: 0,    fill: 0,    edge: 0,    glow: null },
    hovered:   { lift: 0.06, fill: 0.16, edge: 0,    glow: null },
    expanded:  { lift: 0.08, fill: 0.24, edge: 0,    glow: null },
    attention: { lift: 0.04, fill: 0.18, edge: 0.78, glow: null, red: true }
}
var JEWEL_LIQUID = {
    normal:    { fill: 0.06, edge: 0,    sheen: 0.35, glow: 0.30 },
    hovered:   { fill: 0.22, edge: 0.65, sheen: 0.45, glow: 0.46 },
    expanded:  { fill: 0.36, edge: 0.90, sheen: 0.50, glow: 0.58 },
    attention: { fill: 0.24, edge: 0.85, sheen: 0.45, glow: 0.46 }
}
var JEWEL = {
    normal:    { fill: 0.86, edge: 0.60, sheen: 0.35, glow: 0.28 },
    hovered:   { fill: 0.94, edge: 0.85, sheen: 0.45, glow: 0.42 },
    expanded:  { fill: 0.98, edge: 0.95, sheen: 0.50, glow: 0.54 },
    attention: { fill: 0.94, edge: 0.90, sheen: 0.45, glow: 0.42 }
}

// which state an island shows: an open popup, then attention, then hover. Islands of several widgets have no
// states (they'd light up whole for the one widget hovered); the jewel always has them.
function state(alone, jewel, hovered, expanded, attention) {
    if (!alone && !jewel)
        return "normal"
    return expanded ? "expanded" : attention ? "attention" : hovered ? "hovered" : "normal"
}

function glass(material, st, docked) {
    return (docked ? DOCK : OVER)[st] || OVER.normal
}
// docked, the jewel keeps its jewel tone squared off without outward glow
function jewel(material, st, docked) {
    const j = (material === "liquid" ? JEWEL_LIQUID : JEWEL)[st] || JEWEL.normal
    return docked ? Object.assign({}, j, { glow: 0 }) : j
}
