import QtQuick
import ".."

// Words, on the sheet itself. `head`: they name what follows.
SettingRow {
    id: row
    Label { width: row.width; ui: row.ui; size: 15; dim: !row.spec.head; weight: row.spec.head ? Font.DemiBold : Font.Medium; text: row.name; wrapMode: Text.Wrap; lineHeight: 1.2 }
}
