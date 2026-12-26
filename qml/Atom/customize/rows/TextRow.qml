import QtQuick
import Atom
import Rice
import ".."
import "../../panels/parts"

// A line to type in.
SettingRow {
    id: row
    RowHead { id: head; row: row }
    Field {
        id: field
        y: head.height
        width: row.width
        pal: row.ui.pal
        ui: row.ui.k * 1.15
        label: row.name
        placeholder: row.spec.hint || row.option.hint || ""
        readonly property string is: String(row.is === undefined ? "" : row.is)
        onIsChanged: if (!typing) text = is
        Component.onCompleted: text = is
        onEntered: row.give(text.trim())
        onCancelled: text = is
    }
}
