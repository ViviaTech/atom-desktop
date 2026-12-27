import QtQuick
import Atom
import Rice
import ".."

// What has a sheet of its own: press it and that opens. `mat`: the surface whose material it's about, which it shows; `keys`: what opens the thing.
SettingRow {
    id: row
    readonly property string swatchMaterial: row.spec.mat ? (row.c.get(row.spec.mat + ".material") || row.c.get(row.spec.mat.split(".")[0] + ".material") || "solid") : "solid"
    Press {
        id: press
        ui: row.ui
        width: row.width; height: row.ui.d(row.spec.mat ? 60 : 52)
        radius: row.ui.d(16)
        label: row.name
        line: row.line
        onPressed: if (row.spec.to) row.host.go(row.spec.whole ? row.spec.to : row.host.at.concat(row.spec.to)); else row.host.run(row.spec.run, row.spec.with)
        Rectangle { anchors.fill: parent; radius: press.radius; color: press.lit ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
        Loader {
            id: swatch
            active: !!row.spec.mat
            anchors { left: parent.left; leftMargin: row.ui.d(11); verticalCenter: parent.verticalCenter }
            width: active ? row.ui.d(54) : 0; height: row.ui.d(38)
            sourceComponent: Swatch { scene: row.host.swatches; radius: row.ui.d(10); area: row.spec.mat; material: row.swatchMaterial; pal: row.host.shownPal }
        }
        Glyph { id: sign; visible: !!(row.spec.icon || row.spec.theme) && !row.spec.mat; anchors { left: parent.left; leftMargin: row.ui.d(16); verticalCenter: parent.verticalCenter } ui: row.ui; symbol: row.spec.icon || ""; icon: row.spec.theme || "" }
        Label { id: name; anchors { left: swatch.active ? swatch.right : sign.visible ? sign.right : parent.left; leftMargin: row.ui.d(swatch.active || sign.visible ? 13 : 16); verticalCenter: parent.verticalCenter } ui: row.ui; weight: Font.DemiBold; size: 15.5; text: row.name; width: Math.min(implicitWidth, row.width * 0.6) }
        Label { anchors { left: name.right; leftMargin: row.ui.d(14); right: more.left; rightMargin: row.ui.d(6); verticalCenter: parent.verticalCenter } ui: row.ui; dim: true; visible: !keys.visible; text: row.spec.sum || ""; horizontalAlignment: Text.AlignRight }
        KeyCaps { id: keys; visible: !!row.spec.keys; anchors { right: more.left; rightMargin: row.ui.d(8); verticalCenter: parent.verticalCenter } ui: row.ui; keys: row.spec.keys || "" }
        Sym { id: more; anchors { right: parent.right; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter } ui: row.ui; size: 20; text: "chevron_right"; opacity: 0.55 }
    }
}
