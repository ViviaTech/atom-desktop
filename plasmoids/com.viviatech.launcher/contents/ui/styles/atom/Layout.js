.pragma library

// Shared geometry for Atom's launcher style: keeps the left Caption, the right Atom, the Games page,
// TopBar, and bottom Hints algebraically separated at every screen resolution, aspect ratio,
// and launcher.size scale.

const DESIGN_UNIT = 0.836
const TOP_BAR_BOTTOM = 94          // TopBar y (30) + height (64) in design px
const HINTS_RESERVE = 74           // bottom Hints band (34 + 26) + breathing gap (14) in design px

// The atom's own measures (design px), the same on every page, by what its rings are drawn as (the setting launcher.rings): three
// shells from the core out, or one ring alone (the search). In focus an item grows (never past `max`); the other rings rest smaller.
//   haze   soft bands of light: the ring in focus lifts out, the lens is a circle round the item
//   wave   an electron's orbit is a standing wave: still points, and a loop between each two. The one you're on opens round its
//          item (`loop` = how far, either way): it is the lens
// `reach` = how far out it all gets, `left` = on the caption's side, where the focus is; `fill` = how much of the height between the bars
// it takes at its normal size, `most` = at the most (a wave is thin up there and down there, where the bars have nothing either)
const WINDOW = 16           // how many of a long ring's items show at once
const RINGS = {
    haze: { shells: [{ radius: 236, size: 66 }, { radius: 384, size: 62 }, { radius: 530, size: 58 }], lone: { radius: 325, size: 78 },
            focus: 1.6, max: 116, rest: 0.86, hint: 1.25, lift: 22, game: 104, core: 300, face: 0.44, loop: 0,
            reach: 632, left: 632, fill: 0.90, most: 1 },       // (outer ring + its lift + the focused lens + its glow)
    wave: { shells: [{ radius: 250, size: 62 }, { radius: 384, size: 62 }, { radius: 512, size: 62 }], lone: { radius: 325, size: 70 },
            focus: 1.66, max: 104, rest: 0.71, hint: 1.25, lift: 0, game: 0, core: 204, face: 0.5, loop: 72,
            reach: 573, left: 596, fill: 1.06, most: 1.06 },    // (outer ring + an item + its name; on the left the open loop)
}
function rings(name) { return RINGS[name] || RINGS.wave }

// A ring of a page: where it stands (from the core out; -1: alone) and its items. `marked` = the item that rules another ring (the
// category whose apps show): it stays lit. `unnamed` = nothing says the ring's name on it (the marked item does).
function shell(at, name, items, extra) { return Object.assign({ at: at, name: name, items: items, window: WINDOW }, extra) }
function lone(name, items) { return { at: -1, name: name, items: items, window: 12 } }
function placeOf(sh, m) { return sh.at < 0 ? m.lone : m.shells[sh.at] || m.shells[0] }
function sizeOf(it, sh, m) { return it && it.art && m.game ? m.game : placeOf(sh, m).size }

// How far out the atom's drawing gets: the ring in focus with its biggest item, lens and labels.
function atomOuterReach(shells, m, itemBoost) {
    const boost = Math.max(1, Number(itemBoost) || 1)
    let best = 0
    for (const sh of shells || []) {
        const items = sh.items || []
        const biggest = Math.max(placeOf(sh, m).size, ...items.map(it => sizeOf(it, sh, m)))
        // the lens = (the focused item x 1.16 + 26) / 2, and its glow and orbiting electron 12 more; a label under an item: 30. (On a wave
        // it's the open loop, and `left` has it)
        const lens = m.loop ? biggest * boost / 2 : (Math.min(m.max, biggest * m.focus) * boost * 1.16 + 26) / 2 + 12
        const label = items.some(it => it.label) ? biggest * boost / 2 + 30 : 0
        best = Math.max(best, placeOf(sh, m).radius + m.lift + Math.max(lens, label))
    }
    return best
}
// A wave has a loop for every item, and more where that would leave them long and thin: how many to an item, on a ring of `radius`
// (design px) with room for `span` items.
function loopsEach(radius, span) { return Math.max(1, Math.floor(2 * Math.PI * radius / Math.max(1, span) / 140)) }

// ------------------------------------------------------------------ Games: the art of the game in focus, whole, and the library on a
// shelf under it
const BANNER = 460 / 215        // a tile's shape: Steam's library header
const ART = 3840 / 1240         // and its library hero's

