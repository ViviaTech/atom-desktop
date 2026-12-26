import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import Atom
import Atom.Native

// A probe for nested tests on KDE's panel (org.kde.panel): no size, put it in the stretch. It turns
// Shell.debug on and logs where every widget of its panel sits, in its screen's logical pixels, whenever that
// changes: "ATOM panel <containment id> {screen, window: [x, y, w, h], items: [[id, plugin, x, y, w, h]...]}".
// Atom bars log the same through their own report (qml/AtomBar/Bar.qml).
// Bus topic "test" {dry}: false = what's chosen on the Customize page is done for real (a home of the test's own).
// Bus topic "sheet" {kind, args}: opens that panel on its screen, out of the panel's middle ("" closes it).
PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    fullRepresentation: Item {
        id: probe
        Layout.minimumWidth: 0; Layout.preferredWidth: 0; Layout.maximumWidth: 0
        Layout.minimumHeight: 0; Layout.preferredHeight: 0
        Layout.maximumHeight: Plasmoid.formFactor === PlasmaCore.Types.Vertical ? 0 : Infinity
        property string last: ""
        function layout() {
            let p = probe.parent
            while (p && !(p instanceof GridLayout))
                p = p.parent
            return p
        }
        function dump() {
            const lay = probe.layout(), win = probe.Window.window
            if (!lay || !win)
                return
            const ox = win.x - probe.Screen.virtualX, oy = win.y - probe.Screen.virtualY
            const items = []
            for (const c of lay.children) {
                const a = c && c.applet ? c.applet : null
                if (!a || !a.plasmoid || !c.visible)
                    continue
                // (the widget itself: its container in KDE's layout may be bigger)
                const o = a.mapToItem(null, 0, 0), r = v => Math.round(v * 100) / 100
                items.push([a.plasmoid.id, a.plasmoid.pluginName, r(ox + o.x), r(oy + o.y), r(a.width), r(a.height)])
            }
            const s = JSON.stringify({ screen: probe.Screen.name, window: [ox, oy, win.width, win.height], items: items })
            if (s !== probe.last) {
                probe.last = s
                console.warn("ATOM panel", Plasmoid.containment.id, s)
            }
        }
        Component.onCompleted: Shell.debug = true
        Connections {
            target: Bus
            function onMessage(topic, data) {
                if (topic === "test") Shell.dry = data.dry
                if (topic !== "sheet" || !data) return
                const s = probe.Screen
                if (data.kind) Shell.open(data.kind, s.name, Qt.rect(s.virtualX + s.width / 2 - 40, s.virtualY + s.height - 44, 80, 40), data.args)
                else Shell.close()
            }
        }
        Timer { interval: 500; running: true; repeat: true; onTriggered: probe.dump() }
    }
}
