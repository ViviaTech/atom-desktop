.pragma library
// The desktop in space (Stage.qml): where it stands for each place, the matrices that put it there, and which of KWin's windows
// belong to which layer. Numbers only, nothing of Qt Quick: tests/test_customize.py.

// ---- the layers, far to near ----
var LAYERS = ["wall", "desktop", "taskbar", "windows", "launcher", "panels", "pointer"]
var STEP = 148          // from one to the next while they're apart

// The poses were drawn on 2226 x 1252 (a 27" 1440p screen), and so they are written here; `o` is the screen they're for:
//   w, h      its size
//   room      { x, y, w, h }: what's free for the desktop when it lies flat beside a sheet
//   bare      nothing lies under the picture: it stands lower
//   free      { l, t, r, b }: what's free between the names on both sides, the line on top and the one below while the layers are apart (how much
//             those take goes by the words' size, not the screen's)
// A pose is { x, y, z, k: its size, rx, ry, rz, about: the line it leans about (down from its top), lift: between two layers }.
var W = 2226, H = 1252, ROOM = 1402
function pose(name, o) {
    const home = { x: 0, y: 0, z: 0, k: 1, rx: 0, ry: 0, rz: 0, about: 0, lift: 0 }
    if (!(o.w > 0) || !(o.h > 0) || !(o.room.w > 0) || !(o.room.h > 0)) return home       // (a window with no size yet)
    const s = Math.min(o.w / W, o.h / H), f = Math.min(W * s / o.w, H * s / o.h)
    const r = Math.min(1, o.room.w / (ROOM * s))         // (big sheets on a small screen: less room for it)
    const left = (o.w - W * s) / 2, top = (o.h - H * s) / 2
    const at = (x, y, k, rx, ry, rz, z, lift, q) => ({ x: left + x * s * q, y: top + y * s, z: z * s, k: k * f * q, rx: rx, ry: ry, rz: rz, about: 0, lift: lift * s / f })
    const flat = (rx, about) => {
        const k = Math.min(o.room.w / o.w, o.room.h / o.h)
        return { x: o.room.x + (o.room.w - o.w * k) / 2, y: o.room.y, z: 0, k: k, rx: rx, ry: 0, rz: 0, about: about, lift: STEP * s / f }
    }
    switch (name) {
    case "all": return between(at(592, 790, 0.5, 57, 0, -36, 0, STEP, 1), o)
    case "side": return at(214, 772, 0.43, 57, 0, -36, 0, STEP, r)
    case "open": return at(150, o.bare ? 274 : 172, 0.6, 6, -21, 0, -120, STEP, r)
    case "near": return at(236, 176, 0.52, 6, -21, 0, -120, STEP, r)          // (a little further off: what stands out is large)
    case "deep": return at(330, 226, 0.54, 7, -34, 0, -260, STEP, r)
    case "flat": return flat(0, 0)
    case "bar": return o.close ? Object.assign({}, home, { x: o.close.x, y: o.close.y, k: o.close.k }) : flat(0, 0)
    case "lean": return flat(24, o.h)
    case "lean2": return flat(-22, 0)
    }
    return home
}
// how far the layers reach while they're apart, whichever is lit: { l, r, t, b }
function reach(p, w, h) {
    const out = { l: Infinity, r: -Infinity, t: Infinity, b: -Infinity }
    for (const layer of LAYERS) {
        const m = matrix(p, depth(layer, "all", "", layer) * p.lift, w, h)
        for (const [x, y] of [[0, 0], [w, 0], [0, h], [w, h]]) {
            const at = spot(m, x, y)
            out.l = Math.min(out.l, at.x); out.r = Math.max(out.r, at.x); out.t = Math.min(out.t, at.y); out.b = Math.max(out.b, at.y)
        }
    }
    return out
}
// Pose p where it's clear of what's round it: aside if that's enough, else smaller too
function between(p, o) {
    const f = o.free
    if (!f || !(f.r > f.l) || !(f.b > f.t)) return p
    const into = (from, to, lo, hi) => to > hi ? hi - to : from < lo ? lo - from : 0
    for (let i = 0; i < 6; i++) {        // (seen in perspective it doesn't get smaller, or move, by just as much)
        const a = reach(p, o.w, o.h), q = Math.min(1, (f.r - f.l) / (a.r - a.l), (f.b - f.t) / (a.b - a.t)), x = (a.l + a.r) / 2, y = (a.t + a.b) / 2
        const w = (a.r - a.l) * q / 2, h = (a.b - a.t) * q / 2, by = into(x - w, x + w, f.l, f.r), down = into(y - h, y + h, f.t, f.b)
        if (q > 0.999 && Math.abs(by) + Math.abs(down) < 0.5) break
        p = Object.assign({}, p, { k: p.k * q, x: x + (p.x - x) * q + by, y: y + (p.y - y) * q + down })
    }
    return p
}
// Close by, at the edge the taskbar is on (pose "bar"): nearly as large as it is, the rest of the desktop cut off. `edge`; `box`: what's free, { l, t, r, b },
// px of the page; `sheet`: where the sheet begins; `there`: the size of the screen that's shown. -> { x, y, k: the pose, l, t, r, b: what's left of
// it, size: a px of that screen, here }
function close(edge, box, sheet, w, h, there) {
    const f = Math.min(w / there.w, h / there.h), cw = there.w * f, ch = there.h * f, ox = (w - cw) / 2, oy = (h - ch) / 2, side = edge === "left" || edge === "right"
    const k = side ? (box.b - box.t) / ch : (box.r - box.l) / cw, out = { k: k, l: box.l, t: box.t, r: box.r, b: box.b, size: k * f }
    out.x = edge === "right" ? sheet - (ox + cw) * k : box.l - ox * k
    out.y = edge === "bottom" ? box.b - (oy + ch) * k : box.t - oy * k
    if (edge === "right") out.r = sheet
    else if (side) out.r = Math.min(box.r, box.l + cw * k)
    if (edge === "bottom") out.t = Math.max(box.t, box.b - ch * k)
    if (edge === "top") out.b = Math.min(box.b, box.t + ch * k)
    return out
}
// ---- on the way from one to the other ----
// Each number goes to its aim like a thing let go in water: off at once, most of the way in the first fifth of a second, then ever slower
// (cubic-bezier(.16, 1, .3, 1) over 860 ms, as it was drawn). It knows only where it is and how fast it goes, so an aim that changes on
// the way takes it from there: it never stops to start again. `at`, `speed`, `aim`: { name: number }, `dt` in seconds.
// -> { at, speed, there: every one has arrived (`near`: ... that many times as near as it has to be), near: nothing of it is still seen to move }
const OFF = 70, REST = 8.4
const FINE = { k: 0.0002, rx: 0.02, ry: 0.02, rz: 0.02, away: 0.002, plate: 0.0004, panel: 0.0004 }         // when one has arrived; the rest, in px
function glide(at, speed, aim, dt, near) {
    const fast = Math.exp(-OFF * dt), slow = Math.exp(-REST * dt), out = { at: {}, speed: {}, there: true, near: true }
    for (const k in aim) {
        const off = (at[k] || 0) - aim[k], v = speed[k] || 0, a = (v + REST * off) / (REST - OFF), b = off - a
        const left = a * fast + b * slow, going = -OFF * a * fast - REST * b * slow, fine = (FINE[k] || 0.3) * (near || 1)
        const here = Math.abs(left) <= fine && Math.abs(going) <= fine * REST * 2
        out.at[k] = here ? aim[k] : aim[k] + left
        out.speed[k] = here ? 0 : going
        if (!here) out.there = false
        if (Math.abs(left) > fine * 60) out.near = false
    }
    return out
}
// Is the whole of it on its way somewhere else, from one aim to another? (A layer that only comes a little nearer isn't.)
function swings(from, to) { return !from || ["x", "y", "z", "k", "rx", "ry", "rz", "about", "lift"].some(n => Math.abs((from[n] || 0) - (to[n] || 0)) > (FINE[n] || 0.3)) }
// how far a layer stands off the wallpaper, in layers. `picked`: the one a place is about, `hot`: the one pointed at
function depth(layer, name, picked, hot) {
    const i = LAYERS.indexOf(layer)
    if (name === "all") return i + (hot === layer ? 0.31 : 0)
    if (name === "side") return i
    if (name === "open" || name === "near") return layer === picked ? 1.28 : 0
    return 0
}

