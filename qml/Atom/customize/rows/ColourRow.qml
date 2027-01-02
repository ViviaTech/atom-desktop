pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// A colour: none of its own, one of the wallpaper's by name (they follow it), or one of your own, made on a sheet that comes over this one (under
// it here, where it's no setting but an answer somebody waits for).
SettingRow {
    id: row
    readonly property bool own: String(row.is || "")[0] === "#"
    property bool open: false
    readonly property var roles: ({ surface: "Dark", accent: "Tinted dark", primary: "First accent", secondary: "Second accent", tertiary: "Third accent" })
    readonly property var picks: row.option.always ? [] : (row.option.auto ? [["auto", row.spec.autoName || "As the bar"]] : []).concat([["", row.spec.none || "None"]], (row.option.roles || []).map(r => [r, row.roles[r] || r]))
    readonly property var shownPal: row.host.shownPal || row.ui.pal
    readonly property string fallbackTint: row.is === "auto" ? String(row.spec.asTint || "") : ""
    readonly property color shown: row.own ? row.is : row.is && row.is !== "auto" ? Prefs.tintColor(row.is, row.shownPal) : row.fallbackTint ? Prefs.tintColor(row.fallbackTint, row.shownPal) : row.spec.shown || row.shownPal.primary
    Column {
        y: head.height
        width: row.width
        spacing: row.ui.d(12)
        Flow {
            width: parent.width
            spacing: row.ui.d(10)
            Repeater {
                model: row.picks
                Press {
                    id: dot
                    required property var modelData
                    readonly property bool isAuto: dot.modelData[0] === "auto"
                    readonly property color fill: dot.isAuto ? (row.spec.asTint ? Prefs.tintColor(row.spec.asTint, row.shownPal) : row.ui.g1)
                        : dot.modelData[0] ? Prefs.tintColor(dot.modelData[0], row.shownPal) : row.spec.none && row.spec.usualColour ? row.spec.usualColour : row.ui.g1
                    ui: row.ui
                    on: !row.own && row.is === modelData[0]
                    label: row.name + ": " + modelData[1]
                    line: dot.isAuto ? (row.spec.autoLine || modelData[1] + ".") : modelData[0] ? modelData[1] + ". It follows the wallpaper." : row.spec.none ? row.spec.none + "." : "No colour of its own."
                    width: row.ui.d(40); height: width; radius: width / 2
                    onPressed: row.give(modelData[0])
                    Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border { width: dot.on ? row.ui.d(2.5) : 0; color: row.ui.lens } }
                    Rectangle {
                        anchors.centerIn: parent
                        width: row.ui.d(dot.on ? 28 : dot.lit ? 34 : 31); height: width; radius: width / 2
                        color: dot.fill
                        border { width: 1; color: C.alpha(row.ui.ink, 0.25) }
                        Behavior on width { NumberAnimation { duration: Tokens.fast } }
                    }
                    Sym { visible: !dot.modelData[0] && !row.spec.usualColour; anchors.centerIn: parent; ui: row.ui; size: 17; text: "block"; opacity: 0.6 }
                    Sym {
                        visible: dot.isAuto
                        anchors.centerIn: parent
                        ui: row.ui; size: 17
                        text: row.spec.autoIcon || "auto_awesome"
                        color: row.spec.asTint ? (C.contrast("#101014", dot.fill) >= C.contrast("#ffffff", dot.fill) ? (C.contrast("#101014", dot.fill) >= 4.5 ? "#101014" : "#000000") : "#ffffff") : row.ui.ink
                        opacity: row.spec.asTint ? 0.9 : 0.7
                    }
                }
            }
            Press {
                id: mine
                ui: row.ui
                on: row.own
                label: row.name + ": one of your own"
                line: "A colour of your own, whatever the wallpaper."
                width: row.ui.d(40); height: width; radius: width / 2
                onPressed: { if (row.path && !row.spec.run) return row.host.pick("colour", row.path); if (!row.own) row.give(C.hex(row.shown)); row.open = !row.open || !row.own }
                Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border { width: mine.on ? row.ui.d(2.5) : 0; color: row.ui.lens } }
                Rectangle { anchors.centerIn: parent; width: row.ui.d(mine.on ? 28 : mine.lit ? 34 : 31); height: width; radius: width / 2; color: row.own ? row.shown : row.ui.g1; border { width: 1; color: C.alpha(row.ui.ink, 0.25) } }
                Sym { anchors.centerIn: parent; ui: row.ui; size: 17; text: row.own ? "tune" : "colorize"; color: row.own ? (C.contrast("#101014", row.shown) >= C.contrast("#ffffff", row.shown) ? (C.contrast("#101014", row.shown) >= 4.5 ? "#101014" : "#000000") : "#ffffff") : row.ui.ink }
            }
        }
        ColourMix {
            visible: row.open && row.own
            width: parent.width
            ui: row.ui
            shown: row.shown
            onMade: hex => row.give(hex)
        }
    }
    RowHead { id: head; row: row; now: row.own ? String(row.is).toUpperCase() : (row.picks.find(p => p[0] === row.is) || ["", ""])[1] }
}
