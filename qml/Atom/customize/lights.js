.pragma library
// How a keyboard's keys are lit, for its picture on the page (LitKeys.qml): what each effect does with a key. What the keyboards do themselves
// is theirs (bin/rgb.py).

// the rows of keys of a laptop's and of a desk keyboard, in key widths
var LAPTOP = [15, 14, 13, 12, 9], DESK = [17, 16, 16, 15, 11]
var MOVES = ["breathe", "pulse", "spectrum", "wave", "starlight", "reactive"]
function moves(effect) { return MOVES.indexOf(effect) >= 0 }

// Key at (`x`, `y`), both 0 to 1, at time `t` (0 to 1, over and over): -> { mix: how far from the first colour to the second, hue: its own colour's
// (none: null), on: how bright }. `n`: its number, so that no two of the scattered ones go together
function key(effect, x, y, n, t) {
    const wave = Math.sin(2 * Math.PI * (t - x * 0.8 - y * 0.12)), own = (Math.sin(n * 127.1) * 43758.5) % 1, r = own < 0 ? own + 1 : own
    switch (effect) {
    case "gradient": case "two": return { mix: x, hue: null, on: 1 }
    case "wave": return { mix: 0, hue: (x + t) % 1, on: 1 }
    case "spectrum": return { mix: 0, hue: t, on: 1 }
    case "breathe": return { mix: x, hue: null, on: 0.22 + 0.78 * (0.5 - 0.5 * Math.cos(2 * Math.PI * t)) }
    case "pulse": return { mix: x, hue: null, on: 0.3 + 0.7 * (0.5 + 0.5 * wave) }
    case "starlight": return { mix: r, hue: null, on: 0.12 + 0.88 * Math.pow(0.5 + 0.5 * Math.sin(2 * Math.PI * (t + r)), 6) }
    case "reactive": { const since = (t + r) % 1; return { mix: x, hue: null, on: 0.14 + 0.86 * Math.max(0, 1 - since * 5) } }
    }
    return { mix: 0, hue: null, on: 1 }
}
