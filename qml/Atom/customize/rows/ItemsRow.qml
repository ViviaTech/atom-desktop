pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."
import "../../panels/parts"
import "../places/kde.js" as Kde

// A list of KDE's: each thing on it with its words, its switch, what can be done with it, and, opened, whatever else it has to set.
SettingRow {
    id: row
    property var open: 0                        // the one that's open
    readonly property int most: 60
    Column {
        width: row.width
        spacing: row.ui.d(6)
        Repeater {
            model: row.spec.items.slice(0, row.most)
            Column {
                id: one
                required property var modelData
                readonly property var it: modelData
                readonly property var flips: it.on !== undefined ? it : it.parts.find(p => p.kind === "check" && (!p.name || it.parts.filter(q => q.kind === "check").length === 1)) || null
                readonly property var ways: it.parts.filter(p => p.kind === "button")
                readonly property var rest: it.parts.filter(p => p !== flips && p.kind !== "button")
                readonly property bool opens: rest.length > 0
                width: row.width
                spacing: row.ui.d(8)
                Label { visible: one.it.title === true; ui: row.ui; dim: true; width: parent.width; topPadding: row.ui.d(4); text: one.it.words.join(", ") }
                Press {
                    id: press
                    visible: !one.it.title
                    ui: row.ui
                    width: parent.width; height: row.ui.d(one.it.words.length > 1 ? 58 : 48)
                    radius: row.ui.d(15)
                    label: one.it.words[0] || ""
                    line: one.opens ? "What there is to set of it." : one.flips ? "On or off." : one.it.moves && !one.ways.length ? "Left and Right move it." : one.it.words.slice(1).join(", ")
                    stopKind: one.it.moves && !one.ways.length ? "level" : "button"
                    stopLead: one.ways.length ? acts.x : 0
                    function stepBy(n) { row.host.run("widgetMove", [one.it.id, n > 0 ? 1 : -1]) }
                    onPressed: if (one.opens) row.open = row.open === one.it.id ? 0 : one.it.id; else if (one.flips) row.host.run("widgetFlip", one.flips.id); else row.host.run("widgetPress", one.it.id)
                    Rectangle { anchors.fill: parent; radius: press.radius; color: press.lit ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                    Column {
                        anchors { left: parent.left; leftMargin: row.ui.d(16); right: acts.left; rightMargin: row.ui.d(10); verticalCenter: parent.verticalCenter }
                        Label { ui: row.ui; width: parent.width; weight: Font.DemiBold; text: one.it.words[0] || (one.rest.length ? String(one.rest[0].value || "") : "") }
                        Label { visible: text !== ""; ui: row.ui; width: parent.width; size: 14; dim: true; text: one.it.words.slice(1).join(", ") }
                    }
                    Row {
                        id: acts
                        anchors { right: parent.right; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter }
                        spacing: row.ui.d(4)
                        Repeater {
                            model: one.it.moves ? [[-1, "arrow_upward", "Up"], [1, "arrow_downward", "Down"]] : []
                            PushChip { required property var modelData; ui: row.ui; high: 34; symbol: 18; quiet: true; focusStop: one.ways.length > 0; icon: modelData[1]; label: modelData[2] + ": " + press.label; line: "One place " + modelData[2].toLowerCase() + "."; onPressed: row.host.run("widgetMove", [one.it.id, modelData[0]]) }
                        }
                        Repeater {
                            model: one.ways
                            PushChip { required property var modelData; ui: row.ui; high: 34; symbol: 18; quiet: true; on: modelData.on === true; enabled: modelData.off !== true; icon: modelData.icon ? row.sign(modelData.icon) : ""; text: icon ? "" : modelData.name || "Choose"; label: (modelData.name || "Choose") + ": " + press.label; line: modelData.name || ""; onPressed: row.host.run("widgetPress", modelData.id) }
                        }
                        Toggle { visible: !!one.flips; anchors.verticalCenter: parent.verticalCenter; pal: row.ui.pal; ui: row.ui.k * 1.16; on: !!one.flips && one.flips.on === true }
                        Sym { visible: one.opens; anchors.verticalCenter: parent.verticalCenter; ui: row.ui; size: 20; text: "expand_more"; rotation: row.open === one.it.id ? 180 : 0; opacity: 0.6 }
                    }
                }
                Loader {
                    active: row.open === one.it.id
                    visible: active
                    x: row.ui.d(16)
                    width: row.width - 2 * x
                    Component.onCompleted: setSource("../RowList.qml", { ui: row.ui, c: row.c, host: row.host, width: width })
                    onLoaded: { item.width = Qt.binding(() => width); item.groups = Qt.binding(() => [{ id: "parts", name: "", rows: row.spec.parts({ parts: one.rest }) }]) }
                }
            }
        }
        Label { readonly property int more: (row.spec.count || row.spec.items.length) - Math.min(row.most, row.spec.items.length); visible: more > 0; ui: row.ui; dim: true; text: "And " + more + " more." }
    }
    function sign(icon) { return Kde.sign(icon) }
}
