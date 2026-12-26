import QtQuick
import QtQuick.Layouts
import QtCore
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import Atom
import Atom.Native
PlasmoidItem {
    id: root
    // asks for attention while the tests say so (Bus topic "test": {"attention": true})
    property bool calling: false
    Plasmoid.status: root.calling ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus
    Connections {
        target: Bus
        function onMessage(topic, data) { if (topic === "test" && data) root.calling = data.attention === true }
    }
    preferredRepresentation: fullRepresentation
    fullRepresentation: Rectangle {
        Layout.preferredWidth: 90; Layout.minimumWidth: 90; Layout.fillHeight: true
        radius: height / 2; color: isl.open ? "#bb9af7" : "#7aa2f7"
        Component.onCompleted: {
            Shell.debug = true
            for (const k of ["demo", "demo2"]) Shell.registerPanel(k, Qt.resolvedUrl("Demo.qml"), "Demo")
            // the launcher style under test (look-launcher.sh ATOM_STYLE=...): the nested config's file, never the user's settings
            // (asynchronous: a synchronous read here, at start, made the engine warn "evaluate a function in an invalid context")
            const x = new XMLHttpRequest()
            x.onreadystatechange = () => { if (x.readyState === XMLHttpRequest.DONE) { const v = String(x.responseText || "").trim(); if (v) Shell.styleOverride = v } }
            x.open("GET", StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/atom-test-style")
            x.send()
            // the radios are the test's own (radios.py on the nested session's own system bus: test-radios.sh writes this)
            const r = new XMLHttpRequest()
            r.onreadystatechange = () => { if (r.readyState === XMLHttpRequest.DONE) Shell.standInRadios = String(r.responseText || "").trim() === "stand-in" }
            r.open("GET", StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/atom-test-radios")
            r.send()
        }
        Island { id: isl; anchors.fill: parent; kind: "demo"
            onClicked: console.warn("ATOM-TEST island a clicked", JSON.stringify(globalRect()))
            onPressed: console.warn("ATOM-TEST island a pressed", Date.now() % 100000)
            Timer { interval: 3000; running: true; onTriggered: console.warn("ATOM-TEST island a at", JSON.stringify(isl.globalRect())) } }
    }
}
