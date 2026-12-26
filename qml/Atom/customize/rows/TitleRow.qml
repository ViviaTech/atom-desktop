import QtQuick
import ".."

// A group's heading.
SettingRow {
    id: row
    Label { ui: row.ui; size: 18.5; weight: Font.DemiBold; text: row.name; topPadding: row.ui.d(16); bottomPadding: row.ui.d(4); width: row.width }
}
