import QtQuick
import Atom
import Rice

// The Theme page's Lock screen (every screen): Atom's faces, each drawn by its own QML (qml/AtomLock) on the screen's
// wallpaper as the lock screen would, and Plasma's own; whether the time stands behind the picture's foreground.
// Plasma keeps the locking and the password in all of them.
Column {
    id: lc
    required property Item studio
    readonly property var lk: studio.look
    readonly property var model: studio.model
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    readonly property bool atoms: model.lockFace !== "plasma"
    // the screen the cards show: the one being edited, else this one
    readonly property string screen: model.target === "all" ? studio.screenName : model.target
    readonly property var given: { const s = (model.lockData && model.lockData.screens) || {}; return s[screen] || s[(model.lockData || {}).main] || null }
    readonly property string thumb: { const s = (model.screens || []).find(x => x.name === screen); return s && s.thumb ? "file://" + s.thumb : "" }
    readonly property real cardGap: studio.cd(18)
    readonly property int cardCols: Math.max(2, Math.min(4, Math.floor((width + cardGap) / (d(330) + cardGap))))
    readonly property real cardW: Math.min(d(430), (width - cardGap * (cardCols - 1)) / cardCols)
    readonly property real shape: given ? given.h / given.w : 9 / 16            // (a portrait screen's card is as tall as the others are wide)
    readonly property real picW: shape > 1 ? cardW * 0.8 / shape : cardW
    readonly property real picH: picW * shape
    property date now: new Date()
    Timer { interval: 10000; repeat: true; running: true; onTriggered: lc.now = new Date() }

    component Gap: Item { width: 1; height: lc.d(30) }
    component Below: Item { width: 1; height: lc.d(12) }
    component Card: StudioCard {
        id: card
        property string faceId: ""
        property string about: ""
        default property alias inside: room.data
        studio: lc.studio
        picW: lc.picW; picH: lc.picH
        fkey: "lk:" + faceId
        current: lc.model.lockFace === faceId
        desc: "<b>" + name + "</b> " + about
        act: current ? "In use" : "Use this one"
        onActivated: lc.model.setLockFace(faceId)
        RoundPic {
            studio: lc.studio
            anchors.fill: parent
            Rectangle { anchors.fill: parent; color: lc.lk.surfaceLowest }
            Image {
                anchors.fill: parent
                source: lc.given ? lc.given.picture : lc.thumb
                sourceSize.width: Math.ceil(card.picW * 2)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
            Item { id: room; anchors.fill: parent }
            Rectangle {
                anchors.fill: parent; radius: lc.d(14); color: "transparent"
                border.width: lc.d(1); border.color: Qt.rgba(1, 1, 1, lc.lk.light ? 0.30 : 0.14)
            }
        }
    }

    StudioCap { studio: lc.studio; text: "Look"; note: "Plasma does the locking and asks for the password in all of them" }
    Below { }
    Grid {
        columns: lc.cardCols
        columnSpacing: lc.cardGap
        rowSpacing: lc.cardGap
        Repeater {
            model: lc.model.lockFaces
            Card {
                id: fc
                required property var modelData
                faceId: modelData.id
                name: modelData.name
                note: modelData.builtin ? "" : "yours"
                about: modelData.description
                Loader {        // the face itself, at its screen's size, made small
                    readonly property var g: lc.given
                    active: g !== null
                    source: active ? "file://" + fc.modelData.path : ""
                    width: g ? g.w : 0; height: g ? g.h : 0
                    transformOrigin: Item.TopLeft
                    scale: g ? fc.picW / g.w : 1
                    onLoaded: {
                        item.still = true
                        item.small = true
                        item.d = Qt.binding(() => lc.given)
                        item.now = Qt.binding(() => lc.now)
                    }
                }
            }
        }
        Card {
            faceId: "plasma"
            name: "Plasma's own"
            about: "The lock screen your global theme brings, with the picture System Settings has for it."
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height * 0.16
                spacing: lc.picH * 0.02
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.formatTime(lc.now, "HH:mm"); color: "white"; font.family: Tokens.font.ui; font.pixelSize: lc.picH * 0.13 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.locale("en_GB").toString(lc.now, "dddd, d MMMM"); color: "white"; font.family: Tokens.font.ui; font.pixelSize: lc.picH * 0.045 }
            }
        }
    }
    Item { width: 1; height: lc.d(20); visible: refused.visible }
    Text {
        id: refused
        visible: lc.atoms && !!(lc.model.lockInfo && lc.model.lockInfo.refused)
        width: lc.width
        wrapMode: Text.WordWrap
        text: "This version of Plasma didn't open Atom's lock screen when Atom tried it, so Plasma's own is up. Atom tries again after the next update of either."
        color: lc.lk.bad
        font.family: Tokens.font.ui; font.pixelSize: lc.d(15)
    }
    Column {
        visible: lc.atoms
        width: lc.width
        Gap { }
        StudioCap { studio: lc.studio; text: "Depth effect"; note: "the wallpaper's foreground in front of the time" }
        Below { }
        StudioDepth {
            studio: lc.studio
            fkey: "tg:lockdepth"
            on: lc.model.lockDepth
            saysOn: "On · where the wallpaper has something near enough"
            desc: "<b>Depth effect</b> " + (on ? "On: what's near in the wallpaper stands in front of the time."
                                               : "Off: the time stands in front. Turning it on " + cost + ".")
            onToggled: lc.model.setLockDepth(!on)
        }
    }
}
