import QtQuick
import Atom
import Rice

// How hard the machine works: a ring each for the processor, the memory and the busiest graphics card (Atom Vitals), read only
// while they can be seen.
DeskWidget {
    id: rings
    words: [row]
    plate: Qt.rect(row.x, 0, row.width, height)
    Vitals { id: vitals; running: rings.awake && !rings.still }
    readonly property var stats: rings.still ? [{ key: "cpu", value: 34 }, { key: "mem", value: 52 }, { key: "gpu", value: 18 }].map((s, i) =>
        ({ value: s.value, sub: "", label: ["CPU", "RAM", "GPU"][i], from: ["primary", "secondary", "tertiary"][i], to: ["secondary", "tertiary", "primary"][i] })) : vitals.stats
    readonly property bool named: options.names !== false
    readonly property real wide: Math.min((named ? 100 : 128) * u, (width - 2 * row.spacing) / Math.max(1, stats.length))
    // (the wallpaper's own colours may not stand out from it: on dark ink they go darker)
    function lit(value, base) { const c = vitals.heat(value, base, pal); return rings.dark && !rings.glassy ? C.mix(c, "#000000", 0.3) : c }

    Row {
        id: row
        x: (parent.width - width) * rings.lean
        spacing: 15 * rings.u
        Repeater {
            model: rings.stats.length               // (a count: the list is a new one with every reading)
            Column {
                id: one
                required property int index
                readonly property var stat: rings.stats[index] || ({ value: 0, label: "", sub: "", from: "primary", to: "primary" })
                spacing: 6 * rings.u
                Ring {
                    implicitWidth: rings.wide; implicitHeight: rings.wide
                    thickness: Math.max(3, 7 * rings.u)
                    value: Math.round(one.stat.value)
                    showText: false
                    from: rings.lit(one.stat.value, one.stat.from)
                    to: rings.lit(one.stat.value, one.stat.to)
                    track: C.alpha(rings.ink, 0.16)
                    active: rings.awake
                    instant: rings.still
                    Text {
                        anchors.centerIn: parent
                        text: Math.round(one.stat.value) + "%"
                        color: rings.ink
                        font { family: Tokens.font.display; weight: Font.DemiBold; pixelSize: Math.round(23 * rings.u); features: ({ "tnum": 1 }) }
                    }
                }
                Text {
                    visible: rings.named
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, rings.wide + row.spacing * 0.8)
                    elide: Text.ElideRight
                    text: one.stat.label + (one.stat.sub && one.stat.key !== "mem" ? "  " + one.stat.sub : "")
                    color: rings.inkDim
                    font { family: Tokens.font.ui; weight: Font.Medium; pixelSize: Math.max(9, Math.round(12.5 * rings.u)); features: ({ "tnum": 1 }) }
                }
            }
        }
    }
}
