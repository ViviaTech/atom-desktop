pragma ComponentBehavior: Bound
import QtQuick
import Rice
import ".."

// Something to know, with what can be done about it.
SettingRow {
    id: row
    Rectangle {
        width: row.width
        height: inside.height + row.ui.d(32)
        radius: row.ui.d(18)
        color: row.ui.g1
        Sym { id: sign; x: row.ui.d(16); y: row.ui.d(16); ui: row.ui; size: 23; text: row.spec.icon || "info"; color: row.spec.bad ? row.ui.pal.warn : row.ui.ink }
        Column {
            id: inside
            anchors { left: sign.right; right: parent.right; top: parent.top; margins: row.ui.d(16); leftMargin: row.ui.d(13) }
            spacing: row.ui.d(6)
            Label { ui: row.ui; width: parent.width; size: 15.5; weight: Font.DemiBold; text: row.name; visible: text !== ""; wrapMode: Text.Wrap }
            Label { ui: row.ui; width: parent.width; dim: true; text: row.line; visible: text !== ""; wrapMode: Text.Wrap; lineHeight: 1.25 }
            Rectangle {                         // how far it is
                visible: row.spec.progress !== undefined
                width: parent.width; height: row.ui.d(5); radius: height / 2
                color: row.ui.g2
                Rectangle { width: parent.width * Math.max(0.03, Math.min(1, Number(row.spec.progress) || 0)); height: parent.height; radius: parent.radius; color: row.ui.pal.primary; Behavior on width { NumberAnimation { duration: Tokens.ms(400); easing.type: Easing.OutCubic } } }
            }
            Item { visible: (row.spec.acts || []).length > 0; width: 1; height: row.ui.d(2) }
            Flow {
                width: parent.width
                spacing: row.ui.d(8)
                visible: (row.spec.acts || []).length > 0
                Repeater {
                    model: row.spec.acts || []
                    PushChip { required property var modelData; ui: row.ui; high: 36; text: modelData.name; icon: modelData.icon || ""; line: modelData.line || ""; strong: modelData.strong === true; onPressed: modelData.to ? row.host.go(modelData.to) : row.host.run(modelData.run, modelData.with) }
                }
            }
        }
    }
}
