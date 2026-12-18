.pragma library
// The islands style's states, the same numbers atom/panel.py gave Panel Colorizer (island_style, launcher_style):
// keep them in step until P3 removes Colorizer, then this is the only copy.
//   glass islands  [lift, fill, edge, sheen, glow]  body = background lifted to white by .02 + lift and 3 % of the
//                  island's accent, at fill x keep (keep: how much body a material leaves: .06 over Atom's materials,
//                  .42 for Blur); edge = outline alpha (the accent; attention: red); sheen = the white top line; glow
//                  = [size, drop, alpha] of a coloured halo (null: the neutral drop shadow, alpha `shade`)
//   the jewel      [fill, edge, sheen, glow]  a primary -> tertiary jewel-tone fill, its edge, its light, its glow

var KEEP = { clear: 0.42 }                      // anything else: 0.06
function keep(material) { return KEEP[material] !== undefined ? KEEP[material] : 0.06 }

// over a drawn material (every material but Blur): clear at rest, lit up by the states
var OVER = {
    normal:    { lift: 0,    fill: 0.76, edge: 0,    sheen: 0, glow: null,          shade: [0.42, 0.22] },
    hovered:   { lift: 0.03, fill: 2.2,  edge: 0.55, sheen: 0, glow: null,          shade: [0.44, 0.24] },
    expanded:  { lift: 0.05, fill: 3.2,  edge: 0.85, sheen: 0, glow: [14, 3, 0.26], shade: null },
    attention: { lift: 0.03, fill: 2.6,  edge: 0.78, sheen: 0, glow: [12, 3, 0.22], shade: null, red: true }
}
// Blur: the body is the island (over KWin's blur)
var BLUR = {
    normal:    { lift: 0,     fill: 0.76, edge: 0.26, sheen: 0.07, glow: null,          shade: [0.38, 0.16] },
    hovered:   { lift: 0.025, fill: 0.8,  edge: 0.55, sheen: 0.10, glow: null,          shade: [0.38, 0.16] },
    expanded:  { lift: 0.04,  fill: 0.82, edge: 0.85, sheen: 0.12, glow: [14, 3, 0.24], shade: null },
    attention: { lift: 0.02,  fill: 0.8,  edge: 0.75, sheen: 0.08, glow: [12, 3, 0.2],  shade: null, red: true }
}
// docked: the islands flattened into the floor, clear at rest; a faint plate for hover and an open popup, a red edge
// for attention (body fill not scaled by keep: the floor is under it)
var DOCK = {
    normal:    { lift: 0,    fill: 0,    edge: 0,    sheen: 0, glow: null, shade: [0, 0] },
    hovered:   { lift: 0.06, fill: 0.55, edge: 0,    sheen: 0, glow: null, shade: [0, 0] },
    expanded:  { lift: 0.08, fill: 0.7,  edge: 0,    sheen: 0, glow: null, shade: [0, 0] },
    attention: { lift: 0.04, fill: 0.5,  edge: 0.75, sheen: 0, glow: null, shade: [0, 0], red: true }
}
var JEWEL_LIQUID = {
    normal:    { fill: 0.04, edge: 0,    sheen: 0.35, glow: 0.32 },
    hovered:   { fill: 0.22, edge: 0.65, sheen: 0.45, glow: 0.48 },
    expanded:  { fill: 0.36, edge: 0.90, sheen: 0.5,  glow: 0.60 },
    attention: { fill: 0.24, edge: 0.85, sheen: 0.45, glow: 0.48 }
}
var JEWEL = {
    normal:    { fill: 0.86, edge: 0.6,  sheen: 0.35, glow: 0.30 },
    hovered:   { fill: 0.94, edge: 0.85, sheen: 0.45, glow: 0.45 },
    expanded:  { fill: 0.98, edge: 0.95, sheen: 0.5,  glow: 0.58 },
    attention: { fill: 0.94, edge: 0.9,  sheen: 0.45, glow: 0.45 }
}

// which state an island shows: an open popup, then attention, then hover. Islands of several widgets have no
// states (they'd light up whole for the one widget hovered); the jewel always has them.
function state(alone, jewel, hovered, expanded, attention) {
    if (!alone && !jewel)
        return "normal"
    return expanded ? "expanded" : attention ? "attention" : hovered ? "hovered" : "normal"
}

function glass(material, st, docked) {
    return (docked ? DOCK : material === "clear" ? BLUR : OVER)[st] || OVER.normal
}
// docked, the jewel stays the jewel (JEWEL's fill and edge in every material: the tinted glass is gone), squared
// off and without its glow
function jewel(material, st, docked) {
    const j = (material === "liquid" && !docked ? JEWEL_LIQUID : JEWEL)[st] || JEWEL.normal
    return docked ? Object.assign({}, j, { glow: 0 }) : j
}
