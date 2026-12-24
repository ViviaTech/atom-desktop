import QtQuick
import Atom
import Rice

// The Theme page's Icons: Atom's coloured set (its folders follow the wallpaper), then every icon theme that's installed, each
// shown by a few of its own icons (rice.py icons: atom/icons.py finds them). One row of them, with the one in use among it;
// the last card there shows the rest.
Column {
    id: ic
    required property Item studio
    readonly property var lk: studio.look
    readonly property var model: studio.model
    function d(px) { return studio.d(px) }
    readonly property real gap: studio.cd(18)
    readonly property int cols: Math.max(3, Math.floor((width + gap) / (d(250) + gap)))
    readonly property real cardW: Math.min(d(280), (width - gap * (cols - 1)) / cols)
    readonly property real cardH: cardW * 0.36
    property bool all: false
    readonly property bool looking: !model.iconThemes          // (Atom's own is known before it has answered)
    readonly property var themes: looking ? [{ id: "Papirus-Rice", name: "Atom's coloured set", atoms: true, samples: [] }] : model.iconThemes
    readonly property bool more: themes.length > cols
    readonly property var shown: {
        if (all || !more) return themes
        const first = themes.slice(0, cols - 1), now = themes.find(t => t.id === model.iconTheme)
        return now && first.indexOf(now) < 0 ? first.slice(0, cols - 2).concat([now]) : first
    }
    Component.onCompleted: model.loadIcons()

    component Plate: Rectangle {
        anchors.fill: parent
        radius: ic.d(14)
        color: C.mix(ic.lk.surfaceLowest, ic.lk.surfaceHigh, 0.45)
    }
    component Says: Text {
        color: ic.lk.fgDim; font.family: Tokens.font.ui; font.pixelSize: ic.d(14.5)
    }
    StudioCap { studio: ic.studio; text: "Icons"; note: "in apps, menus and the file manager" }
    Item { width: 1; height: ic.d(12) }
    Grid {
        columns: ic.cols
        columnSpacing: ic.gap
        rowSpacing: ic.gap
        Repeater {
            model: ic.shown.length
            StudioCard {
                id: card
                required property int index
                readonly property var t: ic.shown[index] || ({ samples: [] })
                studio: ic.studio
                picW: ic.cardW; picH: ic.cardH
                fkey: "icons:" + t.id
                name: t.name || ""
                current: ic.model.iconTheme === t.id
                desc: "<b>" + name + "</b> " + (t.missing ? "Folders in the wallpaper's colour. It's made of the Papirus icons: install the Papirus icon theme first."
                                              : t.atoms ? "The Papirus icons, with folders in the wallpaper's colour." : "Installed on this computer.")
                act: current ? "In use" : t.missing ? "Not installed" : "Use"
                onActivated: if (t.missing) ic.studio.say("Install the Papirus icon theme first"); else ic.model.setIcons(t.id)
                Plate { opacity: card.t.missing ? 0.5 : 1 }
                Row {
                    anchors.centerIn: parent
                    spacing: parent.width * 0.055
                    Repeater {
                        model: card.t.samples
                        Image {
                            required property string modelData
                            width: card.picH * 0.48; height: width
                            sourceSize: Qt.size(Math.ceil(width * 1.5), Math.ceil(width * 1.5))
                            source: "file://" + modelData
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                        }
                    }
                }
                Says { visible: !!card.t.missing; anchors.centerIn: parent; text: "Needs the Papirus icons" }
            }
        }
        StudioCard {
            visible: ic.more
            studio: ic.studio
            picW: ic.cardW; picH: ic.cardH
            fkey: "icons:all"
            name: ic.all ? "Fewer" : "All " + ic.themes.length
            desc: ic.all ? "<b>Fewer</b> One row of them." : "<b>All " + ic.themes.length + "</b> Every icon theme that's installed here."
            act: ic.all ? "Show fewer" : "Show all"
            onActivated: ic.all = !ic.all
            Plate { opacity: 0.6 }
            Text {
                anchors.centerIn: parent
                text: ic.all ? "expand_less" : "expand_more"
                color: ic.lk.fgDim; font.family: Tokens.font.icons; font.pixelSize: ic.d(30)
            }
        }
        Says { visible: ic.looking; height: ic.cardH; verticalAlignment: Text.AlignVCenter; text: "Looking for the others you have…" }
    }
}
