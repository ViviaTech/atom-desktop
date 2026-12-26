.pragma library
// Your pictures as the pages list them: sorted by the accent each gives (the greys last, light to dark), and called by it and by their mood.

var HUES = [[18, "Rose"], [45, "Red"], [72, "Orange"], [98, "Amber"], [125, "Yellow"], [165, "Green"], [205, "Teal"],
            [235, "Cyan"], [268, "Blue"], [292, "Indigo"], [318, "Violet"], [345, "Magenta"], [361, "Rose"]]
function hueName(m) { return m.C < 0.03 ? (m.L > 0.7 ? "Snow" : m.L < 0.3 ? "Ink" : "Grey") : (HUES.find(x => m.hue < x[0]) || [0, "Rose"])[1] }
function cap(s) { return s ? s[0].toUpperCase() + s.slice(1) : "" }

// `page`: `rice.py page` (its walls, its folder), `index`: ~/.cache/rice/walls-index.json, what the engine read in each.
// -> [{ file, path, thumb, name, mood, pal: the colours it gives, accent }]; a name that repeats is numbered
function sorted(page, index) {
    const read = (index && index.walls) || {}
    if (!page || !page.walls) return []
    const order = m => !m ? 2000 : m.C < 0.03 ? 1000 + (1 - m.L) : (m.hue + 345) % 360
    const list = page.walls.map(w => {
        const m = read[w.name] || null
        return { file: w.name, path: w.path || page.dir + "/" + w.name, thumb: w.thumb, moves: w.moves === true, mood: m ? m.mood : "", pal: m ? m.pal : null,
                 accent: m && m.pal ? m.pal.primary : "", o: order(m), base: cap(m ? hueName(m) + " " + m.mood : w.name.replace(/\.[^.]+$/, "")) }
    })
    list.sort((a, b) => a.o - b.o || (a.file < b.file ? -1 : 1))
    const count = {}, seen = {}
    for (const w of list) count[w.base] = (count[w.base] || 0) + 1
    for (const w of list) { seen[w.base] = (seen[w.base] || 0) + 1; w.name = count[w.base] > 1 ? w.base + " " + seen[w.base] : w.base }
    return list
}
