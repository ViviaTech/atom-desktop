import QtQuick
import Rice
import ".."

// What every row of a sheet is: the row as its place says it (places/), the setting it's about, and its value. Its height is its
// content's, its width what the list gives it (RowList).
Item {
    id: row
    required property Ui ui
    required property Here c
    required property var host                  // the page: go(), run()
    property var spec: ({})
    readonly property string path: row.spec.path || ""
    readonly property var option: row.spec.option || c.option(row.path) || ({})
    readonly property string name: row.spec.name !== undefined ? row.spec.name : row.option.name || ""
    readonly property string line: row.spec.line !== undefined ? row.spec.line : row.option.line || ""
    readonly property var value: { const v = row.path ? c.get(row.path) : undefined; return v === undefined ? row.option.default : v }
    // (a row that says itself what it is now, and what choosing does)
    readonly property var is: row.spec.is !== undefined ? row.spec.is : row.value
    function give(v) { if (row.spec.run) row.host.run(row.spec.run, v); else row.set(v) }
    enabled: row.spec.off !== true
    opacity: enabled ? 1 : 0.4
    property bool usual: row.option.default === undefined || row.path.startsWith("here.") || JSON.stringify(row.value) === JSON.stringify(row.option.default)
    function set(v) { c.set(row.path, v) }
    property string usually: row.option.default === undefined ? "" : row.option.default === "auto" && row.spec.autoName ? row.spec.autoName : c.text(row.option, row.option.default)       // how Atom has it, in words
    property var back: () => row.set(row.option.default)                    // ... and as that again
    property int stopCol: 1                     // (the keys: Up and Down stay in the sheet)
    default property alias content: inside.data
    width: parent ? parent.width : 0
    implicitHeight: inside.childrenRect.height
    height: implicitHeight
    Item { id: inside; anchors.fill: parent }
}
