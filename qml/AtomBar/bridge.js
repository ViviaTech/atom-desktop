.pragma library
// PanelBridge's pure half (qml/AtomBar/PanelBridge.qml; docs/taskbar/README.md 4.6): Plasma's window settings of
// a bar as plain values, and the scripting call that writes them. Plasma owns these settings; Atom reads them live
// from the PanelView and writes them only through Plasma's scripting API (org.kde.PlasmaShell.evaluateScript,
// `panelById(id).<prop> = ...`), never into the PanelView itself.
//
// The values (what the bridge reads, what `set` takes):
//   location         "top" | "bottom" | "left" | "right"
//   alignment        "left" | "center" | "right"           (for a vertical bar: top, middle, bottom)
//   lengthMode       "fill" | "fit" | "custom"
//   offset, length, minimumLength, maximumLength          logical px
//   thickness        logical px (scripting calls it `height`)
//   hiding           "none" | "autohide" | "dodgewindows" | "windowsgobelow"
//   opacity          "adaptive" | "opaque" | "translucent"
//   floating, floatingApplets                             booleans
//   screen           a screen's geometry {x, y, width, height} (the bridge turns a name into it; the script finds
//                    Plasma's index for it: Plasma's screen numbers aren't Qt's order)
// Tested by tests/qml/tst_atombar_bridge.qml (tests/test_atombar.py).

// the order the script writes them in: where the bar is first, then its size along it, then the rest
var KEYS = ["screen", "location", "lengthMode", "alignment", "offset", "minimumLength", "maximumLength", "length",
            "thickness", "hiding", "floating", "floatingApplets", "opacity"]
var ENUMS = {
    location: ["top", "bottom", "left", "right"],
    alignment: ["left", "center", "right"],
    lengthMode: ["fill", "fit", "custom"],
    hiding: ["none", "autohide", "dodgewindows", "windowsgobelow"],
    opacity: ["adaptive", "opaque", "translucent"]
}
var PX = { offset: 0, length: 0, minimumLength: 0, maximumLength: 0, thickness: 1 }      // (the least each may be)
var FLAGS = ["floating", "floatingApplets"]
var SCRIPT_NAME = { thickness: "height" }

// The changes Plasma can take, and the keys it can't (unknown, or a value out of range).
function clean(changes) {
    const ok = {}, bad = []
    for (const k in (changes || {})) {
        const v = changes[k]
        if (ENUMS[k]) {
            if (ENUMS[k].indexOf(v) >= 0) ok[k] = v
            else bad.push(k)
        } else if (k in PX) {
            const n = Number(v)
            if (v !== null && v !== "" && typeof v !== "boolean" && isFinite(n) && n >= PX[k]) ok[k] = Math.round(n)
            else bad.push(k)
        } else if (FLAGS.indexOf(k) >= 0) {
            if (typeof v === "boolean") ok[k] = v
            else bad.push(k)
        } else if (k === "screen") {
            const g = v || {}
            if ([g.x, g.y, g.width, g.height].every(n => isFinite(Number(n)) && n !== null && n !== ""))
                ok[k] = { x: Math.round(g.x), y: Math.round(g.y), width: Math.round(g.width), height: Math.round(g.height) }
            else bad.push(k)
        } else {
            bad.push(k)
        }
    }
    return { ok: ok, bad: bad }
}

// The script that writes `changes` (clean ones) to panel `panelId`; it prints "ok", or "gone" when there's no such
// panel, or "no screen" when none has the asked geometry (then it writes nothing).
function script(panelId, changes) {
    const lines = ["var p = panelById(" + Math.round(Number(panelId)) + ");", "if (!p) { print('gone'); } else {"]
    if (changes.screen) {
        const g = changes.screen
        lines.push("var s = -1; for (var i = 0; i < screenCount; i++) { var g = screenGeometry(i); "
                   + "if (g.x == " + g.x + " && g.y == " + g.y + " && g.width == " + g.width + " && g.height == "
                   + g.height + ") { s = i; break; } }")
        lines.push("if (s < 0) { print('no screen'); } else {")
        lines.push("p.screen = s;")
    } else {
        lines.push("{")
    }
    for (const k of KEYS)
        if (k !== "screen" && k in changes)
            lines.push("p." + (SCRIPT_NAME[k] || k) + " = " + JSON.stringify(changes[k]) + ";")
    lines.push("print('ok'); } }")
    return lines.join("\n")
}

// The script that takes widgets off panel `panelId` for good, with nothing left to undo (Plasma's "remove" action asks and
// keeps the widget a while: right for one the user had, not for one that only just came).
function removeScript(panelId, ids) {
    const list = JSON.stringify((ids || []).map(i => Math.round(Number(i))).filter(i => i > 0))
    return "var p = panelById(" + Math.round(Number(panelId)) + ");\n"
        + "if (p) p.widgets().forEach(function (w) { if (" + list + ".indexOf(w.id) >= 0) w.remove(); });\nprint('ok');"
}

// Plasma's enums as the values above (PanelView's and Plasma::Types::Location's numbers)
function locationName(loc) {
    return { 3: "top", 4: "bottom", 5: "left", 6: "right" }[loc] || "bottom"
}
function alignmentName(a) {
    a = Number(a) || 0
    if (a & 0x2 || a & 0x40) return "right"         // AlignRight / AlignBottom
    if (a & 0x4 || a & 0x80) return "center"        // AlignHCenter / AlignVCenter
    return "left"
}
function lengthModeName(m) { return ["fill", "fit", "custom"][m] || "fill" }
function hidingName(m) { return ["none", "autohide", "dodgewindows", "windowsgobelow"][m] || "none" }
function opacityName(m) { return ["adaptive", "opaque", "translucent"][m] || "adaptive" }
