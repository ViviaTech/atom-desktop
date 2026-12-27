import QtQuick
import org.kde.kirigami as Kirigami
import Atom
import Rice

// The caption of a ring that only shows icons (Apps, the search): the ring read as a list. The name in focus is big, level
// with the slot, one line about it under it; three names either side of it, each with its icon, in the ring's order (the
// previous ones above, the next ones below; nothing above the first, and more of the other side there: up to seven names
// in all, as many as fit). Turning the ring moves the list the same way.
// With the pointer: a name lights its icon on the ring, a click opens it, a right click has its menu; so does the big name,
// whose menu also has a button at the end of its line (the keys and a pad have theirs in the hints).
//   list: { items (the ring's), at (the one in focus), view (the AtomView), menu (the one in focus has options) }
Item {
    id: nl
    required property var cap               // the Caption
    property var content: ({})
    readonly property var list: content.list || null
    readonly property var items: list ? list.items : []
    readonly property int at: list ? list.at : 0
    readonly property var rice: cap.rice
    function d(px) { return cap.d(px) }

    // ------------------------------------------------------------------ how it stands: everything from the name's middle
    readonly property int side: 3
    readonly property real rowH: Math.round(Math.max(26, d(43)))
    readonly property real whereH: where.height + d(14)
    readonly property real lineH: Math.round(d(20) * 1.5)
    readonly property real gapUp: d(4)
    readonly property real gapDown: d(20)
    readonly property real roomUp: cap.stage.atomAt.y - cap.minY - whereH - gapUp - big.height / 2
    readonly property real roomDown: cap.lowest - cap.stage.atomAt.y - big.height / 2 - lineH - gapDown
    readonly property int upFit: Math.max(0, Math.min(at, Math.floor(roomUp / rowH)))
    readonly property int downFit: Math.max(0, Math.min(items.length - 1 - at, Math.floor(roomDown / rowH)))
    readonly property int up: Math.min(upFit, 2 * side - Math.min(side, downFit))
    readonly property int down: Math.min(downFit, 2 * side - Math.min(side, upFit))
    Spring { id: bigS; to: big.height; stiffness: 20; epsilon: 0.3 }       // (a name on two lines moves its neighbours calmly)
    Spring { id: upS; to: nl.up * nl.rowH; stiffness: 20; epsilon: 0.3 }
    readonly property real nameTop: whereH + upS.value + gapUp
    readonly property real middle: nameTop + bigS.value / 2     // where the name's middle is, for the caption to stand level
    readonly property real below: nameTop + bigS.value + lineH + gapDown
    height: below + down * rowH

    // the turn: how far (in rows) the list still has to go to be where the ring is
    Spring { id: posS; to: nl.at; stiffness: 16; epsilon: 0.004 }
    readonly property real glide: Math.max(-1, Math.min(1, at - posS.value))
    readonly property real gliding: Math.abs(glide)
    property int was: 0
    onAtChanged: { if (Math.abs(at - was) > side) posS.jump(at); was = at }
    function settle() { posS.jump(at); bigS.jump(big.height); upS.jump(up * rowH) }       // (another list: at rest at once)
    onVisibleChanged: if (visible) settle()

    property int over: 0                    // the row under the pointer (its place from the focus), 0: none
    Binding { target: nl.list ? nl.list.view : null; property: "hint"; value: nl.visible && nl.over ? nl.at + nl.over : -1; when: !!nl.list }

    Where { id: where; cap: nl.cap; width: nl.width; words: nl.content.where || [] }

    Repeater {
        id: rows
        model: [-6, -5, -4, -3, -2, -1, 1, 2, 3, 4, 5, 6]
        Item {
            id: row
            required property int modelData
            readonly property int off: modelData
            readonly property int far: Math.abs(off) - 1
            readonly property var it: nl.items[nl.at + off] || null
            readonly property var roles: it ? it.roles : null           // (the launcher's menu reads them off it)
            readonly property bool shown: !!it && (off < 0 ? -off <= nl.up : off <= nl.down)
            readonly property bool lit: ma.containsMouse
            Accessible.role: Accessible.Button
            Accessible.name: it ? String(it.name || "") : ""
            Accessible.onPressAction: nl.list.view.launchAt(nl.at + off)
            // it comes out of the name's place, or in from the list's end: soft there
            readonly property bool coming: off * nl.glide < 0 ? Math.abs(off) === 1 : Math.abs(off) === (off < 0 ? nl.up : nl.down)
            visible: shown
            x: -nl.d(10)
            width: Math.min(nl.width + nl.d(10), line.width + nl.d(24))
            height: nl.rowH
            y: (off < 0 ? nl.nameTop - nl.gapUp + off * nl.rowH : nl.below + (off - 1) * nl.rowH) + nl.glide * nl.rowH
            opacity: (lit ? 1 : [0.94, 0.8, 0.7, 0.64, 0.6, 0.58][far]) * (coming ? 1 - nl.gliding : 1)
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: C.alpha(nl.rice.fg, 0.12)
                opacity: row.lit ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Tokens.ms(140) } }
            }
            Row {
                id: line
                x: nl.d(10)
                anchors.verticalCenter: parent.verticalCenter
                spacing: nl.d(13)
                Item {
                    width: Math.round(nl.d(28)); height: width
                    anchors.verticalCenter: parent.verticalCenter
                    Kirigami.Icon { anchors.fill: parent; visible: !glyph.visible; source: row.it && !glyph.visible ? row.it.icon || "" : ""; roundToIconSize: false }
                    Text { id: glyph; anchors.centerIn: parent; visible: !!(row.it && row.it.glyph); text: visible ? row.it.glyph : ""; color: nl.rice.fg
                           font.family: Tokens.font.icons; font.pixelSize: Math.round(nl.d(24)) }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, nl.width - nl.d(41))
                    text: row.it ? String(row.it.name || "") : ""
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    color: nl.rice.fg
                    font.family: nl.cap.stage.wideFamily
                    font.variableAxes: nl.cap.stage.wide(110, 540)
                    font.pixelSize: Math.max(13, Math.round(nl.d([24, 22, 20.5][Math.min(2, row.far)])))
                }
            }
            MouseArea {
                id: ma
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: { if (containsMouse) nl.over = row.off; else if (nl.over === row.off) nl.over = 0 }
                onClicked: mouse => mouse.button === Qt.RightButton ? nl.list.view.optionsAt(nl.at + row.off, row) : nl.list.view.launchAt(nl.at + row.off)
            }
        }
    }

    Item {                  // the one in focus
        y: nl.nameTop + nl.glide * nl.rowH * 0.5
        width: nl.width
        height: nl.lineH + big.height
        opacity: 1 - 0.6 * nl.gliding
        BigName {
            id: big
            cap: nl.cap
            size: 84
            least: 46
            width: parent.width
            text: nl.content.name || ""
            Accessible.role: Accessible.Button
            Accessible.name: text
            Accessible.onPressAction: nl.cap.stage.act(0)
            MouseArea {
                width: Math.min(parent.width, parent.paintedWidth); height: parent.height
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => nl.cap.stage.act(mouse.button === Qt.RightButton ? 1 : 0)
            }
        }
        Text {
            id: about
            y: big.height + nl.d(2)
            width: Math.min(implicitWidth, nl.width - (more.visible ? more.width + nl.d(8) : 0))
            text: String(nl.content.desc || "").replace(/\s*\n\s*/g, " ")
            color: nl.rice.fgDim
            maximumLineCount: 1
            elide: Text.ElideRight
            font.family: Tokens.font.ui
            font.pixelSize: Math.max(13, Math.round(nl.d(20)))
        }
        Rectangle {         // its menu, for the pointer
            id: more
            Accessible.role: Accessible.Button
            Accessible.name: "Options"
            Accessible.onPressAction: nl.cap.stage.act(1)
            readonly property bool wanted: !!(nl.list && nl.list.menu) && nl.cap.stage.input === "pointer"
            visible: opacity > 0.01
            opacity: wanted ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tokens.ms(200) } }
            x: about.text ? about.width + nl.d(8) : -nl.d(8)
            anchors.verticalCenter: about.text ? about.verticalCenter : undefined
            y: about.y
            width: Math.round(Math.max(26, nl.d(36))); height: width; radius: width / 2
            color: C.alpha(nl.rice.fg, moreMa.containsMouse ? 0.16 : 0.07)
            Text { anchors.centerIn: parent; text: "more_horiz"; color: nl.rice.fg; font.family: Tokens.font.icons; font.pixelSize: Math.round(parent.width * 0.62) }
            MouseArea { id: moreMa; anchors.fill: parent; enabled: more.wanted; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: nl.cap.stage.act(1) }
        }
    }

    // (the nested tests: what it reads, and where the names next to the one in focus are)
    onListChanged: if (Shell.debug && list) Qt.callLater(() => nl && nl.tell())
    function tell() {
        if (!nl.list || !nl.visible) return
        const out = [], s = nl.cap.stage
        for (let i = 0; i < rows.count; i++) {
            const r = rows.itemAt(i)
            if (!r || !r.shown) continue
            const g = r.mapToItem(null, r.width / 2, r.height / 2)
            const at = Math.abs(r.off) > 1 ? "" : " at " + Math.round((s.screenObj ? s.screenObj.virtualX : 0) + (s.gap ? s.gap.left : 0) + g.x)
                                                + " " + Math.round((s.screenObj ? s.screenObj.virtualY : 0) + (s.topGap || 0) + g.y - nl.glide * nl.rowH)
            out.push((r.off > 0 ? "+" : "") + r.off + " " + r.it.name + at)
        }
        console.warn("ATOM names", JSON.stringify(nl.content.name), "of", out.join(" | "))
    }
}
