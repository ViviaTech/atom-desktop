// One thing that can be on or off (a feature of Atom's or a module): what it is, what it comes to on this machine,
// Auto / On / Off, and the way to its own page when it has one.
import QtQuick
import AtomSkin 1.0
import AtomSettingsBackend 1.0

AtomListRow {
    id: row

    required property var feature              // an entry of AtomBackend.features
    property string titleText: ""
    property bool showsPage: true               // room for the way to its page (every row keeps it, so the chips line up)

    readonly property string mode: String(feature.mode || "auto").toLowerCase()
    readonly property string page: feature.settingsPage ? "atom_" + feature.settingsPage : ""
    readonly property string found: feature.found || (feature.detected === false ? "not found" : "available")
    readonly property string statusLine: mode === "off" ? "Off"
        : feature.active !== false ? "On · " + found
        : feature.detected === false ? "Off · " + found
        : "Off until you turn it on"
    readonly property var modes: [
        { id: "auto", label: "Auto", help: "On when the machine has what it needs." },
        { id: "on", label: "On", help: "Always on." },
        { id: "off", label: "Off", help: "Always off." }
    ]

    quiet: true
    glyph: feature.glyph || "toggle_on"
    title: titleText || feature.name || feature.id || ""
    subtitle: titleText ? statusLine : (feature.what || "")

    Text {
        visible: !row.titleText
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(180, implicitWidth)
        horizontalAlignment: Text.AlignRight
        rightPadding: 8
        text: row.statusLine
        color: Skin.ink2 ?? "#a9b1d6"
        font.family: Skin.uiFont || "Inter"
        font.pixelSize: 14
        elide: Text.ElideRight
    }

    Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6

        Repeater {
            model: row.modes
            delegate: AtomChip {
                required property var modelData
                nav: row.nav
                fkey: "feat:" + row.feature.id + ":" + modelData.id
                text: modelData.label
                tip: (row.feature.name || row.feature.id) + ": " + modelData.label
                help: modelData.id === "auto" && row.feature.detected !== false && row.feature.autoOn === false
                    ? "Off: it waits for you to turn it on." : modelData.help
                small: true
                selected: row.mode === modelData.id
                groupTag: "feat:" + row.feature.id
                sectionItem: row.sectionItem
                onChosen: AtomBackend.setFeatureMode(row.feature.id, modelData.id)
            }
        }
    }

    Item {
        visible: row.showsPage
        anchors.verticalCenter: parent.verticalCenter
        width: pageChip.implicitWidth
        height: pageChip.implicitHeight

        AtomChip {
            id: pageChip
            visible: row.page.length > 0
            nav: row.nav
            fkey: "feat:" + row.feature.id + ":page"
            glyph: "tune"
            small: true
            tip: (row.feature.name || row.feature.id) + ": its settings"
            help: "Opens its own page."
            sectionItem: row.sectionItem
            onChosen: row.nav.requestOpenPage(row.page, { stay: false })
        }
    }
}
