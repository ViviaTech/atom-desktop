.pragma library
// The words for what every page of choices has in common, so it reads the same on each: the Theme page takes them from here
// (Words.use(chosen), Words.normal).

var normal = "Normal"       // the value something has by itself: where a slider rests, what Reset goes back to

// what choosing something is called, on its button and in the hints; `on`: it's the one in use already
function use(on) { return on ? "In use" : "Use" }
