import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Atom
import Rice
import "Weather.js" as W

// The clock block, in the wallpaper's quiet zone: the time in two weights with the colon in the
// accent, the date spaced out, one status line (weather · theme · music), an optional notice slot
// populated by module overlays (`_desk.overlays`), and the next hours of weather on hover. Ink
// (light or dark) and side (left or right) come from the layout (atom/layout.py), so it reads on
// that spot of that wallpaper.
//
// Arrangements: side by side (HH:mm) on landscape screens; stacked on portrait ones (layout `stacked`:
// the hours over the minutes, a short date). The date follows settings desk.date (Prefs.deskDate): "auto" as
// above, "short", "long" (wherever it fits, else short) or "off". On a tiny screen what doesn't fit goes, in this
// order: the hourly strip, the status line, the notice, the date (`kept`). The notice hides while the pointer is
// over the clock, when the hourly strip shows: the strip may take the notice's room.
//
// The backing: a soft frost behind the text (the screen's frosted wallpaper, `_glassFull`, cut to a
// feathered shape round the text and tinted away from the ink) where the spot is busy (layout `backing`).
// settings desk.backing (Prefs.deskBacking): "off", "auto" (default) or "always". It fades calmly in and out.
//
// The window is the layout's box (`area`, where `frame` lies in it) plus a clear `margin` round it, where the
// backing's soft edge fades out; only the box takes the pointer.
//
// The depth effect (atom/depth.py, palette `_depth`; Theme page > Desktop): the time stands behind the wallpaper's
// foreground. The layout's `depth` arrangement puts the date and status line above the time, and the time (with
// its shadow and backing) is cut out where the foreground's mask says it stands, so the wallpaper under the
// window shows through: the same picture as the foreground drawn over the clock, with no second copy of the
// wallpaper to match Plasma's to the pixel at fractional scales (only the soft-edged mask lines up).
//
// Layers, bottom to top: the backing, the clock (text + its shadow), the modules' overlays (a figure, notices),
// all three in `stage` (the depth effect's cut), then `front`: a layer over everything. Its users line pictures
// up with the wallpaper by `placed` (this window's box on its screen, logical px) and `screenSize`; `textArea`
// is where the text lies in the window.
DeskWindow {
    id: cw
    readonly property var area: d.lay ? d.lay.clock : null      // the layout's box
    // room round it for the backing's soft edge, as far as the screen goes
    readonly property int margin: area ? Math.max(0, Math.min(Math.round(Math.min(Math.max(area.h * 0.16, 24), 72)),
                                                             area.x, area.y, modelData.width - area.x - area.w,
                                                             modelData.height - area.y - area.h)) : 0
    box: area ? { x: area.x - margin, y: area.y - margin, w: area.w + 2 * margin, h: area.h + 2 * margin } : null
    inputArea: Qt.rect(frame.x, frame.y, frame.width, frame.height)

    readonly property bool right: d.lay ? d.lay.align === "right" : true
    readonly property bool dark: d.lay ? d.lay.ink === "dark" : false
    readonly property bool stacked: !!(d.lay && d.lay.stacked)
    readonly property color ink: dark ? Tokens.neutral.dark : Tokens.neutral.light
    readonly property color inkDim: C.alpha(ink, 0.76)
    readonly property color accent: dark ? C.mix(d.pal.primary, "#000000", 0.3) : C.mix(d.pal.primary, "#ffffff", 0.08)
    readonly property real bh: area ? area.h : height
    readonly property int timeSize: Math.round(stacked ? bh * 0.27 : bh * 0.36)
    readonly property int dateSize: Math.max(10, Math.round(stacked ? bh * 0.045 : bh * 0.062))
    readonly property int statusSize: Math.max(10, Math.round(stacked ? bh * 0.042 : bh * 0.058))
    readonly property var loc: Qt.locale("en_GB")
    readonly property int align: right ? Qt.AlignRight : Qt.AlignLeft
    // room for the shadow inside the window: on fractional scales the compositor stretches a window's
    // last pixel column, so anything drawn there (a shadow) shows as a hard line
    readonly property real pad: Math.round(Math.max(Math.min(frame.width, bh) * 0.07, 30))
    readonly property size screenSize: Qt.size(modelData.width, modelData.height)

    // Generic notice slot populated by optional desk overlays (highest active priority wins)
    property var notices: ({})
    function setNotice(id, spec) {
        const next = Object.assign({}, notices)
        next[id] = spec
        notices = next
    }
    function clearNotice(id) {
        if (!(id in notices)) return
        const next = Object.assign({}, notices)
        delete next[id]
        notices = next
    }
    readonly property var activeNotice: {
        let best = null
        for (const k in notices) {
            const n = notices[k]
            if (!n || !n.active || !n.text) continue
            if (!best || (Number(n.priority) || 0) > (Number(best.priority) || 0)) best = n
        }
        return best
    }
    readonly property bool updateNoticeClaimed: {
        for (const k in notices) {
            if (notices[k] && notices[k].handlesUpdates === true) return true
        }
        return false
    }

    // the status line: what's out there, which look this is, what's playing (the music card shows it
    // where it lives)
    readonly property var music: d.player
    readonly property var parts: [
        d.desk.theme ? d.desk.theme : "",
        !d.desk.media && d.desk.music !== false && music && music.present ? "♫  " + music.track + (music.artist ? " — " + music.artist : "") : ""
    ].filter(s => s !== "")

    // ---- the depth effect: what the palette asks for (a mask made for this very box) and what's shown. The
    // arrangement and the cut change where the window is placed (between two spots, while it's hidden), never
    // on a clock still fading out of the old one
    readonly property var depthWanted: {
        const dep = d.pal.values._depth
        const a = area
        if (!dep || !dep.mask || !dep.box || !dep.region || !a || stacked || !d.lay || d.lay.arrangement !== "depth") return null
        return dep.box.x === a.x && dep.box.y === a.y && dep.box.w === a.w && dep.box.h === a.h ? dep : null
    }
    property var depth: null
    function settleDepth() {
        const at = !!(placed && box) && placed.x === box.x && placed.y === box.y && placed.w === box.w && placed.h === box.h
        if (at || !placed) depth = depthWanted
    }
    onDepthWantedChanged: settleDepth()
    onPlacedChanged: settleDepth()
    Component.onCompleted: settleDepth()
    readonly property bool depthMode: depth !== null
    // where the rows go in it, as atom/depth.py measured them (keep in step: TIME_TOP, INFO): the time's line at
    // 0.55 of the box, the date from 0.12 down. The rows keep their places in the column and are moved by a
    // Translate, so the column's measures (and `kept`) stay those of the usual arrangement
    readonly property int timeShift: depthMode ? Math.round(bh * 0.55) - topRoom : 0
    readonly property int infoShift: depthMode ? Math.round(bh * 0.12) - topRoom - timeRow.height - (date.visible ? date.Layout.topMargin : 0) : 0
    function shiftOf(it) { return it === timeRow ? timeShift : infoShift }

    // ---- what fits (tiny screens): the rows below the time by priority, the last ones dropped first (depth: the
    // rows above it, between 0.12 and 0.46 of the box)
    readonly property real topRoom: Math.round(bh * (stacked ? 0.14 : 0.2))
    readonly property var kept: {
        const room = depthMode ? Math.round(bh * 0.34) + date.Layout.topMargin
                               : bh - topRoom - timeRow.implicitHeight - Math.round(bh * 0.03)
        const notice = activeNotice ? noticeText.implicitHeight + noticeText.Layout.topMargin : 0
        const hours = hourly.implicitHeight > 0 ? hourly.implicitHeight + hourly.Layout.topMargin : 0
        // [row, the room it takes, whether it has something to show]: the hourly strip shows only while the notice
        // hides (hover), so it needs only what the notice's room leaves
        const rows = [["date", date.implicitHeight + date.Layout.topMargin, Prefs.deskDate !== "off"],
                      ["notice", notice, notice > 0],
                      ["status", status.implicitHeight + status.Layout.topMargin, true],
                      ["hourly", Math.max(0, hours - notice), hours > 0]].filter(r => r[2])
        let n = rows.length, sum = 0
        for (const r of rows) sum += r[1]
        while (n > 0 && sum > room) sum -= rows[--n][1]
        return rows.slice(0, n).map(r => r[0])
    }
    function keeps(row) { return kept.indexOf(row) >= 0 }

    // ---- the backing (under the clock)
    readonly property bool backed: Prefs.deskBacking === "always" || (Prefs.deskBacking === "auto" && !!(d.lay && d.lay.backing))
    readonly property string frost: d.pal.values._glassFull ? "file://" + d.pal.values._glassFull : ""
    // where each row of text lies in the window (`rowRect`: empty while the row is hidden), and all of it
    // (`textArea`), for the backing and the front layer
    readonly property var rows: [timeRow, date, noticeText, status, hourly]
    function rowRect(it) {
        if (!it.visible || it.opacity < 0.01 || it.width < 1) return Qt.rect(0, 0, 0, 0)
        // (the time's digits start below its line's top)
        const top = it === timeRow ? Math.round(timeSize * 0.16) : 0
        return Qt.rect(frame.x + col.x + it.x, frame.y + col.y + it.y + top + shiftOf(it), it.width, it.height - top)
    }
    function bottomFrom(i) {           // the lowest edge of the shown rows from row i down
        let y = 0
        for (let j = i; j < rows.length; j++) { const r = rowRect(rows[j]); if (r.width >= 1) y = Math.max(y, r.y + r.height) }
        return y
    }
    readonly property rect textArea: {
        let x0 = width, x1 = 0, y0 = height, y1 = 0
        for (const it of rows) {
            const r = rowRect(it)
            if (r.width < 1) continue
            x0 = Math.min(x0, r.x); x1 = Math.max(x1, r.x + r.width)
            y0 = Math.min(y0, r.y); y1 = Math.max(y1, r.y + r.height)
        }
        return x1 > x0 ? Qt.rect(x0, y0, x1 - x0, y1 - y0) : Qt.rect(0, 0, 0, 0)
    }
    Item {
        id: stage
        anchors.fill: parent
        // the depth effect's cut: everything in here, where the foreground stands in front of the time
        layer.enabled: cw.depthMode
        layer.effect: MultiEffect {
            maskEnabled: true
            maskInverted: true
            maskSource: cutTex
            maskThresholdMin: 0.5          // (the mask's alpha, smoothly, as the backing's)
            maskSpreadAtMin: 1.0
        }
        Loader {
            id: backing
            anchors.fill: parent
            opacity: cw.backed && cw.frost !== "" ? 1 : 0
            active: opacity > 0.001
            visible: active
            Behavior on opacity { NumberAnimation { duration: Tokens.ms(900); easing.type: Easing.InOutSine } }
            sourceComponent: Item {
                id: bk
                // the shape: for each row of text, a pill just past it reaching down to the bottom of the text (a
                // staircase that only steps in going up: it follows the text's outline, with no empty corner by a
                // short time row and a full core under a long date), their union blurred as far as the room to the
                // window's edge allows (its last pixels stay clear, see `pad`): a haze, never a card. A row's part
                // fades with the row (the hourly strip)
                readonly property real room: cw.pad + cw.margin - 3
                readonly property real feather: Math.max(6, Math.min(64, Math.round(room * 0.62)))
                readonly property real gx: Math.max(2, room - feather - 2)
                readonly property real gy: gx
                Item {
                    id: rowsShape
                    anchors.fill: parent
                    visible: false
                    Repeater {
                        model: cw.rows.length
                        Rectangle {
                            required property int index
                            readonly property Item row: cw.rows[index]
                            readonly property rect r: cw.rowRect(row)
                            readonly property real x0: Math.max(bk.feather + 2, r.x - bk.gx)
                            readonly property real y0: Math.max(bk.feather + 2, r.y - bk.gy)
                            readonly property real x1: Math.min(cw.width - bk.feather - 2, r.x + r.width + bk.gx)
                            // (depth: the rows above the time reach down into its line, so the haze is one)
                            readonly property real y1: Math.min(cw.height - bk.feather - 2, bk.gy + (cw.depthMode && index > 0
                                ? Math.max(cw.bottomFrom(index), cw.rowRect(cw.rows[0]).y + cw.timeSize * 0.3) : cw.bottomFrom(index)))
                            visible: r.width >= 1
                            opacity: row.opacity
                            x: x0; y: y0
                            width: Math.max(0, x1 - x0); height: Math.max(0, y1 - y0)
                            radius: Math.min(width, height) / 2
                            color: "white"
                        }
                    }
                }
                MultiEffect {
                    id: shape
                    anchors.fill: parent
                    visible: false
                    source: rowsShape
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blur: 1.0
                    blurMax: bk.feather
                    blurMultiplier: 0.6
                }
                ShaderEffectSource { id: shapeTex; sourceItem: shape; hideSource: true; visible: false }
                Item {
                    id: glass
                    anchors.fill: parent
                    visible: false
                    Image {         // the frost, lined up with the wallpaper under this window
                        x: cw.placed ? -cw.placed.x : 0; y: cw.placed ? -cw.placed.y : 0
                        width: cw.screenSize.width; height: cw.screenSize.height
                        source: cw.frost
                        fillMode: Image.Stretch
                        smooth: true
                    }
                    Rectangle {     // tinted away from the ink: the text gets its contrast back
                        anchors.fill: parent
                        color: cw.dark ? C.mix("#ffffff", cw.d.pal.primary, 0.06) : C.mix(Tokens.neutral.dark, cw.d.pal.primary, 0.08)
                        opacity: cw.dark ? 0.34 : 0.38
                    }
                }
                MultiEffect {
                    anchors.fill: parent
                    source: glass
                    maskEnabled: true
                    maskSource: shapeTex
                    maskThresholdMin: 0.5          // (with the full spread: the mask's alpha, smoothly; at 0 everything passes)
                    maskSpreadAtMin: 1.0
                }
            }
        }

        Item {
            id: frame           // the layout's box
            x: cw.margin; y: cw.margin
            width: cw.area ? cw.area.w : cw.width; height: cw.bh
            HoverHandler { id: hover }
            Item {
                id: art
                anchors.fill: parent
                // one soft shadow (or glow, on dark ink) under everything, so it reads on any wallpaper. The
                // layer gets a transparent margin: a blur that reached its edge smeared into a 1 px line
                layer.enabled: true
                layer.sourceRect: Qt.rect(-cw.pad * 2, -cw.pad * 2, width + cw.pad * 4, height + cw.pad * 4)
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: cw.dark ? "#ffffff" : "#000000"
                    shadowOpacity: cw.dark ? 0.5 : 0.55
                    shadowBlur: 0.6
                    shadowVerticalOffset: cw.dark ? 0 : 2
                    shadowHorizontalOffset: 0
                }

                ColumnLayout {
                    id: col
                    anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: cw.topRoom; leftMargin: cw.pad; rightMargin: cw.pad }
                    spacing: 0

                    // the time: HH:mm in a row, or the hours over the minutes (stacked)
                    Grid {
                        id: timeRow
                        transform: Translate { y: cw.timeShift }
                        Layout.alignment: cw.align
                        columns: cw.stacked ? 1 : 3
                        rowSpacing: -Math.round(cw.timeSize * 0.3)
                        horizontalItemAlignment: cw.right ? Grid.AlignRight : Grid.AlignLeft
                        Text {
                            id: hh
                            text: Qt.formatTime(cw.d.now, "HH")
                            color: cw.ink
                            font.family: Tokens.font.display
                            font.weight: Font.Bold
                            font.pixelSize: cw.timeSize
                        }
                        Text {
                            visible: !cw.stacked
                            text: ":"
                            color: cw.accent
                            font.family: Tokens.font.display
                            font.weight: Font.Light
                            font.pixelSize: cw.timeSize
                        }
                        Text {
                            id: mm
                            text: Qt.formatTime(cw.d.now, "mm")
                            color: cw.ink
                            font.family: Tokens.font.display
                            font.weight: Font.ExtraLight
                            font.pixelSize: cw.timeSize
                        }
                    }
                    Text {
                        id: date
                        transform: Translate { y: cw.infoShift }
                        readonly property string long: cw.d.now.toLocaleDateString(cw.loc, "dddd  ·  d MMMM").toUpperCase()
                        readonly property string short: cw.d.now.toLocaleDateString(cw.loc, "ddd  ·  d MMM").toUpperCase()
                        visible: cw.keeps("date")
                        Layout.alignment: cw.align
                        Layout.topMargin: cw.stacked ? -Math.round(cw.timeSize * 0.04) : -Math.round(cw.timeSize * 0.1)
                        // desk.date: the short date on a stacked clock (auto) or always (short), and wherever the
                        // long one doesn't fit
                        text: Prefs.deskDate === "short" || (Prefs.deskDate === "auto" && cw.stacked)
                              || longMetrics.advanceWidth > col.width ? short : long
                        color: cw.inkDim
                        font.family: Tokens.font.ui
                        font.weight: Font.DemiBold
                        font.pixelSize: cw.dateSize
                        font.letterSpacing: cw.dateSize * 0.32
                        TextMetrics { id: longMetrics; font: date.font; text: date.long }
                    }
                    Row {
                        id: status
                        transform: Translate { y: cw.infoShift }
                        visible: cw.keeps("status")
                        Layout.alignment: cw.align
                        Layout.maximumWidth: col.width
                        Layout.topMargin: Math.round(cw.bh * (cw.stacked ? 0.025 : 0.035))
                        spacing: Math.round(cw.statusSize * 0.5)
                        Text {          // the weather leads: its glyph, temperature, the sky in a word
                            visible: !!cw.d.weather
                            anchors.verticalCenter: parent.verticalCenter
                            text: cw.d.weather ? W.icon(cw.d.weather.now.code, cw.d.weather.now.day) : ""
                            color: cw.accent
                            font.family: Tokens.font.icons
                            font.pixelSize: Math.round(cw.statusSize * 1.35)
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, col.width - cw.statusSize * 2.2)
                            elide: Text.ElideRight
                            text: [cw.d.weather ? cw.d.weather.now.temp + "°  " + W.word(cw.d.weather.now.code) : ""].concat(cw.parts)
                                  .filter(s => s !== "").join("   ·   ")
                            color: cw.ink
                            font.family: Tokens.font.ui
                            font.weight: Font.Medium
                            font.pixelSize: cw.statusSize
                        }
                    }
                    // Generic notice line from any enabled desk module overlay (hidden on hover so forecast shows)
                    Text {
                        id: noticeText
                        transform: Translate { y: cw.infoShift }
                        visible: !!cw.activeNotice && !hover.hovered && cw.keeps("notice")
                        Layout.alignment: cw.align
                        Layout.fillWidth: !!(cw.activeNotice && cw.activeNotice.wrap)
                        Layout.maximumWidth: col.width
                        Layout.topMargin: Math.round(cw.bh * (cw.activeNotice && cw.activeNotice.wrap ? 0.02 : 0.045))
                        horizontalAlignment: cw.right ? Text.AlignRight : Text.AlignLeft
                        wrapMode: cw.activeNotice && cw.activeNotice.wrap ? Text.WordWrap : Text.NoWrap
                        maximumLineCount: cw.activeNotice && cw.activeNotice.wrap ? 2 : 1
                        elide: Text.ElideRight
                        text: cw.activeNotice ? cw.activeNotice.text : ""
                        color: cw.activeNotice && cw.activeNotice.color ? cw.activeNotice.color : cw.accent
                        font.family: Tokens.font.ui
                        font.weight: Font.DemiBold
                        font.pixelSize: cw.statusSize
                        MouseArea {
                            anchors.fill: parent
                            enabled: !!(cw.activeNotice && cw.activeNotice.onClick)
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (cw.activeNotice && cw.activeNotice.onClick) cw.activeNotice.onClick()
                        }
                    }
                    // the next hours, on hover, on one line: hour, sky, temperature
                    Row {
                        id: hourly
                        transform: Translate { y: cw.infoShift }
                        Layout.alignment: cw.align
                        Layout.topMargin: Math.round(cw.bh * 0.045)
                        spacing: Math.round(cw.statusSize * 1.1)
                        opacity: hover.hovered && cw.d.weather && cw.keeps("hourly") ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Tokens.base; easing.type: Tokens.enter } }
                        Repeater {
                            model: cw.d.weather ? cw.d.weather.hours.slice(0, col.width < cw.statusSize * 30 ? (col.width < cw.statusSize * 20 ? 3 : 4) : 6) : []
                            Row {
                                required property var modelData
                                spacing: Math.round(cw.statusSize * 0.3)
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: parent.modelData.h
                                    color: cw.inkDim
                                    font.family: Tokens.font.ui
                                    font.pixelSize: Math.round(cw.statusSize * 0.85)
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: W.icon(parent.modelData.code, parent.modelData.day)
                                    color: cw.accent
                                    font.family: Tokens.font.icons
                                    font.pixelSize: Math.round(cw.statusSize * 1.15)
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: parent.modelData.temp + "°"
                                    color: cw.ink
                                    font.family: Tokens.font.ui
                                    font.weight: Font.DemiBold
                                    font.pixelSize: Math.round(cw.statusSize * 0.9)
                                }
                            }
                        }
                    }
                }
            }

            // Dynamic optional desk clock overlays declared by enabled modules (`_desk.overlays`, outside shadow layer)
            Repeater {
                model: cw.d.desk && cw.d.desk.overlays ? cw.d.desk.overlays : []
                delegate: Loader {
                    required property var modelData
                    anchors.fill: parent
                    source: modelData && modelData.qml ? "file://" + modelData.qml : ""
                    onLoaded: {
                        if (!item) return
                        item.clockWindow = Qt.binding(() => cw)
                        item.desk = Qt.binding(() => cw.d)
                        item.anchorItem = Qt.binding(() => cw.stacked ? hh : mm)    // (a figure stands on the top line)
                        item.col = Qt.binding(() => col)
                        item.timeRow = Qt.binding(() => timeRow)
                        item.hovered = Qt.binding(() => hover.hovered)
                    }
                }
            }
        }
    }

    // The foreground where it stands in front of the time: the mask (atom/depth.py: the screen's device pixels
    // over the clock's box, `region`, at `scale`) lined up with the wallpaper, from the time's line down (the date
    // and status line above stay in front of everything)
    Item {
        id: cut
        anchors.fill: parent
        visible: false
        Item {
            id: cutZone
            y: frame.y + Math.round(cw.bh * 0.55)
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true
            Image {
                readonly property var r: cw.depth ? cw.depth.region : [0, 0, 0, 0]
                readonly property real s: cw.depth ? (Number(cw.depth.scale) || 1) : 1
                x: r[0] / s - (cw.placed ? cw.placed.x : 0)
                y: r[1] / s - (cw.placed ? cw.placed.y : 0) - cutZone.y
                width: (r[2] - r[0]) / s
                height: (r[3] - r[1]) / s
                source: cw.depth ? "file://" + cw.depth.mask : ""
                fillMode: Image.Stretch
                smooth: true
                cache: false
            }
        }
    }
    ShaderEffectSource { id: cutTex; sourceItem: cw.depthMode ? cut : null; hideSource: true; visible: false }

    // The front layer: over everything above (the clock, its backing, the overlays), under nothing, and never cut.
    // Put children in `front` (window-sized; line screen-sized pictures up at -placed.x, -placed.y, screenSize).
    readonly property alias front: front
    Item {
        id: front
        anchors.fill: parent
    }
}
