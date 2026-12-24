.pragma library
// The words for what every page of choices has in common, so it reads the same on each: the Theme page takes them from here
// (Words.use(chosen), Words.normal).

var normal = "Normal"       // the value something has by itself: where a slider rests, what Reset goes back to

// what choosing something is called, on its button and in the hints; `on`: it's the one in use already
function use(on) { return on ? "In use" : "Use" }

// a size, counted from what's normal
function times(v) { return Number(v).toFixed(2) + "×" }

// a bar style's shapes (its options' values): the corners, the room between the groups; and what they're like
var shapes = { square: ["Square", "Straight corners."], soft: ["Soft", "A little round."], round: ["Round", "Rounder still."], pill: ["Pill", "Round all the way."],
               tight: ["Tight", "The groups close together."], normal: [normal, "Some room between the groups."], wide: ["Airy", "The groups well apart."] }
function shape(v) { var s = String(v); return shapes[s] ? shapes[s][0] : s.charAt(0).toUpperCase() + s.slice(1) }
function shapeLine(v) { return shapes[v] ? shapes[v][1] : "" }
