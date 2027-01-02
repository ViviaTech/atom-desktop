import QtQuick
import QtTest
import Atom
import AtomBar
import Rice
import "../../qml/Atom/customize" as Cz
import "../../qml/Atom/customize/rows" as RowWidgets
import "../../qml/Atom/panels/parts" as Parts
import "../../qml/Atom/customize/stage.js" as Space
import "../../qml/Atom/customize/bench.js" as Bench
import "../../qml/Atom/customize/spots.js" as Spots
import "../../qml/Atom/customize/finder.js" as Find
import "../../qml/Atom/customize/places.js" as Places
import "../../qml/Atom/customize/places/kde.js" as Kde
import "../../qml/Atom/customize/places/rows.js" as Rows
import "../../qml/Atom/customize/words.js" as Declared
import "../../qml/Rice/things.js" as Own

// The Customize page's numbers and its sheets (qml/Atom/customize): where the desktop stands in space and what's under the pointer there, where a
// widget put by hand is kept, what every sheet has, and what Find finds. The page itself is drawn in tools/nested/look-deck.sh.
Item {
    id: root
    width: 800; height: 600
TestCase {
    name: "Customize"
    when: windowShown
    readonly property var o: ({ w: 2226, h: 1252, room: { x: 50, y: 112, w: 1402, h: 1050 } })

    // ---- the desktop in space ----
    function test_home_is_the_screen() {
        const m = Space.matrix(Space.pose("home", o), 0, o.w, o.h)
        for (const [x, y] of [[0, 0], [2226, 1252], [700, 90]]) { const p = Space.spot(m, x, y); fuzzyCompare(p.x, x, 0.01); fuzzyCompare(p.y, y, 0.01) }
    }
    function test_what_is_under_the_pointer() {
        for (const name of ["all", "side", "open", "near", "deep", "flat", "lean", "lean2"]) {
            const m = Space.matrix(Space.pose(name, o), 148, o.w, o.h), p = Space.spot(m, 400, 300), back = Space.under(m, p.x, p.y)
            verify(back, name)
            fuzzyCompare(back.x, 400, 0.01, name); fuzzyCompare(back.y, 300, 0.01, name)
        }
    }
    function test_it_stands_on_any_screen() {
        for (const [w, h] of [[2226, 1252], [2400, 1350], [1536, 864], [1080, 1920], [3440, 1440]]) for (const name of ["all", "side", "open", "flat", "lean"]) {
            const s = { w: w, h: h, room: { x: 30, y: 70, w: w * 0.62, h: h * 0.8 } }, m = Space.matrix(Space.pose(name, s), 0, w, h), mid = Space.spot(m, w / 2, h / 2)
            verify(mid.x > 0 && mid.x < w && mid.y > 0 && mid.y < h, name + " on " + w + "x" + h + ": " + mid.x + ", " + mid.y)
        }
        // from the side the picture's pieces stand one before the other, and what's among them between two of them
        for (let at = 1; at <= 4; at++) for (let i = 1; i <= 3; i++) compare(Space.among(at) < Space.piece(i), i >= at, at + "/" + i)
        compare(Space.LAYERS.filter(l => Space.light(l, "deep", "desktop", "", "")), ["wall"])
        const none = Space.pose("all", { w: 0, h: 0, room: { x: 0, y: 0, w: 0, h: 0 } })          // (a window with no size yet)
        for (const k in none) verify(isFinite(none[k]), k)
    }
    function test_apart_it_is_clear_of_the_names() {
        for (const [w, h, u] of [[2226, 1252, 1], [2400, 1350, 1], [1920, 1080, 1], [1536, 864, 0.9], [1551.5, 872.7, 1], [1552, 873, 1.2], [1080, 1920, 0.8]]) {
            const s = { w: w, h: h, room: { x: 30, y: 70, w: w * 0.62, h: h * 0.8 }, free: { l: 322 * u, t: 84 * u, r: w - 320 * u, b: h - 76 * u } }, r = Space.reach(Space.pose("all", s), w, h)
            for (const [ok, side] of [[r.l >= s.free.l - 2, "left"], [r.r <= s.free.r + 2, "right"], [r.t >= s.free.t - 2, "top"], [r.b <= s.free.b + 2, "bottom"]]) verify(ok, side + " on " + w + "x" + h + ": " + JSON.stringify(r))
        }
        // where there's room it stands as it was drawn
        const wide = Object.assign({ free: { l: 322, t: 60, r: 1920, b: 1190 } }, o)
        compare(JSON.stringify(Space.pose("all", wide)), JSON.stringify(Space.pose("all", o)))
    }
    function test_flat_fits_its_room() {
        const m = Space.matrix(Space.pose("flat", o), 0, o.w, o.h), a = Space.spot(m, 0, 0), b = Space.spot(m, o.w, o.h)
        verify(a.x >= o.room.x - 0.5 && a.y >= o.room.y - 0.5 && b.x <= o.room.x + o.room.w + 0.5 && b.y <= o.room.y + o.room.h + 0.5)
    }
    function test_a_part_comes_before_the_glass_over_it() {
        const m = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
        const planes = [{ layer: "taskbar", m: m, w: 100, h: 100, parts: [{ id: "pins", x: 0, y: 90, w: 50, h: 10 }] }, { layer: "desktop", m: m, w: 100, h: 100, parts: [{ id: "clock", x: 10, y: 10, w: 20, h: 20 }] }]
        compare(Space.hit(planes, 15, 15), { layer: "desktop", part: "clock" })
        compare(Space.hit(planes, 15, 95), { layer: "taskbar", part: "pins" })
        compare(Space.hit(planes, 70, 50), { layer: "taskbar", part: "" })
        compare(Space.hit(planes, 170, 50), null)
    }
    function test_whats_seen_comes_before_whats_behind_it() {
        const flat = Space.matrix(Space.pose("home", o), 0, 2226, 1252), box = (x, y, w, h) => ({ x: x, y: y, w: w, h: h })
        const planes = [{ layer: "launcher", m: flat, w: 2226, h: 1252, parts: [], solid: [box(100, 100, 400, 400)] },
                        { layer: "desktop", m: flat, w: 2226, h: 1252, parts: [Object.assign({ id: "clock" }, box(300, 300, 400, 400))] }]
        compare(Space.hit(planes, 350, 350), { layer: "launcher", part: "" })
        compare(Space.hit(planes, 600, 600), { layer: "desktop", part: "clock" })
        compare(Space.hit(planes, 900, 900), { layer: "launcher", part: "" })       // (nothing there but the nearest sheet)
    }
    function test_a_layer_that_lights_isnt_a_picture_that_turns() {
        const all = Object.assign(Space.pose("all", o), { away: 1, taskbar: 200 })
        verify(!Space.swings(all, Object.assign({}, all, { taskbar: 231 })))
        verify(Space.swings(all, Object.assign(Space.pose("open", o), { away: 1 })))
        verify(Space.swings(null, all))
    }
    function test_which_window_is_which_layer() {
        const scr = { name: "DP-1", x: 100, y: 0, w: 1000, h: 600 }
        const win = more => Object.assign({ id: "a", screen: "DP-1", x: 100, y: 0, w: 10, h: 10, bx: 100, by: 0, bw: 12, bh: 12, layer: 2, type: 0, cls: "kate", normal: true, desktop: false, dock: false }, more)
        const of = more => Object.entries(Space.sort([win(more)], scr)).filter(e => e[1].length).map(e => e[0]).join()
        compare(of({}), "windows")
        compare(of({ layer: 9 }), "")
        compare(of({ screen: "DP-2" }), "")
        compare(of({ cls: "plasmashell", desktop: true }), "desktop")
        compare(of({ cls: "plasmashell", dock: true, layer: 3 }), "taskbar")
        compare(of({ cls: "plasmashell", type: 8, layer: 1 }), "taskbar")
        compare(of({ cls: "plasmashell", type: 8, layer: 3 }), "launcher")
        compare(of({ cls: "plasmashell", type: 8, layer: 9 }), "")
        compare(of({ cls: "plasmashell", type: 0, layer: 3 }), "panels")
        compare(Space.sort([win({ x: 300 })], scr).windows[0].x, 200)          // (on its screen)
        // another screen's desktop: its widgets, taskbar and windows, without the window its wallpaper is painted on; the launcher is this one's
        const other = { name: "HDMI-A-1", x: -500, y: 0, w: 500, h: 900 }, there = more => win(Object.assign({ screen: "HDMI-A-1", x: -400 }, more))
        const all = Space.sortOther([there({ id: "wall", cls: "plasmashell", desktop: true }), there({ id: "clock", cls: "plasmashell", type: 1, layer: 1 }), there({ id: "kate" }),
                                     win({ id: "here" }), win({ id: "launcher", cls: "plasmashell", type: 8, layer: 3 })], other, scr)
        compare(all.desktop.map(w => w.id), ["clock"])
        compare(all.windows.map(w => w.id + " " + w.x), ["kate 100"])
        compare(all.launcher.map(w => w.id), ["launcher"])
    }
    function test_another_screen_fits_where_this_one_does() {
        const p = Space.pose("flat", o), m = Space.matrix(p, 0, o.w, o.h)
        compare(Space.fitted(m, o.w, o.h, o.w, o.h), m)
        const tall = Space.fitted(m, o.w, o.h, 1080, 1920), a = Space.spot(tall, 0, 0), b = Space.spot(tall, 1080, 1920), A = Space.spot(m, 0, 0), B = Space.spot(m, o.w, o.h)
        verify(Math.abs(a.y - A.y) < 0.5 && Math.abs(b.y - B.y) < 0.5, "as high as it")
        verify(Math.abs((a.x + b.x) - (A.x + B.x)) < 1, "in the middle")
        const back = Space.under(tall, a.x, a.y)
        verify(Math.abs(back.x) < 0.01 && Math.abs(back.y) < 0.01)
    }

    // ---- the taskbar in its picture, close by ----
    function test_close_by_the_taskbar_is_all_there() {
        const box = { l: 50, t: 112, r: 2176, b: 1016 }, sheet = 1522
        for (const [w, h] of [[2226, 1252], [2400, 1350], [1080, 1920], [3440, 1440]]) for (const edge of ["bottom", "top", "left", "right"]) {
            const c = Space.close(edge, box, sheet, o.w, o.h, { w: w, h: h }), m = Space.fitted(Space.matrix(Space.pose("bar", Object.assign({ close: c }, o)), 0, o.w, o.h), o.w, o.h, w, h)
            const a = Space.spot(m, 0, 0), b = Space.spot(m, w, h), name = edge + " of " + w + "x" + h
            const at = { bottom: [b.y, box.b], top: [a.y, box.t], left: [a.x, box.l], right: [b.x, sheet] }[edge]
            fuzzyCompare(at[0], at[1], 0.5, name)                       // its edge is where it's cut off, and all of it, from one end to the other, is seen
            if (edge === "left" || edge === "right") verify(a.y >= box.t - 0.5 && b.y <= box.b + 0.5, name)
            else verify(a.x >= box.l - 0.5 && b.x <= box.r + 0.5, name)
            verify(c.l >= box.l && c.t >= box.t && c.r <= box.r && c.b <= box.b && c.r > c.l && c.b > c.t, name)
            fuzzyCompare(Space.spot(m, 100, 0).x - a.x, 100 * c.size, 0.5, name)
        }
    }
    function test_where_a_new_widget_would_go() {
        const isl = (id, items) => ({ id: id, items: items }), l = { zones: { start: [isl("go", [1]), isl("pins", [2, 3])], center: [], end: [isl("time", [4])] }, stash: [] }
        const geo = { islands: { go: { pos: 0, len: 50 }, pins: { pos: 66, len: 100 }, time: { pos: 900, len: 100 } }, items: { 1: { pos: 0, len: 50 }, 2: { pos: 70, len: 40 }, 3: { pos: 112, len: 40 }, 4: { pos: 905, len: 90 } } }
        const at = p => Bench.gap(p, l, geo, 1000)
        compare(at({ zone: "start", kind: "new", index: 1 }), 58)
        compare(at({ zone: "start", kind: "new", index: 2 }), 174)
        compare(at({ zone: "start", kind: "new", index: 0 }), 0)
        compare(at({ zone: "start", kind: "into", island: 1, index: 1 }), 110)
        compare(at({ zone: "start", kind: "into", island: 1, index: 0 }), 70)
        compare(at({ zone: "center", kind: "new", index: 0 }), 500)
        compare(at({ zone: "end", kind: "new", index: 1 }), 1000)
    }
    function test_it_lines_up_on_the_way() {
        const u = Spots.unit(1600, 900), box = { w: 200, h: 100 }
        compare(Spots.put(box, 705, 400, [], 1600, 900, 8).x, 700)              // (the middle)
        compare(Spots.put(box, 80 * u + 3, 400, [], 1600, 900, 8).x, 80 * u)     // (the edge's room)
        const by = Spots.put(box, 304, 204, [{ x: 300, y: 500, w: 200, h: 80 }], 1600, 900, 8)
        compare(by.x, 300); compare(by.lines, [{ x: 300 }])
        const off = Spots.put(box, 5000, -50, [], 1600, 900, 8)
        compare(off.x, 1400); compare(off.y, 0)                                  // (never off the screen)
    }

    // ---- the sheets: a stand-in for what's on a desktop (Here.qml) ----
    // `values`: what's set besides the defaults; the rest is Atom's own things and settings, as they come
    function here(more, values) {
        const own = Own.THINGS, all = kind => own[kind] || [], options = {}
        for (const k in own) for (const t of own[k]) for (const o of t.options || []) if (o.path) options[o.path] = o
        const mods = [{ id: "own", name: "Ours", own: true, on: true, here: true, auto: true, line: "It does.", icon: "star", needs: "Ours", missing: [] }, { id: "added", name: "Theirs", own: false, on: false, here: false, line: "", needs: "Needs theirs", missing: ["theirs"] }]
        for (const m of mods) options["modules." + m.id + ".mode"] = { path: "modules." + m.id + ".mode", name: m.name, line: "", kind: "choice", of: ["auto", "on", "off"], "default": "auto" }
        const bar = { "bar.style": "islands", "bar.way": "", "bar.which": 1, "bar.window.location": "bottom", "bar.window.lengthMode": "custom", "bar.window.alignment": "center", "bar.window.thickness": 52, "bar.window.hiding": "none", "bar.window.opacity": "adaptive", "bar.window.floats": "off", "bar.window.focusShortcut": "" }
        const w = (id, plugin, group) => ({ id: id, applet: {}, plugin: plugin, known: true, name: plugin, line: "One.", icon: "", symbol: "star", group: group || "atom", module: "", shows: true, own: group === "kde" })
        const things = { 2: w(2, "com.viviatech.launcher"), 3: w(3, "com.viviatech.clock"), 4: w(4, "com.viviatech.status"), 5: w(5, "org.kde.plasma.notes", "kde") }
        const islands = [{ id: "go", zone: "start", name: "Launcher", props: {}, items: [things[2]] }, { id: "both", zone: "end", name: "Status", props: {}, items: [things[3], things[4]] }, { id: "notes", zone: "center", name: "Notes", props: {}, items: [things[5]] }]
        const c = {
            asked: [],
            option: p => { const m = /^(desk\..+)-\d+(\.\w+)$/.exec(p); return Declared.SETTINGS[p] || options[p] || (m && options[m[1] + m[2]]) || (p === "ui.size" ? {} : null) },
            get: p => { if (values && p in values) return values[p]; if (p.startsWith("bar.")) return bar[p]; const opt = c.option(p); c.asked.push(p); return opt ? opt["default"] : undefined },
            answers: opt => opt.of ? opt.of.map(v => [v, (opt.names || {})[v] || v]) : opt.thing ? all(opt.thing).map(t => [t.key, t.name]) : [],
            said: p => String(c.get(p)), nameOf: (kind, key) => (c.thing(kind, key) || { name: "" }).name, things: all, thing: (kind, key) => all(kind).find(t => t.key === key) || null, module: id => ({ options: [] }),
            material: id => c.thing("material", id), surfaces: ["taskbar", "launcher", "panels", "windows", "keyboard"], ownKeys: { amount: 0.1, outline: 0.1 }, tintAmount: 0.1, addsOf: area => ["material", "tint", "amount", "frost", "outline", "readable"].filter(k => (area + "." + k) in Declared.SETTINGS), glass: area => ({ amount: 0.1, frost: 4 }),
            there: p => ({ "sounds.set": [["ocean", "Ocean"]], "pointer.theme": [["breeze", "Breeze"]], "windows.frame": [["org.kde.klassy", "Klassy"]], "apps.style": [["breeze", "Breeze"]] })[p] || [],
            kinds: { widget: { name: "Widgets", icon: "widgets", own: false }, addon: { name: "Add-ons", icon: "extension", own: true } }, monos: ["Mono"], fonts: ["Sans", "Mono"], greets: { login: true, start: false, can: { login: true, start: true } },
            pointers: [{ id: "breeze", name: "Breeze", pictures: {} }], pointer: null, kdeLooks: [{ id: "org.kde.breeze", name: "Breeze", by: "KDE", picture: "", parts: [{ id: "colours", name: "Colours", line: "" }] }], leading: { id: "A", label: "Main" }, model: { since: [1, 2], readyLook: "" },
            seesThrough: id => true, blurs: id => false, touched: area => true, usual: p => false,
            widgets: [{ id: "clock", thing: c_thing("widget", "clock"), name: "Clock", sum: "" }, { id: "clock-2", thing: c_thing("widget", "clock"), name: "Clock 2", sum: "" }], stand: null, pictured: true, onDesk: id => null,
            kdeThere: [{ id: "kde-31", num: 31, plugin: "org.x", name: "Sticky Note", line: "", icon: "x", applet: null, box: { x: 0, y: 0, w: 9, h: 9 }, rim: { x: 0, y: 0, w: 0, h: 0 } }], kdeCould: [w("x", "org.x", "kde")],
            panels: all("panel").filter(p => !p.inner), keysOf: p => "Meta+C", modules: mods, moduleOn: id => id === "own" || id === "keyboard_lights", moodNow: "soft", moodName: "Soft", ownAccents: false, accent: role => "#ff0000", walls: [{ id: "/a.jpg", name: "A" }], wallName: "A",
            looks: [], ready: [], iconThemes: [], iconName: "Atom", lockName: "Monument", keyboards: [{ id: "asus", name: "Laptop", ready: true }, { id: "logi", name: "Desk", ready: false }], many: true, all: false, gpus: 2, overlap: "Two overlap.", leadName: "Main",
            screens: [{ id: "A", name: "DP-1", label: "Main", lead: true, x: 0, y: 0, w: 2226, h: 1252 }, { id: "B", name: "DP-2", label: "4K", x: 2227, y: 0, w: 2400, h: 1350 }], shown: { id: "A", name: "DP-1", label: "Main", w: 2226, h: 1252 }, steps: [{ id: 1, did: "New wallpaper" }], depth: { on: false, modelMB: 27, runtimeMB: 51, installed: false }, depthOn: true, depthNow: null, kdePanels: [{ bar: 9, on: "DP-1" }],
            barNow: { bar: 1 }, islandOptions: [{ id: "role", kind: "choice", name: "Role", of: ["plain", "jewel"] }],
            book: { can: true, pages: ["General", "Look"], page: 0, rows: [], asks: null, trouble: "" },
            arrangement: { bars: [{}, {}], named: [{ id: 1, name: "Bottom" }, { id: 2, name: "Top" }], second: false, every: false, islands: islands, things: things, island: id => islands.find(i => i.id === id) || null, path: id => ["taskbar", "both", String(id)], away: [w(7, "com.viviatech.storage")], more: [w("x", "org.x", "kde")], ways: [{ id: "a", name: "One" }, { id: "b", name: "Two" }] }
        }
        return Object.assign(c, more || {})
    }
    function c_thing(kind, key) { return Own.THINGS[kind].find(t => t.key === key) }
    // every sheet there is, as far down as it goes: f(at, sheet)
    function each(c, f) {
        const down = (at, n) => {
            const s = Places.sheet(c, at)
            verify(s, "no sheet at " + at.join("/"))
            f(at, s)
            if (n < 4) for (const g of s.groups) for (const r of g.rows) {
                if (r.t === "Door" && r.to && !r.whole) down(at.concat(r.to), n + 1)
                if (r.t === "Door" && r.whole) verify(Places.levels(c, [].concat(r.to)).length === [].concat(r.to).length, at.join("/") + ": a door to nowhere, " + r.to)
                if (r.t === "Things") for (const t of r.of) down(at.concat(t.to), n + 1)
            }
        }
        for (const p of Places.there(c, Places.all())) down([p.id], 1)
        for (const [id, part] of [["taskbar", "all"], ["wall", "online"], ["addons", "make"]]) f([id, part], Places.sheet(c, [id, part]))
    }
    function test_every_sheet_has_a_name_and_rows() {
        each(here(), (at, s) => {
            verify(s.name && s.icon, at.join("/"))
            verify(s.groups.length && s.groups.every(g => g && Array.isArray(g.rows)), at.join("/"))
            for (const g of s.groups) for (const r of g.rows) verify(r.t && (r.key || r.path), at.join("/") + ": a row without a kind or a key")
        })
    }
    function test_every_setting_is_declared() {
        const c = here()
        each(c, (at, s) => { for (const g of s.groups) for (const r of g.rows) if (r.path && !r.path.startsWith("bar.") && !r.path.startsWith("widget.") && !r.path.startsWith("lights.") && !r.path.startsWith("here.")) verify(c.option(r.path) || r.option, at.join("/") + ": " + r.path) })
        for (const p of c.asked) verify(c.option(p) || /^(lights|bar|widget|here)\./.test(p), "nobody declares " + p)
    }
    function test_two_rows_never_share_a_key() {
        each(here(), (at, s) => { for (const g of s.groups) { const keys = g.rows.map(r => r.key || r.path); compare(keys.length, new Set(keys).size, at.join("/") + ": " + keys) } })
    }
    function test_with_next_to_nothing() {            // (one screen, no taskbar, no widgets, nothing added, nothing changed)
        const bare = here({ many: false, widgets: [], kdeThere: [], kdeCould: [], keyboards: [], modules: [], steps: [], overlap: "", kdePanels: [], walls: [], barNow: null, all: false, screens: [{ id: "A", name: "DP-1", label: "Main" }],
                            arrangement: { bars: [], named: [], second: false, every: false, islands: [], things: {}, island: () => null, path: () => ["taskbar"], away: [], more: [], ways: [] } })
        each(bare, (at, s) => { for (const g of s.groups) for (const r of g.rows) verify(r, at.join("/")) })
        verify(!Places.there(bare, Places.EVERY).some(p => p.id === "lights"))
    }
    function test_the_depth_effect_says_what_it_waits_for() {
        const note = (now, value) => Rows.depth(here({ depthNow: now }), value !== "front")
        compare(note(null), null)
        compare(note({ state: "ready" }), null)
        compare(note({ state: "setup", step: "model", done: 9e6, total: 27e6, progress: 0.3 }).progress, 0.3)
        verify(note({ state: "setup", step: "model", done: 9e6, total: 27e6 }).line.indexOf("9 of 27 MB") >= 0)
        compare(note({ state: "error", message: "No room." }).acts[0].run, "depthAgain")
        compare(note({ state: "error", message: "No room." }, "front"), null)              // (nobody waits for it)
    }
    function test_what_stands_in_front_is_under_the_picture() {
        const sheet = seen => Places.sheet(here({ pictured: seen }), ["desktop", "clock"]), has = s => s.groups.some(g => g.rows.some(r => r.path === "desk.clock.depth"))
        compare([sheet(true).tray, has(sheet(true)), sheet(true).under[0].path], ["Depth", false, "desk.clock.depth"])
        verify(has(sheet(false)), "another screen's: there's no picture to show it with")
        compare(Find.found(Find.all(here(), []), "depth effect")[0].to, ["desktop", "clock"])
    }
    function test_a_second_taskbar() {
        const rows = c => [].concat(...Places.sheet(c, ["taskbar"]).groups.map(g => g.rows))
        const two = here(), one = here(); one.arrangement.bars = [{}]; one.arrangement.named = [{ id: 1, name: "Bottom" }]
        verify(rows(two).some(r => r.path === "bar.which"))
        verify(!rows(one).some(r => r.path === "bar.which"))
        verify(rows(one).some(r => r.acts && r.acts.some(a => a.run === "newBar")))
        verify(!rows(two).some(r => r.acts && r.acts.some(a => a.run === "newBar")))
    }
    function test_way() {
        const c = here()
        compare(Places.way(c, ["taskbar", "3"]), ["taskbar", "both", "3"])              // (a widget by its number alone)
        compare(Places.way(c, ["taskbar", "elsewhere", "3"]), ["taskbar", "both", "3"])  // (one that was on another island before: an Undo)
        compare(Places.levels(c, ["taskbar", "both", "3"]).length, 3)
        compare(Places.levels(c, ["taskbar", "gone", "3"]).length, 1)
        compare(Places.levels(c, ["nowhere"]).length, 0)
    }

    // ---- a KDE widget's settings as rows ----
    function test_kde_controls() {
        const rows = [{ id: "a", kind: "check", name: "Seconds", section: "", value: true }, { id: "b", kind: "combo", name: "Font", section: "Look", of: ["One", "Two"], value: 0 }, { id: "c", kind: "spin", name: "Wide", section: "Look", lo: 0, hi: 9000, step: 1, value: 4, shown: "4 px" },
                      { id: "d", kind: "button", name: "Add…", section: "Look", icon: "list-add" }, { id: "e", kind: "button", name: "Take away", section: "Look", icon: "" }, { id: "f", kind: "keys", name: "Its keys", section: "Look", value: "" }]
        const book = { can: true, pages: ["General", "Look"], page: 0, rows: rows, asks: null, trouble: "" }, g = Kde.groups(book)
        compare(g.map(x => x.name), ["", "", "Look"])
        compare(g[2].rows.map(r => r.t), ["Choice", "Count", "Acts", "Key"])                // (two buttons side by side are one row; a long run is typed)
        compare(g[2].rows[1].option.unit, "px")
        compare(g[2].rows[2].acts.length, 2)
        const asked = Kde.groups(Object.assign({}, book, { asks: { is: "menu", of: ["Up", "Down"], from: "d" } }))
        verify(asked[2].rows.some(r => r.key === "menu"))
        verify(Kde.groups({ can: false })[0].rows[0].t === "Note")
        verify(Kde.groups(Object.assign({}, book, { trouble: "It broke\nhere" }))[1].rows[0].line === "It broke")
    }

    // ---- Find ----
    function first(typed) { const c = here(), hits = Find.found(Find.all(c, [{ id: "kcm_mouse", name: "Mouse", line: "", words: "scroll speed" }]), typed, 8); return hits[0] || {} }
    function test_find() {
        compare(first("wallpaper").to, ["wall"])
        compare(first("hours").row.endsWith("clock.hours"), true)
        compare(first("mouse").far, "kcm_mouse")                                 // (what's in Settings is found too)
        compare(first("color").to, ["colours"]); compare(first("colour").to, ["colours"])
        compare(first("qwertyuiop"), {})
        compare(Find.found([], "x", 8), []); compare(Find.found(Find.all(here(), []), "  ", 8), [])
        const names = Find.found(Find.all(here(), []), "taskbar", 8).map(h => h.name + "/" + (h.to || []).join("/") + (h.row || "") + (h.run || ""))
        compare(names.length, new Set(names).size)                               // (nothing twice)
    }

    // ---- Deeds (B6: Open it opens on the page's screen) ----
    // ---- the top of the page: the way here, every place, the tools ----
    Component {
        id: headerMade
        Cz.Header {
            property real k: 1
            ui: Cz.Ui { pal: RicePalette { given: true; values: ({ primary: "#7aa2f7", surfaceHigh: "#20222c" }) } }
            height: 46
            layers: Places.LAYERS
            every: Places.EVERY
        }
    }
    function test_the_top_never_runs_into_itself() {
        const head = createTemporaryObject(headerMade, root)
        verify(head)
        const u = head.ui.d(1000) / 1000
        const ways = [["Customize"], ["Customize", "Taskbar"], ["Customize", "Taskbar", "App drawer"], ["Customize", "Lock and login", "What stands there"], ["Customize", "Desktop", "Analog Clock", "Appearance"]]
        const screens = n => Array.from({ length: n }, (_, i) => ({ name: "DP-" + i, label: "Screen " + i, picture: "", w: 2560, h: 1440 - 120 * i }))
        for (const wide of [2126, 1568, 1420, 1100]) for (const n of [1, 4]) for (const way of ways) {
            head.width = wide * u
            head.screens = screens(n)
            head.at = way.length > 1 ? [Places.LAYERS.concat(Places.EVERY).find(p => p.name === way[1]).id].concat(way.slice(2)) : []
            head.crumbs = way.map((name, i) => ({ name: name, at: head.at.slice(0, i) }))
            wait(20)
            const said = way.join(" > ") + ", " + n + " screens, " + wide + ": "
            if (head.nav.opacity === 0 && !head.nav.visible) { verify(way.length === 1 || wide < 1500, said + "the places are gone"); continue }
            tryVerify(() => head.nav.x + head.nav.width <= head.tools.x - 8 && head.nav.x >= head.trail.width + 8, 1500,
                      said + JSON.stringify([head.trail.width, head.nav.x, head.nav.width, head.tools.x, head.brief, head.snug]))
        }
    }

    Component {
        id: deedsBox
        Item {
            id: boxItem
            property alias commands: cmd
            property alias here: hr
            property alias deeds: dd
            property var pageObj: ({ screenName: "DP-1", at: ["panels", "control"], leave: f => f(), go: () => {}, back: () => {}, say: () => {}, ask: () => {}, menu: () => {} })
            Cz.Commands { id: cmd; screenName: "DP-1" }
            Cz.Here { id: hr; model: cmd }
            Cz.Deeds { id: dd; c: hr; page: boxItem.pageObj }
        }
    }
    function test_open_panel_opens_on_the_pages_screen() {
        const box = createTemporaryObject(deedsBox, this)
        verify(box)
        Shell.close(Shell.kind, true)
        Shell.open("customize", "DP-1")
        box.deeds.run("openPanel", "control")
        compare(Shell.kind, "control")
        compare(Shell.screen, "DP-1")
        Shell.close(Shell.kind, true)
    }

    // ---- B8: Taskbar and Whole look screen copies call `bar copy` / `look copy` ----
    function test_screen_copies_call_bar_copy_and_look_copy() {
        verify(Places.copies("look"), "Whole look should support screen copies")
        const box = createTemporaryObject(deedsBox, this)
        verify(box)
        box.commands.now = { key: "busy" }
        box.commands.page = {
            screens: [{ id: "A", name: "DP-1", label: "Main", image: "/a.png" }, { id: "B", name: "DP-2", label: "4K", image: "/b.png" }],
            walls: [], pending: [], ready: [], presets: [], bar: { screens: {} }
        }
        box.pageObj.at = ["look"]
        box.deeds.run("alike")
        compare(box.commands.queue.map(q => q.argv.slice(2)), [["look", "copy", "--screen", "DP-1"]])
        box.commands.queue = []
        box.deeds.run("theirs", "DP-2")
        compare(box.commands.queue.map(q => q.argv.slice(2)), [["look", "copy", "--screen", "DP-2", "--to", "DP-1"]])
        box.commands.queue = []
        box.pageObj.at = ["taskbar"]
        box.deeds.run("theirs", "DP-2")
        compare(box.commands.queue.map(q => q.argv.slice(2)), [["bar", "copy", "--screen", "DP-2", "--to", "DP-1"]])
        box.commands.queue = []
        box.deeds.run("alike")          // (no bar on this screen: must not crash)
        compare(box.commands.queue.length, 0)
        box.commands.page = Object.assign({}, box.commands.page, { bar: { screens: { "DP-1": { bar: 11, style: "islands", options: {} } } } })
        box.deeds.run("copyBar")
        compare(box.commands.queue.map(q => q.argv.slice(2)), [["bar", "copy", "--bar", "11"]])
        box.commands.queue = []
        box.deeds.run("alike")
        compare(box.commands.queue.map(q => q.argv.slice(2)), [["bar", "copy", "--bar", "11"]])
    }

    // ---- B9: Taken shortcut speaks plainly with "Use it here" (--take) ----
    Component {
        id: keyRowBox
        Item {
            id: kb
            width: 560; height: 220
            property alias row: kr
            property var calls: []
            property var uiObj: Cz.Ui { pal: RicePalette { given: true; values: ({ primary: "#7aa2f7", secondary: "#bb9af7", tertiary: "#7dcfff", surfaceLowest: "#101014", surfaceHigh: "#20222c", fg: "#ffffff", fgDim: "#a0a4b8", light: false }) } }
            property var hostObj: ({
                key: (panel, code, say) => {
                    kb.calls.push([panel.key, code])
                    if (typeof code === "number" && code === (0x10000000 | 0x44))
                        say({ code: code, holders: ["Peek at Desktop (KWin)"] })
                    else if (typeof code === "object" && code && code.take)
                        say(null)
                },
                takeKeys: () => {}
            })
            Cz.Commands { id: cmd; screenName: "DP-1" }
            Cz.Here { id: hr; model: cmd }
            RowWidgets.KeyRow {
                id: kr
                width: 560
                ui: kb.uiObj
                c: hr
                host: kb.hostObj
                spec: ({ panel: { key: "control", name: "Control Center" }, name: "Opens with" })
            }
        }
    }
    function test_taken_shortcut_speaks_plainly_with_use_it_here() {
        const box = createTemporaryObject(keyRowBox, root)
        verify(box)
        const superD = 0x10000000 | 0x44
        box.row.take(superD)
        verify(box.row.taken, "KeyRow should store taken conflict info")
        compare(box.row.takenLine, "Super+D is already Peek at Desktop's.")
        let btn = null
        const findBtn = it => {
            for (let i = 0; i < it.children.length; i++) {
                const ch = it.children[i]
                if (ch.focusStop === true && ch.label === "Use it here") { btn = ch; return }
                findBtn(ch)
            }
        }
        findBtn(box.row)
        verify(btn && btn.visible, "Use it here button should be visible and a focusStop")
        btn.activate()
        compare(box.calls.length, 2)
        compare(box.calls[1][0], "control")
        compare(box.calls[1][1].code, superD)
        compare(box.calls[1][1].take, true)
        verify(!box.row.taken, "Conflict clears after taking")
        // Verify Deeds.keyAnswered parses JSON conflicts cleanly
        const dbox = createTemporaryObject(deedsBox, root)
        let heard = null
        dbox.deeds.keyCode = superD
        dbox.deeds.saying = x => heard = x
        dbox.deeds.keyAnswered(0, JSON.stringify({ ok: false, holders: ["Peek at Desktop (KWin)"] }), "")
        compare(heard.code, superD)
        compare(heard.holders, ["Peek at Desktop (KWin)"])
        dbox.deeds.keyAnswered(0, JSON.stringify({ ok: true }), "")
        compare(heard, null)
    }

    // ---- B10: BackDot comes last in a row for keys, and focus starts on the chosen option ----
    Component {
        id: focusRowBox
        Item {
            id: fb
            width: 560; height: 400
            property alias walk: wk
            property alias kept: kp
            property alias choiceRow: cr
            property alias choiceMenuRow: cmr
            property alias cardsRow: ir
            property var uiObj: Cz.Ui { pal: RicePalette { given: true; values: ({ primary: "#7aa2f7", secondary: "#bb9af7", tertiary: "#7dcfff", surfaceLowest: "#101014", surfaceHigh: "#20222c", fg: "#ffffff", fgDim: "#a0a4b8", light: false }) } }
            property var hostObj: ({ sheetView: null, menu: () => {}, run: () => {}, go: () => {} })
            Cz.Commands { id: cmd; screenName: "DP-1" }
            Cz.Here { id: hr; model: cmd }
            Item {
                id: rowsHolder
                width: 560; height: 400
                RowWidgets.IconsRow {
                    id: ir
                    width: 560
                    ui: fb.uiObj; c: hr; host: fb.hostObj
                    spec: ({ path: "icons.set", name: "Set" })
                }
                RowWidgets.ChoiceRow {
                    id: cr
                    y: 200; width: 560
                    ui: fb.uiObj; c: hr; host: fb.hostObj
                    spec: ({ path: "strip.look", name: "It shows" })
                }
                RowWidgets.ChoiceRow {
                    id: cmr
                    y: 300; width: 560
                    ui: fb.uiObj; c: hr; host: fb.hostObj
                    spec: ({ path: "osd.place", name: "Where", of: [["a", "Alpha long label"], ["b", "Beta long label"], ["c", "Gamma long label"], ["d", "Delta long label"], ["e", "Epsilon long label"], ["f", "Zeta long label"]] })
                }
            }
            Parts.Walker { id: wk; anchors.fill: parent; page: rowsHolder; pal: fb.uiObj.pal }
            Cz.KeyPlace { id: kp; walk: wk; sheets: ({ front: { rows: rowsHolder } }) }
        }
    }
    function test_backdot_comes_last_and_focus_starts_on_chosen_option() {
        const box = createTemporaryObject(focusRowBox, root)
        verify(box)
        box.cardsRow.c.iconThemes = [
            { id: "Papirus-Rice", name: "Atom's coloured set", samples: [], missing: false, atoms: true },
            { id: "breeze", name: "Breeze", samples: [], missing: false, atoms: false },
            { id: "Papirus", name: "Papirus", samples: [], missing: false, atoms: false }
        ]
        box.cardsRow.c.drafts = { "icons.set": "Papirus", "strip.look": "line", "osd.place": "b" }
        const stopsOf = r => box.walk.stops().filter(s => { for (let p = s; p; p = p.parent) if (p === r) return true; return false })
        const iconStops = stopsOf(box.cardsRow)
        verify(iconStops.length >= 4, "IconsRow should have 3 cards + BackDot")
        verify(iconStops[iconStops.length - 1].label.startsWith("Back to normal:"), "BackDot must be last in CardsRow, got: " + iconStops.map(s => s.label))
        const choiceStops = stopsOf(box.choiceRow)
        verify(choiceStops.length >= 3, "ChoiceRow should have 2 options + BackDot")
        verify(choiceStops[choiceStops.length - 1].label.startsWith("Back to normal:"), "BackDot must be last in ChoiceRow, got: " + choiceStops.map(s => s.label))
        const menuStops = stopsOf(box.choiceMenuRow)
        verify(menuStops.length === 2, "Dropdown ChoiceRow should have field + BackDot")
        verify(menuStops[menuStops.length - 1].label.startsWith("Back to normal:"), "BackDot must be last in dropdown ChoiceRow, got: " + menuStops.map(s => s.label))
        const first = box.kept.start()
        verify(first, "KeyPlace.start() should find a stop")
        compare(first.label, "Set: Papirus")
    }

    // ---- B13: "Every screen" tag tells the truth on sheets with per-screen actions, and pressing it says what it will do ----
    function test_every_screen_tag_tells_truth_and_copy_menu_explains() {
        const c = here()
        // taskbar/all ("Add a widget") and wall/online only affect this screen, never every screen
        const addSheet = Places.sheet(c, ["taskbar", "all"])
        verify(addSheet.groups.some(g => g && Rows.mine(c, g)), "taskbar/all must count as this screen's, not Every screen")
        const onlineSheet = Places.sheet(c, ["wall", "online"])
        verify(onlineSheet.groups.some(g => g && Rows.mine(c, g)), "wall/online must count as this screen's, not Every screen")
        // a KDE widget sheet on the taskbar (notes, id 5) only affects this screen's taskbar
        const kdeSheet = Places.sheet(c, ["taskbar", "notes"])
        verify(kdeSheet.groups.some(g => g && Rows.mine(c, g)), "taskbar KDE widget sheet must count as this screen's")
        // a truly global sheet (sounds, icons) is still Every screen
        const soundsSheet = Places.sheet(c, ["sounds"])
        verify(!soundsSheet.groups.some(g => g && Rows.mine(c, g)), "sounds is Every screen")
        // pressing the tag says what it will copy for each copyable place
        for (const id of ["wall", "desktop", "taskbar", "look", "colours", "windows", "launcher", "panels", "screens"]) {
            const info = Rows.copyInfo(id, "Main", "4K")
            verify(info && info.about && info.put && info.take, "copyInfo must describe " + id)
        }
        verify(Rows.copyInfo("taskbar", "Main", "4K").about.indexOf("size") >= 0, "taskbar copy note mentions size stays each screen's own")
        verify(Rows.copyInfo("look", "Main", "4K").about.indexOf("size") >= 0, "look copy note mentions size stays each screen's own")
    }

    // ---- B14: Plain settings go through Commands (footer Undo + save error reporting) ----
    function test_plain_settings_queue_in_commands_and_report_errors() {
        const box = createTemporaryObject(deedsBox, root)
        verify(box)
        const failed = []
        box.commands.failed.connect(why => failed.push(why))
        box.commands.now = { key: "busy" }
        box.commands.page = {
            screens: [{ id: "A", name: "DP-1", label: "Main", image: "/a.png" }],
            walls: [], pending: [], ready: [], presets: [], bar: { screens: {} }
        }
        box.here.set("motion.speed", 1.5)
        box.here.write()
        compare(box.commands.queue.length, 1, "Plain setting must queue through Commands")
        compare(box.commands.queue[0].argv.slice(2, 4), ["settings", "patch"])
        compare(JSON.parse(box.commands.queue[0].argv[4]), { motion: { speed: 1.5 } })
        // When a save fails, Commands emits failed() and Choices clears the unsaved draft
        box.commands.now = box.commands.queue[0]
        box.commands.queue = []
        box.commands.done(1, "", "nothing was changed: disk full")
        compare(failed, ["nothing was changed: disk full"])
        compare(box.here.drafts["motion.speed"], undefined, "Failed save must drop unsaved draft")
    }

    // ---- B15: Portal-backed panels (stats, and enabled add-on panels) are listed under Panels ----
    function test_portal_panels_listed_when_enabled() {
        const box = createTemporaryObject(deedsBox, root)
        verify(box)
        const keys = box.here.panels.map(p => p.key)
        verify(keys.indexOf("stats") >= 0, "System (stats) portal panel must be in Here.panels, got: " + keys)
        const want = Prefs.things("panel").filter(p => !p.inner).map(p => p.key)
        compare(keys, want)
    }

    // ---- B16, B17, B18: wearsReady defaults, bright accents contrast (>= 4.5:1), everywhere adds + None swatch ----
    Component {
        id: accentsBox
        Item {
            id: ab
            width: 560; height: 140
            property bool lightPal: false
            property alias row: ar
            property alias pal: rp
            RicePalette { id: rp; given: true; values: ({ primary: "#ffe082", secondary: "#90caf9", tertiary: "#f8bbd0", surfaceLowest: ab.lightPal ? "#f5f6fa" : "#0e1018", surfaceHigh: ab.lightPal ? "#e2e4ec" : "#222533", fg: ab.lightPal ? "#14161f" : "#ffffff", fgDim: ab.lightPal ? "#4b4e5c" : "#a0a4b8", light: ab.lightPal }) }
            property var uiObj: Cz.Ui { pal: rp }
            property var hostObj: ({})
            Cz.Commands { id: cmd; screenName: "DP-1" }
            Cz.Here { id: hr; model: cmd; pal: rp }
            RowWidgets.AccentsRow {
                id: ar
                width: 560; ui: ab.uiObj; c: hr; host: ab.hostObj
                spec: ({ of: [["colours.primary", "First", ""], ["colours.secondary", "Second", ""], ["colours.tertiary", "Third", ""]] })
            }
        }
    }
    function test_ready_look_marked_when_bar_options_at_default() {
        const box = createTemporaryObject(deedsBox, root)
        verify(box)
        const matSet = {}
        for (const p of box.commands.surfaces) matSet[p + ".material"] = Prefs.get(p + ".material", "A")
        const ready = { id: "solid-ground", name: "Solid ground", bar: { style: "islands", options: { corner: "soft", gap: "normal" } }, set: matSet }
        const other = { id: "northern-light", name: "Northern light", bar: { style: "islands", options: { corner: "round", gap: "wide" } }, set: matSet }
        box.commands.page = {
            screens: [{ id: "A", name: "DP-1", label: "Main", overrides: {} }],
            walls: [], pending: [], ready: [ready, other], presets: [],
            bar: { screens: { "DP-1": { bar: 1, style: "islands", options: {} } } }
        }
        verify(box.commands.wearsReady(ready), "Solid ground should match when islands StyleOptions is empty ({})")
        verify(!box.commands.wearsReady(other), "Northern light should not match default islands StyleOptions")
    }
    function test_bright_accents_meet_wcag_contrast_in_light_and_dark() {
        for (const isLight of [false, true]) {
            const box = createTemporaryObject(accentsBox, root, { lightPal: isLight })
            verify(box)
            for (const swatch of ["#ffffff", "#ffe082", "#7dcfff", "#f5a97f", "#e05a2b", "#1a1b26", "#2e3440"]) {
                box.row.c.drafts = { "colours.primary": swatch, "colours.secondary": swatch, "colours.tertiary": swatch }
                let labelColor = null
                const findLabel = it => {
                    for (let i = 0; i < it.children.length; i++) {
                        const ch = it.children[i]
                        if (ch.text === "First" && ch.color !== undefined) { labelColor = ch.color; return }
                        findLabel(ch)
                    }
                }
                findLabel(box.row)
                verify(labelColor !== null, "Found accent label")
                const ratio = C.contrast(labelColor, swatch)
                verify(ratio >= 4.5, "Contrast on " + swatch + " (light=" + isLight + ") was " + ratio.toFixed(2) + " with " + labelColor)
            }
        }
    }
    function test_use_it_everywhere_copies_tint_and_frost_and_none_not_solid() {
        const box = createTemporaryObject(deedsBox, root)
        verify(box)
        box.here.drafts = { "taskbar.material": "liquid", "taskbar.tint": "primary", "taskbar.amount": 0.4, "taskbar.frost": 8, "taskbar.readable": false }
        const matSheet = Rows.material(box.here, "taskbar", "Material")
        const doActs = matSheet.groups.find(g => g.id === "do").rows[0].acts
        const everyAct = doActs.find(a => a.run === "everywhere")
        verify(everyAct, "Use it everywhere should be offered when surfaces differ")
        box.deeds.run("everywhere", everyAct.with)
        for (const s of ["launcher", "panels", "windows", "keyboard"]) {
            compare(box.here.get(s + ".material"), "liquid", s + ".material")
            compare(box.here.get(s + ".tint"), "primary", s + ".tint")
            compare(box.here.get(s + ".amount"), 0.4, s + ".amount")
            compare(box.here.get(s + ".frost"), 8, s + ".frost")
            compare(box.here.get(s + ".readable"), false, s + ".readable")
        }
        // None card on keyboard.keys must not render as a Swatch with material "solid"
        const matSrc = Qt.resolvedUrl("../../qml/Atom/customize/rows/MaterialsRow.qml")
        const comp = Qt.createComponent(matSrc)
        compare(comp.status, Component.Ready)
        const rp = createTemporaryObject(accentsBox, root)
        const mr = createTemporaryObject(comp, root, {
            width: 560, ui: rp.uiObj, c: box.here,
            host: ({ sheetView: null, swatches: null, shownPal: rp.pal, menu: () => {}, run: () => {} }),
            spec: ({ path: "keyboard.keys.material", area: "keyboard.keys", none: true })
        })
        verify(mr)
        let swatchWithSolidForNone = false
        const checkNone = it => {
            for (let i = 0; i < it.children.length; i++) {
                const ch = it.children[i]
                if (ch.card && ch.card.id === "" && ch.material === "solid") swatchWithSolidForNone = true
                checkNone(ch)
            }
        }
        checkNone(mr)
        verify(!swatchWithSolidForNone, "None material card must not draw Swatch with material='solid'")
    }

    // ---- Item 9: Lighting while keyboard_lights is off + distinct names on Volume and brightness ----
    function test_lights_off_shows_disabled_state_and_osd_names_distinct() {
        const off = here({ moduleOn: id => false }, { "lights.asus.on": true })
        compare(Places.find("lights").sum(off), "Off")
        const sheet = Places.sheet(off, ["lights"])
        const rows = [].concat(...sheet.groups.map(g => g.rows))
        verify(rows.some(r => r.t === "Note" && r.name.toLowerCase().indexOf("off") >= 0), "Lighting should explain keyboard lighting is off")
        verify(rows.some(r => r.t === "Switch" && r.run === "module:keyboard_lights" && r.is === false), "Lighting should offer the switch to turn keyboard_lights on")
        verify(!rows.some(r => r.path === "lights.asus.on"), "Lighting must not show per-keyboard Lights switch as on while module is off")

        const osd = Places.sheet(here({}, { "osd.on": true }), ["panels", "osd"])
        const labels = []
        for (const g of osd.groups) for (const r of g.rows) {
            if (r.t === "Acts") for (const a of r.acts) labels.push(a.name)
            else if (r.path) labels.push(r.name !== undefined ? r.name : (here().option(r.path) || {}).name || "")
        }
        compare(labels.length, new Set(labels).size, "Controls on Volume and brightness must not share a name: " + labels)
        verify(labels.filter(l => l === "Show it").length === 0, "Neither OSD control should be generically called 'Show it': " + labels)
    }

    // ---- Item 10: C-M3..C-M7 guards in our QML/JS files ----
    function test_cm3_borderless_windows_available_outside_klassy() {
        const breeze = here({}, { "windows.frame": "org.kde.breeze" })
        const frameRows = Places.sheet(breeze, ["windows"]).groups.find(g => g.id === "frame").rows
        const barRow = frameRows.find(r => r.path === "windows.bar")
        verify(barRow, "windows.bar must stay available outside Klassy")
        compare(barRow.of.map(a => a[0]), ["normal", "none"])
        const klassy = here({}, { "windows.frame": "org.kde.klassy" })
        const kBar = Places.sheet(klassy, ["windows"]).groups.find(g => g.id === "frame").rows.find(r => r.path === "windows.bar")
        verify(kBar && !kBar.of, "Klassy keeps all windows.bar choices including slim")
    }
    function test_cm4_colour_and_mix_rows_use_shown_pal() {
        const uiPal = createTemporaryObject(Qt.createComponent("data:text/plain,import Rice; RicePalette { given: true; values: ({ primary: '#ff0000', secondary: '#ff0000', tertiary: '#ff0000', surfaceLowest: '#101014', surfaceHigh: '#20222c', fg: '#ffffff', fgDim: '#a0a4b8', light: false }) }"), root)
        const shownPal = createTemporaryObject(Qt.createComponent("data:text/plain,import Rice; RicePalette { given: true; values: ({ primary: '#00ff00', secondary: '#00ff00', tertiary: '#00ff00', surfaceLowest: '#101014', surfaceHigh: '#20222c', fg: '#ffffff', fgDim: '#a0a4b8', light: false }) }"), root)
        const dbox = createTemporaryObject(deedsBox, root)
        const uiObj = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/Ui.qml")), root, { pal: uiPal })
        const host = { shownPal: shownPal, pick: () => {}, swatches: null }
        dbox.here.drafts = { "taskbar.tint": "primary" }
        const colRow = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/ColourRow.qml")), root, { width: 500, ui: uiObj, c: dbox.here, host: host, spec: { path: "taskbar.tint" } })
        const mixRow = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/MixRow.qml")), root, { width: 500, ui: uiObj, c: dbox.here, host: host, spec: { path: "taskbar.tint" } })
        compare(C.hex(colRow.shown), "#00ff00", "ColourRow should resolve tint against host.shownPal")
        compare(C.hex(mixRow.shown), "#00ff00", "MixRow should resolve tint against host.shownPal")
    }
    function test_cm5_faces_row_uses_second_clock_id() {
        const dbox = createTemporaryObject(deedsBox, root)
        const rp = createTemporaryObject(accentsBox, root)
        const fr = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/FacesRow.qml")), root, {
            width: 500, ui: rp.uiObj, c: dbox.here, host: { sheetView: null, shownPal: rp.pal }, spec: { path: "desk.clock-2.face", desk: true }
        })
        compare(fr.widgetId, "clock-2", "FacesRow should derive widget id from path")
    }
    function test_cm6_cm7_guards() {
        const dbox = createTemporaryObject(deedsBox, root)
        const rp = createTemporaryObject(accentsBox, root)
        dbox.commands.now = { key: "busy" }
        // C-M6.3: two rapid undoOnly calls must both stay queued
        dbox.deeds.run("undoOnly", 101)
        dbox.deeds.run("undoOnly", 102)
        compare(dbox.commands.queue.length, 2, "rapid undoOnly calls must not overwrite each other")
        // C-M6.7: DoorRow resolves taskbar.docked swatch material from parent area taskbar
        dbox.here.drafts = { "taskbar.material": "liquid" }
        const dr = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/DoorRow.qml")), root, {
            width: 500, ui: rp.uiObj, c: dbox.here, host: { swatches: null, shownPal: rp.pal, go: () => {}, run: () => {}, at: ["taskbar"] },
            spec: { to: "docked", name: "When a window touches it", mat: "taskbar.docked" }
        })
        compare(dr.swatchMaterial, "liquid", "DoorRow should fall back to parent surface material for taskbar.docked")
        // C-M7: Deeds guards null island and unknown KDE theme
        dbox.deeds.run("putIslandAway", "no-such-island")
        dbox.deeds.run("wearKde", "no-such-theme")
        // C-M7: TilesRow guards missing book.controls entry
        const ran = []
        dbox.here.book = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/WidgetBook.qml")), root, { c: dbox.here })
        const tr = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/TilesRow.qml")), root, {
            width: 500, ui: rp.uiObj, c: dbox.here, host: { run: (n, w) => ran.push([n, w]) },
            spec: { items: [{ id: "missing", on: false, words: ["Tile"] }] }
        })
        let tilePress = null
        const findTile = it => { for (let i = 0; i < it.children.length; i++) { const ch = it.children[i]; if (ch.focusStop === true && ch.label === "Tile") { tilePress = ch; return } findTile(ch) } }
        findTile(tr)
        verify(tilePress)
        tilePress.activate()
        compare(ran, [["widgetPress", "missing"]])
        // C-M7: ScreensRow with empty screens list produces finite height
        dbox.commands.page = { screens: [], walls: [], pending: [], ready: [], presets: [], bar: { screens: {} } }
        const sr = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/ScreensRow.qml")), root, {
            width: 500, ui: rp.uiObj, c: dbox.here, host: { run: () => {} }, spec: { name: "" }
        })
        verify(isFinite(sr.height) && sr.height >= 0, "ScreensRow height must be finite when screens is empty, got: " + sr.height)
        // C-M7: SpotRow with value {} without .at
        dbox.here.drafts = { "desk.clock.place": {} }
        const sp = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/SpotRow.qml")), root, {
            width: 500, ui: rp.uiObj, c: dbox.here, host: { run: () => {} }, spec: { path: "desk.clock.place", widget: "clock" }
        })
        compare(sp.at, "")
        // C-H4: ChoiceRow with empty answers must NOT fit (shows dropdown empty text)
        const emptyChoice = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/ChoiceRow.qml")), root, {
            width: 500, ui: rp.uiObj, c: dbox.here, host: { menu: () => {} }, spec: { name: "By day", of: [], empty: "Pick one" }
        })
        verify(!emptyChoice.fits, "ChoiceRow with 0 answers must not render an empty segmented pill")
    }

    // ---- Item 11: Words, Find ranking/material names, Wallpaper order, Sounds single grid ----
    function test_item11_words_find_wallpaper_and_sounds() {
        const c = here()
        // Words (#9): unclear phrases replaced in our files
        const badNames = ["Night blue in it", "Keyboard by itself", "Dark when the screens are", "How strong they all are", "How strong they are", "It's"]
        for (const p of ["colours.blue", "pad.osk_auto", "lights.dark", "colours.strength"])
            verify(badNames.indexOf((c.option(p) || {}).name) < 0, p + " still has unclear name: " + (c.option(p) || {}).name)
        const colRows = [].concat(...Places.sheet(c, ["colours"]).groups.map(g => g.rows))
        verify(!colRows.some(r => r.name === "How strong they all are"), "colours.strength should not override with unclear wording")
        const modRows = [].concat(...Places.sheet(c, ["addons", "own"]).groups.map(g => g.rows))
        verify(!modRows.some(r => r.name === "It's"), "module mode row should not be named 'It's'")
        verify(modRows.some(r => r.path === "modules.own.mode" && r.name === "Mode"), "module mode row should be named 'Mode'")

        // Find (#11): "transparent" labels each surface's material distinctly
        const all = Find.all(c, [
            { id: "kcm_mouse", name: "Mouse", line: "Pointer and buttons", words: "left-handed scroll speed" },
            { id: "kcm_pulseaudio", name: "Sound", line: "Audio devices", words: "left right balance volume" },
            { id: "kcm_touchpad", name: "Touchpad", line: "Touchpad gestures", words: "left-handed tap" },
            { id: "kcm_lookandfeel", name: "Global Theme", line: "Desktop theme", words: "dark mode light mode theme" }
        ])
        const trans = Find.found(all, "transparent", 8)
        verify(trans.length >= 4, "transparent should find multiple surface materials")
        verify(!trans.some(h => h.name === "Material"), "transparent must not return bare 'Material': " + trans.map(h => h.name))
        verify(trans.some(h => h.name === "Taskbar material"), "transparent should include 'Taskbar material': " + trans.map(h => h.name))
        verify(trans.some(h => h.name === "Windows material"), "transparent should include 'Windows material': " + trans.map(h => h.name))

        // Find (#12): "dark mode" leads to Colours > Mood, and "left" ranks Customize Edge before Settings KCMs
        const dm = Find.found(all, "dark mode", 8)
        verify(dm.length > 0 && dm[0].to && dm[0].to[0] === "colours" && dm[0].name === "Mood",
               "'dark mode' should lead to Colours > Mood, got: " + JSON.stringify(dm.slice(0, 3)))
        const left = Find.found(all, "left", 8)
        const edgeIdx = left.findIndex(h => h.name === "Edge" && h.to && h.to[0] === "taskbar")
        const mouseIdx = left.findIndex(h => h.far === "kcm_mouse")
        verify(edgeIdx >= 0 && edgeIdx < 2, "'left' should rank Edge near the top, got: " + left.map(h => h.name + "(" + (h.far || h.where) + ")"))
        verify(mouseIdx < 0 || edgeIdx < mouseIdx, "'left' must rank Edge before Settings' Mouse")

        // Wallpaper: what brings a picture, the pictures (a few of many: rows/WallsRow.qml), then what there is to set
        const wallRows = [].concat(...Places.sheet(c, ["wall"]).groups.map(g => g.rows)), wallsAt = wallRows.findIndex(r => r.t === "Walls")
        verify(wallRows.findIndex(r => r.t === "Acts" && r.acts.some(a => a.run === "anyWall")) < wallsAt, "the buttons come before the pictures")
        for (const path of ["wallpaper.every", "wallpaper.rest_covered", "wallpaper.folder"]) verify(wallRows.findIndex(r => r.path === path) > wallsAt, path + " comes after them")

        // Sounds shows its grid once, with inline play buttons
        verify(!Places.find("sounds").tray, "Sounds should no longer use a duplicate SoundsTray")
        const soundRows = [].concat(...Places.sheet(c, ["sounds"]).groups.map(g => g.rows))
        const many = soundRows.find(r => r.t === "Many")
        verify(many && many.play === "hear", "Sounds ManyRow should carry play: 'hear'")

        const dbox = createTemporaryObject(deedsBox, root)
        const rp = createTemporaryObject(accentsBox, root)
        const heard = []
        dbox.here.drafts = { "sounds.login": true }
        const mr = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/ManyRow.qml")), root, {
            width: 560, ui: rp.uiObj, c: dbox.here,
            host: { run: (n, w) => heard.push([n, w]) },
            spec: { key: "moments", name: "What makes one", of: [{ path: "sounds.login", icon: "login" }], play: "hear", run: "hearOne" }
        })
        let playBtn = null
        const findPlay = it => { for (let i = 0; i < it.children.length; i++) { const ch = it.children[i]; if (ch.focusStop === true && ch.label && ch.label.startsWith("Hear ")) { playBtn = ch; return } findPlay(ch) } }
        findPlay(mr)
        verify(playBtn && playBtn.visible, "ManyRow with play:'hear' must render a visible focusable play button")
        playBtn.activate()
        compare(heard, [["hear", "sounds.login"]])
        compare(dbox.here.get("sounds.login"), true, "Pressing play must preview without toggling the sound off")

        // Screen tags (#10): middle elision on WallsRow badges and ScreensRow labels
        dbox.commands.page = {
            screens: [{ id: "A", name: "Virtual-0", label: "1080p · Virtual-0", x: 0, y: 0, w: 1920, h: 1080, image: "/a.png", lead: true },
                      { id: "B", name: "Virtual-1", label: "1080p · Virtual-1", x: 1920, y: 0, w: 1920, h: 1080, image: "/b.png", lead: false }],
            walls: [{ path: "/a.png", name: "One", thumb: "", mood: "soft", accent: "#7aa2f7" }],
            pending: [], ready: [], presets: [], bar: { screens: {} }
        }
        const sr = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/ScreensRow.qml")), root, {
            width: 500, ui: rp.uiObj, c: dbox.here, host: { run: () => {} }, spec: { name: "" }
        })
        let scrLabel = null
        const findText = (it, txt) => { for (let i = 0; i < it.children.length; i++) { const ch = it.children[i]; if (ch.text === txt) return ch; const hit = findText(ch, txt); if (hit) return hit } return null }
        scrLabel = findText(sr, "1080p · Virtual-0")
        verify(scrLabel && scrLabel.elide === Text.ElideMiddle, "ScreensRow screen label should use ElideMiddle")
        const wr = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/WallsRow.qml")), root, {
            width: 500, ui: rp.uiObj, c: dbox.here, host: { sheetView: null, menu: () => {}, run: () => {} }, spec: { name: "Your pictures" }
        })
        const wallTag = findText(wr, "1080p · Virtual-0")
        verify(wallTag && wallTag.elide === Text.ElideMiddle, "WallsRow screen badge should use ElideMiddle")
    }

    // ---- Docked taskbar "As the bar" choices, idle "Keep text readable" note, and Shell.barPreview ----
    function test_docked_as_bar_sheet_and_readable_idle() {
        // 1. "When a window touches it" sheet defaults to "As the bar" and follows taskbar.* until overridden
        const c = here({}, { "taskbar.material": "matte", "taskbar.tint": "primary", "taskbar.amount": 0.8 })
        const dockSheet = Places.sheet(c, ["taskbar", "docked"])
        const addsGroup = dockSheet.groups.find(g => g.id === "adds")
        verify(addsGroup && addsGroup.name === "Over it then", "docked adds group should be headed 'Over it then'")
        const tintSpec = addsGroup.rows.find(r => r.path === "taskbar.docked.tint")
        const amtSpec = addsGroup.rows.find(r => r.path === "taskbar.docked.amount")
        const readSpec = addsGroup.rows.find(r => r.path === "taskbar.docked.readable")
        verify(tintSpec && tintSpec.autoName === "As the bar", "docked tint has 'As the bar' autoName")
        verify(amtSpec && amtSpec.autoName === "As the bar" && amtSpec.own === 0.8, "docked amount visible via bar tint with bar's own strength")
        verify(readSpec && readSpec.t === "Choice" && readSpec.of[0][0] === "auto" && readSpec.of[0][1] === "As the bar",
               "docked readable renders as Choice with 'As the bar' first")
        // Explicit "None added" on docked hides strength on non-liquid materials
        const cNone = here({}, { "taskbar.material": "matte", "taskbar.tint": "primary", "taskbar.docked.tint": "" })
        const noneAdds = Places.sheet(cNone, ["taskbar", "docked"]).groups.find(g => g.id === "adds")
        verify(!noneAdds.rows.some(r => r.path === "taskbar.docked.amount"), "docked amount hidden when docked tint is explicitly None added on matte")
        // "As the bar" reset action appears when docked is touched
        const doGroup = Places.sheet(cNone, ["taskbar", "docked"]).groups.find(g => g.id === "do")
        verify(doGroup && doGroup.rows[0].acts.some(a => a.name === "As the bar" && a.run === "plain" && a.with === "taskbar.docked"),
               "docked sheet offers 'As the bar' reset action when modified")

        // 2. ColourRow, NumberRow, MixRow render "As the bar" cleanly for taskbar.docked.*
        const dbox = createTemporaryObject(deedsBox, root)
        const rp = createTemporaryObject(accentsBox, root)
        dbox.here.pal = rp.pal
        dbox.here.drafts = { "taskbar.material": "matte", "taskbar.tint": "primary", "taskbar.amount": 0.8,
                             "taskbar.docked.tint": "auto", "taskbar.docked.amount": "auto", "taskbar.docked.readable": "auto" }
        const host = { shownPal: rp.pal, pick: () => {}, swatches: null, menu: () => {}, run: () => {} }
        const colRow = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/ColourRow.qml")), root,
            { width: 500, ui: rp.uiObj, c: dbox.here, host: host, spec: tintSpec })
        verify(colRow.picks[0][0] === "auto" && colRow.picks[0][1] === "As the bar", "ColourRow puts 'As the bar' first")
        verify(colRow.picks[1][0] === "" && colRow.picks[1][1] === "None added", "ColourRow keeps 'None added' second")
        compare(colRow.usually, "As the bar")
        const numRow = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/NumberRow.qml")), root,
            { width: 500, ui: rp.uiObj, c: dbox.here, host: host, spec: amtSpec })
        compare(numRow.usually, "As the bar")
        const mixRow = createTemporaryObject(Qt.createComponent(Qt.resolvedUrl("../../qml/Atom/customize/rows/MixRow.qml")), root,
            { width: 500, ui: rp.uiObj, c: dbox.here, host: host, spec: { path: "taskbar.docked.tint" } })
        verify(mixRow && mixRow.shown, "MixRow handles 'auto' tint safely")

        // 3. Requirement 5: "Keep text readable" says when it has nothing to do on this wallpaper
        const darkPal = createTemporaryObject(Qt.createComponent(
            "data:text/plain,import Rice; RicePalette { given: true; values: ({ primary: '#ffe082', tertiary: '#7dcfff', surface_lowest: '#0b0c12', surface_high: '#20222c', on_surface: '#f0f2f8', on_surface_variant: '#b0b4c4', _barStrip: { bottom: { hi: 0.04, lo: 0.01, lum: 0.02, busy: 0.15 } } }) }"
        ), root)
        const brightPal = createTemporaryObject(Qt.createComponent(
            "data:text/plain,import Rice; RicePalette { given: true; values: ({ primary: '#ffe082', tertiary: '#7dcfff', surface_lowest: '#0b0c12', surface_high: '#20222c', on_surface: '#f0f2f8', on_surface_variant: '#b0b4c4', _barStrip: { bottom: { hi: 0.85, lo: 0.65, lum: 0.75, busy: 0.2 } } }) }"
        ), root)
        dbox.here.pal = darkPal
        dbox.here.drafts = { "taskbar.material": "matte", "taskbar.tint": "", "taskbar.amount": "auto" }
        const idleOnDark = dbox.here.readableIdle("taskbar", "matte")
        verify(idleOnDark && idleOnDark.note.indexOf("wallpaper") >= 0 && idleOnDark.line.indexOf("wallpaper") >= 0,
               "Dark wallpaper with no tint should report idle readable note: " + JSON.stringify(idleOnDark))
        const matDarkRows = Places.sheet(dbox.here, ["taskbar", "material"]).groups.find(g => g.id === "adds").rows
        const readRowDark = matDarkRows.find(r => r.path === "taskbar.readable")
        verify(readRowDark && readRowDark.note && readRowDark.line.indexOf("wallpaper") >= 0, "Material sheet carries idle note/line on dark wallpaper")

        // Adding a bright tint on the dark wallpaper gives readable work to do -> idle clears
        dbox.here.drafts = { "taskbar.material": "matte", "taskbar.tint": "primary", "taskbar.amount": 1.0 }
        compare(dbox.here.readableIdle("taskbar", "matte"), null, "Bright primary tint at 100% needs readability shade")

        // Bright wallpaper with no tint -> readable has work to do -> idle is null
        dbox.here.pal = brightPal
        dbox.here.drafts = { "taskbar.material": "matte", "taskbar.tint": "", "taskbar.amount": "auto" }
        compare(dbox.here.readableIdle("taskbar", "matte"), null, "Bright wallpaper needs readability shade")

        // Bright wallpaper with opaque dark surface tint -> text reads on colour -> idle says colour
        dbox.here.drafts = { "taskbar.material": "matte", "taskbar.tint": "surface", "taskbar.amount": 1.0 }
        const idleOnCol = dbox.here.readableIdle("taskbar", "matte")
        verify(idleOnCol && idleOnCol.note.indexOf("colour") >= 0, "Opaque dark tint on bright wallpaper reports colour idle note")

        // Dark wallpaper with a window under the bar (overflowing): worst-case behind -> readable is NOT idle unless colour covers it
        dbox.commands.page = { screens: [{ id: "A", name: "DP-1", label: "Main", image: "" }], walls: [], pending: [], ready: [], presets: [], bar: { screens: {} } }
        const fakeBar = createTemporaryObject(Qt.createComponent(
            "data:text/plain,import QtQuick; Item { property string screenName: 'DP-1'; property string edgeName: 'bottom'; property bool horizontal: true; property bool overflowing: false; property var applet: ({ id: 77, applets: [] }); property int slotsRev: 0; property var slots: ({}); property var islandInfo: ({}); property point origin: Qt.point(0, 0); property point scenePos: Qt.point(0, 0); property var win: null; property var bridge: null; property var model: ({ version: 1, zones: { start: [], center: [], end: [] }, stash: [] }) }"
        ), root)
        Bars.add(fakeBar)
        try {
            compare(dbox.here.arrangement.bar, fakeBar, "Arrangement should find the registered bar on DP-1")
            dbox.here.pal = darkPal
            dbox.here.drafts = { "taskbar.material": "matte", "taskbar.tint": "", "taskbar.amount": "auto" }
            verify(!!dbox.here.readableIdle("taskbar", "matte"), "Dark wallpaper without overflowing reports idle")
            fakeBar.overflowing = true
            compare(dbox.here.readableIdle("taskbar", "matte"), null, "Window under bar needs readable backing even on dark wallpaper")
            dbox.here.drafts = { "taskbar.material": "matte", "taskbar.tint": "surface", "taskbar.amount": 1.0 }
            const idleUnderCol = dbox.here.readableIdle("taskbar", "matte")
            verify(idleUnderCol && idleUnderCol.note.indexOf("colour") >= 0, "Opaque dark tint while overflowing reports colour idle, not wallpaper")
        } finally {
            Bars.remove(fakeBar)
        }

        // 4. Shell.barPreview clears when customize closes
        Shell.open("customize", "DP-1")
        Shell.barPreview = "free"
        compare(Shell.barPreview, "free")
        Shell.close("customize", true)
        compare(Shell.barPreview, "", "Shell.barPreview must clear when customize closes")
    }
}
}
