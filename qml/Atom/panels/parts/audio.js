.pragma library

// The Control Center's apps, from PulseAudio's playback streams (plasma-pa's SinkInputModel): one row per app, each
// stream of it named by what it plays, so two streams of one app (a browser's tabs) can be told apart.
//
//   streams  [{ key, index, name, app, icon, props, corked, device, virtual, muted, volume }]   (Control.qml builds
//            them from the PulseObjects: name = media.name, app = the client's name, props = the stream's proplist)
//   players  [{ identity, desktopEntry, pid, track, artist, playing }]   (MPRIS, Plasma's mpris2 model)
//   group(streams, players, opts) -> [{ key, app, icon, streams: [{ key, title, sub, corked }], sub, playing }]
//
// A stream's name comes from its own media.title / media.name, unless it is one of the generic words apps give
// every stream (Firefox's and Zen's "AudioCallbackDriver", "AudioStream", "Playback"...); else from the app's
// MPRIS player when that can only mean this stream (the app's only stream, or its only one playing); else
// "Stream N". Short sound effects (media.role "event", libcanberra) and virtual streams are left out: they come
// and go in a second and would make the list jump.

// the words apps give every stream: they say nothing about what plays
const GENERIC = /^(audio ?stream|audio ?callback ?driver|audio ?output|audio ?playback|playback( stream)?|play ?stream|output|audio|sound|stream|simple ?dmo|alsa ?(playback|plug-?in.*)|pcm|default|webrtc ?voice ?engine|sdl ?(audio|application)?|openal ?(soft)?|fmod.*|wine( ?(sound|audio|stream|alsa|pulse))?|pipewire ?(stream)?|pulse ?audio ?(stream)?|.*-playback|playback-\d+|output ?\d*)$/i

function norm(s) { return String(s || "").toLowerCase().replace(/[^a-z0-9]+/g, "") }

function prop(o, k) { return o && o[k] !== undefined && o[k] !== null ? String(o[k]) : "" }

function appOf(s) {
    const p = s.props || {}
    // (the stream's own application.name first: a helper process's client may carry another name)
    return String(prop(p, "application.name") || s.app || prop(p, "application.process.binary") || s.name || "App").trim()
}

function keyOf(s) { return norm(appOf(s)) || ("stream" + s.index) }

function iconOf(s) {
    const p = s.props || {}
    return s.icon || prop(p, "application.icon_name") || prop(p, "window.icon_name") || prop(p, "application.process.binary").toLowerCase()
}

// a sound effect or a virtual stream: not an app's level
function isNoise(s) {
    const p = s.props || {}
    return !!s.virtual || prop(p, "media.role").toLowerCase() === "event" || prop(p, "event.id") !== ""
}

function isGeneric(t, app) {
    const x = String(t || "").trim()
    if (!x) return true
    if (GENERIC.test(x)) return true
    const n = norm(x)
    return n === "" || n === norm(app) || /^\d+$/.test(n)
}

// " - Zen", "Zen — ", " | Mozilla Firefox": the app's own name around a title
function trimApp(t, app) {
    let x = String(t || "").trim()
    const a = String(app || "").trim()
    if (!a) return x
    const esc = a.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
    x = x.replace(new RegExp("\\s*[-–—|:·]\\s*(mozilla\\s+)?" + esc + "$", "i"), "")
    x = x.replace(new RegExp("^" + esc + "\\s*[-–—|:·]\\s*", "i"), "")
    return x.trim()
}

function ownTitle(s) {
    const p = s.props || {}, app = appOf(s)
    for (const c of [prop(p, "media.title"), prop(p, "media.name"), s.name]) {
        const t = trimApp(c, app)
        if (!isGeneric(t, app)) return t
    }
    return ""
}

function pidOf(s) {
    const p = s.props || {}
    const v = parseInt(prop(p, "application.process.id"), 10)
    return isNaN(v) ? 0 : v
}

// the app's MPRIS player: by process, else by name (identity "Zen", desktop entry "zen" / "app.zen_browser.zen")
function playerFor(app, pids, players) {
    const a = norm(app)
    let best = null
    for (const pl of players || []) {
        if (!pl || !pl.track) continue
        if (pl.pid && pids.indexOf(pl.pid) >= 0) return pl
        const id = norm(pl.identity), de = norm(String(pl.desktopEntry || "").split(".").pop())
        const named = a.length >= 3 && [id, de].some(n => n && (n === a || n.startsWith(a) || a.startsWith(n)) && n.length >= 3)
        if (named && (!best || (pl.playing && !best.playing))) best = pl
    }
    return best
}

function group(streams, players, opts) {
    const o = opts || {}
    const devices = o.devices || {}                 // index -> name, for streams playing elsewhere
    const here = o.sink === undefined ? -1 : o.sink // the output shown above them
    const byKey = {}, order = []
    for (const s of (streams || []).slice().sort((x, y) => x.index - y.index)) {
        if (!s || isNoise(s)) continue
        const k = keyOf(s)
        if (!byKey[k]) { byKey[k] = { key: k, app: appOf(s), icon: iconOf(s), list: [] }; order.push(k) }
        byKey[k].list.push(s)
    }
    return order.map(k => {
        const g = byKey[k]
        const pids = g.list.map(pidOf).filter(p => p > 0)
        const pl = playerFor(g.app, pids, players)
        const titles = g.list.map(ownTitle)
        // the player's track names a stream only when it can only be that one
        if (pl) {
            const untitled = g.list.map((s, i) => i).filter(i => !titles[i])
            const live = untitled.filter(i => !g.list[i].corked)
            const pick = untitled.length === 1 ? untitled[0] : (pl.playing && live.length === 1 ? live[0] : -1)
            if (pick >= 0) titles[pick] = trimApp(pl.track, g.app)
        }
        const rows = g.list.map((s, i) => {
            const elsewhere = here >= 0 && s.device !== undefined && s.device >= 0 && s.device !== here && devices[s.device]
            const bits = []
            if (s.corked) bits.push("paused")
            if (elsewhere) bits.push("on " + devices[s.device])
            return { key: String(s.key !== undefined ? s.key : s.index), title: titles[i] || ("Stream " + (i + 1)), named: !!titles[i],
                     sub: bits.join(" · "), corked: !!s.corked }
        })
        let sub
        if (rows.length === 1) sub = [rows[0].named ? rows[0].title : "", rows[0].sub].filter(x => x).join(" · ")
        else {
            const named = rows.filter(r => r.named)
            sub = named.length ? named[0].title + "  +" + (rows.length - 1) : rows.length + " streams"
        }
        return { key: g.key, app: g.app, icon: g.icon, streams: rows, sub: sub, playing: g.list.some(s => !s.corked) }
    })
}

// the flat list the panel shows: each app, then its streams while it is open (only apps with two or more have
// their own rows)
function rows(groups, open) {
    const out = []
    for (const g of groups || []) {
        out.push({ id: "app:" + g.key, kind: "app", app: g.key, n: g.streams.length })
        if (g.streams.length > 1 && open && open[g.key])
            for (const s of g.streams) out.push({ id: "stream:" + s.key, kind: "stream", app: g.key, n: 1 })
    }
    return out
}