// What the page has to share out on a screen: the line over the shelf (`line`), the shelf under it, where the title ends (`title`),
// and the tiles of a library too big to show whole: as many across as leave two whole rows and the top of a third (it says there's
// more). `lay` = stageLayout()'s.
function gamesRoom(width, height, lay) {
    const w = Math.max(320, width), h = Math.max(240, height), k = lay.chromeScale, rel = k * 1252 / h     // (rel: how big things are for this screen)
    const gap = 18 * k, head = 64 * k, shelf = w - 2 * lay.side, foot = lay.hintsReserve, art = w / ART
    const want = (h - foot - art * 0.86 - head - 2 * gap) * Math.pow(Math.max(0.5, rel), 0.3) / 2.42
    const cols = Math.max(2, Math.min(9, Math.round((shelf + gap) / (Math.max(40, want) * BANNER + gap))))
    const tileW = (shelf - gap * (cols - 1)) / cols, tileH = tileW / BANNER
    // (the line goes where that much of the shelf shows, up to a tenth of the art either way; the title always has its room over it)
    const high = Math.min(art * 0.9, h * 0.56), low = Math.min(high, Math.max(art * 0.76, lay.topBarBottom + 230 * k))
    const line = Math.max(low, Math.min(high, h - foot - 2.3 * tileH - 2 * gap - head))
    return { k: k, gap: gap, side: lay.side, width: shelf, art: art, line: line, lineH: 44 * k, title: line - 34 * k, top: line + head,
             height: h - foot - line - head, cols: cols, tileW: tileW, tileH: tileH }
}
// How `n` games stand on it. The few that fit are all shown, in the middle: side by side, as big as there's room for, and in rows once
// that leaves them bigger; what's left over stands in the middle of the last row. Never smaller than a big library's: then it scrolls.
// Another game never makes the others bigger.
function shelf(n, room) {
    let now = { cols: 1, rows: 1, w: Math.min(room.tileW * 1.5, (room.width - room.gap) / 2) }
    for (let i = 1; i <= n && now; i++) now = fit(i, room, now.w)
    if (!now) return { cols: room.cols, rows: Math.ceil(n / room.cols), tileW: room.tileW, tileH: room.tileH, gap: room.gap, top: 0, scrolls: true }
    const tileH = now.w / BANNER, tall = now.rows * (tileH + room.gap) - room.gap
    return { cols: now.cols, rows: now.rows, tileW: now.w, tileH: tileH, gap: room.gap, top: Math.max(0, (room.height - tall) / 2), scrolls: false }
}
// `n` of them, none wider than `most`: the fewest rows that leave them close to as big as they could be, as even as they come (null: no room)
function fit(n, room, most) {
    const g = room.gap, h = room.height - g, all = []
    for (let cols = 1; cols <= n; cols++) {
        const rows = Math.ceil(n / cols)
        all.push({ cols: cols, rows: rows, w: Math.min(most, (room.width - g * (cols - 1)) / cols, (h - g * (rows - 1)) / rows * BANNER) })
    }
    const best = Math.max(...all.map(a => a.w))
    if (best < room.tileW * 0.995) return null
    return all.filter(a => a.w >= Math.max(best * 0.96, room.tileW * 0.995)).sort((a, b) => a.rows - b.rows || a.cols - b.cols)[0]
}

