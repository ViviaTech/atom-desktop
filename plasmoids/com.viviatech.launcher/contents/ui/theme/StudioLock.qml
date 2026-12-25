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
    readonly property string thumb: { const s = (model.screens || []).find(x => x.name === screen); return s ? model.pic(s.thumb) : "" }

    component Gap: Item { width: 1; height: lc.d(30) }
    component Below: Item { width: 1; height: lc.d(12) }

    StudioCap { studio: lc.studio; text: "Look"; note: "Plasma does the locking and asks for the password in all of them" }
    Below { }
    StudioFaces {
        id: cards
        studio: lc.studio
        faces: lc.model.lockFaces.concat([{ id: "plasma", name: "Plasma's own", builtin: true, path: "",
                                            description: "The lock screen your global theme brings, with the picture System Settings has for it." }])
        given: lc.given
        thumb: lc.thumb
        current: lc.model.lockFace
        plainId: "plasma"
        onChosen: id => lc.model.setLockFace(id)
        plain: Item {
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height * 0.16
                spacing: cards.picH * 0.02
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: Region.time(cards.now); color: "white"; font.family: Tokens.font.ui; font.pixelSize: Math.max(1, cards.picH * 0.13) }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: Region.date(cards.now, "dddd, d MMMM"); color: "white"; font.family: Tokens.font.ui; font.pixelSize: Math.max(1, cards.picH * 0.045) }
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
