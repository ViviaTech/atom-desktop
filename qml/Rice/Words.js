.pragma library
// The words for what every page of choices has in common, so it reads the same on each: the Customize page takes them from here
// (Words.use(chosen), Words.normal).

var normal = "Normal"       // the value something has by itself: where a slider rests, what Reset goes back to

// what choosing something is called, on its button and in the hints; `on`: it's the one in use already
function use(on) { return on ? "In use" : "Use" }

// a size, counted from what's normal
function times(v) { return Number(v).toFixed(2) + "×" }

// what a bar style's shapes are like (its options' values): the corners, the room between the groups
var shapes = { square: "Straight corners.", soft: "A little round.", round: "Rounder still.", pill: "Round all the way.",
               tight: "The groups close together.", normal: "Some room between the groups.", wide: "The groups well apart." }
function shapeLine(v) { return shapes[v] || "" }
