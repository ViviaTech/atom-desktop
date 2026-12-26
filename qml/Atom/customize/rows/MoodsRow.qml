pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// How the picture is read: by itself, or in one of the moods, each drawn from its own hue.
CardsRow {
    id: row
    readonly property var words: ({ auto: "The mood Atom reads in the picture.", neon: "Saturated accents that glow.", soft: "Pastel accents, gentle on the eyes.", light: "Light surfaces with deep accents.", void: "Near black, one quiet accent.", graphite: "Neutral greys; colour only where it matters." })
    cards: ["auto"].concat((row.c.model.page && row.c.model.page.moods) || []).map(m => ({ id: m, name: m === "auto" ? "Automatic" : m[0].toUpperCase() + m.slice(1), line: row.words[m] || "" }))
    across: 3
    shape: 0.5
    onPicked: card => row.set(card.id)
    function look(m) {
        const b = Qt.color(row.host.shownPal.primary), h = b.hslHue < 0 ? 0.75 : b.hslHue, c = (dh, s, l) => Qt.hsla((h + dh / 360 + 2) % 1, s, l, 1)
        if (m === "neon") return { bg: c(0, 0.45, 0.09), ink: "#ccffffff", dots: [c(0, 0.9, 0.62), c(40, 0.9, 0.62), c(-50, 0.85, 0.55)] }
        if (m === "soft") return { bg: c(0, 0.18, 0.13), ink: "#ccffffff", dots: [c(0, 0.6, 0.82), c(40, 0.6, 0.85), c(-50, 0.5, 0.78)] }
        if (m === "light") return { bg: c(0, 0.25, 0.95), ink: "#90111117", dots: [c(0, 0.6, 0.38), c(40, 0.6, 0.4), c(-50, 0.6, 0.35)] }
        if (m === "void") return { bg: "#0a0a0c", ink: "#ccffffff", dots: [c(0, 0.5, 0.7)] }
        if (m === "graphite") return { bg: "#2a2b2e", ink: "#ccffffff", dots: ["#8e9096", "#6c6e74", c(0, 0.15, 0.62)] }
        const p = row.host.shownPal
        return { bg: "transparent", ink: "transparent", dots: [p.primary, p.secondary, p.tertiary] }
    }
    picture: Bare {
        id: pic
        host: row.host
        readonly property var m: row.look(card.id)
        Rectangle { anchors { fill: parent; margins: -1 } radius: pic.radius; color: pic.m.bg }
        Rectangle { x: row.ui.d(14); y: row.ui.d(14); width: parent.width * 0.5; height: row.ui.d(7); radius: height / 2; color: pic.m.ink }
        Rectangle { x: row.ui.d(14); y: row.ui.d(28); width: parent.width * 0.32; height: row.ui.d(7); radius: height / 2; color: pic.m.ink; opacity: 0.5 }
        Row {
            anchors { left: parent.left; bottom: parent.bottom; margins: row.ui.d(12) }
            spacing: row.ui.d(6)
            Repeater { model: pic.m.dots; Rectangle { required property var modelData; width: row.ui.d(17); height: width; radius: width / 2; color: modelData; border { width: 1; color: Qt.rgba(0, 0, 0, 0.3) } } }
        }
    }
}
