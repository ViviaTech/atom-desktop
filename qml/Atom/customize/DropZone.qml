import QtQuick
import Atom
import Rice

// Where a file can be dropped, or pressed to pick one: `takes` says which (their endings).
Press {
    id: zone
    property string icon: "upload_file"
    property string name: ""
    property string says: ""
    property var takes: []
    signal files(var paths)
    radius: ui.d(26)
    readonly property bool over: drop.containsDrag
    function mine(urls) { return Array.prototype.slice.call(urls || []).map(u => decodeURIComponent(String(u).replace(/^file:\/\//, ""))).filter(p => zone.takes.some(t => p.toLowerCase().endsWith(t)) || zone.takes.indexOf("/") >= 0 && !/\.[a-z0-9]{1,5}$/i.test(p)) }
    label: zone.name
    Rectangle { anchors.fill: parent; radius: zone.radius; color: zone.over ? zone.ui.g3 : zone.lit ? zone.ui.g2 : zone.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.base } } }
    Dashes { anchors { fill: parent; margins: zone.ui.d(10) } radius: zone.radius - zone.ui.d(8); color: zone.over ? zone.ui.lens : zone.ui.g3; line: zone.ui.d(2) }
    Column {
        anchors.centerIn: parent
        spacing: zone.ui.d(8)
        Sym { anchors.horizontalCenter: parent.horizontalCenter; ui: zone.ui; size: 38; text: zone.icon; scale: zone.over ? 1.12 : 1; Behavior on scale { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } } }
        Label { anchors.horizontalCenter: parent.horizontalCenter; ui: zone.ui; size: 18; weight: Font.DemiBold; text: zone.name }
        Label { anchors.horizontalCenter: parent.horizontalCenter; ui: zone.ui; dim: true; text: zone.says }
    }
    DropArea {
        id: drop
        anchors.fill: parent
        onEntered: event => { event.accepted = zone.mine(event.urls).length > 0 }
        onDropped: event => { const all = zone.mine(event.urls); if (all.length) { event.accept(Qt.CopyAction); zone.files(all) } }
    }
}
