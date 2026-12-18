import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import Atom

// A probe for nested tests on KDE's panel (org.kde.panel): no size, put it in the stretch. It turns
// Shell.debug on and logs where every widget of its panel sits, in its screen's logical pixels, whenever that
// changes: "ATOM panel <containment id> {screen, window: [x, y, w, h], items: [[id, plugin, x, y, w, h]...]}".
// Atom bars log the same through their own report (qml/AtomBar/Bar.qml).
PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    fullRepresentation: Item {
        id: probe
        Layout.minimumWidth: 0; Layout.preferredWidth: 0; Layout.maximumWidth: 0
        Layout.minimumHeight: 0; Layout.preferredHeight: 0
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
        Timer { interval: 500; running: true; repeat: true; onTriggered: probe.dump() }
    }
}
