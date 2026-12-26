import QtQuick
import QtQuick.Window
import Rice

// A widget's popup (Rice PopupIn, with nothing in it but its light) on the real Sheet (qml/Atom/Sheet.qml) over a
// stand-in glass of one flat colour, for tests/test_sheet_light.py: once it's at rest, the picture and the sheet's
// shape. The palette's lightness is the one Plasma's theme doesn't have, then the one it has.
//   qml6 -I <folder> -I qml <folder>/sheet_light.qml -- <outdir>
Window {
    id: win
    readonly property string out: Qt.application.arguments[Qt.application.arguments.length - 1]
    width: 520; height: 360
    visible: true

    RicePalette { id: palette; given: true }
    Sheet {
        id: sheet
        anchors.fill: parent
        source: k => k === "popup" ? Qt.resolvedUrl("Popup.qml") : ""
        pad: 16
        radius: 24
        gap: 12
        props: ({ pal: palette })
    }
    property var turns: [true, false]
    function next() {
        if (!turns.length) { Qt.quit(); return }
        const light = turns[0]
        palette.values = { _scheme: light ? "light" : "dark", _glow: 1, primary: "#ffffff", tertiary: "#ffffff",
                           surface_lowest: light ? "#f0f0f0" : "#101010" }
        sheet.present("popup", Qt.rect(240, 320, 40, 30))
        look.restart()
    }
    Timer {
        id: look
        interval: 1600              // (the sheet's springs, the content's fade and the light's drift)
        onTriggered: win.contentItem.grabToImage(r => {
            const light = win.turns[0]
            r.saveToFile(win.out + "/" + (light ? "light" : "dark") + ".png")
            console.log("sheet", light ? "light" : "dark", JSON.stringify(sheet.shape), sheet.phase)
            win.turns = win.turns.slice(1)
            sheet.dismiss()
            again.restart()
        })
    }
    Timer { id: again; interval: 500; onTriggered: win.next() }
    Component.onCompleted: win.next()
}