// `m` = the atom's measures (rings())
function stageLayout(width, height, standard, homeSize, m) {
    m = m || RINGS.wave
    const wing = m.left / m.reach       // (how much farther it gets on the caption's side)
    const w = Math.max(320, Number(width) || 1440)
    const h = Math.max(240, Number(height) || 900)
    const std = Number(standard) || 1
    const hs = Math.max(0.5, Number(homeSize) || 1)
    // Monotonic launcher unit without legacy 1440x900 ceiling that stalled zoom on TV/laptop/compact screens
    const unit = Math.max(0.45, Math.min(2.2, 0.8 * std * hs))
    const dScale = unit / DESIGN_UNIT
    const d = px => px * dScale

    // Bounded chrome scale for TopBar & Hints so zooming in never collapses the Atom's vertical corridor
    const maxChromeScale = Math.max(0.55, Math.min(h * 0.105 / TOP_BAR_BOTTOM, w * 0.90 / 1180))
    const chromeScale = Math.min(dScale, maxChromeScale)
    const cd = px => px * chromeScale

    const side = Math.min(cd(72), w * 0.045)
    const topBarBottom = cd(TOP_BAR_BOTTOM)
    const hintsReserve = cd(HINTS_RESERVE)
    const capGap = Math.max(16, Math.min(cd(42), w * 0.028))
    const atomRightPad = Math.max(16, Math.min(side, w * 0.04))

    // Reference corridor evaluated at maxChromeScale (independent of homeSize) so raising zoom never shrinks Atom
    const refTopY = TOP_BAR_BOTTOM * maxChromeScale + 18 * maxChromeScale
    const refBotY = Math.max(refTopY + 120, h - HINTS_RESERVE * maxChromeScale)
    const refMaxRV = Math.max(60, (refBotY - refTopY) / 2)

    const refSide = Math.min(72 * maxChromeScale, w * 0.045)
    const refGap = Math.max(16, Math.min(42 * maxChromeScale, w * 0.028))
    const refRightPad = Math.max(16, Math.min(refSide, w * 0.04))
    const refAvailW = Math.max(0, w - refSide - refRightPad - refGap)
    const refMinCapW = Math.min(Math.max(160, w * 0.34), refAvailW * 0.44)
    const refMaxRH = Math.max(60, (refAvailW - refMinCapW) / (1 + wing))
    const fitR = Math.min(refMaxRV, refMaxRH)

    // Actual vertical corridor between TopBar and bottom Hints (always >= reference corridor)
    const atomTopY = topBarBottom + cd(18)
    const atomBottomY = Math.max(atomTopY + 120, h - hintsReserve)

    // Monotonic Atom envelope: 1.0x sits comfortably inside the corridor so zooming out shrinks and zooming in expands
    const refDScale = Math.max(0.45, 0.8 * std) / DESIGN_UNIT
    const baseR = Math.min(m.reach * refDScale, Math.min(refMaxRV * m.fill, refMaxRH * Math.min(1, m.fill)))
    const zoomK = Math.pow(hs, 0.72)
    const desiredR = baseR * zoomK
    const mostR = Math.min(refMaxRV * m.most, refMaxRH)
    const atomRadius = Math.min(mostR, Math.max(70, desiredR)), atomLeft = atomRadius * wing
    const atomK = atomRadius / Math.max(1, d(m.reach))

    // Once the outer ring reaches the viewport corridor, smoothly grow icons & core inside the bounded radius
    const overflow = Math.max(0, desiredR / Math.max(1, mostR) - 1)
    const atomItemBoost = Math.min(1.26, 1 + 0.42 * overflow)
    const atomCoreBoost = Math.min(1.16, 1 + 0.28 * overflow)

    const availW = Math.max(0, w - side - atomRightPad - capGap)
    const minCapW = Math.min(Math.max(160, w * 0.34), availW * 0.44)
    const cxMax = Math.max(w * 0.5, w - atomRightPad - atomRadius)
    const cxMin = Math.min(cxMax, side + minCapW + capGap + atomLeft)
    const targetCapW = Math.min(Math.max(420, w * 0.44), d(780))
    const cxForFullCap = side + targetCapW + capGap + atomLeft
    const atomCx = Math.max(cxMin, Math.min(cxMax, Math.max(w * 0.642, cxForFullCap)))
    const atomCy = atomBottomY - atomTopY < 2 * atomRadius ? (atomTopY + atomBottomY) / 2 : Math.max(atomTopY + atomRadius, Math.min(atomBottomY - atomRadius, h * 0.53))

    const capWidth = Math.min(d(780), Math.max(0, atomCx - atomLeft - capGap - side))

    // Monotonic caption scale (independent of transient capWidth narrowing so raising zoom never shrinks text)
    const refCapW = Math.max(160, w - refSide - refRightPad - refGap - 2 * fitR)
    const capFitRef = Math.min(1, Math.max(0.50, refCapW / Math.max(1, 740 * refDScale)))
    const capMaxScale = Math.max(0.55, Math.min(w / 1280, (refBotY - refTopY) / 520))
    const capScale = Math.min(capMaxScale, Math.max(0.45, refDScale * capFitRef * zoomK))

    return {
        unit: unit,
        dScale: dScale,
        chromeScale: chromeScale,
        capScale: capScale,
        side: side,
        topBarBottom: topBarBottom,
        hintsReserve: hintsReserve,
        capGap: capGap,
        atomTopY: atomTopY,
        atomBottomY: atomBottomY,
        atomRadius: atomRadius,
        atomLeft: atomLeft,
        atomK: atomK,
        atomItemBoost: atomItemBoost,
        atomCoreBoost: atomCoreBoost,
        atomX: atomCx,
        atomY: atomCy,
        capWidth: capWidth,
    }
}
