pragma ComponentBehavior: Bound
import QtQuick
import ".."

// Things to do, side by side: { name, icon, line, run, with, strong }.
SettingRow {
    id: row
    RowHead { id: head; row: row }
    Flow {
        y: head.height
        width: row.width
        spacing: row.ui.d(8)
        Repeater {
            model: row.spec.acts
            PushChip {
                required property var modelData
                ui: row.ui
                text: modelData.name; icon: modelData.icon || ""; line: modelData.line || ""; strong: modelData.strong === true
                enabled: modelData.off !== true
                onPressed: modelData.to ? row.host.go(modelData.to) : row.host.run(modelData.run, modelData.with)
            }
        }
    }
}