// Seen from the side the picture itself comes apart (pose "deep"): its pieces, far to near, each this many px off the one before, and what's looked at
// between them. `n`: how many there are before the back, `at`: the first of them that stands in front of it (n + 1: none does)
var PIECE = 210
function piece(i) { return PIECE * i / STEP }
function among(at) { return PIECE * (at - 0.5) / STEP }

// ---- what a layer holds, where it isn't there at its own size: { k, x, y }, from its top left ----
// The launcher has a screen to itself, which would hide all that's under it: off the desktop it's a plate, larger where it's looked at
function plate(name, picked) { return name === "home" ? 1 : picked === "launcher" && name === "open" ? 0.74 : 0.56 }
function plateAt(k, w, h) { return { k: k, x: (1 - k) * w / 2, y: (1 - k) * h * 0.3 } }
// A panel stands in a corner, by the island it came from; looked at, it comes to the middle, larger. `r`: where it is, on a screen of w x h
function panel(name, picked, r, w, h) {
    if (name !== "open" || picked !== "panels" || !r || !(r.w > 0) || !(r.h > 0)) return { k: 1, x: 0, y: 0 }
    const k = Math.min(1.25, h * 0.86 / r.h, w * 0.86 / r.w)
    return { k: k, x: w * 0.5 - (r.x + r.w / 2) * k, y: h * 0.5 - (r.y + r.h / 2) * k }
}

