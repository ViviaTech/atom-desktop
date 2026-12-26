.pragma library
// What a notification says, for everything that shows one (the arriving card, the panel's list, the taskbar's icons):
// whose picture it wears, how long ago it came, what a running job is doing, and how the messages group by app. No QML
// types here, so tests/qml/tst_news.qml checks it offscreen.

// the picture of a sender with none of its own (an app that names no icon, or one the icon theme doesn't have)
const NOBODY = "preferences-desktop-notification"
// the first icon name there is: `icon(message's own, app's, desktop entry)` on a card; the app's first where an app is meant
function icon() {
    for (let i = 0; i < arguments.length; i++) if (arguments[i]) return String(arguments[i])
    return NOBODY
}

function two(n) { return (n < 10 ? "0" : "") + n }
const DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
// when it came: "now", "16:24" today, "Yesterday 16:24", "Monday 16:24" within the week, else "12 Dec 16:24"
function when(date, now) {
    const d = new Date(date || 0), n = new Date(now)
    if (isNaN(d.getTime()) || !date) return ""
    const age = n - d
    if (age >= -60000 && age < 60000) return "now"
    const time = two(d.getHours()) + ":" + two(d.getMinutes())
    // (whole days apart, at noon: a day of 23 or 25 hours is still one)
    const noon = x => new Date(x.getFullYear(), x.getMonth(), x.getDate(), 12).getTime()
    const days = Math.round((noon(n) - noon(d)) / 86400000)
    if (days <= 0) return time
    if (days === 1) return "Yesterday " + time
    if (days < 7) return DAYS[d.getDay()] + " " + time
    return d.getDate() + " " + MONTHS[d.getMonth()] + (d.getFullYear() === n.getFullYear() ? " " + time : " " + d.getFullYear())
}

// ---- jobs (a copy, a download): `j` = { title: "Copying", name, dest, bytes, bytesAll, files, filesAll, speed, paused, over, error }
const UNITS = ["B", "kB", "MB", "GB", "TB"]
function short(v) { const r = Math.round(v * 10) / 10; return r >= 100 || r % 1 === 0 ? String(Math.round(r)) : r.toFixed(1) }
// "1.2 of 4 GB": both in the whole's unit
function amount(done, all) {
    let k = 0, m = 1
    while (all / m >= 1000 && k < UNITS.length - 1) { m *= 1000; k++ }
    return short(Math.min(done, all) / m) + " of " + short(all / m) + " " + UNITS[k]
}
function left(seconds) {
    if (!(seconds >= 0) || seconds > 86400 * 2) return ""
    if (seconds < 50) return "less than a minute left"
    const min = Math.max(1, Math.round(seconds / 60))
    return min < 60 ? min + " min left" : Math.floor(min / 60) + " h" + (min % 60 ? " " + min % 60 + " min" : "") + " left"
}
// the end of a path or an address, as a name ("/run/media/me/USB stick/" -> "USB stick")
function last(path) {
    const s = String(path || "").replace(/\/+$/, "")
    const name = s.slice(s.lastIndexOf("/") + 1)
    try { return decodeURIComponent(name) } catch (e) { return name }
}
// where a job writes, by the name Plasma gives the place (its text links it: 'video.mkv to <a href="...">USB stick</a>'),
// else by its folder's own
function place(url, body) {
    if (!url) return ""
    const m = /<a [^>]*>([^<]*)<\/a>\s*$/.exec(String(body || ""))
    const said = m ? m[1].replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&amp;/g, "&") : ""
    const s = said.replace(/\/+$/, "")
    return s.slice(s.lastIndexOf("/") + 1) || last(url)
}
// -> { name: "Holiday video.mkv", to: "to USB stick", sub: "Copying · 1.2 of 4 GB · 2 min left" }
function job(j) {
    const many = j.filesAll > 1
    const name = many ? j.filesAll + " files" : j.name || (j.filesAll === 1 ? "1 file" : "") || j.title || "A task"
    const out = { name: name, to: j.dest ? "to " + j.dest : "", sub: "" }
    if (j.over) {
        out.sub = j.error ? j.error : "Done"
        return out
    }
    const say = [j.paused ? "Paused" : name === j.title ? "" : j.title]
    if (j.bytesAll > 0) say.push(amount(j.bytes || 0, j.bytesAll))
    else if (many) say.push(Math.min(j.files || 0, j.filesAll) + " of " + j.filesAll)
    if (!j.paused && j.bytesAll > 0 && j.speed > 0) say.push(left((j.bytesAll - j.bytes) / j.speed))
    out.sub = say.filter(s => s).join(" · ")
    return out
}

