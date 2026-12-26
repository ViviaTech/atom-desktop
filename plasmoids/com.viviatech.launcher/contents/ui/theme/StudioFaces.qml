import QtQuick
import Atom
import Rice

// Clocks to choose from, each drawn by its own QML (qml/AtomLock's faces) on a screen's wallpaper as it would stand there:
// the Theme page's Lock screen, and the desktop's clock (Desktop). `given` is what that place gives its faces for this
// screen ({ w, h, picture, primary, and by face places and masks }: atom/lock.py, atom/deskclock.py), null: only the wallpaper shows.
// The one that is no face (`plainId`) is drawn by `plain`.
Grid {
    id: fs
    required property Item studio
    property var faces: []                  // as Rice Things has them
    property var given: null
    property string thumb: ""
    property string current: ""
    property string prefix: "lk:"           // of the cards' focus keys
    property bool desk: false               // as on the desktop
    property string plainId: ""
    property Component plain: null
    signal chosen(string id)
    readonly property var lk: studio.look
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    columns: Math.max(2, Math.min(4, Math.floor((width + gap) / (d(330) + gap))))
    readonly property real gap: studio.cd(18)
    readonly property real cardW: Math.min(d(430), (width - gap * (columns - 1)) / columns)
    readonly property real shape: given ? given.h / given.w : 9 / 16            // (a portrait screen's card is as tall as the others are wide)
    readonly property real picW: shape > 1 ? cardW * 0.8 / shape : cardW
    readonly property real picH: picW * shape
    columnSpacing: gap
    rowSpacing: gap
    property date now: new Date()
    Timer { interval: 10000; repeat: true; running: true; onTriggered: fs.now = new Date() }

    Repeater {
        model: fs.faces
        StudioCard {
            id: card
            required property var modelData
            readonly property bool isFace: modelData.key !== fs.plainId
            studio: fs.studio
            picW: fs.picW; picH: fs.picH
            fkey: fs.prefix + modelData.key
            name: modelData.name
            note: Things.yours(modelData) ? "yours" : ""
            current: fs.current === modelData.key
            tickLeft: fs.desk                   // (the upper left is what every clock leaves free there)
            desc: "<b>" + modelData.name + "</b> " + (modelData.line || "")
            onActivated: fs.chosen(modelData.key)
            RoundPic {
                studio: fs.studio
                anchors.fill: parent
                Rectangle { anchors.fill: parent; color: fs.lk.surfaceLowest }
                Image {
                    anchors.fill: parent
                    source: fs.given ? fs.given.picture : fs.thumb
                    sourceSize.width: Math.ceil(card.picW * 2)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
                Loader {        // the face itself, at its screen's size, made small
                    readonly property var g: fs.given
                    active: card.isFace && g !== null
                    source: active ? Things.url(card.modelData) : ""
                    width: g ? g.w : 0; height: g ? g.h : 0
                    transformOrigin: Item.TopLeft
                    scale: g ? fs.picW / g.w : 1
                    onLoaded: {
                        item.still = true
                        item.small = true
                        if (item.desk !== undefined) item.desk = fs.desk
                        if (fs.desk && item.dateStyle !== undefined) item.dateStyle = Qt.binding(() => Prefs.get("desk.clock.date"))
                        item.d = Qt.binding(() => Object.assign({}, fs.given, { place: fs.given.places[card.modelData.key], near: fs.given.masks[card.modelData.key] || "",
                                                                                 size: 1, options: Prefs.optionsOf(card.modelData) }))
                        item.now = Qt.binding(() => fs.now)
                    }
                }
                Loader {
                    active: !card.isFace
                    sourceComponent: fs.plain
                    anchors.fill: parent
                }
                Rectangle {
                    anchors.fill: parent; radius: fs.d(14); color: "transparent"
                    border.width: fs.d(1); border.color: Qt.rgba(1, 1, 1, fs.lk.light ? 0.30 : 0.14)
                }
            }
        }
    }
}
