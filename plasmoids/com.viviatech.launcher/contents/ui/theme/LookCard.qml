import QtQuick
import org.kde.kirigami as Kirigami
import Atom
import AtomBar
import Rice

// A look in small, drawn from the look itself, at any size: every screen it was made on, as they stood, with its
// wallpaper, its taskbar (its style, in its colours, see-through when its material is) and a panel in its colours with its three
// accents. `look` is a look as Atom keeps them (atom/presets.py, format 2; with where each wallpaper's small picture is,
// `thumb`): a saved one, the desk before a change (ThemeModel steps), or this desk (ThemeModel.deskLook). An older look, saved
// before a part was kept, draws what it has. In words: `words` (what it looks like) and `holds` (what it brings back).
Kirigami.ShadowedRectangle {
    id: card
    required property Item studio
    required property var look
    property bool dim: false
    readonly property var lk: studio.look
    readonly property var model: studio.model
    readonly property var scrs: ((look && look.layout) || []).filter(e => e.w > 0 && e.h > 0)
    readonly property var main: scrs.find(e => e.main) || scrs[0] || ({})
    function d(px) { return studio.d(px) }

    // ---------------------------------------------------------------- in words
    readonly property var sets: (look && look.settings) || ({})
    function cap(s) { return s ? s[0].toUpperCase() + s.slice(1) : "" }
    readonly property string words: {
        const out = [scrs.length === 1 ? "1 screen" : scrs.length + " screens"]
        const ovs = scrs.map(e => e.overrides || {}), moods = ovs.map(o => o.mood).filter((m, i, a) => m && m !== "auto" && a.indexOf(m) === i)
        if (moods.length) out.push(moods.map(cap).join(" and "))
        if (ovs.some(o => o.primary || o.secondary || o.tertiary)) out.push("your own accents")
        const bar = main.bar && (model.barStyles.find(s => s.id === main.bar.style) || { name: cap(main.bar.style) }).name
        const mat = main.materials && model.materialNames[main.materials.taskbar]
        if (bar || mat) out.push((bar || "Taskbar") + (mat ? " in " + mat : ""))
        if (sets.launcher && sets.launcher.style) out.push(sets.launcher.style === "atom" ? "Atom's launcher" : "Simplified launcher")
        if (sets.lock && sets.lock.face && sets.lock.face !== "plasma") out.push(model.lockName(sets.lock.face) + " lock screen")
        if (!main.materials && !main.bar && !sets.launcher) out.push("wallpapers and colours only")
        return out.join(" · ")
    }
    readonly property string holds: {
        const out = ["wallpapers", "colours"], lacks = []
        const part = (there, name) => (there ? out : lacks).push(name)
        part(scrs.some(e => e.materials), "materials")
        part(scrs.some(e => e.bar), "taskbars")
        part(sets.launcher, "launcher")
        part(sets.ui, "sizes")
        part(sets.lock, "lock screen")
        part(look && look.values && look.values.icon_theme, "icons")
        part(look && look.lights, "lighting")
        const list = a => a.length < 2 ? a.join("") : a.slice(0, -1).join(", ") + " and " + a[a.length - 1]
        return "Brings back the " + list(out) + "." + (lacks.length ? " Not in it: " + list(lacks) + ", they stay as they are." : "")
    }

    // ---------------------------------------------------------------- the picture
    radius: d(14)
    color: C.mix(lk.surfaceLowest, lk.surfaceHigh, 0.45)
    shadow.size: d(14); shadow.yOffset: d(6); shadow.color: Qt.rgba(0, 0, 0, 0.28)
    readonly property real room: Math.min(width, height) * 0.1
    readonly property real gap: Math.min(width, height) * 0.025
    readonly property real x0: Math.min(...scrs.map(e => e.x), Infinity)
    readonly property real y0: Math.min(...scrs.map(e => e.y), Infinity)
    readonly property real spanW: Math.max(1, ...scrs.map(e => e.x + e.w - x0))
    readonly property real spanH: Math.max(1, ...scrs.map(e => e.y + e.h - y0))
    readonly property real k: Math.max(0.0001, Math.min((width - 2 * room) / spanW, (height - 2 * room) / spanH))
    readonly property real ox: (width - spanW * k) / 2
    readonly property real oy: (height - spanH * k) / 2
    Repeater {
        model: card.scrs.length
        Item {
            id: scr
            required property int index
            readonly property var e: card.scrs[index] || ({})
            readonly property var pal: Object.assign({ primary: "#8a8a92", secondary: "#8a8a92", tertiary: "#8a8a92", surfaceLowest: "#101014", fg: "#ffffff" },
                                                     card.studio.colourOf(e), e.colours || {}, card.picked(e.overrides))
            readonly property var mats: e.materials || ({})
            function through(material) { return material ? Prefs.materialSeeThrough(material) : false }
            x: card.ox + (e.x - card.x0) * card.k + card.gap
            y: card.oy + (e.y - card.y0) * card.k + card.gap
            width: Math.max(8, e.w * card.k - 2 * card.gap)
            height: Math.max(6, e.h * card.k - 2 * card.gap)
            opacity: card.dim ? 0.55 : 1
            RoundImage {
                anchors.fill: parent
                radius: Math.min(parent.width, parent.height) * 0.07
                fill: C.alpha(scr.pal.surfaceLowest, 0.7)
                shadowBlur: card.d(8)
                sourceWidth: 240
                source: card.model.pic(scr.e.thumb)
            }
            Item {          // its taskbar
                anchors.fill: parent
                anchors.margins: parent.height * 0.05
                visible: !!scr.e.bar
                StyleMini {
                    readonly property real a: scr.through(scr.mats.taskbar) ? 0.55 : 1
                    preview: scr.e.bar ? (card.model.barStyles.find(s => s.id === scr.e.bar.style) || {}).preview || {} : ({})
                    pal: ({ surfaceLowest: C.alpha(scr.pal.surfaceLowest, a), fg: C.alpha(scr.pal.fg, a), primary: scr.pal.primary })
                    unit: parent.width / 170
                }
            }
            Rectangle {     // a panel: its surface, its ink, its three accents
                visible: !!scr.e.colours || !!scr.e.materials
                anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: parent.height * 0.08
                width: parent.height * 0.62; height: parent.height * 0.42
                radius: height * 0.16
                color: C.alpha(scr.pal.surfaceLowest, scr.through(scr.mats.sheets) ? 0.6 : 0.96)
                Rectangle { x: parent.width * 0.12; y: parent.height * 0.18; width: parent.width * 0.6; height: Math.max(1, parent.height * 0.1); radius: height / 2; color: scr.pal.fg; opacity: 0.85 }
                Rectangle { x: parent.width * 0.12; y: parent.height * 0.38; width: parent.width * 0.4; height: Math.max(1, parent.height * 0.1); radius: height / 2; color: scr.pal.fg; opacity: 0.4 }
                Row {
                    x: parent.width * 0.12; y: parent.height * 0.62
                    spacing: parent.width * 0.06
                    Repeater {
                        model: [scr.pal.primary, scr.pal.secondary, scr.pal.tertiary]
                        Rectangle { required property var modelData; width: scr.height * 0.42 * 0.24; height: width; radius: width / 2; color: modelData }
                    }
                }
            }
        }
    }
    // (the accents picked by hand, over what the wallpaper gives)
    function picked(o) { const out = {}; for (const r of ["primary", "secondary", "tertiary"]) if (o && o[r]) out[r] = o[r]; return out }
}
