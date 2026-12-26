import QtQuick
import Atom
import Atom.Native
import Rice

// tests/test_tray_menu.py (through traymenu_host.py): the status island's tray menu, qml/Atom/panels/traymenu/Panel.qml
// loaded as Sheet.qml loads it, against `pretendApp`, whose tray icon and menu live in this same process and
// thread as plasmashell's own do. The steps click the panel's own rows; while the app answers, the sheet may put
// another panel in its place, destroying the row whose click is still running (what aborted plasmashell).
// Prints "traytest ok STEP" per step passed, else "traytest FAIL STEP: why"; then "traytest done".
Item {
    id: root
    width: 400; height: 600

    // ------------------------------------------------------------------ what the app's answer does here
    property string onShow: ""                  // when its menu is about to show
    property string onSubShow: ""               // when its submenu is
    property int shown: 0
    function act(what) {
        if (what === "close panel") slot.setSource("")         // the sheet puts another panel in its place
    }
    Connections {
        target: pretendApp
        function onAboutToShow() { root.shown++; root.act(root.onShow) }
        function onSubAboutToShow() { root.act(root.onSubShow) }
    }

    // ------------------------------------------------------------------ the panel, as Sheet.qml loads it
    RicePalette { id: pal; given: true; values: ({}) }
    Loader { id: slot; width: 300 }
    property string key: ""
    property double slowest: 0                  // ms: the longest the shell stood still opening a panel
    function open() {
        const t0 = Date.now()
        slot.setSource(Qt.resolvedUrl("../../qml/Atom/panels/traymenu/Panel.qml"),
                       { kind: "traymenu", args: { key: root.key }, pal: pal, screenName: "", ui: 1 })
        root.slowest = Math.max(root.slowest, Date.now() - t0)
    }
    readonly property var panel: slot.item
    readonly property var menu: panel ? panel.menu : null
    function texts(m) {
        const out = []
        for (let i = 0; m && i < m.count; i++) out.push(m.data(m.index(i, 0), Qt.UserRole + 1))
        return out.join(",")
    }
    function find(item, name) {
        if (!item) return null
        if (item.objectName === name) return item
        for (const c of item.children) { const f = root.find(c, name); if (f) return f }
        return null
    }
    function click(row) {                       // the row's own handler, as a click runs it
        const area = root.find(root.panel, "trayEntry" + row)
        if (!area) throw new Error("no row " + row)
        area.clicked(null)
    }

    // ------------------------------------------------------------------ the steps
    property int step: 0
    property double since: Date.now()
    property bool emptyFirst: false
    readonly property var steps: [
        { name: "the icon shows up", wait: 8000, check: () => {
            for (let r = 0; r < Tray.count; r++) {
                if (Tray.data(Tray.index(r, 0), Qt.UserRole + 9)) { root.key = Tray.data(Tray.index(r, 0), Qt.UserRole + 1); return true }
            }
            return false
        } },
        { name: "the panel goes while its menu is asked for", start: () => { root.onShow = "close panel"; root.open() },
          wait: 4000, check: () => !root.panel && root.shown >= 1 },
        { name: "opening it didn't freeze the shell", check: () => {
            if (root.slowest > 2000) throw new Error("the panel took " + root.slowest + " ms to open")
            return true
          } },
        { name: "a menu opens empty", start: () => {
            root.onShow = ""
            root.open()
            root.emptyFirst = !!root.menu && root.menu.count === 0 && !root.menu.ready
          }, check: () => root.emptyFirst, wait: 1 },
        { name: "then fills in", wait: 4000, check: () => root.menu.ready && root.texts(root.menu) === "Alpha,More,Ping"
            && root.menu.data(root.menu.index(1, 0), Qt.UserRole + 8) === true },
        { name: "a click opens a submenu", start: () => root.click(1),
          wait: 4000, check: () => root.panel.stack.length === 2 && root.menu.ready && root.texts(root.menu) === "Beta" },
        { name: "and back", start: () => root.panel.stack = root.panel.stack.slice(0, -1),
          wait: 1000, check: () => root.texts(root.menu) === "Alpha,More,Ping" },
        { name: "the panel goes while a submenu is asked for", start: () => { root.onSubShow = "close panel"; root.click(1) },
          wait: 4000, check: () => !root.panel },
        { name: "an entry runs in the app, and the panel closes", start: () => {
            root.onSubShow = ""
            root.open()
            Shell.open("traymenu", "", null, { key: root.key })
          }, wait: 4000, check: () => {
            if (!root.menu || !root.menu.ready) return false
            if (Shell.kind === "traymenu") root.click(2)
            return pretendApp.pings === 1 && Shell.kind === ""
          } },
        { name: "a panel open again", start: () => { root.open(); Shell.open("traymenu", "", null, { key: root.key }) },
          wait: 4000, check: () => root.menu && root.menu.ready && root.texts(root.menu) === "Alpha,More,Ping" },
        { name: "the app quits: its panel closes", start: () => pretendApp.quit(),
          wait: 5000, check: () => Shell.kind === "" && root.panel && root.panel.row === -1 },
        { name: "its menu outlives it", start: () => { root.menu.trigger(0); root.panel.openSub(1) },
          wait: 8000, check: () => root.panel.stack.length === 2 && root.menu.ready },
        { name: "no panel froze the shell", check: () => {
            if (root.slowest > 2000) throw new Error("a panel took " + root.slowest + " ms to open")
            return true
          } },
    ]

    Timer {
        interval: 20; repeat: true; running: true
        onTriggered: {
            const s = root.steps[root.step]
            if (!s) return
            try {
                if (!s.started) { s.started = true; root.since = Date.now(); if (s.start) s.start(); return }
                if (!s.check()) {
                    if (Date.now() - root.since < s.wait) return
                    throw new Error("timed out: panel " + root.panel + " menu " + root.menu + " entries " + root.texts(root.menu)
                                    + " ready " + (root.menu ? root.menu.ready : "-") + " shell " + Shell.kind)
                }
            } catch (e) {
                console.warn("traytest FAIL " + s.name + ": " + e)
                Qt.exit(1)
                return
            }
            console.warn("traytest ok " + s.name)
            root.step++
            if (root.step === root.steps.length) { console.warn("traytest done"); Qt.exit(0) }
        }
    }
}