// ---- matrices: rows of a 4 x 4, as Qt.matrix4x4() takes them ----
function mul(a, b) {
    const m = []
    for (let r = 0; r < 16; r += 4) for (let c = 0; c < 4; c++) m.push(a[r] * b[c] + a[r + 1] * b[c + 4] + a[r + 2] * b[c + 8] + a[r + 3] * b[c + 12])
    return m
}
function move(x, y, z) { return [1, 0, 0, x, 0, 1, 0, y, 0, 0, 1, z, 0, 0, 0, 1] }
function size(k) { return [k, 0, 0, 0, 0, k, 0, 0, 0, 0, k, 0, 0, 0, 0, 1] }
function turn(axis, deg) {
    const a = deg * Math.PI / 180, c = Math.cos(a), s = Math.sin(a)
    return axis === "x" ? [1, 0, 0, 0, 0, c, -s, 0, 0, s, c, 0, 0, 0, 0, 1]
         : axis === "y" ? [c, 0, s, 0, 0, 1, 0, 0, -s, 0, c, 0, 0, 0, 0, 1]
         : [c, -s, 0, 0, s, c, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
}
// pose p, a layer `z` off the wallpaper (px), seen from 3600 away over the middle of a screen of w x h
// (`p.nodX`, `p.nodY`: the whole of it leans a little to where the pointer is)
function matrix(p, z, w, h) {
    const d = 3600 * Math.min(w / W, h / H), ox = w / 2, oy = h * 0.34
    let m = mul(mul(move(ox, oy, 0), [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, -1 / d, 1]), move(-ox, -oy, 0))
    if (p.nodX || p.nodY) m = mul(mul(mul(mul(m, move(w / 2, h / 2, 0)), turn("x", p.nodX || 0)), turn("y", p.nodY || 0)), move(-w / 2, -h / 2, 0))
    m = mul(mul(m, move(p.x, p.y, p.z)), size(p.k))
    m = mul(mul(mul(mul(m, move(0, p.about, 0)), turn("x", p.rx)), turn("y", p.ry)), move(0, -p.about, 0))
    m = mul(mul(m, turn("z", p.rz)), move(0, 0, z))
    m[8] = m[9] = m[11] = 0; m[10] = 1          // (flat in depth: who's in front is the order they're drawn in)
    return m
}
// matrix `m`, of a page of W x H, for a screen of w x h: as large as it fits there, in the middle
function fitted(m, W, H, w, h) {
    if (w === W && h === H || !(w > 0) || !(h > 0)) return m
    const k = Math.min(W / w, H / h), out = mul(mul(m, move((W - w * k) / 2, (H - h * k) / 2, 0)), size(k))
    out[8] = out[9] = out[11] = 0; out[10] = 1
    return out
}
// a small sheet of w x h turned round its middle, seen from close by (the navigation's layers)
function tilt(deg, w, h) {
    const m = mul(mul(mul(move(w / 2, h / 2, 0), [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, -1 / (w * 2.8), 1]), turn("y", deg)), move(-w / 2, -h / 2, 0))
    m[8] = m[9] = m[11] = 0; m[10] = 1
    return m
}
// where a spot of that layer is on the screen
function spot(m, x, y) {
    const q = m[12] * x + m[13] * y + m[15]
    return { x: (m[0] * x + m[1] * y + m[3]) / q, y: (m[4] * x + m[5] * y + m[7]) / q }
}

// and the spot of the layer that's there on the screen: null where it's behind the eye
function under(m, X, Y) {
    const a = m[0] - X * m[12], b = m[1] - X * m[13], c = X * m[15] - m[3], d = m[4] - Y * m[12], e = m[5] - Y * m[13], f = Y * m[15] - m[7], n = a * e - b * d
    if (Math.abs(n) < 1e-9) return null
    const x = (c * e - b * f) / n, y = (a * f - c * d) / n
    return m[12] * x + m[13] * y + m[15] > 0 ? { x: x, y: y } : null
}
// What's there on the screen: `planes` near to far, each { layer, m: its matrix, w, h, parts: [{ id, x, y, w, h }] top to bottom, solid: [{ x, y, w, h }]
// what else is seen on it }. What's seen, the nearest first, comes before the sheets of glass it all lies on. -> { layer, part: its id or "" }, or null
// outside them all
function hit(planes, X, Y) {
    let pane = null
    for (const p of planes) {
        const at = under(p.m, X, Y), has = q => at.x >= q.x && at.x <= q.x + q.w && at.y >= q.y && at.y <= q.y + q.h
        if (!at) continue
        const part = p.parts.find(has)
        if (part) return { layer: p.layer, part: part.id }
        if ((p.solid || []).some(has)) return { layer: p.layer, part: "" }
        if (!pane && at.x >= 0 && at.x <= p.w && at.y >= 0 && at.y <= p.h) pane = { layer: p.layer, part: "" }
    }
    return pane
}

// ---- how much of a layer shows: all of them while they're apart (the one pointed at lit), else the desktop and what a place is about, which
// the rest makes room for where it's lifted out ----
// (`had`: what was open over the desktop, "launcher" or nothing: it's lifted off with the rest)
function light(layer, name, picked, hot, had) {
    if (name === "home") return (layer === "launcher" || layer === "panels") && layer !== had ? 0 : 1
    if (name === "deep") return layer === "wall" ? 1 : 0
    if (name === "all" || name === "side") return !hot || hot === layer ? 1 : layer === "wall" ? 0.62 : 0.38
    if (picked === layer) return 1
    return layer === "windows" || layer === "launcher" || layer === "panels" || layer === "pointer" ? 0 : (name === "open" || name === "near") && layer !== "wall" ? 0.5 : 1
}

// ---- KWin's windows (atom/js/windows.js) as layers ----
// `list` from the bottom of the stack up; `scr`: { name, x, y, w, h }. -> { desktop, taskbar, windows, launcher, panels }: lists of
// { id, x, y, w, h } on that screen, bottom to top. What isn't in any (this page's own window, others' overlays) is left out.
function sort(list, scr) {
    const out = { desktop: [], taskbar: [], windows: [], launcher: [], panels: [] }
    for (const w of list) {
        const layer = layerOf(w, scr)
        if (!layer) continue
        const own = w.cls === "plasmashell" || !w.normal            // (an app's stream is its frame; the shell's, all it draws on)
        out[layer].push(own ? { id: w.id, x: w.bx - scr.x, y: w.by - scr.y, w: w.bw, h: w.bh } : { id: w.id, x: w.x - scr.x, y: w.y - scr.y, w: w.w, h: w.h })
    }
    return out
}
// ...of another screen, seen from `own`: its own desktop stays out (its wallpaper is painted on it, and there it has to stay), the launcher and the
// panels are this screen's
function sortOther(list, scr, own) {
    const there = sort(list.filter(w => !w.desktop), scr), here = sort(list, own)
    return { desktop: there.desktop, taskbar: there.taskbar, windows: there.windows, launcher: here.launcher, panels: here.panels }
}
// The shell's windows are told apart by the layer they stand in and by their type, which KWin makes of a layer-shell window's scope: a
// "utility" one is the launcher (top), a docked taskbar's floor (bottom) or an overlay like this page; the panels' sheet (top while it's in
// this picture, so the page is over it) and the keyboard have scopes of their own, which KWin calls normal windows.
var LAYER = { bottom: 1, top: 3, overlay: 9 }, TYPE = { normal: 0, dock: 2, utility: 8 }
function layerOf(w, scr) {
    if (w.screen !== scr.name) return ""
    if (w.desktop) return "desktop"
    if (w.dock || w.type === TYPE.dock) return "taskbar"
    if (w.cls !== "plasmashell") return w.layer < LAYER.overlay ? "windows" : ""
    if (w.layer === LAYER.bottom) return w.type === TYPE.utility ? "taskbar" : "desktop"
    if (w.layer === LAYER.top && w.type === TYPE.utility) return "launcher"
    return w.type === TYPE.normal && w.layer >= LAYER.top ? "panels" : ""
}