// ---- what's heard
const LONG = 8000       // ms: a job that took this long may well be out of sight by the time it's done
const APART = 1200      // ms: messages closer together make one sound between them
// What a message sounds like as it comes in: "" (nothing), "own" (the sound its app sent along) or "ours". `m`: { low (it asked for
// no attention), silenced (Do Not Disturb, or its app's cards are off), hints: what its app says of it }; `since`: ms since the last one
function sound(m, since) {
    const h = m.hints || {}
    if (m.low || m.silenced || since < APART || h["suppress-sound"] === true) return ""
    return h["sound-name"] || h["sound-file"] ? "own" : "ours"
}
// The jobs that ended well just now, after a while. `jobs`: [{ id, over, failed, created (ms) }]; `known`: id -> it's over, kept from
// one look to the next (one that was over when first seen says nothing)
function finished(jobs, known, now) {
    const done = jobs.filter(j => j.over && known[j.id] === false && !j.failed && now - j.created >= LONG)
    for (const k of Object.keys(known)) if (!jobs.some(j => String(j.id) === k)) delete known[k]
    for (const j of jobs) known[j.id] = j.over
    return done.map(j => j.id)
}

// ---- the list: the messages by app
function key(entry, app) { return String(entry || app || "").toLowerCase() }
// `rows`, newest first: { id, entry, app, appIcon, icon, created (ms), ... }; `seen`: app key -> when it was last seen (ms);
// `held`: what was just cleared and can still come back, [{ key ("": everything), ids: {id: true} }].
// -> newest app first: { gid, key, name, icon, entry, unread, items: [row...] }, and in the place of what was cleared
// { gid: "cleared:<key>", key, cleared: how many }
function groups(rows, seen, held) {
    const by = {}, order = []
    const add = (gid, g) => { by[gid] = g; g.gid = gid; order.push(g); return g }
    for (const r of rows) {
        const k = key(r.entry, r.app)
        if (!k) continue
        const h = (held || []).find(x => x.ids[r.id])
        if (h) {
            const gid = "cleared:" + h.key
            const g = by[gid] || add(gid, { key: h.key, cleared: 0 })
            g.cleared++
            continue
        }
        const gid = "app:" + k
        const g = by[gid] || add(gid, { key: k, name: r.app || r.entry, icon: icon(r.appIcon, r.icon, r.entry), entry: r.entry || "", cleared: 0, unread: 0, items: [] })
        g.items.push(r)
        if (!(r.created <= ((seen || {})[k] || 0))) g.unread++
    }
    return order
}
// one line for a message: its text without markup or line breaks
function plain(s) {
    return String(s || "").replace(/<br\s*\/?>/gi, " ").replace(/<[^>]*>/g, "").replace(/&nbsp;/g, " ").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
        .replace(/&quot;/g, "\"").replace(/&#39;|&apos;/g, "'").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim()
}

// Make a ListModel hold `ids` in this order, changing only what differs (role `role`): its delegates stay, so what's
// open, typed or focused in one does too.
function sync(model, ids, role) {
    const want = {}
    for (const id of ids) want[id] = true
    for (let i = model.count - 1; i >= 0; i--) if (!want[model.get(i)[role]]) model.remove(i)
    for (let i = 0; i < ids.length; i++) {
        let j = i
        while (j < model.count && model.get(j)[role] !== ids[i]) j++
        if (j >= model.count) { const e = {}; e[role] = ids[i]; model.insert(i, e) }
        else if (j !== i) model.move(j, i, 1)
    }
}
