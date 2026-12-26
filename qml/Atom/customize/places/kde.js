.pragma library
.import "rows.js" as R

// A KDE widget's settings as Atom's rows: what widget/Reader.qml read off its pages (WidgetBook), each control as the row that draws its
// kind. `b`: the book.
const MANY = 400            // (more steps than that: typed, not slid)

function groups(b) {
    if (!b.can) return [R.group("none", "", [R.note("none", "extension_off", "Its settings can't be shown", "They need Plasma's library. Install libplasma and run Atom's installer again.")])]
    const out = []
    if (b.pages.length > 1 && !(b.asks && b.asks.is === "popup")) out.push(R.group("pages", "", [R.drawn("Choice", { key: "pages", name: "", of: b.pages.map((p, i) => [i, p]), is: b.page, run: "widgetPage" })]))
    if (b.trouble) return out.concat(R.group("bad", "", [R.note("bad", "error", "This page can't be read", b.trouble.split("\n")[0], [R.act("Open KDE's window for it", "open_in_new", "", "widgetWindow")])]))
    const popup = b.asks && b.asks.is === "popup" ? b.asks : null
    if (popup) out.push(R.group("popup", popup.name || "", []))
    let last = null, said = ""              // (a label names what stands on its line; what follows without one goes without)
    for (const r of b.rows) {
        if (!last || last.name !== r.section) { last = { id: "s " + r.section, name: r.section, rows: [] }; out.push(last); said = "" }
        if (r.under && r.under !== said) last.rows.push(R.drawn("Says", { key: "under " + r.id, name: r.under, head: true }))
        const again = r.name && r.name === said
        if (r.under || r.name && r.kind !== "check" && r.kind !== "button") said = r.under || r.name
        const before = last.rows[last.rows.length - 1]
        if (r.kind === "button" && before && before.buttons) before.acts.push(button(r))
        else last.rows.push(Object.assign(row(b, r), again ? { again: true } : {}))
        if (b.asks && b.asks.from === r.id) last.rows.push.apply(last.rows, asked(b.asks))
    }
    if (b.asks && !popup && b.asks.from === undefined) out.push(R.group("asks", "", asked(b.asks)))
    if (popup) out.push(R.group("shut", "", [R.acts("shut", [R.act("Close", "close", "Back to its settings.", "widgetAnswer", { with: null })])]))
    return out.filter(g => g.rows.length)
}

const ICONS = { "edit-delete": "delete", "delete": "delete", "list-remove": "remove", "list-add": "add", "configure": "tune", "document-edit": "edit", "edit-undo": "undo", "edit-clear": "backspace", "document-open": "folder_open",
                "folder-open": "folder_open", "go-previous": "arrow_back", "go-next": "arrow_forward", "go-up": "arrow_upward", "go-down": "arrow_downward", "arrow-up": "arrow_upward", "arrow-down": "arrow_downward", "view-refresh": "refresh", "search": "search", "color-picker": "colorize", "edit-entry": "edit", "entry-delete": "delete", "entry-edit": "edit", "edit-delete-remove": "close", "edit-select-all": "select_all",
                "overflow-menu": "more_horiz", "application-menu": "more_horiz", "format-text-bold": "format_bold", "format-text-italic": "format_italic", "checkmark": "check", "dialog-ok-apply": "check", "window-close": "close", "view-hidden": "visibility_off", "view-visible": "visibility" }
function sign(icon) { return ICONS[String(icon).replace(/-symbolic$/, "")] || "" }
function button(r) { const icon = sign(r.icon); return R.act(r.name || (icon ? "" : "Choose"), icon, r.name, "widgetPress", { with: r.id, off: r.off, on: r.on }) }

function row(b, r) {
    const p = "widget." + r.id, of = r.of ? r.of.map((n, i) => [i, n]) : []
    const more = { line: "KDE's own setting.", off: r.off }
    switch (r.kind) {
    case "check": return R.opt(p, Object.assign(more, { option: { kind: "switch", name: r.name || "On" } }))
    case "radio": case "combo": return R.opt(p, Object.assign(more, { t: of.length > 6 ? "Pick" : "Choice", option: { kind: "choice", name: r.name || "" }, of: of }))
    case "spin": case "slider": {
        const unit = r.unit || (r.shown && r.kind === "spin" && r.shown.indexOf(String(r.value)) === 0 ? r.shown.slice(String(r.value).length).trim() : "")
        const o = { kind: "number", name: r.name || "", lo: r.lo, hi: r.hi, step: r.step, unit: unit, shown: r.shown ? { [r.value]: r.shown + (r.unit ? " " + r.unit : "") } : {} }
        return R.opt(p, Object.assign(more, { t: r.kind === "spin" && (r.hi - r.lo) / r.step > MANY ? "Count" : "Number", own: r.value, option: o }))
    }
    case "text": case "area": return R.opt(p, Object.assign(more, { option: { kind: "text", name: r.name || "", hint: r.hint } }))
    case "colour": return R.opt(p, Object.assign(more, { option: { kind: "colour", name: r.name || "", always: true } }))
    case "keys": return R.opt(p, Object.assign(more, { t: "Key", name: r.name || "Its keys", option: { name: r.name || "" } }))
    case "button": return R.acts(p, [button(r)], { buttons: true })
    case "message": return R.note(p, "info", "", r.name)
    case "label": return R.drawn("Says", { key: p, name: r.name })
    case "list": return R.drawn("Items", { key: p, name: "", items: r.items, count: r.count, parts: i => i.parts.map(q => row(b, q)) })
    case "grid": return R.drawn("Tiles", { key: p, name: "", items: r.items })
    }
    return null
}

// what a button asked for, in rows of our own
function asked(a) {
    const never = R.acts("never", [R.act("Never mind", "close", "Nothing changes.", "widgetAnswer", { with: null })])
    if (a.is === "menu") return [R.drawn("Choice", { key: "menu", name: "", of: a.of.map((n, i) => [i, n]), run: "widgetAnswer" }), never]
    if (a.is === "colour") return [R.drawn("Colour", { key: "ask", name: "Colour", option: { always: true }, is: a.value, run: "widgetAnswer" }), never]
    if (a.is === "icon") return [R.drawn("Icon", { key: "ask", name: "Icon", is: a.value, run: "widgetAnswer" }), never]
    if (a.is !== "font") return []
    const v = a.value
    return [R.drawn("Pick", { key: "family", name: "Font", fonts: true, is: v.family, run: "widgetFont:family" }),
        R.drawn("Number", { key: "size", name: "Size", is: v.size, own: v.size, option: { kind: "number", lo: 6, hi: 72, step: 1, unit: "pt" }, run: "widgetFont:size" }),
        R.drawn("Choice", { key: "weight", name: "Weight", of: [[300, "Light"], [400, "Normal"], [500, "Medium"], [700, "Bold"], [900, "Black"]], is: v.weight, run: "widgetFont:weight" }),
        R.drawn("Switch", { key: "italic", name: "Italic", is: v.italic, run: "widgetFont:italic" })]
}
