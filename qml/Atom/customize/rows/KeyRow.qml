import QtQuick
import Atom
import Rice
import ".."

// A key that works from anywhere: the one that opens a panel (`panel`), or a setting that is one (`path`). Changing it: press it, then the
// keys you want.
SettingRow {
    id: row
    readonly property var panel: row.spec.panel || null
    readonly property string now: row.panel ? Hotkeys.text(row.panel.key) : String(row.value || "")
    function keyName(code) { return Hotkeys.words(code).replace(/\bMeta\b/g, "Super") }
    function whose(list) {
        const clean = (list || []).map(h => String(h).replace(/\s*\([^)]*\)$/, "").trim()).filter(x => x)
        if (!clean.length) return ""
        if (clean.length === 1) return clean[0] + (clean[0].endsWith("s") ? "'" : "'s")
        return clean.join(" and ")
    }
    readonly property string takenLine: {
        if (!row.taken) return ""
        const k = row.keyName(row.taken.code), w = row.whose(row.taken.holders)
        return !k || !w ? "" : row.taken.holders.length > 1 ? k + " is already taken by " + w + "." : k + " is already " + w + "."
    }
    function take(code, force) {
        row.bad = ""
        row.taken = null
        if (row.panel) {
            row.host.key(row.panel, force ? { code: code, take: true } : code, got => {
                if (!got) { row.bad = ""; row.taken = null }
                else if (typeof got === "string") row.bad = got
                else if (got.holders && got.holders.length) row.taken = got
                else if (got.why) row.bad = got.why
            })
        } else if (code && !Hotkeys.words(code)) row.bad = "A letter, a number or an F key, please"
        else row.set(code ? Hotkeys.words(code) : "")
    }
    property bool hears: false
    property string bad: ""
    property var taken: null
    Component.onDestruction: if (row.hears) row.host.takeKeys(null)
    RowHead { id: head; row: row; now: row.bad }
    Rectangle {
        id: box
        y: head.height
        width: row.width; height: row.ui.d(52)
        radius: row.ui.d(15)
        color: row.hears || press.lit ? row.ui.g2 : row.ui.g1
        border { width: row.hears ? row.ui.d(2) : 0; color: row.ui.lens }
        Behavior on color { ColorAnimation { duration: Tokens.fast } }
        Press {
            id: press
            anchors { fill: parent; rightMargin: clear.visible ? clear.width + row.ui.d(12) : 0 }
            ui: row.ui
            radius: parent.radius
            label: row.panel ? "The key that opens " + row.panel.name : row.name
            line: (row.panel ? "" : row.line + " ") + "Press it, then the keys you want, such as Super+C."
            onPressed: { row.hears = true; row.bad = ""; row.taken = null; ear.forceActiveFocus() }
            KeyCaps { visible: !row.hears; anchors { left: parent.left; leftMargin: row.ui.d(14); verticalCenter: parent.verticalCenter } ui: row.ui; keys: row.now }
            Label { visible: row.hears || !row.now; anchors { left: parent.left; leftMargin: row.ui.d(16); verticalCenter: parent.verticalCenter } ui: row.ui; weight: Font.DemiBold; dim: !row.hears; text: row.hears ? "Press the keys you want" : "No key" }
            Label { anchors { right: parent.right; rightMargin: row.ui.d(clear.visible ? 8 : 16); verticalCenter: parent.verticalCenter } ui: row.ui; dim: true; text: row.hears ? "Esc: as it was" : row.now ? "Change" : "Give it one" }
        }
        PushChip {
            id: clear
            visible: row.now !== "" && !row.hears
            anchors { right: parent.right; rightMargin: row.ui.d(7); verticalCenter: parent.verticalCenter }
            ui: row.ui; quiet: true; high: 38; symbol: 20
            icon: "backspace"; label: "No key"; line: "Nothing opens it from the keyboard then."
            onPressed: row.take(0)
        }
    }
    Rectangle {
        id: conflict
        visible: !!row.taken && row.takenLine !== ""
        y: visible ? box.y + box.height + row.ui.d(8) : 0
        width: row.width
        height: visible ? Math.max(row.ui.d(48), conflictMsg.implicitHeight + row.ui.d(18)) : 0
        radius: row.ui.d(14)
        color: row.ui.g1
        Label {
            id: conflictMsg
            anchors { left: parent.left; leftMargin: row.ui.d(15); right: takeBtn.left; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter }
            ui: row.ui
            wrapMode: Text.Wrap
            text: row.takenLine
        }
        PushChip {
            id: takeBtn
            anchors { right: parent.right; rightMargin: row.ui.d(8); verticalCenter: parent.verticalCenter }
            ui: row.ui; strong: true; high: 34
            text: "Use it here"
            line: row.taken ? "Takes " + row.keyName(row.taken.code) + " from " + row.taken.holders.map(h => String(h).replace(/\s*\([^)]*\)$/, "").trim()).join(" and ") + "." : ""
            onPressed: if (row.taken) row.take(row.taken.code, true)
        }
    }
    Item {
        id: ear
        function done() { row.hears = false; row.host.takeKeys(null) }
        onActiveFocusChanged: if (!activeFocus) row.hears = false
        Keys.onShortcutOverride: event => event.accepted = true
        Keys.onPressed: event => {
            event.accepted = true
            const k = event.key
            if ([Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Shift, Qt.Key_AltGr].indexOf(k) >= 0) return
            if (k === Qt.Key_Escape && !event.modifiers) { ear.done(); return }
            row.take((k === Qt.Key_Delete || k === Qt.Key_Backspace) && !event.modifiers ? 0 : k | event.modifiers)
            ear.done()
        }
    }
}
